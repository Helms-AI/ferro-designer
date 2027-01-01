import Foundation
import FerroWebConnectorsKit

/// Moves the sign-ins that older versions saved as a bare token into the shared sign-in vault.
///
/// Older versions kept one Keychain item per service, under the account `connector.<id>`.
/// The old item is deleted only after the sign-in is safely in the vault.
public struct LegacyConnectorTokenMigration: Sendable {
    public struct Outcome: Equatable, Sendable {
        /// Services whose old item is gone: it was moved, or a newer sign-in already replaced it.
        public let migrated: [String]
        /// Services whose old item could not be moved and is still in place.
        public let kept: [String]

        public init(migrated: [String], kept: [String]) {
            self.migrated = migrated
            self.kept = kept
        }
    }

    public static let accountLabel = "default"
    public static let authSource = "legacy_token"

    public let registry: WebConnectorRegistryBridge
    public let secretStore: any SecretStoring

    public init(registry: WebConnectorRegistryBridge, secretStore: any SecretStoring) {
        self.registry = registry
        self.secretStore = secretStore
    }

    /// The Keychain account that older versions used for a service.
    public static func legacyAccount(for connectorID: String) -> String {
        "connector.\(connectorID)"
    }

    /// `configs` supplies the token endpoint a person typed for a service, where the catalog has none.
    public func run(configs: [String: ConnectorOAuthConfig]) -> Outcome {
        var migrated: [String] = []
        var kept: [String] = []
        for spec in registry.loadProviderSpecs() {
            let legacyAccount = Self.legacyAccount(for: spec.id)
            // Asking whether the item exists reads no secret, so it never makes Keychain ask the person.
            guard secretStore.hasSecret(account: legacyAccount) else { continue }
            let config = configs[spec.id]
            // A saved sign-in must name where its token is renewed. Without that, the old item stays.
            guard let tokenEndpoint = Self.tokenEndpoint(for: spec, config: config),
                  let token = secretStore.load(account: legacyAccount), !token.isEmpty else {
                kept.append(spec.id)
                continue
            }
            let signIn = TokenOnlySignIn(
                providerID: spec.id,
                label: Self.accountLabel,
                authSource: Self.authSource,
                accessToken: token,
                clientID: config?.clientId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                issuer: spec.issuer,
                scope: nil,
                tokenEndpoint: tokenEndpoint
            )
            do {
                // A sign-in made since then is newer than the old item, so it stays.
                try registry.save(signIn, replacingExisting: false)
                secretStore.delete(account: legacyAccount)
                migrated.append(spec.id)
            } catch {
                kept.append(spec.id)
            }
        }
        return Outcome(migrated: migrated, kept: kept)
    }

    private static func tokenEndpoint(for spec: ProviderSpec, config: ConnectorOAuthConfig?) -> URL? {
        var candidates = [config?.tokenURL ?? "", spec.tokenURL]
        switch spec.signIn {
        case .publicClient(let app)?: candidates.append(app.tokenURL.absoluteString)
        case .brokeredClient(let app)?: candidates.append(app.tokenURL.absoluteString)
        default: break
        }
        return candidates
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .compactMap { URL(string: $0) }
            .first { $0.scheme == "https" }
    }
}
