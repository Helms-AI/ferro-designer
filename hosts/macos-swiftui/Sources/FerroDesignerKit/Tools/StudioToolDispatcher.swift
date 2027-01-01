import Foundation

/// Process flags that widen the app policy for one external caller.
public struct StudioToolAllowances: Codable, Equatable, Sendable {
    public var storageSync: Bool
    public var connectorNetwork: Bool
    public var localAssetGeneration: Bool

    public init(storageSync: Bool = false, connectorNetwork: Bool = false, localAssetGeneration: Bool = false) {
        self.storageSync = storageSync
        self.connectorNetwork = connectorNetwork
        self.localAssetGeneration = localAssetGeneration
    }

    func merged(with policy: ProcessPolicy) -> StudioToolAllowances {
        StudioToolAllowances(
            storageSync: storageSync || policy.allowStorageSync,
            connectorNetwork: connectorNetwork || policy.allowConnectorNetwork,
            localAssetGeneration: localAssetGeneration || policy.allowLocal3dTools
        )
    }

    func permits(_ gate: StudioToolPolicyGate) -> Bool {
        switch gate {
        case .none: return true
        case .storageSync: return storageSync
        case .connectorNetwork: return connectorNetwork
        case .localAssetGeneration: return localAssetGeneration
        }
    }
}

/// Runs every tool call against one `StudioStore`, whichever surface asked for it.
@MainActor
public final class StudioToolDispatcher {
    private let store: StudioStore
    private let isLiveApp: Bool

    public init(store: StudioStore, isLiveApp: Bool) {
        self.store = store
        self.isLiveApp = isLiveApp
    }

    public func execute(
        _ id: StudioCapabilityID,
        arguments: StudioToolArguments,
        origin: StudioToolOrigin,
        clientName: String = "Assistant",
        allowances: StudioToolAllowances = StudioToolAllowances(),
        confirmed: Bool = false
    ) async -> StudioCommandResult {
        let started = Date()
        var callArguments = arguments
        let isConfirmed = confirmed || (try? arguments.bool("confirm")) == true
        callArguments["confirm"] = nil
        let granted = allowances.merged(with: store.policy)
        let descriptor = StudioCapabilityCatalog.descriptor(for: id)

        guard let descriptor else {
            return Self.failure("unknown tool: \(id.rawValue)")
        }
        if let problem = Self.unknownOption(in: callArguments, for: descriptor) {
            let refused = Self.failure(problem)
            record(id, callArguments, refused, origin, clientName, started, outcome: .error)
            return refused
        }
        if let blocked = refusal(descriptor, arguments: callArguments, origin: origin, granted: granted, confirmed: isConfirmed) {
            record(id, callArguments, blocked.result, origin, clientName, started, outcome: blocked.outcome)
            return blocked.result
        }

        // In a design scope the assistant's design tools act on the project's system unless it names another.
        if origin == .assistant, descriptor.inputProperties["system"] != nil, callArguments.text("system") == nil,
           let scope = store.assistantDesignScope {
            callArguments["system"] = .string(scope.systemID)
        }

        guard let tool = StudioToolRegistry.tool(for: id) else {
            return await store.performUndoable {
                await executeOnDisk(id, arguments: callArguments, origin: origin, clientName: clientName, granted: granted)
            }
        }

        let context = StudioToolContext(store: store, arguments: callArguments, origin: origin, clientName: clientName, isLiveApp: isLiveApp, allowances: granted)
        let result: StudioCommandResult
        do {
            let output = descriptor.mutatesDisk
                ? try await store.performUndoable { try await tool.handler(context) }
                : try await tool.handler(context)
            var fields = output.fields
            fields["schema_version"] = 1
            if fields["ok"] == nil { fields["ok"] = true }
            result = StudioCommandResult(isError: fields["ok"] == .bool(false), json: ToolValue.object(fields).jsonString)
        } catch {
            result = Self.failure(SecretRedactor.redact(error.localizedDescription))
        }
        record(id, callArguments, result, origin, clientName, started, outcome: result.isError ? .error : .ok)
        return result
    }

    /// True when the assistant must wait for the person before running this call.
    public func needsApproval(_ id: StudioCapabilityID, arguments: StudioToolArguments = StudioToolArguments()) -> Bool {
        guard let d = StudioCapabilityCatalog.descriptor(for: id) else { return false }
        // Unrestricted access covers edits. A deletion, a pull request or a sync still waits.
        if d.waitsForThePerson(with: arguments) { return true }
        if store.assistantConfig.accessMode == .unrestricted { return false }
        return d.mutatesDisk && (store.executionMode == .director || !store.assistantConfig.autoApplyProposals)
    }

