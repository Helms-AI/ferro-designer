import Foundation

// MARK: - Live Connectors (Keychain / MCP Probing, PKCE S256 & Local Bundle Import)

public enum ConnectorError: Error, LocalizedError, Equatable, Sendable {
    case policyDenied(String)
    case pkceFailed(String)
    case importFailed(String)

    public var errorDescription: String? {
        switch self {
        case .policyDenied(let msg): return msg
        case .pkceFailed(let msg): return msg
        case .importFailed(let msg): return msg
        }
    }
}

public protocol ConnectorServing: Sendable {
    func probeConnectors(secretStore: any SecretStoring, configuredMcpServers: [String]) -> [ConnectorRecord]
    func beginPKCEAuth(connectorId: String, policy: ProcessPolicy) -> Result<PKCEChallenge, ConnectorError>
    func disconnect(connectorId: String, secretStore: any SecretStoring)
    func importLocalBundle(from url: URL, mode: InheritanceMode) throws -> DesignSystemModel
}

public struct LiveConnectorService: ConnectorServing, Sendable {
    public init() {}

    public func probeConnectors(secretStore: any SecretStoring, configuredMcpServers: [String]) -> [ConnectorRecord] {
        let mcpSet = Set(configuredMcpServers.map { $0.lowercased() })
        let specs: [(id: String, name: String, auth: String, summary: String, mcpMatch: String)] = [
            ("claude-design", "Claude Design", "OAuth PKCE / Local Import", "Import .ferro-ds or DTCG token systems (fork or linked base)", "claude"),
            ("figma", "Figma", "OAuth PKCE / Local MCP", "Variables, styles, frames & components", "figma"),
            ("mobbin", "Mobbin", "OAuth PKCE / Local MCP", "Saved flows, screens & real-app references", "mobbin")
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

        // Parse DTCG JSON tokens file or design-system.json manifest.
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
