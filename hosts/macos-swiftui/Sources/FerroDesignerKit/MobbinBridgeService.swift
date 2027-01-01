import Foundation
import FerroWebConnectorsKit
import FerroWebConnectorsMobbin

// MARK: - Live Mobbin Reference Browser Bridge

public struct LiveMobbinTransport: MobbinTransporting, Sendable {
    public let registry: WebConnectorRegistryBridge

    public init(registry: WebConnectorRegistryBridge = WebConnectorRegistryBridge()) {
        self.registry = registry
    }

    public func searchScreens(
        query: MobbinSearchQuery,
        accountHandle: AccountHandleID,
        mode: MobbinTransportMode
    ) async throws -> [MobbinScreen] {
        switch mode {
        case .oauthLease:
            guard let base = ProcessInfo.processInfo.environment["FERRO_MOBBIN_API_BASE"],
                  !base.isEmpty,
                  let baseURL = URL(string: base),
                  baseURL.scheme == "https" else {
                throw MobbinClientError.transportError("Mobbin OAuth API endpoint not configured. Connect Mobbin via MCP or configure FERRO_MOBBIN_API_BASE.")
            }
            // The vault item is the whole sign-in, refresh token included. Only its access token goes on a request.
            guard let tokenBuf = registry.savedAccessToken(for: accountHandle) else {
                throw MobbinClientError.transportError("No Mobbin sign-in found in Keychain for this account. Sign in from Settings → Connectors.")
            }
            let tokenString = tokenBuf.withUnsafeBytes { String(decoding: $0, as: UTF8.self) }
            guard var comps = URLComponents(url: baseURL.appendingPathComponent("screens/search"), resolvingAgainstBaseURL: false) else {
                throw MobbinClientError.transportError("Invalid Mobbin API URL.")
            }
            comps.queryItems = [
                URLQueryItem(name: "query", value: query.query),
                URLQueryItem(name: "platform", value: query.platform.rawValue),
                URLQueryItem(name: "limit", value: String(query.limit)),
            ]
            guard let url = comps.url else {
                throw MobbinClientError.transportError("Failed to build Mobbin search URL.")
            }
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.setValue("Bearer \(tokenString)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw MobbinClientError.transportError("Mobbin API returned HTTP \(http.statusCode).")
            }
            return try Self.parseScreensResponse(data: data, fallbackPlatform: query.platform)

        case .mcpBridge:
            guard let mcpCmd = ProcessInfo.processInfo.environment["FERRO_MOBBIN_MCP_CMD"],
                  !mcpCmd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw MobbinClientError.transportError("Connect Mobbin in Settings → Connectors (or set FERRO_MOBBIN_MCP_CMD) to search live Mobbin screens.")
            }
            return try await runLocalMcpSearch(command: mcpCmd, query: query)
        }
    }

    public func listFlows(
        query: MobbinSearchQuery,
        accountHandle: AccountHandleID,
        mode: MobbinTransportMode
    ) async throws -> [MobbinFlow] {
        throw MobbinClientError.transportError("Mobbin flow browsing requires an active Mobbin MCP or OAuth connection.")
    }

    public func listCollections(
        accountHandle: AccountHandleID,
        mode: MobbinTransportMode
    ) async throws -> [MobbinCollection] {
        throw MobbinClientError.transportError("Mobbin collection browsing requires an active Mobbin MCP or OAuth connection.")
    }

    private func runLocalMcpSearch(command: String, query: MobbinSearchQuery) async throws -> [MobbinScreen] {
        let parts = command.split(separator: " ").map(String.init)
        guard let exe = parts.first else {
            throw MobbinClientError.transportError("Empty FERRO_MOBBIN_MCP_CMD.")
        }
        let args = Array(parts.dropFirst())
        let reqPayload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "tools/call",
            "params": [
                "name": "search_screens",
                "arguments": [
                    "query": query.query,
                    "platform": query.platform.rawValue,
                    "limit": query.limit,
                ],
            ],
        ]
        let reqData = try JSONSerialization.data(withJSONObject: reqPayload)
        var lineData = reqData
        lineData.append(0x0A)
        let runner = LiveProcessRunner()
        let result = await runner.run(executable: exe, args: args, stdinData: lineData, cwd: nil, timeoutSeconds: 20)
        guard result.exitCode == 0 else {
            let safe = FerroWebConnectorsKit.SecretRedactor.redact(result.stderr)
            throw MobbinClientError.transportError("Mobbin MCP exited \(result.exitCode): \(safe.prefix(160))")
        }
        return try Self.parseScreensResponse(data: Data(result.stdout.utf8), fallbackPlatform: query.platform)
    }

    static func parseScreensResponse(data: Data, fallbackPlatform: MobbinPlatform) throws -> [MobbinScreen] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw MobbinClientError.transportError("Invalid JSON response from Mobbin.")
        }
        let items: [[String: Any]]
        if let direct = root["screens"] as? [[String: Any]] {
            items = direct
        } else if let direct = root["data"] as? [[String: Any]] {
            items = direct
        } else if let result = root["result"] as? [String: Any],
                  let content = result["content"] as? [[String: Any]],
                  let text = content.first?["text"] as? String,
                  let inner = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                  let list = (inner["screens"] as? [[String: Any]]) ?? (inner["data"] as? [[String: Any]]) {
            items = list
        } else {
            items = []
        }

        return items.compactMap { item in
            guard let id = (item["id"] as? String) ?? (item["screen_id"] as? String) else { return nil }
            let appName = (item["app_name"] as? String) ?? (item["appName"] as? String) ?? "App"
            let title = (item["title"] as? String) ?? (item["name"] as? String) ?? id
            let rawPlat = ((item["platform"] as? String) ?? fallbackPlatform.rawValue).lowercased()
            let platform = MobbinPlatform(rawValue: rawPlat) ?? fallbackPlatform
            let imgStr = (item["image_url"] as? String) ?? (item["imageURL"] as? String) ?? (item["thumbnail_url"] as? String)
            return MobbinScreen(
                id: id,
                appName: appName,
                title: title,
                platform: platform,
                imageURL: imgStr.flatMap(URL.init(string:))
            )
        }
    }
}

