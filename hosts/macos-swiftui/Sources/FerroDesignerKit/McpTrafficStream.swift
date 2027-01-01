import Foundation

// MARK: - Live Conversational MCP Traffic Models

public enum McpTrafficOutcome: String, Codable, Equatable, Sendable {
    case ok
    case error
    case blockedReadOnly = "blocked_read_only"

    public var label: String {
        switch self {
        case .ok: return "Applied"
        case .error: return "Failed"
        case .blockedReadOnly: return "Paused"
        }
    }
}

public struct McpJumpTarget: Codable, Equatable, Sendable {
    public let label: String
    public let screen: StudioScreen
    public let designSystemId: String?
    public let designSystemSectionId: Int?
    public let repoFullName: String?

    public init(
        label: String,
        screen: StudioScreen,
        designSystemId: String? = nil,
        designSystemSectionId: Int? = nil,
        repoFullName: String? = nil
    ) {
        self.label = label
        self.screen = screen
        self.designSystemId = designSystemId
        self.designSystemSectionId = designSystemSectionId
        self.repoFullName = repoFullName
    }
}

public struct McpTrafficEvent: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let timestamp: String
    public let epochSeconds: Double
    public let toolName: String
    public let source: String
    public let clientName: String
    public let narration: String
    public let targetSystemId: String?
    public let targetRepo: String?
    public let mutatesDisk: Bool
    public let outcome: McpTrafficOutcome
    public let durationMs: Int
    public let rawArgsJSON: String
    public let rawResultPreview: String
    public let jumpTarget: McpJumpTarget?

    public init(
        id: String = UUID().uuidString,
        timestamp: String = ISO8601DateFormatter().string(from: Date()),
        epochSeconds: Double = Date().timeIntervalSince1970,
        toolName: String,
        source: String,
        clientName: String,
        narration: String,
        targetSystemId: String? = nil,
        targetRepo: String? = nil,
        mutatesDisk: Bool,
        outcome: McpTrafficOutcome,
        durationMs: Int,
        rawArgsJSON: String,
        rawResultPreview: String,
        jumpTarget: McpJumpTarget? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.epochSeconds = epochSeconds
        self.toolName = toolName
        self.source = source
        self.clientName = clientName
        self.narration = narration
        self.targetSystemId = targetSystemId
        self.targetRepo = targetRepo
        self.mutatesDisk = mutatesDisk
        self.outcome = outcome
        self.durationMs = durationMs
        self.rawArgsJSON = rawArgsJSON
        self.rawResultPreview = rawResultPreview
        self.jumpTarget = jumpTarget
    }
}

public struct McpTrafficCluster: Identifiable, Equatable, Sendable {
    public let id: String
    public let events: [McpTrafficEvent]
    public let clientName: String
    public let source: String
    public let toolName: String
    public let outcome: McpTrafficOutcome
    public let summary: String
    public let totalDurationMs: Int
    public let latestTimestamp: String
    public let jumpTarget: McpJumpTarget?

    public var isBurst: Bool { events.count > 1 }

    /// Collapses consecutive same-tool, same-system, same-client calls occurring within `windowSeconds`.
    public static func groupBursts(
        _ events: [McpTrafficEvent],
        windowSeconds: Double = 3.0
    ) -> [McpTrafficCluster] {
        guard !events.isEmpty else { return [] }
        let ordered = events.sorted { $0.epochSeconds < $1.epochSeconds }
        var groups: [[McpTrafficEvent]] = []
        for event in ordered {
            if var lastGroup = groups.last,
               let prev = lastGroup.last,
               prev.toolName == event.toolName,
               prev.targetSystemId == event.targetSystemId,
               prev.clientName == event.clientName,
               prev.outcome == event.outcome,
               abs(event.epochSeconds - prev.epochSeconds) <= windowSeconds {
                lastGroup.append(event)
                groups[groups.count - 1] = lastGroup
            } else {
                groups.append([event])
            }
        }
        return groups.map { group in
            let first = group[0]
            let last = group[group.count - 1]
            let totalMs = group.reduce(0) { $0 + $1.durationMs }
            let summary: String
            if group.count == 1 {
                summary = first.narration
            } else {
                summary = burstSummary(for: group)
            }
            return McpTrafficCluster(
                id: first.id,
                events: group,
                clientName: last.clientName,
                source: last.source,
                toolName: last.toolName,
                outcome: last.outcome,
                summary: summary,
                totalDurationMs: totalMs,
                latestTimestamp: last.timestamp,
                jumpTarget: last.jumpTarget
            )
        }
    }

