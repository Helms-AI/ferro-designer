import Foundation
import CryptoKit
import Security

// MARK: - RFC 7636 PKCE (S256)

public struct PKCEChallenge: Equatable, Sendable {
    public let verifier: String
    public let challenge: String
    public let method: String = "S256"
}

public enum PKCEHelper {
    public static func generateChallenge() -> PKCEChallenge {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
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
    private static let patterns: [String] = [
        #"Bearer\s+[^\s"',;&}\])]+"#,
        #"oauth_token=[^\s"',;&}\])]+"#,
        #"sk-[A-Za-z0-9_\-]+"#,
        #"ghp_[A-Za-z0-9_]+"#,
        #"gho_[A-Za-z0-9_]+"#
    ]

    public static func redact(_ input: String) -> String {
        var result = input
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            let replacement = pattern.hasPrefix("Bearer") ? "Bearer [REDACTED]"
                : (pattern.hasPrefix("oauth_token") ? "oauth_token=[REDACTED]" : "[REDACTED]")
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: replacement)
        }
        return result
    }
}

// MARK: - Secret Store (macOS Keychain + In-Memory Double)

public protocol SecretStoring: Sendable {
    func save(account: String, secret: String) -> Bool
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
        return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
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

// MARK: - Append-Only Redacted JSONL Audit Logger

public final class AuditLogger: @unchecked Sendable {
    private let lock = NSLock()
    public let fileURL: URL
    private let formatter = ISO8601DateFormatter()

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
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
            let dir = fileURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let bytes = Data(line.utf8)
            if FileManager.default.fileExists(atPath: fileURL.path),
               let handle = try? FileHandle(forWritingTo: fileURL) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: bytes)
                try? handle.close()
            } else {
                try? bytes.write(to: fileURL)
            }
        }
        return event
    }
}
