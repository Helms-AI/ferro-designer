import Foundation
import CryptoKit

/// A lookup uses the same schemas as tools/list, including transport-supplied options.
private struct CatalogEntry: Decodable, Sendable {
    let name: String
    let inputSchema: ToolValue
}

extension StudioCapabilityCatalog {
    static func shortlist(for prompt: String, screen: StudioScreen, access: AssistantToolAccess) -> String {
        let core: Set<StudioCapabilityID> = [.designerTools, .designerContext, .dsGet, .dsList, .projectList, .studioStateGet]
        let words = Set(prompt.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 2 })
        let category: String = switch screen {
        case .appDesigner: "app_designer"
        case .brand: "brand"
        case .knowledge: "knowledge"
        case .assetForge: "asset_forge"
        case .designSystem: "design_system"
        case .projects: "projects"
        case .router: "router"
        case .connectors: "connectors"
        case .storage: "storage"
        case .cliMcp: "audit"
        }
        var ranked: [(id: StudioCapabilityID, weight: Int)] = []
        for tool in allDescriptors where tool.category != "assistant" && access.allows(tool) {
            let name = tool.mcpToolName.components(separatedBy: "_")
            let summary = tool.summary.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
            var score: Int = core.contains(tool.id) ? 1000 : 0
            if tool.category == category { score += 4 }
            score += words.intersection(name).count * 6
            score += words.intersection(summary).count
            if score > 0 { ranked.append((id: tool.id, weight: score)) }
        }
        ranked.sort { $0.weight > $1.weight }
        let selected = Set(ranked.prefix(24).map(\.id))
        return assistantToolCatalog { selected.contains($0.id) }
    }

    public static let catalogFingerprint: String = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(allDescriptors.sorted { $0.mcpToolName < $1.mcpToolName }) else { return "" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }()
}

public enum DesignerContextTools: StudioToolModule {
    public static let tools = [contextTool, lookupTool]

    private static let contextTool = StudioTool(StudioCapabilityDescriptor(
        id: .designerContext, cliVerb: "designer", cliSubverb: "context", category: "studio",
        summary: "Resolve a project's bound system and repository before designing. Report the open editor separately.",
        mutatesDisk: false, inputProperties: [
            "project": ToolInput.project, "repo": ToolInput.repo,
            "system": ToolInput.text("Expected bound system. A mismatch stops this request.")
        ]
    )) { context in
        let project = try context.project()
        let store = context.store
        let current = store.activeProject?.id == project.id
        let system = try context.boundSystem(for: project)
        let repo: LinkedRepo?
        if context.arguments.text("repo") != nil {
            repo = try context.linkedRepo()
        } else if current {
            repo = store.appPreviewRepo
        } else {
            repo = project.repos.first { $0.fullName == project.previewSource }
        }
        let showing = context.isLiveApp && current && repo != nil && repo?.fullName == store.appPreviewRepo?.fullName
        let url = showing ? store.liveRepoURL : nil
        var revision: String?
        if let path = repo?.localPath, let git = store.processRunner.resolveExecutable("git") {
            let head = await store.processRunner.run(executable: git, args: ["rev-parse", "--verify", "HEAD"],
                                                     cwd: URL(fileURLWithPath: path), timeoutSeconds: 3)
            let ref = head.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if head.exitCode == 0, [40, 64].contains(ref.count), ref.allSatisfy(\.isHexDigit) { revision = ref }
        }
        return [
            "project": .string(project.id), "system": .string(system.id), "system_name": .string(system.name),
            "system_version": .string(system.version), "tokens_count": .int(system.tokens.count),
            "components_count": .int(system.components.count), "system_lock": .string(system.computeLockSha256()),
            "open_system": .text(store.activeDesignSystem?.id),
            "different_open_system": .bool(store.activeDesignSystem.map { $0.id != system.id } ?? false),
            "live": .bool(context.isLiveApp), "repo": .text(repo?.fullName), "revision": .text(revision),
            "screen": .text(context.isLiveApp ? store.screen.rawValue : nil),
            "preview_url": .text(url?.absoluteString), "page": .text(url == nil ? nil : store.appDesigner.previewReport?.page),
            "viewport_px": url == nil ? .null : .int(store.appDesigner.viewport.widthPx),
            "models_detected": .int(store.providerGroups.flatMap(\.models).count),
            "model_discovery": .string(store.providerGroups.isEmpty ? "not_verified" : "detected"),
            "catalog_fingerprint": .string(StudioCapabilityCatalog.catalogFingerprint)
        ]
    }

