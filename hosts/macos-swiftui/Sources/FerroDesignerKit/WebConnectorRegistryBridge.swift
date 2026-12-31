import Foundation
import FerroWebConnectorsKit
import FerroWebConnectorsOAuth

// MARK: - Bridge to Helms-AI/ferro-web@v0.1.0 Multi-App Connector Registry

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
    public let discoveryClient: FerroWebConnectorsOAuth.OAuthDiscoveryClient

    public init(
        configDirectory: URL = FerroWebConnectorsInfo.defaultConfigDirectory(),
        mdmPolicyURL: URL? = URL(fileURLWithPath: "/Library/Managed Preferences/ai.ferro.web.connectors.json"),
        projectRootURL: URL? = nil,
        vault: any SecretVault = KeychainSecretVault(),
        discoveryClient: FerroWebConnectorsOAuth.OAuthDiscoveryClient = FerroWebConnectorsOAuth.OAuthDiscoveryClient()
    ) {
        self.configDirectory = configDirectory
        self.mdmPolicyURL = mdmPolicyURL
        self.projectRootURL = projectRootURL
        self.vault = vault
        self.discoveryClient = discoveryClient
    }

    public var metadataStore: ConnectorMetadataStore {
        ConnectorMetadataStore(configDirectory: configDirectory)
    }

    public var customDirectoryURL: URL {
        configDirectory.appendingPathComponent("custom.d", isDirectory: true)
    }

    /// Official 12-provider baseline from `Helms-AI/ferro-web@v0.1.0` `catalog/providers.json`.
    /// Embedded so standalone signed `.app` bundles work without requiring a local repo checkout.
    public static let officialCatalogBaseline: [ProviderSpec] = [
        ProviderSpec(
            id: "mobbin",
            displayName: "Mobbin",
            category: "design_reference",
            authKind: .oauthPKCEOrMCP,
            portalURL: "https://mobbin.com",
            issuer: "https://mobbin.com",
            scopes: ["read:screens", "read:flows", "read:collections"],
            mcpMatchHints: ["mobbin"],
            sourceLayer: .signedOfficialCatalog
        ),
        ProviderSpec(
            id: "figma",
            displayName: "Figma",
            category: "design_system",
            authKind: .oauthPKCEOrMCP,
            portalURL: "https://www.figma.com",
            issuer: "https://www.figma.com",
            authorizeURL: "https://www.figma.com/oauth",
            tokenURL: "https://api.figma.com/v1/oauth/token",
            scopes: ["file_content:read", "file_variables:read"],
            mcpMatchHints: ["figma"],
            sourceLayer: .signedOfficialCatalog
        ),
        ProviderSpec(
            id: "claude-design",
            displayName: "Claude Design",
            category: "design_system",
            authKind: .oauthPKCEOrMCP,
            portalURL: "https://claude.ai/design",
            issuer: "https://claude.ai",
            scopes: ["design:read"],
            mcpMatchHints: ["claude", "anthropic"],
            sourceLayer: .signedOfficialCatalog
        ),
        ProviderSpec(
            id: "github",
            displayName: "GitHub",
            category: "code_hosting",
            authKind: .oauthPKCEOrDevice,
            portalURL: "https://github.com",
            issuer: "https://github.com",
            authorizeURL: "https://github.com/login/oauth/authorize",
            tokenURL: "https://github.com/login/oauth/access_token",
            deviceAuthorizeURL: "https://github.com/login/device/code",
            scopes: ["read:user", "repo"],
            mcpMatchHints: ["github"],
            supportsDeviceFlow: true,
            supportsWorkloadIdentity: true,
            sourceLayer: .signedOfficialCatalog
        ),
        ProviderSpec(
            id: "linear",
            displayName: "Linear",
            category: "issue_tracking",
            authKind: .oauthPKCEOrMCP,
            portalURL: "https://linear.app",
            issuer: "https://linear.app",
            authorizeURL: "https://linear.app/oauth/authorize",
            tokenURL: "https://api.linear.app/oauth/token",
            scopes: ["read"],
            mcpMatchHints: ["linear"],
            sourceLayer: .signedOfficialCatalog
        ),
        ProviderSpec(
            id: "jira",
            displayName: "Jira",
            category: "issue_tracking",
            authKind: .oauthPKCEOrMCP,
            portalURL: "https://www.atlassian.com/software/jira",
            issuer: "https://auth.atlassian.com",
            authorizeURL: "https://auth.atlassian.com/authorize",
            tokenURL: "https://auth.atlassian.com/oauth/token",
            scopes: ["read:jira-work", "offline_access"],
            mcpMatchHints: ["jira", "atlassian"],
            sourceLayer: .signedOfficialCatalog
        ),
        ProviderSpec(
            id: "notion",
            displayName: "Notion",
            category: "knowledge_base",
            authKind: .oauthPKCEOrMCP,
            portalURL: "https://www.notion.so",
            issuer: "https://api.notion.com",
            authorizeURL: "https://api.notion.com/v1/oauth/authorize",
            tokenURL: "https://api.notion.com/v1/oauth/token",
            scopes: ["read"],
            mcpMatchHints: ["notion"],
            sourceLayer: .signedOfficialCatalog
        ),
        ProviderSpec(
            id: "canva",
            displayName: "Canva",
            category: "design_system",
            authKind: .oauthPKCE,
            portalURL: "https://www.canva.com",
            issuer: "https://www.canva.com",
            authorizeURL: "https://www.canva.com/api/oauth/authorize",
            tokenURL: "https://api.canva.com/rest/v1/oauth/token",
            scopes: ["design:meta:read", "asset:read"],
            mcpMatchHints: ["canva"],
            sourceLayer: .signedOfficialCatalog
        ),
        ProviderSpec(
            id: "google-drive",
            displayName: "Google Drive",
            category: "cloud_storage",
            authKind: .oauthPKCE,
            portalURL: "https://drive.google.com",
            issuer: "https://accounts.google.com",
            authorizeURL: "https://accounts.google.com/o/oauth2/v2/auth",
            tokenURL: "https://oauth2.googleapis.com/token",
            scopes: ["https://www.googleapis.com/auth/drive.file"],
            mcpMatchHints: ["gdrive", "google-drive"],
            supportsDeviceFlow: true,
            supportsWorkloadIdentity: true,
            sourceLayer: .signedOfficialCatalog
        ),
        ProviderSpec(
            id: "dropbox",
            displayName: "Dropbox",
            category: "cloud_storage",
            authKind: .oauthPKCE,
            portalURL: "https://www.dropbox.com",
            issuer: "https://www.dropbox.com",
            authorizeURL: "https://www.dropbox.com/oauth2/authorize",
            tokenURL: "https://api.dropboxapi.com/oauth2/token",
            scopes: ["files.metadata.read", "files.content.read", "files.content.write"],
            mcpMatchHints: ["dropbox"],
            sourceLayer: .signedOfficialCatalog
        ),
        ProviderSpec(
            id: "onedrive",
            displayName: "OneDrive",
            category: "cloud_storage",
            authKind: .oauthPKCE,
            portalURL: "https://onedrive.live.com",
            issuer: "https://login.microsoftonline.com/common/v2.0",
            authorizeURL: "https://login.microsoftonline.com/common/oauth2/v2.0/authorize",
            tokenURL: "https://login.microsoftonline.com/common/oauth2/v2.0/token",
            scopes: ["Files.ReadWrite.AppFolder", "offline_access"],
            mcpMatchHints: ["onedrive", "microsoft"],
            supportsDeviceFlow: true,
            supportsWorkloadIdentity: true,
            sourceLayer: .signedOfficialCatalog
        ),
        ProviderSpec(
            id: "s3",
            displayName: "S3-Compatible",
            category: "cloud_storage",
            authKind: .workloadOrKey,
            portalURL: "https://aws.amazon.com/s3/",
            scopes: ["s3:GetObject", "s3:PutObject"],
            mcpMatchHints: ["s3", "r2", "minio"],
            supportsWorkloadIdentity: true,
            sourceLayer: .signedOfficialCatalog
        ),
    ]

    public func loadProviderSpecs() -> [ProviderSpec] {
        let mdm = loadLayer(url: mdmPolicyURL, layer: .enterpriseMDM)
        let custom = loadCustomDirectorySpecs()
        let project = projectRootURL.map { loadLayer(url: $0.appendingPathComponent(".ferro/connectors.json"), layer: .projectOverride) } ?? []
        return FourLayerRegistry.mergeLayers(
            mdm: mdm,
            official: Self.officialCatalogBaseline,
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

            let status: String
            let connected: Bool
            if spec.blockedByPolicy {
                status = "Policy Locked"
                connected = false
            } else if let acct = defaultAccount, (acct.status == .connected || hasVaultSecret) {
                status = (acct.label == "default") ? "Connected · Keychain" : "Connected · \(acct.label)"
                connected = true
            } else if hasLegacyKeychain {
                status = "Connected · Keychain"
                connected = true
            } else if spec.id == "claude-design", let auth = claudeAuth, auth.loggedIn {
                let label = (auth.email?.isEmpty == false) ? auth.email! : (auth.authMethod ?? "claude.ai")
                status = "Connected · \(label)"
                connected = true
            } else if matchedMCP != nil {
                status = "Connected · MCP"
                connected = true
            } else if let acct = defaultAccount {
                status = acct.status.displayName
                connected = false
            } else {
                status = "Not connected"
                connected = false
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
                defaultAccountLabel: defaultAccount?.label
            )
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

    public func storeAccessToken(for handleID: String, accessToken: String) -> Bool {
        guard let handle = try? AccountHandleID(value: handleID) else { return false }
        let buffer = ZeroizingBuffer(utf8String: accessToken)
        return vault.storeSecret(accountHandle: handle, secret: buffer)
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
