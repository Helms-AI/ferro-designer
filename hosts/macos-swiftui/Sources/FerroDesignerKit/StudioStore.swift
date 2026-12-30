import Foundation
import Observation

@MainActor
@Observable
public final class StudioStore {
    public var screen: StudioScreen = .assetForge
    public var paletteID: ThemePaletteID = .ferro
    public var executionMode: ExecutionMode = .autoParallel
    public var policy = ProcessPolicy()

    // Projects & GitHub (populated dynamically via bootstrap & GitHubService)
    public var githubUser: String = ""
    public var githubAccounts: [GitHubAuthAccount] = []
    public var githubError: String? = nil
    public var isRefreshingGitHub: Bool = false
    public var isLoadingRepos: Bool = false
    public var availableRepos: [GitHubRepoSummary] = []
    public var orgs: [GitHubOrg] = []
    public var projects: [GitHubProject] = []
    public var activeProjectID: String = ""
    public var lastSyncMessage: String = ""

    /// Owner/org filters strictly for repository pickers & creation (never displayed as standalone UI lists).
    public var availableRepoOwners: [GitHubOwnerFilter] {
        var counts: [String: (display: String, count: Int)] = [:]
        for repo in availableRepos {
            let o = repo.owner.isEmpty
                ? (repo.nameWithOwner.split(separator: "/").first.map(String.init) ?? "")
                : repo.owner
            guard !o.isEmpty else { continue }
            let key = o.lowercased()
            let cur = counts[key]
            counts[key] = (display: cur?.display ?? o, count: (cur?.count ?? 0) + 1)
        }
        // Include orgs with 0 returned repos so users can still filter or create inside them.
        for org in orgs {
            let key = org.login.lowercased()
            if counts[key] == nil {
                counts[key] = (display: org.login, count: 0)
            }
        }
        let userLower = githubUser.lowercased()
        if !githubUser.isEmpty && counts[userLower] == nil {
            counts[userLower] = (display: githubUser, count: 0)
        }
        return counts.values.map { entry in
            GitHubOwnerFilter(
                login: entry.display,
                count: entry.count,
                isPersonal: !githubUser.isEmpty && entry.display.lowercased() == userLower
            )
        }.sorted { a, b in
            if a.isPersonal != b.isPersonal { return a.isPersonal }
            if a.count != b.count { return a.count > b.count }
            return a.login.localizedCaseInsensitiveCompare(b.login) == .orderedAscending
        }
    }

    // Design System (Claude 5-section model; loaded from disk or explicitly created)
    public var designSystems: [DesignSystemModel] = []
    public var activeDesignSystemID: String = ""
    public var designSystemSection: Int = 0
    public var designSystemLightModeByID: [String: Bool] = [:]
    public var designSystemPreviewLightMode: Bool = false {
        didSet {
            guard !isRestoringLightMode, !activeDesignSystemID.isEmpty else { return }
            designSystemLightModeByID[activeDesignSystemID] = designSystemPreviewLightMode
            if hasBootstrapped {
                persistSettings()
            }
        }
    }
    private var isRestoringLightMode: Bool = false
    public var activePreviewTarget: String = "macOS · SwiftUI"
    public var lastExportStatus: String = ""

    // Asset Forge (Clean Full-Bleed Viewer + Live Harness Generation)
    public var currentForgeAsset: ForgeAsset? = nil
    public var forgeHistory: [ForgeAsset] = []
    public var activeForgePrompt: String = ""
    public var isForging: Bool = false
    public var forgeError: String? = nil

    // Global Workshop-Style Bottom AI Assistant
    public var aiDrawerOpen: Bool = true
    public var aiInput: String = ""
    public var providerGroups: [DetectedProviderGroup] = []
    public var detectedHarnessIDs: [String] = []
    public var configuredMcpServerNames: [String] = []
    public var ollamaReachable: Bool = false
    public var selectedModelID: String = ""
    public var aiEffort: String = ""
    public var isAssisting: Bool = false
    public var messages: [AssistantMessage] = []

    // Router, Connectors, Storage & Audit
    public var routeOverrides: [String: String] = [:]
    public var storageConfigs: [String: StorageProviderConfig] = [:]
    public var connectorConfigs: [String: ConnectorOAuthConfig] = [:]
    public var authenticatingConnectorID: String? = nil
    public var configuringConnectorID: String? = nil
    public var routes: [CapabilityRoute] = []
    public var connectors: [ConnectorRecord] = [
        ConnectorRecord(id: "claude-design", name: "Claude Design", authLabel: "OAuth PKCE / Local Import", status: "Not connected", isConnected: false, resourcesSummary: "Import Claude design systems (fork or linked base)"),
        ConnectorRecord(id: "figma", name: "Figma", authLabel: "OAuth PKCE / Local MCP", status: "Not connected", isConnected: false, resourcesSummary: "Variables, Styles, frames & components"),
        ConnectorRecord(id: "mobbin", name: "Mobbin", authLabel: "OAuth PKCE / Local MCP", status: "Not connected", isConnected: false, resourcesSummary: "Saved flows, screens & real-app references")
    ]
    public var storageProviders: [StorageProviderRecord] = [
        StorageProviderRecord(id: "local-vault", name: "Local Vault", protocolLabel: "Filesystem", status: "Connected", isConnected: true, requiresNetwork: false, platformNote: "Zero network default"),
        StorageProviderRecord(id: "git", name: "Git / GitHub", protocolLabel: "Git HTTPS", status: "Not configured", isConnected: false, requiresNetwork: true, platformNote: "Configure repository"),
        StorageProviderRecord(id: "icloud", name: "iCloud Drive", protocolLabel: "Container", status: "Not configured", isConnected: false, requiresNetwork: true, platformNote: "macOS native"),
        StorageProviderRecord(id: "google-drive", name: "Google Drive", protocolLabel: "OAuth PKCE", status: "Not configured", isConnected: false, requiresNetwork: true, platformNote: "drive.file scope"),
        StorageProviderRecord(id: "onedrive", name: "OneDrive", protocolLabel: "OAuth PKCE", status: "Not configured", isConnected: false, requiresNetwork: true, platformNote: "App folder"),
        StorageProviderRecord(id: "dropbox", name: "Dropbox", protocolLabel: "OAuth PKCE", status: "Not configured", isConnected: false, requiresNetwork: true, platformNote: "Scoped access"),
        StorageProviderRecord(id: "box", name: "Box", protocolLabel: "OAuth PKCE", status: "Not configured", isConnected: false, requiresNetwork: true, platformNote: "Versioned"),
        StorageProviderRecord(id: "nextcloud-webdav", name: "Nextcloud / WebDAV", protocolLabel: "HTTPS", status: "Not configured", isConnected: false, requiresNetwork: true, platformNote: "Self-hosted"),
        StorageProviderRecord(id: "s3-compatible", name: "S3-Compatible", protocolLabel: "S3 API", status: "Not configured", isConnected: false, requiresNetwork: true, platformNote: "R2 · MinIO · AWS")
    ]
    public var discoveredClaudeSystems: [DiscoveredDesignSystem] = []
    public var isImportingClaudeSystem: Bool = false
    public var claudeImportError: String? = nil
    public var lastConnectorStatus: String = ""
    public var lastStorageStatus: String = ""
    public var deadLetterQueue: [DeadLetterRecord] = []
    public var auditEvents: [AuditEvent] = []
    public var lastTckSummary: String = "Not run yet"
    public var hasBootstrapped: Bool = false

