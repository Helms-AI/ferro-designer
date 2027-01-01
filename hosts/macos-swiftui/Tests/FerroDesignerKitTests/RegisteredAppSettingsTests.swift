import CryptoKit
import XCTest
import FerroWebConnectorsAgent
import FerroWebConnectorsKit
import FerroWebConnectorsOAuth
@testable import FerroDesignerKit

/// Serves one signed list of registered OAuth apps, and nothing else. Nothing here leaves the test.
private final class RegisteredAppServer: HTTPTransport, @unchecked Sendable {
    static let address = "https://apps.example.com/v1/oauth-apps.json"

    private let reply: Data
    private let lock = NSLock()
    private var log: [URLRequest] = []

    /// Signs the list with `signer` and names the key `keyID`.
    init(signer: Curve25519.Signing.PrivateKey, keyID: String = "key-1", now: Date = Date()) throws {
        let payload = Data("""
        {"schema_version":1,"issued_at":\(now.timeIntervalSince1970 - 60),"expires_at":\(now.timeIntervalSince1970 + 3600),
        "apps":[{"provider_id":"google-drive","client_id":"drive-client-1"}]}
        """.utf8)
        let signature = try signer.signature(for: payload).base64EncodedString()
        reply = Data("""
        {"payload":"\(payload.base64EncodedString())",
        "signature":{"algorithm":"ed25519","status":"signed","key_id":"\(keyID)","value":"\(signature)"}}
        """.utf8)
    }

    var requests: [URLRequest] { lock.withLock { log } }

    func send(_ request: URLRequest) async throws -> HTTPReply {
        lock.withLock { log.append(request) }
        guard request.url?.absoluteString == Self.address else {
            return HTTPReply(statusCode: 404, headers: [:], body: Data("{}".utf8))
        }
        return HTTPReply(statusCode: 200, headers: ["Content-Type": "application/json"], body: reply)
    }
}

/// Where a build of the app gets its registered OAuth apps, and what it does without them.
final class RegisteredAppSettingsTests: XCTestCase {
    private let signer = Curve25519.Signing.PrivateKey()

    private var key: String { signer.publicKey.rawRepresentation.base64EncodedString() }

    private func settings(keyID: String = "key-1") throws -> RegisteredAppSettings {
        try XCTUnwrap(RegisteredAppSettings(url: RegisteredAppServer.address, keys: [keyID: key]))
    }

    /// An app bundle on disk with the given Info.plist.
    private func bundle(info: [String: Any]) throws -> Bundle {
        let app = FileManager.default.temporaryDirectory
            .appendingPathComponent("ferro-build-\(UUID().uuidString).app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: app) }
        var plist = info
        plist["CFBundleIdentifier"] = "ai.ferro.designer.test"
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return try XCTUnwrap(Bundle(url: app))
    }

    func testABuildThatNamesNoAppsTrustsNone() async throws {
        XCTAssertNil(RegisteredAppSettings(url: nil, keys: nil))
        XCTAssertNil(RegisteredAppSettings(bundle: try bundle(info: [:])))

        let f = ConnectorFixture()
        defer { f.cleanUp() }
        let server = try RegisteredAppServer(signer: signer)
        let apps = f.registry.registeredApps(transport: server)
        let app = try await apps.app(forProvider: "google-drive")
        XCTAssertNil(app)
        XCTAssertTrue(server.requests.isEmpty, "a build without settings asks no server")
    }

    func testOnlyTheBuildSettingsDecideThatThereAreNoApps() throws {
        // Every sign-in engine in the app gets its apps from the registry, which gets them from the build.
        // An engine made with `NoOAuthApps()` directly would never see the registered apps.
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources", isDirectory: true)
        var found: [String] = []
        var registryReadsTheBuild = false
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        for case let file as URL in files where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            if text.contains("NoOAuthApps(") { found.append(file.lastPathComponent) }
            if file.lastPathComponent == "WebConnectorRegistryBridge.swift" {
                registryReadsTheBuild = text.contains("registeredApps: RegisteredAppSettings? = .process")
            }
        }
        XCTAssertEqual(found, ["RegisteredAppSettings.swift"])
        // A test cannot change the running app's Info.plist, so the default is checked in the source.
        XCTAssertTrue(registryReadsTheBuild, "a registry made without settings must read them from the build")
    }

