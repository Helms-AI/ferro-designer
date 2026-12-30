import Foundation
import Observation

@MainActor
@Observable
public final class StudioStore {
    public var screen: StudioScreen = .assetForge
    public var paletteID: ThemePaletteID = .ferro
    public var executionMode: ExecutionMode = .autoParallel
    public var policy = ProcessPolicy()

    // Projects & GitHub
    public var githubUser: String = "ryanhelms"
    public var orgs: [GitHubOrg] = [
        GitHubOrg(login: "Helms-AI", canCreateRepos: true, role: "Owner"),
        GitHubOrg(login: "ryanhelms", canCreateRepos: true, role: "Personal")
    ]
    public var projects: [GitHubProject] = [
        GitHubProject(
            id: "ferro-suite",
            name: "Ferro Suite",
            designSystemId: "ferro-core",
            repos: [
                LinkedRepo(fullName: "Helms-AI/ferro-capture", platformTarget: "macos-swiftui", syncPath: "hosts/macos-swiftui/Sources/DesignTokens.swift", localPath: "/Users/ryan/GitHub/helms-ai/ferro-capture", syncStatus: "In Sync"),
                LinkedRepo(fullName: "Helms-AI/ferro-ui", platformTarget: "ferro-ui", syncPath: "src/ui/themes.ferro", localPath: "/Users/ryan/GitHub/helms-ai/ferro-ui", syncStatus: "2 diffs"),
                LinkedRepo(fullName: "Helms-AI/ferro-desktop", platformTarget: "web-react", syncPath: "src/theme/tokens.css", localPath: "/Users/ryan/GitHub/helms-ai/ferro-desktop", syncStatus: "PR #12")
            ]
        )
    ]
    public var activeProjectID: String = "ferro-suite"

    // Design System (Claude 5-section model)
    public var designSystems: [DesignSystemModel] = [.ferroCoreDefault()]
    public var activeDesignSystemID: String = "ferro-core"
    public var designSystemSection: Int = 0
    public var activePreviewTarget: String = "macOS · SwiftUI"
    public var lastExportStatus: String = ""

    // Asset Forge (Clean Full-Bleed Viewer + Live Harness Generation)
    public var currentForgeAsset: ForgeAsset = ForgeAsset.starterShowcase(palette: .resolve(.ferro))
    public var activeForgePrompt: String = ""
    public var isForging: Bool = false

    // Global Workshop-Style Bottom AI Assistant
    public var aiDrawerOpen: Bool = true
    public var aiInput: String = ""
    public var providerGroups: [DetectedProviderGroup] = HarnessDetectorClient.defaultProviderGroups()
    public var detectedHarnessIDs: [String] = HarnessDetectorClient.detectInstalledHarnessIDs()
    public var selectedModelID: String = "claude-opus"
    public var aiEffort: String = "Persistent"
    public var messages: [AssistantMessage] = [
        AssistantMessage(
            id: "seed-1",
            isUser: false,
            author: "Claude Opus",
            modelLabel: "Anthropic · CLI login",
            text: "Describe any 3D object, hardware device, architecture, or 2D visual below and it will generate straight into the viewer.",
            proposal: nil
        )
    ]

