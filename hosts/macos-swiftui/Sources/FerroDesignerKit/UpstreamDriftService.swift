import Foundation

// MARK: - Upstream Connector Drift (3-Way Diff & Selective Merge)

public enum DriftResolution: String, Codable, Equatable, Sendable {
    case keepLocal = "keep_local"
    case takeUpstream = "take_upstream"
}

public struct TokenDriftItem: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let tokenName: String
    public let baseValue: String?
    public let localValue: String?
    public let upstreamValue: String?
    public var resolution: DriftResolution

    public init(
        id: String? = nil,
        tokenName: String,
        baseValue: String?,
        localValue: String?,
        upstreamValue: String?,
        resolution: DriftResolution
    ) {
        self.id = id ?? tokenName
        self.tokenName = tokenName
        self.baseValue = baseValue
        self.localValue = localValue
        self.upstreamValue = upstreamValue
        self.resolution = resolution
    }
}

public struct ComponentDriftItem: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let componentName: String
    public let changeSummary: String
    public let upstreamSpec: ComponentSpec?
    public var resolution: DriftResolution

    public init(
        id: String? = nil,
        componentName: String,
        changeSummary: String,
        upstreamSpec: ComponentSpec?,
        resolution: DriftResolution
    ) {
        self.id = id ?? componentName
        self.componentName = componentName
        self.changeSummary = changeSummary
        self.upstreamSpec = upstreamSpec
        self.resolution = resolution
    }
}

public struct UpstreamDriftReport: Codable, Equatable, Sendable {
    public let systemId: String
    public let sourceLabel: String
    public let checkedAt: String
    public var tokenDiffs: [TokenDriftItem]
    public var componentDiffs: [ComponentDriftItem]

    public var hasDrift: Bool {
        !tokenDiffs.isEmpty || !componentDiffs.isEmpty
    }

    public init(
        systemId: String,
        sourceLabel: String,
        checkedAt: String = ISO8601DateFormatter().string(from: Date()),
        tokenDiffs: [TokenDriftItem],
        componentDiffs: [ComponentDriftItem]
    ) {
        self.systemId = systemId
        self.sourceLabel = sourceLabel
        self.checkedAt = checkedAt
        self.tokenDiffs = tokenDiffs
        self.componentDiffs = componentDiffs
    }
}

public enum UpstreamDriftService {
    private static let baselineRelativePath = "receipts/upstream-base.json"

    public static func loadBaseline(bundleURL: URL) -> DesignSystemModel? {
        let url = bundleURL.appendingPathComponent(baselineRelativePath)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(DesignSystemModel.self, from: data)
    }

    public static func saveBaseline(_ model: DesignSystemModel, bundleURL: URL) throws {
        let url = bundleURL.appendingPathComponent(baselineRelativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(model).write(to: url, options: .atomic)
    }

    public static func parseUpstream(from url: URL) throws -> DesignSystemModel {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            return try DesignSystemModel.loadBundle(from: url, verifyLock: false)
        }

        let data = try Data(contentsOf: url)
        if let direct = try? JSONDecoder().decode(DesignSystemModel.self, from: data) {
            return direct
        }

        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BundleLoadError.decodeFailed("Upstream file is not a valid JSON object.")
        }

        var parsedTokens: [DesignToken] = []
        if let flatTokens = obj["tokens"] as? [String: String] {
            for (k, v) in flatTokens.sorted(by: { $0.key < $1.key }) {
                parsedTokens.append(DesignToken(tier: .semantic, name: k, dtcgType: v.hasPrefix("#") ? "color" : "dimension", value: v))
            }
        } else if let variables = obj["variables"] as? [String: Any] {
            for (k, v) in variables.sorted(by: { $0.key < $1.key }) {
                if let str = v as? String {
                    parsedTokens.append(DesignToken(tier: .semantic, name: k, dtcgType: str.hasPrefix("#") ? "color" : "dimension", value: str))
                } else if let dict = v as? [String: Any], let val = dict["value"] as? String {
                    let type = (dict["type"] as? String) ?? (val.hasPrefix("#") ? "color" : "dimension")
                    parsedTokens.append(DesignToken(tier: .semantic, name: k, dtcgType: type, value: val))
                }
            }
        } else {
            // DTCG grouped JSON: { "primitive": { "foo": { "$value": "..." } }, ... }
            for tier in TokenTier.allCases {
                if let group = obj[tier.rawValue] as? [String: [String: Any]] {
                    for (name, def) in group.sorted(by: { $0.key < $1.key }) {
                        if let val = def["$value"] as? String {
                            let type = (def["$type"] as? String) ?? (val.hasPrefix("#") ? "color" : "dimension")
                            parsedTokens.append(DesignToken(tier: tier, name: name, dtcgType: type, value: val))
                        }
                    }
                }
            }
        }

