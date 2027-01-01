import XCTest
import FerroWebConnectorsKit
import FerroWebConnectorsMobbin
import FerroWebConnectorsOAuth
@testable import FerroDesignerKit

/// Mobbin's MCP server, in memory. It takes one access token and answers a screen search.
private final class FakeMobbinServer: HTTPTransport, @unchecked Sendable {
    private struct Call: Decodable {
        let id: Int?
        let method: String
    }

    private let lock = NSLock()
    private let acceptedToken: String
    private let found: String
    private var log: [URLRequest] = []

    /// `found` is the JSON text a screen search returns.
    init(acceptedToken: String, found: String) {
        self.acceptedToken = acceptedToken
        self.found = found
    }

    var requests: [URLRequest] { lock.withLock { log } }

    func bodies(of method: String) -> [String] {
        requests.compactMap { request in
            guard let body = request.httpBody, (try? JSONDecoder().decode(Call.self, from: body))?.method == method else {
                return nil
            }
            return String(decoding: body, as: UTF8.self)
        }
    }

    func send(_ request: URLRequest) async throws -> HTTPReply {
        lock.withLock { log.append(request) }
        guard let body = request.httpBody, let call = try? JSONDecoder().decode(Call.self, from: body) else {
            return Self.json("{}", status: 400)
        }
        guard request.value(forHTTPHeaderField: "Authorization") == "Bearer \(acceptedToken)" else {
            return Self.json(#"{"error":"unauthorized"}"#, status: 401)
        }
        guard let id = call.id else { return HTTPReply(statusCode: 202, headers: [:], body: Data()) }
        let result: String
        switch call.method {
        case "initialize":
            result = #"{"protocolVersion":"2025-06-18","capabilities":{"tools":{}},"serverInfo":{"name":"fake","version":"1"}}"#
        case "tools/list":
            result = #"{"tools":[{"name":"search_screens","inputSchema":{"type":"object","properties":{"limit":{"type":"integer","maximum":30}}}}]}"#
        case "tools/call":
            result = #"{"content":[],"structuredContent":\#(found)}"#
        default:
            return Self.json(#"{"jsonrpc":"2.0","id":\#(id),"error":{"code":-32601,"message":"Unknown method"}}"#)
        }
        return Self.json(#"{"jsonrpc":"2.0","id":\#(id),"result":\#(result)}"#, headers: ["Mcp-Session-Id": "session-1"])
    }

    private static func json(_ body: String, status: Int = 200, headers: [String: String] = [:]) -> HTTPReply {
        HTTPReply(
            statusCode: status,
            headers: headers.merging(["Content-Type": "application/json"]) { given, _ in given },
            body: Data(body.utf8)
        )
    }
}

final class MobbinSearchTests: XCTestCase {
    private static let found = #"""
    {"screens":[{"id":"s-1","app_name":"Linear","platform":"web","image_url":"https://img.example.com/1"}]}
    """#
    private static let connectFirst = "Connect Mobbin first. Mobbin needs a Pro, Team or Enterprise plan."

    /// Saves a Mobbin sign-in the way the sign-in engine does: one account, one vault item.
    @discardableResult
    private func signInToMobbin(
        _ f: ConnectorFixture, accessToken: String, refreshToken: String? = nil
    ) throws -> AccountRecord {
        let account = try f.registry.metadataStore
            .connectAccount(providerID: "mobbin", label: "default", authSource: "mcp_authorization").account
        try f.registry.grantVault.storeGrant(
            StoredGrant(
                accessToken: ZeroizingBuffer(utf8String: accessToken),
                refreshToken: refreshToken.map { ZeroizingBuffer(utf8String: $0) },
                expiresAt: nil, scope: "openid", issuer: "https://auth.example.com", clientID: "registered-1",
                clientAuth: .none, resource: "https://api.mobbin.com/mcp",
                tokenEndpoint: try XCTUnwrap(URL(string: "https://auth.example.com/token")), revocationEndpoint: nil
            ),
            for: try AccountHandleID(value: account.accountHandleID)
        )
        return account
    }

    private func failure(_ search: () async throws -> [MobbinScreenSummary]) async -> MobbinClientError? {
        do {
            _ = try await search()
            return nil
        } catch {
            return error as? MobbinClientError
        }
    }

    func testSearchRunsAsTheSignedInAccount() async throws {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        try signInToMobbin(f, accessToken: "access-1", refreshToken: "refresh-1")
        let server = FakeMobbinServer(acceptedToken: "access-1", found: Self.found)

        let screens = try await MobbinBridgeService(registry: f.registry, http: server)
            .searchScreens(query: "pricing", platform: "web", limit: 12)

        XCTAssertEqual(screens.map(\.id), ["s-1"])
        XCTAssertEqual(screens.first?.appName, "Linear")
        XCTAssertEqual(screens.first?.imageURL, "https://img.example.com/1")

        // Every request goes to the server the catalog names for Mobbin, as the signed-in account.
        XCTAssertFalse(server.requests.isEmpty)
        for request in server.requests {
            XCTAssertEqual(request.url?.absoluteString, "https://api.mobbin.com/mcp")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer access-1")
            // The refresh token stays on this Mac.
            XCTAssertFalse(String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("refresh-1"))
            XCTAssertFalse((request.allHTTPHeaderFields ?? [:]).values.contains { $0.contains("refresh-1") })
        }
        let call = try XCTUnwrap(server.bodies(of: "tools/call").first)
        XCTAssertTrue(call.contains(#""query":"pricing""#), call)
        XCTAssertTrue(call.contains(#""platform":"web""#), call)
    }

    func testSearchWithoutASignInSaysToConnectAndAsksMobbinNothing() async {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        let server = FakeMobbinServer(acceptedToken: "access-1", found: Self.found)
        let mobbin = MobbinBridgeService(registry: f.registry, http: server)

        let error = await failure { try await mobbin.searchScreens(query: "pricing") }

        XCTAssertEqual(error, .notConnected)
        XCTAssertEqual(error?.errorDescription, Self.connectFirst)
        XCTAssertTrue(server.requests.isEmpty)
    }

    func testAnExpiredSignInIsReportedAndTheServiceStopsShowingAsConnected() async throws {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        // Mobbin no longer takes this token, and there is no refresh token to renew it with.
        try signInToMobbin(f, accessToken: "old-access")
        let server = FakeMobbinServer(acceptedToken: "access-1", found: Self.found)
        let mobbin = MobbinBridgeService(registry: f.registry, http: server)

        let error = await failure { try await mobbin.searchScreens(query: "pricing") }

        XCTAssertEqual(error, .signInExpired)
        XCTAssertEqual(f.registry.loadAccounts().first?.status, .needsReauth)
        let row = f.registry.buildConnectorRecords(secretStore: f.secrets, configuredMcpServers: [], claudeAuth: nil)
            .first { $0.id == "mobbin" }
        XCTAssertEqual(row?.isConnected, false)
        XCTAssertEqual(row?.status, AccountStatus.needsReauth.displayName)
    }

    func testTheCommandLineSaysHowToConnect() {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ferro-mobbin-cli-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let result = StudioCommandExecutor.execute(
            capabilityID: .mobbinSearch,
            arguments: [
                "query": "pricing",
                "connectors_dir": root.appendingPathComponent("connectors", isDirectory: true).path,
                "data_dir": root.appendingPathComponent("data", isDirectory: true).path,
            ],
            bridge: FerroCoreBridge(binaryURL: nil),
            allowStorage: false,
            allowConnector: true,
            allowLocal3d: false
        )

        XCTAssertTrue(result.isError)
        XCTAssertTrue(
            result.json.contains(
                "Connect Mobbin first (`connector_connect connector=mobbin`). Mobbin needs a Pro, Team or Enterprise plan."
            ),
            result.json
        )
        XCTAssertFalse(result.json.contains("FERRO_MOBBIN"), "no environment variable is part of connecting")
    }

    @MainActor
    func testTheAppShowsTheConnectMessage() async {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        let dataRoot = f.root.appendingPathComponent("data", isDirectory: true)
        let server = FakeMobbinServer(acceptedToken: "access-1", found: Self.found)
        let store = StudioStore(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: f.secrets,
            auditLogger: AuditLogger(fileURL: dataRoot.appendingPathComponent("audit.jsonl")),
            persistence: DiskPersistenceStore(rootURL: dataRoot),
            harnessDiscovery: OfflineHarnessDiscovery(),
            webConnectorRegistry: f.registry,
            mobbinBridge: MobbinBridgeService(registry: f.registry, http: server),
            processRunner: OfflineProcessRunner()
        )

        let results = await store.searchMobbinReferences(query: "pricing", platform: "web")

        XCTAssertTrue(results.isEmpty)
        XCTAssertEqual(store.mobbinSearchError, Self.connectFirst)
    }
}