    // Sheets & Modals
    public var showNewProjectSheet: Bool = false
    public var showLinkRepoSheet: Bool = false
    public var showClaudeImportSheet: Bool = false

    // Undo / Redo Snapshot
    private struct Snapshot: Equatable {
        let screen: StudioScreen
        let paletteID: ThemePaletteID
        let forgeAsset: ForgeAsset?
    }
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []

    public let coreBridge: FerroCoreBridge
    public let secretStore: any SecretStoring
    public let auditLogger: AuditLogger
    public let persistence: any PersistenceStoring
    public let harnessDiscovery: any HarnessDiscovering
    public let assetGenerator: any AssetGenerating
    public let assistantEngine: any AssistantServing
    public let githubService: any GitHubServing
    public let connectorService: any ConnectorServing
    public let storageSyncService: any StorageSyncing
    public let claudeDiscovery: any ClaudeDesignDiscovering
    public let urlOpener: any URLOpening
    public let processRunner: any ProcessRunning
    private var forgeTask: Task<Void, Never>?
    private var assistantTask: Task<Void, Never>?
    private var connectorAuthTask: Task<Void, Never>?

    public init(
        coreBridge: FerroCoreBridge = FerroCoreBridge(),
        secretStore: any SecretStoring = KeychainSecretStore(),
        auditLogger: AuditLogger = AuditLogger(),
        persistence: any PersistenceStoring = DiskPersistenceStore(),
        harnessDiscovery: any HarnessDiscovering = LiveHarnessDiscoveryService(),
        assetGenerator: any AssetGenerating = LiveHarnessAssetGenerator(),
        assistantEngine: any AssistantServing = LiveAssistantEngine(),
        githubService: any GitHubServing = LiveGitHubService(),
        connectorService: any ConnectorServing = LiveConnectorService(),
        storageSyncService: any StorageSyncing = LiveStorageSyncService(),
        claudeDiscovery: any ClaudeDesignDiscovering = LiveClaudeDesignDiscoveryService(),
        urlOpener: any URLOpening = WorkspaceURLOpener(),
        processRunner: any ProcessRunning = LiveProcessRunner()
    ) {
        self.coreBridge = coreBridge
        self.secretStore = secretStore
        self.auditLogger = auditLogger
        self.persistence = persistence
        self.harnessDiscovery = harnessDiscovery
        self.assetGenerator = assetGenerator
        self.assistantEngine = assistantEngine
        self.githubService = githubService
        self.connectorService = connectorService
        self.storageSyncService = storageSyncService
        self.claudeDiscovery = claudeDiscovery
        self.urlOpener = urlOpener
        self.processRunner = processRunner
        self.auditEvents = auditLogger.loadRecent(limit: 60)
    }

    // MARK: - Computed State (Safe Optionals)

    public var activePalette: ThemePalette { ThemePalette.resolve(paletteID) }

    public var activeProject: GitHubProject? {
        if let found = projects.first(where: { $0.id == activeProjectID }) {
            return found
        }
        return projects.first
    }

    public var activeDesignSystem: DesignSystemModel? {
        if let found = designSystems.first(where: { $0.id == activeDesignSystemID }) {
            return found
        }
        return designSystems.first
    }

    public var selectedModel: DetectedModel? {
        for group in providerGroups {
            if let m = group.models.first(where: { $0.id == selectedModelID }) {
                return m
            }
        }
        return nil
    }

    public var selectedModelDisplay: String {
        if let m = selectedModel { return m.label }
        if !selectedModelID.isEmpty { return selectedModelID }
        return "No harness"
    }

    public var selectedModelEffortOptions: [String] {
        selectedModel?.effortValues ?? []
    }

    public var isBusy: Bool { isForging || isAssisting }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    // MARK: - Live Bootstrap & Refresh

    public func bootstrap() async {
        let settings = persistence.loadSettings()
        self.screen = settings.activeScreen
        self.paletteID = settings.paletteID
        self.executionMode = settings.executionMode
        self.policy = settings.policy
        self.routeOverrides = settings.routeOverrides
        self.storageConfigs = settings.storageConfigs
        self.connectorConfigs = settings.connectorConfigs
        self.activePreviewTarget = settings.activePreviewTarget
        self.designSystemLightModeByID = settings.designSystemLightModeByID

        self.projects = persistence.loadProjects()
        if let savedProj = settings.activeProjectID, projects.contains(where: { $0.id == savedProj }) {
            self.activeProjectID = savedProj
        } else {
            self.activeProjectID = projects.first?.id ?? ""
        }

        self.designSystems = persistence.loadDesignSystems()
        if let savedDS = settings.activeDesignSystemID, designSystems.contains(where: { $0.id == savedDS }) {
            self.activeDesignSystemID = savedDS
        } else {
            self.activeDesignSystemID = designSystems.first?.id ?? ""
        }
        restoreLightModeForActiveDesignSystem()

        self.deadLetterQueue = persistence.loadDeadLetters()
        self.forgeHistory = persistence.loadForgeHistory()
        self.currentForgeAsset = forgeHistory.first

        if let savedModel = settings.selectedModelID {
            self.selectedModelID = savedModel
        }
        if let savedEffort = settings.aiEffort {
            self.aiEffort = savedEffort
        }

        await refreshHarnesses()
        await refreshConnectorsAndStorageAsync()
        refreshDiscoveredClaudeSystems()
        await refreshGitHub()

        let ev = auditLogger.append(category: "session", detail: "Studio loaded (\(projects.count) projects, \(designSystems.count) systems, \(detectedHarnessIDs.count) harnesses)")
        auditEvents.insert(ev, at: 0)
        hasBootstrapped = true
    }

    public func refreshConnectorsAndStorage() {
        self.connectors = connectorService.probeConnectors(
            secretStore: secretStore,
            configuredMcpServers: configuredMcpServerNames
        )
        self.storageProviders = storageSyncService.probeProviders(
            configs: storageConfigs,
            secretStore: secretStore,
            persistence: persistence
        )
    }