public struct MobbinBridgeService: Sendable {
    public let registry: WebConnectorRegistryBridge
    public let transport: any MobbinTransporting

    public init(
        registry: WebConnectorRegistryBridge = WebConnectorRegistryBridge(),
        transport: (any MobbinTransporting)? = nil
    ) {
        self.registry = registry
        self.transport = transport ?? LiveMobbinTransport(registry: registry)
    }

    public func resolveActiveSession(configuredMcpServers: [String]) -> (handle: AccountHandleID, mode: MobbinTransportMode)? {
        let accounts = registry.loadAccounts().filter { $0.providerID == "mobbin" }
        if let active = accounts.first(where: \.isDefault) ?? accounts.first,
           let handle = try? AccountHandleID(value: active.accountHandleID) {
            let mode: MobbinTransportMode = active.authSource.contains("mcp") ? .mcpBridge : .oauthLease
            return (handle, mode)
        }
        let hasMobbinMcp = configuredMcpServers.contains { $0.lowercased().contains("mobbin") }
        if hasMobbinMcp, let handle = try? AccountHandleID(value: "acct_mobbin_mcp_1") {
            return (handle, .mcpBridge)
        }
        return nil
    }

    public func searchScreens(
        query: String,
        platform: String = "web",
        limit: Int = 12,
        configuredMcpServers: [String] = []
    ) async throws -> [MobbinScreenSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MobbinClientError.emptyQuery
        }
        let resolved = resolveActiveSession(configuredMcpServers: configuredMcpServers)
        let handle = try resolved?.handle ?? AccountHandleID(value: "acct_mobbin_mcp_1")
        let mode = resolved?.mode ?? .mcpBridge
        let mobbinPlatform = MobbinPlatform(rawValue: platform.lowercased()) ?? .web
        let client = MobbinClient(accountHandle: handle, transportMode: mode, transport: transport)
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
