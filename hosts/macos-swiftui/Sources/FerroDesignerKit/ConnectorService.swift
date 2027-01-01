import Foundation
import Security
import FerroWebConnectorsAgent
import FerroWebConnectorsKit
import FerroWebConnectorsOAuth

// MARK: - Live Connectors (Keychain / MCP / Claude Auth Probing, Browser Sign-In & Local Bundle Import)

public struct ClaudeAuthStatus: Equatable, Sendable {
    public let loggedIn: Bool
    public let email: String?
    public let orgName: String?
    public let planTier: String?
    public let authMethod: String?

    public init(
        loggedIn: Bool,
        email: String? = nil,
        orgName: String? = nil,
        planTier: String? = nil,
        authMethod: String? = nil
    ) {
        self.loggedIn = loggedIn
        self.email = email
        self.orgName = orgName
        self.planTier = planTier
        self.authMethod = authMethod
    }
}

public struct ConnectorAuthOutcome: Equatable, Sendable {
    public let connectorId: String
    public let summary: String
    public let openedURL: URL?

    public init(connectorId: String, summary: String, openedURL: URL? = nil) {
        self.connectorId = connectorId
        self.summary = summary
        self.openedURL = openedURL
    }
}

public enum ConnectorError: Error, LocalizedError, Equatable, Sendable {
    case policyDenied(String)
    case pkceFailed(String)
    case missingClientConfiguration(String)
    case authFailed(String)
    case importFailed(String)
    /// A one-click sign-in did not finish. `code` is the stable code of ferro-web's sign-in engine.
    case signInFailed(code: String, message: String)

    public var errorDescription: String? {
        switch self {
        case .policyDenied(let msg): return msg
        case .pkceFailed(let msg): return msg
        case .missingClientConfiguration(let id): return "Configure OAuth Client ID and endpoints for \(id) to launch browser PKCE."
        case .authFailed(let msg): return msg
        case .importFailed(let msg): return msg
        case .signInFailed(_, let message): return message
        }
    }
}

public protocol ConnectorServing: Sendable {
    func probeConnectors(secretStore: any SecretStoring, configuredMcpServers: [String]) -> [ConnectorRecord]
    func probeConnectorsAsync(
        secretStore: any SecretStoring,
        configuredMcpServers: [String],
        configs: [String: ConnectorOAuthConfig]
    ) async -> [ConnectorRecord]
    func beginPKCEAuth(connectorId: String, policy: ProcessPolicy) -> Result<PKCEChallenge, ConnectorError>
    func authenticate(
        connectorId: String,
        config: ConnectorOAuthConfig?,
        policy: ProcessPolicy,
        secretStore: any SecretStoring,
        urlOpener: any URLOpening
    ) async -> Result<ConnectorAuthOutcome, ConnectorError>
    /// Deletes the bare token an older version saved for the service.
    func disconnect(connectorId: String, secretStore: any SecretStoring)
    /// Signs out of one account: this Mac forgets it, and the service is asked to end the session.
    func signOut(account handleID: String) async -> ConnectorSignOut
    func portalURL(for connectorId: String) -> URL?
    func importLocalBundle(from url: URL, mode: InheritanceMode) throws -> DesignSystemModel
}

public struct LiveConnectorService: ConnectorServing, Sendable {
    public let processRunner: any ProcessRunning
    public let tokenExchanger: any OAuthTokenExchanging
    public let registry: WebConnectorRegistryBridge
    /// Signs in to the services of the official catalog. No client ID is typed for these.
    public let access: any ConnectorAccess

    /// `urlOpener` opens the sign-in page when no `access` is given.
    public init(
        processRunner: any ProcessRunning = LiveProcessRunner(),
        tokenExchanger: any OAuthTokenExchanging = LiveOAuthTokenExchanger(),
        registry: WebConnectorRegistryBridge = WebConnectorRegistryBridge(),
        urlOpener: any URLOpening = WorkspaceURLOpener(),
        access: (any ConnectorAccess)? = nil
    ) {
        self.processRunner = processRunner
        self.tokenExchanger = tokenExchanger
        self.registry = registry
        self.access = access ?? registry.inAppConnectorAccess(urlOpener: urlOpener)
    }

