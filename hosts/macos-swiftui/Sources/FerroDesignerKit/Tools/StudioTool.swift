import Foundation

/// Who asked for a tool call. External callers are subject to the read-only pause and policy gates.
public enum StudioToolOrigin: String, Codable, Equatable, Sendable {
    case assistant
    case mcp
    case cli

    public var isExternal: Bool { self != .assistant }
}

/// Process policy that an external caller needs before a tool may run.
public enum StudioToolPolicyGate: String, Codable, Equatable, Sendable {
    case none
    case storageSync = "storage_sync"
    case connectorNetwork = "connector_network"
    case localAssetGeneration = "local_asset_generation"
}

/// How Settings shows each gate: the three switches under Settings > CLI/MCP.
extension StudioToolPolicyGate {
    /// The gates a person can switch on, in the order Settings lists them.
    public static let switches: [StudioToolPolicyGate] = [.storageSync, .connectorNetwork, .localAssetGeneration]

    /// The name a person reads. Other screens use it to point at the switch.
    public var title: String {
        switch self {
        case .none: return "No switch"
        case .storageSync: return "Storage Sync"
        case .connectorNetwork: return "Connector Network"
        case .localAssetGeneration: return "Local 3D Tools"
        }
    }

    /// One sentence that says what the switch allows.
    public var summary: String {
        switch self {
        case .none: return "Needs no switch."
        case .storageSync: return "Sync design systems to remote storage and open GitHub pull requests."
        case .connectorNetwork: return "Sign in to services in your browser. Command line and MCP calls need it to reach them."
        case .localAssetGeneration: return "Let command line and MCP calls make 3D assets with the AI tools installed on this Mac."
        }
    }

    /// The argument that allows one call from an MCP client. Nil for a tool without a gate.
    public var settingKey: String? {
        switch self {
        case .none: return nil
        case .storageSync: return "allow_storage_sync"
        case .connectorNetwork: return "allow_connector_network"
        case .localAssetGeneration: return "allow_local_3d_tools"
        }
    }

    /// The same argument as the command line takes it.
    public var commandLineFlag: String? {
        settingKey.map { "--" + $0.replacingOccurrences(of: "_", with: "-") }
    }
}

extension ProcessPolicy {
    /// True when the switch for `gate` is on. A tool without a gate needs none.
    public func allows(_ gate: StudioToolPolicyGate) -> Bool {
        switch gate {
        case .none: return true
        case .storageSync: return allowStorageSync
        case .connectorNetwork: return allowConnectorNetwork
        case .localAssetGeneration: return allowLocal3dTools
        }
    }
}

public enum StudioToolError: Error, LocalizedError, Equatable, Sendable {
    case missingArgument(String)
    case invalidArgument(name: String, reason: String)
    case notFound(kind: String, id: String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .missingArgument(let name): return "missing required argument: \(name)"
        case .invalidArgument(let name, let reason): return "invalid \(name): \(reason)"
        case .notFound(let kind, let id): return "\(kind) not found: \(id)"
        case .failed(let message): return message
        }
    }
}

/// Typed accessors over tool arguments. Scalars are accepted as native JSON or as strings (CLI flags).
public struct StudioToolArguments: Codable, Equatable, Sendable {
    public private(set) var values: [String: ToolValue]

    /// Command-line options that every tool accepts.
    static let sharedOptions: Set<String> = [
        "data_dir", "json", "confirm", "allow_storage_sync", "allow_connector_network", "allow_local_3d_tools"
    ]

    public init(_ values: [String: ToolValue] = [:]) { self.values = values }
    public init(strings: [String: String]) { self.values = strings.mapValues(ToolValue.string) }

    /// Reads `--name value`, `--name=value` and bare `--flag`. A value may start with `--`
    /// when it isn't itself an option of this tool.
    public init(commandLine tokens: [String], descriptor: StudioCapabilityDescriptor) {
        func name(_ token: String) -> String {
            String(token.dropFirst(2).prefix { $0 != "=" }).replacingOccurrences(of: "-", with: "_")
        }
        let options = Self.sharedOptions.union(descriptor.inputProperties.keys)
        var parsed: [String: ToolValue] = [:]
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            index += 1
            guard token.hasPrefix("--") else { continue }
            let key = name(token)
            if let equals = token.firstIndex(of: "=") {
                parsed[key] = .string(String(token[token.index(after: equals)...]))
            } else if index < tokens.count, takesValue(key), !tokens[index].hasPrefix("--") || !options.contains(name(tokens[index])) {
                parsed[key] = .string(tokens[index])
                index += 1
            } else {
                parsed[key] = "true"
            }
        }
        values = parsed

