import FerroWebConnectorsKit
import Foundation
@testable import FerroDesignerKit

/// Records the pages a store asks to open. No page opens.
final class RecordedPageOpener: URLOpening, @unchecked Sendable {
    @MainActor private(set) var opened: [URL] = []

    @MainActor
    func open(_ url: URL) -> Bool {
        opened.append(url)
        return true
    }
}

extension WebConnectorRegistryBridge {
    /// A connector registry for a test. Its accounts live in `directory` and its secrets in memory.
    /// It reads no managed policy file and no Keychain.
    static func isolated(in directory: URL) -> WebConnectorRegistryBridge {
        WebConnectorRegistryBridge(configDirectory: directory, mdmPolicyURL: nil, vault: InMemorySecretVault(), registeredApps: nil)
    }
}

extension StudioStore {
    /// A store for a test. It keeps its files in the folder of `persistence` and reaches nothing of
    /// the person who runs the test: no data folder, no Keychain, no command line tool, no browser
    /// and no network.
    ///
    /// A test names only the services it has a double for. `StudioStore.init` would fill every
    /// service it is not given with the live one, so tests must not call it. `TestIsolationTests`
    /// fails when one does.
    ///
    /// The core is the repository's own program, so the store may find the one this checkout built.
    @MainActor
    static func isolated(
        coreBridge: FerroCoreBridge = FerroCoreBridge(binaryURL: nil),
        secretStore: any SecretStoring = InMemorySecretStore(),
        auditLogger: AuditLogger? = nil,
        mcpTrafficStore: McpTrafficStore? = nil,
        persistence: any PersistenceStoring,
        harnessDiscovery: any HarnessDiscovering = OfflineHarnessDiscovery(),
        assetGenerator: (any AssetGenerating)? = nil,
        imageGenerator: (any ImageGenerating)? = nil,
        assistantEngine: any AssistantServing = ScriptedAssistant([]),
        githubService: (any GitHubServing)? = nil,
        repoRecommender: (any RepoRecommending)? = nil,
        connectorService: (any ConnectorServing)? = nil,
        webConnectorRegistry: WebConnectorRegistryBridge? = nil,
        mobbinBridge: MobbinBridgeService? = nil,
        designMarkdownLibrary: any DesignMarkdownLibrary = OfflineDesignMarkdownLibrary(),
        storageSyncService: (any StorageSyncing)? = nil,
        claudeDiscovery: (any ClaudeDesignDiscovering)? = nil,
        urlOpener: any URLOpening = RecordedPageOpener(),
        processRunner: any ProcessRunning = OfflineProcessRunner()
    ) -> StudioStore {
        let root = persistence.rootURL
        return StudioStore(
            coreBridge: coreBridge,
            secretStore: secretStore,
            auditLogger: auditLogger ?? AuditLogger(fileURL: root.appendingPathComponent("audit.jsonl")),
            mcpTrafficStore: mcpTrafficStore,
            persistence: persistence,
            harnessDiscovery: harnessDiscovery,
            assetGenerator: assetGenerator ?? LiveHarnessAssetGenerator(processRunner: OfflineProcessRunner()),
            imageGenerator: imageGenerator ?? HarnessImageGenerator(processRunner: OfflineProcessRunner()),
            assistantEngine: assistantEngine,
            githubService: githubService ?? LiveGitHubService(processRunner: OfflineProcessRunner(), searchRoots: []),
            // The recommender asks a model. It gets the test's engine, never a live one.
            repoRecommender: repoRecommender ?? LiveRepoRecommendationService(assistantEngine: assistantEngine),
            connectorService: connectorService,
            webConnectorRegistry: webConnectorRegistry
                ?? .isolated(in: root.appendingPathComponent("connectors", isDirectory: true)),
            mobbinBridge: mobbinBridge,
            designMarkdownLibrary: designMarkdownLibrary,
            storageSyncService: storageSyncService ?? LiveStorageSyncService(
                processRunner: OfflineProcessRunner(),
                iCloudRootURL: root.appendingPathComponent("icloud", isDirectory: true)
            ),
            claudeDiscovery: claudeDiscovery ?? LiveClaudeDesignDiscoveryService(
                claudeRootURL: root.appendingPathComponent("claude", isDirectory: true),
                processRunner: OfflineProcessRunner()
            ),
            urlOpener: urlOpener,
            processRunner: processRunner
        )
    }
}

/// The store a tool call gets in a test when it finds no open app. See `StudioStore.isolated`.
struct IsolatedHeadlessStudio: HeadlessStudioBuilding {
    @MainActor
    func makeStore(coreBridge: FerroCoreBridge, persistence: DiskPersistenceStore, connectorsDirectory: URL?) -> StudioStore {
        StudioStore.isolated(
            coreBridge: coreBridge,
            persistence: persistence,
            webConnectorRegistry: connectorsDirectory.map { .isolated(in: $0) }
        )
    }
}
