import Foundation

/// Removes credentials from tool text before it is logged or returned.
enum ToolLogRedactor {
    private static let secretName = "secret|password|passwd|passphrase|api_?key|access_?key|private_?key|access_?token|refresh_?token|id_?token|bearer|credentials?|authorization"

    static func redact(arguments: [String: String]) -> [String: String] {
        arguments.reduce(into: [:]) { result, pair in
            let isSecret = pair.key.range(of: "(?:\(secretName))$", options: [.regularExpression, .caseInsensitive]) != nil
            result[pair.key] = isSecret ? "[REDACTED]" : redact(text: pair.value)
        }
    }

    /// Covers URL credentials, URL query strings and secret-named fields inside nested JSON.
    static func redact(text: String) -> String {
        let rules = [
            (#"(https?://)[^/\s"'@]+@"#, "$1[REDACTED]@"),
            (#"(https?://[^\s"'?]+)\?[^\s"'#]+"#, "$1?[REDACTED]"),
            ("(\"[^\"]*(?:\(secretName))\"\\s*:\\s*)\"(?:[^\"\\\\]|\\\\.)*\"", "$1\"[REDACTED]\"")
        ]
        let cleaned = rules.reduce(text) { partial, rule in
            partial.replacingOccurrences(of: rule.0, with: rule.1, options: [.regularExpression, .caseInsensitive])
        }
        return SecretRedactor.redact(cleaned)
    }
}
