import XCTest
@testable import FerroDesignerKit

/// Offline fakes and a temporary store for tool tests.
struct OfflineProcessRunner: ProcessRunning {
    func resolveExecutable(_ name: String) -> String? { nil }
    func run(executable: String, args: [String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
        ProcessResult(exitCode: 127, stdout: "", stderr: "not installed")
    }
}

struct OfflineHarnessDiscovery: HarnessDiscovering {
    func discover() async -> HarnessDiscoverySnapshot {
        HarnessDiscoverySnapshot(detectedHarnessIDs: [], configuredMcpServerNames: [], providerGroups: [], ollamaReachable: false)
    }
}

/// Replays scripted replies and records each context it was given.
final class ScriptedAssistant: AssistantServing, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [AssistantReply]
    private var seen: [AssistantContext] = []

    init(_ replies: [AssistantReply]) { self.replies = replies }

    var contexts: [AssistantContext] { lock.withLock { seen } }

    func respond(prompt: String, modelID: String, modelLabel: String, context: AssistantContext) async -> Result<AssistantReply, AssistantError> {
        lock.withLock {
            seen.append(context)
            return replies.isEmpty ? .failure(.failed("script ended")) : .success(replies.removeFirst())
        }
    }
}

@MainActor
struct ToolHarness {
    let root: URL
    let store: StudioStore

    /// Store with one Ferro Core system ("ferro-core") and one project ("demo") bound to it.
    init(
        assistantEngine: any AssistantServing = ScriptedAssistant([]),
        assetGenerator: any AssetGenerating = LiveHarnessAssetGenerator(processRunner: OfflineProcessRunner()),
        githubService: any GitHubServing = LiveGitHubService(processRunner: OfflineProcessRunner()),
        processRunner: any ProcessRunning = OfflineProcessRunner()
    ) throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-tools-\(UUID().uuidString)", isDirectory: true)
        let persistence = DiskPersistenceStore(rootURL: root)
        _ = try persistence.saveDesignSystem(.ferroCoreDefault())
        try persistence.saveProjects([GitHubProject(id: "demo", name: "Demo", designSystemId: "ferro-core", repos: [])])
        store = StudioStore(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: root.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: OfflineHarnessDiscovery(),
            assetGenerator: assetGenerator,
            assistantEngine: assistantEngine,
            githubService: githubService,
            webConnectorRegistry: WebConnectorRegistryBridge(configDirectory: root.appendingPathComponent("connectors", isDirectory: true)),
            claudeDiscovery: LiveClaudeDesignDiscoveryService(
                claudeRootURL: root.appendingPathComponent("claude", isDirectory: true),
                processRunner: OfflineProcessRunner()
            ),
            processRunner: processRunner
        )
        store.loadPersistedState()
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }

    @discardableResult
    func call(
        _ id: StudioCapabilityID,
        _ arguments: [String: ToolValue] = [:],
        origin: StudioToolOrigin = .assistant,
        confirmed: Bool = false,
        live: Bool = true
    ) async -> (isError: Bool, body: ToolValue) {
        let result = await StudioToolDispatcher(store: store, isLiveApp: live)
            .execute(id, arguments: StudioToolArguments(arguments), origin: origin, confirmed: confirmed)
        return (result.isError, ToolValue(json: result.json) ?? .null)
    }
}