    public func portalURL(for connectorId: String) -> URL? {
        if let url = registry.portalURL(for: connectorId) {
            return url
        }
        switch connectorId {
        case "claude-design": return URL(string: "https://claude.ai/design")
        case "figma": return URL(string: "https://www.figma.com")
        case "mobbin": return URL(string: "https://mobbin.com")
        default: return nil
        }
    }

    public func probeConnectors(secretStore: any SecretStoring, configuredMcpServers: [String]) -> [ConnectorRecord] {
        buildRecords(secretStore: secretStore, configuredMcpServers: configuredMcpServers, claudeAuth: nil)
    }

    public func probeConnectorsAsync(
        secretStore: any SecretStoring,
        configuredMcpServers: [String],
        configs: [String: ConnectorOAuthConfig]
    ) async -> [ConnectorRecord] {
        let claudeAuth = await checkClaudeAuthStatus()
        return buildRecords(secretStore: secretStore, configuredMcpServers: configuredMcpServers, claudeAuth: claudeAuth)
    }

    private func buildRecords(
        secretStore: any SecretStoring,
        configuredMcpServers: [String],
        claudeAuth: ClaudeAuthStatus?
    ) -> [ConnectorRecord] {
        registry.buildConnectorRecords(
            secretStore: secretStore,
            configuredMcpServers: configuredMcpServers,
            claudeAuth: claudeAuth
        )
    }

    public func beginPKCEAuth(connectorId: String, policy: ProcessPolicy) -> Result<PKCEChallenge, ConnectorError> {
        guard policy.allowsConnectorSignIn else {
            return .failure(.policyDenied("Enable Connector Network in Settings → CLI / MCP & Audit to start OAuth PKCE."))
        }
        do {
            let challenge = try PKCEHelper.generateChallenge()
            return .success(challenge)
        } catch {
            return .failure(.pkceFailed(error.localizedDescription))
        }
    }

    public func authenticate(
        connectorId: String,
        config: ConnectorOAuthConfig?,
        policy: ProcessPolicy,
        secretStore: any SecretStoring,
        urlOpener: any URLOpening
    ) async -> Result<ConnectorAuthOutcome, ConnectorError> {
        let spec = registry.providerSpec(for: connectorId)
        let route = Self.signInRoute(for: spec, config: config)
        // The policy is about opening a sign-in page. A service that has none answers without it,
        // so nobody turns Connector Network on for nothing.
        guard route == .ownCommandLineTool || policy.allowsConnectorSignIn else {
            return .failure(.policyDenied("Enable Connector Network in Settings → CLI / MCP & Audit to start browser sign-in."))
        }

        switch route {
        case .claudeCommandLine:
            return await authenticateClaudeDesign(urlOpener: urlOpener)
        case .ownCommandLineTool:
            return .failure(.signInFailed(
                code: SignInFailure.notOffered.code,
                message: GitHubSignIn.connectRefusal(service: spec?.displayName ?? connectorId)
            ))
        case .catalog:
            return await signInThroughCatalog(connectorId: connectorId, spec: spec)
        case .ownClient(let clientID):
            return await authenticateWithOwnClient(
                connectorId: connectorId, clientID: clientID, spec: spec, config: config, urlOpener: urlOpener
            )
        case .needsOwnClient:
            return .failure(.missingClientConfiguration(connectorId))
        }
    }

    /// Which code signs a person in to a service.
    enum SignInRoute: Equatable {
        /// The Claude command line tool runs the sign-in.
        case claudeCommandLine
        /// The person signs in with the service's own command line tool in Terminal. No code here starts it.
        case ownCommandLineTool
        /// ferro-web's sign-in engine. Nobody types a client ID.
        case catalog
        /// The app's own sign-in code, with the client ID a person typed.
        case ownClient(clientID: String)
        /// A service a person added, before they typed its client ID.
        case needsOwnClient
    }

    static func signInRoute(for spec: ProviderSpec?, config: ConnectorOAuthConfig?) -> SignInRoute {
        let isOfficial = spec?.sourceLayer == .signedOfficialCatalog || spec?.sourceLayer == .enterpriseMDM
        guard isOfficial else {
            // A service the person or the project added. No app is registered for it ahead of time,
            // so it needs the person's own client ID, unless the service registers the app itself.
            let typedClientID = config?.clientId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !typedClientID.isEmpty { return .ownClient(clientID: typedClientID) }
            if case .mcpAuthorization? = spec?.signIn { return .catalog }
            return .needsOwnClient
        }
        // A client ID typed for an official service in an older version is not used.
        if let spec, WebConnectorRegistryBridge.signInOffer(for: spec) == .commandLine { return .ownCommandLineTool }
        if case .delegatedCLI? = spec?.signIn { return .claudeCommandLine }
        return .catalog
    }

