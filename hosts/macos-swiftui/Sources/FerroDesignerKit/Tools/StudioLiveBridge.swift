import Foundation
import Darwin
import CryptoKit

/// One tool call sent from the CLI/MCP process to the running app.
public struct StudioBridgeRequest: Codable, Equatable, Sendable {
    public var tool: StudioCapabilityID
    public var arguments: StudioToolArguments
    public var origin: StudioToolOrigin
    public var clientName: String
    public var allowances: StudioToolAllowances

    public init(tool: StudioCapabilityID, arguments: StudioToolArguments, origin: StudioToolOrigin, clientName: String, allowances: StudioToolAllowances) {
        self.tool = tool
        self.arguments = arguments
        self.origin = origin
        self.clientName = clientName
        self.allowances = allowances
    }
}

private struct StudioBridgeResponse: Codable {
    var isError: Bool
    var json: String
}

/// Socket location and framing shared by both ends. Each message is one JSON line.
public enum StudioBridgeEndpoint {
    static let maxMessageBytes = 32 * 1024 * 1024

    /// One socket per data directory, in the per-user temp folder (0700, not affected by TMPDIR).
    public static func socketPath(rootURL: URL) -> String {
        let canonical = rootURL.resolvingSymlinksInPath().standardizedFileURL.path
        let digest = SHA256.hash(data: Data(canonical.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let length = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        let base = length > 0 ? String(cString: buffer) : NSTemporaryDirectory()
        return URL(fileURLWithPath: base, isDirectory: true).appendingPathComponent("ferro-designer-\(digest).sock").path
    }

    static func withAddress<R>(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> R) -> R? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        return withUnsafePointer(to: &address) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, size) }
        }
    }

    static func configure(_ fd: Int32) {
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    static func setReadTimeout(_ fd: Int32, seconds: Int) {
        var tv = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    }

    static func readLine(_ fd: Int32) -> Data? {
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 65_536)
        while data.count < maxMessageBytes {
            let n = read(fd, &chunk, chunk.count)
            if n < 0 && errno == EINTR { continue }
            guard n > 0 else { return nil }
            if let end = chunk[0..<n].firstIndex(of: 0x0A) {
                data.append(contentsOf: chunk[0..<end])
                return data
            }
            data.append(contentsOf: chunk[0..<n])
        }
        return nil
    }

    static func writeLine(_ fd: Int32, _ payload: Data) -> Bool {
        var bytes = [UInt8](payload)
        bytes.append(0x0A)
        var offset = 0
        while offset < bytes.count {
            let n = bytes.withUnsafeBytes { write(fd, $0.baseAddress!.advanced(by: offset), bytes.count - offset) }
            if n < 0 && errno == EINTR { continue }
            guard n > 0 else { return false }
            offset += n
        }
        return true
    }
}

/// Runs inside the app and answers tool calls with the live store.
public final class StudioBridgeServer: @unchecked Sendable {
    public typealias Handler = @Sendable (StudioBridgeRequest) async -> StudioCommandResult

    private let path: String
    private let handler: Handler
    private let lock = NSLock()
    private var listener: Int32 = -1
    private let queue = DispatchQueue(label: "ai.helms.ferrodesigner.bridge", attributes: .concurrent)

    public init(rootURL: URL, handler: @escaping Handler) {
        self.path = StudioBridgeEndpoint.socketPath(rootURL: rootURL)
        self.handler = handler
    }

    /// Returns false when another app instance already serves this data directory.
    @discardableResult
    public func start() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard listener < 0 else { return true }
        if let probe = StudioBridgeClient.connect(path: path) {
            close(probe)
            return false
        }
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        let bound = StudioBridgeEndpoint.withAddress(path) { bind(fd, $0, $1) == 0 } ?? false
        guard bound, chmod(path, 0o600) == 0, listen(fd, 16) == 0 else {
            close(fd)
            return false
        }
        listener = fd
        queue.async { [weak self] in
            while true {
                let client = accept(fd, nil, nil)
                if client < 0 {
                    if errno == EINTR || errno == ECONNABORTED { continue }
                    return
                }
                guard let self else { close(client); return }
                self.queue.async { self.serve(client) }
            }
        }
        return true
    }

    public func stop() {
        lock.lock(); defer { lock.unlock() }
        guard listener >= 0 else { return }
        unlink(path)
        shutdown(listener, SHUT_RDWR)
        close(listener)
        listener = -1
    }

    private func serve(_ client: Int32) {
        StudioBridgeEndpoint.configure(client)
        StudioBridgeEndpoint.setReadTimeout(client, seconds: 10)
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(client, &uid, &gid) == 0, uid == getuid(),
              let line = StudioBridgeEndpoint.readLine(client) else {
            close(client)
            return
        }
        let handler = self.handler
        Task {
            let result: StudioCommandResult
            if let request = try? JSONDecoder().decode(StudioBridgeRequest.self, from: line) {
                result = await handler(request)
            } else {
                result = StudioCommandResult(isError: true, json: #"{"schema_version":1,"ok":false,"error":"the app and the CLI are different versions; rebuild both"}"#)
            }
            if let payload = try? JSONEncoder().encode(StudioBridgeResponse(isError: result.isError, json: result.json)) {
                _ = StudioBridgeEndpoint.writeLine(client, payload)
            }
            close(client)
        }
    }

    deinit { stop() }
}

public enum StudioBridgeClient {
    static func connect(path: String) -> Int32? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        StudioBridgeEndpoint.configure(fd)
        let connected = StudioBridgeEndpoint.withAddress(path) { Darwin.connect(fd, $0, $1) == 0 } ?? false
        guard connected else { close(fd); return nil }
        return fd
    }

    /// Returns nil only when no app is listening. Once a request is sent, a lost reply is an
    /// error, never a retry, so a write can't run twice. Blocks the calling thread.
    public static func send(_ request: StudioBridgeRequest, rootURL: URL, timeoutSeconds: Int = 660) -> StudioCommandResult? {
        guard let fd = connect(path: StudioBridgeEndpoint.socketPath(rootURL: rootURL)) else { return nil }
        defer { close(fd) }
        StudioBridgeEndpoint.setReadTimeout(fd, seconds: timeoutSeconds)
        guard let payload = try? JSONEncoder().encode(request),
              StudioBridgeEndpoint.writeLine(fd, payload),
              let line = StudioBridgeEndpoint.readLine(fd),
              let response = try? JSONDecoder().decode(StudioBridgeResponse.self, from: line) else {
            return StudioCommandResult(isError: true, json: #"{"schema_version":1,"ok":false,"error":"Ferro Designer did not answer; check the app before you repeat this call"}"#)
        }
        return StudioCommandResult(isError: response.isError, json: response.json)
    }
}