    func testSettingsNeedAnHTTPSAddressAndOnlyValidKeys() throws {
        let address = RegisteredAppServer.address
        let valid = try XCTUnwrap(RegisteredAppSettings(url: address, keys: ["key-1": key]))
        XCTAssertEqual(valid.url.absoluteString, address)
        XCTAssertEqual(valid.trustedKeys, ["key-1": signer.publicKey.rawRepresentation])

        // The address must be one that cannot be read or changed on the way.
        XCTAssertNil(RegisteredAppSettings(url: "http://apps.example.com/v1/oauth-apps.json", keys: ["key-1": key]))
        XCTAssertNil(RegisteredAppSettings(url: "https:///oauth-apps.json", keys: ["key-1": key]))
        XCTAssertNil(RegisteredAppSettings(url: "not an address", keys: ["key-1": key]))
        XCTAssertNil(RegisteredAppSettings(url: "", keys: ["key-1": key]))
        XCTAssertNil(RegisteredAppSettings(url: nil, keys: ["key-1": key]))

        // Without a key there is nothing to check a signature against.
        XCTAssertNil(RegisteredAppSettings(url: address, keys: nil))
        XCTAssertNil(RegisteredAppSettings(url: address, keys: [:]))
        XCTAssertNil(RegisteredAppSettings(url: address, keys: ["": key]))
        XCTAssertNil(RegisteredAppSettings(url: address, keys: ["key-1": "not base64 !"]))
        XCTAssertNil(RegisteredAppSettings(url: address, keys: ["key-1": Data("too short".utf8).base64EncodedString()]))

        // One bad key means the build was put together wrongly, so none of it is trusted.
        XCTAssertNil(RegisteredAppSettings(url: address, keys: ["key-1": key, "key-2": "not base64 !"]))
    }

    func testSettingsAreReadFromTheAppBundle() throws {
        let address = RegisteredAppServer.address
        let read = RegisteredAppSettings(bundle: try bundle(info: [
            "FerroOAuthAppsURL": address, "FerroOAuthAppsKeys": ["key-1": key],
        ]))
        XCTAssertEqual(read, try settings())

        // A value of the wrong kind is not guessed at.
        XCTAssertNil(RegisteredAppSettings(bundle: try bundle(info: [
            "FerroOAuthAppsURL": address, "FerroOAuthAppsKeys": [key],
        ])))
        XCTAssertNil(RegisteredAppSettings(bundle: try bundle(info: [
            "FerroOAuthAppsURL": 42, "FerroOAuthAppsKeys": ["key-1": key],
        ])))
        XCTAssertNil(RegisteredAppSettings(bundle: try bundle(info: ["FerroOAuthAppsURL": address])))
    }

    func testTheAppsComeFromTheSignedList() async throws {
        let f = ConnectorFixture(registeredApps: try settings())
        defer { f.cleanUp() }
        let server = try RegisteredAppServer(signer: signer)
        let apps = f.registry.registeredApps(transport: server)

        let drive = try await apps.app(forProvider: "google-drive")
        XCTAssertEqual(drive?.clientID, "drive-client-1")
        let figma = try await apps.app(forProvider: "figma")
        XCTAssertNil(figma, "a service the list does not name has no app")

        // The verified list is kept beside the accounts, so a sign-in also works offline.
        let kept = f.root.appendingPathComponent("oauth-apps.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path))
    }

    func testAListSignedWithAnotherKeyIsNotTrusted() async throws {
        let f = ConnectorFixture(registeredApps: try settings())
        defer { f.cleanUp() }
        let server = try RegisteredAppServer(signer: Curve25519.Signing.PrivateKey())
        let apps = f.registry.registeredApps(transport: server)
        do {
            let app = try await apps.app(forProvider: "google-drive")
            XCTFail("trusted \(String(describing: app))")
        } catch {
            XCTAssertEqual((error as? SignInFailure)?.code, "setup_unavailable")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.root.appendingPathComponent("oauth-apps.json").path))
    }

    func testASignInUsesTheRegisteredApp() async throws {
        let f = ConnectorFixture(registeredApps: try settings())
        defer { f.cleanUp() }
        let server = try RegisteredAppServer(signer: signer)
        let opener = SignInPageOpener(approves: false)
        // The same call that the app makes for its own engine.
        let access = f.registry.inAppConnectorAccess(urlOpener: opener, transport: server, timeoutSeconds: 1)

        // Nobody finishes the sign-in, so it ends by itself. The page it opened is what counts here.
        do {
            _ = try await access.connect(provider: "google-drive")
            XCTFail("nobody signed in")
        } catch {
            XCTAssertEqual((error as? ConnectorAccessFailure)?.code, "timed_out")
        }
        let opened = await opener.opened
        let page = try XCTUnwrap(opened.first)
        XCTAssertEqual(page.host, "accounts.google.com")
        let query = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(query.first { $0.name == "client_id" }?.value, "drive-client-1")
        XCTAssertEqual(query.first { $0.name == "code_challenge_method" }?.value, "S256")
    }

    func testWithoutSettingsARegisteredAppServiceOpensNoPage() async throws {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        let server = try RegisteredAppServer(signer: signer)
        let opener = SignInPageOpener(approves: false)
        let access = f.registry.inAppConnectorAccess(urlOpener: opener, transport: server, timeoutSeconds: 1)
        for service in ["google-drive", "figma"] {
            do {
                _ = try await access.connect(provider: service)
                XCTFail("\(service) signed in without an app")
            } catch {
                XCTAssertEqual((error as? ConnectorAccessFailure)?.code, "registration_refused", service)
            }
        }
        let opened = await opener.opened
        XCTAssertTrue(opened.isEmpty, "no sign-in page opens")
        XCTAssertTrue(server.requests.isEmpty, "and no server is asked")
    }
}