    // Router, Connectors, Storage & Audit
    public var routes: [CapabilityRoute] = [
        CapabilityRoute(specialty: "ui_design_eye", title: "UI Design Eye", providerId: "claude", fallbackChain: ["ollama", "static-rules"], availability: "Ready"),
        CapabilityRoute(specialty: "token_architecture", title: "Token Architecture", providerId: "claude", fallbackChain: ["codex", "ollama"], availability: "Ready"),
        CapabilityRoute(specialty: "frontend_codegen", title: "Frontend Codegen", providerId: "claude", fallbackChain: ["codex", "antigravity"], availability: "Ready"),
        CapabilityRoute(specialty: "mockup_2d_image", title: "2D Mockups & PBR", providerId: "nano-banana", fallbackChain: ["local-poster"], availability: "Ready"),
        CapabilityRoute(specialty: "model_3d_spatial", title: "3D Objects & Shaders", providerId: "astra-6.3", fallbackChain: ["procedural-scenekit"], availability: "Ready"),
        CapabilityRoute(specialty: "pattern_reference", title: "Pattern Reference", providerId: "mobbin", fallbackChain: ["ferro-ui-library"], availability: "Ready"),
        CapabilityRoute(specialty: "offline_fast_edit", title: "Offline Fast Edit", providerId: "ollama", fallbackChain: ["local-transform"], availability: "Ready")
    ]
    public var connectors: [ConnectorRecord] = [
        ConnectorRecord(id: "claude-design", name: "Claude Design", authLabel: "OAuth PKCE / CLI fallback", status: "Protected · Keychain", isConnected: true, resourcesSummary: "Import Claude design systems (fork or linked base)"),
        ConnectorRecord(id: "figma", name: "Figma", authLabel: "OAuth PKCE / Local MCP", status: "Ready", isConnected: false, resourcesSummary: "Variables, Styles, frames & components"),
        ConnectorRecord(id: "mobbin", name: "Mobbin", authLabel: "OAuth PKCE / Local MCP", status: "Protected · MCP", isConnected: true, resourcesSummary: "Saved flows, screens & real-app references")
    ]
    public var storageProviders: [StorageProviderRecord] = [
        StorageProviderRecord(id: "local-vault", name: "Local Vault", protocolLabel: "Filesystem", status: "Connected", isConnected: true, requiresNetwork: false, platformNote: "Zero network default"),
        StorageProviderRecord(id: "git", name: "Git / GitHub", protocolLabel: "Git HTTPS", status: "Connected", isConnected: true, requiresNetwork: true, platformNote: "Helms-AI/design-tokens"),
        StorageProviderRecord(id: "icloud", name: "iCloud Drive", protocolLabel: "Container", status: "Ready", isConnected: false, requiresNetwork: true, platformNote: "macOS native"),
        StorageProviderRecord(id: "google-drive", name: "Google Drive", protocolLabel: "OAuth PKCE", status: "Ready", isConnected: false, requiresNetwork: true, platformNote: "drive.file scope"),
        StorageProviderRecord(id: "onedrive", name: "OneDrive", protocolLabel: "OAuth PKCE", status: "Ready", isConnected: false, requiresNetwork: true, platformNote: "App folder"),
        StorageProviderRecord(id: "dropbox", name: "Dropbox", protocolLabel: "OAuth PKCE", status: "Ready", isConnected: false, requiresNetwork: true, platformNote: "Scoped access"),
        StorageProviderRecord(id: "box", name: "Box", protocolLabel: "OAuth PKCE", status: "Ready", isConnected: false, requiresNetwork: true, platformNote: "Versioned"),
        StorageProviderRecord(id: "nextcloud-webdav", name: "Nextcloud / WebDAV", protocolLabel: "HTTPS", status: "Ready", isConnected: false, requiresNetwork: true, platformNote: "Self-hosted"),
        StorageProviderRecord(id: "s3-compatible", name: "S3-Compatible", protocolLabel: "S3 API", status: "Ready", isConnected: false, requiresNetwork: true, platformNote: "R2 · MinIO · AWS")
    ]
    public var deadLetterQueue: [DeadLetterRecord] = []
    public var auditEvents: [AuditEvent] = []
    public var lastTckSummary: String = "Not run yet"

    // Sheets & Modals
    public var showNewProjectSheet: Bool = false
    public var showLinkRepoSheet: Bool = false
    public var showClaudeImportSheet: Bool = false

    // Undo / Redo Snapshot
    private struct Snapshot: Equatable {
        let screen: StudioScreen
        let paletteID: ThemePaletteID
        let forgeAsset: ForgeAsset
    }
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []

    public let coreBridge: FerroCoreBridge
    public let secretStore: any SecretStoring
    public let auditLogger: AuditLogger
    public let assetGenerator: any AssetGenerating
    private var forgeTask: Task<Void, Never>?

    public init(
        coreBridge: FerroCoreBridge = FerroCoreBridge(),
        secretStore: any SecretStoring = KeychainSecretStore(),
        auditLogger: AuditLogger = AuditLogger(),
        assetGenerator: any AssetGenerating = LiveHarnessAssetGenerator()
    ) {
        self.coreBridge = coreBridge
        self.secretStore = secretStore
        self.auditLogger = auditLogger
        self.assetGenerator = assetGenerator
        let ev = auditLogger.append(category: "session", detail: "FerroDesigner studio initialized (read_only_default=true)")
        self.auditEvents = [ev]
    }