        func takesValue(_ key: String) -> Bool {
            guard index < tokens.count, tokens[index].hasPrefix("--") else { return true }
            return descriptor.inputProperties[key].map { $0["type"] != "boolean" } ?? false
        }
    }

    public init(from decoder: Decoder) throws {
        values = try decoder.singleValueContainer().decode([String: ToolValue].self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(values)
    }

    public subscript(name: String) -> ToolValue? {
        get {
            if case .null? = values[name] { return nil }
            return values[name]
        }
        set { values[name] = newValue }
    }

    /// Trimmed, non-empty text; nil when absent or blank.
    public func text(_ name: String) -> String? {
        guard let raw = self[name]?.textValue?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        return raw
    }

    public func requiredText(_ name: String) throws -> String {
        guard let value = text(name) else { throw StudioToolError.missingArgument(name) }
        return value
    }

    public func bool(_ name: String) throws -> Bool? {
        guard let raw = text(name)?.lowercased() else { return nil }
        switch raw {
        case "true", "1", "yes", "on": return true
        case "false", "0", "no", "off": return false
        default: throw StudioToolError.invalidArgument(name: name, reason: "expected true or false, got '\(raw)'")
        }
    }

    public func double(_ name: String, in range: ClosedRange<Double>? = nil) throws -> Double? {
        guard let raw = text(name) else { return nil }
        guard let value = Double(raw), value.isFinite else {
            throw StudioToolError.invalidArgument(name: name, reason: "expected a number, got '\(raw)'")
        }
        if let range, !range.contains(value) {
            throw StudioToolError.invalidArgument(name: name, reason: "expected \(range.lowerBound) to \(range.upperBound), got \(raw)")
        }
        return value
    }

    public func int(_ name: String, in range: ClosedRange<Int>? = nil) throws -> Int? {
        guard let value = try double(name) else { return nil }
        guard let whole = Int(exactly: value) else {
            throw StudioToolError.invalidArgument(name: name, reason: "expected a whole number, got \(value)")
        }
        if let range, !range.contains(whole) {
            throw StudioToolError.invalidArgument(name: name, reason: "expected \(range.lowerBound) to \(range.upperBound), got \(whole)")
        }
        return whole
    }

    /// Accepts a JSON array, a string holding a JSON array, or comma-separated text.
    public func textList(_ name: String) -> [String]? {
        guard let value = self[name] else { return nil }
        let items: [String]
        if let array = value.arrayValue {
            items = array.compactMap(\.textValue)
        } else if let raw = value.textValue {
            if raw.trimmingCharacters(in: .whitespaces).hasPrefix("["), let array = ToolValue(json: raw)?.arrayValue {
                items = array.compactMap(\.textValue)
            } else {
                items = raw.split(separator: ",").map(String.init)
            }
        } else { return nil }
        return items.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// Raw-value enum argument; the error lists the valid values.
    public func choice<E: RawRepresentable & CaseIterable>(_ name: String, _ type: E.Type) throws -> E? where E.RawValue == String {
        guard let raw = text(name) else { return nil }
        if let match = E.allCases.first(where: { $0.rawValue.lowercased() == raw.lowercased() }) { return match }
        let valid = E.allCases.map(\.rawValue).joined(separator: ", ")
        throw StudioToolError.invalidArgument(name: name, reason: "'\(raw)' is not one of \(valid)")
    }

    /// Decodes a structured argument (native JSON, or a string holding JSON).
    public func decode<T: Decodable>(_ name: String, as type: T.Type) throws -> T? {
        guard let value = self[name] else { return nil }
        do {
            if case .string(let raw) = value, let parsed = ToolValue(json: raw), !(T.self == String.self) {
                return try parsed.decode(type)
            }
            return try value.decode(type)
        } catch {
            throw StudioToolError.invalidArgument(name: name, reason: "does not match the expected structure")
        }
    }

    /// Flat string form for the headless disk executor.
    public var flattened: [String: String] { values.compactMapValues(\.textValue) }
}

/// Successful tool result. The dispatcher adds `schema_version` and `ok`.
public struct StudioToolOutput: Equatable, Sendable, ExpressibleByDictionaryLiteral {
    public var fields: [String: ToolValue]

    public init(_ fields: [String: ToolValue] = [:]) { self.fields = fields }
    public init(dictionaryLiteral elements: (String, ToolValue)...) {
        fields = Dictionary(elements, uniquingKeysWith: { _, last in last })
    }
}

@MainActor
public struct StudioToolContext {
    public let store: StudioStore
    public let arguments: StudioToolArguments
    public let origin: StudioToolOrigin
    public var clientName: String = "Assistant"
    /// False when no app window is running and the store was loaded only for this call.
    public let isLiveApp: Bool
    /// The saved policy, widened by the flags of an external caller.
    public let allowances: StudioToolAllowances

    /// Policy for services that check it themselves. Never saved.
    public var effectivePolicy: ProcessPolicy {
        var policy = store.policy
        policy.allowStorageSync = allowances.storageSync
        policy.allowConnectorNetwork = allowances.connectorNetwork
        policy.allowLocal3dTools = allowances.localAssetGeneration
        policy.readOnlyDefault = !(allowances.storageSync || allowances.connectorNetwork || allowances.localAssetGeneration)
        return policy
    }

    /// Resolves `system`, or the active system when omitted. An unknown ID is an error, never a fallback.
    public func designSystem() throws -> DesignSystemModel {
        if let id = arguments.text("system") {
            guard let found = store.designSystems.first(where: { $0.id == id }) else {
                throw StudioToolError.notFound(kind: "design system", id: id)
            }
            return found
        }
        guard let active = store.activeDesignSystem else {
            throw StudioToolError.failed("no design system is loaded; create one with ds_create")
        }
        return active
    }

    /// Resolves `project`, or the active project when omitted.
    public func project() throws -> GitHubProject {
        if let id = arguments.text("project") {
            guard let found = store.projects.first(where: { $0.id == id }) else {
                throw StudioToolError.notFound(kind: "project", id: id)
            }
            return found
        }
        guard let active = store.activeProject else {
            throw StudioToolError.failed("no project exists; create one with project_create")
        }
        return active
    }

    /// Resolves the required `repo` argument (owner/name) inside `project()`.
    public func linkedRepo() throws -> LinkedRepo {
        let name = try arguments.requiredText("repo")
        guard let found = try project().repos.first(where: { $0.fullName.lowercased() == name.lowercased() }) else {
            throw StudioToolError.notFound(kind: "linked repository", id: name)
        }
        return found
    }

    /// Detects local AI harnesses once; a headless store has none loaded.
    public func ensureHarnesses() async {
        if store.providerGroups.isEmpty { await store.refreshHarnesses() }
    }
}

public struct StudioTool: Sendable {
    public typealias Handler = @MainActor @Sendable (StudioToolContext) async throws -> StudioToolOutput

    public let descriptor: StudioCapabilityDescriptor
    public let handler: Handler

    public init(_ descriptor: StudioCapabilityDescriptor, handler: @escaping Handler) {
        self.descriptor = descriptor
        self.handler = handler
    }
}

/// One file per product area supplies its tools.
public protocol StudioToolModule {
    static var tools: [StudioTool] { get }
}

public enum StudioToolRegistry {
    public static let modules: [any StudioToolModule.Type] = [
        RepairedTools.self,
        DesignerContextTools.self,
        DesignerReadinessTools.self,
        DesignerHandoffTools.self,
        DesignerProductTools.self,
        DesignerConversationTools.self,
        ProjectTools.self,
        DesignSystemTools.self,
        AppDesignerTools.self,
        DesignerReviewTools.self,
        PageStageTools.self,
        SiteTools.self,
        AssetForgeTools.self,
        DesignerJobTools.self,
        BrandTools.self,
        DesignerDirectionTools.self,
        KnowledgeTools.self,
        TrialTools.self,
        StudioTools.self
    ]

    public static let tools: [StudioTool] = modules.flatMap { $0.tools }
    private static let byID: [StudioCapabilityID: StudioTool] = Dictionary(
        tools.map { ($0.descriptor.id, $0) }, uniquingKeysWith: { first, _ in first }
    )

    public static func tool(for id: StudioCapabilityID) -> StudioTool? { byID[id] }
}
