import Foundation

/// Entry point for the CLI and MCP server: use the running app if there is one, else a headless store.
public enum StudioToolRouter {
    public static func execute(
        _ id: StudioCapabilityID,
        arguments: StudioToolArguments,
        origin: StudioToolOrigin,
        clientName: String,
        allowances: StudioToolAllowances,
        bridge: FerroCoreBridge
    ) async -> StudioCommandResult {
        var callArguments = arguments
        let dataDir = arguments.text("data_dir")
        callArguments["data_dir"] = nil
        let persistence = DiskPersistenceStore(rootURL: dataDir.map { URL(fileURLWithPath: $0, isDirectory: true) })

        let request = StudioBridgeRequest(tool: id, arguments: callArguments, origin: origin, clientName: clientName, allowances: allowances)
        if let live = StudioBridgeClient.send(request, rootURL: persistence.rootURL) { return live }

        return await runHeadless(id, arguments: callArguments, origin: origin, clientName: clientName, allowances: allowances, bridge: bridge, persistence: persistence)
    }

    @MainActor
    private static func runHeadless(
        _ id: StudioCapabilityID,
        arguments: StudioToolArguments,
        origin: StudioToolOrigin,
        clientName: String,
        allowances: StudioToolAllowances,
        bridge: FerroCoreBridge,
        persistence: DiskPersistenceStore
    ) async -> StudioCommandResult {
        let connectors = arguments.text("connectors_dir").map {
            WebConnectorRegistryBridge(configDirectory: URL(fileURLWithPath: $0, isDirectory: true))
        } ?? WebConnectorRegistryBridge()
        let store = StudioStore(
            coreBridge: bridge,
            auditLogger: AuditLogger(fileURL: persistence.rootURL.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            webConnectorRegistry: connectors
        )
        store.loadPersistedState()
        return await StudioToolDispatcher(store: store, isLiveApp: false).execute(
            id, arguments: arguments, origin: origin, clientName: clientName, allowances: allowances
        )
    }
}