    private static func burstSummary(for group: [McpTrafficEvent]) -> String {
        let count = group.count
        let last = group[group.count - 1]
        let sysLabel = last.targetSystemId.map { " in \($0)" } ?? ""
        switch last.toolName {
        case "ds_update_token":
            return "Updated \(count) tokens\(sysLabel)."
        case "ds_upsert_component":
            return "Saved \(count) components\(sysLabel)."
        case "audit_repo":
            return "Audited \(count) repositories."
        case "export_bundle":
            return "Exported \(count) bundle targets\(sysLabel)."
        case "ds_get":
            return "Inspected \(count) design system states\(sysLabel)."
        default:
            return "Ran \(last.toolName) \(count) times\(sysLabel)."
        }
    }
}

// MARK: - Conversational Narrator

public enum McpTrafficNarrator {
    /// Shown for tool calls made by the in-app assistant, whichever model it uses.
    public static let assistantClientName = "Ferro Assistant"

    public static func normalizeClientName(_ raw: String?) -> String {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return "MCP Client" }
        let lower = trimmed.lowercased()
        if lower.contains("claude") { return "Claude Code" }
        if lower.contains("antigravity") { return "Antigravity" }
        if lower.contains("codex") { return "Codex" }
        if lower.contains("cursor") { return "Cursor" }
        if lower == "cli" { return "CLI" }
        return trimmed
    }

    public static func narrate(
        capabilityID: StudioCapabilityID,
        arguments: [String: String],
        resultJSON: String,
        outcome: McpTrafficOutcome
    ) -> (narration: String, jumpTarget: McpJumpTarget?) {
        let parsed = parseObject(resultJSON)
        let sysID = (arguments["system"]?.isEmpty == false ? arguments["system"] : nil)
            ?? (parsed["design_system_id"] as? String)
            ?? (parsed["id"] as? String)
        let repoRaw = (arguments["repo"]?.isEmpty == false ? arguments["repo"] : nil)
            ?? (arguments["repo_path"].map { URL(fileURLWithPath: $0).lastPathComponent })
        let sysSuffix = sysID.map { " in \($0)" } ?? ""

        if outcome == .blockedReadOnly {
            return (
                "Paused \(capabilityID.rawValue)\(sysSuffix) because read-only mode is on.",
                McpJumpTarget(label: "Open Stream", screen: .cliMcp)
            )
        }

        if outcome == .error {
            let errText = (parsed["error"] as? String) ?? "command failed"
            return (
                "Could not run \(capabilityID.rawValue): \(errText).",
                nil
            )
        }

        switch capabilityID {
        case .dsCreate:
            let name = arguments["name"] ?? sysID ?? "New system"
            return (
                "Created design system \(name) and saved its bundle.",
                McpJumpTarget(label: "Open System", screen: .designSystem, designSystemId: sysID, designSystemSectionId: 0)
            )
        case .dsSelect:
            return (
                "Switched the active design system to \(sysID ?? "selected system").",
                McpJumpTarget(label: "Open System", screen: .designSystem, designSystemId: sysID, designSystemSectionId: 0)
            )
        case .dsUpdateToken:
            let tok = arguments["name"] ?? "token"
            let dk = arguments["dark_value"]
            let lt = arguments["light_value"]
            let detail: String
            if let dk, !dk.isEmpty, let lt, !lt.isEmpty {
                detail = " (\(dk) Dark, \(lt) Light)"
            } else if let dk, !dk.isEmpty {
                detail = " (\(dk))"
            } else {
                detail = ""
            }
            let section = tok.hasPrefix("font.") ? 2 : (tok.hasPrefix("space.") ? 4 : 1)
            let label = section == 2 ? "Open Typography" : (section == 4 ? "Open Spacing" : "Open Colors")
            return (
                "Updated \(tok)\(sysSuffix)\(detail).",
                McpJumpTarget(label: label, screen: .designSystem, designSystemId: sysID, designSystemSectionId: section)
            )
        case .dsUpsertComponent:
            let name = arguments["name"] ?? "component"
            return (
                "Saved component spec \(name)\(sysSuffix).",
                McpJumpTarget(label: "Open Components", screen: .designSystem, designSystemId: sysID, designSystemSectionId: 8)
            )
        case .studioSetPalette:
            let pal = arguments["palette"] ?? "theme"
            return (
                "Switched studio theme palette to \(pal).",
                nil
            )
        case .projectCreate:
            let name = arguments["name"] ?? "project"
            return (
                "Created project \(name) bound to \(sysID ?? "default system").",
                McpJumpTarget(label: "Open Projects", screen: .projects)
            )
        case .projectLinkRepos:
            let count = (parsed["linked_count"] as? Int) ?? 1
            return (
                "Linked \(count) repositor\(count == 1 ? "y" : "ies") to \(arguments["project"] ?? "project").",
                McpJumpTarget(label: "Open Projects", screen: .projects)
            )
        case .releaseCut:
            let ver = (parsed["version"] as? String) ?? arguments["bump"] ?? "release"
            return (
                "Cut release v\(ver)\(sysSuffix) with lock hash and agent contracts.",
                McpJumpTarget(label: "Open Files", screen: .designSystem, designSystemId: sysID, designSystemSectionId: 10)
            )
        case .exportBundle:
            let target = arguments["target"] ?? (parsed["target"] as? String) ?? "bundle"
            return (
                "Exported \(target)\(sysSuffix).",
                McpJumpTarget(label: "Open Files", screen: .designSystem, designSystemId: sysID, designSystemSectionId: 10)
            )
        case .auditRepo:
            let count = (parsed["violation_count"] as? Int) ?? 0
            let repoLabel = repoRaw ?? "repository"
            if count == 0 {
                return (
                    "Audited \(repoLabel) — 0 drift violations.",
                    McpJumpTarget(label: "Open Projects", screen: .projects, repoFullName: repoRaw)
                )
            }
            return (
                "Audited \(repoLabel) — found \(count) drift item\(count == 1 ? "" : "s").",
                McpJumpTarget(label: "Open Projects", screen: .projects, repoFullName: repoRaw)
            )
        case .designSuggestCopy:
            let count = (parsed["finding_count"] as? Int) ?? 0
            return (
                count == 0
                    ? "Checked microcopy voice — no issues found."
                    : "Checked microcopy voice — flagged \(count) suggestion\(count == 1 ? "" : "s").",
                McpJumpTarget(label: "Open Voice", screen: .designSystem, designSystemId: sysID, designSystemSectionId: 16)
            )
        case .designGuardrails:
            return (
                "Checked design guardrails\(sysSuffix).",
                McpJumpTarget(label: "Open Guardrails", screen: .designSystem, designSystemId: sysID, designSystemSectionId: 13)
            )
        case .designCritiqueDiff:
            return (
                "Generated visual drift critique for \(repoRaw ?? "repository").",
                McpJumpTarget(label: "Open App Designer", screen: .appDesigner, repoFullName: repoRaw)
            )
        case .designScaffoldPattern:
            return (
                "Prepared pattern scaffold \(arguments["pattern"] ?? "screen")\(sysSuffix).",
                McpJumpTarget(label: "Open Patterns", screen: .designSystem, designSystemId: sysID, designSystemSectionId: 17)
            )
        case .designExtractRepo:
            return (
                "Extracted design tokens and scales from \(repoRaw ?? "repository").",
                McpJumpTarget(label: "Open Projects", screen: .projects)
            )
        case .repoStagePatch:
            return (
                "Staged a patch for \(arguments["relative_path"] ?? "file") in \(repoRaw ?? "repository").",
                McpJumpTarget(label: "Open Projects", screen: .projects, repoFullName: repoRaw)
            )
        case .repoHealDrift:
            return (
                "Prepared drift repair patch for \(repoRaw ?? "repository").",
                McpJumpTarget(label: "Open App Designer", screen: .appDesigner, repoFullName: repoRaw)
            )
        case .wizardStart:
            // The feed names the session as its sheet does. A flow id is never shown.
            let session = arguments["flow"].flatMap(WizardFlowKind.init(rawValue:))?
                .sessionTitle(domainTag: arguments["domain_tag"])
            return (
                "Started \(session ?? "a guided session").",
                McpJumpTarget(label: "Open System", screen: .designSystem)
            )
        case .wizardStep:
            return (
                "Advanced guided session to step \(((parsed["step_index"] as? Int) ?? 0) + 1).",
                nil
            )
        case .wizardApply:
            return (
                "Applied guided session changes to disk.",
                McpJumpTarget(label: "Open System", screen: .designSystem)
            )
        case .dsGet:
            let name = (parsed["name"] as? String) ?? sysID ?? "design system"
            return (
                "Inspected \(name).",
                McpJumpTarget(label: "Open System", screen: .designSystem, designSystemId: sysID, designSystemSectionId: 0)
            )
        case .mcpEvents:
            return ("Read live MCP event stream.", nil)
        case .assistantThreads:
            let count = (parsed["thread_count"] as? Int) ?? 0
            let scope = (parsed["scope"] as? String) ?? "active"
            return ("Listed \(count) assistant thread\(count == 1 ? "" : "s") in \(scope).", nil)
        case .assistantThreadCreate:
            let title = (parsed["title"] as? String) ?? arguments["title"] ?? "New conversation"
            return ("Started assistant thread \"\(title)\".", nil)
        case .assistantThreadSelect:
            let title = (parsed["title"] as? String) ?? "thread"
            return ("Switched active assistant thread to \"\(title)\".", nil)
        case .assistantThreadClear:
            return ("Cleared messages in the active assistant thread.", nil)
        case .assistantConfigSet:
            let mode = (parsed["access_mode"] as? String) ?? arguments["access_mode"] ?? "updated"
            return (
                "Updated assistant access mode to \(mode).",
                McpJumpTarget(label: "Open Settings", screen: .cliMcp)
            )
        case .layoutPanelSet:
            let edge = (parsed["assistant_dock_edge"] as? String) ?? arguments["assistant_dock_edge"] ?? "layout"
            return ("Updated workspace panel layout (\(edge)).", nil)
        case .connectorList:
            let count = (parsed["provider_count"] as? Int) ?? 0
            return (
                "Listed \(count) connector service\(count == 1 ? "" : "s").",
                McpJumpTarget(label: "Open Connectors", screen: .connectors)
            )
        case .connectorAddCustom:
            let name = (parsed["display_name"] as? String) ?? arguments["display_name"] ?? arguments["id"] ?? "service"
            return (
                "Added custom connector \(name) to shared registry.",
                McpJumpTarget(label: "Open Connectors", screen: .connectors)
            )
        case .connectorDiscoverOAuth:
            let issuer = (parsed["issuer"] as? String) ?? arguments["url"] ?? "endpoint"
            return (
                "Discovered OAuth endpoints for \(issuer).",
                McpJumpTarget(label: "Open Connectors", screen: .connectors)
            )
        case .mobbinSearch:
            let q = arguments["query"] ?? "screens"
            let count = (parsed["count"] as? Int) ?? 0
            return (
                "Searched Mobbin for \"\(q)\" (\(count) result\(count == 1 ? "" : "s")).",
                nil
            )
        default:
            return (
                "Ran \(capabilityID.rawValue)\(sysSuffix).",
                nil
            )
        }
    }

    private static func parseObject(_ json: String) -> [String: Any] {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return obj
    }
}

