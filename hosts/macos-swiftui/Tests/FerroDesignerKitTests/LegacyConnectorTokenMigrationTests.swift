import XCTest
import FerroWebConnectorsKit
@testable import FerroDesignerKit

final class LegacyConnectorTokenMigrationTests: XCTestCase {
    private typealias Outcome = LegacyConnectorTokenMigration.Outcome

    private func migration(_ f: ConnectorFixture) -> LegacyConnectorTokenMigration {
        LegacyConnectorTokenMigration(registry: f.registry, secretStore: f.secrets)
    }

    func testAnOldTokenBecomesASavedSignInAndTheOldItemIsDeleted() throws {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        XCTAssertTrue(f.secrets.save(account: "connector.figma", secret: "old-figma-token"))

        XCTAssertEqual(migration(f).run(configs: [:]), Outcome(migrated: ["figma"], kept: []))

        XCTAssertFalse(f.secrets.hasSecret(account: "connector.figma"))
        let accounts = f.registry.loadAccounts()
        XCTAssertEqual(accounts.map(\.providerID), ["figma"])
        let account = try XCTUnwrap(accounts.first)
        XCTAssertEqual(account.label, "default")
        XCTAssertEqual(account.status, .connected)
        let grant = try XCTUnwrap(try f.savedSignIn(for: account))
        XCTAssertEqual(grant.accessToken.exposeUTF8(), "old-figma-token")
        XCTAssertNil(grant.refreshToken, "older versions threw the refresh token away")
        XCTAssertNil(grant.expiresAt)
        XCTAssertEqual(grant.tokenEndpoint.absoluteString, "https://api.figma.com/v1/oauth/token")
        let accountFile = try String(contentsOf: f.registry.metadataStore.accountsURL, encoding: .utf8)
        XCTAssertFalse(accountFile.contains("old-figma-token"))

        // A second start finds nothing left to move.
        XCTAssertEqual(migration(f).run(configs: [:]), Outcome(migrated: [], kept: []))
        XCTAssertEqual(f.registry.loadAccounts().count, 1)
    }

    func testTheOldItemStaysWhenTheSignInCannotBeSaved() {
        let f = ConnectorFixture(vault: RefusingSecretVault())
        defer { f.cleanUp() }
        XCTAssertTrue(f.secrets.save(account: "connector.figma", secret: "old-figma-token"))

        XCTAssertEqual(migration(f).run(configs: [:]), Outcome(migrated: [], kept: ["figma"]))

        XCTAssertEqual(f.secrets.load(account: "connector.figma"), "old-figma-token")
        XCTAssertTrue(f.registry.loadAccounts().isEmpty, "no account is left without a sign-in behind it")
    }

    func testANewerSignInIsKeptAndTheOldItemIsDeleted() throws {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        let account = try f.registry.metadataStore
            .connectAccount(providerID: "figma", label: "default", authSource: "brokered_client").account
        let tokenEndpoint = try XCTUnwrap(URL(string: "https://api.figma.com/v1/oauth/token"))
        try f.registry.grantVault.storeGrant(
            StoredGrant(
                accessToken: ZeroizingBuffer(utf8String: "new-access"),
                refreshToken: ZeroizingBuffer(utf8String: "new-refresh"),
                expiresAt: nil, scope: nil, issuer: "https://www.figma.com", clientID: "ferro",
                clientAuth: .none, resource: nil, tokenEndpoint: tokenEndpoint, revocationEndpoint: nil
            ),
            for: try AccountHandleID(value: account.accountHandleID)
        )
        XCTAssertTrue(f.secrets.save(account: "connector.figma", secret: "old-figma-token"))

        XCTAssertEqual(migration(f).run(configs: [:]), Outcome(migrated: ["figma"], kept: []))

        XCTAssertFalse(f.secrets.hasSecret(account: "connector.figma"))
        let grant = try XCTUnwrap(try f.savedSignIn(for: account))
        XCTAssertEqual(grant.accessToken.exposeUTF8(), "new-access")
        XCTAssertEqual(grant.refreshToken?.exposeUTF8(), "new-refresh")
        XCTAssertEqual(f.registry.loadAccounts().count, 1)
    }

