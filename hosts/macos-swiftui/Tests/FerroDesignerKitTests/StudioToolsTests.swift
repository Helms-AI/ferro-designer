import XCTest
import FerroWebConnectorsKit
@testable import FerroDesignerKit

private final class RecordingURLOpener: URLOpening, @unchecked Sendable {
    @MainActor var opened: [URL] = []
    @MainActor func open(_ url: URL) -> Bool { opened.append(url); return true }
}

/// Records each sync and answers without touching disk or network.
private final class FakeStorageSync: StorageSyncing, @unchecked Sendable {
    struct Call: Equatable { let system: String; let provider: String; let allowed: Bool }
    private let lock = NSLock()
    private var recorded: [Call] = []
    private let live: LiveStorageSyncService
    var failing: Set<String> = []

    init(root: URL) { live = LiveStorageSyncService(iCloudRootURL: root.appendingPathComponent("no-icloud")) }
    var calls: [Call] { lock.withLock { recorded } }

    func probeProviders(configs: [String: StorageProviderConfig], secretStore: any SecretStoring, persistence: any PersistenceStoring) -> [StorageProviderRecord] {
        live.probeProviders(configs: configs, secretStore: secretStore, persistence: persistence)
    }

    func sync(system: DesignSystemModel, providerId: String, config: StorageProviderConfig?, persistence: any PersistenceStoring, policy: ProcessPolicy) async -> Result<String, StorageSyncError> {
        lock.withLock { recorded.append(Call(system: system.id, provider: providerId, allowed: policy.allowStorageSync && !policy.readOnlyDefault)) }
        return failing.contains(providerId) ? .failure(.syncFailed("offline")) : .success("synced \(system.id)")
    }

    func retryDeadLetters(items: [DeadLetterRecord], systems: [DesignSystemModel], configs: [String: StorageProviderConfig], persistence: any PersistenceStoring, policy: ProcessPolicy) async -> (succeeded: Int, remaining: [DeadLetterRecord]) {
        let remaining = items.filter { failing.contains($0.providerId) }
        return (items.count - remaining.count, remaining)
    }
}

@MainActor
private struct ServiceHarness {
    let root: URL
    let store: StudioStore
    let secrets = InMemorySecretStore()
    let opener = RecordingURLOpener()
    let storage: FakeStorageSync
    let registry: WebConnectorRegistryBridge

    /// `access` answers sign-ins, so no test opens a browser or reaches a service.
    init(
        assistant: any AssistantServing = ScriptedAssistant([]), access: StubConnectorAccess = StubConnectorAccess()
    ) throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-services-\(UUID().uuidString)", isDirectory: true)
        let persistence = DiskPersistenceStore(rootURL: root)
        _ = try persistence.saveDesignSystem(.ferroCoreDefault())
        var other = DesignSystemModel.ferroCoreDefault()
        other.id = "second"
        other.name = "Second"
        _ = try persistence.saveDesignSystem(other)
        try persistence.saveProjects([GitHubProject(id: "demo", name: "Demo", designSystemId: "ferro-core", repos: [])])
        storage = FakeStorageSync(root: root)
        registry = WebConnectorRegistryBridge(
            configDirectory: root.appendingPathComponent("connectors", isDirectory: true), mdmPolicyURL: nil, vault: InMemorySecretVault()
        )
        store = StudioStore(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: secrets,
            auditLogger: AuditLogger(fileURL: root.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: OfflineHarnessDiscovery(),
            assistantEngine: assistant,
            githubService: LiveGitHubService(processRunner: OfflineProcessRunner()),
            connectorService: LiveConnectorService(processRunner: OfflineProcessRunner(), registry: registry, access: access),
            webConnectorRegistry: registry,
            storageSyncService: storage,
            urlOpener: opener,
            processRunner: OfflineProcessRunner()
        )
        store.loadPersistedState()
        store.selectDesignSystem(id: "ferro-core")
        store.refreshConnectorsAndStorage()
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }

    @discardableResult
    func call(
        _ id: StudioCapabilityID, _ arguments: [String: ToolValue] = [:], origin: StudioToolOrigin = .assistant,
        confirmed: Bool = false, live: Bool = true, allowances: StudioToolAllowances = .init()
    ) async -> (isError: Bool, body: ToolValue) {
        let result = await StudioToolDispatcher(store: store, isLiveApp: live)
            .execute(id, arguments: StudioToolArguments(arguments), origin: origin, allowances: allowances, confirmed: confirmed)
        return (result.isError, ToolValue(json: result.json) ?? .null)
    }

