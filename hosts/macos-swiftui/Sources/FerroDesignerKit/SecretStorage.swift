import FerroWebConnectorsKit
import Foundation

/// Where this process keeps secrets: Keychain, or memory for a run that must leave Keychain alone.
///
/// Every default in the app reads `SecretStorage.process`, so nothing else picks Keychain by itself.
/// Set `FERRO_DESIGNER_SECRETS=memory` to try the app out without reading or changing a saved sign-in.
public struct SecretStorage: Sendable {
    public enum Mode: String, Sendable {
        case keychain
        /// Secrets last until the process ends. Nothing is read from Keychain or written to it.
        case memory
    }

    public static let environmentKey = "FERRO_DESIGNER_SECRETS"

    /// The storage of this process, read once from its environment.
    public static let process = SecretStorage(mode: mode(in: ProcessInfo.processInfo.environment))

    public let mode: Mode
    /// Ferro Designer's own secrets.
    public let store: any SecretStoring
    /// The sign-ins the connector registry shares with other Ferro apps.
    public let vault: any SecretVault

    public init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .keychain:
            store = KeychainSecretStore()
            vault = KeychainSecretVault()
        case .memory:
            store = InMemorySecretStore()
            vault = InMemorySecretVault()
        }
    }

    /// Unset, empty or `keychain` means Keychain. Every other value means memory:
    /// a person who sets the switch wants Keychain left alone, so a mistyped value must not reach it.
    public static func mode(in environment: [String: String]) -> Mode {
        let value = (environment[environmentKey] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return value.isEmpty || value == Mode.keychain.rawValue ? .keychain : .memory
    }

    /// What the Connectors screen says about where sign-ins are kept.
    public var summary: String {
        switch mode {
        case .keychain: return "Shared Keychain registry"
        case .memory: return "Secrets kept in memory for this run"
        }
    }
}
