import Foundation
import Security

// MARK: - Live Connectors (Keychain / MCP / Claude Auth Probing, Browser PKCE S256 & Local Bundle Import)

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

    public var errorDescription: String? {
        switch self {
        case .policyDenied(let msg): return msg
        case .pkceFailed(let msg): return msg
        case .missingClientConfiguration(let id): return "Configure OAuth Client ID and endpoints for \(id) to launch browser PKCE."
        case .authFailed(let msg): return msg
        case .importFailed(let msg): return msg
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
    func disconnect(connectorId: String, secretStore: any SecretStoring)
    func portalURL(for connectorId: String) -> URL?
    func importLocalBundle(from url: URL, mode: InheritanceMode) throws -> DesignSystemModel
}

public struct LiveConnectorService: ConnectorServing, Sendable {
    public let processRunner: any ProcessRunning
    public let tokenExchanger: any OAuthTokenExchanging

    public init(
        processRunner: any ProcessRunning = LiveProcessRunner(),
        tokenExchanger: any OAuthTokenExchanging = LiveOAuthTokenExchanger()
    ) {
        self.processRunner = processRunner
        self.tokenExchanger = tokenExchanger
    }

    public func portalURL(for connectorId: String) -> URL? {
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
        let mcpSet = Set(configuredMcpServers.map { $0.lowercased() })
        let specs: [(id: String, name: String, auth: String, summary: String, mcpMatch: String)] = [
            ("claude-design", "Claude Design", "Browser OAuth / Local Import", "Import .ferro-ds or DTCG token systems (fork or linked base)", "claude"),
            ("figma", "Figma", "OAuth 2.0 PKCE / Local MCP", "Variables, styles, frames & components", "figma"),
            ("mobbin", "Mobbin", "OAuth 2.0 PKCE / Local MCP", "Saved flows, screens & real-app references", "mobbin")
        ]

        return specs.map { spec in
            let hasKeychain = secretStore.hasSecret(account: "connector.\(spec.id)")
            let hasMcp = mcpSet.contains(where: { $0.contains(spec.mcpMatch) })
            let status: String
            let connected: Bool
            let mcpSource: String?

            if hasKeychain {
                status = "Connected · Keychain"
                connected = true
                mcpSource = nil
            } else if spec.id == "claude-design", let auth = claudeAuth, auth.loggedIn {
                let label = auth.email?.isEmpty == false ? auth.email! : (auth.authMethod ?? "claude.ai")
                status = "Connected · \(label)"
                connected = true
                mcpSource = nil
            } else if hasMcp {
                status = "Connected · MCP"
                connected = true
                mcpSource = configuredMcpServers.first(where: { $0.lowercased().contains(spec.mcpMatch) })
            } else {
                status = "Not connected"
                connected = false
                mcpSource = nil
            }

            return ConnectorRecord(
                id: spec.id,
                name: spec.name,
                authLabel: spec.auth,
                status: status,
                isConnected: connected,
                resourcesSummary: spec.summary,
                mcpSource: mcpSource
            )
        }
    }

    public func beginPKCEAuth(connectorId: String, policy: ProcessPolicy) -> Result<PKCEChallenge, ConnectorError> {
        guard !policy.readOnlyDefault && policy.allowConnectorNetwork else {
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
        guard !policy.readOnlyDefault && policy.allowConnectorNetwork else {
            return .failure(.policyDenied("Enable Connector Network in Settings → CLI / MCP & Audit to start browser sign-in."))
        }

        let customClientId = config?.clientId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        // Claude Design uses Claude CLI browser OAuth (claude.ai) when no custom OAuth Client ID is supplied.
        if connectorId == "claude-design" && customClientId.isEmpty {
            return await authenticateClaudeDesign(urlOpener: urlOpener)
        }

        // Standard RFC 7636 PKCE loopback + browser flow for Figma, Mobbin, or custom OAuth configs.
        let endpoints = resolveOAuthEndpoints(connectorId: connectorId, config: config)
        guard !customClientId.isEmpty,
              let authorizeURL = endpoints.authorizeURL,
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
                _ = secretStore.save(account: "connector.\(connectorId)", secret: accessToken)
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

        switch connectorId {
        case "figma":
            return (
                URL(string: (authStr?.isEmpty == false) ? authStr! : "https://www.figma.com/oauth"),
                URL(string: (tokenStr?.isEmpty == false) ? tokenStr! : "https://api.figma.com/v1/oauth/token"),
                (scopeStr?.isEmpty == false) ? scopeStr : "file_content:read"
            )
        default:
            return (
                (authStr?.isEmpty == false) ? URL(string: authStr!) : nil,
                (tokenStr?.isEmpty == false) ? URL(string: tokenStr!) : nil,
                (scopeStr?.isEmpty == false) ? scopeStr : nil
            )
        }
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
