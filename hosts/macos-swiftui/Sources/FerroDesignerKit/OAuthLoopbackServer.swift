import Foundation
import Darwin
import AppKit

// MARK: - Browser Opener Contract

public protocol URLOpening: Sendable {
    @MainActor func open(_ url: URL) -> Bool
}

public struct WorkspaceURLOpener: URLOpening, Sendable {
    public init() {}

    @MainActor
    public func open(_ url: URL) -> Bool {
        NSWorkspace.shared.open(url)
    }
}

// MARK: - Loopback OAuth 2.0 Callback Server (127.0.0.1:0)

public struct OAuthLoopbackCallback: Equatable, Sendable {
    public let code: String
    public let state: String

    public init(code: String, state: String) {
        self.code = code
        self.state = state
    }
}

public enum OAuthLoopbackError: Error, LocalizedError, Equatable, Sendable {
    case bindFailed(String)
    case cancelled
    case timeout
    case stateMismatch
    case providerError(String)
    case invalidCallback

    public var errorDescription: String? {
        switch self {
        case .bindFailed(let msg): return "Could not start local OAuth callback server: \(msg)"
        case .cancelled: return "Browser sign-in was cancelled."
        case .timeout: return "Timed out waiting for browser authorization callback."
        case .stateMismatch: return "OAuth state verification failed (CSRF protection)."
        case .providerError(let msg): return "Authorization denied: \(msg)"
        case .invalidCallback: return "Received invalid OAuth callback from browser."
        }
    }
}

public final class OAuthLoopbackServer: @unchecked Sendable {
    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var assignedPort: UInt16 = 0

    public init() {}

    deinit {
        stop()
    }

    public var redirectURI: String? {
        lock.lock(); defer { lock.unlock() }
        guard assignedPort > 0 else { return nil }
        return "http://127.0.0.1:\(assignedPort)/oauth/callback"
    }

