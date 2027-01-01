import Foundation

/// Builds the store a tool call runs against when no app is open.
///
/// The command line and the MCP server use `LiveHeadlessStudio`. A test gives its own, so a call
/// that finds no open app does not reach the tools and accounts of the person who runs the test.
public protocol HeadlessStudioBuilding: Sendable {
    /// `connectorsDirectory` is nil when the caller named no connectors folder.
    @MainActor
    func makeStore(coreBridge: FerroCoreBridge, persistence: DiskPersistenceStore, connectorsDirectory: URL?) -> StudioStore
}

/// The headless store of the command line and the MCP server: the person's own tools and accounts.
public struct LiveHeadlessStudio: HeadlessStudioBuilding {
    public init() {}

    @MainActor
    public func makeStore(coreBridge: FerroCoreBridge, persistence: DiskPersistenceStore, connectorsDirectory: URL?) -> StudioStore {
        let connectors = connectorsDirectory.map { WebConnectorRegistryBridge(configDirectory: $0) } ?? WebConnectorRegistryBridge()
        return StudioStore(
            coreBridge: coreBridge,
            auditLogger: AuditLogger(fileURL: persistence.rootURL.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            webConnectorRegistry: connectors
        )
    }
}

/// Entry point for the CLI and MCP server: use the running app if there is one, else a headless store.
public enum StudioToolRouter {
    public static func execute(
        _ id: StudioCapabilityID,
        arguments: StudioToolArguments,
        origin: StudioToolOrigin,
        clientName: String,
        allowances: StudioToolAllowances,
        bridge: FerroCoreBridge,
        headless: any HeadlessStudioBuilding = LiveHeadlessStudio()
    ) async -> StudioCommandResult {
        var callArguments = arguments
        let dataDir = arguments.text("data_dir")
        callArguments["data_dir"] = nil
        let persistence = DiskPersistenceStore(rootURL: dataDir.map { URL(fileURLWithPath: $0, isDirectory: true) })

        let request = StudioBridgeRequest(tool: id, arguments: callArguments, origin: origin, clientName: clientName, allowances: allowances)
        if let live = StudioBridgeClient.send(request, rootURL: persistence.rootURL) { return live }

        return await runHeadless(
            id, arguments: callArguments, origin: origin, clientName: clientName, allowances: allowances,
            bridge: bridge, persistence: persistence, headless: headless
        )
    }

    @MainActor
    private static func runHeadless(
        _ id: StudioCapabilityID,
        arguments: StudioToolArguments,
        origin: StudioToolOrigin,
        clientName: String,
        allowances: StudioToolAllowances,
        bridge: FerroCoreBridge,
        persistence: DiskPersistenceStore,
        headless: any HeadlessStudioBuilding
    ) async -> StudioCommandResult {
        let connectorsDirectory = arguments.text("connectors_dir").map { URL(fileURLWithPath: $0, isDirectory: true) }
        let store = headless.makeStore(coreBridge: bridge, persistence: persistence, connectorsDirectory: connectorsDirectory)
        store.loadPersistedState()
        return await StudioToolDispatcher(store: store, isLiveApp: false).execute(
            id, arguments: arguments, origin: origin, clientName: clientName, allowances: allowances
        )
    }
}
