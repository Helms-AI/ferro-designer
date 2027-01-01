import Foundation
import FerroWebConnectorsAgent
import FerroWebConnectorsKit
import FerroWebConnectorsOAuth
@testable import FerroDesignerKit

/// Answers sign-in requests without a browser or a network, and records which services were asked for.
final class StubConnectorAccess: ConnectorAccess, @unchecked Sendable {
    enum Answer: Sendable {
        case connects
        case fails(ConnectorAccessFailure)
        /// The browser is open and the person has not finished. Ends only when the sign-in is cancelled.
        case waitsForThePerson
    }

    private let lock = NSLock()
    private let fallback: Answer
    private let answers: [String: Answer]
    private var asked: [String] = []

    init(_ fallback: Answer = .connects, answers: [String: Answer] = [:]) {
        self.fallback = fallback
        self.answers = answers
    }

    var requested: [String] { lock.withLock { asked } }

    func connect(provider: String) async throws -> AccountRecord {
        let answer = lock.withLock {
            asked.append(provider)
            return answers[provider] ?? fallback
        }
        switch answer {
        case .connects:
            return AccountRecord(
                accountHandleID: "acct_\(provider)_default_1", providerID: provider, label: "default",
                isDefault: true, status: .connected, authSource: "stub", updatedAt: "2026-01-01T00:00:00Z"
            )
        case .fails(let failure):
            throw failure
        case .waitsForThePerson:
            try await Task.sleep(for: .seconds(600))
            throw ConnectorAccessFailure.signIn(code: "timed_out", message: "Sign-in took too long. Try again.")
        }
    }

    func disconnect(account: AccountHandleID) async throws -> DisconnectOutcome { .wasNotConnected }

    func list() async throws -> [AccountRecord] { [] }

    func lease(provider: String, scopes: [String], app: String) async throws -> AccessTokenLease {
        throw ConnectorAccessFailure.access(.notConnected)
    }
}

/// A service that describes its own sign-in and lets an app register itself, as Mobbin does.
/// Stands in for the network: nothing here leaves the test.
final class SelfRegisteringService: HTTPTransport, @unchecked Sendable {
    static let issuer = "https://auth.example.com"

    let serverURL: URL
    private let lock = NSLock()
    private var log: [URLRequest] = []

    init(serverURL: URL) {
        self.serverURL = serverURL
    }

    var requests: [URLRequest] { lock.withLock { log } }

    func requests(to path: String) -> [URLRequest] {
        requests.filter { $0.url?.path == path }
    }

    func send(_ request: URLRequest) async throws -> HTTPReply {
        lock.withLock { log.append(request) }
        let issuer = Self.issuer
        let origin = "\(serverURL.scheme ?? "https")://\(serverURL.host ?? "")"
        switch request.url?.absoluteString {
        case "\(origin)/.well-known/oauth-protected-resource\(serverURL.path)":
            return Self.json(#"{"resource":"\#(serverURL.absoluteString)","authorization_servers":["\#(issuer)"]}"#)
        case "\(issuer)/.well-known/oauth-authorization-server":
            return Self.json("""
            {"issuer":"\(issuer)","authorization_endpoint":"\(issuer)/authorize",
            "registration_endpoint":"\(issuer)/register","token_endpoint":"\(issuer)/token",
            "revocation_endpoint":"\(issuer)/revoke","code_challenge_methods_supported":["S256"],
            "authorization_response_iss_parameter_supported":true}
            """)
        case "\(issuer)/register":
            return Self.json(#"{"client_id":"registered-1"}"#, status: 201)
        case "\(issuer)/token":
            return Self.json(
                #"{"access_token":"access-1","token_type":"bearer","refresh_token":"refresh-1","expires_in":3600}"#
            )
        default:
            return Self.json("{}", status: 404)
        }
    }

    private static func json(_ body: String, status: Int = 200) -> HTTPReply {
        HTTPReply(statusCode: status, headers: ["Content-Type": "application/json"], body: Data(body.utf8))
    }
}

extension URLRequest {
    /// The fields of a form body, decoded the way a server does.
    var formFields: [String: String] {
        var fields: [String: String] = [:]
        for pair in String(decoding: httpBody ?? Data(), as: UTF8.self).split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map {
                $0.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? ""
            }
            guard let name = parts.first else { continue }
            fields[name] = parts.count > 1 ? parts[1] : ""
        }
        return fields
    }
}

/// Plays the person: "opens" the sign-in page and, when asked to approve, sends the browser back to the app.
final class SignInPageOpener: URLOpening, @unchecked Sendable {
    private let approves: Bool
    @MainActor private(set) var opened: [URL] = []

    init(approves: Bool) {
        self.approves = approves
    }

    @MainActor
    func open(_ url: URL) -> Bool {
        opened.append(url)
        guard approves else { return true }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        guard let redirect = query["redirect_uri"], var back = URLComponents(string: redirect) else { return true }
        back.queryItems = [
            URLQueryItem(name: "code", value: "code-1"),
            URLQueryItem(name: "state", value: query["state"]),
            URLQueryItem(name: "iss", value: SelfRegisteringService.issuer),
        ]
        if let target = back.url {
            Task { _ = try? await URLSession.shared.data(from: target) }
        }
        return true
    }
}

/// A Keychain that refuses to save, as a locked one does.
final class RefusingSecretVault: SecretVault, @unchecked Sendable {
    let vaultID = "refusing-vault"
    func storeSecret(accountHandle: AccountHandleID, secret: ZeroizingBuffer) -> Bool { false }
    func loadSecret(accountHandle: AccountHandleID) -> ZeroizingBuffer? { nil }
    func hasSecret(accountHandle: AccountHandleID) -> Bool { false }
    func deleteSecret(accountHandle: AccountHandleID) {}
}
