import XCTest
import FerroWebConnectorsAgent
import FerroWebConnectorsKit
import FerroWebConnectorsOAuth
@testable import FerroDesignerKit

/// A registry on a throwaway folder with an in-memory Keychain.
struct ConnectorFixture {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("ferro-sign-in-\(UUID().uuidString)", isDirectory: true)
    let vault: any SecretVault
    let secrets = InMemorySecretStore()
    let registry: WebConnectorRegistryBridge

    /// `registeredApps` is what the build names for its registered OAuth apps. A test build names none.
    init(vault: any SecretVault = InMemorySecretVault(), registeredApps: RegisteredAppSettings? = nil) {
        self.vault = vault
        registry = WebConnectorRegistryBridge(
            configDirectory: root, mdmPolicyURL: nil, vault: vault, registeredApps: registeredApps
        )
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }

    func savedSignIn(for account: AccountRecord) throws -> StoredGrant? {
        try registry.grantVault.loadGrant(for: AccountHandleID(value: account.accountHandleID))
    }
}

final class ConnectorSignInTests: XCTestCase {
    private static let officialServices = [
        "mobbin", "figma", "claude-design", "github", "linear", "jira", "notion", "canva",
        "google-drive", "dropbox", "onedrive", "s3",
    ]
    private static let refused = "The service did not accept this app. An administrator may need to allow it."

    private let allowed = ProcessPolicy(
        readOnlyDefault: false, allowStorageSync: false, allowConnectorNetwork: true, allowLocal3dTools: false
    )

    private func service(_ fixture: ConnectorFixture, access: any ConnectorAccess) -> LiveConnectorService {
        LiveConnectorService(processRunner: OfflineProcessRunner(), registry: fixture.registry, access: access)
    }

    func testTheCatalogSaysHowEachServiceSignsIn() throws {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        let specs = f.registry.loadProviderSpecs()
        XCTAssertEqual(specs.map(\.id).sorted(), Self.officialServices.sorted())
        for spec in specs {
            XCTAssertNotNil(spec.signIn, spec.id)
        }
        guard case .mcpAuthorization(let mobbin)? = try f.registry.provider(id: "mobbin")?.signIn else {
            return XCTFail("Mobbin describes its own sign-in")
        }
        XCTAssertEqual(mobbin.serverURL.absoluteString, "https://api.mobbin.com/mcp")
    }

    func testNoOfficialServiceAsksForAClientID() async {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        let access = StubConnectorAccess()
        let connectors = service(f, access: access)
        for id in Self.officialServices {
            let result = await connectors.authenticate(
                connectorId: id, config: nil, policy: allowed, secretStore: f.secrets, urlOpener: SignInPageOpener(approves: false)
            )
            XCTAssertNotEqual(result, .failure(.missingClientConfiguration(id)), id)
            // GitHub follows the gh tool and starts no sign-in. `GitHubSignInTests` pins what it answers.
            if id == "github" { continue }
            if case .failure(let error) = result { XCTFail("\(id): \(error)") }
        }
        // Neither command line tool goes through a browser sign-in of the app's own:
        // Claude Design signs in through `claude`, and GitHub through `gh` in Terminal.
        XCTAssertEqual(access.requested, Self.officialServices.filter { !["claude-design", "github"].contains($0) })
    }

    func testAClientIDTypedEarlierIsNotUsedForAnOfficialService() async {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        let access = StubConnectorAccess()
        let opener = SignInPageOpener(approves: false)
        let result = await service(f, access: access).authenticate(
            connectorId: "mobbin", config: ConnectorOAuthConfig(clientId: "typed-earlier"),
            policy: allowed, secretStore: f.secrets, urlOpener: opener
        )
        guard case .success(let outcome) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(outcome.connectorId, "mobbin")
        XCTAssertEqual(access.requested, ["mobbin"])
        let opened = await opener.opened
        XCTAssertTrue(opened.isEmpty, "the app's own sign-in code stays out of it")
    }

    func testAFailedSignInKeepsItsCodeAndSaysWhatToDoInPlainWords() async {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        let planMessage = "Your plan for this service does not include this access."
        let access = StubConnectorAccess(answers: [
            "mobbin": .fails(.signIn(code: "plan_required", message: planMessage)),
            "linear": .fails(.signIn(code: "registration_refused", message: Self.refused)),
            "figma": .fails(.signIn(code: "registration_refused", message: Self.refused)),
            "google-drive": .fails(.signIn(code: "registration_refused", message: Self.refused)),
            "s3": .fails(.signIn(code: "not_offered", message: "One-click sign-in is not available for this service.")),
            "notion": .fails(.agentStoppedResponding),
        ])
        let connectors = service(f, access: access)
        func failure(_ id: String) async -> ConnectorError? {
            let result = await connectors.authenticate(
                connectorId: id, config: nil, policy: allowed, secretStore: f.secrets, urlOpener: SignInPageOpener(approves: false)
            )
            guard case .failure(let error) = result else { return nil }
            return error
        }

        var error = await failure("mobbin")
        XCTAssertEqual(error, .signInFailed(code: "plan_required", message: planMessage))

        // Linear registers the app itself, so a refusal there really is a refusal.
        error = await failure("linear")
        XCTAssertEqual(error, .signInFailed(code: "registration_refused", message: Self.refused))

        // Figma and Google Drive need an app registered ahead of time. Without one, say that.
        error = await failure("figma")
        XCTAssertEqual(error, .signInFailed(
            code: "setup_unavailable", message: "Sign-in for Figma is not set up in this build of Ferro Designer yet."
        ))
        error = await failure("google-drive")
        XCTAssertEqual(error, .signInFailed(
            code: "setup_unavailable", message: "Sign-in for Google Drive is not set up in this build of Ferro Designer yet."
        ))

        error = await failure("s3")
        XCTAssertEqual(error, .signInFailed(
            code: "not_offered", message: "S3-Compatible has no browser sign-in. It uses access keys."
        ))

        error = await failure("notion")
        XCTAssertEqual(error, .signInFailed(
            code: "agent_stopped_responding", message: "The connector service stopped responding. Try again."
        ))
    }

