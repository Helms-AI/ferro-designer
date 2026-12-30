import Foundation
import CryptoKit
import Security

// MARK: - RFC 7636 PKCE (S256)

public enum PKCEError: Error, Equatable, Sendable, LocalizedError {
    case rngFailed(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .rngFailed(let status): return "Secure random generation failed (OSStatus \(status))"
        }
    }
}

public struct PKCEChallenge: Equatable, Sendable {
    public let verifier: String
    public let challenge: String
    public let method: String = "S256"
}

public enum PKCEHelper {
    public static func generateChallenge() throws -> PKCEChallenge {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            throw PKCEError.rngFailed(status)
        }
        let verifier = base64URLEncode(Data(bytes))
        return challenge(forVerifier: verifier)
    }

    public static func challenge(forVerifier verifier: String) -> PKCEChallenge {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return PKCEChallenge(verifier: verifier, challenge: base64URLEncode(Data(digest)))
    }

    public static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

// MARK: - Secret Redaction

public enum SecretRedactor {
    private static let rules: [(pattern: String, template: String, options: NSRegularExpression.Options)] = [
        (#"https?://[^/\s:@]+:[^/\s@]+@"#, "https://[REDACTED]@", [.caseInsensitive]),
        (#"(?i)Authorization\s*:\s*(?:Bearer|Basic)\s+[^\s"',;&}\])]+ "#, "Authorization: [REDACTED] ", []),
        (#"(?i)\bBearer\s+[^\s"',;&}\])]+ "#, "Bearer [REDACTED] ", []),
        (#"(?i)\bBearer\s+[^\s"',;&}\])]+$"#, "Bearer [REDACTED]", []),
        (#"(?i)\bBearer\s+[^\s"',;&}\])]+(?=[,"';&}\])])"#, "Bearer [REDACTED]", []),
        (#"(?i)\bBasic\s+[A-Za-z0-9+/=]{6,}"#, "Basic [REDACTED]", []),
        (#"(?i)(?:x-api-key|anthropic-api-key)\s*[:=]\s*[^\s"',;&}\])]+ "#, "[REDACTED] ", []),
        (#"(?i)(?:x-api-key|anthropic-api-key)\s*[:=]\s*[^\s"',;&}\])]+$"#, "[REDACTED]", []),
        (#"(?i)(oauth_token|access_token|refresh_token|api_key|client_secret)=[^\s"',;&}\])]+ "#, "$1=[REDACTED] ", []),
        (#"(?i)(oauth_token|access_token|refresh_token|api_key|client_secret)=[^\s"',;&}\])]+(?=[,"';&}\])]|$)"#, "$1=[REDACTED]", []),
        (#"\b(?:sk-[A-Za-z0-9_\-]+|ghp_[A-Za-z0-9_]+|gho_[A-Za-z0-9_]+|ghu_[A-Za-z0-9_]+|ghs_[A-Za-z0-9_]+|ghr_[A-Za-z0-9_]+|github_pat_[A-Za-z0-9_]+|figd_[A-Za-z0-9_\-]+|xox[bp]-[A-Za-z0-9\-]+|AKIA[0-9A-Z]{16})\b"#, "[REDACTED]", [])
    ]

    public static func redact(_ input: String) -> String {
        var result = input
        for rule in rules {
            guard let regex = try? NSRegularExpression(pattern: rule.pattern, options: rule.options) else { continue }
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: rule.template)
        }
        return result
    }
}

// MARK: - Secret Store (macOS Keychain + In-Memory Double)

public protocol SecretStoring: Sendable {
    func save(account: String, secret: String) -> Bool
    func load(account: String) -> String?
    func hasSecret(account: String) -> Bool
    func delete(account: String)
}

public final class InMemorySecretStore: SecretStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: String] = [:]

    public init() {}

    public func save(account: String, secret: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        items[account] = secret
        return true
    }

    public func load(account: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return items[account]
    }

    public func hasSecret(account: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return items[account] != nil
    }

    public func delete(account: String) {
        lock.lock(); defer { lock.unlock() }
        items.removeValue(forKey: account)
    }
}

public struct KeychainSecretStore: SecretStoring, Sendable {
    public let service: String

    public init(service: String = "ai.helms.ferrodesigner") {
        self.service = service
    }

    public func save(account: String, secret: String) -> Bool {
        let data = Data(secret.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
    }

    public func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    public func hasSecret(account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnAttributes as String: false,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    public func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Append-Only Redacted JSONL Audit Logger (0700 dir / 0600 file)

public final class AuditLogger: @unchecked Sendable {
    private let lock = NSLock()
    public let fileURL: URL
    private let formatter = ISO8601DateFormatter()

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else if let envDir = ProcessInfo.processInfo.environment["FERRO_DESIGNER_DATA_DIR"], !envDir.isEmpty {
            self.fileURL = URL(fileURLWithPath: envDir, isDirectory: true).appendingPathComponent("audit.jsonl")
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            self.fileURL = appSupport
                .appendingPathComponent("FerroDesigner", isDirectory: true)
                .appendingPathComponent("audit.jsonl")
        }
    }

    @discardableResult
    public func append(category: String, detail: String) -> AuditEvent {
        lock.lock(); defer { lock.unlock() }
        let safeCategory = SecretRedactor.redact(category)
        let safeDetail = SecretRedactor.redact(detail)
        let ts = formatter.string(from: Date())
        let event = AuditEvent(id: UUID().uuidString, timestamp: ts, category: safeCategory, detail: safeDetail)

        let payload: [String: String] = [
            "id": event.id,
            "timestamp": event.timestamp,
            "category": event.category,
            "detail": event.detail
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
           var line = String(data: data, encoding: .utf8) {
            line.append("\n")
            let fm = FileManager.default
            let dir = fileURL.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
            let bytes = Data(line.utf8)
            if fm.fileExists(atPath: fileURL.path),
               let handle = try? FileHandle(forWritingTo: fileURL) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: bytes)
                try? handle.close()
            } else {
                try? bytes.write(to: fileURL, options: .atomic)
            }
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        }
        return event
    }

    public func loadRecent(limit: Int = 200) -> [AuditEvent] {
        lock.lock(); defer { lock.unlock() }
        guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        let lines = content.split(whereSeparator: \.isNewline)
        let decoder = JSONDecoder()
        var events: [AuditEvent] = []
        for line in lines.suffix(max(0, limit)).reversed() {
            if let data = line.data(using: .utf8),
               let ev = try? decoder.decode(AuditEvent.self, from: data) {
                events.append(ev)
            }
        }
        return events
    }
}
