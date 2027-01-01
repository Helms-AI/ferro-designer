import Foundation
import FerroWebConnectorsKit
import FerroWebConnectorsOAuth

// MARK: - Bridge to the Helms-AI/ferro-web connector registry

public enum WebConnectorRegistryError: Error, LocalizedError, Equatable, Sendable {
    case invalidServiceID(String)
    case secretRejected(String)
    case invalidURL(String)

    public var errorDescription: String? {
        switch self {
        case .invalidServiceID(let msg): return msg
        case .secretRejected(let msg): return msg
        case .invalidURL(let msg): return msg
        }
    }
}

public struct WebConnectorRegistryBridge: Sendable {
    public let configDirectory: URL
    public let mdmPolicyURL: URL?
    public let projectRootURL: URL?
    public let vault: any SecretVault
    /// Where this build gets its registered OAuth apps. Nil when the build names none.
    public let registeredAppSettings: RegisteredAppSettings?
    public let discoveryClient: FerroWebConnectorsOAuth.OAuthDiscoveryClient

    public init(
        configDirectory: URL = FerroWebConnectorsInfo.defaultConfigDirectory(),
        mdmPolicyURL: URL? = URL(fileURLWithPath: "/Library/Managed Preferences/ai.ferro.web.connectors.json"),
        projectRootURL: URL? = nil,
        vault: any SecretVault = SecretStorage.process.vault,
        registeredApps: RegisteredAppSettings? = .process,
        discoveryClient: FerroWebConnectorsOAuth.OAuthDiscoveryClient = FerroWebConnectorsOAuth.OAuthDiscoveryClient()
    ) {
        self.configDirectory = configDirectory
        self.mdmPolicyURL = mdmPolicyURL
        self.projectRootURL = projectRootURL
        self.vault = vault
        registeredAppSettings = registeredApps
        self.discoveryClient = discoveryClient
    }

    public var metadataStore: ConnectorMetadataStore {
        ConnectorMetadataStore(configDirectory: configDirectory)
    }

    public var customDirectoryURL: URL {
        configDirectory.appendingPathComponent("custom.d", isDirectory: true)
    }

    /// The official catalog that ferro-web ships. Each entry says how its service signs in.
    /// It is compiled into the library, so a standalone signed `.app` needs no catalog file.
    public static let officialCatalog: [ProviderSpec] = (try? EmbeddedProviderCatalog.providers()) ?? []

    public func loadProviderSpecs() -> [ProviderSpec] {
        let mdm = loadLayer(url: mdmPolicyURL, layer: .enterpriseMDM)
        let custom = loadCustomDirectorySpecs()
        let project = projectRootURL.map { loadLayer(url: $0.appendingPathComponent(".ferro/connectors.json"), layer: .projectOverride) } ?? []
        return FourLayerRegistry.mergeLayers(
            mdm: mdm,
            official: Self.officialCatalog,
            userCustom: custom,
            project: project
        )
    }

    public func loadAccounts() -> [AccountRecord] {
        metadataStore.loadAccounts()
    }

    public func providerSpec(for id: String) -> ProviderSpec? {
        loadProviderSpecs().first { $0.id == id }
    }

    public func portalURL(for connectorId: String) -> URL? {
        guard let spec = providerSpec(for: connectorId) else { return nil }
        let raw = spec.portalURL.isEmpty ? spec.issuer : spec.portalURL
        guard !raw.isEmpty else { return nil }
        return URL(string: raw)
    }

    public func defaultOAuthEndpoints(for connectorId: String) -> (authorizeURL: String?, tokenURL: String?, scopes: String?) {
        guard let spec = providerSpec(for: connectorId) else {
            return (nil, nil, nil)
        }
        let auth = spec.authorizeURL.isEmpty ? nil : spec.authorizeURL
        let token = spec.tokenURL.isEmpty ? nil : spec.tokenURL
        let scopes = spec.scopes.isEmpty ? nil : spec.scopes.joined(separator: " ")
        return (auth, token, scopes)
    }