    func testItReusesTheAccountAnOlderVersionMade() throws {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        // What an older version left behind: an account, the bare token in the vault, and the same token outside it.
        let old = try f.registry.linkAccount(providerID: "figma", label: "default", authSource: "oauth_pkce")
        let handle = try AccountHandleID(value: old.accountHandleID)
        XCTAssertTrue(f.vault.storeSecret(accountHandle: handle, secret: ZeroizingBuffer(utf8String: "old-figma-token")))
        XCTAssertTrue(f.secrets.save(account: "connector.figma", secret: "old-figma-token"))

        XCTAssertEqual(migration(f).run(configs: [:]), Outcome(migrated: ["figma"], kept: []))

        XCTAssertEqual(f.registry.loadAccounts().map(\.accountHandleID), [old.accountHandleID])
        let grant = try XCTUnwrap(try f.registry.grantVault.loadGrant(for: handle))
        XCTAssertEqual(grant.accessToken.exposeUTF8(), "old-figma-token")
    }

    func testATokenWithNoKnownTokenEndpointStaysUntilOneIsKnown() throws {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        _ = try f.registry.addCustomService(id: "acme", displayName: "Acme", issuerURL: "https://acme.example.com")
        XCTAssertTrue(f.secrets.save(account: "connector.acme", secret: "old-acme-token"))

        XCTAssertEqual(migration(f).run(configs: [:]), Outcome(migrated: [], kept: ["acme"]))
        XCTAssertTrue(f.secrets.hasSecret(account: "connector.acme"))
        XCTAssertTrue(f.registry.loadAccounts().isEmpty)

        let typed = ["acme": ConnectorOAuthConfig(clientId: "own-client", tokenURL: "https://acme.example.com/token")]
        XCTAssertEqual(migration(f).run(configs: typed), Outcome(migrated: ["acme"], kept: []))
        XCTAssertFalse(f.secrets.hasSecret(account: "connector.acme"))
        let account = try XCTUnwrap(f.registry.loadAccounts().first)
        let grant = try XCTUnwrap(try f.savedSignIn(for: account))
        XCTAssertEqual(grant.clientID, "own-client")
        XCTAssertEqual(grant.tokenEndpoint.absoluteString, "https://acme.example.com/token")
    }

    @MainActor
    func testTheAppMovesOldSignInsAndKeepsTokensOutOfItsLog() throws {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        let dataRoot = f.root.appendingPathComponent("data", isDirectory: true)
        let auditFile = dataRoot.appendingPathComponent("audit.jsonl")
        let store = StudioStore(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: f.secrets,
            auditLogger: AuditLogger(fileURL: auditFile),
            persistence: DiskPersistenceStore(rootURL: dataRoot),
            harnessDiscovery: OfflineHarnessDiscovery(),
            webConnectorRegistry: f.registry,
            processRunner: OfflineProcessRunner()
        )
        store.loadPersistedState()
        XCTAssertTrue(f.secrets.save(account: "connector.figma", secret: "old-figma-token"))

        XCTAssertEqual(store.migrateLegacyConnectorTokens(), Outcome(migrated: ["figma"], kept: []))
        store.refreshConnectorsAndStorage()

        XCTAssertEqual(store.connectors.first { $0.id == "figma" }?.isConnected, true)
        XCTAssertFalse(f.secrets.hasSecret(account: "connector.figma"))
        let log = try String(contentsOf: auditFile, encoding: .utf8)
        XCTAssertTrue(log.contains("figma"), "the move is on record")
        XCTAssertFalse(log.contains("old-figma-token"))
    }
}