    public func start() throws -> UInt16 {
        lock.lock(); defer { lock.unlock() }
        if listenFD >= 0 && assignedPort > 0 {
            return assignedPort
        }

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw OAuthLoopbackError.bindFailed("socket() failed (\(errno))")
        }

        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(0).bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindResult = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            let err = errno
            close(fd)
            throw OAuthLoopbackError.bindFailed("bind() failed (\(err))")
        }

        guard Darwin.listen(fd, 4) == 0 else {
            let err = errno
            close(fd)
            throw OAuthLoopbackError.bindFailed("listen() failed (\(err))")
        }

        var boundAddr = sockaddr_in()
        var boundLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameRes = withUnsafeMutablePointer(to: &boundAddr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.getsockname(fd, sockPtr, &boundLen)
            }
        }
        guard nameRes == 0 else {
            let err = errno
            close(fd)
            throw OAuthLoopbackError.bindFailed("getsockname() failed (\(err))")
        }

        self.listenFD = fd
        self.assignedPort = UInt16(bigEndian: boundAddr.sin_port)
        return self.assignedPort
    }

    public func stop() {
        lock.lock()
        let fd = listenFD
        listenFD = -1
        assignedPort = 0
        lock.unlock()
        if fd >= 0 {
            Darwin.close(fd)
        }
    }

    public func waitForCallback(
        expectedState: String,
        timeoutSeconds: TimeInterval = 180
    ) async -> Result<OAuthLoopbackCallback, OAuthLoopbackError> {
        let fd: Int32 = {
            lock.lock(); defer { lock.unlock() }
            return listenFD
        }()
        guard fd >= 0 else {
            return .failure(.bindFailed("Callback server is not running."))
        }

        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            if Task.isCancelled {
                stop()
                return .failure(.cancelled)
            }

            let accepted = await Task.detached(priority: .userInitiated) { () -> Int32 in
                var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                let ready = Darwin.poll(&pfd, 1, 100)
                if ready <= 0 { return -1 }
                return Darwin.accept(fd, nil, nil)
            }.value

            if accepted < 0 {
                continue
            }

            defer {
                Darwin.close(accepted)
                stop()
            }

            let outcome = Self.handleClientSocket(clientFD: accepted, expectedState: expectedState)
            return outcome
        }

        stop()
        return .failure(.timeout)
    }

    private static func handleClientSocket(
        clientFD: Int32,
        expectedState: String
    ) -> Result<OAuthLoopbackCallback, OAuthLoopbackError> {
        var buffer = [UInt8](repeating: 0, count: 8192)
        let bytesRead = Darwin.recv(clientFD, &buffer, buffer.count, 0)
        guard bytesRead > 0 else {
            sendHTML(clientFD: clientFD, status: "400 Bad Request", title: "Invalid Request", message: "No callback data received.")
            return .failure(.invalidCallback)
        }

        let requestText = String(decoding: buffer.prefix(bytesRead), as: UTF8.self)
        guard let firstLine = requestText.split(whereSeparator: \.isNewline).first else {
            sendHTML(clientFD: clientFD, status: "400 Bad Request", title: "Invalid Request", message: "Malformed HTTP callback.")
            return .failure(.invalidCallback)
        }
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendHTML(clientFD: clientFD, status: "400 Bad Request", title: "Invalid Request", message: "Malformed HTTP request line.")
            return .failure(.invalidCallback)
        }
        let targetPath = String(parts[1])
        guard let comps = URLComponents(string: "http://127.0.0.1\(targetPath)") else {
            sendHTML(clientFD: clientFD, status: "400 Bad Request", title: "Invalid Callback", message: "Could not parse callback URL.")
            return .failure(.invalidCallback)
        }
        let query = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).map { ($0.name, $0.value ?? "") })

        if let providerErr = query["error"], !providerErr.isEmpty {
            let desc = query["error_description"] ?? providerErr
            sendHTML(clientFD: clientFD, status: "400 Bad Request", title: "Authorization Denied", message: escapeHTML(desc))
            return .failure(.providerError(desc))
        }

        guard let code = query["code"], !code.isEmpty,
              let state = query["state"], !state.isEmpty else {
            sendHTML(clientFD: clientFD, status: "400 Bad Request", title: "Missing Parameters", message: "Callback did not include code and state.")
            return .failure(.invalidCallback)
        }

        guard state == expectedState else {
            sendHTML(clientFD: clientFD, status: "400 Bad Request", title: "State Mismatch", message: "Authorization state verification failed. You may close this tab.")
            return .failure(.stateMismatch)
        }

        sendHTML(
            clientFD: clientFD,
            status: "200 OK",
            title: "Connected to Ferro Designer",
            message: "Authorization complete. You can close this browser tab and return to Ferro Designer."
        )
        return .success(OAuthLoopbackCallback(code: code, state: state))
    }

    private static func sendHTML(clientFD: Int32, status: String, title: String, message: String) {
        let body = """
        <!doctype html>
        <html><head><meta charset="utf-8"><title>\(title)</title>
        <style>body{font-family:-apple-system,BlinkMacSystemFont,sans-serif;background:#0b0d12;color:#f1f5f9;display:flex;align-items:center;justify-content:center;height:100vh;margin:0}
        .card{background:#131720;border:1px solid #272e3f;border-radius:10px;padding:28px 32px;max-width:440px;text-align:center}
        h1{font-size:18px;margin:0 0 10px}p{font-size:13.5px;color:#a1adbf;line-height:1.5;margin:0}</style></head>
        <body><div class="card"><h1>\(title)</h1><p>\(message)</p></div></body></html>
        """
        let bodyData = Data(body.utf8)
        let headers = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        var response = Data(headers.utf8)
        response.append(bodyData)
        response.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var sent = 0
            while sent < rawBuf.count {
                let n = Darwin.send(clientFD, base.advanced(by: sent), rawBuf.count - sent, 0)
                if n <= 0 { break }
                sent += n
            }
        }
    }

    private static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

// MARK: - OAuth 2.0 PKCE Token Exchange

public protocol OAuthTokenExchanging: Sendable {
    func exchangeCode(
        tokenURL: URL,
        clientId: String,
        code: String,
        redirectURI: String,
        codeVerifier: String
    ) async -> Result<String, ConnectorError>
}

public struct LiveOAuthTokenExchanger: OAuthTokenExchanging, Sendable {
    public init() {}

    public func exchangeCode(
        tokenURL: URL,
        clientId: String,
        code: String,
        redirectURI: String,
        codeVerifier: String
    ) async -> Result<String, ConnectorError> {
        var req = URLRequest(url: tokenURL, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        var bodyComps = URLComponents()
        bodyComps.queryItems = [
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "code_verifier", value: codeVerifier)
        ]
        req.httpBody = bodyComps.percentEncodedQuery?.data(using: .utf8)

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let errText = SecretRedactor.redact(String(decoding: data, as: UTF8.self))
                return .failure(.authFailed("Token exchange HTTP \(http.statusCode): \(errText.prefix(200))"))
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let accessToken = json["access_token"] as? String,
                  !accessToken.isEmpty else {
                return .failure(.authFailed("OAuth token response did not include access_token."))
            }
            return .success(accessToken)
        } catch {
            return .failure(.authFailed(SecretRedactor.redact(error.localizedDescription)))
        }
    }
}