    /// Names an option that the tool does not have. Ignoring it could do something wider than the caller asked for.
    private static func unknownOption(in arguments: StudioToolArguments, for d: StudioCapabilityDescriptor) -> String? {
        let known = d.inputProperties.keys.sorted()
        guard let name = arguments.values.keys.sorted().first(where: { !known.contains($0) && !StudioToolArguments.sharedOptions.contains($0) }) else { return nil }
        guard !known.isEmpty else { return "\(d.id.rawValue) has no option \(name); it takes none" }
        let close = known.first { $0.hasPrefix(name) || name.hasPrefix($0) }
        return "\(d.id.rawValue) has no option \(name); " + (close.map { "did you mean \($0)?" } ?? "use \(known.joined(separator: ", "))")
    }

    private func refusal(
        _ d: StudioCapabilityDescriptor,
        arguments: StudioToolArguments,
        origin: StudioToolOrigin,
        granted: StudioToolAllowances,
        confirmed: Bool
    ) -> (result: StudioCommandResult, outcome: McpTrafficOutcome)? {
        let writes = d.mutatesDisk || d.requiresConfirmation
        if origin.isExternal, writes, store.policy.pauseExternalMcpWrites {
            return (Self.denial("read-only mode is enabled in Ferro Designer (external writes paused)"), .blockedReadOnly)
        }
        if origin == .assistant, writes, store.assistantConfig.accessMode == .readOnly {
            return (Self.denial("the assistant is in Read-Only mode"), .blockedReadOnly)
        }
        if origin.isExternal, !granted.permits(d.policyGate) {
            return (Self.denial("\(d.policyGate.rawValue) is off; turn it on in Settings > CLI/MCP or pass its --allow flag"), .error)
        }
        if d.requiresRunningApp, !isLiveApp {
            return (Self.failure("\(d.id.rawValue) needs the Ferro Designer app to be open"), .error)
        }
        // No access mode stands in for the person's answer, the assistant's Unrestricted mode included.
        if d.needsConfirmation(for: arguments), !confirmed {
            let body: ToolValue = [
                "schema_version": 1, "ok": false, "confirmation_required": true,
                "error": .string("\(d.id.rawValue) needs confirmation: ask the person, then repeat the call with confirm=true")
            ]
            return (StudioCommandResult(isError: true, json: body.jsonString), .error)
        }
        return nil
    }

    /// Tools that only read or write the data directory. They block, so they run off the main actor.
    private func executeOnDisk(
        _ id: StudioCapabilityID,
        arguments: StudioToolArguments,
        origin: StudioToolOrigin,
        clientName: String,
        granted: StudioToolAllowances
    ) async -> StudioCommandResult {
        var flat = arguments.flattened
        flat["data_dir"] = store.persistence.rootURL.path
        let request = flat
        let bridge = store.coreBridge
        let localAssets = granted.localAssetGeneration || origin == .assistant
        let result = await Task.detached {
            StudioCommandExecutor.execute(
                capabilityID: id,
                arguments: request,
                bridge: bridge,
                allowStorage: granted.storageSync,
                allowConnector: granted.connectorNetwork,
                allowLocal3d: localAssets,
                source: origin.rawValue,
                clientName: clientName
            )
        }.value
        store.reloadPersistedStateFromDisk()
        return result
    }

    private func record(
        _ id: StudioCapabilityID,
        _ arguments: StudioToolArguments,
        _ result: StudioCommandResult,
        _ origin: StudioToolOrigin,
        _ clientName: String,
        _ started: Date,
        outcome: McpTrafficOutcome
    ) {
        StudioCommandExecutor.recordTraffic(
            capabilityID: id,
            arguments: arguments.flattened,
            result: result,
            source: origin.rawValue,
            clientName: clientName,
            startedAt: started,
            outcome: outcome,
            auditLogger: store.auditLogger,
            trafficStore: store.mcpTrafficStore
        )
        store.mcpTrafficEvents = store.mcpTrafficStore.loadRecent(limit: 120)
    }

    static func failure(_ message: String) -> StudioCommandResult {
        let body: ToolValue = ["schema_version": 1, "ok": false, "error": .string(message)]
        return StudioCommandResult(isError: true, json: body.jsonString)
    }

    private static func denial(_ message: String) -> StudioCommandResult {
        let body: ToolValue = ["schema_version": 1, "ok": false, "policy_denied": true, "error": .string(message)]
        return StudioCommandResult(isError: true, json: body.jsonString)
    }
}