    public func buildConnectorRecords(
        secretStore: any SecretStoring,
        configuredMcpServers: [String],
        claudeAuth: ClaudeAuthStatus?
    ) -> [ConnectorRecord] {
        let specs = loadProviderSpecs()
        let allAccounts = loadAccounts()
        let mcpSet = Set(configuredMcpServers.map { $0.lowercased() })

        return specs.map { spec in
            let providerAccounts = allAccounts.filter { $0.providerID == spec.id }
            let accountSummaries = providerAccounts.map { acct in
                ConnectorAccountSummary(
                    accountHandleID: acct.accountHandleID,
                    providerID: acct.providerID,
                    label: acct.label,
                    isDefault: acct.isDefault,
                    status: acct.status.displayName,
                    authSource: acct.authSource
                )
            }
            let defaultAccount = providerAccounts.first(where: \.isDefault) ?? providerAccounts.first
            let hasVaultSecret = defaultAccount.flatMap { try? AccountHandleID(value: $0.accountHandleID) }
                .map { vault.hasSecret(accountHandle: $0) } ?? false
            let hasLegacyKeychain = secretStore.hasSecret(account: "connector.\(spec.id)")
            let matchedMCP = spec.mcpMatchHints.first { hint in
                mcpSet.contains(where: { $0.contains(hint.lowercased()) })
            }.flatMap { hint in
                configuredMcpServers.first(where: { $0.lowercased().contains(hint.lowercased()) })
            }

            // `status` and `connected` are what the row shows. `state` is what Ferro Designer itself can do:
            // a token an older version left behind, or an MCP server of an assistant tool, lets it act as nobody.
            let status: String
            let connected: Bool
            let state: ConnectorState
            // The account the screen names beside "Connected". An account nobody named adds nothing.
            var signedInAs: String?
            let offer = Self.signInOffer(for: spec)
            if spec.blockedByPolicy {
                status = "Policy Locked"
                connected = false
                state = .locked
            } else if offer == .commandLine {
                // Nothing saved here decides this row. The store fills in what the command line tool says.
                status = "Not connected"
                connected = false
                state = .notConnected
            } else if let acct = defaultAccount, acct.status == .needsReauth {
                // The service turned the saved sign-in down. Its item is still in the vault, but it no longer works.
                status = acct.status.displayName
                connected = false
                state = .needsSignIn
            } else if let acct = defaultAccount, (acct.status == .connected || hasVaultSecret) {
                status = (acct.label == "default") ? "Connected · Keychain" : "Connected · \(acct.label)"
                connected = true
                state = .connected
                signedInAs = acct.label == "default" ? nil : acct.label
            } else if hasLegacyKeychain {
                status = "Connected · Keychain"
                connected = true
                state = .notConnected
            } else if spec.id == "claude-design", let auth = claudeAuth, auth.loggedIn {
                let label = (auth.email?.isEmpty == false) ? auth.email! : (auth.authMethod ?? "claude.ai")
                status = "Connected · \(label)"
                connected = true
                state = .connected
                signedInAs = label
            } else if matchedMCP != nil {
                status = "Connected · MCP"
                connected = true
                state = .notConnected
            } else if let acct = defaultAccount {
                status = acct.status.displayName
                connected = false
                state = .notConnected
            } else {
                status = "Not connected"
                connected = false
                state = .notConnected
            }

            let layerSlug: String = {
                switch spec.sourceLayer {
                case .enterpriseMDM: return "enterprise_mdm"
                case .userCustom: return "user_custom"
                case .projectOverride: return "project_override"
                default: return "official"
                }
            }()

            let summary = Self.resourceSummary(for: spec)
            let authLabel = spec.id == "claude-design" ? "Browser OAuth / Local Import" : spec.authKind.displayName

            return ConnectorRecord(
                id: spec.id,
                name: spec.displayName,
                authLabel: authLabel,
                status: status,
                isConnected: connected,
                resourcesSummary: summary,
                mcpSource: matchedMCP,
                category: spec.category,
                categoryDisplayName: spec.categoryDisplayName,
                portalURL: spec.portalURL.isEmpty ? nil : spec.portalURL,
                issuerURL: spec.issuer.isEmpty ? nil : spec.issuer,
                authorizeURL: spec.authorizeURL.isEmpty ? nil : spec.authorizeURL,
                tokenURL: spec.tokenURL.isEmpty ? nil : spec.tokenURL,
                sourceLayer: layerSlug,
                blockedByPolicy: spec.blockedByPolicy,
                accounts: accountSummaries,
                defaultAccountLabel: defaultAccount?.label,
                state: state,
                signIn: offer,
                signedInAs: signedInAs
            )
        }
    }

    /// The built-in GitHub service. Ferro Designer reaches GitHub only through the `gh` command
    /// line tool, so this service follows that tool's sign-in and has no sign-in of its own.
    static let gitHubServiceID = "github"

