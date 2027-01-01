import XCTest
@testable import FerroDesignerKit
import FerroWebConnectorsKit
import FerroWebConnectorsOAuth
import FerroWebConnectorsMobbin

private struct MockMetadataFetcher: OAuthMetadataFetching, Sendable {
    let responses: [String: Data]
    func fetch(url: URL) async throws -> Data {
        guard let data = responses[url.absoluteString] else {
            throw OAuthError.metadataMismatch("Not found: \(url.absoluteString)")
        }
        return data
    }
}

private struct MockMobbinTransport: MobbinTransporting, Sendable {
    let screens: [MobbinScreen]
    func searchScreens(query: MobbinSearchQuery, accountHandle: AccountHandleID, mode: MobbinTransportMode) async throws -> [MobbinScreen] {
        screens.filter { $0.platform == query.platform }
    }
    func listFlows(query: MobbinSearchQuery, accountHandle: AccountHandleID, mode: MobbinTransportMode) async throws -> [MobbinFlow] {
        []
    }
    func listCollections(accountHandle: AccountHandleID, mode: MobbinTransportMode) async throws -> [MobbinCollection] {
        []
    }
}

final class WebConnectorIntegrationTests: XCTestCase {
    private func makeTempDir(_ prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testWebConnectorRegistryMergesOfficialAndCustomServicesAndRejectsSecrets() throws {
        let tmp = try makeTempDir("fd-web-conn")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let vault = InMemorySecretVault()
        let registry = WebConnectorRegistryBridge(
            configDirectory: tmp,
            mdmPolicyURL: nil,
            projectRootURL: nil,
            vault: vault
        )

        let baseline = registry.loadProviderSpecs()
        XCTAssertEqual(baseline.count, 12)
        XCTAssertTrue(baseline.contains { $0.id == "mobbin" })
        XCTAssertTrue(baseline.contains { $0.id == "figma" })
        XCTAssertTrue(baseline.contains { $0.id == "claude-design" })
        XCTAssertTrue(baseline.contains { $0.id == "linear" })

        // Reject raw secret material inside connector metadata
        XCTAssertThrowsError(try registry.addCustomService(
            id: "bad-svc",
            displayName: "Bad",
            issuerURL: "https://example.com",
            authorizeURL: "",
            tokenURL: "",
            scopes: ["sk-test-secret-1234567890abcdef"],
            accountLabel: nil
        ))

        let spec = try registry.addCustomService(
            id: "acme-design",
            displayName: "Acme Design",
            issuerURL: "https://design.example.com",
            authorizeURL: "https://auth.example.com/authorize",
            tokenURL: "https://auth.example.com/token",
            scopes: ["read", "design:read"],
            accountLabel: nil
        )
        XCTAssertEqual(spec.id, "acme-design")
        XCTAssertEqual(spec.sourceLayer, .userCustom)

        let customFile = tmp.appendingPathComponent("custom.d/acme-design.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: customFile.path))
        let attrs = try FileManager.default.attributesOfItem(atPath: customFile.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(perms, 0o600)

        let merged = registry.loadProviderSpecs()
        XCTAssertEqual(merged.count, 13)
        XCTAssertTrue(merged.contains { $0.id == "acme-design" })

        let removed = try registry.removeCustomService(id: "acme-design")
        XCTAssertTrue(removed)
        XCTAssertEqual(registry.loadProviderSpecs().count, 12)
        XCTAssertFalse(try registry.removeCustomService(id: "mobbin"))
    }

    func testWebConnectorMultiAccountLinkingAndDefaultSwitching() throws {
        let tmp = try makeTempDir("fd-web-accts")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let vault = InMemorySecretVault()
        let registry = WebConnectorRegistryBridge(
            configDirectory: tmp,
            mdmPolicyURL: nil,
            vault: vault
        )

        let work = try registry.linkAccount(providerID: "mobbin", label: "work", authSource: "oauth_pkce", makeDefault: true)
        let personal = try registry.linkAccount(providerID: "mobbin", label: "personal", authSource: "oauth_pkce", makeDefault: false)
        try registry.grantVault.storeGrant(
            StoredGrant(
                accessToken: ZeroizingBuffer(utf8String: "tok_opaque_value_1"),
                refreshToken: nil, expiresAt: nil, scope: nil, issuer: "https://mobbin.com", clientID: "registered-1",
                clientAuth: .none, resource: nil,
                tokenEndpoint: try XCTUnwrap(URL(string: "https://auth.example.com/token")), revocationEndpoint: nil
            ),
            for: try AccountHandleID(value: work.accountHandleID)
        )

        let accountsFile = tmp.appendingPathComponent("accounts.json")
        let raw = try String(contentsOf: accountsFile, encoding: .utf8)
        XCTAssertTrue(raw.contains(#""contains_secrets" : false"#))
        XCTAssertFalse(raw.contains("tok_opaque_value_1"))

        let attrs = try FileManager.default.attributesOfItem(atPath: accountsFile.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)

        let recordsBefore = registry.buildConnectorRecords(
            secretStore: InMemorySecretStore(),
            configuredMcpServers: [],
            claudeAuth: nil
        )
        let mobbinBefore = try XCTUnwrap(recordsBefore.first { $0.id == "mobbin" })
        XCTAssertTrue(mobbinBefore.isConnected)
        XCTAssertEqual(mobbinBefore.defaultAccountLabel, "work")
        XCTAssertEqual(mobbinBefore.accounts.count, 2)

        try registry.setDefaultAccount(handleID: personal.accountHandleID)
        let recordsAfter = registry.buildConnectorRecords(
            secretStore: InMemorySecretStore(),
            configuredMcpServers: [],
            claudeAuth: nil
        )
        let mobbinAfter = try XCTUnwrap(recordsAfter.first { $0.id == "mobbin" })
        XCTAssertEqual(mobbinAfter.defaultAccountLabel, "personal")

        try registry.disconnectAccount(handleID: work.accountHandleID)
        try registry.disconnectAccount(handleID: personal.accountHandleID)
        let finalRecords = registry.buildConnectorRecords(
            secretStore: InMemorySecretStore(),
            configuredMcpServers: [],
            claudeAuth: nil
        )
        let mobbinFinal = try XCTUnwrap(finalRecords.first { $0.id == "mobbin" })
        XCTAssertFalse(mobbinFinal.isConnected)
        XCTAssertEqual(mobbinFinal.accounts.count, 0)
    }

    func testWebConnectorOAuthDiscoveryRFC9728And8414() async throws {
        let tmp = try makeTempDir("fd-web-disc")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let prmData = Data(#"{"resource":"https://mcp.example.com","authorization_servers":["https://auth.example.com"],"scopes_supported":["read"]}"#.utf8)
        let asData = Data(#"{"issuer":"https://auth.example.com","authorization_endpoint":"https://auth.example.com/authorize","token_endpoint":"https://auth.example.com/token","code_challenge_methods_supported":["S256"]}"#.utf8)
        let fetcher = MockMetadataFetcher(responses: [
            "https://mcp.example.com/.well-known/oauth-protected-resource": prmData,
            "https://auth.example.com/.well-known/oauth-authorization-server": asData,
        ])
        let registry = WebConnectorRegistryBridge(
            configDirectory: tmp,
            mdmPolicyURL: nil,
            vault: InMemorySecretVault(),
            discoveryClient: FerroWebConnectorsOAuth.OAuthDiscoveryClient(fetcher: fetcher)
        )

        let summary = try await registry.discoverOAuth(resourceOrIssuerURL: "https://mcp.example.com")
        XCTAssertEqual(summary.issuer, "https://auth.example.com")
        XCTAssertEqual(summary.authorizeURL, "https://auth.example.com/authorize")
        XCTAssertEqual(summary.tokenURL, "https://auth.example.com/token")
        XCTAssertTrue(summary.supportsPKCES256)
    }

    @MainActor
    func testMobbinBridgeSearchAndAttachToDesignSystemReferences() async throws {
        let tmp = try makeTempDir("fd-web-mobbin")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let dataDir = tmp.appendingPathComponent("data", isDirectory: true)
        let connDir = tmp.appendingPathComponent("connectors", isDirectory: true)

        let persistence = DiskPersistenceStore(rootURL: dataDir)
        let ds = DesignSystemModel.ferroCoreDefault()
        _ = try persistence.saveDesignSystem(ds)

        let registry = WebConnectorRegistryBridge(
            configDirectory: connDir,
            mdmPolicyURL: nil,
            vault: InMemorySecretVault()
        )
        let mockScreens = [
            MobbinScreen(id: "scr-1", appName: "Linear", title: "Command Palette", platform: .web, imageURL: URL(string: "https://cdn.example.com/scr-1.png")),
            MobbinScreen(id: "scr-2", appName: "Stripe", title: "Onboarding", platform: .ios, imageURL: nil),
        ]
        // A search runs as a connected Mobbin account.
        _ = try registry.linkAccount(providerID: "mobbin", label: "default", authSource: "mcp_authorization")
        let mobbinBridge = MobbinBridgeService(
            registry: registry,
            transport: MockMobbinTransport(screens: mockScreens)
        )
        let store = StudioStore(
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: dataDir.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            webConnectorRegistry: registry,
            mobbinBridge: mobbinBridge
        )
        store.designSystems = [ds]
        store.activeDesignSystemID = ds.id

        let results = await store.searchMobbinReferences(query: "command", platform: "web")
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.id, "scr-1")
        XCTAssertEqual(store.mobbinSearchResults.count, 1)

        store.attachMobbinReference(results[0], targetScope: "system")
        let refs = try XCTUnwrap(store.activeDesignSystem?.references)
        XCTAssertEqual(refs.count, 1)
        XCTAssertEqual(refs[0].source, "mobbin")
        XCTAssertEqual(refs[0].title, "Linear — Command Palette")
        XCTAssertEqual(refs[0].id, "mobbin-scr-1")
    }

    func testStudioCapabilityCatalogCoversEveryCapabilityAndConnectorCommands() async throws {
        let tmp = try makeTempDir("fd-web-exec")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let connDir = tmp.appendingPathComponent("connectors", isDirectory: true)
        let dataDir = tmp.appendingPathComponent("data", isDirectory: true)

        XCTAssertEqual(StudioCapabilityID.allCases.count, StudioCapabilityID.allCases.count)
        XCTAssertEqual(StudioCapabilityCatalog.allDescriptors.count, StudioCapabilityID.allCases.count)
        XCTAssertTrue(StudioCapabilityCatalog.parityMatrixJSON().contains(#""parity_percent" : 100"#))

        let bridge = FerroCoreBridge()
        // connector_list reads the store, so it runs the way the command line runs it.
        let listArguments = StudioToolArguments(strings: ["connectors_dir": connDir.path, "data_dir": dataDir.path])

        let listRes = await StudioToolRouter.execute(
            .connectorList, arguments: listArguments, origin: .cli, clientName: "test",
            allowances: StudioToolAllowances(), bridge: bridge
        )
        XCTAssertFalse(listRes.isError)
        XCTAssertTrue(listRes.json.contains(#""provider_count":12"#) || listRes.json.contains(#""provider_count" : 12"#))

        let addRes = StudioCommandExecutor.execute(
            capabilityID: .connectorAddCustom,
            arguments: [
                "id": "custom-mcp",
                "display_name": "Custom MCP",
                "issuer_url": "https://mcp.example.com",
                "connectors_dir": connDir.path,
                "data_dir": dataDir.path,
            ],
            bridge: bridge,
            allowStorage: false,
            allowConnector: false,
            allowLocal3d: false
        )
        XCTAssertFalse(addRes.isError, addRes.json)

        let listAfter = await StudioToolRouter.execute(
            .connectorList, arguments: listArguments, origin: .cli, clientName: "test",
            allowances: StudioToolAllowances(), bridge: bridge
        )
        XCTAssertFalse(listAfter.isError)
        XCTAssertTrue(listAfter.json.contains("custom-mcp"))

        // Discovery must be denied without allowConnector policy flag
        let deniedDisc = StudioCommandExecutor.execute(
            capabilityID: .connectorDiscoverOAuth,
            arguments: ["url": "https://mcp.example.com", "connectors_dir": connDir.path, "data_dir": dataDir.path],
            bridge: bridge,
            allowStorage: false,
            allowConnector: false,
            allowLocal3d: false
        )
        XCTAssertTrue(deniedDisc.isError)
        XCTAssertTrue(deniedDisc.json.contains(#""policy_denied":true"#))
    }
}