    public func refreshConnectorsAndStorageAsync() async {
        self.connectors = await connectorService.probeConnectorsAsync(
            secretStore: secretStore,
            configuredMcpServers: configuredMcpServerNames,
            configs: connectorConfigs
        )
        self.storageProviders = storageSyncService.probeProviders(
            configs: storageConfigs,
            secretStore: secretStore,
            persistence: persistence
        )
    }

    public func setRouteOverride(specialty: String, providerId: String) {
        routeOverrides[specialty] = providerId
        persistSettings()
        let snap = HarnessDiscoverySnapshot(
            detectedHarnessIDs: detectedHarnessIDs,
            configuredMcpServerNames: configuredMcpServerNames,
            providerGroups: providerGroups,
            ollamaReachable: ollamaReachable
        )
        routes = HarnessDetectorClient.computeRoutes(snapshot: snap, overrides: routeOverrides)
        log("router", "Overrode \(specialty) → \(providerId)")
    }

    public func refreshDiscoveredClaudeSystems() {
        let repoPaths = projects.flatMap(\.repos).compactMap(\.localPath)
        self.discoveredClaudeSystems = claudeDiscovery.discoverAvailableSystems(linkedRepoPaths: repoPaths)
    }

    @discardableResult
    public func importDiscoveredClaudeSystem(
        _ item: DiscoveredDesignSystem,
        customName: String?,
        mode: InheritanceMode
    ) -> Bool {
        claudeImportError = nil
        do {
            let payload = try claudeDiscovery.importDiscoveredPayload(item, customName: customName, mode: mode)
            applyImportedDesignSystem(payload.model, bundledFiles: payload.bundledFiles, temporaryCleanupDir: payload.temporaryDirectoryToCleanup, sourceSummary: item.sourceLabel)
            return true
        } catch {
            claudeImportError = error.localizedDescription
            log("connector_error", error.localizedDescription)
            return false
        }
    }

    public func importClaudeHandoffURL(
        _ url: URL,
        customName: String?,
        mode: InheritanceMode
    ) async -> Bool {
        isImportingClaudeSystem = true
        claudeImportError = nil
        defer { isImportingClaudeSystem = false }
        do {
            let payload = try await claudeDiscovery.importHandoffPayload(from: url, customName: customName, mode: mode)
            applyImportedDesignSystem(payload.model, bundledFiles: payload.bundledFiles, temporaryCleanupDir: payload.temporaryDirectoryToCleanup, sourceSummary: url.lastPathComponent)
            return true
        } catch {
            claudeImportError = error.localizedDescription
            log("connector_error", error.localizedDescription)
            return false
        }
    }

    public func importPastedClaudeHandoff(
        _ content: String,
        name: String,
        mode: InheritanceMode
    ) async -> Bool {
        isImportingClaudeSystem = true
        claudeImportError = nil
        defer { isImportingClaudeSystem = false }
        let res = await claudeDiscovery.extractFromPastedContent(content, name: name, mode: mode)
        switch res {
        case .success(let model):
            applyImportedDesignSystem(model, bundledFiles: [], temporaryCleanupDir: nil, sourceSummary: "pasted handoff")
            return true
        case .failure(let err):
            claudeImportError = err.errorDescription ?? "Failed to parse pasted content."
            log("connector_error", claudeImportError!)
            return false
        }
    }

    private func applyImportedDesignSystem(
        _ model: DesignSystemModel,
        bundledFiles: [BundleResourceCopy],
        temporaryCleanupDir: URL?,
        sourceSummary: String
    ) {
        defer {
            if let temporaryCleanupDir {
                try? FileManager.default.removeItem(at: temporaryCleanupDir)
            }
        }
        designSystems.removeAll { $0.id == model.id }
        designSystems.append(model)
        activeDesignSystemID = model.id
        designSystemSection = 0
        let defaultLight = model.isDefaultLight
        if let tid = ThemePaletteID(rawValue: model.defaultTheme) {
            paletteID = tid
        } else {
            paletteID = defaultLight ? .ferroLight : .ferro
        }
        designSystemLightModeByID[model.id] = defaultLight
        isRestoringLightMode = true
        designSystemPreviewLightMode = defaultLight
        isRestoringLightMode = false
        _ = try? persistence.saveDesignSystem(model)
        if !bundledFiles.isEmpty {
            let pairs = bundledFiles.map { (sourceURL: $0.sourceURL, relativeDestPath: $0.relativeDestPath) }
            try? persistence.copyDirectoryResources(from: pairs, intoBundle: model.id)
        }
        persistSettings()
        lastConnectorStatus = "Imported '\(model.name)' (\(model.tokens.count) tokens, \(model.components.count) components, \(model.assets.count) assets) from \(sourceSummary)."
        log("connector", lastConnectorStatus)
    }

    public func bundleFiles(for systemId: String) -> [BundleFileEntry] {
        persistence.listBundleFiles(for: systemId)
    }

    public func addAssetToActiveDesignSystem(from url: URL) {
        guard let ds = activeDesignSystem else { return }
        let name = url.lastPathComponent
        let rel = "assets/\(name)"
        let ext = url.pathExtension.lowercased()
        let mime = ext == "svg" ? "image/svg+xml" : (ext == "png" ? "image/png" : (ext == "webp" ? "image/webp" : "image/jpeg"))
        let entry = DesignAssetEntry(
            id: PathValidator.slugify(name).isEmpty ? UUID().uuidString : PathValidator.slugify(name),
            name: name,
            relativePath: rel,
            mimeType: mime,
            category: "asset"
        )
        try? persistence.copyDirectoryResources(from: [(sourceURL: url, relativeDestPath: rel)], intoBundle: ds.id)
        updateActiveDesignSystem { model in
            model.assets.removeAll { $0.relativePath == rel }
            model.assets.append(entry)
        }
        log("design_system", "Added asset '\(name)' to \(ds.id)")
    }

    public func configureConnector(id: String, config: ConnectorOAuthConfig) {
        connectorConfigs[id] = config
        persistSettings()
        lastConnectorStatus = "Saved OAuth settings for \(id)."
        log("connector", lastConnectorStatus)
    }

    public func openConnectorPortal(id: String) {
        guard let url = connectorService.portalURL(for: id) else { return }
        _ = urlOpener.open(url)
        log("connector", "Opened \(url.absoluteString) in browser")
    }

    public func cancelConnectorAuth() {
        connectorAuthTask?.cancel()
        connectorAuthTask = nil
        if let active = authenticatingConnectorID {
            authenticatingConnectorID = nil
            lastConnectorStatus = "Cancelled sign-in for \(active)."
            log("connector", lastConnectorStatus)
        }
    }