    /// How a person signs in to the service of `spec`.
    static func signInOffer(for spec: ProviderSpec) -> ConnectorSignInOffer {
        // A project's or a person's own entry with the same ID keeps the sign-in it names.
        let isBuiltIn = spec.sourceLayer == .signedOfficialCatalog || spec.sourceLayer == .enterpriseMDM
        if isBuiltIn, spec.id == gitHubServiceID { return .commandLine }
        switch spec.signIn {
        case .accessKey?:
            return .accessKey
        case .notOffered?:
            return .notOffered
        case nil:
            // A service a person added signs in through the browser, with their own client ID.
            // A built-in entry that names no way to sign in offers none.
            let added = spec.sourceLayer == .userCustom || spec.sourceLayer == .projectOverride
            return added ? .oneClick : .notOffered
        default:
            return .oneClick
        }
    }

    @discardableResult
    public func addCustomService(
        id rawID: String,
        displayName rawName: String,
        issuerURL rawIssuer: String,
        authorizeURL rawAuthURL: String = "",
        tokenURL rawTokenURL: String = "",
        scopes: [String] = [],
        accountLabel: String? = nil
    ) throws -> ProviderSpec {
        let trimmedID = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = PathValidator.slugify(trimmedID)
        guard !slug.isEmpty else {
            throw WebConnectorRegistryError.invalidServiceID("Service ID must contain letters or digits.")
        }
        // An added entry replaces a built-in one with the same ID, and with it how that service signs in.
        guard !Self.officialCatalog.contains(where: { $0.id == slug }) else {
            throw WebConnectorRegistryError.invalidServiceID("\(slug) is a built-in service. Choose another ID.")
        }
        let cleanName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = cleanName.isEmpty ? slug : cleanName
        let cleanIssuer = rawIssuer.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAuth = rawAuthURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanToken = rawTokenURL.trimmingCharacters(in: .whitespacesAndNewlines)

        // Reject raw secrets across all metadata fields
        let fields = [slug, finalName, cleanIssuer, cleanAuth, cleanToken, accountLabel ?? ""] + scopes
        if fields.contains(where: { FerroWebConnectorsKit.SecretRedactor.looksLikeSecret($0) }) {
            throw WebConnectorRegistryError.secretRejected("Secrets and tokens cannot be stored in connector definitions.")
        }
        if !cleanIssuer.isEmpty {
            _ = try OAuthDiscovery.validateURL(cleanIssuer, allowLoopbackHTTP: true)
        }
        if !cleanAuth.isEmpty {
            _ = try OAuthDiscovery.validateURL(cleanAuth, allowLoopbackHTTP: true)
        }
        if !cleanToken.isEmpty {
            _ = try OAuthDiscovery.validateURL(cleanToken, allowLoopbackHTTP: true)
        }

        let spec = ProviderSpec(
            id: slug,
            displayName: finalName,
            category: "custom",
            authKind: .oauthPKCEOrMCP,
            portalURL: cleanIssuer,
            issuer: cleanIssuer,
            authorizeURL: cleanAuth,
            tokenURL: cleanToken,
            scopes: scopes.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty },
            mcpMatchHints: [slug],
            sourceLayer: .userCustom
        )

        let fm = FileManager.default
        try fm.createDirectory(at: configDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: configDirectory.path)
        try fm.createDirectory(at: customDirectoryURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: customDirectoryURL.path)

        let targetURL = try PathValidator.ensureContained(
            child: customDirectoryURL.appendingPathComponent("\(slug).json"),
            within: customDirectoryURL
        )
        let doc = CatalogDocument(providers: [spec])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(doc)
        try data.write(to: targetURL, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: targetURL.path)

        _ = try? metadataStore.emitEvent(kind: "custom_service_added", providerID: slug, accountHandleID: "", detail: "Added custom service \(finalName)")
        try? metadataStore.appendAudit(category: "connector", detail: "Added custom service \(slug)")

