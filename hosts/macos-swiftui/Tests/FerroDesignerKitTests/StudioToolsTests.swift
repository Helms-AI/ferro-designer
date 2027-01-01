import XCTest
import FerroWebConnectorsAgent
import FerroWebConnectorsKit
import FerroWebConnectorsOAuth
@testable import FerroDesignerKit

private final class RecordingURLOpener: URLOpening, @unchecked Sendable {
    @MainActor var opened: [URL] = []
    @MainActor func open(_ url: URL) -> Bool { opened.append(url); return true }
}

/// A service that takes every request, so a sign-out can be told to it. Nothing here leaves the test.
private final class AcceptingService: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [URLRequest] = []

    var requests: [URLRequest] { lock.withLock { log } }

    func send(_ request: URLRequest) async throws -> HTTPReply {
        lock.withLock { log.append(request) }
        return HTTPReply(statusCode: 200, headers: [:], body: Data())
    }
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

    func probeProviders(configs: [String: StorageProviderConfig], persistence: any PersistenceStoring) -> [StorageProviderRecord] {
        live.probeProviders(configs: configs, persistence: persistence)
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
    /// With `engineTransport`, ferro-web's own sign-in engine runs instead and talks only to that transport.
    /// `lockedServices` are locked by an organization policy file.
    init(
        assistant: any AssistantServing = ScriptedAssistant([]), access: StubConnectorAccess = StubConnectorAccess(),
        engineTransport: (any HTTPTransport)? = nil, lockedServices: [String] = []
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
        var organizationPolicy: URL?
        if !lockedServices.isEmpty {
            let file = root.appendingPathComponent("organization-policy.json")
            let locked = lockedServices.map { ProviderSpec(id: $0, displayName: $0.capitalized, blockedByPolicy: true) }
            try JSONEncoder().encode(CatalogDocument(providers: locked)).write(to: file)
            organizationPolicy = file
        }
        registry = WebConnectorRegistryBridge(
            configDirectory: root.appendingPathComponent("connectors", isDirectory: true),
            mdmPolicyURL: organizationPolicy, vault: InMemorySecretVault()
        )
        let signIns: any ConnectorAccess
        if let engineTransport {
            signIns = registry.inAppConnectorAccess(urlOpener: opener, transport: engineTransport)
        } else {
            signIns = access
        }
        store = StudioStore(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: secrets,
            auditLogger: AuditLogger(fileURL: root.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: OfflineHarnessDiscovery(),
            assistantEngine: assistant,
            githubService: LiveGitHubService(processRunner: OfflineProcessRunner()),
            connectorService: LiveConnectorService(processRunner: OfflineProcessRunner(), registry: registry, access: signIns),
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

    /// Saves a sign-in the way the sign-in engine does: one account, one Keychain item.
    /// `revocation` is where the service takes a sign-out, when it takes one.
    @discardableResult
    func signIn(
        to service: String, label: String = "default", refreshToken: String? = nil, revocation: String? = nil
    ) throws -> AccountRecord {
        let account = try registry.metadataStore.connectAccount(providerID: service, label: label, authSource: "test").account
        try registry.grantVault.storeGrant(
            StoredGrant(
                accessToken: ZeroizingBuffer(utf8String: "access-\(label)"),
                refreshToken: refreshToken.map { ZeroizingBuffer(utf8String: $0) },
                expiresAt: nil, scope: nil, issuer: "https://auth.example.com", clientID: "client-1",
                clientAuth: .none, resource: nil,
                tokenEndpoint: try XCTUnwrap(URL(string: "https://auth.example.com/token")),
                revocationEndpoint: revocation.flatMap(URL.init(string:))
            ),
            for: try AccountHandleID(value: account.accountHandleID)
        )
        store.refreshConnectorsAndStorage()
        return account
    }

    /// One service as `connector_list` reports it.
    func listed(_ service: String) async -> ToolValue? {
        await call(.connectorList).body["providers"]?.arrayValue?.first { $0["id"] == .string(service) }
    }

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
        // Only a service the person added takes OAuth settings.
        _ = try h.registry.addCustomService(id: "my-api", displayName: "My API", issuerURL: "https://example.com")
        h.store.refreshConnectorsAndStorage()
        var res = await h.call(.connectorConfigure, ["connector": "my-api", "client_id": "public-id", "scopes": "file_read"])
        XCTAssertFalse(res.isError)
        res = await h.call(.connectorConfigure, ["connector": "my-api", "token_url": "https://example.com/token", "scopes": ""])
        XCTAssertFalse(res.isError)
        let saved = h.store.persistence.loadSettings().connectorConfigs["my-api"]
        XCTAssertEqual(saved, ConnectorOAuthConfig(clientId: "public-id", tokenURL: "https://example.com/token"))
        for arguments: [String: ToolValue] in [
            ["connector": "nope", "client_id": "x"], ["connector": "my-api"],
            ["connector": "my-api", "authorize_url": "http://example.com"],
            ["connector": "my-api", "client_secret": "hunter2hunter2"]
        ] {
            res = await h.call(.connectorConfigure, arguments)
            XCTAssertTrue(res.isError, "\(arguments)")
        }
        XCTAssertEqual(h.store.connectorConfigs["my-api"], saved)
    }

    func testConnectorConfigureRefusesABuiltInService() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        for service in ["figma", "mobbin", "claude-design"] {
            let res = await h.call(.connectorConfigure, ["connector": .string(service), "client_id": "public-id"])
            XCTAssertTrue(res.isError, service)
            XCTAssertEqual(res.body["error"], .string("\(service) signs in with one click; use connector_connect"))
        }
        // S3 has no browser sign-in at all, so it has no OAuth settings either.
        let res = await h.call(.connectorConfigure, ["connector": "s3", "client_id": "public-id"])
        XCTAssertTrue(res.isError)
        XCTAssertEqual(res.body["error"], "s3 uses access keys; it has no OAuth settings")
        XCTAssertTrue(h.store.connectorConfigs.isEmpty)
        XCTAssertTrue(h.store.persistence.loadSettings().connectorConfigs.isEmpty)
    }

    // MARK: Connector list

    func testConnectorListSaysWhereEveryServiceStands() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        let res = await h.call(.connectorList)
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["provider_count"], 12)
        let services = try XCTUnwrap(res.body["providers"]?.arrayValue)
        XCTAssertEqual(services.count, 12)
        let states: [ToolValue] = ["not_connected", "connecting", "connected", "needs_sign_in", "unavailable", "locked"]
        let signIns: [ToolValue] = ["one_click", "access_key", "command_line", "not_offered"]
        for service in services {
            XCTAssertTrue(service["state"].map(states.contains) ?? false, "\(service)")
            XCTAssertTrue(service["sign_in"].map(signIns.contains) ?? false, "\(service)")
        }
        // Only GitHub signs in through a command line tool of its own.
        XCTAssertEqual(services.filter { $0["sign_in"] == "command_line" }.map { $0["id"] }, ["github"])

        let mobbin = await h.listed("mobbin")
        XCTAssertEqual(mobbin?["name"], "Mobbin")
        XCTAssertEqual(mobbin?["state"], "not_connected")
        XCTAssertEqual(mobbin?["sign_in"], "one_click")
        XCTAssertNil(mobbin?["reason"])
        XCTAssertEqual(mobbin?["accounts"], [])

        let s3 = await h.listed("s3")
        XCTAssertEqual(s3?["state"], "not_connected")
        XCTAssertEqual(s3?["sign_in"], "access_key")
        XCTAssertEqual(s3?["reason"], "Uses access keys, not a browser sign-in.")
    }

    func testAnAssistantToolsServerOrAnOldTokenIsNotASignIn() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        // One of the person's assistant tools has its own Mobbin server. Ferro Designer cannot use it.
        h.store.configuredMcpServerNames = ["mobbin-mcp"]
        let mobbin = await h.listed("mobbin")
        XCTAssertEqual(mobbin?["state"], "not_connected")
        XCTAssertEqual(mobbin?["assistant_mcp_server"], "mobbin-mcp")

        // A bare token from an older version belongs to no account, so nothing can act with it.
        XCTAssertTrue(h.secrets.save(account: "connector.figma", secret: "tok-value"))
        let res = await h.call(.connectorList)
        let figma = res.body["providers"]?.arrayValue?.first { $0["id"] == "figma" }
        XCTAssertEqual(figma?["state"], "not_connected")
        XCTAssertNil(figma?["assistant_mcp_server"])
        XCTAssertFalse(res.body.jsonString.contains("tok-value"), "a list never carries a token")
    }

    func testConnectorListReadsAnotherRegistryWhenAskedTo() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        let other = h.root.appendingPathComponent("other-connectors", isDirectory: true)
        _ = try WebConnectorRegistryBridge(configDirectory: other, mdmPolicyURL: nil, vault: InMemorySecretVault())
            .addCustomService(id: "elsewhere", displayName: "Elsewhere", issuerURL: "https://example.com")

        var res = await h.call(.connectorList, ["connectors_dir": .string(other.path)])
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["connectors_dir"], .string(other.path))
        XCTAssertEqual(res.body["provider_count"], 13)
        XCTAssertTrue(res.body["providers"]?.arrayValue?.contains { $0["id"] == "elsewhere" } ?? false)

        // Without the argument, and with the app's own folder, the app's registry answers.
        let own = h.registry.configDirectory.path
        for arguments: [String: ToolValue] in [[:], ["connectors_dir": .string(own)]] {
            res = await h.call(.connectorList, arguments)
            XCTAssertEqual(res.body["connectors_dir"], .string(own))
            XCTAssertEqual(res.body["provider_count"], 12)
        }
    }

    func testConnectorListFollowsASignInUntilThePersonCancels() async throws {
        let h = try ServiceHarness(access: StubConnectorAccess(answers: ["mobbin": .waitsForThePerson]))
        defer { h.cleanUp() }
        let allowed = StudioToolAllowances(connectorNetwork: true)

        await h.call(.connectorConnect, ["connector": "mobbin"], origin: .mcp, allowances: allowed)
        var mobbin = await h.listed("mobbin")
        XCTAssertEqual(mobbin?["state"], "connecting")
        XCTAssertEqual(mobbin?["reason"], "Finish signing in in your browser.")

        await h.call(.connectorConnect, ["connector": "mobbin", "cancel": true], origin: .mcp, allowances: allowed)
        mobbin = await h.listed("mobbin")
        XCTAssertEqual(mobbin?["state"], "not_connected")
        XCTAssertNil(mobbin?["reason"], "a sign-in the person cancelled leaves no reason behind")
    }

    func testTheConnectorsScreenRowsSayTheSameAsTheList() async throws {
        let h = try ServiceHarness(access: StubConnectorAccess(answers: ["linear": .waitsForThePerson]))
        defer { h.cleanUp() }
        func row(_ id: String) throws -> ConnectorRow { try XCTUnwrap(h.store.connectorRows().first { $0.id == id }) }
        XCTAssertEqual(h.store.connectorRows().map(\.id), h.store.connectors.map(\.id))

        // Connector Network is off until the person turns it on. The button says what to change.
        XCTAssertFalse(h.store.policy.allowsConnectorSignIn)
        XCTAssertEqual(try row("linear").action, .connect)
        XCTAssertTrue(try row("linear").actionIsBlocked)
        XCTAssertEqual(try row("linear").status, "Turn on Connector Network in Settings")

        h.store.policy.readOnlyDefault = false
        h.store.policy.allowConnectorNetwork = true
        XCTAssertTrue(h.store.policy.allowsConnectorSignIn)
        XCTAssertFalse(try row("linear").actionIsBlocked)
        XCTAssertEqual(try row("linear").status, "Not connected")

        // The sign-in page is open: the row waits with the person and offers Cancel.
        h.store.connectConnector(id: "linear")
        XCTAssertEqual(try row("linear").state, .connecting)
        XCTAssertEqual(try row("linear").action, .cancel)
        h.store.cancelConnectorAuth()
        XCTAssertEqual(try row("linear").action, .connect)

        // A saved sign-in names its account, unless nobody named it.
        try h.signIn(to: "notion", label: "work")
        try h.signIn(to: "mobbin")
        await h.store.refreshConnectorsAndStorageAsync()
        XCTAssertEqual(try row("notion").status, "Connected · work")
        XCTAssertEqual(try row("notion").menuTitle, "Account")
        XCTAssertEqual(try row("mobbin").status, "Connected")
        XCTAssertEqual(h.store.connectorRows().filter { $0.state == .connected }.map(\.id).sorted(), ["mobbin", "notion"])

        // A token an older version left can be removed from the row's menu.
        XCTAssertTrue(h.secrets.save(account: "connector.figma", secret: "old-token"))
        XCTAssertTrue(try row("figma").menu.contains(.removeOldSignIn))
        XCTAssertFalse(try row("linear").menu.contains(.removeOldSignIn))
    }

    func testConnectorListShowsASavedSignInAndAnExpiredOne() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        let account = try h.signIn(to: "mobbin", label: "work", refreshToken: "refresh-1")

        let res = await h.call(.connectorList)
        var mobbin = res.body["providers"]?.arrayValue?.first { $0["id"] == "mobbin" }
        XCTAssertEqual(mobbin?["state"], "connected")
        XCTAssertNil(mobbin?["reason"])
        XCTAssertEqual(mobbin?["default_account"], "work")
        XCTAssertEqual(mobbin?["accounts"]?.arrayValue?.count, 1)
        let listedAccount = mobbin?["accounts"]?.arrayValue?.first
        XCTAssertEqual(listedAccount?["account"], .string(account.accountHandleID))
        XCTAssertEqual(listedAccount?["label"], "work")
        XCTAssertEqual(listedAccount?["is_default"], true)
        for token in ["access-work", "refresh-1"] {
            XCTAssertFalse(res.body.jsonString.contains(token), "a list never carries a token")
        }

        // Mobbin turned the sign-in down and it could not be renewed.
        try h.registry.metadataStore.updateStatus(handleID: account.accountHandleID, status: .needsReauth)
        mobbin = await h.listed("mobbin")
        XCTAssertEqual(mobbin?["state"], "needs_sign_in")
        XCTAssertEqual(mobbin?["reason"], "The sign-in expired. Connect again.")
    }

    func testConnectorListKeepsTheReasonASignInFailed() async throws {
        let access = StubConnectorAccess(answers: [
            "figma": .fails(.signIn(
                code: "registration_refused",
                message: "The service did not accept this app. An administrator may need to allow it."
            )),
            "linear": .fails(.signIn(
                code: "plan_required", message: "Your plan for this service does not include this access."
            )),
        ])
        let h = try ServiceHarness(access: access)
        defer { h.cleanUp() }
        let allowed = StudioToolAllowances(connectorNetwork: true)

        // No app is registered with Figma for this build, so it cannot sign in until that changes.
        await h.call(.connectorConnect, ["connector": "figma"], origin: .mcp, allowances: allowed)
        let figma = await h.listed("figma")
        XCTAssertEqual(figma?["state"], "unavailable")
        XCTAssertEqual(figma?["sign_in"], "one_click")
        XCTAssertEqual(figma?["reason"], "Sign-in for Figma is not set up in this build of Ferro Designer yet.")

        // Linear refused this account. The person can try again, so it stays open to a sign-in.
        let res = await h.call(.connectorConnect, ["connector": "linear"], origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError)
        XCTAssertEqual(res.body["status"], "failed")
        XCTAssertEqual(res.body["failure"], "plan_required")
        var linear = await h.listed("linear")
        XCTAssertEqual(linear?["state"], "not_connected")
        XCTAssertEqual(linear?["reason"], "Your plan for this service does not include this access.")

        // A saved sign-in is the newer fact: the old reason goes.
        try h.signIn(to: "linear")
        linear = await h.listed("linear")
        XCTAssertEqual(linear?["state"], "connected")
        XCTAssertNil(linear?["reason"])
    }

    func testAFailureReasonNeverCarriesACredential() async throws {
        let access = StubConnectorAccess(answers: [
            "notion": .fails(.signIn(
                code: "token_exchange_failed",
                message: "The service refused https://auth.example.com/token?code=one-time-code-123"
            )),
        ])
        let h = try ServiceHarness(access: access)
        defer { h.cleanUp() }

        let res = await h.call(
            .connectorConnect, ["connector": "notion"], origin: .mcp, allowances: StudioToolAllowances(connectorNetwork: true)
        )
        let safe = "The service refused https://auth.example.com/token?[REDACTED]"
        XCTAssertEqual(res.body["message"], .string(safe))
        let notion = await h.listed("notion")
        XCTAssertEqual(notion?["reason"], .string(safe))
    }

    func testALockedServiceAndAnAddedOneWithoutAClientIDCannotSignIn() async throws {
        let access = StubConnectorAccess()
        let h = try ServiceHarness(access: access, lockedServices: ["dropbox"])
        defer { h.cleanUp() }
        let allowed = StudioToolAllowances(connectorNetwork: true)

        let dropbox = await h.listed("dropbox")
        XCTAssertEqual(dropbox?["state"], "locked")
        XCTAssertEqual(dropbox?["reason"], "Locked by your organization.")
        var res = await h.call(.connectorConnect, ["connector": "dropbox"], origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError)
        XCTAssertEqual(res.body["status"], "failed")
        XCTAssertEqual(res.body["failure"], "policy_denied")
        XCTAssertEqual(res.body["message"], "Your organization has locked this service.")

        _ = try h.registry.addCustomService(
            id: "my-api", displayName: "My API", issuerURL: "https://example.com",
            authorizeURL: "https://example.com/authorize", tokenURL: "https://example.com/token"
        )
        h.store.refreshConnectorsAndStorage()
        var mine = await h.listed("my-api")
        XCTAssertEqual(mine?["state"], "unavailable")
        XCTAssertEqual(mine?["sign_in"], "one_click")
        XCTAssertEqual(mine?["reason"], "Needs your own OAuth client ID before it can sign in.")
        res = await h.call(.connectorConnect, ["connector": "my-api"], origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError)
        XCTAssertEqual(res.body["status"], "failed")
        XCTAssertEqual(res.body["failure"], "needs_client_id")
        XCTAssertEqual(res.body["message"], "my-api needs your own OAuth client ID; set client_id with connector_configure first")
        XCTAssertTrue(access.requested.isEmpty, "neither service reached the sign-in engine")

        res = await h.call(.connectorConfigure, ["connector": "my-api", "client_id": "public-id"])
        XCTAssertFalse(res.isError, "\(res.body)")
        mine = await h.listed("my-api")
        XCTAssertEqual(mine?["state"], "not_connected")
        XCTAssertNil(mine?["reason"])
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
        XCTAssertEqual(res.body["connector"], "mobbin")
        XCTAssertNil(res.body["failure"])
        XCTAssertEqual(access.requested, ["mobbin"])
        XCTAssertEqual(h.store.authenticatingConnectorID, "mobbin")
        XCTAssertFalse(h.store.policy.allowConnectorNetwork, "a one-call allowance must not change the saved policy")

        res = await h.call(.connectorConnect, ["connector": "figma"], origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError, "another sign-in is open")
        res = await h.call(.connectorConnect, ["connector": "mobbin", "cancel": true], origin: .mcp, allowances: allowed)
        XCTAssertFalse(res.isError)
        XCTAssertEqual(res.body["status"], "cancelled")
        XCTAssertNil(h.store.authenticatingConnectorID)
        res = await h.call(.connectorConnect, ["connector": "mobbin", "cancel": true], origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError)

        // A service whose sign-in is not set up yet says so, and never asks for a client ID.
        res = await h.call(.connectorConnect, ["connector": "figma"], origin: .mcp, allowances: allowed)
        XCTAssertTrue(res.isError)
        XCTAssertEqual(res.body["connector"], "figma")
        XCTAssertEqual(res.body["status"], "failed")
        XCTAssertEqual(res.body["failure"], "setup_unavailable")
        XCTAssertEqual(res.body["message"], "Sign-in for Figma is not set up in this build of Ferro Designer yet.")
        let answer = "\(res.body)".lowercased()
        XCTAssertTrue(answer.contains("not set up"), answer)
        for unwanted in ["client id", "client_id", "connector_configure"] {
            XCTAssertFalse(answer.contains(unwanted), answer)
        }

        // A sign-in that finishes before the call returns says so.
        res = await h.call(.connectorConnect, ["connector": "notion"], origin: .mcp, allowances: allowed)
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["connector"], "notion")
        XCTAssertEqual(res.body["status"], "connected")
        XCTAssertNil(res.body["failure"])
    }

    func testDisconnectSignsOutAtTheServiceToo() async throws {
        let service = AcceptingService()
        let h = try ServiceHarness(engineTransport: service)
        defer { h.cleanUp() }
        // The first account's service takes a sign-out. The second's has nowhere to send one.
        let work = try h.signIn(
            to: "figma", label: "work", refreshToken: "refresh-work", revocation: "https://auth.example.com/revoke"
        )
        let home = try h.signIn(to: "figma", label: "home")

        var res = await h.call(.connectorDisconnect, ["connector": "figma", "account": .string(work.accountHandleID)], confirmed: true)
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["accounts"], [["account": .string(work.accountHandleID), "outcome": "revoked"]])
        XCTAssertEqual(res.body["message"], "Signed out of Figma on this Mac and at the service.")
        XCTAssertEqual(service.requests.map(\.url?.absoluteString), ["https://auth.example.com/revoke"])
        XCTAssertEqual(service.requests.first?.formFields["token"], "refresh-work")
        XCTAssertFalse(res.body.jsonString.contains("refresh-work"), "the answer never carries a token")
        XCTAssertNil(try h.registry.grantVault.loadGrant(for: AccountHandleID(value: work.accountHandleID)))
        XCTAssertEqual(h.registry.loadAccounts().map(\.label), ["home"])

        res = await h.call(.connectorDisconnect, ["connector": "figma"], confirmed: true)
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["accounts"], [["account": .string(home.accountHandleID), "outcome": "removed_on_this_mac_only"]])
        XCTAssertEqual(
            res.body["message"],
            "Signed out of Figma on this Mac. The service was not told, so end the session on its website too."
        )
        XCTAssertEqual(service.requests.count, 1, "nothing more was sent")
        XCTAssertNil(try h.registry.grantVault.loadGrant(for: AccountHandleID(value: home.accountHandleID)))
        XCTAssertTrue(h.registry.loadAccounts().isEmpty)
        let figma = await h.listed("figma")
        XCTAssertEqual(figma?["state"], "not_connected")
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
        res = await h.call(.storageConfigure, ["provider": "folder", "folder": .string(h.root.path)])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.persistence.loadSettings().storageConfigs["folder"]?.localFolderPath, h.root.path)
        for arguments: [String: ToolValue] in [
            ["provider": "local-vault", "folder": .string(h.root.path)], ["provider": "ghost", "folder": .string(h.root.path)],
            ["provider": "folder"], ["provider": "folder", "endpoint_url": "https://example.com"], ["provider": "folder", "folder": "relative/path"],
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

    func testStorageToolsOfferOnlyListedProvidersAndTheSettingsTheyRead() async throws {
        let h = try ServiceHarness()
        defer { h.cleanUp() }
        func listed() async -> [ToolValue] {
            await h.call(.storageListProviders).body["providers"]?.arrayValue ?? []
        }
        func ids() async -> [String] { await listed().compactMap { $0["id"]?.textValue } }

        var now = await ids()
        XCTAssertEqual(now, ["local-vault", "folder", "icloud", "nextcloud-webdav", "s3-compatible"])
        let first = await listed().first
        XCTAssertNil(first?["repository"], "no provider reads a repository")

        // The app has no code for Dropbox, so a caller cannot set it up.
        var res = await h.call(.storageConfigure, ["provider": "dropbox", "folder": .string(h.root.path)])
        XCTAssertTrue(res.isError)
        XCTAssertNil(h.store.persistence.loadSettings().storageConfigs["dropbox"])
        res = await h.call(.storageSync, ["provider": "dropbox"], origin: .mcp, allowances: StudioToolAllowances(storageSync: true))
        XCTAssertTrue(res.isError)

        // iCloud Drive and an endpoint provider take no folder, and nothing takes a repository.
        for arguments: [String: ToolValue] in [
            ["provider": "icloud", "folder": .string(h.root.path)],
            ["provider": "s3-compatible", "folder": .string(h.root.path)],
            ["provider": "folder", "repository": "acme/design"]
        ] {
            res = await h.call(.storageConfigure, arguments)
            XCTAssertTrue(res.isError, "\(arguments)")
        }

        // A folder that an earlier version saved for Dropbox still syncs, so Dropbox stays listed until it is removed.
        h.store.configureStorageProvider(id: "dropbox", config: StorageProviderConfig(localFolderPath: h.root.path))
        let dropbox = await listed().first { $0["id"] == "dropbox" }
        XCTAssertEqual(dropbox?["is_ready"], true)
        XCTAssertEqual(dropbox?["requires_network"], false)
        XCTAssertEqual(dropbox?["folder"], .string(h.root.path))
        res = await h.call(.storageSync, ["provider": "dropbox"], origin: .mcp, allowances: StudioToolAllowances(storageSync: true))
        XCTAssertFalse(res.isError, "\(res.body)")
        res = await h.call(.storageConfigure, ["provider": "dropbox", "folder": ""])
        XCTAssertFalse(res.isError, "\(res.body)")
        now = await ids()
        XCTAssertEqual(now, ["local-vault", "folder", "icloud", "nextcloud-webdav", "s3-compatible"])
    }
}