    private func signInThroughCatalog(
        connectorId: String,
        spec: ProviderSpec?
    ) async -> Result<ConnectorAuthOutcome, ConnectorError> {
        do {
            _ = try await access.connect(provider: connectorId)
            return .success(ConnectorAuthOutcome(
                connectorId: connectorId,
                summary: "Connected \(spec?.displayName ?? connectorId). The sign-in is saved in Keychain."
            ))
        } catch let failure as ConnectorAccessFailure {
            return .failure(Self.signInError(failure, spec: spec))
        } catch is CancellationError {
            return .failure(Self.signInError(ConnectorAccessFailure(.cancelled), spec: spec))
        } catch {
            return .failure(.authFailed(SecretRedactor.redact(error.localizedDescription)))
        }
    }

    /// Keeps the engine's code and message, except where the app knows a plainer reason.
    static func signInError(_ failure: ConnectorAccessFailure, spec: ProviderSpec?) -> ConnectorError {
        let name = spec?.displayName ?? "this service"
        switch (failure.code, spec?.signIn) {
        case ("registration_refused", .publicClient?), ("registration_refused", .brokeredClient?):
            // These services need an app registered ahead of time. This build carries none for them.
            return .signInFailed(
                code: "setup_unavailable",
                message: "Sign-in for \(name) is not set up in this build of Ferro Designer yet."
            )
        case ("not_offered", .accessKey?):
            return .signInFailed(code: failure.code, message: "\(name) has no browser sign-in. It uses access keys.")
        default:
            return .signInFailed(
                code: failure.code,
                message: failure.errorDescription ?? "Sign-in did not finish. Try again."
            )
        }
    }

    /// RFC 7636 PKCE through a loopback address, for a service a person added with their own client ID.
    private func authenticateWithOwnClient(
        connectorId: String,
        clientID customClientId: String,
        spec: ProviderSpec?,
        config: ConnectorOAuthConfig?,
        urlOpener: any URLOpening
    ) async -> Result<ConnectorAuthOutcome, ConnectorError> {
        let endpoints = resolveOAuthEndpoints(connectorId: connectorId, config: config)
        guard let authorizeURL = endpoints.authorizeURL,
              let tokenURL = endpoints.tokenURL,
              authorizeURL.scheme == "https",
              tokenURL.scheme == "https" else {
            return .failure(.missingClientConfiguration(connectorId))
        }

        let pkce: PKCEChallenge
        let stateNonce: String
        do {
            pkce = try PKCEHelper.generateChallenge()
            stateNonce = try Self.generateStateNonce()
        } catch {
            return .failure(.pkceFailed(error.localizedDescription))
        }

        let server = OAuthLoopbackServer()
        let port: UInt16
        do {
            port = try server.start()
        } catch {
            return .failure(.authFailed(error.localizedDescription))
        }
        let redirectURI = "http://127.0.0.1:\(port)/oauth/callback"

        guard var comps = URLComponents(url: authorizeURL, resolvingAgainstBaseURL: false) else {
            server.stop()
            return .failure(.authFailed("Invalid authorize URL."))
        }
        var items = comps.queryItems ?? []
        items.append(contentsOf: [
            URLQueryItem(name: "client_id", value: customClientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "state", value: stateNonce),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: pkce.method)
        ])
        if let scopes = endpoints.scopes, !scopes.isEmpty {
            items.append(URLQueryItem(name: "scope", value: scopes))
        }
        comps.queryItems = items

        guard let launchURL = comps.url else {
            server.stop()
            return .failure(.authFailed("Failed to construct OAuth authorization URL."))
        }

        let opened = await MainActor.run { urlOpener.open(launchURL) }
        guard opened else {
            server.stop()
            return .failure(.authFailed("Failed to open default web browser for sign-in."))
        }