    public func connectConnector(id: String) {
        connectorAuthTask?.cancel()
        authenticatingConnectorID = id
        lastConnectorStatus = "Opening browser to sign in to \(id)…"
        let svc = connectorService
        let cfg = connectorConfigs[id]
        let pol = policy
        let secrets = secretStore
        let opener = urlOpener

        connectorAuthTask = Task { [weak self] in
            let res = await svc.authenticate(
                connectorId: id,
                config: cfg,
                policy: pol,
                secretStore: secrets,
                urlOpener: opener
            )
            if Task.isCancelled { return }
            await MainActor.run {
                guard let self else { return }
                self.authenticatingConnectorID = nil
                switch res {
                case .success(let outcome):
                    self.lastConnectorStatus = outcome.summary
                    self.log("connector", outcome.summary)
                    Task { await self.refreshConnectorsAndStorageAsync() }
                case .failure(.missingClientConfiguration(let cid)):
                    self.configuringConnectorID = cid
                    self.lastConnectorStatus = "Configure OAuth Client ID for \(cid) to launch browser PKCE."
                    self.log("connector", self.lastConnectorStatus)
                case .failure(let err):
                    self.lastConnectorStatus = err.errorDescription ?? "Authentication failed."
                    self.log("connector_error", self.lastConnectorStatus)
                }
            }
        }
    }

    public func disconnectConnector(id: String) {
        connectorService.disconnect(connectorId: id, secretStore: secretStore)
        Task { await refreshConnectorsAndStorageAsync() }
        lastConnectorStatus = "Disconnected \(id)."
        log("connector", lastConnectorStatus)
    }

    public func importLocalDesignBundle(from url: URL, mode: InheritanceMode) {
        do {
            let model = try connectorService.importLocalBundle(from: url, mode: mode)
            designSystems.removeAll { $0.id == model.id }
            designSystems.append(model)
            activeDesignSystemID = model.id
            _ = try persistence.saveDesignSystem(model)
            persistSettings()
            lastConnectorStatus = "Imported '\(model.name)' from \(url.lastPathComponent)"
            log("connector", lastConnectorStatus)
        } catch {
            lastConnectorStatus = error.localizedDescription
            log("connector_error", lastConnectorStatus)
        }
    }

    public func configureStorageProvider(id: String, config: StorageProviderConfig) {
        storageConfigs[id] = config
        persistSettings()
        refreshConnectorsAndStorage()
        log("storage", "Updated configuration for \(id)")
    }

    public func syncStorageProvider(id: String) async {
        guard let ds = activeDesignSystem else {
            lastStorageStatus = "No active design system to sync."
            return
        }
        let res = await storageSyncService.sync(
            system: ds,
            providerId: id,
            config: storageConfigs[id],
            persistence: persistence,
            policy: policy
        )
        switch res {
        case .success(let msg):
            lastStorageStatus = msg
            log("storage", msg)
        case .failure(let err):
            let msg = err.errorDescription ?? "Sync failed."
            lastStorageStatus = msg
            let record = DeadLetterRecord(
                id: UUID().uuidString,
                providerId: id,
                designSystemId: ds.id,
                reason: msg,
                attemptCount: 1,
                lastError: msg
            )
            deadLetterQueue.append(record)
            try? persistence.saveDeadLetters(deadLetterQueue)
            log("storage_dlq", "Queued retry for \(id): \(msg)")
        }
    }

    public func syncAllStorageProviders() async {
        for sp in storageProviders where sp.isConnected {
            await syncStorageProvider(id: sp.id)
        }
    }

    public func setPolicyFlag(
        storageSync: Bool? = nil,
        connectorNetwork: Bool? = nil,
        local3dTools: Bool? = nil
    ) {
        if let storageSync { policy.allowStorageSync = storageSync }
        if let connectorNetwork { policy.allowConnectorNetwork = connectorNetwork }
        if let local3dTools { policy.allowLocal3dTools = local3dTools }
        policy.readOnlyDefault = !(policy.allowStorageSync || policy.allowConnectorNetwork || policy.allowLocal3dTools)
        persistSettings()
        log("policy", "Updated policy (readOnly=\(policy.readOnlyDefault), storage=\(policy.allowStorageSync), connector=\(policy.allowConnectorNetwork), forge3d=\(policy.allowLocal3dTools))")
    }

    public func refreshGitHub() async {
        isRefreshingGitHub = true
        isLoadingRepos = true
        githubError = nil
        async let accountsTask = githubService.listAuthAccounts()
        let userRes = await githubService.currentUser()
        self.githubAccounts = await accountsTask
        switch userRes {
        case .success(let login):
            self.githubUser = login
            async let orgsTask = githubService.listOrgs()
            async let reposTask = githubService.listRepos(owner: nil)
            let orgsRes = await orgsTask
            var loadedOrgs: [GitHubOrg] = [GitHubOrg(login: login, canCreateRepos: true, role: "Personal")]
            if case .success(let remoteOrgs) = orgsRes {
                for org in remoteOrgs where !loadedOrgs.contains(where: { $0.login.lowercased() == org.login.lowercased() }) {
                    loadedOrgs.append(org)
                }
            }
            self.orgs = loadedOrgs
            switch await reposTask {
            case .success(let repos):
                self.availableRepos = repos
            case .failure(let err):
                self.githubError = err.errorDescription
            }
            inspectRepoDiffs()
            await refreshOpenPRs()
            log("github", "Authenticated as @\(login) (\(availableRepos.count) repos across \(availableRepoOwners.count) owners)")
        case .failure(let err):
            self.githubUser = ""
            self.orgs = []
            self.availableRepos = []
            self.githubError = err.errorDescription
        }
        isLoadingRepos = false
        isRefreshingGitHub = false
    }

    public func switchGitHubAccount(login: String) async {
        isRefreshingGitHub = true
        githubError = nil
        switch await githubService.switchAuthAccount(login: login) {
        case .success:
            log("github", "Switched active GitHub account to @\(login)")
            await refreshGitHub()
        case .failure(let err):
            githubError = err.errorDescription
            isRefreshingGitHub = false
        }
    }

    public func loadRepos(owner: String?) async {
        isLoadingRepos = true
        defer { isLoadingRepos = false }
        switch await githubService.listRepos(owner: owner) {
        case .success(let repos):
            if let owner, !owner.isEmpty {
                var merged = availableRepos
                var seen = Set(merged.map { $0.nameWithOwner.lowercased() })
                for repo in repos where !seen.contains(repo.nameWithOwner.lowercased()) {
                    seen.insert(repo.nameWithOwner.lowercased())
                    merged.append(repo)
                }
                self.availableRepos = merged
            } else {
                self.availableRepos = repos
            }
        case .failure(let err):
            self.githubError = err.errorDescription
        }
    }