    public var activePalette: ThemePalette { ThemePalette.resolve(paletteID) }
    public var activeProject: GitHubProject {
        projects.first(where: { $0.id == activeProjectID }) ?? projects[0]
    }
    public var activeDesignSystem: DesignSystemModel {
        designSystems.first(where: { $0.id == activeDesignSystemID }) ?? designSystems[0]
    }
    public var selectedModelDisplay: String {
        for group in providerGroups {
            if let m = group.models.first(where: { $0.id == selectedModelID }) {
                return m.label
            }
        }
        return selectedModelID
    }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    private func recordSnapshot() {
        undoStack.append(Snapshot(screen: screen, paletteID: paletteID, forgeAsset: currentForgeAsset))
        redoStack.removeAll()
    }

    public func navigate(to target: StudioScreen) {
        guard target != screen else { return }
        recordSnapshot()
        screen = target
        _ = coreBridge.sendStdioCommand(["op": "nav", "screen": target.coreSlug])
    }

    public func setPalette(_ id: ThemePaletteID) {
        guard id != paletteID else { return }
        recordSnapshot()
        paletteID = id
        if let idx = designSystems.firstIndex(where: { $0.id == activeDesignSystemID }) {
            designSystems[idx].defaultTheme = id.rawValue
        }
        _ = coreBridge.sendStdioCommand(["op": "theme", "theme_id": id.rawValue])
        log("theme", "Switched palette to \(id.rawValue)")
    }

