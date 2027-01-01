import Foundation

public enum ThemeLicense: String, Codable, CaseIterable, Sendable {
    case cc0 = "CC0-1.0"
    case mit = "MIT"
    case attribution = "CC-BY-4.0"
}

struct ThemeSubmission: Codable, Sendable {
    let schema_version: Int
    let description: String
    let license: ThemeLicense
    let theme: ThemePayload
}

public struct ThemeReview: Sendable, Equatable {
    public let destination: URL
    public let data: Data
    public var json: String { String(decoding: data, as: UTF8.self) }
}

public struct ReviewReceipt: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable {
        case pending, validated, publishing, approved, rejected

        public var label: String {
            switch self {
            case .pending: "Pending review"
            case .approved: "Approved"
            case .validated: "Validated"
            case .publishing: "Publishing"
            case .rejected: "Rejected"
            }
        }
    }

    public let id: String
    public let status: Status
    public let feedback: String?
}

protocol ThemeTransport: Sendable {
    func send(_ request: URLRequest) async throws -> Data
}

private final class RegistryTransport: NSObject, ThemeTransport, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func send(_ request: URLRequest) async throws -> Data {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 30
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              response.url == request.url else { throw ThemeIssue("The registry declined the request.") }
        var body = Data()
        for try await byte in bytes {
            guard body.count < 16_384 else { throw ThemeIssue("The review response was too large.") }
            body.append(byte)
        }
        return body
    }
}

public struct ThemeRegistry: Sendable {
    public let endpoint: URL
    private let authorization: @Sendable () -> String?
    private let transport: any ThemeTransport

    public static var configured: ThemeRegistry? {
        ThemeRegistry(base: ProcessInfo.processInfo.environment["FERRO_THEME_REGISTRY_URL"],
                      authorization: { ProcessInfo.processInfo.environment["FERRO_THEME_REGISTRY_TOKEN"] },
                      transport: RegistryTransport())
    }

    init?(base: String?, authorization: @escaping @Sendable () -> String?, transport: any ThemeTransport) {
        guard let base, let url = URL(string: base, encodingInvalidCharacters: false),
              url.scheme == "https", let host = url.host, !host.isEmpty, url.user == nil,
              url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/" else { return nil }
        endpoint = url.appending(path: "v1/submissions")
        self.authorization = authorization
        self.transport = transport
    }

    public func review(_ package: PortableTheme, description: String, license: ThemeLicense) throws -> ThemeReview {
        guard PortableTheme.plain(description, limit: 500) else {
            throw ThemeIssue("Enter a plain description of up to 500 characters.")
        }
        let submission = ThemeSubmission(schema_version: 1, description: description, license: license, theme: package.payload)
        return ThemeReview(destination: endpoint, data: try PortableTheme.encode(submission))
    }

    public func submit(_ review: ThemeReview, confirmed: ThemeReview?) async throws -> ReviewReceipt {
        guard review == confirmed, review.destination == endpoint else {
            throw ThemeIssue("Confirm the current contents, destination and license.")
        }
        return try await request(id: nil, body: review.data)
    }

    public func status(id: String) async throws -> ReviewReceipt {
        guard Self.valid(id) else { throw ThemeIssue("Invalid review ID.") }
        return try await request(id: id, body: nil)
    }

    private static func valid(_ id: String) -> Bool {
        id.wholeMatch(of: /[A-Za-z0-9_-]{1,128}/) != nil
    }

    /// A receipt contains only string members. Decode the flat object strictly,
    /// including duplicate members that Codable would otherwise discard.
    private static func decode(_ data: Data) -> ReviewReceipt? {
        guard let fields = try? JSONDecoder().decode([String: String].self, from: data),
              fields.keys.allSatisfy({ ["id", "status", "feedback"].contains($0) }),
              let id = fields["id"], valid(id),
              let status = fields["status"].flatMap(ReviewReceipt.Status.init(rawValue:)) else { return nil }
        var quoted = false
        var escaped = false
        var members = 0
        var separators = 0
        for byte in data {
            if escaped { escaped = false }
            else if quoted && byte == 92 { escaped = true }
            else if byte == 34 { quoted.toggle() }
            else if !quoted && byte == 58 { members += 1 }
            else if !quoted && byte == 44 { separators += 1 }
        }
        guard members == fields.count, separators == members - 1 else { return nil }
        if let feedback = fields["feedback"] {
            let invalid = CharacterSet.controlCharacters.subtracting(.newlines)
            guard feedback.utf8.count <= 4096, feedback.rangeOfCharacter(from: invalid) == nil else { return nil }
        }
        return ReviewReceipt(id: id, status: status, feedback: fields["feedback"])
    }

    private func request(id: String?, body: Data?) async throws -> ReviewReceipt {
        guard let access = authorization(), !access.isEmpty, access.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw ThemeIssue("Configure registry authorization outside Designer first.")
        }
        var request = URLRequest(url: id.map { endpoint.appending(component: $0) } ?? endpoint)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        // Never surface transport errors, headers or response bodies in the workspace.
        guard let data = try? await transport.send(request), data.count <= 16_384,
              let receipt = Self.decode(data), id == nil || id == receipt.id,
              !receipt.id.contains(access), !(receipt.feedback ?? "").contains(access) else {
            throw ThemeIssue("Could not verify the registry response. Check the review status before retrying.")
        }
        return receipt
    }
}