// MARK: - Append-Only Redacted NDJSON MCP Event Store (0700 dir / 0600 file)

public final class McpTrafficStore: @unchecked Sendable {
    private let lock = NSLock()
    public let fileURL: URL
    private let maxEntries: Int

    public init(fileURL: URL? = nil, maxEntries: Int = 300) {
        self.maxEntries = max(20, maxEntries)
        if let fileURL {
            self.fileURL = fileURL
        } else if let envDir = ProcessInfo.processInfo.environment["FERRO_DESIGNER_DATA_DIR"], !envDir.isEmpty {
            self.fileURL = URL(fileURLWithPath: envDir, isDirectory: true).appendingPathComponent("mcp-events.jsonl")
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            self.fileURL = appSupport
                .appendingPathComponent("FerroDesigner", isDirectory: true)
                .appendingPathComponent("mcp-events.jsonl")
        }
    }

    @discardableResult
    public func append(_ event: McpTrafficEvent) -> McpTrafficEvent {
        lock.lock(); defer { lock.unlock() }
        let safeArgs = SecretRedactor.redact(event.rawArgsJSON)
        let safeResult = String(SecretRedactor.redact(event.rawResultPreview).prefix(800))
        let safeEvent = McpTrafficEvent(
            id: event.id,
            timestamp: event.timestamp,
            epochSeconds: event.epochSeconds,
            toolName: event.toolName,
            source: event.source,
            clientName: SecretRedactor.redact(event.clientName),
            narration: SecretRedactor.redact(event.narration),
            targetSystemId: event.targetSystemId,
            targetRepo: event.targetRepo,
            mutatesDisk: event.mutatesDisk,
            outcome: event.outcome,
            durationMs: event.durationMs,
            rawArgsJSON: safeArgs,
            rawResultPreview: safeResult,
            jumpTarget: event.jumpTarget
        )

        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let encoded = try? encoder.encode(safeEvent),
           var line = String(data: encoded, encoding: .utf8) {
            line.append("\n")
            let bytes = Data(line.utf8)
            if fm.fileExists(atPath: fileURL.path),
               let handle = try? FileHandle(forWritingTo: fileURL) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: bytes)
                try? handle.close()
                trimIfNeededLocked()
            } else {
                try? bytes.write(to: fileURL, options: .atomic)
            }
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        }
        return safeEvent
    }

    public func loadRecent(limit: Int = 120) -> [McpTrafficEvent] {
        lock.lock(); defer { lock.unlock() }
        guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        let lines = content.split(whereSeparator: \.isNewline)
        let decoder = JSONDecoder()
        var events: [McpTrafficEvent] = []
        for line in lines.suffix(max(0, limit)) {
            if let data = line.data(using: .utf8),
               let ev = try? decoder.decode(McpTrafficEvent.self, from: data) {
                events.append(ev)
            }
        }
        return events
    }

    public func clear() {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func trimIfNeededLocked() {
        guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
        let lines = content.split(whereSeparator: \.isNewline)
        guard lines.count > maxEntries else { return }
        let kept = lines.suffix(maxEntries).joined(separator: "\n") + "\n"
        try? Data(kept.utf8).write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