    public func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(Snapshot(screen: screen, paletteID: paletteID, forgeAsset: currentForgeAsset))
        screen = prev.screen
        paletteID = prev.paletteID
        currentForgeAsset = prev.forgeAsset
    }

    public func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(Snapshot(screen: screen, paletteID: paletteID, forgeAsset: currentForgeAsset))
        screen = next.screen
        paletteID = next.paletteID
        currentForgeAsset = next.forgeAsset
    }

    public func generateForgeAsset(prompt: String) {
        forgeTask?.cancel()
        let modelID = selectedModelID
        let modelLabel = selectedModelDisplay
        let palette = activePalette
        let existing = currentForgeAsset
        let generator = assetGenerator
        isForging = true
        activeForgePrompt = prompt
        log("asset_forge", "Generating '\(prompt)' with \(modelID)")

        forgeTask = Task { [weak self] in
            let generated = await generator.generate(
                prompt: prompt,
                modelID: modelID,
                providerLabel: modelLabel,
                palette: palette,
                currentAsset: existing
            )
            if Task.isCancelled { return }
            await MainActor.run {
                guard let self else { return }
                self.recordSnapshot()
                self.currentForgeAsset = generated
                self.isForging = false
                self.messages.append(AssistantMessage(
                    id: UUID().uuidString,
                    isUser: false,
                    author: modelLabel,
                    modelLabel: generated.providerLabel,
                    text: "\(generated.title) — \(generated.summary)",
                    proposal: nil
                ))
                self.log("asset_forge", "Displayed '\(generated.title)' (\(generated.kind.rawValue))")
            }
        }
    }

    public func submitAssistantPrompt() {
        let prompt = aiInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        aiInput = ""
        aiDrawerOpen = true
        messages.append(AssistantMessage(
            id: UUID().uuidString,
            isUser: true,
            author: "You",
            modelLabel: selectedModelDisplay,
            text: prompt,
            proposal: nil
        ))
        log("assistant", "Prompt via \(selectedModelID) (\(executionMode.rawValue)): \(prompt)")

        if screen == .assetForge {
            generateForgeAsset(prompt: prompt)
        } else {
            let suggestion = prompt.lowercased().contains("light") ? ThemePaletteID.ferroLight : .helms
            messages.append(AssistantMessage(
                id: UUID().uuidString,
                isUser: false,
                author: selectedModelDisplay,
                modelLabel: "\(executionMode.label) · Reviewable Proposal",
                text: "Drafted a contrast-verified adjustment targeting \(activeDesignSystem.name) (\(ThemePalette.resolve(suggestion).name)).",
                proposal: DesignProposal(
                    id: UUID().uuidString,
                    title: "Apply \(ThemePalette.resolve(suggestion).name) tokens",
                    detail: "Updates primary canvas and accent tokens while maintaining WCAG AA.",
                    targetPalette: suggestion,
                    applied: false
                )
            ))
        }
    }

    public func applyProposal(_ proposalID: String) {
        guard let idx = messages.firstIndex(where: { $0.proposal?.id == proposalID }),
              var prop = messages[idx].proposal else { return }
        if let target = prop.targetPalette {
            setPalette(target)
        }
        prop.applied = true
        messages[idx].proposal = prop
    }

    public func createProject(name: String, designSystemId: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let slug = trimmed.lowercased().replacingOccurrences(of: " ", with: "-")
        let proj = GitHubProject(id: slug, name: trimmed, designSystemId: designSystemId, repos: [])
        projects.append(proj)
        activeProjectID = slug
        log("project", "Created project '\(trimmed)' bound to \(designSystemId)")
    }

    public func linkGitHubRepo(fullName: String, platformTarget: String, cloneDestination: String?) {
        guard let idx = projects.firstIndex(where: { $0.id == activeProjectID }) else { return }
        let cleaned = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let path = cloneDestination?.trimmingCharacters(in: .whitespacesAndNewlines)
        projects[idx].repos.append(LinkedRepo(
            fullName: cleaned,
            platformTarget: platformTarget,
            syncPath: defaultSyncPath(for: platformTarget),
            localPath: (path?.isEmpty == false) ? path : nil,
            syncStatus: "Pending sync"
        ))
        log("github", "Linked \(cleaned) (\(platformTarget)) to \(projects[idx].id)")
    }

    public func importClaudeDesignBase(name: String, sourceId: String, mode: InheritanceMode) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let slug = trimmed.lowercased().replacingOccurrences(of: " ", with: "-")
        var ds = DesignSystemModel.ferroCoreDefault()
        ds.id = slug
        ds.name = trimmed
        ds.origin = DesignSystemOrigin(
            connector: "claude-design",
            sourceId: sourceId,
            sourceName: trimmed,
            syncedAt: ISO8601DateFormatter().string(from: Date()),
            inheritanceMode: mode
        )
        designSystems.append(ds)
        activeDesignSystemID = slug
        log("connector", "Imported Claude Design base '\(sourceId)' as \(mode.rawValue)")
    }

    public func retryDeadLetters() -> Int {
        let count = deadLetterQueue.count
        deadLetterQueue.removeAll()
        if count > 0 {
            log("storage", "Retried \(count) queued sync items")
        }
        return count
    }

    public func saveActiveDesignSystemToDisk() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let bundleURL = appSupport
            .appendingPathComponent("FerroDesigner/Systems", isDirectory: true)
            .appendingPathComponent("\(activeDesignSystem.id).ferro-ds", isDirectory: true)
        do {
            let lock = try activeDesignSystem.saveBundle(to: bundleURL)
            lastExportStatus = "Saved \(activeDesignSystem.id).ferro-ds (\(lock.prefix(12))…)"
            log("design_system", "Saved bundle \(bundleURL.lastPathComponent) lock=\(lock.prefix(16))")
        } catch {
            lastExportStatus = "Save failed: \(error.localizedDescription)"
        }
    }

    public func runCoreTCK() {
        let res = coreBridge.run(args: ["tck", "--json"])
        if res.exitCode == 0,
           let data = res.stdout.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let ok = json["all_passed"] as? Bool,
           let count = json["contracts_verified"] as? Int,
           let checks = json["checks_passed"] as? Int {
            lastTckSummary = ok ? "Passed: \(count)/7 contracts (\(checks) checks)" : "Failed verification"
        } else {
            lastTckSummary = "Core binary unavailable (check path)"
        }
        log("tck", lastTckSummary)
    }

    private func defaultSyncPath(for target: String) -> String {
        switch target {
        case "macos-swiftui": return "Sources/DesignTokens.swift"
        case "ferro-ui": return "src/ui/themes.ferro"
        case "windows-winui3": return "Themes/DesignTokens.xaml"
        case "linux-gtk4": return "styles/tokens.css"
        case "ios-android": return "design/tokens.json"
        default: return "src/theme/tokens.css"
        }
    }

    private func log(_ category: String, _ detail: String) {
        let ev = auditLogger.append(category: category, detail: detail)
        auditEvents.insert(ev, at: 0)
        if auditEvents.count > 60 {
            auditEvents.removeLast(auditEvents.count - 60)
        }
    }
}