        let name = (obj["name"] as? String) ?? url.deletingPathExtension().lastPathComponent
        let id = (obj["id"] as? String) ?? PathValidator.slugify(name)
        return DesignSystemModel(
            id: id.isEmpty ? "upstream" : id,
            name: name,
            version: (obj["version"] as? String) ?? "0.1.0",
            defaultTheme: (obj["defaultTheme"] as? String) ?? "ferro",
            principles: (obj["principles"] as? [String]) ?? [],
            tokens: parsedTokens,
            typeScale: [],
            components: []
        )
    }

    public static func computeDrift(
        local: DesignSystemModel,
        base: DesignSystemModel?,
        upstream: DesignSystemModel,
        sourceLabel: String
    ) -> UpstreamDriftReport {
        let baseTokens = Dictionary((base?.tokens ?? []).map { ($0.name, $0.value) }, uniquingKeysWith: { _, last in last })
        let localTokens = Dictionary(local.tokens.map { ($0.name, $0.value) }, uniquingKeysWith: { _, last in last })
        let upstreamTokens = Dictionary(upstream.tokens.map { ($0.name, $0.value) }, uniquingKeysWith: { _, last in last })

        let allTokenNames = Set(localTokens.keys).union(upstreamTokens.keys).sorted()
        var tokenDiffs: [TokenDriftItem] = []
        for name in allTokenNames {
            let bVal = baseTokens[name]
            let lVal = localTokens[name]
            let uVal = upstreamTokens[name]
            if uVal != lVal && uVal != nil {
                // Default to takeUpstream only when local has not diverged from base.
                let isCleanFastForward = (bVal == nil && lVal == nil) || (lVal == bVal)
                tokenDiffs.append(TokenDriftItem(
                    tokenName: name,
                    baseValue: bVal,
                    localValue: lVal,
                    upstreamValue: uVal,
                    resolution: isCleanFastForward ? .takeUpstream : .keepLocal
                ))
            }
        }

        let localComps = Dictionary(local.components.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { _, last in last })
        let baseComps = Dictionary((base?.components ?? []).map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { _, last in last })
        var componentDiffs: [ComponentDriftItem] = []
        for uComp in upstream.components.sorted(by: { $0.name < $1.name }) {
            let key = uComp.name.lowercased()
            let lComp = localComps[key]
            let bComp = baseComps[key]
            if lComp == nil {
                componentDiffs.append(ComponentDriftItem(
                    componentName: uComp.name,
                    changeSummary: "Added upstream (\(uComp.tierLabel))",
                    upstreamSpec: uComp,
                    resolution: .takeUpstream
                ))
            } else if lComp != uComp {
                let clean = (lComp == bComp)
                componentDiffs.append(ComponentDriftItem(
                    componentName: uComp.name,
                    changeSummary: "Modified upstream (\(uComp.states.count) states, collapse \(uComp.collapsePx)px)",
                    upstreamSpec: uComp,
                    resolution: clean ? .takeUpstream : .keepLocal
                ))
            }
        }

        return UpstreamDriftReport(
            systemId: local.id,
            sourceLabel: sourceLabel,
            tokenDiffs: tokenDiffs,
            componentDiffs: componentDiffs
        )
    }

    public static func applyResolutions(
        report: UpstreamDriftReport,
        to local: inout DesignSystemModel,
        upstream: DesignSystemModel? = nil
    ) {
        let upstreamTokenMap = Dictionary((upstream?.tokens ?? []).map { ($0.name, $0) }, uniquingKeysWith: { _, last in last })
        for diff in report.tokenDiffs where diff.resolution == .takeUpstream {
            guard let newVal = diff.upstreamValue else { continue }
            if let idx = local.tokens.firstIndex(where: { $0.name == diff.tokenName }) {
                local.tokens[idx].value = newVal
            } else if let spec = upstreamTokenMap[diff.tokenName] {
                local.tokens.append(spec)
            } else {
                local.tokens.append(DesignToken(
                    tier: .semantic,
                    name: diff.tokenName,
                    dtcgType: newVal.hasPrefix("#") ? "color" : "dimension",
                    value: newVal
                ))
            }
        }

        for diff in report.componentDiffs where diff.resolution == .takeUpstream {
            guard let spec = diff.upstreamSpec else { continue }
            if let idx = local.components.firstIndex(where: { $0.name.lowercased() == spec.name.lowercased() }) {
                local.components[idx] = spec
            } else {
                local.components.append(spec)
            }
        }
    }
}
