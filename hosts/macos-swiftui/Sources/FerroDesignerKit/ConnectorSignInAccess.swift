import Foundation
import FerroWebConnectorsAgent
import FerroWebConnectorsKit
import FerroWebConnectorsOAuth

/// Lets ferro-web's sign-in engine open the sign-in page with the app's own opener.
struct URLOpenerBrowser: BrowserOpening {
    let opener: any URLOpening

    func open(_ url: URL) async -> Bool {
        await MainActor.run { opener.open(url) }
    }
}

extension WebConnectorRegistryBridge: ProviderDirectory {
    public func provider(id: String) throws -> ProviderSpec? {
        providerSpec(for: id)
    }
}

/// A sign-in that is an access token and nothing more: no refresh token and no expiry.
///
/// This is what older versions saved, and what the app's own sign-in code gets from a service a person added.
public struct TokenOnlySignIn: Sendable {
    public let providerID: String
    public let label: String
    public let authSource: String
    public let accessToken: String
    public let clientID: String
    public let issuer: String
    public let scope: String?
    public let tokenEndpoint: URL

    public init(
        providerID: String,
        label: String,
        authSource: String,
        accessToken: String,
        clientID: String,
        issuer: String,
        scope: String?,
        tokenEndpoint: URL
    ) {
        self.providerID = providerID
        self.label = label
        self.authSource = authSource
        self.accessToken = accessToken
        self.clientID = clientID
        self.issuer = issuer
        self.scope = scope
        self.tokenEndpoint = tokenEndpoint
    }
}

extension WebConnectorRegistryBridge {
    /// Where every saved sign-in of this registry lives, one item per account.
    public var grantVault: KeychainGrantVault {
        KeychainGrantVault(secrets: vault)
    }

    /// The access token of a saved sign-in, and nothing else of it. Nil when the item is not a sign-in.
    ///
    /// A vault item holds the refresh token too, so a request must never be given the raw item.
    public func savedAccessToken(for account: AccountHandleID) -> ZeroizingBuffer? {
        (try? grantVault.loadGrant(for: account))?.accessToken
    }

    /// Saves `signIn` as one account with one vault item, and returns the account.
    ///
    /// With `replacingExisting` false, a sign-in that account already has stays as it is.
    /// When the vault refuses, the account list is left as it was and the error is thrown.
    @discardableResult
    public func save(_ signIn: TokenOnlySignIn, replacingExisting: Bool) throws -> AccountRecord {
        let before = loadAccounts().first { $0.providerID == signIn.providerID && $0.label == signIn.label }
        let connection = try metadataStore.connectAccount(
            providerID: signIn.providerID, label: signIn.label, authSource: signIn.authSource
        )
        let account = connection.account
        do {
            let handle = try AccountHandleID(value: account.accountHandleID)
            if !replacingExisting, (try? grantVault.loadGrant(for: handle)) != nil {
                return account
            }
            try grantVault.storeGrant(
                StoredGrant(
                    accessToken: ZeroizingBuffer(utf8String: signIn.accessToken),
                    refreshToken: nil,
                    expiresAt: nil,
                    scope: signIn.scope,
                    issuer: signIn.issuer,
                    clientID: signIn.clientID,
                    clientAuth: .none,
                    resource: nil,
                    tokenEndpoint: signIn.tokenEndpoint,
                    revocationEndpoint: nil
                ),
                for: handle
            )
        } catch {
            if connection.isNew {
                try? metadataStore.removeAccount(handleID: account.accountHandleID)
            } else if let before {
                try? metadataStore.updateStatus(handleID: before.accountHandleID, status: before.status)
            }
            throw error
        }
        _ = try? metadataStore.emitEvent(
            kind: "connected", providerID: signIn.providerID, accountHandleID: account.accountHandleID, detail: signIn.label
        )
        return account
    }

    /// ferro-web's sign-in engine, on this registry's accounts and Keychain items.
    ///
    /// It signs a person in, and it lends and renews the access token of a saved sign-in.
    /// `apps` lists the OAuth apps registered ahead of time. Without any, only the services that
    /// register the app themselves can sign in.
    public func signInCoordinator(
        urlOpener: any URLOpening = WorkspaceURLOpener(),
        transport: any HTTPTransport = URLSessionHTTPTransport(),
        apps: any OAuthAppDirectory = NoOAuthApps(),
        timeoutSeconds: TimeInterval = 300
    ) -> ConnectorSignInCoordinator {
        ConnectorSignInCoordinator(environment: SignInEnvironment(
            providers: self,
            metadata: metadataStore,
            grants: grantVault,
            registrations: KeychainClientRegistrationStore(secrets: vault),
            apps: apps,
            transport: transport,
            browser: URLOpenerBrowser(opener: urlOpener),
            timeoutSeconds: timeoutSeconds
        ))
    }

    /// Runs the sign-in engine inside the app.
    public func inAppConnectorAccess(
        urlOpener: any URLOpening,
        transport: any HTTPTransport = URLSessionHTTPTransport(),
        apps: any OAuthAppDirectory = NoOAuthApps(),
        timeoutSeconds: TimeInterval = 300
    ) -> any ConnectorAccess {
        InProcessConnectorAccess(coordinator: signInCoordinator(
            urlOpener: urlOpener, transport: transport, apps: apps, timeoutSeconds: timeoutSeconds
        ))
    }
}