        if let label = accountLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty {
            let record = try metadataStore.addAccount(providerID: slug, label: label, authSource: "custom_config", makeDefault: true)
            try? metadataStore.updateStatus(handleID: record.accountHandleID, status: .needsReauth)
        }
        return spec
    }

    @discardableResult
    public func removeCustomService(id rawID: String) throws -> Bool {
        let slug = PathValidator.slugify(rawID)
        guard !slug.isEmpty else { return false }
        let targetURL = try PathValidator.ensureContained(
            child: customDirectoryURL.appendingPathComponent("\(slug).json"),
            within: customDirectoryURL
        )
        let fm = FileManager.default
        guard fm.fileExists(atPath: targetURL.path) else { return false }
        try fm.removeItem(at: targetURL)
        for account in loadAccounts() where account.providerID == slug {
            if let handle = try? AccountHandleID(value: account.accountHandleID) {
                vault.deleteSecret(accountHandle: handle)
            }
            try? metadataStore.removeAccount(handleID: account.accountHandleID)
        }
        _ = try? metadataStore.emitEvent(kind: "custom_service_removed", providerID: slug, accountHandleID: "", detail: "Removed custom service \(slug)")
        try? metadataStore.appendAudit(category: "connector", detail: "Removed custom service \(slug)")
        return true
    }

    @discardableResult
    public func linkAccount(
        providerID: String,
        label: String,
        authSource: String,
        makeDefault: Bool = true
    ) throws -> AccountRecord {
        let record = try metadataStore.addAccount(
            providerID: providerID,
            label: label,
            authSource: authSource,
            makeDefault: makeDefault
        )
        _ = try? metadataStore.emitEvent(
            kind: "account_connected",
            providerID: providerID,
            accountHandleID: record.accountHandleID,
            detail: "Connected \(label) via \(authSource)"
        )
        return record
    }

    public func setDefaultAccount(handleID: String) throws {
        try metadataStore.setDefaultAccount(handleID: handleID)
        _ = try? metadataStore.emitEvent(kind: "default_account_changed", providerID: "", accountHandleID: handleID, detail: "Updated default account")
    }

    public func disconnectAccount(handleID: String) throws {
        if let handle = try? AccountHandleID(value: handleID) {
            vault.deleteSecret(accountHandle: handle)
        }
        try metadataStore.removeAccount(handleID: handleID)
        _ = try? metadataStore.emitEvent(kind: "account_disconnected", providerID: "", accountHandleID: handleID, detail: "Disconnected account")
    }

    public func discoverOAuth(resourceOrIssuerURL: String) async throws -> OAuthDiscoverySummary {
        let meta = try await discoveryClient.discoverAuthServer(fromResourceOrIssuer: resourceOrIssuerURL)
        return OAuthDiscoverySummary(
            issuer: meta.issuer,
            authorizeURL: meta.authorizationEndpoint.absoluteString,
            tokenURL: meta.tokenEndpoint.absoluteString,
            registrationURL: meta.registrationEndpoint?.absoluteString,
            deviceAuthorizeURL: meta.deviceAuthorizationEndpoint?.absoluteString,
            supportsPKCES256: meta.codeChallengeMethodsSupported.contains("S256")
        )
    }

    public func makeWatcher() -> ConnectorFileWatcher {
        ConnectorFileWatcher(directory: configDirectory)
    }

    private func loadLayer(url: URL?, layer: RegistryLayer) -> [ProviderSpec] {
        guard let url, FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let doc = try? JSONDecoder().decode(CatalogDocument.self, from: data) else {
            return []
        }
        return doc.providers.map { spec in
            var copy = spec
            copy.sourceLayer = layer
            return copy
        }
    }

    private func loadCustomDirectorySpecs() -> [ProviderSpec] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: customDirectoryURL.path),
              let entries = try? fm.contentsOfDirectory(at: customDirectoryURL, includingPropertiesForKeys: nil) else {
            return []
        }
        var result: [ProviderSpec] = []
        for file in entries.filter({ $0.pathExtension.lowercased() == "json" }).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            result.append(contentsOf: loadLayer(url: file, layer: .userCustom))
        }
        return result
    }

    private static func resourceSummary(for spec: ProviderSpec) -> String {
        switch spec.id {
        case "claude-design": return "Import .ferro-ds or DTCG token systems (fork or linked base)"
        case "figma": return "Variables, styles, frames & components"
        case "mobbin": return "Saved flows, screens & real-app references"
        case "github": return "Repositories, issues & pull requests"
        case "linear": return "Issues, cycles & design handoff tickets"
        case "jira": return "Project issues & sprint tracking"
        case "notion": return "Specs, design docs & knowledge pages"
        case "canva": return "Brand templates & visual assets"
        case "google-drive": return "Design archives & shared bundles"
        case "dropbox": return "Synced folders & bundle backups"
        case "onedrive": return "App-folder design bundles"
        case "s3": return "S3 / R2 / MinIO object storage"
        default:
            return spec.issuer.isEmpty ? "Custom OAuth / MCP service" : spec.issuer
        }
    }
}