    public func refreshOpenPRs() async {
        guard let pIdx = projects.firstIndex(where: { $0.id == activeProjectID }) else { return }
        let repos = projects[pIdx].repos
        var changed = false
        for repo in repos {
            if case .success(let prs) = await githubService.listOpenPRs(fullName: repo.fullName),
               let currentIdx = projects.firstIndex(where: { $0.id == activeProjectID }),
               let rIdx = projects[currentIdx].repos.firstIndex(where: { $0.fullName.lowercased() == repo.fullName.lowercased() }) {
                let designPR = prs.first(where: { $0.title.lowercased().contains("design") }) ?? prs.first
                if let pr = designPR {
                    projects[currentIdx].repos[rIdx].openPrNumber = pr.number
                    projects[currentIdx].repos[rIdx].openPrUrl = pr.url
                    changed = true
                }
            }
        }
        if changed {
            try? persistence.saveProjects(projects)
        }
    }

    public func inspectRepoDiffs() {
        guard let ds = activeDesignSystem,
              let pIdx = projects.firstIndex(where: { $0.id == activeProjectID }) else { return }
        var metadataChanged = false
        for rIdx in projects[pIdx].repos.indices {
            if let localPath = projects[pIdx].repos[rIdx].localPath, !localPath.isEmpty,
               (projects[pIdx].repos[rIdx].platformTarget.isEmpty || projects[pIdx].repos[rIdx].platformTarget == "undetected"),
               let stack = githubService.detectRepoStack(at: URL(fileURLWithPath: localPath, isDirectory: true)) {
                projects[pIdx].repos[rIdx].platformTarget = stack.platformTarget
                if projects[pIdx].repos[rIdx].syncPath.isEmpty {
                    projects[pIdx].repos[rIdx].syncPath = stack.syncPath
                }
                metadataChanged = true
            }
            let repo = projects[pIdx].repos[rIdx]
            let content = ds.exportTarget(repo.platformTarget)
            let diff = githubService.inspectRepoDiff(repo: repo, exportedContent: content)
            projects[pIdx].repos[rIdx].syncStatus = diff.summary
        }
        if metadataChanged {
            try? persistence.saveProjects(projects)
        }
    }

    public func previewDiff(for fullName: String) -> RepoDiffResult? {
        guard let ds = activeDesignSystem,
              let repo = activeProject?.repos.first(where: { $0.fullName.lowercased() == fullName.lowercased() }) else {
            return nil
        }
        let content = ds.exportTarget(repo.platformTarget)
        return githubService.inspectRepoDiff(repo: repo, exportedContent: content)
    }

    public func cloneAndLinkRepo(fullName: String, platformTarget: String? = nil, cloneParent: URL?) async -> Result<Void, GitHubServiceError> {
        var localPath: String? = nil
        if let parent = cloneParent {
            let res = await githubService.cloneRepo(fullName: fullName, destinationParent: parent)
            switch res {
            case .success(let clonedURL):
                localPath = clonedURL.path
            case .failure(let err):
                return .failure(err)
            }
        }
        linkGitHubRepo(fullName: fullName, platformTarget: platformTarget, cloneDestination: localPath)
        inspectRepoDiffs()
        return .success(())
    }

    public func createAndLinkGitHubRepo(
        owner: String,
        name: String,
        description: String,
        isPrivate: Bool,
        platformTarget: String? = nil,
        cloneParent: URL?
    ) async -> Result<Void, GitHubServiceError> {
        let res = await githubService.createRepo(
            owner: owner,
            name: name,
            description: description,
            isPrivate: isPrivate,
            cloneParent: cloneParent,
            policy: policy
        )
        switch res {
        case .success(let created):
            if !availableRepos.contains(where: { $0.nameWithOwner.lowercased() == created.repo.nameWithOwner.lowercased() }) {
                availableRepos.insert(created.repo, at: 0)
            }
            linkGitHubRepo(
                fullName: created.repo.nameWithOwner,
                platformTarget: platformTarget,
                cloneDestination: created.localURL?.path
            )
            inspectRepoDiffs()
            log("github", "Created and linked \(created.repo.nameWithOwner)")
            return .success(())
        case .failure(let err):
            log("github_error", err.errorDescription ?? "Repo creation failed.")
            return .failure(err)
        }
    }

    public func attachOrCloneExistingLinkedRepo(
        fullName: String,
        folder: URL,
        shouldClone: Bool
    ) async -> Result<Void, GitHubServiceError> {
        let finalURL: URL
        if shouldClone {
            switch await githubService.cloneRepo(fullName: fullName, destinationParent: folder) {
            case .success(let url):
                finalURL = url
            case .failure(let err):
                return .failure(err)
            }
        } else {
            finalURL = folder
        }
        let detected = githubService.detectRepoStack(at: finalURL)
        updateLinkedRepo(
            fullName: fullName,
            platformTarget: detected?.platformTarget,
            syncPath: detected?.syncPath,
            localPath: finalURL.path
        )
        inspectRepoDiffs()
        return .success(())
    }

    public func redetectLinkedRepoStack(fullName: String) {
        guard let pIdx = projects.firstIndex(where: { $0.id == activeProjectID }),
              let rIdx = projects[pIdx].repos.firstIndex(where: { $0.fullName.lowercased() == fullName.lowercased() }),
              let localPath = projects[pIdx].repos[rIdx].localPath, !localPath.isEmpty else { return }
        if let stack = githubService.detectRepoStack(at: URL(fileURLWithPath: localPath, isDirectory: true)) {
            projects[pIdx].repos[rIdx].platformTarget = stack.platformTarget
            projects[pIdx].repos[rIdx].syncPath = stack.syncPath
            log("github", "Detected \(stack.displayName) (\(stack.reason)) for \(fullName)")
        } else {
            projects[pIdx].repos[rIdx].platformTarget = "undetected"
            projects[pIdx].repos[rIdx].syncPath = ""
            projects[pIdx].repos[rIdx].syncStatus = "Stack undetected"
            log("github", "No known runtime detected for \(fullName)")
        }
        try? persistence.saveProjects(projects)
        inspectRepoDiffs()
    }