    func testSignInStaysBehindTheConnectorNetworkSetting() async {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        let access = StubConnectorAccess()
        let result = await service(f, access: access).authenticate(
            connectorId: "mobbin", config: nil, policy: ProcessPolicy(), secretStore: f.secrets,
            urlOpener: SignInPageOpener(approves: false)
        )
        guard case .failure(.policyDenied) = result else { return XCTFail("\(result)") }
        XCTAssertTrue(access.requested.isEmpty)
    }

    func testMobbinSignsInInsideTheAppWithNoSetup() async throws {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        let mobbin = SelfRegisteringService(serverURL: try XCTUnwrap(URL(string: "https://api.mobbin.com/mcp")))
        let opener = SignInPageOpener(approves: true)
        let access = f.registry.inAppConnectorAccess(urlOpener: opener, transport: mobbin, timeoutSeconds: 10)

        let result = await service(f, access: access).authenticate(
            connectorId: "mobbin", config: nil, policy: allowed, secretStore: f.secrets, urlOpener: opener
        )
        guard case .success(let outcome) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(outcome.connectorId, "mobbin")

        // The app registered itself. Nobody typed a client ID.
        XCTAssertEqual(mobbin.requests(to: "/register").count, 1)
        let exchange = try XCTUnwrap(mobbin.requests(to: "/token").first).formFields
        XCTAssertEqual(exchange["client_id"], "registered-1")
        XCTAssertEqual(exchange["resource"], "https://api.mobbin.com/mcp")
        XCTAssertFalse((exchange["code_verifier"] ?? "").isEmpty)
        let opened = await opener.opened
        let page = try XCTUnwrap(opened.first)
        XCTAssertEqual(page.host, "auth.example.com")
        XCTAssertTrue(page.query?.contains("code_challenge_method=S256") ?? false)

        // The whole sign-in is one item in the vault. The account file holds no token.
        let account = try XCTUnwrap(f.registry.loadAccounts().first { $0.providerID == "mobbin" })
        XCTAssertEqual(account.status, .connected)
        let grant = try XCTUnwrap(try f.savedSignIn(for: account))
        XCTAssertEqual(grant.refreshToken?.exposeUTF8(), "refresh-1")
        let accountFile = try String(contentsOf: f.registry.metadataStore.accountsURL, encoding: .utf8)
        XCTAssertFalse(accountFile.contains("access-1"))
        XCTAssertFalse(accountFile.contains("refresh-1"))
        XCTAssertFalse(f.secrets.hasSecret(account: "connector.mobbin"), "no second copy outside the vault")

        // Only the access token can be handed on to a request.
        let handle = try AccountHandleID(value: account.accountHandleID)
        XCTAssertEqual(f.registry.savedAccessToken(for: handle)?.exposeUTF8(), "access-1")

        let row = f.registry.buildConnectorRecords(secretStore: f.secrets, configuredMcpServers: [], claudeAuth: nil)
            .first { $0.id == "mobbin" }
        XCTAssertEqual(row?.isConnected, true)
    }

    func testAnAddedServiceCannotTakeTheIDOfABuiltInOne() {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        // An added entry with a built-in ID would replace the built-in one, and its sign-in with it.
        XCTAssertThrowsError(
            try f.registry.addCustomService(id: "Mobbin", displayName: "Mobbin", issuerURL: "https://mobbin.example.com")
        ) { error in
            XCTAssertEqual(
                error as? WebConnectorRegistryError,
                .invalidServiceID("mobbin is a built-in service. Choose another ID.")
            )
        }
        XCTAssertEqual(f.registry.providerSpec(for: "mobbin")?.sourceLayer, .signedOfficialCatalog)
        XCTAssertEqual(f.registry.providerSpec(for: "mobbin")?.issuer, "https://mobbin.com")
    }

    func testAnItemThatIsNotASignInGivesNoToken() throws {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        let handle = try AccountHandleID(value: "acct_figma_default_1")
        XCTAssertTrue(f.vault.storeSecret(accountHandle: handle, secret: ZeroizingBuffer(utf8String: "bare-token")))
        XCTAssertNil(f.registry.savedAccessToken(for: handle))
    }
}