    private static let lookupTool = StudioTool(StudioCapabilityDescriptor(
        id: .designerTools, cliVerb: "designer", cliSubverb: "tools", category: "studio",
        summary: "Find tools by name, category or words. Return exact schemas, effects and prerequisites. Compare installed fields with known_inputs.",
        mutatesDisk: false, inputProperties: [
            "query": ToolInput.text("Tool name or search words"),
            "known_inputs": ToolInput.list("Inputs your client advertises for an exact tool name"),
            "limit": ToolInput.integer("Maximum results, 1 through 20")
        ], requiredInputs: ["query"]
    )) { context in
        let query = try context.arguments.requiredText("query").lowercased()
        let known = context.arguments.textList("known_inputs")
        let limit = try context.arguments.int("limit", in: 1...20) ?? 6
        let exact = StudioCapabilityCatalog.descriptor(mcpToolName: query)
        if known != nil, exact == nil {
            throw StudioToolError.invalidArgument(name: "query", reason: "use an exact tool name with known_inputs")
        }
        let words = query.split(whereSeparator: \.isWhitespace)
        let matches = exact.map { [$0] } ?? StudioCapabilityCatalog.allDescriptors.filter { descriptor in
            let haystack = "\(descriptor.mcpToolName) \(descriptor.category) \(descriptor.summary)".lowercased()
            return words.allSatisfy { haystack.contains($0) }
        }
        let data = try JSONSerialization.data(withJSONObject: StudioCapabilityCatalog.mcpToolDefinitions())
        let entries = try JSONDecoder().decode([CatalogEntry].self, from: data)
        var rows: [ToolValue] = []
        for descriptor in matches.prefix(limit) {
            guard let entry = entries.first(where: { $0.name == descriptor.mcpToolName }),
                  case .object(let fields) = entry.inputSchema["properties"] else {
                throw StudioToolError.failed("schema unavailable for \(descriptor.mcpToolName)")
            }
            var needs: [String] = []
            if descriptor.requiresRunningApp && !context.isLiveApp { needs.append("running_app") }
            if !context.allowances.permits(descriptor.policyGate) { needs.append(descriptor.policyGate.rawValue) }
            if descriptor.requiresConfirmation { needs.append("approval") }
            if context.origin.isExternal && context.store.policy.pauseExternalMcpWrites && descriptor.mutatesDisk {
                needs.append("external_writes_paused")
            }
            if descriptor.id == .mobbinSearch && context.store.mobbinBridge.activeAccount() == nil { needs.append("sign_in") }
            rows.append(.object([
                "name": .string(entry.name), "summary": .string(descriptor.summary), "input_schema": entry.inputSchema,
                "needs": .strings(needs), "confirm_when": .strings(descriptor.confirmedFlags),
                "effect": .string(descriptor.effectLabel),
                "missing_inputs": known.map { .strings(Set(fields.keys).subtracting($0).sorted()) } ?? .null
            ]))
        }
        return ["catalog_fingerprint": .string(StudioCapabilityCatalog.catalogFingerprint),
                "total": .int(matches.count), "tools": .array(rows)]
    }
}

extension StudioToolContext {
    func boundSystem(for project: GitHubProject) throws -> DesignSystemModel {
        guard let system = store.designSystems.first(where: { $0.id == project.designSystemId }) else {
            throw StudioToolError.notFound(kind: "bound design system", id: project.designSystemId)
        }
        if let expected = arguments.text("system"), expected != system.id {
            throw StudioToolError.invalidArgument(name: "system", reason: "project \(project.id) is bound to \(system.id)")
        }
        return system
    }
}

extension StudioCapabilityDescriptor {
    var effectLabel: String {
        switch policyGate {
        case .storageSync: return "storage_sync"
        case .connectorNetwork: return "network"
        case .localAssetGeneration: return "generation"
        case .none: break
        }
        if requiresConfirmation { return "approval_required" }
        switch id {
        case .designerReview: return "capture"
        case .designerConsult: return "model_request"
        case .designerDelegate: return "model_job"
        case .designerConverse: return "optional_model_request"
        case .designerControl: return "job_control"
        default: break
        }
        if mutatesDisk { return "local_write" }
        switch id {
        case .studioNavigate, .appPreviewStart, .appPreviewStop, .appSourceSelect, .appCssOverride,
             .appInspectorSet, .appViewportSet, .appPreviewOptionsSet, .appDesignPreviewSet:
            return "session_change"
        case .appSnapshot: return "capture"
        case .assistantAsk: return "model_request"
        default: return "read"
        }
    }
}