    public func syncRepo(_ fullName: String) async {
        guard let ds = activeDesignSystem,
              let pIdx = projects.firstIndex(where: { $0.id == activeProjectID }),
              let rIdx = projects[pIdx].repos.firstIndex(where: { $0.fullName == fullName }) else { return }
        let repo = projects[pIdx].repos[rIdx]
        let content = ds.exportTarget(repo.platformTarget)
        let res = await githubService.createSyncPR(repo: repo, designSystem: ds, exportedContent: content, policy: policy)
        switch res {
        case .success(let pr):
            projects[pIdx].repos[rIdx].openPrUrl = pr.url
            projects[pIdx].repos[rIdx].openPrNumber = pr.number > 0 ? pr.number : nil
            projects[pIdx].repos[rIdx].syncStatus = pr.number > 0 ? "PR #\(pr.number)" : "PR Created"
            try? persistence.saveProjects(projects)
            lastSyncMessage = "Opened PR for \(repo.fullName)"
            log("github", "Opened sync PR for \(repo.fullName): \(pr.url)")
        case .failure(let err):
            let msg = err.errorDescription ?? "Sync failed."
            projects[pIdx].repos[rIdx].syncStatus = "Sync blocked"
            lastSyncMessage = msg
            log("github_error", msg)
        }
    }

    public func syncActiveProjectToRepos() async {
        guard let proj = activeProject else { return }
        for repo in proj.repos {
            await syncRepo(repo.fullName)
        }
    }

    public func refreshHarnesses() async {
        let snapshot = await harnessDiscovery.discover()
        self.detectedHarnessIDs = snapshot.detectedHarnessIDs
        self.configuredMcpServerNames = snapshot.configuredMcpServerNames
        self.providerGroups = snapshot.providerGroups
        self.ollamaReachable = snapshot.ollamaReachable
        self.routes = HarnessDetectorClient.computeRoutes(snapshot: snapshot, overrides: routeOverrides)

        if selectedModel == nil {
            if let firstModel = snapshot.providerGroups.first?.models.first {
                selectedModelID = firstModel.id
                aiEffort = firstModel.defaultEffort ?? firstModel.effortValues.first ?? ""
            } else {
                selectedModelID = ""
                aiEffort = ""
            }
        } else if aiEffort.isEmpty, let m = selectedModel {
            aiEffort = m.defaultEffort ?? m.effortValues.first ?? ""
        }

        log("harnesses", "Detected \(detectedHarnessIDs.count) harnesses, \(providerGroups.reduce(0) { $0 + $1.models.count }) models")
    }

    public func selectDesignSystem(id: String) {
        guard designSystems.contains(where: { $0.id == id }) else { return }
        activeDesignSystemID = id
        restoreLightModeForActiveDesignSystem()
        persistSettings()
    }

    public func setDesignSystemPreviewLightMode(_ light: Bool) {
        designSystemPreviewLightMode = light
        if !activeDesignSystemID.isEmpty {
            designSystemLightModeByID[activeDesignSystemID] = light
        }
        persistSettings()
    }

    private func restoreLightModeForActiveDesignSystem() {
        isRestoringLightMode = true
        defer { isRestoringLightMode = false }
        if let saved = designSystemLightModeByID[activeDesignSystemID] {
            designSystemPreviewLightMode = saved
        } else if let ds = activeDesignSystem {
            designSystemPreviewLightMode = ds.isDefaultLight
        } else {
            designSystemPreviewLightMode = false
        }
    }

    public func persistSettings() {
        let settings = AppSettings(
            activeScreen: screen,
            paletteID: paletteID,
            activeProjectID: activeProjectID.isEmpty ? nil : activeProjectID,
            activeDesignSystemID: activeDesignSystemID.isEmpty ? nil : activeDesignSystemID,
            selectedModelID: selectedModelID.isEmpty ? nil : selectedModelID,
            aiEffort: aiEffort.isEmpty ? nil : aiEffort,
            executionMode: executionMode,
            policy: policy,
            routeOverrides: routeOverrides,
            storageConfigs: storageConfigs,
            connectorConfigs: connectorConfigs,
            activePreviewTarget: activePreviewTarget,
            designSystemLightModeByID: designSystemLightModeByID
        )
        try? persistence.saveSettings(settings)
    }

    private func recordSnapshot() {
        undoStack.append(Snapshot(screen: screen, paletteID: paletteID, forgeAsset: currentForgeAsset))
        redoStack.removeAll()
    }

    public func navigate(to target: StudioScreen) {
        guard target != screen else { return }
        recordSnapshot()
        screen = target
        persistSettings()
        _ = coreBridge.sendStdioCommand(["op": "nav", "screen": target.coreSlug])
    }

    public func setPalette(_ id: ThemePaletteID) {
        guard id != paletteID else { return }
        recordSnapshot()
        paletteID = id
        if let idx = designSystems.firstIndex(where: { $0.id == activeDesignSystemID }) {
            designSystems[idx].defaultTheme = id.rawValue
            _ = try? persistence.saveDesignSystem(designSystems[idx])
        }
        persistSettings()
        _ = coreBridge.sendStdioCommand(["op": "theme", "theme_id": id.rawValue])
        log("theme", "Switched palette to \(id.rawValue)")
    }

