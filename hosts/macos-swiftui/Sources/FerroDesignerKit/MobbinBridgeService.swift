import Foundation
import FerroWebConnectorsKit
import FerroWebConnectorsMobbin
import FerroWebConnectorsOAuth

// MARK: - Mobbin reference search

/// Stands in when the catalog names no Mobbin server to search.
private struct NoMobbinServer: MobbinTransporting {
    private static let unavailable = MobbinClientError.transportError("Mobbin search is not available in this setup.")

    func searchScreens(
        query: MobbinSearchQuery, accountHandle: AccountHandleID, mode: MobbinTransportMode
    ) async throws -> [MobbinScreen] {
        throw Self.unavailable
    }

    func listFlows(
        query: MobbinSearchQuery, accountHandle: AccountHandleID, mode: MobbinTransportMode
    ) async throws -> [MobbinFlow] {
        throw Self.unavailable
    }

    func listCollections(accountHandle: AccountHandleID, mode: MobbinTransportMode) async throws -> [MobbinCollection] {
        throw Self.unavailable
    }
}

/// Searches Mobbin as the account a person signed in with under Settings → Connectors.
public struct MobbinBridgeService: Sendable {
    public static let providerID = "mobbin"

    public let registry: WebConnectorRegistryBridge
    public let transport: any MobbinTransporting

    /// `tokens` lends the access token of a saved sign-in and renews it. `http` carries the requests to Mobbin.
    public init(
        registry: WebConnectorRegistryBridge = WebConnectorRegistryBridge(),
        transport: (any MobbinTransporting)? = nil,
        tokens: (any AccessTokenProviding)? = nil,
        http: any HTTPTransport = URLSessionHTTPTransport()
    ) {
        self.registry = registry
        self.transport = transport ?? Self.signedInTransport(registry: registry, tokens: tokens, http: http)
    }

    /// Mobbin's own MCP server, as the catalog names it, with the saved sign-in's access token on every call.
    private static func signedInTransport(
        registry: WebConnectorRegistryBridge,
        tokens: (any AccessTokenProviding)?,
        http: any HTTPTransport
    ) -> any MobbinTransporting {
        guard case .mcpAuthorization(let server)? = registry.providerSpec(for: providerID)?.signIn else {
            return NoMobbinServer()
        }
        return MCPMobbinTransport(
            serverURL: server.serverURL,
            tokens: tokens ?? registry.signInCoordinator(transport: http),
            transport: http
        )
    }

    /// What a tool tells its caller when a search fails. It names the tool that connects Mobbin,
    /// where the app's own message points a person at Settings.
    public static func toolMessage(for error: any Error) -> String {
        switch error as? MobbinClientError {
        case .notConnected?:
            return "Connect Mobbin first (`connector_connect connector=mobbin`). Mobbin needs a Pro, Team or Enterprise plan."
        case .signInExpired?:
            return "Your Mobbin sign-in has expired. Connect Mobbin again (`connector_connect connector=mobbin`)."
        default:
            return error.localizedDescription
        }
    }

    /// The Mobbin account a search runs as: the default one, or else the first.
    public func activeAccount() -> AccountHandleID? {
        let accounts = registry.loadAccounts().filter { $0.providerID == Self.providerID }
        guard let active = accounts.first(where: \.isDefault) ?? accounts.first else { return nil }
        return try? AccountHandleID(value: active.accountHandleID)
    }

    /// Throws a `MobbinClientError`. Without a Mobbin sign-in it throws `.notConnected` and asks Mobbin nothing.
    public func searchScreens(
        query: String,
        platform: String = "web",
        limit: Int = 12
    ) async throws -> [MobbinScreenSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MobbinClientError.emptyQuery
        }
        guard let account = activeAccount() else {
            throw MobbinClientError.notConnected
        }
        let mobbinPlatform = MobbinPlatform(rawValue: platform.lowercased()) ?? .web
        let client = MobbinClient(accountHandle: account, transportMode: .oauthLease, transport: transport)
        let screens = try await client.searchScreens(MobbinSearchQuery(query: trimmed, platform: mobbinPlatform, limit: limit))
        return screens.map { s in
            MobbinScreenSummary(
                id: s.id,
                appName: s.appName,
                title: s.title,
                platform: s.platform.rawValue,
                platformDisplay: s.platform.displayName,
                imageURL: s.imageURL?.absoluteString
            )
        }
    }
}
