import Foundation
import Observation
import FerroUIKit
import FerroWebConnectorsAgent
import FerroWebConnectorsKit
import FerroWebConnectorsOAuth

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
    /// A GitHub call that failed for a reason other than the sign-in. The sign-in itself is `githubSignIn`.
    public var githubError: String? = nil
    public var isRefreshingGitHub: Bool = false
    /// False until `gh` was asked once who is signed in.
    var hasReadGitHubSignIn: Bool = false
    /// Why the last read of `gh` named no account. Nil after a read that named one.
    var githubSignInFailure: GitHubServiceError? = nil
    public var isLoadingRepos: Bool = false
    public var availableRepos: [GitHubRepoSummary] = []
    public var orgs: [GitHubOrg] = []
    public var projects: [GitHubProject] = []
    public internal(set) var designerJobs: [DesignerJob] = []
    @ObservationIgnored var designerJobThreads: any DesignerJobThreads = LiveDesignerJobThreads()
    @ObservationIgnored var designerJobWorkers: [String: Task<Void, Never>] = [:]
    public var activeProjectID: String = ""
    public var lastSyncMessage: String = ""
    public var repoRecommendationsByProject: [String: RepoRecommendationResult] = [:]
    public var isLoadingRepoRecommendations: Bool = false
    public var dismissedRepoRecommendationsByProject: [String: [String]] = [:]
    private var repoRecommendationCacheKeys: [String: String] = [:]
    private var recommendationTask: Task<Void, Never>?

    public var dismissedRecommendationsForActiveProject: Set<String> {
        let key = activeProject?.id ?? activeProjectID
        return Set((dismissedRepoRecommendationsByProject[key] ?? []).map { $0.lowercased() })
    }

    public var activeProjectRecommendations: [RepoRecommendation] {
        guard let proj = activeProject,
              let result = repoRecommendationsByProject[proj.id] else {
            return []
        }
        let linked = Set(proj.repos.map { $0.fullName.lowercased() })
        let dismissed = Set((dismissedRepoRecommendationsByProject[proj.id] ?? []).map { $0.lowercased() })
        return result.recommendations.filter { rec in
            let key = rec.fullName.lowercased()
            return !linked.contains(key) && !dismissed.contains(key)
        }
    }

    public var activeProjectRecommendationSourceLabel: String {
        if isLoadingRepoRecommendations {
            return "Finding matches…"
        }
        guard let proj = activeProject,
              let result = repoRecommendationsByProject[proj.id] else {
            return ""
        }
        return result.source.label
    }

    public var activeProjectRecommendationNote: String? {
        guard let proj = activeProject else { return nil }
        return repoRecommendationsByProject[proj.id]?.note
    }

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
            // Choosing light leaves the high-contrast preview, so a later choice of dark shows dark.
            if designSystemPreviewLightMode { highContrastPreviewSystemIDs.remove(activeDesignSystemID) }
            designSystemLightModeByID[activeDesignSystemID] = designSystemPreviewLightMode
            if hasBootstrapped {
                persistSettings()
            }
        }
    }
    private var isRestoringLightMode: Bool = false
    /// The systems whose preview shows the high-contrast variant in place of dark. Kept until the app quits.
    private var highContrastPreviewSystemIDs: Set<String> = []
    /// The variant the Design System tab shows for the active system.
    ///
    /// High contrast sits on a dark canvas, so `designSystemPreviewLightMode` is false while it is shown.
    /// Setting high contrast does nothing for a system that holds no such colours.
    public var designSystemPreviewVariant: ThemeVariant {
        get {
            if designSystemPreviewLightMode { return .light }
            guard let system = activeDesignSystem, system.hasHighContrastColors,
                  highContrastPreviewSystemIDs.contains(system.id) else { return .dark }
            return .highContrast
        }
        set {
            guard let system = activeDesignSystem else { return }
            switch newValue {
            case .highContrast:
                guard system.hasHighContrastColors else { return }
                highContrastPreviewSystemIDs.insert(system.id)
            case .dark, .light:
                highContrastPreviewSystemIDs.remove(system.id)
            }
            designSystemPreviewLightMode = newValue == .light
        }
    }
    public var activePreviewTarget: String = "macOS · SwiftUI"
    public var lastExportStatus: String = ""

    // Asset Forge (Clean Full-Bleed Viewer + Live Harness Generation)
    public var currentForgeAsset: ForgeAsset? = nil {
        didSet {
            // Another asset on the stage is shown whole: at its last pass.
            if currentForgeAsset?.id != oldValue?.id { forgeViewport.pass = .binding }
            if currentForgeAsset?.id != forgeDraftedAsset?.assetID { forgeDraftedAsset = nil }
        }
    }
    /// The asset on the stage when it took the place of its draft there. Nil for every other asset.
    var forgeDraftedAsset: ForgeDraftedAsset?
    public var forgeHistory: [ForgeAsset] = []
    public internal(set) var forgeImagesInProgress = 0
    public internal(set) var brands: [String: BrandKit] = [:]
    public internal(set) var savedLessons: [DesignLesson] = []
    public internal(set) var designTrials: [DesignTrial] = []
    public internal(set) var directionBoards: [DesignerDirectionBoard] = []
    /// The mark shown large on the Brand screen, and the open lesson on the Knowledge screen.
    public var brandFocus: String?
    public var knowledgeFocus: String?
    public var activeForgePrompt: String = ""
    /// The model the current or last generation runs on.
    public var activeForgeModelLabel: String = ""
    public var isForging: Bool = false
    public var forgeError: String? = nil
    /// The 3D asset that is being generated, as far as its answer has arrived.
    /// Nil when nothing is generated, and for an answer that comes in one piece.
    public internal(set) var forgeDraft: ForgeDraft?
    /// Counts the generations, so that a draft of an earlier one is told apart.
    @ObservationIgnored var forgeGeneration = 0
    /// The number of the last draft that was taken, so that a draft that arrives late is told apart.
    @ObservationIgnored var lastForgeDraftNumber = 0
    /// View mode, camera, turntable and pass of the 3D viewport.
    public var forgeViewport = ForgeViewportState()
    /// The save of a 3D asset's control values that waits for the values to rest.
    @ObservationIgnored var waitingForgeTuningSave: WaitingForgeTuningSave?
    /// True from the start of a slider drag to its end. The values are written at the end.
    @ObservationIgnored var isSlidingForgeTuning = false
    /// How long control values changed without a drag must rest before they are written.
    @ObservationIgnored var forgeTuningRest: Duration = .milliseconds(400)

    // Global Workshop-Style Bottom AI Assistant
    public var aiDrawerOpen: Bool = true {
        didSet {
            // A dock that opens shows the Assistant, whatever tab it closed on.
            if aiDrawerOpen, !oldValue { appDesigner.dockPanel = .assistant }
        }
    }
    public var aiInput: String = ""
    public var providerGroups: [DetectedProviderGroup] = []
    public var detectedHarnessIDs: [String] = []
    public var configuredMcpServerNames: [String] = []
    public var ollamaReachable: Bool = false
    public var selectedModelID: String = ""
    public var aiEffort: String = ""
    public var isAssisting: Bool = false
    public var messages: [AssistantMessage] = []
    public var assistantConfig: AssistantExecutionConfig = AssistantExecutionConfig()
    public var workspaceLayout: WorkspaceLayoutState = WorkspaceLayoutState()
    public var assistantScopePreference: AssistantScopePreference = .activeProject
    public var assistantThreads: [AssistantThread] = []
    public var activeAssistantThreadID: String = ""
    @ObservationIgnored var persistedConversationIDs: Set<String> = []
    /// Tool calls waiting for the person to approve or decline.
    public internal(set) var pendingToolApproval: PendingToolApproval? = nil
    @ObservationIgnored var toolApprovalContinuation: CheckedContinuation<Bool, Never>? = nil
    @ObservationIgnored private var activeTextStreamer: SmoothTextStreamer? = nil
    @ObservationIgnored private var activeStreamingMessageID: String? = nil
    @ObservationIgnored private var bridgeServer: StudioBridgeServer? = nil
    /// Saved on every change, so a reload from disk can't drop them.
    public var stagedRepoPatches: [StagedRepoPatch] = [] {
        didSet {
            guard stagedRepoPatches != oldValue, stagedRepoPatches != persistence.loadStagedPatches() else { return }
            do { try persistence.saveStagedPatches(stagedRepoPatches) } catch {
                log("patches", "Could not save staged patches: \(error.localizedDescription)")
            }
        }
    }
    public var pendingAdherenceScanRepo: String? = nil

    // Adherence Scanner & Live Repo Preview
    public var adherenceReportsByRepo: [String: RepoAdherenceReport] = [:]
    public var isScanningAdherence: Bool = false
    public var liveRepoState: LiveRepoSessionState = .idle
    public var liveRepoLogs: [String] = []
    public var liveRepoURL: URL? = nil
    /// The stage a failed run stopped in.
    public var liveRepoFailedStage: RunStage? = nil
    let liveRepoManager = LiveRepoSessionManager()
    @ObservationIgnored var liveRepoTask: Task<Void, Never>?
    /// Names the run in progress. Output and exits of an earlier run are ignored.
    @ObservationIgnored var liveRepoRunID: UUID?
    @ObservationIgnored var liveRepoPID: Int32?
    /// A tool started this run, so it also lasts while a person looks at another tab.
    @ObservationIgnored var liveRepoBelongsToTool = false
    @ObservationIgnored var runPlanCache: [String: CachedRunPlans] = [:]
    /// Answers whether a local page responds. Tests replace it.
    @ObservationIgnored var pageProbe: @Sendable (URL) async -> Bool = LocalPageProbe.answers
    @ObservationIgnored var pageProbeInterval: UInt64 = 400_000_000
    @ObservationIgnored var pageProbeAttempts = 300

    // Live Multi-Repo Ripple
    public var rippleSummary: MultiRepoRippleSummary = MultiRepoRippleSummary()
    public var isRecomputingRipple: Bool = false
    private var rippleTask: Task<Void, Never>?

    // Phase 4: Component Parity, Upstream Drift, Unified Releases & File Watcher
    public var componentParityRows: [ComponentParityRow] = []
    public var latestUpstreamDriftReport: UpstreamDriftReport? = nil
    private var latestUpstreamModel: DesignSystemModel? = nil
    public var releasesForActiveSystem: [DesignSystemRelease] = []
    public var workspaceWatcherStatus: String = "Idle"
    public var isWatchingWorkspace: Bool = false
    private let workspaceWatcher = WorkspaceFileWatcher()

    // Wave 2: Vision Critic, Live Click-to-Inspect & Visual Regression
    public var latestVisualCritique: VisualCritiqueReport? = nil
    public var isRunningVisualCritique: Bool = false
    public var inspectedElement: InspectedElementSnapshot? = nil
    public var isLiveInspectMode: Bool = false
    public let appDesigner = AppDesignerState()
    public var latestVisualRegression: VisualDiffMetric? = nil
    public var latestVisualRegressionBaselineVersion: String? = nil
    /// Draws a system's specimen as PNG (system, light mode). Set by the app window.
    @ObservationIgnored public var specimenRenderer: (@MainActor (DesignSystemModel, Bool) -> Data?)? = nil

    // Wave 3: Autonomous Art Direction Exploration & DNA Extraction
    public var latestArtDirectionResult: ArtDirectionExplorationResult? = nil
    public var isExploringArtDirections: Bool = false
    public var latestExtractedRepoDS: ExtractedRepoDesignSystem? = nil
    public var latestReferenceDNA: ReferenceDNAReport? = nil

    // Wave 4B: Self-Building Adaptive Iterative Wizard
    public var wizardSessions: [WizardSession] = []
    public var activeWizardSession: WizardSession? = nil
    public var isAdvancingWizard: Bool = false
    public var assetForgeRefinements: [WizardAssetRefinement] = []

    // Wave 4C: Live Bidirectional Hot-Reload & Autonomous Background Drift
    public var lastLiveSyncNotice: String? = nil
    private var lastSurfacerDriftCountByRepo: [String: Int] = [:]

    // Live Conversational MCP Event Stream
    public var mcpTrafficEvents: [McpTrafficEvent] = []
    public var isMcpStreamDrawerOpen: Bool = false
    public var unreadMcpEventCount: Int = 0
    public var mcpTrafficClusters: [McpTrafficCluster] {
        McpTrafficCluster.groupBursts(mcpTrafficEvents)
    }

    // Router, Connectors, Storage & Audit
    public var routeOverrides: [String: String] = [:]
    public var storageConfigs: [String: StorageProviderConfig] = [:]
    public var connectorConfigs: [String: ConnectorOAuthConfig] = [:]
    public var authenticatingConnectorID: String? = nil
    public var configuringConnectorID: String? = nil
    public var routes: [CapabilityRoute] = []
    public var connectors: [ConnectorRecord] = []
    public var mobbinSearchResults: [MobbinScreenSummary] = []
    public var mobbinSearchLoading: Bool = false
    public var mobbinSearchError: String? = nil
    private let connectorWatcher: ConnectorFileWatcher
    /// The providers a person is offered. `storageSyncService` is the only place that decides the list.
    public var storageProviders: [StorageProviderRecord] = []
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
        let followsSharedAppearance: Bool
        let forgeAsset: ForgeAsset?
        let activeDesignSystem: DesignSystemModel?
        let designSystems: [DesignSystemModel]
        let stagedRepoPatches: [StagedRepoPatch]
        let proposalAppliedStates: [String: Bool]
        let pendingAdherenceScanRepo: String?
        let appliedProposalID: String?
        let projects: [GitHubProject]
    }
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []

    public let coreBridge: FerroCoreBridge
    public let secretStore: any SecretStoring
    public let auditLogger: AuditLogger
    public let mcpTrafficStore: McpTrafficStore
    public let conversationStore: ConversationPersistenceStore
    public let persistence: any PersistenceStoring
    public let harnessDiscovery: any HarnessDiscovering
    public let assetGenerator: any AssetGenerating
    public let imageGenerator: any ImageGenerating
    public let assistantEngine: any AssistantServing
    public let githubService: any GitHubServing
    public let repoRecommender: any RepoRecommending
    public let connectorService: any ConnectorServing
    public let webConnectorRegistry: WebConnectorRegistryBridge
    public let mobbinBridge: MobbinBridgeService
    public let designMarkdownLibrary: any DesignMarkdownLibrary
    public let storageSyncService: any StorageSyncing
    public let claudeDiscovery: any ClaudeDesignDiscovering
    public let urlOpener: any URLOpening
    public let processRunner: any ProcessRunning
    var forgeTask: Task<Result<ForgeAsset, ForgeGenerationError>, Never>?
    private var assistantTask: Task<Void, Never>?
    private var connectorAuthTask: Task<Void, Never>?
    /// Result of the most recent sign-in; nil while one is open.
    public private(set) var lastConnectorAuthResult: Result<ConnectorAuthOutcome, ConnectorError>? = nil
    /// Why the last sign-in to each service did not finish, in this session.
    /// A sign-in the person cancelled leaves nothing here.
    public private(set) var connectorSignInFailures: [String: ConnectorSignInFailure] = [:]

    public init(
        coreBridge: FerroCoreBridge = FerroCoreBridge(),
        secretStore: any SecretStoring = SecretStorage.process.store,
        auditLogger: AuditLogger = AuditLogger(),
        mcpTrafficStore: McpTrafficStore? = nil,
        persistence: any PersistenceStoring = DiskPersistenceStore(),
        harnessDiscovery: any HarnessDiscovering = LiveHarnessDiscoveryService(),
        assetGenerator: any AssetGenerating = LiveHarnessAssetGenerator(),
        imageGenerator: any ImageGenerating = HarnessImageGenerator(),
        assistantEngine: any AssistantServing = LiveAssistantEngine(),
        githubService: any GitHubServing = LiveGitHubService(),
        repoRecommender: any RepoRecommending = LiveRepoRecommendationService(),
        connectorService: (any ConnectorServing)? = nil,
        webConnectorRegistry: WebConnectorRegistryBridge = WebConnectorRegistryBridge(),
        mobbinBridge: MobbinBridgeService? = nil,
        designMarkdownLibrary: any DesignMarkdownLibrary = PublicDesignMarkdownLibrary(),
        storageSyncService: any StorageSyncing = LiveStorageSyncService(),
        claudeDiscovery: any ClaudeDesignDiscovering = LiveClaudeDesignDiscoveryService(),
        urlOpener: any URLOpening = WorkspaceURLOpener(),
        processRunner: any ProcessRunning = LiveProcessRunner()
    ) {
        self.coreBridge = coreBridge
        self.secretStore = secretStore
        self.auditLogger = auditLogger
        let resolvedTrafficURL = auditLogger.fileURL.deletingLastPathComponent().appendingPathComponent("mcp-events.jsonl")
        self.mcpTrafficStore = mcpTrafficStore ?? McpTrafficStore(fileURL: resolvedTrafficURL)
        self.conversationStore = ConversationPersistenceStore(rootURL: persistence.rootURL)
        self.persistence = persistence
        self.harnessDiscovery = harnessDiscovery
        self.assetGenerator = assetGenerator
        self.imageGenerator = imageGenerator
        self.assistantEngine = assistantEngine
        self.githubService = githubService
        self.repoRecommender = repoRecommender
        self.webConnectorRegistry = webConnectorRegistry
        // One sign-in engine for the app. It signs a person in, and lends the saved sign-in's token to a search.
        let signIns = webConnectorRegistry.signInCoordinator(urlOpener: urlOpener)
        self.connectorService = connectorService ?? LiveConnectorService(
            processRunner: processRunner,
            registry: webConnectorRegistry,
            urlOpener: urlOpener,
            access: InProcessConnectorAccess(coordinator: signIns)
        )
        self.mobbinBridge = mobbinBridge ?? MobbinBridgeService(registry: webConnectorRegistry, tokens: signIns)
        self.designMarkdownLibrary = designMarkdownLibrary
        self.connectorWatcher = webConnectorRegistry.makeWatcher()
        self.storageSyncService = storageSyncService
        self.claudeDiscovery = claudeDiscovery
        self.urlOpener = urlOpener
        self.processRunner = processRunner
        self.auditEvents = auditLogger.loadRecent(limit: 60)
        self.mcpTrafficEvents = self.mcpTrafficStore.loadRecent(limit: 120)
        self.connectors = webConnectorRegistry.buildConnectorRecords(
            secretStore: secretStore,
            configuredMcpServers: [],
            claudeAuth: nil
        ).map { $0.followingGitHub(.checking) }
        self.storageProviders = storageSyncService.probeProviders(configs: storageConfigs, persistence: persistence)
    }

    // MARK: - Computed State (Safe Optionals)

    public var sharedPalette: ThemePalette?
    public var followsSharedAppearance = true
    public var activePalette: ThemePalette { followsSharedAppearance ? sharedPalette ?? ThemePalette.resolve(paletteID) : ThemePalette.resolve(paletteID) }

    public func followSharedAppearance() {
        followsSharedAppearance = true
        persistSettings()
    }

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
        providerGroups.model(named: selectedModelID)
    }

    /// The chosen model's name, "Auto" while the Router picks, or "No harness" when nothing can answer.
    public var selectedModelDisplay: String {
        if let m = selectedModel { return m.label }
        if !selectedModelID.isEmpty { return selectedModelID }
        return assistantModelMenu.isEmpty ? "No harness" : AssistantModelMenu.autoLabel
    }

    public var selectedModelEffortOptions: [String] {
        selectedModel?.effortValues ?? []
    }

    public var isBusy: Bool { isForging || isAssisting }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public var effectiveConversationScope: ConversationScope {
        if assistantScopePreference == .activeProject, let proj = activeProject {
            return .project(proj.id)
        }
        return .global
    }

    public var effectiveConversationScopeLabel: String {
        if let projID = effectiveConversationScope.projectID,
           let proj = projects.first(where: { $0.id == projID }) {
            return "Project · \(proj.name)"
        }
        return "Global (No Project)"
    }

    public var activeAssistantThread: AssistantThread? {
        assistantThreads.first(where: { $0.id == activeAssistantThreadID }) ?? assistantThreads.first
    }

    // MARK: - Live Bootstrap & Refresh

    /// Loads everything saved on disk. No probing, networking or file watching.
    public func loadPersistedState() {
        let settings = persistence.loadSettings()
        self.screen = settings.activeScreen
        self.paletteID = settings.paletteID
        followsSharedAppearance = settings.followsSharedAppearance
        self.executionMode = settings.executionMode
        self.policy = settings.policy
        self.routeOverrides = settings.routeOverrides
        self.storageConfigs = settings.storageConfigs
        self.connectorConfigs = settings.connectorConfigs
        self.activePreviewTarget = settings.activePreviewTarget
        self.designSystemLightModeByID = settings.designSystemLightModeByID
        self.dismissedRepoRecommendationsByProject = settings.dismissedRepoRecommendationsByProject
        self.assistantConfig = settings.assistantConfig
        self.workspaceLayout = settings.workspaceLayout
        self.assistantScopePreference = settings.assistantScopePreference

        self.projects = persistence.loadProjects()
        if let savedProj = settings.activeProjectID, projects.contains(where: { $0.id == savedProj }) {
            self.activeProjectID = savedProj
        } else {
            self.activeProjectID = projects.first?.id ?? ""
        }
        loadConversationsForEffectiveScope()

        self.designSystems = persistence.loadDesignSystems()
        if let savedDS = settings.activeDesignSystemID, designSystems.contains(where: { $0.id == savedDS }) {
            self.activeDesignSystemID = savedDS
        } else {
            self.activeDesignSystemID = designSystems.first?.id ?? ""
        }
        restoreLightModeForActiveDesignSystem()

        self.deadLetterQueue = persistence.loadDeadLetters()
        self.forgeHistory = persistence.loadForgeHistory()
        self.brands = persistence.loadBrands()
        self.savedLessons = persistence.loadDesignLessons()
        self.designTrials = persistence.loadDesignTrials()
        self.directionBoards = (try? directionArchive.read()) ?? []
        self.wizardSessions = persistence.loadWizardSessions()
        self.stagedRepoPatches = persistence.loadStagedPatches()
        self.designerJobs = (try? designerJobLedger.read()) ?? []
        showForgeAssetAsItAsks(forgeHistory.first)

        // Settings without a model mean that the Router picks.
        self.selectedModelID = settings.selectedModelID ?? ""
        self.aiEffort = settings.selectedModelID == nil ? "" : settings.aiEffort ?? ""
    }

    /// `servingTools` answers CLI and MCP calls as soon as saved data is loaded, before the slow probes.
    public func bootstrap(servingTools: Bool = false) async {
        loadPersistedState()
        migrateLegacyConnectorTokens()
        if servingTools { startToolBridge() }
        await refreshHarnesses()
        if servingTools {
            do { try reconcileDesignerJobs() }
            catch { log("designer", "Unable to recover Designer jobs. Check local storage.") }
        }
        await refreshConnectorsAndStorageAsync()
        refreshDiscoveredClaudeSystems()
        await refreshGitHub()
        refreshComponentParity()
        loadReleasesForActiveSystem()
        startWorkspaceWatcher()

        let ev = auditLogger.append(category: "session", detail: "Studio loaded (\(projects.count) projects, \(designSystems.count) systems, \(detectedHarnessIDs.count) harnesses)")
        auditEvents.insert(ev, at: 0)
        hasBootstrapped = true
    }

    /// Lets the CLI and MCP server act on this open app instead of only its files.
    public func startToolBridge() {
        guard bridgeServer == nil else { return }
        let server = StudioBridgeServer(rootURL: persistence.rootURL) { [weak self] request in
            guard let self else {
                return StudioCommandResult(isError: true, json: #"{"schema_version":1,"ok":false,"error":"the app is closing"}"#)
            }
            return await StudioToolDispatcher(store: self, isLiveApp: true).execute(
                request.tool,
                arguments: request.arguments,
                origin: request.origin,
                clientName: request.clientName,
                allowances: request.allowances
            )
        }
        if server.start() {
            bridgeServer = server
        } else {
            log("bridge", "Tool bridge is unavailable; another copy of the app may be open")
        }
    }

    public func stopToolBridge() {
        bridgeServer?.stop()
        bridgeServer = nil
    }

    public func refreshConnectorsAndStorage() {
        let signIn = githubSignIn
        self.connectors = connectorService.probeConnectors(
            secretStore: secretStore,
            configuredMcpServers: configuredMcpServerNames
        ).map { $0.followingGitHub(signIn) }
        self.storageProviders = storageSyncService.probeProviders(configs: storageConfigs, persistence: persistence)
    }

    public func refreshConnectorsAndStorageAsync() async {
        let probed = await connectorService.probeConnectorsAsync(
            secretStore: secretStore,
            configuredMcpServers: configuredMcpServerNames,
            configs: connectorConfigs
        )
        // Read after the probe, so a GitHub read that finished meanwhile is not lost.
        let signIn = githubSignIn
        self.connectors = probed.map { $0.followingGitHub(signIn) }
        self.storageProviders = storageSyncService.probeProviders(configs: storageConfigs, persistence: persistence)
    }

    /// Puts what `gh` says now on the row of the service that follows it.
    func showGitHubSignInOnConnectors() {
        let signIn = githubSignIn
        let updated = connectors.map { $0.followingGitHub(signIn) }
        if updated != connectors { connectors = updated }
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

    func applyImportedDesignSystem(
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
        do {
            _ = try addAsset(from: url, category: "asset", to: ds.id)
        } catch {
            log("design_system", "Could not add asset '\(url.lastPathComponent)': \(error.localizedDescription)")
        }
    }

    /// Moves sign-ins that older versions saved into the shared vault. It reads and writes Keychain,
    /// so only the app calls it, not the command line.
    @discardableResult
    public func migrateLegacyConnectorTokens() -> LegacyConnectorTokenMigration.Outcome {
        let outcome = LegacyConnectorTokenMigration(registry: webConnectorRegistry, secretStore: secretStore)
            .run(configs: connectorConfigs)
        // The log names the services. It never holds a token.
        if !outcome.migrated.isEmpty {
            log("connector", "Moved saved sign-ins into the shared Keychain vault: \(outcome.migrated.joined(separator: ", ")).")
        }
        if !outcome.kept.isEmpty {
            log("connector", "Left older saved sign-ins where they are: \(outcome.kept.joined(separator: ", ")). Sign in again to replace them.")
        }
        return outcome
    }

    public func configureConnector(id: String, config: ConnectorOAuthConfig) {
        connectorConfigs[id] = config
        connectorSignInFailures[id] = nil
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

    /// `policy` widens the saved policy for this sign-in only.
    public func connectConnector(id: String, policy override: ProcessPolicy? = nil) {
        connectorAuthTask?.cancel()
        lastConnectorAuthResult = nil
        connectorSignInFailures[id] = nil
        authenticatingConnectorID = id
        lastConnectorStatus = "Opening browser to sign in to \(id)…"
        let svc = connectorService
        let cfg = connectorConfigs[id]
        let pol = override ?? policy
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
                self.lastConnectorAuthResult = res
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
                    self.connectorSignInFailures[id] = Self.keptSignInFailure(err)
                    self.lastConnectorStatus = err.errorDescription ?? "Authentication failed."
                    self.log("connector_error", self.lastConnectorStatus)
                }
            }
        }
    }

    /// The failure a service keeps showing until the next sign-in. Some leave nothing:
    /// a sign-in the person cancelled, and a setup the list already reads from what is saved.
    /// The message is shown and returned by tools, so credentials are taken out of it here.
    private static func keptSignInFailure(_ error: ConnectorError) -> ConnectorSignInFailure? {
        switch error {
        case .signInFailed(let code, _) where code == SignInFailure.cancelled.code:
            return nil
        case .signInFailed(let code, let message):
            return ConnectorSignInFailure(code: code, message: ToolLogRedactor.redact(text: message))
        case .authFailed(let message), .pkceFailed(let message):
            return ConnectorSignInFailure(code: "sign_in_failed", message: ToolLogRedactor.redact(text: message))
        case .policyDenied, .missingClientConfiguration, .importFailed:
            return nil
        }
    }

    /// Every service as the tools and the Connectors screen report it.
    public func connectorListEntries() -> [ConnectorListEntry] {
        let specs = Dictionary(
            webConnectorRegistry.loadProviderSpecs().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }
        )
        return connectors.map { record in
            ConnectorListEntry(
                record: record,
                needsOwnClientID: needsOwnClientID(specs[record.id]),
                signingIn: authenticatingConnectorID == record.id,
                lastFailure: connectorSignInFailures[record.id]
            )
        }
    }

    /// The rows of the Connectors screen, made from the same facts as `connectorListEntries()`.
    public func connectorRows() -> [ConnectorRow] {
        let specs = Dictionary(
            webConnectorRegistry.loadProviderSpecs().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }
        )
        return connectors.map { record in
            ConnectorRow(
                record: record,
                needsOwnClientID: needsOwnClientID(specs[record.id]),
                signingIn: authenticatingConnectorID == record.id,
                lastFailure: connectorSignInFailures[record.id],
                hasOldSignIn: secretStore.hasSecret(account: LegacyConnectorTokenMigration.legacyAccount(for: record.id)),
                signInAllowed: policy.allowsConnectorSignIn
            )
        }
    }

    /// True for a service the person added that has no OAuth client ID yet, so it cannot start a sign-in.
    public func connectorNeedsOwnClientID(_ id: String) -> Bool {
        needsOwnClientID(webConnectorRegistry.providerSpec(for: id))
    }

    private func needsOwnClientID(_ spec: ProviderSpec?) -> Bool {
        guard let spec else { return false }
        return LiveConnectorService.signInRoute(for: spec, config: connectorConfigs[spec.id]) == .needsOwnClient
    }

    /// Starts the sign-out from the Connectors screen. `signOut(ofConnector:)` does the work.
    public func disconnectConnector(id: String) {
        Task { await signOut(ofConnector: id) }
    }

    /// Signs out of every account of a service, on this Mac and at the service,
    /// and deletes a token an older version left in Keychain.
    @discardableResult
    public func signOut(ofConnector id: String) async -> [ConnectorSignOut] {
        connectorService.disconnect(connectorId: id, secretStore: secretStore)
        var signOuts: [ConnectorSignOut] = []
        for account in webConnectorRegistry.loadAccounts() where account.providerID == id {
            signOuts.append(await connectorService.signOut(account: account.accountHandleID))
        }
        connectorSignInFailures[id] = nil
        await refreshConnectorsAndStorageAsync()
        lastConnectorStatus = "Disconnected \(id)."
        log("connector", lastConnectorStatus)
        return signOuts
    }

    public func addCustomConnectorService(
        id: String,
        displayName: String,
        issuerURL: String,
        authorizeURL: String,
        tokenURL: String,
        scopes: [String],
        accountLabel: String?,
        clientId: String? = nil
    ) -> Result<String, Error> {
        do {
            let spec = try webConnectorRegistry.addCustomService(
                id: id,
                displayName: displayName,
                issuerURL: issuerURL,
                authorizeURL: authorizeURL,
                tokenURL: tokenURL,
                scopes: scopes,
                accountLabel: accountLabel
            )
            let trimmedClient = clientId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !trimmedClient.isEmpty || !authorizeURL.isEmpty || !tokenURL.isEmpty {
                connectorConfigs[spec.id] = ConnectorOAuthConfig(
                    clientId: trimmedClient.isEmpty ? nil : trimmedClient,
                    authorizeURL: authorizeURL.isEmpty ? nil : authorizeURL,
                    tokenURL: tokenURL.isEmpty ? nil : tokenURL,
                    scopes: scopes.isEmpty ? nil : scopes.joined(separator: " ")
                )
                persistSettings()
            }
            refreshConnectorsAndStorage()
            lastConnectorStatus = "Added custom service \(spec.displayName)."
            log("connector", lastConnectorStatus)
            return .success(spec.id)
        } catch {
            lastConnectorStatus = error.localizedDescription
            log("connector_error", lastConnectorStatus)
            return .failure(error)
        }
    }

    public func removeCustomConnectorService(id: String) {
        do {
            let removed = try webConnectorRegistry.removeCustomService(id: id)
            if removed {
                connectorConfigs.removeValue(forKey: id)
                secretStore.delete(account: "connector.\(id)")
                persistSettings()
                refreshConnectorsAndStorage()
                lastConnectorStatus = "Removed custom service \(id)."
                log("connector", lastConnectorStatus)
            }
        } catch {
            lastConnectorStatus = error.localizedDescription
            log("connector_error", lastConnectorStatus)
        }
    }

    public func linkConnectorAccount(providerID: String, label: String, authSource: String, makeDefault: Bool = true) {
        do {
            let rec = try webConnectorRegistry.linkAccount(providerID: providerID, label: label, authSource: authSource, makeDefault: makeDefault)
            refreshConnectorsAndStorage()
            lastConnectorStatus = "Linked account \(rec.label) for \(providerID)."
            log("connector", lastConnectorStatus)
        } catch {
            lastConnectorStatus = error.localizedDescription
            log("connector_error", lastConnectorStatus)
        }
    }

    public func setDefaultConnectorAccount(handleID: String) {
        do {
            try webConnectorRegistry.setDefaultAccount(handleID: handleID)
            refreshConnectorsAndStorage()
            lastConnectorStatus = "Updated default account."
            log("connector", lastConnectorStatus)
        } catch {
            lastConnectorStatus = error.localizedDescription
            log("connector_error", lastConnectorStatus)
        }
    }

    /// Starts the sign-out from the Connectors screen. `signOut(ofAccount:providerID:)` does the work.
    public func disconnectConnectorAccount(handleID: String, providerID: String) {
        Task { await signOut(ofAccount: handleID, providerID: providerID) }
    }

    /// Signs out of one account, on this Mac and at the service.
    @discardableResult
    public func signOut(ofAccount handleID: String, providerID: String) async -> ConnectorSignOut {
        let signOut = await connectorService.signOut(account: handleID)
        await refreshConnectorsAndStorageAsync()
        if signOut.outcome == .accountRecordNotRemoved {
            lastConnectorStatus = "The account for \(providerID) could not be removed."
            log("connector_error", lastConnectorStatus)
        } else {
            lastConnectorStatus = "Disconnected account for \(providerID)."
            log("connector", lastConnectorStatus)
        }
        return signOut
    }

    public func discoverOAuthService(url: String) async -> Result<OAuthDiscoverySummary, Error> {
        guard !policy.readOnlyDefault && policy.allowConnectorNetwork else {
            return .failure(ConnectorError.policyDenied("Enable Connector Network in Settings → CLI / MCP & Audit to run .well-known discovery."))
        }
        do {
            let summary = try await webConnectorRegistry.discoverOAuth(resourceOrIssuerURL: url)
            lastConnectorStatus = "Discovered OAuth endpoints for \(summary.issuer)."
            log("connector", lastConnectorStatus)
            return .success(summary)
        } catch {
            return .failure(error)
        }
    }

    @discardableResult
    public func searchMobbinReferences(query: String, platform: String = "web") async -> [MobbinScreenSummary] {
        mobbinSearchLoading = true
        mobbinSearchError = nil
        defer { mobbinSearchLoading = false }
        do {
            let results = try await mobbinBridge.searchScreens(query: query, platform: platform, limit: 12)
            mobbinSearchResults = results
            return results
        } catch {
            mobbinSearchResults = []
            mobbinSearchError = error.localizedDescription
            return []
        }
    }

    public func attachMobbinReference(_ screen: MobbinScreenSummary, targetScope: String) {
        let ref = DesignReferenceAttachment(
            id: "mobbin-\(screen.id)",
            source: "mobbin",
            title: "\(screen.appName) — \(screen.title)",
            urlOrPath: screen.imageURL ?? "https://mobbin.com/screens/\(screen.id)",
            notes: "Platform: \(screen.platformDisplay)",
            targetScope: targetScope,
            attachedAt: ISO8601DateFormatter().string(from: Date())
        )
        attachReference(ref)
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
        await syncStorage(system: ds, providerID: id, policy: policy)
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
        showGitHubSignInOnConnectors()
        async let accountsTask = githubService.listAuthAccounts()
        let userRes = await githubService.currentUser()
        self.githubAccounts = await accountsTask
        hasReadGitHubSignIn = true
        switch userRes {
        case .success(let login):
            self.githubUser = login
            self.githubSignInFailure = nil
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
            scheduleRepoRecommendationsRefresh()
        case .failure(let err):
            // `githubSignIn` says this once. It is not repeated as an error.
            self.githubUser = ""
            self.githubSignInFailure = err
            self.orgs = []
            self.availableRepos = []
        }
        isLoadingRepos = false
        isRefreshingGitHub = false
        showGitHubSignInOnConnectors()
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

    public func refreshOpenPRs(projectID: String? = nil) async {
        guard let pIdx = projectIndex(projectID) else { return }
        let repos = projects[pIdx].repos
        var changed = false
        for repo in repos {
            if case .success(let prs) = await githubService.listOpenPRs(fullName: repo.fullName),
               let currentIdx = projectIndex(projectID),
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

    public func inspectRepoDiffs(projectID: String? = nil) {
        guard let ds = designSystem(forProject: projectID),
              let pIdx = projectIndex(projectID) else { return }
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
            projects[pIdx].repos[rIdx].syncStatus = pendingSyncDiff(for: repo, designSystem: ds).summary
        }
        if metadataChanged {
            try? persistence.saveProjects(projects)
        }
        recomputeMultiRepoRippleNow()
    }

    public func previewDiff(for fullName: String, projectID: String? = nil) -> RepoDiffResult? {
        guard let ds = designSystem(forProject: projectID),
              let repo = project(projectID)?.repos.first(where: { $0.fullName.lowercased() == fullName.lowercased() }) else {
            return nil
        }
        return pendingSyncDiff(for: repo, designSystem: ds)
    }

    public func cloneAndLinkRepo(fullName: String, platformTarget: String? = nil, cloneParent: URL?, projectID: String? = nil) async -> Result<Void, GitHubServiceError> {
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
        linkGitHubRepo(fullName: fullName, platformTarget: platformTarget, cloneDestination: localPath, projectID: projectID)
        inspectRepoDiffs(projectID: projectID)
        return .success(())
    }

    public func createAndLinkGitHubRepo(
        owner: String,
        name: String,
        description: String,
        isPrivate: Bool,
        platformTarget: String? = nil,
        cloneParent: URL?,
        projectID: String? = nil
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
                cloneDestination: created.localURL?.path,
                projectID: projectID
            )
            inspectRepoDiffs(projectID: projectID)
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
        shouldClone: Bool,
        projectID: String? = nil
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
            localPath: finalURL.path,
            projectID: projectID
        )
        inspectRepoDiffs(projectID: projectID)
        return .success(())
    }

    public func redetectLinkedRepoStack(fullName: String, projectID: String? = nil) {
        guard let pIdx = projectIndex(projectID),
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
        inspectRepoDiffs(projectID: projectID)
    }

    public func syncRepo(_ fullName: String) async {
        guard let ds = projectDesignSystem,
              let pIdx = projects.firstIndex(where: { $0.id == activeProjectID }),
              let rIdx = projects[pIdx].repos.firstIndex(where: { $0.fullName == fullName }) else { return }
        let repo = projects[pIdx].repos[rIdx]
        let content = ds.tokenFileSync(for: repo).content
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

    public func refreshHarnesses() async {
        let snapshot = await harnessDiscovery.discover()
        self.detectedHarnessIDs = snapshot.detectedHarnessIDs
        self.configuredMcpServerNames = snapshot.configuredMcpServerNames
        self.providerGroups = snapshot.providerGroups
        self.ollamaReachable = snapshot.ollamaReachable
        self.routes = HarnessDetectorClient.computeRoutes(snapshot: snapshot, overrides: routeOverrides)

        if let chosen = selectedModel {
            // A saved short name such as `opus` becomes the model it stands for.
            selectedModelID = chosen.id
            if aiEffort.isEmpty {
                aiEffort = chosen.defaultEffort ?? chosen.effortValues.first ?? ""
            }
        } else if !assistantModelMenu.isEmpty {
            // Other models are reported and the chosen one is not, so it cannot answer: the Router picks.
            // No model is chosen for the person.
            selectedModelID = ""
            aiEffort = ""
        }
        // When no model is reported at all, a chosen model stays chosen: one failed probe must not undo the choice.

        log("harnesses", "Detected \(detectedHarnessIDs.count) harnesses, \(providerGroups.reduce(0) { $0 + $1.models.count }) models")
    }

    public func selectDesignSystem(id: String) {
        guard designSystems.contains(where: { $0.id == id }) else { return }
        activeDesignSystemID = id
        restoreLightModeForActiveDesignSystem()
        persistSettings()
        refreshComponentParity()
        loadReleasesForActiveSystem()
        latestUpstreamDriftReport = nil
        scheduleMultiRepoRippleRecompute()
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
            followsSharedAppearance: followsSharedAppearance,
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
            designSystemLightModeByID: designSystemLightModeByID,
            dismissedRepoRecommendationsByProject: dismissedRepoRecommendationsByProject,
            assistantConfig: assistantConfig,
            workspaceLayout: workspaceLayout,
            assistantScopePreference: assistantScopePreference
        )
        try? persistence.saveSettings(settings)
    }

    /// Makes one tool call one undo step, unless the operation recorded its own.
    func performUndoable<T: Sendable>(_ operation: @MainActor () async throws -> T) async rethrows -> T {
        let before = captureSnapshot()
        let depth = undoStack.count
        let result = try await operation()
        if undoStack.count == depth, captureSnapshot() != before {
            undoStack.append(before)
            redoStack.removeAll()
        }
        return result
    }

    private func captureSnapshot(appliedProposalID: String? = nil) -> Snapshot {
        var appliedStates: [String: Bool] = [:]
        for msg in messages {
            if let prop = msg.proposal {
                appliedStates[prop.id] = prop.applied
            }
        }
        return Snapshot(
            screen: screen,
            paletteID: paletteID,
            followsSharedAppearance: followsSharedAppearance,
            forgeAsset: currentForgeAsset,
            activeDesignSystem: activeDesignSystem,
            designSystems: designSystems,
            stagedRepoPatches: stagedRepoPatches,
            proposalAppliedStates: appliedStates,
            pendingAdherenceScanRepo: pendingAdherenceScanRepo,
            appliedProposalID: appliedProposalID,
            projects: projects
        )
    }

    func recordSnapshot(appliedProposalID: String? = nil) {
        undoStack.append(captureSnapshot(appliedProposalID: appliedProposalID))
        redoStack.removeAll()
    }

    private func restoreSnapshot(_ snap: Snapshot) {
        screen = snap.screen
        paletteID = snap.paletteID
        followsSharedAppearance = snap.followsSharedAppearance
        currentForgeAsset = snap.forgeAsset
        stagedRepoPatches = snap.stagedRepoPatches
        pendingAdherenceScanRepo = snap.pendingAdherenceScanRepo
        if projects != snap.projects {
            projects = snap.projects
            try? persistence.saveProjects(projects)
            refreshComponentParity()
            startWorkspaceWatcher()
        }

        if let savedDS = snap.activeDesignSystem {
            if let idx = designSystems.firstIndex(where: { $0.id == savedDS.id }) {
                activeDesignSystemID = savedDS.id
                if designSystems[idx] != savedDS {
                    designSystems[idx] = savedDS
                    _ = try? persistence.saveDesignSystem(savedDS)
                }
            } else {
                designSystems.append(savedDS)
                activeDesignSystemID = savedDS.id
                _ = try? persistence.saveDesignSystem(savedDS)
            }
        }

        for saved in snap.designSystems {
            guard let idx = designSystems.firstIndex(where: { $0.id == saved.id }), designSystems[idx] != saved else { continue }
            designSystems[idx] = saved
            _ = try? persistence.saveDesignSystem(saved)
        }

        for idx in messages.indices {
            if let propID = messages[idx].proposal?.id, let wasApplied = snap.proposalAppliedStates[propID] {
                messages[idx].proposal?.applied = wasApplied
            }
        }
        persistSettings()
        scheduleMultiRepoRippleRecompute()
    }

    public func resolvedDispatchTarget(for specialty: CapabilitySpecialty) -> ResolvedDispatchTarget {
        CapabilityDispatchResolver.resolveTarget(
            for: specialty,
            routes: routes,
            providerGroups: providerGroups,
            selectedModelID: selectedModelID
        )
    }

    public func designSystemSectionTitle(for index: Int) -> String {
        DesignSystemSection(navigationID: index).title
    }

    private func applyPaletteSilently(_ id: ThemePaletteID) {
        followsSharedAppearance = false
        paletteID = id
        persistSettings()
        _ = coreBridge.sendStdioCommand(["op": "theme", "theme_id": id.rawValue])
    }

    public func navigate(to target: StudioScreen) {
        guard target != screen else { return }
        recordSnapshot()
        if screen == .appDesigner && target != .appDesigner && !liveRepoBelongsToTool {
            stopLiveRepoPreview()
        }
        screen = target
        if !workspaceLayout.assistantPinned {
            aiDrawerOpen = false
        }
        if !workspaceLayout.mcpStreamPinned {
            isMcpStreamDrawerOpen = false
        }
        persistSettings()
        _ = coreBridge.sendStdioCommand(["op": "nav", "screen": target.coreSlug])
    }

    public func setPalette(_ id: ThemePaletteID) {
        guard id != paletteID || followsSharedAppearance else { return }
        recordSnapshot()
        applyPaletteSilently(id)
        log("theme", "Switched palette to \(id.rawValue)")
    }

    public func selectModel(_ model: DetectedModel) {
        selectedModelID = model.id
        aiEffort = model.defaultEffort ?? model.effortValues.first ?? ""
        persistSettings()
    }

    public func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(captureSnapshot(appliedProposalID: prev.appliedProposalID))
        restoreSnapshot(prev)
    }

    public func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(captureSnapshot(appliedProposalID: next.appliedProposalID))
        restoreSnapshot(next)
    }

    public func undoProposal(_ proposalID: String) {
        guard let msgIdx = messages.firstIndex(where: { $0.proposal?.id == proposalID }),
              messages[msgIdx].proposal?.applied == true else { return }
        if undoStack.last?.appliedProposalID == proposalID {
            undo()
            log("proposal", "Undid proposal \(proposalID)")
            return
        }
        if let snapIdx = undoStack.lastIndex(where: { $0.appliedProposalID == proposalID }) {
            let target = undoStack.remove(at: snapIdx)
            redoStack.append(captureSnapshot(appliedProposalID: proposalID))
            restoreSnapshot(target)
            log("proposal", "Undid proposal \(proposalID)")
        } else {
            recordSnapshot(appliedProposalID: proposalID)
            stagedRepoPatches.removeAll { $0.proposalID == proposalID }
            messages[msgIdx].proposal?.applied = false
            log("proposal", "Reverted proposal \(proposalID)")
        }
    }

    // MARK: - Asset Forge Generation

    public func generateForgeAsset(prompt: String) {
        performForgeAssetGeneration(prompt: prompt, recordUndoSnapshot: true)
    }

    /// Refines `base`, or the current asset when nil. The task ends with the saved asset.
    ///
    /// The asset on show is refined from the pass on show; any other asset from its whole.
    @discardableResult
    func performForgeAssetGeneration(
        prompt: String,
        recordUndoSnapshot: Bool,
        base: ForgeAsset? = nil,
        modelID requestedModelID: String? = nil
    ) -> Task<Result<ForgeAsset, ForgeGenerationError>, Never> {
        forgeTask?.cancel()
        let classified = CapabilityDispatchResolver.classify(prompt: prompt, screen: .assetForge)
        let specialty = classified.first(where: { $0 == .model3dSpatial || $0 == .mockup2dImage }) ?? .model3dSpatial
        let target = resolvedDispatchTarget(for: specialty)
        let modelID = requestedModelID ?? target.modelID
        let modelLabel = requestedModelID ?? target.modelLabel
        let attributionLabel = "\(modelLabel) · \(specialty.title)\(target.usedFallback ? " (fallback)" : "")"
        let palette = activePalette
        let existing = base ?? currentForgeAsset
        let fromPass = forgeFollowUpPass(for: existing)
        let generator = assetGenerator
        let activeDS = activeDesignSystem
        let lightMode = designSystemPreviewLightMode
        isForging = true
        forgeError = nil
        forgeDraft = nil
        forgeGeneration += 1
        lastForgeDraftNumber = 0
        activeForgePrompt = prompt
        activeForgeModelLabel = modelID.isEmpty ? "" : modelLabel
        log("asset_forge", "Generating '\(prompt)' via \(specialty.rawValue) -> \(modelID.isEmpty ? "default" : modelID)")

        let request = ForgeGenerationRequest(
            prompt: prompt, modelID: modelID, providerLabel: attributionLabel, palette: palette, currentAsset: existing,
            fromPass: fromPass, designSystem: activeDS, lightMode: lightMode
        )
        let generation = forgeGeneration
        let drafts = ForgeDraftCounter()
        let onDraft: @Sendable (ForgeDraft) -> Void = { [weak self] draft in
            let number = drafts.next()
            Task { @MainActor [weak self] in
                self?.takeForgeDraft(draft, number: number, ofGeneration: generation)
            }
        }
        let task = Task { [weak self] () -> Result<ForgeAsset, ForgeGenerationError> in
            let result = await generator.generate(request, onDraft: onDraft)
            if Task.isCancelled { return .failure(.cancelled) }
            return await MainActor.run {
                guard let self else { return .failure(.cancelled) }
                self.isForging = false
                let followsItsDraft = self.isShowingForgeDraft
                self.forgeDraft = nil
                switch result {
                case .success(var generated):
                    // History files use lowercase IDs; keep the same ID in memory.
                    let slug = PathValidator.slugify(generated.id)
                    if !slug.isEmpty { generated.id = slug }
                    if recordUndoSnapshot {
                        self.recordSnapshot()
                    }
                    if followsItsDraft {
                        // The draft was shown as the asset asks. The camera and the turn the person set since stay.
                        self.forgeDraftedAsset = ForgeDraftedAsset(assetID: generated.id, generation: generation)
                        self.currentForgeAsset = generated
                        self.forgeViewport.pass = .binding
                    } else {
                        self.showForgeAssetAsItAsks(generated)
                    }
                    self.forgeHistory.removeAll { $0.id == generated.id }
                    self.forgeHistory.insert(generated, at: 0)
                    do { try self.persistence.saveForgeAsset(generated) } catch {
                        self.log("asset_forge_error", "Could not save '\(generated.title)': \(error.localizedDescription)")
                    }
                    self.messages.append(AssistantMessage(
                        id: UUID().uuidString,
                        isUser: false,
                        author: modelLabel,
                        modelLabel: generated.providerLabel,
                        text: "\(generated.title) — \(generated.summary)",
                        proposal: nil
                    ))
                    self.log("asset_forge", "Displayed '\(generated.title)' (\(generated.kind.rawValue))")
                    return .success(generated)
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
                    return .failure(error)
                }
            }
        }
        forgeTask = task
        return task
    }

    public func cancelForge() {
        forgeTask?.cancel()
        forgeTask = nil
        forgeDraft = nil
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

    /// Puts an asset on show that the person did not pick from the history: a new one, or the one
    /// the app opens on. It is seen from its own camera and turns when it asks to. The view mode stays.
    private func showForgeAssetAsItAsks(_ asset: ForgeAsset?) {
        currentForgeAsset = asset
        forgeViewport.pass = .binding
        guard let scene = asset?.scene3d else { return }
        forgeViewport.camera = nil
        forgeViewport.turntable = scene.autoRotate
    }

    /// The 3D scene the viewport shows: the asset at the pass on show. At the last pass that is the
    /// generated scene as the asset's controls change it.
    /// While the answer for a new asset arrives, it is the draft of that asset, from its first part on.
    /// `nil` when there is no asset or it is shown as a 2D drawing.
    public var shownForgeScene: ForgeSceneSpec? {
        if let drafted = forgeDraft?.scene { return drafted }
        guard let asset = currentForgeAsset, asset.kind != .visual2d || asset.svgOrHtml == nil else { return nil }
        return asset.scene(at: forgeViewport.pass)
    }

    /// Looks at the current 3D asset from a fixed side.
    public func chooseForgeCamera(_ preset: ForgeCameraPreset) {
        forgeViewport.camera = preset
        forgeViewport.cameraChoices += 1
    }

    // MARK: - Bottom AI Assistant (All Screens)

    public func submitAssistantPrompt() {
        let prompt = aiInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        aiInput = ""
        aiDrawerOpen = true
        appDesigner.dockPanel = .assistant
        let priorHistory = assistantConfig.maxHistoryTurns > 0
            ? Array(messages.suffix(assistantConfig.maxHistoryTurns))
            : []
        let now = ConversationPersistenceStore.isoTimestamp()
        let messageID = UUID().uuidString
        let brief = activeDesignerBrief
        let feedback = activeDesignerEvents.last { $0.kind == .feedback }?.message
        messages.append(AssistantMessage(
            id: messageID,
            isUser: true,
            author: "You",
            modelLabel: selectedModelDisplay,
            text: prompt,
            proposal: nil,
            timestamp: now
        ))
        persistActiveConversationScope(autoTitleFrom: prompt)
        let turn = NativeConversationTurn(scope: effectiveConversationScope, threadID: activeAssistantThreadID, messageID: messageID)
        log("assistant", "Prompt via \(routerPicksModel ? AssistantModelMenu.autoID : selectedModelID) (\(executionMode.rawValue), \(assistantConfig.accessMode.rawValue)): \(prompt)")

        if screen == .assetForge, ForgePromptIntent.classify(prompt) == .generate {
            generateForgeAsset(prompt: prompt)
        } else {
            assistantTask?.cancel()
            isAssisting = true
            let engine = assistantEngine
            let specialties = screen == .assetForge
                ? [CapabilitySpecialty.uiDesignEye]
                : CapabilityDispatchResolver.classify(prompt: prompt, screen: screen)
            let targets = assistantTargets(for: specialties)
            let targetRuns = targets.map { modelRun(for: $0) }
            let primaryTarget = targets.first ?? resolvedDispatchTarget(for: .uiDesignEye)
            let currentProject = activeProject
            let designScope = assistantDesignScope
            let designSources = DesignSourceCatalog.connected(among: configuredMcpServerNames)
            let currentDS = assistantDesignSystem
            let sectionTitle = designSystemSectionTitle(for: designSystemSection)
            let lightMode = designSystemPreviewLightMode
            let selectedRepo: LinkedRepo? = {
                if let previewName = selectedPreviewRepoFullName,
                   let matched = currentProject?.repos.first(where: { $0.fullName.lowercased() == previewName.lowercased() }) {
                    return matched
                }
                return currentProject?.repos.first
            }()
            let resolvedWorkingDir: URL? = {
                guard assistantConfig.inheritActiveRepoCwd else { return nil }
                if let local = selectedRepo?.localPath, !local.isEmpty,
                   FileManager.default.fileExists(atPath: local) {
                    return URL(fileURLWithPath: local, isDirectory: true)
                }
                if let firstCloned = currentProject?.repos.first(where: {
                    if let p = $0.localPath, !p.isEmpty { return FileManager.default.fileExists(atPath: p) }
                    return false
                }), let local = firstCloned.localPath {
                    return URL(fileURLWithPath: local, isDirectory: true)
                }
                if let ds = currentDS {
                    let bundleURL = persistence.bundleDirectoryURL(for: ds.id)
                    if FileManager.default.fileExists(atPath: bundleURL.path) {
                        return bundleURL
                    }
                }
                return nil
            }()
            let activeConfig = assistantConfig
            var driftFindings = (currentProject?.repos ?? []).compactMap { repo -> String? in
                let lower = repo.syncStatus.lowercased()
                if lower.contains("diff") || lower.contains("drift") || lower.contains("new file")
                    || lower.contains("changed") || lower.contains("undetected") || lower.contains("blocked") {
                    return "\(repo.fullName): \(repo.syncStatus)"
                }
                return nil
            }
            for (repoName, report) in adherenceReportsByRepo.sorted(by: { $0.key < $1.key }) where report.violationCount > 0 {
                let sample = report.violations.prefix(5).map { "\($0.location) \($0.category.rawValue)=\($0.foundValue)" }.joined(separator: ", ")
                driftFindings.append("\(repoName): \(report.violationCount) adherence violations (\(sample))")
            }
            let currentRoutes = routes
            var references = discoveredClaudeSystems.map(\.name)
            if let ds = currentDS {
                for ref in ds.references {
                    references.append("\(ref.title) [\(ref.source)] (\(ref.targetScope)): \(ref.urlOrPath)")
                }
            }
            let currentPalette = activePalette
            let currentScreen = screen
            let mode = executionMode
            let placeholderID = UUID().uuidString
            let placeholderStart = Date()
            activeTextStreamer?.cancel()
            let streamer = SmoothTextStreamer { [weak self] chunk in
                guard let self, let idx = self.messages.firstIndex(where: { $0.id == placeholderID }) else { return }
                self.messages[idx].text.append(chunk)
                self.messages[idx].streamState = "streaming"
                self.messages[idx].isStreaming = true
            }
            activeTextStreamer = streamer
            activeStreamingMessageID = placeholderID
            messages.append(AssistantMessage(
                id: placeholderID,
                isUser: false,
                author: primaryTarget.modelLabel,
                modelLabel: "\(primaryTarget.modelLabel) · \(mode.label)",
                text: "",
                timestamp: ConversationPersistenceStore.isoTimestamp(),
                isStreaming: true,
                streamState: "thinking"
            ))

            let handleStreamEvent: @Sendable (FerroAssistantStreamEvent) -> Void = { [weak self] ev in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.applyLiveStreamEvent(ev, messageID: placeholderID, startedAt: placeholderStart)
                }
            }

            assistantTask = Task { [weak self] in
                if mode == .autoParallel && targets.count > 1 {
                    let orderedResults = await withTaskGroup(
                        of: (Int, ResolvedDispatchTarget, Result<AssistantReply, AssistantError>).self,
                        returning: [(Int, ResolvedDispatchTarget, Result<AssistantReply, AssistantError>)].self
                    ) { group in
                        for (index, target) in targets.enumerated() {
                            var scoped = AssistantContext(
                                screen: currentScreen,
                                executionMode: mode,
                                palette: currentPalette,
                                project: currentProject,
                                designSystem: currentDS,
                                designSystemSectionTitle: sectionTitle,
                                designSystemLightMode: lightMode,
                                selectedRepo: selectedRepo,
                                driftFindings: driftFindings,
                                routes: currentRoutes,
                                routedSpecialty: target.specialty,
                                references: references,
                                accessMode: activeConfig.accessMode,
                                workingDirectory: resolvedWorkingDir,
                                conversationHistory: priorHistory,
                                timeoutSeconds: TimeInterval(activeConfig.timeoutSeconds)
                            )
                            scoped.designerBrief = brief
                            scoped.designerFeedback = feedback
                            scoped.designScope = designScope
                            scoped.designSources = designSources
                            scoped.modelRun = targetRuns[index]
                            let ctx = scoped
                            group.addTask { [weak self] in
                                // Only the lead route gets tools and live streaming, so parallel routes can't repeat a change or interleave tokens.
                                guard let self else { return (index, target, .failure(.cancelled)) }
                                let res = index == 0
                                    ? await self.respondUsingTools(
                                        engine: engine,
                                        prompt: prompt,
                                        target: target,
                                        context: ctx,
                                        onStreamEvent: handleStreamEvent
                                    )
                                    : await engine.respond(prompt: prompt, modelID: target.modelID, modelLabel: target.modelLabel, context: ctx)
                                return (index, target, res)
                            }
                        }
                        var collected: [(Int, ResolvedDispatchTarget, Result<AssistantReply, AssistantError>)] = []
                        for await item in group {
                            collected.append(item)
                        }
                        return collected.sorted { $0.0 < $1.0 }
                    }
                    if Task.isCancelled { return }
                    await MainActor.run {
                        guard let self else { return }
                        self.activeTextStreamer?.flush()
                        self.activeTextStreamer = nil
                        self.activeStreamingMessageID = nil
                        self.isAssisting = false
                        if self.finishBackgroundConversation(turn, results: orderedResults.map({ $0.2 })) { return }
                        var proposalIDsToAutoApply: [String] = []
                        for (idx, item) in orderedResults.enumerated() {
                            let (_, target, result) = item
                            let tag = target.specialty.title
                            let fallbackSuffix = target.usedFallback ? " (fallback)" : ""
                            let replyNow = ConversationPersistenceStore.isoTimestamp()
                            let shouldAutoApplyBase = (self.assistantConfig.accessMode == .unrestricted || self.assistantConfig.autoApplyProposals)
                                && mode == .autoParallel
                                && self.assistantConfig.accessMode != .readOnly
                            switch result {
                            case .success(let reply):
                                var prop = reply.proposal
                                if prop != nil && (prop?.capabilityTag == nil || prop?.capabilityTag?.isEmpty == true) {
                                    prop?.capabilityTag = tag
                                }
                                let shouldAutoApply = shouldAutoApplyBase && prop != nil
                                let attributedLabel = "\(reply.modelLabel) · \(tag)\(fallbackSuffix)\(shouldAutoApply ? " · Auto-applied" : "")"
                                if shouldAutoApply, let pid = prop?.id {
                                    proposalIDsToAutoApply.append(pid)
                                }
                                if idx == 0, let pIdx = self.messages.firstIndex(where: { $0.id == placeholderID }) {
                                    self.messages[pIdx].author = target.modelLabel
                                    self.messages[pIdx].modelLabel = attributedLabel
                                    self.messages[pIdx].text = reply.text
                                    self.messages[pIdx].proposal = prop
                                    self.messages[pIdx].toolTraces = reply.toolTraces
                                    self.messages[pIdx].latencyMs = reply.latencyMs
                                    self.messages[pIdx].isStreaming = false
                                    self.messages[pIdx].streamState = "complete"
                                } else {
                                    self.messages.append(AssistantMessage(
                                        id: UUID().uuidString,
                                        isUser: false,
                                        author: target.modelLabel,
                                        modelLabel: attributedLabel,
                                        text: reply.text,
                                        proposal: prop,
                                        timestamp: replyNow,
                                        toolTraces: reply.toolTraces,
                                        latencyMs: reply.latencyMs
                                    ))
                                }
                            case .failure(let err):
                                let msg = err.errorDescription ?? "Assistant request failed."
                                if idx == 0, let pIdx = self.messages.firstIndex(where: { $0.id == placeholderID }) {
                                    self.messages[pIdx].author = target.modelLabel
                                    self.messages[pIdx].modelLabel = "Error · \(tag)"
                                    self.messages[pIdx].text = msg
                                    self.messages[pIdx].errorMessage = msg
                                    self.messages[pIdx].isStreaming = false
                                    self.messages[pIdx].streamState = "error"
                                } else {
                                    self.messages.append(AssistantMessage(
                                        id: UUID().uuidString,
                                        isUser: false,
                                        author: target.modelLabel,
                                        modelLabel: "Error · \(tag)",
                                        text: msg,
                                        proposal: nil,
                                        timestamp: replyNow,
                                        streamState: "error",
                                        errorMessage: msg
                                    ))
                                }
                                self.log("assistant_error", "[\(tag)] \(msg)")
                            }
                        }
                        for pid in proposalIDsToAutoApply {
                            self.applyProposal(pid)
                        }
                        self.persistActiveConversationScope()
                    }
                } else {
                    var ctx = AssistantContext(
                        screen: currentScreen,
                        executionMode: mode,
                        palette: currentPalette,
                        project: currentProject,
                        designSystem: currentDS,
                        designSystemSectionTitle: sectionTitle,
                        designSystemLightMode: lightMode,
                        selectedRepo: selectedRepo,
                        driftFindings: driftFindings,
                        routes: currentRoutes,
                        routedSpecialty: primaryTarget.specialty,
                        references: references,
                        accessMode: activeConfig.accessMode,
                        workingDirectory: resolvedWorkingDir,
                        conversationHistory: priorHistory,
                        timeoutSeconds: TimeInterval(activeConfig.timeoutSeconds)
                    )
                    ctx.designerBrief = brief
                    ctx.designerFeedback = feedback
                    ctx.designScope = designScope
                    ctx.designSources = designSources
                    guard let self else { return }
                    let result = await self.respondUsingTools(
                        engine: engine,
                        prompt: prompt,
                        target: primaryTarget,
                        context: ctx,
                        onStreamEvent: handleStreamEvent
                    )
                    if Task.isCancelled { return }
                    await MainActor.run {
                        self.activeTextStreamer?.flush()
                        self.activeTextStreamer = nil
                        self.activeStreamingMessageID = nil
                        self.isAssisting = false
                        if self.finishBackgroundConversation(turn, results: [result]) { return }
                        let tag = primaryTarget.specialty.title
                        let fallbackSuffix = primaryTarget.usedFallback ? " (fallback)" : ""
                        let replyNow = ConversationPersistenceStore.isoTimestamp()
                        switch result {
                        case .success(let reply):
                            var prop = reply.proposal
                            if prop != nil && (prop?.capabilityTag == nil || prop?.capabilityTag?.isEmpty == true) {
                                prop?.capabilityTag = mode == .director ? "Director · \(tag)" : tag
                            }
                            let shouldAutoApply = (self.assistantConfig.accessMode == .unrestricted || self.assistantConfig.autoApplyProposals)
                                && mode == .autoParallel
                                && self.assistantConfig.accessMode != .readOnly
                                && prop != nil
                            let attributedLabel = "\(reply.modelLabel) · \(tag)\(fallbackSuffix)\(shouldAutoApply ? " · Auto-applied" : "")"
                            if let pIdx = self.messages.firstIndex(where: { $0.id == placeholderID }) {
                                self.messages[pIdx].author = primaryTarget.modelLabel
                                self.messages[pIdx].modelLabel = attributedLabel
                                self.messages[pIdx].text = reply.text
                                self.messages[pIdx].proposal = prop
                                self.messages[pIdx].toolTraces = reply.toolTraces
                                self.messages[pIdx].latencyMs = reply.latencyMs
                                self.messages[pIdx].isStreaming = false
                                self.messages[pIdx].streamState = "complete"
                            } else {
                                self.messages.append(AssistantMessage(
                                    id: UUID().uuidString,
                                    isUser: false,
                                    author: primaryTarget.modelLabel,
                                    modelLabel: attributedLabel,
                                    text: reply.text,
                                    proposal: prop,
                                    timestamp: replyNow,
                                    toolTraces: reply.toolTraces,
                                    latencyMs: reply.latencyMs
                                ))
                            }
                            if shouldAutoApply, let pid = prop?.id {
                                self.applyProposal(pid)
                            }
                        case .failure(let err):
                            let msg = err.errorDescription ?? "Assistant request failed."
                            if let pIdx = self.messages.firstIndex(where: { $0.id == placeholderID }) {
                                self.messages[pIdx].author = primaryTarget.modelLabel
                                self.messages[pIdx].modelLabel = "Error · \(tag)"
                                self.messages[pIdx].text = msg
                                self.messages[pIdx].errorMessage = msg
                                self.messages[pIdx].isStreaming = false
                                self.messages[pIdx].streamState = "error"
                            } else {
                                self.messages.append(AssistantMessage(
                                    id: UUID().uuidString,
                                    isUser: false,
                                    author: primaryTarget.modelLabel,
                                    modelLabel: "Error · \(tag)",
                                    text: msg,
                                    proposal: nil,
                                    timestamp: replyNow,
                                    streamState: "error",
                                    errorMessage: msg
                                ))
                            }
                            self.log("assistant_error", msg)
                        }
                        self.persistActiveConversationScope()
                    }
                }
            }
        }
    }

    private func applyLiveStreamEvent(_ ev: FerroAssistantStreamEvent, messageID: String, startedAt: Date) {
        guard let idx = messages.firstIndex(where: { $0.id == messageID }),
              messages[idx].isStreaming else { return }
        switch ev.kind {
        case .thinkingDelta:
            var existing = messages[idx].thinkingText ?? ""
            existing.append(ev.delta)
            messages[idx].thinkingText = existing
            messages[idx].thinkingMs = max(0, Int(Date().timeIntervalSince(startedAt) * 1000.0))
            if messages[idx].text.isEmpty {
                messages[idx].streamState = "thinking"
            }
        case .textDelta:
            if activeStreamingMessageID == messageID, let streamer = activeTextStreamer {
                streamer.enqueue(ev.delta)
            } else {
                messages[idx].text.append(ev.delta)
                messages[idx].streamState = "streaming"
            }
        case .toolStart:
            let traceID = ev.toolId.isEmpty ? UUID().uuidString : ev.toolId
            messages[idx].toolTraces.append(AssistantToolTrace(
                id: traceID,
                toolName: ev.toolName,
                status: "running",
                durationMs: 0,
                inputJSON: ev.toolInputJSON,
                outputJSON: ""
            ))
        case .toolResult:
            if let tIdx = messages[idx].toolTraces.firstIndex(where: { $0.id == ev.toolId }) {
                messages[idx].toolTraces[tIdx] = AssistantToolTrace(
                    id: ev.toolId,
                    toolName: ev.toolName,
                    status: ev.toolStatus,
                    durationMs: Int(ev.durationMs),
                    inputJSON: messages[idx].toolTraces[tIdx].inputJSON,
                    outputJSON: ev.toolOutputJSON
                )
            }
        default:
            break
        }
    }

    public func cancelAssistant() {
        cancelForge()
        resolveToolApproval(approved: false)
        activeTextStreamer?.flush()
        activeTextStreamer = nil
        if let activeID = activeStreamingMessageID,
           let idx = messages.firstIndex(where: { $0.id == activeID }) {
            messages[idx].isStreaming = false
            messages[idx].streamState = "cancelled"
            persistActiveConversationScope()
        }
        activeStreamingMessageID = nil
        assistantTask?.cancel()
        assistantTask = nil
        isAssisting = false
    }

    public func clearAssistantThread() {
        do {
            try conversationStore.updateArchive(for: effectiveConversationScope) { archive in
                if let index = archive.threads.firstIndex(where: { $0.id == activeAssistantThreadID }) {
                    archive.retireThread(at: index, delete: false)
                }
            }
            forgeError = nil
            loadConversationsForEffectiveScope()
        } catch {
            log("assistant_error", error.localizedDescription)
        }
    }

    public func setAssistantMessageFeedback(messageID: String, feedback: String?) {
        guard let idx = messages.firstIndex(where: { $0.id == messageID }) else { return }
        messages[idx].feedback = feedback
        persistActiveConversationScope()
    }

    public func exportActiveAssistantThreadMarkdown() -> String {
        let title = activeAssistantThread?.title ?? "Conversation Transcript"
        let mapped = messages.map { msg -> FerroChatMessage in
            let role: FerroChatRole = msg.isUser ? .user : .assistant
            let traces = msg.toolTraces.map { trace in
                FerroChatToolTrace(
                    id: trace.id,
                    toolName: trace.toolName,
                    status: FerroToolStatus.parse(trace.status),
                    durationMs: UInt32(max(0, trace.durationMs)),
                    inputJSON: trace.inputJSON,
                    outputJSON: trace.outputJSON
                )
            }
            let cites = msg.citations.map { cite in
                FerroCitationItem(
                    id: cite.id,
                    index: UInt32(max(0, cite.index)),
                    label: cite.label,
                    sourcePath: cite.sourcePath,
                    excerpt: cite.excerpt,
                    url: cite.url ?? ""
                )
            }
            return FerroChatMessage(
                id: msg.id,
                role: role,
                author: msg.author.isEmpty ? msg.modelLabel : msg.author,
                timestamp: msg.timestamp ?? "",
                bodyMarkdown: msg.text,
                modelLabel: msg.modelLabel,
                thinkingMarkdown: msg.thinkingText ?? "",
                toolCalls: traces,
                citations: cites,
                latencyMs: UInt32(max(0, msg.latencyMs ?? 0))
            )
        }
        return FerroChatThreadReducer.exportMarkdown(title: title, messages: mapped)
    }

    public func regenerateAssistantMessage(messageID: String) {
        guard let idx = messages.firstIndex(where: { $0.id == messageID }) else { return }
        // Find the most recent user message at or before this assistant reply.
        guard let userMsg = messages[...idx].last(where: { $0.isUser }) else { return }
        aiInput = userMsg.text
        submitAssistantPrompt()
    }

    /// Executes Designer assistant slash commands directly or turns them into a scoped prompt.
    public func handleAssistantSlashCommand(_ rawCommand: String) {
        let cmd = rawCommand.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        aiDrawerOpen = true
        switch cmd {
        case "/clear":
            clearAssistantThread()
            aiInput = ""
        case "/components":
            navigate(to: .designSystem)
            designSystemSection = DesignSystemSection.components.rawValue
            aiInput = ""
        case "/audit":
            aiInput = "Audit the active design system contrast, guardrails, and any linked repository drift."
            submitAssistantPrompt()
        case "/design-page":
            startDesignPageRun()
        case "/palette":
            let names = ThemePaletteID.allCases.map { "`\($0.rawValue)`" }.joined(separator: ", ")
            aiInput = ""
            postStudioNotice("Available palettes: \(names)\n\nAsk me to switch to any palette, or use the Design System dropdown.")
        case "/help":
            let count = StudioCapabilityCatalog.allDescriptors.count
            aiInput = ""
            postStudioNotice("""
                ### Assistant commands
                - `/design-page` — Design the page on show with the design system's components
                - `/audit` — Audit active design system contrast and linked repo drift
                - `/components` — Jump to the active Design System components section
                - `/palette` — List available studio palettes
                - `/clear` — Clear the active conversation thread
                - `/help` — Show available slash commands

                **Tool parity:** \(count) studio capabilities are available directly in chat and via MCP.
                """)
        default:
            break
        }
    }

    // MARK: - Persisted Per-Project & Global Conversation Threads

    public func loadConversationsForEffectiveScope() {
        let scope = effectiveConversationScope
        var archive = conversationStore.loadArchive(for: scope)
        persistedConversationIDs = Set(archive.threads.map(\.id))
        let active = ConversationPersistenceStore.ensureActiveThread(in: &archive, scope: scope)
        assistantThreads = archive.threads
        activeAssistantThreadID = active.id
        messages = active.messages
    }

    public func persistActiveConversationScope(autoTitleFrom firstPrompt: String? = nil) {
        do {
            try saveNativeConversation(firstPrompt: firstPrompt)
        } catch {
            log("assistant_error", error.localizedDescription)
        }
    }

    public func setAssistantScopePreference(_ pref: AssistantScopePreference) {
        guard pref != assistantScopePreference else { return }
        persistActiveConversationScope()
        assistantScopePreference = pref
        persistSettings()
        loadConversationsForEffectiveScope()
        log("assistant", "Switched conversation scope to \(effectiveConversationScopeLabel)")
    }

    @discardableResult
    public func createAssistantThread(title: String = "New conversation") -> AssistantThread {
        persistActiveConversationScope()
        let scope = effectiveConversationScope
        let now = ConversationPersistenceStore.isoTimestamp()
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let thread = AssistantThread(
            id: UUID().uuidString,
            title: trimmed.isEmpty ? "New conversation" : trimmed,
            scope: scope,
            createdAt: now,
            updatedAt: now,
            messages: []
        )
        assistantThreads.insert(thread, at: 0)
        activeAssistantThreadID = thread.id
        messages = []
        persistActiveConversationScope()
        return thread
    }

    public func selectAssistantThread(id: String) {
        guard id != activeAssistantThreadID,
              let target = assistantThreads.first(where: { $0.id == id }) else { return }
        persistActiveConversationScope()
        activeAssistantThreadID = target.id
        messages = target.messages
        persistActiveConversationScope()
    }

    public func deleteAssistantThread(id: String) {
        do {
            try conversationStore.updateArchive(for: effectiveConversationScope) { archive in
                if let index = archive.threads.firstIndex(where: { $0.id == id }) {
                    archive.retireThread(at: index, delete: true)
                }
            }
            loadConversationsForEffectiveScope()
        } catch {
            log("assistant_error", error.localizedDescription)
        }
    }

    // MARK: - Assistant Autonomy Config & Dockable/Resizable Layout

    public func updateAssistantConfig(_ config: AssistantExecutionConfig) {
        assistantConfig = AssistantExecutionConfig(
            accessMode: config.accessMode,
            autoApplyProposals: config.autoApplyProposals,
            inheritActiveRepoCwd: config.inheritActiveRepoCwd,
            timeoutSeconds: config.timeoutSeconds,
            maxHistoryTurns: config.maxHistoryTurns
        )
        persistSettings()
        log("assistant", "Updated assistant access config (mode=\(assistantConfig.accessMode.rawValue), autoApply=\(assistantConfig.autoApplyProposals), cwd=\(assistantConfig.inheritActiveRepoCwd), timeout=\(assistantConfig.timeoutSeconds)s)")
    }

    public func setAssistantDockEdge(_ edge: AssistantDockEdge) {
        workspaceLayout.assistantDockEdge = edge
        if edge != .bottom {
            aiDrawerOpen = true
        }
        persistSettings()
    }

    public func toggleAssistantPinned() {
        workspaceLayout.assistantPinned.toggle()
        persistSettings()
    }

    public func toggleMcpStreamPinned() {
        workspaceLayout.mcpStreamPinned.toggle()
        persistSettings()
    }

    public func updateWorkspaceLayout(_ layout: WorkspaceLayoutState) {
        workspaceLayout = layout
        persistSettings()
    }

    public func resetWorkspaceLayout() {
        workspaceLayout = WorkspaceLayoutState()
        persistSettings()
        log("layout", "Reset dock positions and panel splitter sizes to defaults")
    }

    public func applyProposal(_ proposalID: String) {
        guard let idx = messages.firstIndex(where: { $0.proposal?.id == proposalID }),
              var prop = messages[idx].proposal,
              !prop.applied else { return }

        recordSnapshot(appliedProposalID: proposalID)

        if !prop.actions.isEmpty {
            var forgePromptToRun: String? = nil
            for action in prop.actions {
                switch action {
                case .setPalette(let target):
                    applyPaletteSilently(target)
                case .updateToken(let name, let darkValue, let lightValue):
                    applyTokenUpdate(name: name, darkValue: darkValue, lightValue: lightValue)
                case .upsertComponent(let spec):
                    upsertComponent(spec)
                case .triggerAssetForge(let prompt):
                    forgePromptToRun = prompt
                case .runAdherenceScan(let repoFullName):
                    let targetName = repoFullName ?? activeProject?.repos.first?.fullName
                    pendingAdherenceScanRepo = targetName ?? "all"
                    if let targetName, !targetName.isEmpty, targetName != "all" {
                        _ = scanRepoAdherence(fullName: targetName)
                    } else {
                        _ = scanAllProjectReposAdherence()
                    }
                    log("adherence_scan", "Scanned adherence for \(pendingAdherenceScanRepo ?? "all")")
                case .stageRepoPatch(let repoFullName, let relativePath, let summary, let patchContent):
                    let patch = StagedRepoPatch(
                        proposalID: proposalID,
                        repoFullName: repoFullName,
                        relativePath: relativePath,
                        summary: summary,
                        patchContent: patchContent
                    )
                    stagedRepoPatches.append(patch)
                    log("repo_patch", "Staged patch for \(repoFullName):\(relativePath)")
                case .linkRecommendedRepos(let fullNames):
                    quickAddRecommendedRepos(fullNames)
                }
            }
            if let forgePromptToRun {
                performForgeAssetGeneration(prompt: forgePromptToRun, recordUndoSnapshot: false)
            }
        } else {
            if let target = prop.targetPalette {
                applyPaletteSilently(target)
            }
            if !prop.tokenUpdates.isEmpty {
                for (name, val) in prop.tokenUpdates {
                    applyTokenUpdate(name: name, darkValue: val, lightValue: nil)
                }
            }
        }

        prop.applied = true
        messages[idx].proposal = prop
        scheduleMultiRepoRippleRecompute()
        log("proposal", "Applied proposal '\(prop.title)'")
    }

    private func applyTokenUpdate(name: String, darkValue: String?, lightValue: String?) {
        guard let dsIdx = designSystems.firstIndex(where: { $0.id == activeDesignSystemID }) else { return }
        if let darkValue {
            if let tIdx = designSystems[dsIdx].tokens.firstIndex(where: { $0.name == name }) {
                designSystems[dsIdx].tokens[tIdx].value = darkValue
            } else {
                designSystems[dsIdx].tokens.append(DesignToken(
                    tier: .semantic,
                    name: name,
                    dtcgType: darkValue.hasPrefix("#") ? "color" : "dimension",
                    value: darkValue
                ))
            }
            if designSystems[dsIdx].darkTokenOverrides[name] != nil {
                designSystems[dsIdx].darkTokenOverrides[name] = darkValue
            }
        }
        if let lightValue {
            designSystems[dsIdx].lightTokenOverrides[name] = lightValue
        }
        _ = try? persistence.saveDesignSystem(designSystems[dsIdx])
    }

    private func upsertComponent(_ spec: ComponentSpec) {
        guard let dsIdx = designSystems.firstIndex(where: { $0.id == activeDesignSystemID }) else { return }
        if let cIdx = designSystems[dsIdx].components.firstIndex(where: { $0.name.lowercased() == spec.name.lowercased() }) {
            designSystems[dsIdx].components[cIdx] = spec
        } else {
            designSystems[dsIdx].components.append(spec)
        }
        _ = try? persistence.saveDesignSystem(designSystems[dsIdx])
    }

    // MARK: - Design Adherence Scanner & Live Repo Preview

    @discardableResult
    public func scanRepoAdherence(fullName: String, projectID: String? = nil) -> RepoAdherenceReport? {
        guard let ds = designSystem(forProject: projectID),
              let repo = project(projectID)?.repos.first(where: { $0.fullName.lowercased() == fullName.lowercased() }),
              let localPath = repo.localPath, !localPath.isEmpty else {
            return nil
        }
        isScanningAdherence = true
        defer { isScanningAdherence = false }

        var baselines = persistence.loadAdherenceBaselines()
        let key = repo.fullName.lowercased()
        let prevBaseline = baselines[key]
        let expected = repo.syncPath.isEmpty
            ? nil
            : ds.expectedTokenFileContent(platformTarget: repo.platformTarget, syncPath: repo.syncPath)
        let report = DesignAdherenceScanner.scan(
            repo: repo,
            designSystem: ds,
            expectedSyncedContent: expected,
            previousBaseline: prevBaseline
        )
        adherenceReportsByRepo[repo.fullName] = report
        // Monotonic ratchet: persist downward improvements only.
        let tightened = prevBaseline.map { min($0, report.violationCount) } ?? report.violationCount
        if baselines[key] != tightened {
            baselines[key] = tightened
            try? persistence.saveAdherenceBaselines(baselines)
        }
        log("adherence", "Scanned \(repo.fullName): \(report.violationCount) violations across \(report.scannedFiles) files (baseline \(report.baselineCount), delta \(report.delta))")
        return report
    }

    @discardableResult
    public func scanAllProjectReposAdherence(projectID: String? = nil) -> [RepoAdherenceReport] {
        guard let proj = project(projectID) else { return [] }
        var out: [RepoAdherenceReport] = []
        for repo in proj.repos where repo.localPath != nil && !(repo.localPath?.isEmpty ?? true) {
            if let report = scanRepoAdherence(fullName: repo.fullName, projectID: projectID) {
                out.append(report)
            }
        }
        return out
    }

    public func previewDriftPatch(for fullName: String) -> RepoDriftPatch? {
        guard let ds = projectDesignSystem,
              let repo = activeProject?.repos.first(where: { $0.fullName.lowercased() == fullName.lowercased() }) else {
            return nil
        }
        let report = adherenceReportsByRepo[repo.fullName] ?? scanRepoAdherence(fullName: repo.fullName)
        guard let report else { return nil }
        return RepoDriftPatchBuilder.buildPatch(repo: repo, report: report, designSystem: ds)
    }

    public func scheduleMultiRepoRippleRecompute(delayMs: UInt64 = 250) {
        rippleTask?.cancel()
        isRecomputingRipple = true
        rippleTask = Task { [weak self] in
            if delayMs > 0 {
                try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
            }
            if Task.isCancelled { return }
            await MainActor.run { [weak self] in
                self?.recomputeMultiRepoRippleNow()
            }
        }
    }

    public func recomputeMultiRepoRippleNow() {
        defer { isRecomputingRipple = false }
        guard let ds = projectDesignSystem,
              let pIdx = projects.firstIndex(where: { $0.id == activeProjectID }) else {
            rippleSummary = MultiRepoRippleSummary()
            return
        }
        var affected: [RepoDiffResult] = []
        var totalLines = 0
        for rIdx in projects[pIdx].repos.indices {
            let repo = projects[pIdx].repos[rIdx]
            let diff = pendingSyncDiff(for: repo, designSystem: ds)
            projects[pIdx].repos[rIdx].syncStatus = diff.summary
            if diff.hasChanges {
                affected.append(diff)
                totalLines += diff.changedLines
            }
            if let localPath = repo.localPath, !localPath.isEmpty,
               adherenceReportsByRepo[repo.fullName] != nil {
                _ = scanRepoAdherence(fullName: repo.fullName)
            }
        }
        // Each repository's status is against its project's system. The ripple is about edits to
        // the open system, which reach these repositories only when the project follows it.
        rippleSummary = openSystemReachesProjectRepos
            ? MultiRepoRippleSummary(affectedRepos: affected, totalChangedLines: totalLines)
            : MultiRepoRippleSummary()
    }

    public func openBatchSyncPRs(repoFullNames: [String], projectID: String? = nil) async -> [BatchSyncOutcome] {
        var uniqueNames: [String] = []
        var seen = Set<String>()
        for raw in repoFullNames {
            let key = raw.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                uniqueNames.append(raw)
            }
        }
        guard let ds = designSystem(forProject: projectID),
              let targetID = project(projectID)?.id else {
            return uniqueNames.map { BatchSyncOutcome(repoFullName: $0, error: "No active project or design system.", succeeded: false) }
        }

        var outcomes: [BatchSyncOutcome] = []
        var anySucceeded = false
        for targetName in uniqueNames {
            guard let pIdx = projectIndex(targetID),
                  let rIdx = projects[pIdx].repos.firstIndex(where: { $0.fullName.lowercased() == targetName.lowercased() }) else {
                outcomes.append(BatchSyncOutcome(repoFullName: targetName, error: "Repository not linked in active project.", succeeded: false))
                continue
            }
            let repo = projects[pIdx].repos[rIdx]
            let content = ds.tokenFileSync(for: repo).content
            let res = await githubService.createSyncPR(repo: repo, designSystem: ds, exportedContent: content, policy: policy)
            // The project list may have changed while the request ran.
            var updated = repo
            switch res {
            case .success(let pr):
                anySucceeded = true
                updated.openPrUrl = pr.url
                updated.openPrNumber = pr.number > 0 ? pr.number : nil
                updated.syncStatus = pr.number > 0 ? "PR #\(pr.number)" : "PR Created"
                outcomes.append(BatchSyncOutcome(repoFullName: repo.fullName, prURL: pr.url, prNumber: pr.number > 0 ? pr.number : nil, succeeded: true))
            case .failure(let err):
                let msg = err.errorDescription ?? "Sync PR failed."
                updated.syncStatus = "Sync blocked"
                outcomes.append(BatchSyncOutcome(repoFullName: repo.fullName, error: msg, succeeded: false))
            }
            if let nowP = projectIndex(targetID),
               let nowR = projects[nowP].repos.firstIndex(where: { $0.fullName == repo.fullName }) {
                projects[nowP].repos[nowR].openPrUrl = updated.openPrUrl
                projects[nowP].repos[nowR].openPrNumber = updated.openPrNumber
                projects[nowP].repos[nowR].syncStatus = updated.syncStatus
            }
        }
        if anySucceeded {
            try? persistence.saveProjects(projects)
        }
        let okCount = outcomes.filter(\.succeeded).count
        lastSyncMessage = "Batch sync complete: \(okCount)/\(outcomes.count) PRs opened."
        log("github", lastSyncMessage)
        recomputeMultiRepoRippleNow()
        return outcomes
    }

    // MARK: - Phase 4: Component Parity, Upstream Drift, Unified Releases & File Watcher

    public func refreshComponentParity() {
        guard let ds = projectDesignSystem, let proj = activeProject else {
            componentParityRows = []
            return
        }
        componentParityRows = ComponentParityService.scanParity(designSystem: ds, repos: proj.repos)
    }

    public func previewComponentScaffold(spec: ComponentSpec, repoFullName: String, in systemID: String? = nil, projectID: String? = nil) -> ComponentScaffoldPreview? {
        guard let ds = designSystem(withID: systemID),
              let repo = project(withID: projectID)?.repos.first(where: { $0.fullName.lowercased() == repoFullName.lowercased() }) else {
            return nil
        }
        return ComponentParityService.scaffoldComponent(spec: spec, in: repo, designSystem: ds)
    }

    @discardableResult
    public func writeComponentScaffold(_ preview: ComponentScaffoldPreview, projectID: String? = nil) -> Result<URL, Error> {
        guard let repo = project(withID: projectID)?.repos.first(where: { $0.fullName.lowercased() == preview.repoFullName.lowercased() }),
              let localPath = repo.localPath, !localPath.isEmpty else {
            return .failure(ValidationError.invalidBundle("Repository '\(preview.repoFullName)' is not cloned locally."))
        }
        let res = ComponentParityService.writeComponentScaffold(preview, repoURL: URL(fileURLWithPath: localPath, isDirectory: true))
        switch res {
        case .success(let url):
            refreshComponentParity()
            log("parity", "Scaffolded \(preview.relativePath) in \(preview.repoFullName)")
            return .success(url)
        case .failure(let err):
            log("parity_error", err.localizedDescription)
            return .failure(err)
        }
    }

    @discardableResult
    public func checkUpstreamDrift(upstreamURL: URL, in systemID: String? = nil) -> Result<UpstreamDriftReport, Error> {
        guard let local = designSystem(withID: systemID) else {
            return .failure(ValidationError.invalidBundle("No active design system selected."))
        }
        do {
            let upstream = try UpstreamDriftService.parseUpstream(from: upstreamURL)
            let bundleURL = persistence.bundleDirectoryURL(for: local.id)
            let base = UpstreamDriftService.loadBaseline(bundleURL: bundleURL)
            let report = UpstreamDriftService.computeDrift(
                local: local,
                base: base,
                upstream: upstream,
                sourceLabel: upstreamURL.lastPathComponent
            )
            if local.id == activeDesignSystem?.id {
                latestUpstreamDriftReport = report
                latestUpstreamModel = upstream
            }
            log("upstream_drift", "Checked \(upstreamURL.lastPathComponent): \(report.tokenDiffs.count) token diff(s), \(report.componentDiffs.count) component diff(s)")
            return .success(report)
        } catch {
            log("upstream_drift_error", error.localizedDescription)
            return .failure(error)
        }
    }

    public func applyUpstreamDriftResolutions(_ report: UpstreamDriftReport, upstream requested: DesignSystemModel? = nil, in systemID: String? = nil) {
        guard let idx = designSystemIndex(systemID) else { return }
        let source = requested ?? latestUpstreamModel
        recordSnapshot()
        UpstreamDriftService.applyResolutions(report: report, to: &designSystems[idx], upstream: source)
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        if let upstream = source {
            try? UpstreamDriftService.saveBaseline(upstream, bundleURL: persistence.bundleDirectoryURL(for: designSystems[idx].id))
        }
        if designSystems[idx].id == activeDesignSystem?.id { latestUpstreamDriftReport = nil }
        refreshComponentParity()
        scheduleMultiRepoRippleRecompute()
        log("upstream_drift", "Applied upstream drift resolutions for \(designSystems[idx].name)")
    }

    public func attachReference(_ ref: DesignReferenceAttachment, in systemID: String? = nil) {
        updateDesignSystem(systemID) { ds in
            ds.references.removeAll { $0.id == ref.id }
            ds.references.append(ref)
        }
        log("reference", "Attached \(ref.source) reference '\(ref.title)' to \(ref.targetScope)")
    }

    public func removeReference(id: String, in systemID: String? = nil) {
        updateDesignSystem(systemID) { ds in
            ds.references.removeAll { $0.id == id }
        }
        log("reference", "Removed reference \(id)")
    }

    public func loadReleasesForActiveSystem() {
        guard let ds = activeDesignSystem else {
            releasesForActiveSystem = []
            return
        }
        releasesForActiveSystem = ReleaseManagerService.loadReleases(bundleURL: persistence.bundleDirectoryURL(for: ds.id))
    }

    public func previewRelease(bump: SemVerBump, in systemID: String? = nil) -> DesignSystemRelease? {
        guard let ds = designSystem(withID: systemID) else { return nil }
        let nextVersion = ReleaseManagerService.bumpVersion(ds.version, by: bump)
        var previewDS = ds
        previewDS.version = nextVersion
        let prevBundle = try? DesignSystemModel.loadBundle(from: persistence.bundleDirectoryURL(for: ds.id), verifyLock: false)
        let changelog = ReleaseManagerService.computeChangelog(previous: prevBundle, current: previewDS)
        let lock = previewDS.computeLockSha256()
        return DesignSystemRelease(
            version: nextVersion,
            previousVersion: ds.version,
            lockSha256: lock,
            changelogLines: changelog,
            storageResults: [],
            syncedRepos: []
        )
    }

    /// `systemID` defaults to the active system. Repository sync always sends the active system.
    public func cutRelease(bump: SemVerBump, syncRepos: Bool, systemID: String? = nil) async -> Result<DesignSystemRelease, Error> {
        let releaseID = systemID ?? activeDesignSystemID
        guard let idx = designSystems.firstIndex(where: { $0.id == releaseID }) else {
            return .failure(ValidationError.invalidBundle("No active design system selected."))
        }
        guard !syncRepos || releaseID == activeDesignSystemID else {
            return .failure(ValidationError.invalidBundle("Select \(releaseID) before syncing repositories."))
        }
        let previousVersion = designSystems[idx].version
        let bundleURL = persistence.bundleDirectoryURL(for: designSystems[idx].id)
        let prevBundle = try? DesignSystemModel.loadBundle(from: bundleURL, verifyLock: false)

        let nextVersion = ReleaseManagerService.bumpVersion(previousVersion, by: bump)
        designSystems[idx].version = nextVersion
        let updatedDS = designSystems[idx]
        let lockSha: String
        do {
            lockSha = try persistence.saveDesignSystem(updatedDS)
            try? ReleaseManagerService.writeAgentContracts(for: updatedDS, bundleURL: bundleURL, version: nextVersion, lockSha256: lockSha)
        } catch {
            designSystems[idx].version = previousVersion
            return .failure(error)
        }

        let changelog = ReleaseManagerService.computeChangelog(previous: prevBundle, current: updatedDS)

        var storageResults: [StorageReleaseOutcome] = []
        let activeProviders = storageProviders.filter { $0.isConnected }
        for provider in activeProviders {
            let syncRes = await storageSyncService.sync(
                system: updatedDS,
                providerId: provider.id,
                config: storageConfigs[provider.id],
                persistence: persistence,
                policy: policy
            )
            switch syncRes {
            case .success(let msg):
                storageResults.append(StorageReleaseOutcome(providerId: provider.id, providerName: provider.name, succeeded: true, message: msg))
            case .failure(let err):
                let msg = err.errorDescription ?? "Storage sync failed."
                storageResults.append(StorageReleaseOutcome(providerId: provider.id, providerName: provider.name, succeeded: false, message: msg))
                deadLetterQueue.append(DeadLetterRecord(
                    id: UUID().uuidString,
                    providerId: provider.id,
                    designSystemId: updatedDS.id,
                    reason: msg,
                    attemptCount: 1,
                    lastError: msg
                ))
                try? persistence.saveDeadLetters(deadLetterQueue)
            }
        }

        var syncedRepos: [String] = []
        if syncRepos, let pIdx = projects.firstIndex(where: { $0.id == activeProjectID }) {
            let repoNames = projects[pIdx].repos.map(\.fullName)
            let outcomes = await openBatchSyncPRs(repoFullNames: repoNames)
            for outcome in outcomes where outcome.succeeded {
                syncedRepos.append(outcome.repoFullName)
                if let rIdx = projects[pIdx].repos.firstIndex(where: { $0.fullName == outcome.repoFullName }) {
                    projects[pIdx].repos[rIdx].lastSyncedSha = lockSha
                }
            }
            if !syncedRepos.isEmpty {
                try? persistence.saveProjects(projects)
            }
        }

        let release = DesignSystemRelease(
            version: nextVersion,
            previousVersion: previousVersion,
            lockSha256: lockSha,
            changelogLines: changelog,
            storageResults: storageResults,
            syncedRepos: syncedRepos
        )
        var history = ReleaseManagerService.loadReleases(bundleURL: bundleURL)
        history.insert(release, at: 0)
        try? ReleaseManagerService.saveReleases(history, bundleURL: bundleURL)
        if releaseID == activeDesignSystemID { releasesForActiveSystem = history }
        log("release", "Cut release \(updatedDS.name) v\(nextVersion) (lock \(lockSha.prefix(12))…)")
        return .success(release)
    }

    public func startWorkspaceWatcher() {
        let clonedRepoURLs: [URL] = (activeProject?.repos ?? []).compactMap { repo in
            guard let path = repo.localPath, !path.isEmpty else { return nil }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        var extraDirs: [URL] = [persistence.systemsDirectoryURL, conversationStore.conversationsDirectoryURL, conversationStore.projectsDirectoryURL]
        for ds in designSystems {
            extraDirs.append(persistence.bundleDirectoryURL(for: ds.id))
        }
        workspaceWatcher.start(
            auditLogURL: auditLogger.fileURL,
            repoDirectories: clonedRepoURLs,
            additionalDirectories: extraDirs
        ) { [weak self] changed in
            Task { @MainActor in
                guard let self else { return }
                let hasStoreChange = changed.contains { $0 == "store-dir" || $0.hasPrefix("store-sub:") }
                if hasStoreChange {
                    self.reloadPersistedStateFromDisk()
                }
                if changed.contains("audit") {
                    self.auditEvents = self.auditLogger.loadRecent(limit: 60)
                }
                let changedRepoPaths = changed.compactMap { tag -> String? in
                    tag.hasPrefix("repo:") ? String(tag.dropFirst("repo:".count)) : nil
                }
                if !changedRepoPaths.isEmpty {
                    self.recomputeMultiRepoRippleNow()
                    self.refreshComponentParity()
                    for repo in (self.activeProject?.repos ?? []) {
                        guard let local = repo.localPath, !local.isEmpty else { continue }
                        let stdLocal = URL(fileURLWithPath: local).resolvingSymlinksInPath().standardizedFileURL.path
                        if changedRepoPaths.contains(stdLocal) {
                            guard let report = self.scanRepoAdherence(fullName: repo.fullName) else { continue }
                            let prevCount = self.lastSurfacerDriftCountByRepo[repo.fullName] ?? 0
                            if report.violationCount > 0 && report.violationCount != prevCount {
                                self.lastSurfacerDriftCountByRepo[repo.fullName] = report.violationCount
                                let prop = DesignProposal(
                                    id: "drift-\(PathValidator.slugify(repo.fullName))-\(report.violationCount)",
                                    title: "Fix \(report.violationCount) new drift item\(report.violationCount == 1 ? "" : "s") in \(repo.fullName)",
                                    detail: "Detected automatically by live workspace watcher across adherence, guardrail, and microcopy rules.",
                                    actions: [.runAdherenceScan(repoFullName: repo.fullName)],
                                    capabilityTag: CapabilitySpecialty.uiDesignEye.rawValue
                                )
                                if !self.messages.contains(where: { $0.proposal?.id == prop.id }) {
                                    self.messages.append(AssistantMessage(
                                        id: "msg-\(prop.id)",
                                        isUser: false,
                                        author: "Ferro Assistant",
                                        modelLabel: "Live Watcher",
                                        text: "Detected \(report.violationCount) drift item\(report.violationCount == 1 ? "" : "s") in \(repo.fullName) after recent edits.",
                                        proposal: prop
                                    ))
                                }
                            }
                        }
                    }
                }
            }
        }
        isWatchingWorkspace = workspaceWatcher.isWatching
        let count = clonedRepoURLs.count
        workspaceWatcherStatus = isWatchingWorkspace
            ? "Watching \(count) repo\(count == 1 ? "" : "s") + live store"
            : "Idle"
        connectorWatcher.start { [weak self] in
            Task { @MainActor in
                await self?.refreshConnectorsAndStorageAsync()
            }
        }
    }

    /// Hot-reloads externally persisted CLI/MCP state when it differs from in-memory state.
    public func reloadPersistedStateFromDisk(reason: String = "Synced live from CLI/MCP") {
        let diskSettings = persistence.loadSettings()
        let diskSystems = persistence.loadDesignSystems()
        let diskProjects = persistence.loadProjects()
        let diskPatches = persistence.loadStagedPatches()
        let diskWizards = persistence.loadWizardSessions()
        let diskAudit = auditLogger.loadRecent(limit: 60)
        let diskTraffic = mcpTrafficStore.loadRecent(limit: 120)

        var didChange = false
        var trafficSummary: String? = nil
        if diskSettings.policy != policy {
            policy = diskSettings.policy
            didChange = true
        }
        if diskSettings.assistantConfig != assistantConfig {
            assistantConfig = diskSettings.assistantConfig
            didChange = true
        }
        if diskSettings.workspaceLayout != workspaceLayout {
            workspaceLayout = diskSettings.workspaceLayout
            didChange = true
        }
        if diskSettings.activeScreen != screen {
            screen = diskSettings.activeScreen
            didChange = true
        }
        if diskSettings.executionMode != executionMode {
            executionMode = diskSettings.executionMode
            didChange = true
        }
        if diskSettings.activePreviewTarget != activePreviewTarget {
            activePreviewTarget = diskSettings.activePreviewTarget
            didChange = true
        }
        // Settings without a model mean that the Router picks.
        let diskModel = diskSettings.selectedModelID ?? ""
        if diskModel != selectedModelID {
            selectedModelID = diskModel
            if diskModel.isEmpty { aiEffort = "" }
            didChange = true
        }
        if let effort = diskSettings.aiEffort, effort != aiEffort {
            aiEffort = effort
            didChange = true
        }
        if diskSettings.dismissedRepoRecommendationsByProject != dismissedRepoRecommendationsByProject {
            dismissedRepoRecommendationsByProject = diskSettings.dismissedRepoRecommendationsByProject
            didChange = true
        }
        let routesChanged = diskSettings.routeOverrides != routeOverrides
        let servicesChanged = diskSettings.storageConfigs != storageConfigs || diskSettings.connectorConfigs != connectorConfigs
        if routesChanged || servicesChanged {
            routeOverrides = diskSettings.routeOverrides
            storageConfigs = diskSettings.storageConfigs
            connectorConfigs = diskSettings.connectorConfigs
            didChange = true
            Task {
                if routesChanged { await refreshHarnesses() }
                if servicesChanged { await refreshConnectorsAndStorageAsync() }
            }
        }
        let lightModesChanged = diskSettings.designSystemLightModeByID != designSystemLightModeByID
        if lightModesChanged {
            designSystemLightModeByID = diskSettings.designSystemLightModeByID
            didChange = true
        }
        let diskBrands = persistence.loadBrands()
        if diskBrands != brands {
            brands = diskBrands
            didChange = true
        }
        let diskLessons = persistence.loadDesignLessons()
        if diskLessons != savedLessons {
            savedLessons = diskLessons
            didChange = true
        }
        let diskTrials = persistence.loadDesignTrials()
        if diskTrials != designTrials {
            designTrials = diskTrials
            didChange = true
        }
        if let boards = try? directionArchive.read(), boards != directionBoards {
            directionBoards = boards
            didChange = true
        }
        let diskForgeHistory = persistence.loadForgeHistory()
        if diskForgeHistory != forgeHistory {
            forgeHistory = diskForgeHistory
            if let current = currentForgeAsset, let same = diskForgeHistory.first(where: { $0.id == current.id }) {
                currentForgeAsset = same
            } else {
                showForgeAssetAsItAsks(diskForgeHistory.first)
            }
            didChange = true
        }
        if diskSettings.assistantScopePreference != assistantScopePreference {
            assistantScopePreference = diskSettings.assistantScopePreference
            didChange = true
        }
        if diskTraffic != mcpTrafficEvents {
            let oldIDs = Set(mcpTrafficEvents.map(\.id))
            let newCount = diskTraffic.filter { !oldIDs.contains($0.id) }.count
            mcpTrafficEvents = diskTraffic
            if !isMcpStreamDrawerOpen && newCount > 0 {
                unreadMcpEventCount += newCount
            }
            if let latest = diskTraffic.last {
                trafficSummary = latest.narration
            }
            didChange = true
        }
        if diskSettings.paletteID != paletteID || diskSettings.followsSharedAppearance != followsSharedAppearance {
            followsSharedAppearance = diskSettings.followsSharedAppearance
            paletteID = diskSettings.paletteID
            didChange = true
        }
        if !diskSystems.isEmpty && diskSystems != designSystems {
            designSystems = diskSystems
            didChange = true
        }
        if let targetDSID = diskSettings.activeDesignSystemID, !targetDSID.isEmpty,
           targetDSID != activeDesignSystemID,
           designSystems.contains(where: { $0.id == targetDSID }) {
            activeDesignSystemID = targetDSID
            restoreLightModeForActiveDesignSystem()
            didChange = true
        }
        if lightModesChanged { restoreLightModeForActiveDesignSystem() }
        if diskProjects != projects {
            projects = diskProjects
            didChange = true
        }
        if let targetProjID = diskSettings.activeProjectID, !targetProjID.isEmpty,
           targetProjID != activeProjectID,
           projects.contains(where: { $0.id == targetProjID }) {
            activeProjectID = targetProjID
            didChange = true
        }
        if diskPatches != stagedRepoPatches {
            stagedRepoPatches = diskPatches
            didChange = true
        }
        if diskWizards != wizardSessions {
            wizardSessions = diskWizards
            didChange = true
        }
        if diskAudit != auditEvents {
            auditEvents = diskAudit
        }
        let diskArchive = conversationStore.loadArchive(for: effectiveConversationScope)
        if !diskArchive.threads.isEmpty && (diskArchive.threads != assistantThreads || diskArchive.activeThreadID != activeAssistantThreadID) {
            refreshDesignerConversation(scope: effectiveConversationScope)
            didChange = true
        }
        if didChange {
            lastLiveSyncNotice = trafficSummary ?? reason
            scheduleMultiRepoRippleRecompute()
        }
    }

    public func toggleMcpStreamDrawer() {
        isMcpStreamDrawerOpen.toggle()
        if isMcpStreamDrawerOpen {
            unreadMcpEventCount = 0
            mcpTrafficEvents = mcpTrafficStore.loadRecent(limit: 120)
        }
    }

    public func toggleMcpReadOnlyPause() {
        policy.pauseExternalMcpWrites.toggle()
        persistSettings()
        log("policy", policy.pauseExternalMcpWrites ? "Paused external CLI/MCP writes" : "Resumed external CLI/MCP writes")
    }

    public func clearMcpTrafficEvents() {
        mcpTrafficStore.clear()
        mcpTrafficEvents = []
        unreadMcpEventCount = 0
    }

    public func jumpToMcpTarget(_ target: McpJumpTarget) {
        if let dsID = target.designSystemId,
           designSystems.contains(where: { $0.id == dsID }) {
            activeDesignSystemID = dsID
            restoreLightModeForActiveDesignSystem()
        }
        if let section = target.designSystemSectionId {
            designSystemSection = section
        }
        navigate(to: target.screen)
    }

    /// Builds and stages the drift fixes for every cloned repository of a project, one repository at a time.
    @discardableResult
    public func healAllProjectDrift(projectID: String? = nil) -> [RepoDriftPatch] {
        guard let proj = project(projectID) else { return [] }
        return proj.repos.compactMap { healRepoDrift(fullName: $0.fullName, projectID: projectID) }
    }

    public func stopWorkspaceWatcher() {
        workspaceWatcher.stop()
        connectorWatcher.stop()
        isWatchingWorkspace = false
        workspaceWatcherStatus = "Idle"
    }

    // MARK: - AI-Assisted Repository Recommendations

    private func scheduleRepoRecommendationsRefresh(force: Bool = false) {
        guard activeProject != nil, !availableRepos.isEmpty else { return }
        recommendationTask?.cancel()
        recommendationTask = Task { [weak self] in
            guard let self else { return }
            await self.refreshRepoRecommendations(force: force)
        }
    }

    public func refreshRepoRecommendations(force: Bool = false, projectID: String? = nil) async {
        guard let project = project(projectID), !availableRepos.isEmpty else {
            isLoadingRepoRecommendations = false
            return
        }
        let ds = designSystem(forProject: projectID)
        let dismissed = dismissedRepoRecommendationsByProject[project.id] ?? []
        let cacheKey = "\(project.id)|\(ds?.id ?? "")|\(availableRepos.count)|\(project.repos.map(\.fullName).sorted().joined(separator: ","))|\(dismissed.sorted().joined(separator: ","))"
        if !force,
           repoRecommendationCacheKeys[project.id] == cacheKey,
           repoRecommendationsByProject[project.id] != nil {
            return
        }

        isLoadingRepoRecommendations = true
        let primaryTarget = resolvedDispatchTarget(for: .frontendCodegen)
        let target: ResolvedDispatchTarget = {
            if primaryTarget.model != nil || !primaryTarget.modelID.isEmpty {
                return primaryTarget
            }
            let offlineTarget = resolvedDispatchTarget(for: .offlineFastEdit)
            if offlineTarget.model != nil || !offlineTarget.modelID.isEmpty {
                return offlineTarget
            }
            return primaryTarget
        }()
        let modelID = target.modelID.isEmpty ? selectedModelID : target.modelID
        let modelLabel = target.modelLabel == "Unavailable" ? selectedModelDisplay : target.modelLabel
        let recommender = repoRecommender
        let gh = githubService
        let reposSnapshot = availableRepos
        let dismissedSet = Set(dismissed)

        let result = await recommender.recommend(
            project: project,
            designSystem: ds,
            availableRepos: reposSnapshot,
            githubService: gh,
            modelID: modelID,
            modelLabel: modelLabel,
            dismissedFullNames: dismissedSet
        )
        if Task.isCancelled {
            isLoadingRepoRecommendations = false
            return
        }
        repoRecommendationsByProject[project.id] = result
        repoRecommendationCacheKeys[project.id] = cacheKey
        isLoadingRepoRecommendations = false
        log("repo_recommendations", "Found \(result.recommendations.count) recommended repo(s) for '\(project.name)' (\(result.source.label))")
    }

    public func quickAddRecommendedRepos(_ fullNames: [String]) {
        guard let idx = projects.firstIndex(where: { $0.id == activeProjectID }) else { return }
        var added: [String] = []
        for rawName in fullNames {
            guard let validated = try? PathValidator.validateRepoFullName(rawName) else { continue }
            guard !projects[idx].repos.contains(where: { $0.fullName.lowercased() == validated.lowercased() }) else {
                continue
            }
            let localURL = githubService.detectLocalCheckout(for: validated)
            let detectedStack = localURL.flatMap { githubService.detectRepoStack(at: $0) }
            let target = detectedStack?.platformTarget ?? "undetected"
            let syncPath = detectedStack?.syncPath ?? ""
            let defaultBranch = availableRepos.first(where: { $0.nameWithOwner.lowercased() == validated.lowercased() })?.defaultBranch
            let status: String = {
                if localURL == nil { return "Not cloned" }
                if target == "undetected" { return "Stack undetected" }
                return "Pending check"
            }()
            projects[idx].repos.append(LinkedRepo(
                fullName: validated,
                platformTarget: target,
                syncPath: syncPath,
                localPath: localURL?.path,
                syncStatus: status,
                defaultBranch: defaultBranch
            ))
            added.append(validated)
        }
        guard !added.isEmpty else { return }
        try? persistence.saveProjects(projects)
        inspectRepoDiffs()
        refreshComponentParity()
        recomputeMultiRepoRippleNow()
        startWorkspaceWatcher()
        log("github", "Quick-added \(added.count) recommended repo(s) to \(projects[idx].id): \(added.joined(separator: ", "))")
    }

    public func dismissRecommendedRepo(_ fullName: String, projectID: String? = nil) {
        guard let proj = project(projectID) else { return }
        let normalized = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }
        var list = dismissedRepoRecommendationsByProject[proj.id] ?? []
        if !list.contains(where: { $0.lowercased() == normalized.lowercased() }) {
            list.append(normalized)
            dismissedRepoRecommendationsByProject[proj.id] = list
            persistSettings()
            log("repo_recommendations", "Dismissed recommendation '\(normalized)' for '\(proj.name)'")
        }
    }

    public func clearDismissedRecommendations(projectID: String? = nil) {
        guard let proj = project(projectID) else { return }
        dismissedRepoRecommendationsByProject.removeValue(forKey: proj.id)
        repoRecommendationCacheKeys.removeValue(forKey: proj.id)
        persistSettings()
        if isActiveProject(projectID) { scheduleRepoRecommendationsRefresh(force: true) }
    }

    public func selectProject(id: String) {
        guard projects.contains(where: { $0.id == id }) else { return }
        if id != activeProjectID {
            persistActiveConversationScope()
        }
        activeProjectID = id
        if let own = projectDesignSystem, own.id != activeDesignSystemID {
            selectDesignSystem(id: own.id)
        }
        loadConversationsForEffectiveScope()
        persistSettings()
        inspectRepoDiffs()
        refreshComponentParity()
        startWorkspaceWatcher()
        scheduleRepoRecommendationsRefresh()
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
        scheduleRepoRecommendationsRefresh()
        log("project", "Created project '\(trimmed)' bound to \(designSystemId.isEmpty ? "none" : designSystemId)")
    }

    public func bindDesignSystem(_ designSystemId: String, toProject projectId: String) {
        guard let idx = projects.firstIndex(where: { $0.id == projectId }) else { return }
        projects[idx].designSystemId = designSystemId
        if !designSystemId.isEmpty, isActiveProject(projectId) {
            selectDesignSystem(id: designSystemId)
        }
        try? persistence.saveProjects(projects)
        inspectRepoDiffs(projectID: projectId)
        scheduleMultiRepoRippleRecompute()
        scheduleRepoRecommendationsRefresh()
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

    public func linkGitHubRepo(fullName: String, platformTarget: String? = nil, cloneDestination: String?, projectID: String? = nil) {
        guard let idx = projectIndex(projectID) else { return }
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
        inspectRepoDiffs(projectID: projectID)
        refreshComponentParity()
        startWorkspaceWatcher()
        log("github", "Linked \(validated) (\(resolvedTarget)) to \(projects[idx].id)")
    }

    public func unlinkGitHubRepo(fullName: String, projectID: String? = nil) {
        guard let idx = projectIndex(projectID) else { return }
        projects[idx].repos.removeAll { $0.fullName.lowercased() == fullName.lowercased() }
        try? persistence.saveProjects(projects)
        scheduleMultiRepoRippleRecompute()
        refreshComponentParity()
        startWorkspaceWatcher()
        log("github", "Unlinked \(fullName) from \(projects[idx].id)")
    }

    public func updateLinkedRepo(fullName: String, platformTarget: String?, syncPath: String?, localPath: String?, projectID: String? = nil) {
        guard let pIdx = projectIndex(projectID),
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
        inspectRepoDiffs(projectID: projectID)
    }

    public func createBlankDesignSystem(name: String, palette: ThemePaletteID? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = PathValidator.slugify(trimmed)
        guard !slug.isEmpty else { return }
        let ds = DesignSystemModel.blank(id: slug, name: trimmed, paletteID: palette ?? .ferro)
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

    public func retryDeadLettersAsync(policy override: ProcessPolicy? = nil) async -> Int {
        let outcome = await storageSyncService.retryDeadLetters(
            items: deadLetterQueue,
            systems: designSystems,
            configs: storageConfigs,
            persistence: persistence,
            policy: override ?? policy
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
        updateDesignSystem(nil, mutate)
    }

    // MARK: - Wave 1 Craft Foundations & Guardrails Mutations

    public func applyOklchTonalRamp(prefix: String, seedHex: String, in systemID: String? = nil) {
        guard let idx = designSystemIndex(systemID) else { return }
        let cleaned = prefix.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let basePrefix: String
        if cleaned.isEmpty {
            basePrefix = "palette.brand"
        } else if cleaned.contains(".") {
            basePrefix = cleaned
        } else {
            basePrefix = "palette.\(cleaned)"
        }
        let stops = ColorScience.generateTonalRamp(seedHex: seedHex)
        recordSnapshot()
        for stop in stops {
            let name = "\(basePrefix).\(stop.step)"
            let token = DesignToken(
                tier: .primitive,
                name: name,
                dtcgType: "color",
                value: stop.hex,
                usage: "OKLCH tonal stop \(stop.step)",
                cssVar: "--\(name.replacingOccurrences(of: ".", with: "-"))",
                group: basePrefix
            )
            if let existing = designSystems[idx].tokens.firstIndex(where: { $0.name == name }) {
                designSystems[idx].tokens[existing] = token
            } else {
                designSystems[idx].tokens.append(token)
            }
        }
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        scheduleMultiRepoRippleRecompute()
        log("color_science", "Generated 11-stop OKLCH ramp '\(basePrefix)' from \(seedHex)")
    }

    public func applyDerivedThemeTwins(brandHex: String, neutralSeedHex: String? = nil, in systemID: String? = nil) {
        guard let idx = designSystemIndex(systemID) else { return }
        let twins = ColorScience.deriveThemeTwins(brandHex: brandHex, neutralSeedHex: neutralSeedHex)
        recordSnapshot()
        designSystems[idx].adoptDerivedColors(twins, .keepingOtherColors, usage: "Derived OKLCH theme twin token")
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        scheduleMultiRepoRippleRecompute()
        log("color_science", "Applied derived dark, light and high-contrast OKLCH colours from \(brandHex)")
    }

    @discardableResult
    public func autoFixContrastMatrix(lightMode: Bool, in systemID: String? = nil) -> Int {
        guard let idx = designSystemIndex(systemID) else { return 0 }
        var candidate = designSystems[idx]
        let fixedCount = ColorScience.autoFixFailingPairs(in: &candidate, lightMode: lightMode)
        guard fixedCount > 0 else { return 0 }
        recordSnapshot()
        designSystems[idx] = candidate
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        scheduleMultiRepoRippleRecompute()
        log("contrast", "Auto-fixed \(fixedCount) contrast token\(fixedCount == 1 ? "" : "s") (\(lightMode ? "light" : "dark") mode)")
        return fixedCount
    }

    public func setDensityProfile(_ profile: DensityProfile, in systemID: String? = nil) {
        guard let idx = designSystemIndex(systemID) else { return }
        guard designSystems[idx].densityProfile != profile else { return }
        recordSnapshot()
        designSystems[idx].densityProfile = profile
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        scheduleMultiRepoRippleRecompute()
        log("craft", "Set density profile to \(profile.rawValue)")
    }

    public func updateGuardrails(_ policy: DesignGuardrailsPolicy, in systemID: String? = nil) {
        guard let idx = designSystemIndex(systemID) else { return }
        recordSnapshot()
        designSystems[idx].guardrails = policy
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        scheduleMultiRepoRippleRecompute()
        log("guardrails", "Updated design guardrails policy")
    }

    public func updateZIndexLayers(_ layers: [ZIndexLayerToken], in systemID: String? = nil) {
        guard let idx = designSystemIndex(systemID) else { return }
        recordSnapshot()
        designSystems[idx].zIndexLayers = layers
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        scheduleMultiRepoRippleRecompute()
        log("craft", "Updated z-index layers (\(layers.count))")
    }

    public func updateLayoutGrid(_ grid: LayoutGridSpec, in systemID: String? = nil) {
        guard let idx = designSystemIndex(systemID) else { return }
        recordSnapshot()
        designSystems[idx].layoutGrid = grid
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        scheduleMultiRepoRippleRecompute()
        log("craft", "Updated layout grid spec (\(grid.columns) columns)")
    }

    public func updateInteractionStates(_ spec: InteractionStateSpec, in systemID: String? = nil) {
        guard let idx = designSystemIndex(systemID) else { return }
        recordSnapshot()
        designSystems[idx].interactionStates = spec
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        scheduleMultiRepoRippleRecompute()
        log("craft", "Updated interaction state spec")
    }

    public func updateSurfaceElevation(_ steps: [SurfaceElevationStep]) {
        guard let idx = designSystems.firstIndex(where: { $0.id == activeDesignSystemID }) else { return }
        recordSnapshot()
        designSystems[idx].surfaceElevation = steps
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        scheduleMultiRepoRippleRecompute()
        log("craft", "Updated surface elevation stack (\(steps.count) steps)")
    }

    // MARK: - Wave 2 Vision Critique, Live Inspect & Visual Regression

    @discardableResult
    public func runVisualCritique(
        repoFullName: String,
        domMetrics: [DOMElementMetric],
        lightMode: Bool,
        snapshotPaths: [String] = [],
        viewport: CritiqueViewport = .desktop1440
    ) async -> VisualCritiqueReport? {
        guard let ds = projectDesignSystem else { return nil }
        isRunningVisualCritique = true
        defer { isRunningVisualCritique = false }

        let report = await VisualCritiqueService.runCritique(
            repoFullName: repoFullName,
            metrics: domMetrics,
            viewport: viewport,
            lightMode: lightMode,
            designSystem: ds,
            snapshotPaths: snapshotPaths,
            assistantEngine: assistantEngine,
            routes: routes,
            providerGroups: providerGroups,
            selectedModelID: selectedModelID
        )
        latestVisualCritique = report
        log("visual_critique", "Critiqued \(repoFullName) (\(viewport.label)): \(report.annotations.count) findings via \(report.aiModelLabel)")
        return report
    }

    public func buildCritiqueFixPatch(for fullName: String) -> RepoDriftPatch? {
        guard let report = latestVisualCritique,
              let ds = projectDesignSystem,
              let repo = activeProject?.repos.first(where: { $0.fullName.lowercased() == fullName.lowercased() }) else {
            return nil
        }
        return VisualCritiqueService.buildCritiqueFixPatch(report: report, repo: repo, designSystem: ds)
    }

    public func commitLiveTokenOverride(tokenName: String, value: String, lightMode: Bool) {
        guard let target = projectDesignSystem,
              let idx = designSystems.firstIndex(where: { $0.id == target.id }) else { return }
        let trimmedName = tokenName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedVal = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedVal.isEmpty else { return }
        recordSnapshot()
        if lightMode {
            designSystems[idx].lightTokenOverrides[trimmedName] = trimmedVal
        } else {
            if let existing = designSystems[idx].tokens.firstIndex(where: { $0.name == trimmedName }) {
                designSystems[idx].tokens[existing].value = trimmedVal
            } else {
                designSystems[idx].tokens.append(DesignToken(
                    tier: .semantic,
                    name: trimmedName,
                    dtcgType: trimmedVal.hasPrefix("#") ? "color" : "dimension",
                    value: trimmedVal,
                    usage: "Committed from live inspect",
                    cssVar: "--\(trimmedName.replacingOccurrences(of: ".", with: "-"))",
                    group: "semantic"
                ))
            }
            if designSystems[idx].darkTokenOverrides[trimmedName] != nil {
                designSystems[idx].darkTokenOverrides[trimmedName] = trimmedVal
            }
        }
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        scheduleMultiRepoRippleRecompute()
        log("live_inspect", "Committed \(trimmedName) = \(trimmedVal) (\(lightMode ? "light" : "dark") mode)")
    }

    @discardableResult
    public func evaluateVisualRegression(candidatePNG: Data, snapshotName: String = "specimen", in systemID: String? = nil) -> VisualDiffMetric? {
        guard let ds = designSystem(withID: systemID) else { return nil }
        let bundleURL = persistence.bundleDirectoryURL(for: ds.id)
        guard let baseline = VisualRegressionService.loadLatestBaselineSnapshot(name: snapshotName, bundleURL: bundleURL) else {
            latestVisualRegression = nil
            latestVisualRegressionBaselineVersion = nil
            return nil
        }
        let metric = VisualRegressionService.computePixelDiff(baselinePNG: baseline.data, candidatePNG: candidatePNG)
        latestVisualRegression = metric
        latestVisualRegressionBaselineVersion = baseline.version
        return metric
    }

    @discardableResult
    public func saveReleaseVisualBaseline(pngData: Data, version: String, snapshotName: String = "specimen", in systemID: String? = nil) -> URL? {
        guard let ds = designSystem(withID: systemID) else { return nil }
        let bundleURL = persistence.bundleDirectoryURL(for: ds.id)
        do {
            let url = try VisualRegressionService.saveReleaseSnapshot(
                pngData: pngData,
                version: version,
                name: snapshotName,
                bundleURL: bundleURL
            )
            latestVisualRegressionBaselineVersion = version
            log("visual_regression", "Saved baseline snapshot \(snapshotName).png for v\(version)")
            return url
        } catch {
            log("visual_regression", "Failed saving baseline snapshot: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Wave 3 Art Direction Exploration & DNA Extraction

    @discardableResult
    public func exploreArtDirections(brief: String, in systemID: String? = nil) async -> ArtDirectionExplorationResult? {
        isExploringArtDirections = true
        defer { isExploringArtDirections = false }

        let result = await ArtDirectionExplorerService.explore(
            brief: brief,
            baseSystem: designSystem(withID: systemID),
            assistantEngine: assistantEngine,
            routes: routes,
            providerGroups: providerGroups,
            selectedModelID: selectedModelID
        )
        latestArtDirectionResult = result
        log("art_direction", "Explored \(result.candidates.count) directions for '\(result.brief.prefix(48))' via \(result.sourceLabel)")
        return result
    }

    public func applyArtDirection(_ candidate: ArtDirectionCandidate, layers: Set<ArtDirectionLayer>, in systemID: String? = nil) {
        guard !layers.isEmpty,
              let idx = designSystemIndex(systemID) else { return }
        recordSnapshot()
        ArtDirectionExplorerService.applyLayers(from: candidate, layers: layers, to: &designSystems[idx])
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        if layers.contains(.brandMark) {
            let bundleURL = persistence.bundleDirectoryURL(for: designSystems[idx].id)
            let assetsDir = bundleURL.appendingPathComponent("assets", isDirectory: true)
            try? FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let emblemURL = assetsDir.appendingPathComponent("art-direction-emblem.svg")
            if PathValidator.isContained(child: emblemURL, within: bundleURL) {
                try? Data(SVGSanitizer.sanitize(candidate.emblemSVG).utf8).write(to: emblemURL, options: .atomic)
            }
        }
        scheduleMultiRepoRippleRecompute()
        let labelList = layers.map(\.label).sorted().joined(separator: ", ")
        log("art_direction", "Applied \(candidate.title) layers: \(labelList)")
    }

    @discardableResult
    public func extractDesignSystemFromRepo(fullName: String, projectID: String? = nil) -> Result<ExtractedRepoDesignSystem, Error> {
        guard let repo = (projectID.map { project($0)?.repos ?? [] } ?? projects.flatMap(\.repos)).first(where: { $0.fullName.lowercased() == fullName.lowercased() }) else {
            return .failure(RepoDesignExtractorError.missingLocalCheckout(fullName))
        }
        let result = RepoDesignExtractorService.extract(repo: repo)
        if case .success(let extracted) = result {
            latestExtractedRepoDS = extracted
            log("extract_ds", "Extracted \(extracted.colorClusters.count) OKLCH clusters & \(extracted.detectedComponents.count) components from \(fullName)")
        }
        return result
    }

    public func adoptExtractedDesignSystem(_ extracted: ExtractedRepoDesignSystem, bindToActiveProject: Bool = true, projectID: String? = nil) {
        let model = extracted.designSystem
        recordSnapshot()
        if let existing = designSystems.firstIndex(where: { $0.id == model.id }) {
            designSystems[existing] = model
        } else {
            designSystems.append(model)
        }
        if isActiveProject(projectID) { activeDesignSystemID = model.id }
        _ = try? persistence.saveDesignSystem(model)
        if bindToActiveProject, let pIdx = projectIndex(projectID) {
            projects[pIdx].designSystemId = model.id
            try? persistence.saveProjects(projects)
        }
        persistSettings()
        restoreLightModeForActiveDesignSystem()
        scheduleMultiRepoRippleRecompute()
        log("extract_ds", "Adopted extracted design system '\(model.name)' (\(model.id))")
    }

    @discardableResult
    public func extractReferenceDNA(imageURL: URL?, reference: DesignReferenceAttachment?) async -> Result<ReferenceDNAReport, Error> {
        let result = await ReferenceDNAExtractorService.extract(
            imageURL: imageURL,
            reference: reference,
            activeDesignSystem: activeDesignSystem,
            assistantEngine: assistantEngine,
            routes: routes,
            providerGroups: providerGroups,
            selectedModelID: selectedModelID
        )
        if case .success(let report) = result {
            latestReferenceDNA = report
            messages.append(AssistantMessage(
                id: "dna-msg-\(UUID().uuidString.prefix(8))",
                isUser: false,
                author: "Ferro Assistant",
                modelLabel: report.aiModelLabel,
                text: "Extracted visual DNA from \(report.sourceLabel) (\(report.swatches.count) OKLCH swatches · \(report.isDarkDominant ? "dark" : "light") dominant). Review and apply or undo below.",
                proposal: report.proposal
            ))
            log("reference_dna", "Extracted DNA from \(report.sourceLabel) (\(report.swatches.count) swatches)")
        }
        return result
    }

    // MARK: - Wave 4A Domain Craft Categories & Page Patterns

    public func updateIconography(_ spec: IconographySpec, in systemID: String? = nil) {
        guard let idx = designSystemIndex(systemID) else { return }
        recordSnapshot()
        designSystems[idx].iconography = spec
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        scheduleMultiRepoRippleRecompute()
        log("iconography", "Updated iconography spec (stroke \(spec.strokeWidthPx)px)")
    }

    public func updateMotionSpec(_ spec: MotionStudioSpec, in systemID: String? = nil) {
        guard let idx = designSystemIndex(systemID) else { return }
        recordSnapshot()
        designSystems[idx].motionStudio = spec
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        scheduleMultiRepoRippleRecompute()
        log("motion", "Updated motion studio spec (\(spec.springs.count) springs, \(spec.reducedMotion.strategy))")
    }

    public func regenerateDataVizPalettes(isDark requested: Bool? = nil, in systemID: String? = nil) {
        guard let idx = designSystemIndex(systemID) else { return }
        let ds = designSystems[idx]
        let isDark = requested ?? !previewsLightMode(ds)
        let brandHex = ds.resolvedColorHex(named: "color.accent", lightMode: !isDark, fallback: "#38bdf8")
        recordSnapshot()
        var next = DataVizService.generatePalettes(brandHex: brandHex, isDark: isDark)
        next.axisOpacity = ds.dataViz.axisOpacity
        next.gridlineOpacity = ds.dataViz.gridlineOpacity
        next.useTabularNums = ds.dataViz.useTabularNums
        designSystems[idx].dataViz = next
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        scheduleMultiRepoRippleRecompute()
        log("dataviz", "Regenerated DataViz palettes from \(brandHex)")
    }

    public func updateMicrocopyRules(_ rules: MicrocopyRuleSpec, in systemID: String? = nil) {
        guard let idx = designSystemIndex(systemID) else { return }
        recordSnapshot()
        designSystems[idx].microcopyRules = rules
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        scheduleMultiRepoRippleRecompute()
        log("microcopy", "Updated microcopy rules")
    }

    public func lintMicrocopy(_ text: String) -> [MicrocopyFinding] {
        let rules = activeDesignSystem?.microcopyRules ?? .defaults
        return MicrocopyLinter.lint(text: text, rules: rules)
    }

    public func previewPagePatternScaffold(patternId: String, repoFullName: String, in systemID: String? = nil) -> Result<ScaffoldPreview, Error> {
        guard let ds = designSystem(withID: systemID) else {
            return .failure(ValidationError.invalidBundle("No active design system selected."))
        }
        guard let pattern = PagePatternSpec.builtIns.first(where: { $0.id == patternId }) else {
            return .failure(ValidationError.invalidBundle("Unknown page pattern '\(patternId)'."))
        }
        guard let repo = projects.flatMap(\.repos).first(where: { $0.fullName.lowercased() == repoFullName.lowercased() }),
              let localPath = repo.localPath, !localPath.isEmpty else {
            return .failure(RepoDesignExtractorError.missingLocalCheckout(repoFullName))
        }
        let repoURL = URL(fileURLWithPath: localPath, isDirectory: true)
        let stack = githubService.detectRepoStack(at: repoURL)
        return PagePatternService.scaffold(pattern: pattern, designSystem: ds, repoRoot: repoURL, detectedStack: stack)
    }

    public func writePagePatternScaffold(_ preview: ScaffoldPreview, overwrite: Bool = false) -> Result<URL, Error> {
        if !overwrite && FileManager.default.fileExists(atPath: preview.targetURL.path) {
            return .failure(ValidationError.invalidBundle("File already exists at \(preview.relativePath). Confirm overwrite to replace."))
        }
        do {
            try FileManager.default.createDirectory(at: preview.targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(preview.content.utf8).write(to: preview.targetURL, options: .atomic)
            log("pattern_scaffold", "Scaffolded \(preview.patternId) → \(preview.relativePath)")
            return .success(preview.targetURL)
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Wave 4B Adaptive Iterative Wizard

    private func buildWizardContext(domainTag: String?) -> AssistantContext {
        AssistantContext(
            screen: screen,
            executionMode: executionMode,
            palette: activePalette,
            project: activeProject,
            designSystem: activeDesignSystem,
            designSystemSectionTitle: domainTag ?? designSystemSectionTitle(for: designSystemSection),
            designSystemLightMode: designSystemPreviewLightMode,
            routes: routes
        )
    }

    @discardableResult
    public func startWizard(
        flow: WizardFlowKind,
        goal: String,
        domainTag: String? = nil,
        initialDraft: WizardAccumulatedDraft? = nil,
        present: Bool = true
    ) async -> WizardSession {
        isAdvancingWizard = true
        defer { isAdvancingWizard = false }

        let session = await AdaptiveWizardEngine.startSession(
            flow: flow,
            goal: goal,
            domainTag: domainTag,
            context: buildWizardContext(domainTag: domainTag),
            initialDraft: initialDraft,
            assistantEngine: assistantEngine,
            routes: routes,
            providerGroups: providerGroups,
            selectedModelID: selectedModelID
        )
        if present { activeWizardSession = session }
        upsertAndPersistWizardSession(session)
        log("wizard", "Started \(flow.rawValue) session '\(session.id)'")
        return session
    }

    /// The open session, or the saved one with `id`.
    func wizardSession(id: String?) -> WizardSession? {
        guard let id else { return activeWizardSession }
        if let active = activeWizardSession, active.id == id { return active }
        return wizardSessions.first { $0.id == id }
    }

    private func storeWizardSession(_ session: WizardSession) {
        if activeWizardSession?.id == session.id { activeWizardSession = session }
        upsertAndPersistWizardSession(session)
    }

    public func advanceWizard(selection: WizardStepSelection, sessionID: String? = nil) async {
        guard let current = wizardSession(id: sessionID) else { return }
        isAdvancingWizard = true
        defer { isAdvancingWizard = false }

        let next = await AdaptiveWizardEngine.advanceSession(
            current,
            selection: selection,
            context: buildWizardContext(domainTag: current.domainTag),
            assistantEngine: assistantEngine,
            routes: routes,
            providerGroups: providerGroups,
            selectedModelID: selectedModelID
        )
        storeWizardSession(next)
        log("wizard", "Advanced \(next.flow.rawValue) session to step \(next.currentStepIndex + 1)")
    }

    public func wizardGoBack(sessionID: String? = nil) {
        guard let current = wizardSession(id: sessionID) else { return }
        storeWizardSession(AdaptiveWizardEngine.goBack(current))
    }

    public func updateWizardControl(key: String, value: String, sessionID: String? = nil) {
        guard var current = wizardSession(id: sessionID) else { return }
        AdaptiveWizardEngine.updateLiveDraft(&current, controlKey: key, value: value)
        storeWizardSession(current)
    }

    public func applyActiveWizard() {
        guard let session = activeWizardSession else { return }
        do { try applyWizard(session) } catch {
            log("wizard_error", "Could not apply '\(session.id)': \(error.localizedDescription)")
        }
    }

    /// Writes the draft to the active system. Throws, leaving the session unapplied, if that fails.
    ///
    /// A refinement writes its own domain only, so a change made to another domain since it started stays.
    func applyWizard(_ applying: WizardSession) throws {
        var session = applying
        recordSnapshot()

        if let draftDS = session.accumulatedDraft.designSystem {
            var updated = draftDS
            if let active = activeDesignSystem {
                if let domain = session.craftDomain {
                    updated = active
                    domain.refinement.carry(from: draftDS, into: &updated)
                }
                updated.id = active.id
                updated.name = active.name
            }
            _ = try persistence.saveDesignSystem(updated)
            if let idx = designSystems.firstIndex(where: { $0.id == activeDesignSystemID }) {
                designSystems[idx] = updated
            } else {
                designSystems.append(updated)
                activeDesignSystemID = updated.id
            }

            if let emblem = session.accumulatedDraft.emblemSVG, !emblem.isEmpty {
                let bundleURL = persistence.bundleDirectoryURL(for: updated.id)
                let assetsDir = bundleURL.appendingPathComponent("assets", isDirectory: true)
                try? FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                let emblemURL = assetsDir.appendingPathComponent("wizard-emblem.svg")
                if PathValidator.isContained(child: emblemURL, within: bundleURL) {
                    try? Data(SVGSanitizer.sanitize(emblem).utf8).write(to: emblemURL, options: .atomic)
                }
            }
        }

        if let projName = session.accumulatedDraft.projectName, !projName.isEmpty,
           session.flow == .newProjectOnboarding {
            if !projects.contains(where: { $0.name.lowercased() == projName.lowercased() }) {
                createProject(name: projName, designSystemId: activeDesignSystemID)
            }
        }

        session.applied = true
        session.updatedAt = ISO8601DateFormatter().string(from: Date())
        storeWizardSession(session)
        persistSettings()
        scheduleMultiRepoRippleRecompute()
        log("wizard", "Applied \(session.flow.rawValue) session '\(session.id)'")
    }

    public func dismissWizard() {
        activeWizardSession = nil
    }

    public func refreshAssetForgeRefinements() async {
        let chips = await AdaptiveWizardEngine.assetForgeNextStepSuggestions(
            currentAsset: currentForgeAsset,
            designSystem: activeDesignSystem,
            assistantEngine: assistantEngine,
            routes: routes,
            providerGroups: providerGroups,
            selectedModelID: selectedModelID
        )
        assetForgeRefinements = chips
    }

    private func upsertAndPersistWizardSession(_ session: WizardSession) {
        if let idx = wizardSessions.firstIndex(where: { $0.id == session.id }) {
            wizardSessions[idx] = session
        } else {
            wizardSessions.insert(session, at: 0)
        }
        if wizardSessions.count > 40 {
            wizardSessions = Array(wizardSessions.prefix(40))
        }
        try? persistence.saveWizardSessions(wizardSessions)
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
        let content = StudioCommandExecutor.exportContent(for: ds, target: target, variant: designSystemPreviewVariant)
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
