import Foundation

// MARK: - Unified Versioned Design System Releases

public enum SemVerBump: String, Codable, Equatable, Sendable, CaseIterable, Identifiable {
    case patch
    case minor
    case major

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .patch: return "Patch"
        case .minor: return "Minor"
        case .major: return "Major"
        }
    }
}

public struct StorageReleaseOutcome: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let providerId: String
    public let providerName: String
    public let succeeded: Bool
    public let message: String

    public init(
        id: String? = nil,
        providerId: String,
        providerName: String,
        succeeded: Bool,
        message: String
    ) {
        self.id = id ?? providerId
        self.providerId = providerId
        self.providerName = providerName
        self.succeeded = succeeded
        self.message = message
    }
}

public struct DesignSystemRelease: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let version: String
    public let previousVersion: String
    public let lockSha256: String
    public let timestamp: String
    public let changelogLines: [String]
    public let storageResults: [StorageReleaseOutcome]
    public let syncedRepos: [String]

    public init(
        id: String = UUID().uuidString,
        version: String,
        previousVersion: String,
        lockSha256: String,
        timestamp: String = ISO8601DateFormatter().string(from: Date()),
        changelogLines: [String],
        storageResults: [StorageReleaseOutcome],
        syncedRepos: [String]
    ) {
        self.id = id
        self.version = version
        self.previousVersion = previousVersion
        self.lockSha256 = lockSha256
        self.timestamp = timestamp
        self.changelogLines = changelogLines
        self.storageResults = storageResults
        self.syncedRepos = syncedRepos
    }
}

public enum ReleaseManagerService {
    private static let receiptsRelativePath = "receipts/releases.json"

    public static func bumpVersion(_ version: String, by bump: SemVerBump) -> String {
        let cleaned = version.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let parts = cleaned.split(separator: ".").compactMap { Int($0) }
        var major = parts.count > 0 ? parts[0] : 0
        var minor = parts.count > 1 ? parts[1] : 1
        var patch = parts.count > 2 ? parts[2] : 0
        switch bump {
        case .patch:
            patch += 1
        case .minor:
            minor += 1
            patch = 0
        case .major:
            major += 1
            minor = 0
            patch = 0
        }
        return "\(major).\(minor).\(patch)"
    }

    public static func computeChangelog(
        previous: DesignSystemModel?,
        current: DesignSystemModel
    ) -> [String] {
        guard let previous else {
            return [
                "Initial release v\(current.version) (\(current.tokens.count) tokens, \(current.components.count) components, \(current.assets.count) assets)."
            ]
        }

        var lines: [String] = []
        let prevTokens = Dictionary(uniqueKeysWithValues: previous.tokens.map { ($0.name, $0.value) })
        let currTokens = Dictionary(uniqueKeysWithValues: current.tokens.map { ($0.name, $0.value) })

        for (name, val) in currTokens.sorted(by: { $0.key < $1.key }) {
            if let old = prevTokens[name] {
                if old != val {
                    lines.append("Updated token \(name): \(old) → \(val)")
                }
            } else {
                lines.append("Added token \(name) = \(val)")
            }
        }
        for name in prevTokens.keys.sorted() where currTokens[name] == nil {
            lines.append("Removed token \(name)")
        }

        let prevLight = previous.lightTokenOverrides
        let currLight = current.lightTokenOverrides
        for (name, val) in currLight.sorted(by: { $0.key < $1.key }) where prevLight[name] != val {
            lines.append("Updated light override \(name) → \(val)")
        }

        let prevComps = Set(previous.components.map(\.name))
        let currComps = Set(current.components.map(\.name))
        for name in currComps.subtracting(prevComps).sorted() {
            lines.append("Added component \(name)")
        }
        for name in prevComps.subtracting(currComps).sorted() {
            lines.append("Removed component \(name)")
        }

        let prevAssets = Set(previous.assets.map(\.relativePath))
        let currAssets = Set(current.assets.map(\.relativePath))
        let addedAssets = currAssets.subtracting(prevAssets).count
        if addedAssets > 0 {
            lines.append("Added \(addedAssets) bundled asset(s)")
        }

        if lines.isEmpty {
            lines.append("Released v\(current.version) snapshot (lock verified).")
        }
        return lines
    }

    public static func loadReleases(bundleURL: URL) -> [DesignSystemRelease] {
        let url = bundleURL.appendingPathComponent(receiptsRelativePath)
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([DesignSystemRelease].self, from: data)) ?? []
    }

    public static func saveReleases(_ releases: [DesignSystemRelease], bundleURL: URL) throws {
        let url = bundleURL.appendingPathComponent(receiptsRelativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(releases).write(to: url, options: .atomic)
    }

    /// Writes `llms.txt`, `DESIGN_AGENT.md`, and `tokens.dtcg-2025.json` into the release bundle directory.
    public static func writeAgentContracts(
        for designSystem: DesignSystemModel,
        bundleURL: URL,
        version: String,
        lockSha256: String
    ) throws {
        try FileManager.default.createDirectory(at: bundleURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let dtcg2025 = designSystem.exportDTCG2025JSON()
        let llmsTxt = DesignAgentContractGenerator.generateLLMsTxt(designSystem: designSystem, releaseVersion: version, lockSha256: lockSha256)
        let agentMd = DesignAgentContractGenerator.generateDesignAgentMarkdown(designSystem: designSystem, releaseVersion: version, lockSha256: lockSha256)
        try Data(dtcg2025.utf8).write(to: bundleURL.appendingPathComponent("tokens.dtcg-2025.json"), options: .atomic)
        try Data(llmsTxt.utf8).write(to: bundleURL.appendingPathComponent("llms.txt"), options: .atomic)
        try Data(agentMd.utf8).write(to: bundleURL.appendingPathComponent("DESIGN_AGENT.md"), options: .atomic)
    }
}