    /// Everything a tool call may have written to a log.
    func loggedText() -> String {
        ["audit.jsonl", "mcp-events.jsonl"]
            .compactMap { try? String(contentsOf: root.appendingPathComponent($0), encoding: .utf8) }.joined()
    }
}

@MainActor
final class StudioToolsTests: XCTestCase {
    private func model(_ id: String, efforts: [String] = []) -> DetectedModel {
        DetectedModel(id: id, label: id, harnessId: "claude", effortValues: efforts, defaultEffort: efforts.first)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(condition(), "timed out")
    }

    // MARK: Navigation and undo

    func testNavigateOpensScreenAndSectionThenUndoAndRedo() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        h.store.screen = .projects
        var res = await h.call(.studioNavigate, ["section": "guardrails"])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.screen, .designSystem)
        XCTAssertEqual(h.store.designSystemSection, DesignSystemSection.guardrails.rawValue)

        let state = await h.call(.studioStateGet)
        XCTAssertEqual(state.body["screen"], "designSystem")
        XCTAssertEqual(state.body["section"], "guardrails")
        XCTAssertEqual(state.body["can_undo"], true)

        res = await h.call(.studioUndo)
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.screen, .projects)
        XCTAssertFalse(h.store.canUndo, "undo must not become an undo step")
        XCTAssertTrue(h.store.canRedo)
        res = await h.call(.studioRedo)
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.screen, .designSystem)
        XCTAssertFalse(h.store.canRedo)
        res = await h.call(.studioRedo)
        XCTAssertTrue(res.isError, "nothing to redo")
    }

    func testNavigateRejectsBadInputAndClosedApp() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        for arguments: [String: ToolValue] in [[:], ["screen": "nowhere"], ["section": "nope"], ["screen": "projects", "section": "colors"]] {
            let res = await h.call(.studioNavigate, arguments)
            XCTAssertTrue(res.isError, "\(arguments)")
        }
        for id in [StudioCapabilityID.studioStateGet, .studioNavigate, .studioUndo, .studioRedo, .connectorConnect] {
            let res = await h.call(id, ["screen": "projects", "connector": "figma"], live: false)
            XCTAssertTrue(res.isError, id.rawValue)
        }
    }

    // MARK: Models and routing

    func testModelSelectChecksModelAndEffort() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        h.store.providerGroups = [DetectedProviderGroup(provider: "Anthropic", harnessName: "Claude", authSummary: "", models: [
            model("a", efforts: ["low", "high"]), model("b")
        ])]
        var res = await h.call(.modelSelect, ["model": "a", "effort": "high"])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.persistence.loadSettings().selectedModelID, "a")
        XCTAssertEqual(h.store.persistence.loadSettings().aiEffort, "high")
        for arguments: [String: ToolValue] in [[:], ["model": "zzz"], ["effort": "extreme"], ["model": "b", "effort": "low"]] {
            res = await h.call(.modelSelect, arguments)
            XCTAssertTrue(res.isError, "\(arguments)")
        }
        XCTAssertEqual(h.store.selectedModelID, "a", "a rejected call changes nothing")
    }

    func testRouterOverrideAndMode() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        var res = await h.call(.routerSetOverride, ["specialty": "ui_design_eye", "provider": "codex"])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.persistence.loadSettings().routeOverrides["ui_design_eye"], "codex")
        res = await h.call(.routerSetOverride, ["specialty": "ui_design_eye", "provider": "made-up"])
        XCTAssertTrue(res.isError)
        res = await h.call(.routerSetOverride, ["specialty": "cooking", "provider": "codex"])
        XCTAssertTrue(res.isError)
        res = await h.call(.routerSetMode, ["mode": "director"])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.persistence.loadSettings().executionMode, .director)
    }

    // MARK: Conversations

    func testThreadDeleteNeedsConfirmationAndRemovesFromDisk() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        h.store.assistantConfig.accessMode = .workspace
        let doomed = h.store.createAssistantThread(title: "Doomed")
        let keep = h.store.createAssistantThread(title: "Keep")
        var res = await h.call(.assistantThreadDelete, ["thread_id": .string(doomed.id)])
        XCTAssertEqual(res.body["confirmation_required"], true)
        res = await h.call(.assistantThreadDelete, ["thread_id": .string(doomed.id)], confirmed: true)
        XCTAssertFalse(res.isError)
        let saved = h.store.conversationStore.loadArchive(for: .project("demo")).threads.map(\.id)
        XCTAssertFalse(saved.contains(doomed.id))
        XCTAssertTrue(saved.contains(keep.id))
        res = await h.call(.assistantThreadDelete, ["thread_id": .string(doomed.id)], confirmed: true)
        XCTAssertTrue(res.isError)
    }

    func testThreadDeleteInAnotherScope() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        h.store.setAssistantScopePreference(.global)
        let thread = h.store.createAssistantThread(title: "Global one")
        h.store.setAssistantScopePreference(.activeProject)
        var res = await h.call(.assistantThreadDelete, ["thread_id": .string(thread.id)], confirmed: true)
        XCTAssertTrue(res.isError, "it is not in the current scope")
        res = await h.call(.assistantThreadDelete, ["thread_id": .string(thread.id), "scope": "global"], confirmed: true)
        XCTAssertFalse(res.isError)
        XCTAssertFalse(h.store.conversationStore.loadArchive(for: .global).threads.contains { $0.id == thread.id })
    }

    func testScopeChangeDuringReplyKeepsTheReplyInItsOwnThread() async throws {
        let call = AssistantToolCall(name: "assistant_scope_set", arguments: StudioToolArguments(["scope": "global"]))
        let engine = ScriptedAssistant([
            AssistantReply(text: "Switching", modelLabel: "T", toolCalls: [call]), AssistantReply(text: "Done", modelLabel: "T")
        ])
        let h = try ServiceHarness(assistant: engine)
        defer { h.cleanUp() }
        h.store.assistantConfig.autoApplyProposals = true
        h.store.screen = .designSystem
        h.store.aiInput = "Use the global scope for chat"
        h.store.submitAssistantPrompt()
        try await waitUntil { h.store.assistantScopePreference == .global }
        XCTAssertTrue(h.store.conversationStore.loadArchive(for: .project("demo")).threads.flatMap(\.messages).contains { $0.text == "Done" })
        XCTAssertFalse(h.store.messages.contains { $0.text == "Done" })
    }

    func testAssistantConfigToolCannotLoosenItsOwnLimits() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        let before = h.store.assistantConfig
        for origin in [StudioToolOrigin.assistant, .mcp, .cli] {
            for arguments: [String: ToolValue] in [["access_mode": "unrestricted"], ["auto_apply": true], ["auto_apply": true, "timeout_seconds": 90]] {
                let res = await h.call(.assistantConfigSet, arguments, origin: origin)
                XCTAssertTrue(res.isError)
            }
        }
        XCTAssertEqual(h.store.assistantConfig, before)
        let res = await h.call(.assistantConfigSet, ["timeout_seconds": 90])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.persistence.loadSettings().assistantConfig.timeoutSeconds, 90)
    }

    // MARK: Connectors

    func testConnectorConfigureMergesAndRejectsUnsafeValues() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        var res = await h.call(.connectorConfigure, ["connector": "figma", "client_id": "public-id", "scopes": "file_read"])
        XCTAssertFalse(res.isError)
        res = await h.call(.connectorConfigure, ["connector": "figma", "token_url": "https://example.com/token", "scopes": ""])
        XCTAssertFalse(res.isError)
        let saved = h.store.persistence.loadSettings().connectorConfigs["figma"]
        XCTAssertEqual(saved, ConnectorOAuthConfig(clientId: "public-id", tokenURL: "https://example.com/token"))
        for arguments: [String: ToolValue] in [
            ["connector": "nope", "client_id": "x"], ["connector": "figma"],
            ["connector": "figma", "authorize_url": "http://example.com"],
            ["connector": "figma", "client_secret": "hunter2hunter2"]
        ] {
            res = await h.call(.connectorConfigure, arguments)
            XCTAssertTrue(res.isError, "\(arguments)")
        }
        XCTAssertEqual(h.store.connectorConfigs["figma"], saved)
    }

    func testSecretsPassedToToolsNeverReachTheLogs() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        await h.call(.connectorConfigure, ["connector": "figma", "client_secret": "hunter2hunter2"], origin: .mcp)
        await h.call(.connectorConfigure, ["connector": "figma", "nested": ["access_token": "hunter3hunter3"]], origin: .mcp)
        await h.call(.storageConfigure, ["provider": "s3-compatible", "endpoint_url": "https://user:hunter4@example.com/b?sig=hunter5"], origin: .mcp)
        let text = h.loggedText()
        XCTAssertTrue(text.contains("connector_configure"))
        XCTAssertFalse(text.contains("hunter"), text)
    }

    func testConnectorConnectStartsARealSignIn() async throws {
        let access = StubConnectorAccess(answers: [
            "mobbin": .waitsForThePerson,
            "figma": .fails(.signIn(
                code: "registration_refused",
                message: "The service did not accept this app. An administrator may need to allow it."
            )),
        ])
        let h = try ServiceHarness(access: access)
        defer { h.cleanUp() }
        var res = await h.call(.connectorConnect, ["connector": "figma"], origin: .mcp)
        XCTAssertEqual(res.body["policy_denied"], true)
        let allowed = StudioToolAllowances(connectorNetwork: true)
        res = await h.call(.connectorConnect, ["connector": "nope"], origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError)
        XCTAssertTrue(access.requested.isEmpty, "nothing started yet")

        // Mobbin needs no setup: one call, and the person finishes in the browser.
        res = await h.call(.connectorConnect, ["connector": "mobbin"], origin: .mcp, allowances: allowed)
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["status"], "waiting_for_person")
        XCTAssertEqual(access.requested, ["mobbin"])
        XCTAssertEqual(h.store.authenticatingConnectorID, "mobbin")
        XCTAssertFalse(h.store.policy.allowConnectorNetwork, "a one-call allowance must not change the saved policy")

        res = await h.call(.connectorConnect, ["connector": "figma"], origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError, "another sign-in is open")
        res = await h.call(.connectorConnect, ["connector": "mobbin", "cancel": true], origin: .mcp, allowances: allowed)
        XCTAssertFalse(res.isError)
        XCTAssertNil(h.store.authenticatingConnectorID)
        res = await h.call(.connectorConnect, ["connector": "mobbin", "cancel": true], origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError)

        // A service whose sign-in is not set up yet says so, and never asks for a client ID.
        res = await h.call(.connectorConnect, ["connector": "figma"], origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError)
        let answer = "\(res.body)".lowercased()
        XCTAssertTrue(answer.contains("not set up"), answer)
        for unwanted in ["client id", "client_id", "connector_configure"] {
            XCTAssertFalse(answer.contains(unwanted), answer)
        }
    }

    func testNetworkToolsCarryTheirPolicyGate() {
        for id in [StudioCapabilityID.connectorConnect, .connectorDiscoverOAuth, .mobbinSearch] {
            XCTAssertEqual(StudioCapabilityCatalog.descriptor(for: id)?.policyGate, .connectorNetwork, id.rawValue)
        }
        for id in [StudioCapabilityID.storageSync, .storageDlqRetry] {
            XCTAssertEqual(StudioCapabilityCatalog.descriptor(for: id)?.policyGate, .storageSync, id.rawValue)
        }
    }

    func testAccountDefaultDisconnectAndCustomRemoval() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        let work = try h.registry.linkAccount(providerID: "figma", label: "work", authSource: "test")
        let home = try h.registry.linkAccount(providerID: "figma", label: "home", authSource: "test")
        var res = await h.call(.connectorAccountSetDefault, ["account": .string(work.accountHandleID)])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.registry.loadAccounts().first(where: \.isDefault)?.label, "work")
        res = await h.call(.connectorAccountSetDefault, ["account": "acct_nope"])
        XCTAssertTrue(res.isError)

        res = await h.call(.connectorDisconnect, ["connector": "figma", "account": .string(home.accountHandleID)], confirmed: true)
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.registry.loadAccounts().map(\.label), ["work"])
        XCTAssertTrue(h.secrets.save(account: "connector.figma", secret: "tok-value"))
        h.store.assistantConfig.accessMode = .workspace
        res = await h.call(.connectorDisconnect, ["connector": "figma"])
        XCTAssertEqual(res.body["confirmation_required"], true)
        res = await h.call(.connectorDisconnect, ["connector": "figma"], confirmed: true)
        XCTAssertFalse(res.isError)
        XCTAssertFalse(h.secrets.hasSecret(account: "connector.figma"))
        XCTAssertTrue(h.registry.loadAccounts().isEmpty)
        res = await h.call(.connectorDisconnect, ["connector": "figma"], confirmed: true)
        XCTAssertTrue(res.isError, "nothing left to disconnect")

        _ = try h.registry.addCustomService(id: "my-api", displayName: "My API", issuerURL: "https://example.com")
        h.store.refreshConnectorsAndStorage()
        XCTAssertTrue(h.secrets.save(account: "connector.my-api", secret: "tok-value"))
        res = await h.call(.connectorRemoveCustom, ["connector": "figma"], confirmed: true)
        XCTAssertTrue(res.isError, "built-in services can't be removed")
        res = await h.call(.connectorRemoveCustom, ["connector": "my-api"], confirmed: true)
        XCTAssertFalse(res.isError)
        XCTAssertFalse(h.store.connectors.contains { $0.id == "my-api" })
        XCTAssertFalse(h.secrets.hasSecret(account: "connector.my-api"))
    }

    // MARK: Storage

    func testStorageSyncHonoursSystemProviderAndPolicy() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        let allowed = StudioToolAllowances(storageSync: true)
        var res = await h.call(.storageSync, ["provider": "local-vault"], origin: .mcp)
        XCTAssertEqual(res.body["policy_denied"], true)
        res = await h.call(.storageSync, ["system": "ghost"], origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError)
        res = await h.call(.storageSync, ["provider": "s3"], origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError)
        res = await h.call(.storageSync, ["provider": "s3-compatible"], origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError, "not configured")
        XCTAssertEqual(h.storage.calls, [])

        h.store.configureStorageProvider(id: "s3-compatible", config: StorageProviderConfig(endpointURL: "https://example.com"))
        res = await h.call(.storageSync, ["system": "second", "provider": "s3-compatible"])
        XCTAssertTrue(res.isError, "the in-app assistant follows the saved policy")
        res = await h.call(.storageSync, ["system": "second", "provider": "s3-compatible"], origin: .mcp, allowances: allowed)
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(h.storage.calls, [.init(system: "second", provider: "s3-compatible", allowed: true)])
        XCTAssertEqual(h.store.activeDesignSystemID, "ferro-core")
    }

    func testFailedSyncIsQueuedAndRetried() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        let allowed = StudioToolAllowances(storageSync: true)
        var res = await h.call(.storageDlqRetry, origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError, "nothing is queued")
        h.store.configureStorageProvider(id: "s3-compatible", config: StorageProviderConfig(endpointURL: "https://example.com"))
        h.storage.failing = ["s3-compatible"]
        res = await h.call(.storageSync, ["provider": "all"], origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError)
        XCTAssertEqual(h.store.persistence.loadDeadLetters().map(\.providerId), ["s3-compatible"])
        res = await h.call(.storageDlqRetry, origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError, "it still fails")
        h.storage.failing = []
        res = await h.call(.storageDlqRetry, origin: .mcp, allowances: allowed)
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.persistence.loadDeadLetters().count, 0)
    }

    func testRetryNeverUploadsADifferentSystem() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        let outcome = await LiveStorageSyncService(iCloudRootURL: h.root).retryDeadLetters(
            items: [DeadLetterRecord(id: "1", providerId: "local-vault", designSystemId: "deleted", reason: "offline")],
            systems: h.store.designSystems, configs: [:], persistence: h.store.persistence, policy: ProcessPolicy()
        )
        XCTAssertEqual(outcome.succeeded, 0)
        XCTAssertEqual(outcome.remaining.count, 1)
    }

    func testStorageConfigureAndListHideCredentials() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        var res = await h.call(.storageConfigure, ["provider": "nextcloud-webdav", "endpoint_url": "https://cloud.example.com/dav"])
        XCTAssertFalse(res.isError)
        res = await h.call(.storageConfigure, ["provider": "git", "folder": .string(h.root.path)])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.persistence.loadSettings().storageConfigs["git"]?.localFolderPath, h.root.path)
        for arguments: [String: ToolValue] in [
            ["provider": "local-vault", "folder": .string(h.root.path)], ["provider": "ghost", "folder": .string(h.root.path)],
            ["provider": "git"], ["provider": "git", "endpoint_url": "https://example.com"], ["provider": "git", "folder": "relative/path"],
            ["provider": "s3-compatible", "endpoint_url": "https://k:v@example.com"], ["provider": "s3-compatible", "endpoint_url": "ftp://example.com"]
        ] {
            res = await h.call(.storageConfigure, arguments)
            XCTAssertTrue(res.isError, "\(arguments)")
        }
        // A person may have typed credentials into the settings sheet.
        h.store.configureStorageProvider(id: "s3-compatible", config: StorageProviderConfig(endpointURL: "https://key:hunter6@example.com/b?sig=hunter7"))
        let result = await StudioToolDispatcher(store: h.store, isLiveApp: true)
            .execute(.storageListProviders, arguments: StudioToolArguments(), origin: .assistant)
        XCTAssertFalse(result.isError)
        XCTAssertTrue(result.json.contains("cloud.example.com"))
        XCTAssertFalse(result.json.contains("hunter"), result.json)
    }
}