        let callbackResult = await server.waitForCallback(expectedState: stateNonce, timeoutSeconds: 180)
        switch callbackResult {
        case .failure(let err):
            return .failure(.authFailed(err.errorDescription ?? "OAuth callback failed."))
        case .success(let callback):
            let tokenRes = await tokenExchanger.exchangeCode(
                tokenURL: tokenURL,
                clientId: customClientId,
                code: callback.code,
                redirectURI: redirectURI,
                codeVerifier: pkce.verifier
            )
            switch tokenRes {
            case .failure(let err):
                return .failure(err)
            case .success(let accessToken):
                // One item in the vault is the whole sign-in. No second copy is kept outside it.
                do {
                    try registry.save(
                        TokenOnlySignIn(
                            providerID: connectorId,
                            label: "default",
                            authSource: "oauth_pkce",
                            accessToken: accessToken,
                            clientID: customClientId,
                            issuer: spec?.issuer ?? "",
                            scope: endpoints.scopes,
                            tokenEndpoint: tokenURL
                        ),
                        replacingExisting: true
                    )
                } catch {
                    return .failure(Self.signInError(ConnectorAccessFailure(.couldNotSave), spec: spec))
                }
                return .success(ConnectorAuthOutcome(
                    connectorId: connectorId,
                    summary: "Connected \(connectorId) via browser OAuth PKCE (saved in Keychain).",
                    openedURL: launchURL
                ))
            }
        }
    }

    private func authenticateClaudeDesign(urlOpener: any URLOpening) async -> Result<ConnectorAuthOutcome, ConnectorError> {
        guard let claudeBin = processRunner.resolveExecutable("claude") else {
            let webURL = URL(string: "https://claude.ai/design")!
            _ = await MainActor.run { urlOpener.open(webURL) }
            return .success(ConnectorAuthOutcome(
                connectorId: "claude-design",
                summary: "Opened claude.ai/design in browser. Install Claude Code CLI for automatic sign-in sync.",
                openedURL: webURL
            ))
        }

        let res = await processRunner.run(
            executable: claudeBin,
            args: ["auth", "login", "--claudeai"],
            stdinData: nil,
            cwd: nil,
            timeoutSeconds: 180
        )

        // If the CLI printed an OAuth URL without auto-launching (e.g., non-TTY), open it in the browser.
        let combinedOutput = "\(res.stdout)\n\(res.stderr)"
        let openedURL = Self.extractClaudeAuthURL(from: combinedOutput)
        if let url = openedURL, res.exitCode != 0 {
            _ = await MainActor.run { urlOpener.open(url) }
        }

        guard res.exitCode == 0 else {
            if res.timedOut {
                return .failure(.authFailed("Timed out waiting for Claude browser sign-in."))
            }
            let detail = SecretRedactor.redact(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
            return .failure(.authFailed(detail.isEmpty ? "Claude sign-in exited with code \(res.exitCode)." : detail))
        }

        let auth = await checkClaudeAuthStatus()
        if let auth, auth.loggedIn {
            let identity = auth.email ?? auth.orgName ?? auth.authMethod ?? "claude.ai"
            return .success(ConnectorAuthOutcome(
                connectorId: "claude-design",
                summary: "Signed in to Claude (\(identity)).",
                openedURL: openedURL
            ))
        }
        return .success(ConnectorAuthOutcome(
            connectorId: "claude-design",
            summary: "Completed Claude browser sign-in.",
            openedURL: openedURL
        ))
    }

    public func checkClaudeAuthStatus() async -> ClaudeAuthStatus? {
        guard let claudeBin = processRunner.resolveExecutable("claude") else {
            return nil
        }
        let res = await processRunner.run(
            executable: claudeBin,
            args: ["auth", "status"],
            stdinData: nil,
            cwd: nil,
            timeoutSeconds: 5
        )
        guard res.exitCode == 0,
              let data = res.stdout.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let loggedIn = (json["loggedIn"] as? Bool) ?? false
        return ClaudeAuthStatus(
            loggedIn: loggedIn,
            email: json["email"] as? String,
            orgName: json["orgName"] as? String,
            planTier: json["planTier"] as? String,
            authMethod: json["authMethod"] as? String
        )
    }

    private func resolveOAuthEndpoints(
        connectorId: String,
        config: ConnectorOAuthConfig?
    ) -> (authorizeURL: URL?, tokenURL: URL?, scopes: String?) {
        let authStr = config?.authorizeURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokenStr = config?.tokenURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        let scopeStr = config?.scopes?.trimmingCharacters(in: .whitespacesAndNewlines)
        let defaults = registry.defaultOAuthEndpoints(for: connectorId)

        let resolvedAuth = (authStr?.isEmpty == false) ? authStr : defaults.authorizeURL
        let resolvedToken = (tokenStr?.isEmpty == false) ? tokenStr : defaults.tokenURL
        let resolvedScopes = (scopeStr?.isEmpty == false) ? scopeStr : defaults.scopes

        return (
            resolvedAuth.flatMap(URL.init(string:)),
            resolvedToken.flatMap(URL.init(string:)),
            resolvedScopes
        )
    }

    private static func generateStateNonce() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            throw PKCEError.rngFailed(status)
        }
        return PKCEHelper.base64URLEncode(Data(bytes))
    }

    static func extractClaudeAuthURL(from text: String) -> URL? {
        let pattern = #"https://(?:claude\.ai|console\.anthropic\.com)/[^\s"'<>]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
              let range = Range(match.range, in: text) else {
            return nil
        }
        return URL(string: String(text[range]))
    }

    public func disconnect(connectorId: String, secretStore: any SecretStoring) {
        secretStore.delete(account: "connector.\(connectorId)")
    }

    public func signOut(account handleID: String) async -> ConnectorSignOut {
        var outcome = DisconnectOutcome.removedOnThisMacOnly
        if let handle = try? AccountHandleID(value: handleID), let answer = try? await access.disconnect(account: handle) {
            outcome = answer
        }
        // Whatever the sign-in engine answered, this Mac forgets the sign-in.
        if registry.loadAccounts().contains(where: { $0.accountHandleID == handleID }) {
            do {
                try registry.disconnectAccount(handleID: handleID)
                outcome = .removedOnThisMacOnly
            } catch {
                outcome = .accountRecordNotRemoved
            }
        }
        return ConnectorSignOut(account: handleID, outcome: outcome)
    }

    public func importLocalBundle(from url: URL, mode: InheritanceMode) throws -> DesignSystemModel {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw ConnectorError.importFailed("File or folder does not exist: \(url.lastPathComponent)")
        }

        if isDir.boolValue {
            var model = try DesignSystemModel.loadBundle(from: url)
            model.origin = DesignSystemOrigin(
                connector: "local-import",
                sourceId: url.lastPathComponent,
                sourceName: model.name,
                syncedAt: ISO8601DateFormatter().string(from: Date()),
                inheritanceMode: mode
            )
            return model
        }

        let data = try Data(contentsOf: url)
        if let decoded = try? JSONDecoder().decode(DesignSystemModel.self, from: data) {
            var model = decoded
            model.origin = DesignSystemOrigin(
                connector: "local-import",
                sourceId: url.lastPathComponent,
                sourceName: model.name,
                syncedAt: ISO8601DateFormatter().string(from: Date()),
                inheritanceMode: mode
            )
            return model
        }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ConnectorError.importFailed("Expected a .ferro-ds bundle, design-system.json, or DTCG tokens JSON file.")
        }

        var tokens: [DesignToken] = []
        for tier in TokenTier.allCases {
            guard let group = root[tier.rawValue] as? [String: Any] else { continue }
            for (name, rawEntry) in group.sorted(by: { $0.key < $1.key }) {
                guard let dict = rawEntry as? [String: Any],
                      let val = dict["$value"] as? String else { continue }
                let type = (dict["$type"] as? String) ?? "color"
                tokens.append(DesignToken(tier: tier, name: name, dtcgType: type, value: val))
            }
        }
        guard !tokens.isEmpty else {
            throw ConnectorError.importFailed("No DTCG $value tokens found in \(url.lastPathComponent).")
        }

        let baseName = url.deletingPathExtension().lastPathComponent
        let slug = PathValidator.slugify(baseName.isEmpty ? "imported-system" : baseName)
        var model = DesignSystemModel.blank(id: slug.isEmpty ? "imported-system" : slug, name: baseName)
        model.tokens = tokens
        model.origin = DesignSystemOrigin(
            connector: "local-import",
            sourceId: url.lastPathComponent,
            sourceName: baseName,
            syncedAt: ISO8601DateFormatter().string(from: Date()),
            inheritanceMode: mode
        )
        return model
    }
}