    public func selectModel(_ model: DetectedModel) {
        selectedModelID = model.id
        aiEffort = model.defaultEffort ?? model.effortValues.first ?? ""
        persistSettings()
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

    // MARK: - Asset Forge Generation

    public func generateForgeAsset(prompt: String) {
        forgeTask?.cancel()
        let modelID = selectedModelID
        let modelLabel = selectedModelDisplay
        let palette = activePalette
        let existing = currentForgeAsset
        let generator = assetGenerator
        isForging = true
        forgeError = nil
        activeForgePrompt = prompt
        log("asset_forge", "Generating '\(prompt)' with \(modelID.isEmpty ? "default" : modelID)")

        forgeTask = Task { [weak self] in
            let result = await generator.generate(
                prompt: prompt,
                modelID: modelID,
                providerLabel: modelLabel,
                palette: palette,
                currentAsset: existing
            )
            if Task.isCancelled { return }
            await MainActor.run {
                guard let self else { return }
                self.isForging = false
                switch result {
                case .success(let generated):
                    self.recordSnapshot()
                    self.currentForgeAsset = generated
                    self.forgeHistory.removeAll { $0.id == generated.id }
                    self.forgeHistory.insert(generated, at: 0)
                    try? self.persistence.saveForgeAsset(generated)
                    self.messages.append(AssistantMessage(
                        id: UUID().uuidString,
                        isUser: false,
                        author: modelLabel,
                        modelLabel: generated.providerLabel,
                        text: "\(generated.title) — \(generated.summary)",
                        proposal: nil
                    ))
                    self.log("asset_forge", "Displayed '\(generated.title)' (\(generated.kind.rawValue))")
                case .failure(let error):
                    let message = error.errorDescription ?? "Generation failed."
                    self.forgeError = message
                    self.messages.append(AssistantMessage(
                        id: UUID().uuidString,
                        isUser: false,
                        author: modelLabel,
                        modelLabel: "Error",
                        text: message,
                        proposal: nil
                    ))
                    self.log("asset_forge_error", message)
                }
            }
        }
    }

    public func cancelForge() {
        forgeTask?.cancel()
        forgeTask = nil
        if isForging {
            isForging = false
            forgeError = "Generation cancelled."
            log("asset_forge", "Cancelled generation")
        }
    }

    public func selectForgeHistoryItem(_ asset: ForgeAsset) {
        recordSnapshot()
        currentForgeAsset = asset
        forgeError = nil
    }

    public func exportCurrentForgeAsset(to url: URL) throws {
        guard let asset = currentForgeAsset else { return }
        if asset.kind == .visual2d, url.pathExtension.lowercased() == "svg", let svg = asset.svgOrHtml {
            try Data(svg.utf8).write(to: url, options: .atomic)
        } else {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(asset)
            try data.write(to: url, options: .atomic)
        }
        log("asset_forge", "Exported '\(asset.title)' to \(url.lastPathComponent)")
    }

    // MARK: - Bottom AI Assistant (All Screens)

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
            assistantTask?.cancel()
            isAssisting = true
            let engine = assistantEngine
            let modelID = selectedModelID
            let modelLabel = selectedModelDisplay
            let ctx = AssistantContext(
                screen: screen,
                executionMode: executionMode,
                palette: activePalette,
                project: activeProject,
                designSystem: activeDesignSystem
            )
            assistantTask = Task { [weak self] in
                let result = await engine.respond(prompt: prompt, modelID: modelID, modelLabel: modelLabel, context: ctx)
                if Task.isCancelled { return }
                await MainActor.run {
                    guard let self else { return }
                    self.isAssisting = false
                    switch result {
                    case .success(let reply):
                        self.messages.append(AssistantMessage(
                            id: UUID().uuidString,
                            isUser: false,
                            author: modelLabel,
                            modelLabel: reply.modelLabel,
                            text: reply.text,
                            proposal: reply.proposal
                        ))
                    case .failure(let err):
                        let msg = err.errorDescription ?? "Assistant request failed."
                        self.messages.append(AssistantMessage(
                            id: UUID().uuidString,
                            isUser: false,
                            author: modelLabel,
                            modelLabel: "Error",
                            text: msg,
                            proposal: nil
                        ))
                        self.log("assistant_error", msg)
                    }
                }
            }
        }
    }

    public func cancelAssistant() {
        cancelForge()
        assistantTask?.cancel()
        assistantTask = nil
        isAssisting = false
    }

    public func clearAssistantThread() {
        messages.removeAll()
        forgeError = nil
    }

    public func applyProposal(_ proposalID: String) {
        guard let idx = messages.firstIndex(where: { $0.proposal?.id == proposalID }),
              var prop = messages[idx].proposal else { return }
        if let target = prop.targetPalette {
            setPalette(target)
        }
        if !prop.tokenUpdates.isEmpty, let dsIdx = designSystems.firstIndex(where: { $0.id == activeDesignSystemID }) {
            for (name, val) in prop.tokenUpdates {
                if let tIdx = designSystems[dsIdx].tokens.firstIndex(where: { $0.name == name }) {
                    designSystems[dsIdx].tokens[tIdx].value = val
                }
            }
            _ = try? persistence.saveDesignSystem(designSystems[dsIdx])
        }
        prop.applied = true
        messages[idx].proposal = prop
    }

    // MARK: - Projects & Design Systems

    public func createProject(name: String, designSystemId: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let slug = PathValidator.slugify(trimmed)
        guard !slug.isEmpty else { return }
        let proj = GitHubProject(id: slug, name: trimmed, designSystemId: designSystemId, repos: [])
        projects.append(proj)
        activeProjectID = slug
        try? persistence.saveProjects(projects)
        persistSettings()
        log("project", "Created project '\(trimmed)' bound to \(designSystemId.isEmpty ? "none" : designSystemId)")
    }

    public func bindDesignSystem(_ designSystemId: String, toProject projectId: String) {
        guard let idx = projects.firstIndex(where: { $0.id == projectId }) else { return }
        projects[idx].designSystemId = designSystemId
        if !designSystemId.isEmpty {
            selectDesignSystem(id: designSystemId)
        }
        try? persistence.saveProjects(projects)
        inspectRepoDiffs()
        log("project", "Bound \(designSystemId.isEmpty ? "none" : designSystemId) to project '\(projects[idx].name)'")
    }

    public func deleteProject(id: String) {
        projects.removeAll { $0.id == id }
        if activeProjectID == id {
            activeProjectID = projects.first?.id ?? ""
        }
        try? persistence.saveProjects(projects)
        persistSettings()
        log("project", "Deleted project '\(id)'")
    }

    public func linkGitHubRepo(fullName: String, platformTarget: String? = nil, cloneDestination: String?) {
        guard let idx = projects.firstIndex(where: { $0.id == activeProjectID }) else { return }
        guard let validated = try? PathValidator.validateRepoFullName(fullName) else { return }
        let trimmedPath = cloneDestination?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedLocalPath: String? = (trimmedPath?.isEmpty == false)
            ? trimmedPath
            : githubService.detectLocalCheckout(for: validated)?.path
        let detectedStack = resolvedLocalPath.flatMap { githubService.detectRepoStack(at: URL(fileURLWithPath: $0, isDirectory: true)) }
        let resolvedTarget: String = {
            if let explicit = platformTarget?.trimmingCharacters(in: .whitespacesAndNewlines), !explicit.isEmpty, explicit != "undetected" {
                return explicit
            }
            return detectedStack?.platformTarget ?? "undetected"
        }()
        let resolvedSyncPath: String = {
            if resolvedTarget == "undetected" { return "" }
            return detectedStack?.syncPath ?? defaultSyncPath(for: resolvedTarget)
        }()
        let defaultBranch = availableRepos.first(where: { $0.nameWithOwner.lowercased() == validated.lowercased() })?.defaultBranch
        let initialStatus: String = {
            if resolvedLocalPath == nil { return "Not cloned" }
            if resolvedTarget == "undetected" { return "Stack undetected" }
            return "Pending check"
        }()

        if let existingIdx = projects[idx].repos.firstIndex(where: { $0.fullName.lowercased() == validated.lowercased() }) {
            projects[idx].repos[existingIdx].platformTarget = resolvedTarget
            projects[idx].repos[existingIdx].syncPath = resolvedSyncPath
            if let resolvedLocalPath {
                projects[idx].repos[existingIdx].localPath = resolvedLocalPath
            }
            if let defaultBranch {
                projects[idx].repos[existingIdx].defaultBranch = defaultBranch
            }
        } else {
            projects[idx].repos.append(LinkedRepo(
                fullName: validated,
                platformTarget: resolvedTarget,
                syncPath: resolvedSyncPath,
                localPath: resolvedLocalPath,
                syncStatus: initialStatus,
                defaultBranch: defaultBranch
            ))
        }
        try? persistence.saveProjects(projects)
        inspectRepoDiffs()
        log("github", "Linked \(validated) (\(resolvedTarget)) to \(projects[idx].id)")
    }

    public func unlinkGitHubRepo(fullName: String) {
        guard let idx = projects.firstIndex(where: { $0.id == activeProjectID }) else { return }
        projects[idx].repos.removeAll { $0.fullName.lowercased() == fullName.lowercased() }
        try? persistence.saveProjects(projects)
        log("github", "Unlinked \(fullName) from \(projects[idx].id)")
    }

    public func updateLinkedRepo(fullName: String, platformTarget: String?, syncPath: String?, localPath: String?) {
        guard let pIdx = projects.firstIndex(where: { $0.id == activeProjectID }),
              let rIdx = projects[pIdx].repos.firstIndex(where: { $0.fullName.lowercased() == fullName.lowercased() }) else { return }
        if let platformTarget, !platformTarget.isEmpty {
            projects[pIdx].repos[rIdx].platformTarget = platformTarget
            if syncPath == nil {
                projects[pIdx].repos[rIdx].syncPath = defaultSyncPath(for: platformTarget)
            }
        }
        if let syncPath, !syncPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            projects[pIdx].repos[rIdx].syncPath = syncPath.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let localPath {
            let trimmed = localPath.trimmingCharacters(in: .whitespacesAndNewlines)
            projects[pIdx].repos[rIdx].localPath = trimmed.isEmpty ? nil : trimmed
        }
        try? persistence.saveProjects(projects)
        inspectRepoDiffs()
    }

    public func createBlankDesignSystem(name: String, palette: ThemePaletteID? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = PathValidator.slugify(trimmed)
        guard !slug.isEmpty else { return }
        let ds = DesignSystemModel.blank(id: slug, name: trimmed, paletteID: palette ?? paletteID)
        designSystems.append(ds)
        activeDesignSystemID = slug
        _ = try? persistence.saveDesignSystem(ds)
        persistSettings()
        log("design_system", "Created design system '\(trimmed)'")
    }

    public func createDesignSystemFromTemplate(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = PathValidator.slugify(trimmed)
        guard !slug.isEmpty else { return }
        var ds = DesignSystemModel.ferroCoreDefault()
        ds.id = slug
        ds.name = trimmed
        designSystems.append(ds)
        activeDesignSystemID = slug
        _ = try? persistence.saveDesignSystem(ds)
        persistSettings()
        log("design_system", "Created '\(trimmed)' from Ferro Core template")
    }

    public func importClaudeDesignBase(name: String, sourceId: String, mode: InheritanceMode) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let slug = PathValidator.slugify(trimmed)
        guard !slug.isEmpty else { return }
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
        _ = try? persistence.saveDesignSystem(ds)
        persistSettings()
        log("connector", "Imported Claude Design base '\(sourceId)' as \(mode.rawValue)")
    }

    public func retryDeadLetters() -> Int {
        deadLetterQueue.count
    }

    public func retryDeadLettersAsync() async -> Int {
        let outcome = await storageSyncService.retryDeadLetters(
            items: deadLetterQueue,
            systems: designSystems,
            configs: storageConfigs,
            persistence: persistence,
            policy: policy
        )
        deadLetterQueue = outcome.remaining
        try? persistence.saveDeadLetters(deadLetterQueue)
        lastStorageStatus = "Retried DLQ: \(outcome.succeeded) succeeded, \(outcome.remaining.count) remaining."
        log("storage", lastStorageStatus)
        return outcome.succeeded
    }

    public func saveActiveDesignSystemToDisk() {
        guard let ds = activeDesignSystem else {
            lastExportStatus = "No active design system to save."
            return
        }
        do {
            let lock = try persistence.saveDesignSystem(ds)
            lastExportStatus = "Saved \(ds.id).ferro-ds (\(lock.prefix(12))…)"
            log("design_system", "Saved bundle \(ds.id).ferro-ds lock=\(lock.prefix(16))")
        } catch {
            lastExportStatus = "Save failed: \(error.localizedDescription)"
        }
    }

    public func updateActiveDesignSystem(_ mutate: (inout DesignSystemModel) -> Void) {
        guard let idx = designSystems.firstIndex(where: { $0.id == activeDesignSystemID }) else { return }
        mutate(&designSystems[idx])
        _ = try? persistence.saveDesignSystem(designSystems[idx])
    }

    public func deleteDesignSystem(id: String) {
        try? persistence.deleteDesignSystem(id: id)
        designSystems.removeAll { $0.id == id }
        if activeDesignSystemID == id {
            activeDesignSystemID = designSystems.first?.id ?? ""
        }
        persistSettings()
        log("design_system", "Deleted design system '\(id)'")
    }

    public func exportActiveDesignSystem(target: String, to url: URL) throws {
        guard let ds = activeDesignSystem else { return }
        let content = ds.exportTarget(target)
        try Data(content.utf8).write(to: url, options: .atomic)
        lastExportStatus = "Exported \(target) → \(url.lastPathComponent)"
        log("export", lastExportStatus)
    }

    public func runCoreTCK() {
        Task { [weak self] in
            guard let self else { return }
            let res = await self.coreBridge.runAsync(args: ["tck", "--json"])
            await MainActor.run {
                if res.exitCode == 0,
                   let data = res.stdout.data(using: .utf8),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let ok = json["all_passed"] as? Bool,
                   let count = json["contracts_verified"] as? Int,
                   let checks = json["checks_passed"] as? Int {
                    self.lastTckSummary = ok ? "Passed: \(count)/7 contracts (\(checks) checks)" : "Failed verification"
                } else {
                    self.lastTckSummary = "Core binary unavailable (check path)"
                }
                self.log("tck", self.lastTckSummary)
            }
        }
    }

    public func defaultSyncPath(for target: String) -> String {
        switch target {
        case "macos-swiftui": return "Sources/DesignTokens.swift"
        case "ferro-ui": return "src/ui/themes.ferro"
        case "windows-winui3": return "Themes/DesignTokens.xaml"
        case "linux-gtk4": return "styles/tokens.css"
        case "ios-android": return "design/tokens.json"
        default: return "src/theme/tokens.css"
        }
    }

    public func log(_ category: String, _ detail: String) {
        let ev = auditLogger.append(category: category, detail: detail)
        auditEvents.insert(ev, at: 0)
        if auditEvents.count > 60 {
            auditEvents.removeLast(auditEvents.count - 60)
        }
    }
}
