import CryptoKit
import Foundation
import FerroWebConnectorsOAuth

/// Where this build of the app gets its registered OAuth apps, and whose signature on that list it trusts.
///
/// Google Drive, Dropbox, OneDrive, GitHub, Figma and Canva sign in through an app that is registered with the
/// service ahead of time. The list of those apps is public, signed, and fetched from `url`. A build that names no
/// address and keys trusts no list, and those services say that their sign-in is not set up in this build.
public struct RegisteredAppSettings: Equatable, Sendable {
    /// Info.plist key: the https address of the signed list.
    public static let urlKey = "FerroOAuthAppsURL"
    /// Info.plist key: a dictionary from key ID to an Ed25519 public key in base64.
    public static let keysKey = "FerroOAuthAppsKeys"

    /// What the running app was built with.
    public static let process = RegisteredAppSettings(bundle: .main)

    public let url: URL
    /// Key ID to the raw Ed25519 public key.
    public let trustedKeys: [String: Data]

    /// Nil unless the address is https and every key is a valid Ed25519 public key.
    ///
    /// One bad value means the build was put together wrongly, so nothing in it is trusted.
    public init?(url: String?, keys: [String: String]?) {
        guard let url, let address = URLComponents(string: url), address.scheme == "https",
              address.host?.isEmpty == false, let parsed = address.url,
              let keys, !keys.isEmpty else { return nil }
        var trusted: [String: Data] = [:]
        for (id, encoded) in keys {
            guard !id.isEmpty, let raw = Data(base64Encoded: encoded),
                  (try? Curve25519.Signing.PublicKey(rawRepresentation: raw)) != nil else { return nil }
            trusted[id] = raw
        }
        self.url = parsed
        trustedKeys = trusted
    }

    /// Reads the two Info.plist keys. A value of the wrong kind counts as missing.
    public init?(bundle: Bundle) {
        let info = bundle.infoDictionary
        self.init(url: info?[Self.urlKey] as? String, keys: info?[Self.keysKey] as? [String: String])
    }

    /// The keys in the form the sign-in engine checks a signature with.
    var publicKeys: [String: Curve25519.Signing.PublicKey] {
        trustedKeys.compactMapValues { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }
    }
}

extension WebConnectorRegistryBridge {
    /// The OAuth apps registered ahead of time that this build trusts. Without settings there are none.
    ///
    /// The last verified list is kept beside the accounts, so a sign-in also works offline.
    public func registeredApps(transport: any HTTPTransport = URLSessionHTTPTransport()) -> any OAuthAppDirectory {
        guard let settings = registeredAppSettings else { return NoOAuthApps() }
        return ConfiguredOAuthApps(source: RemoteOAuthAppConfigSource(
            url: settings.url,
            trustedPublicKeys: settings.publicKeys,
            cache: OAuthAppConfigCache(configDirectory: configDirectory),
            transport: transport
        ))
    }
}
