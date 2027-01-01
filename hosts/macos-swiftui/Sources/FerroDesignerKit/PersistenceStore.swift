import Foundation

// MARK: - Strict Path, Slug & Repository Validators

public enum ValidationError: Error, Equatable, Sendable, LocalizedError {
    case invalidSlug(String)
    case invalidRepoName(String)
    case pathOutsideRoot(String)
    case invalidBundle(String)

    public var errorDescription: String? {
        switch self {
        case .invalidSlug(let s): return "Invalid identifier '\(s)'. Use lowercase letters, digits, and hyphens."
        case .invalidRepoName(let r): return "Invalid GitHub repository '\(r)'. Expected owner/name."
        case .pathOutsideRoot(let p): return "Path escapes allowed root directory: \(p)"
        case .invalidBundle(let m): return "Invalid design system bundle: \(m)"
        }
    }
}

public enum PathValidator {
    public static func validateSlug(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = try? NSRegularExpression(pattern: #"^[a-z0-9][a-z0-9-]{0,63}$"#),
              regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)) != nil else {
            throw ValidationError.invalidSlug(raw)
        }
        return trimmed
    }

    public static func slugify(_ raw: String) -> String {
        let lower = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        var out = ""
        var prevHyphen = false
        for ch in lower {
            if (ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9") {
                out.append(ch)
                prevHyphen = false
            } else if !prevHyphen && !out.isEmpty {
                out.append("-")
                prevHyphen = true
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        if out.count > 64 { out = String(out.prefix(64)) }
        while out.hasSuffix("-") { out.removeLast() }
        return out
    }

    public static func validateRepoFullName(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = try? NSRegularExpression(pattern: #"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"#),
              regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)) != nil,
              !trimmed.contains("..") else {
            throw ValidationError.invalidRepoName(raw)
        }
        return trimmed
    }

    public static func isContained(child: URL, within root: URL) -> Bool {
        guard let rootPath = canonicalPath(root), let childPath = canonicalPath(child) else { return false }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        return childPath.hasPrefix(prefix)
    }

    /// Real path of the deepest existing ancestor plus the components that don't exist yet.
    /// `resolvingSymlinksInPath` drops `/private` only for paths that exist, so a new file would
    /// not match its own root. Returns nil for a dangling symlink, whose target is unknown.
    private static func canonicalPath(_ url: URL) -> String? {
        var existing = url.path
        var missing: [String] = []
        var info = stat()
        while existing != "/", lstat(existing, &info) != 0 {
            missing.append((existing as NSString).lastPathComponent)
            existing = (existing as NSString).deletingLastPathComponent
            guard !existing.isEmpty else { return nil }
        }
        guard let resolved = realpath(existing, nil) else { return nil }
        defer { free(resolved) }
        var path = String(cString: resolved)
        for component in missing.reversed() {
            switch component {
            case ".": continue
            case "..": path = (path as NSString).deletingLastPathComponent
            default: path = (path as NSString).appendingPathComponent(component)
            }
        }
        return path
    }

    public static func ensureContained(child: URL, within root: URL) throws -> URL {
        guard isContained(child: child, within: root) else {
            throw ValidationError.pathOutsideRoot(child.path)
        }
        return child.resolvingSymlinksInPath().standardizedFileURL
    }
}

// MARK: - Persisted Application Settings Schema

public struct StorageProviderConfig: Codable, Equatable, Sendable {
    public var endpointURL: String?
    public var repository: String?
    public var localFolderPath: String?
    public var clientIdOverride: String?

    public init(
        endpointURL: String? = nil,
        repository: String? = nil,
        localFolderPath: String? = nil,
        clientIdOverride: String? = nil
    ) {
        self.endpointURL = endpointURL
        self.repository = repository
        self.localFolderPath = localFolderPath
        self.clientIdOverride = clientIdOverride
    }
}

public struct ConnectorOAuthConfig: Codable, Equatable, Sendable {
    public var clientId: String?
    public var authorizeURL: String?
    public var tokenURL: String?
    public var scopes: String?

    public init(
        clientId: String? = nil,
        authorizeURL: String? = nil,
        tokenURL: String? = nil,
        scopes: String? = nil
    ) {
        self.clientId = clientId
        self.authorizeURL = authorizeURL
        self.tokenURL = tokenURL
        self.scopes = scopes
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var schemaVersion: Int = 1
    public var activeScreen: StudioScreen = .assetForge
    public var paletteID: ThemePaletteID = .ferro
    public var followsSharedAppearance: Bool = true
    public var activeProjectID: String?
    public var activeDesignSystemID: String?
    public var selectedModelID: String?
    public var aiEffort: String?
    public var executionMode: ExecutionMode = .autoParallel
    public var policy: ProcessPolicy = ProcessPolicy()
    public var routeOverrides: [String: String] = [:]
    public var storageConfigs: [String: StorageProviderConfig] = [:]
    public var connectorConfigs: [String: ConnectorOAuthConfig] = [:]
    public var activePreviewTarget: String = "macOS · SwiftUI"
    public var designSystemLightModeByID: [String: Bool] = [:]
    public var dismissedRepoRecommendationsByProject: [String: [String]] = [:]
    public var assistantConfig: AssistantExecutionConfig = AssistantExecutionConfig()
    public var workspaceLayout: WorkspaceLayoutState = WorkspaceLayoutState()
    public var assistantScopePreference: AssistantScopePreference = .activeProject

    public init(
        schemaVersion: Int = 1,
        activeScreen: StudioScreen = .assetForge,
        paletteID: ThemePaletteID = .ferro,
        followsSharedAppearance: Bool = true,
        activeProjectID: String? = nil,
        activeDesignSystemID: String? = nil,
        selectedModelID: String? = nil,
        aiEffort: String? = nil,
        executionMode: ExecutionMode = .autoParallel,
        policy: ProcessPolicy = ProcessPolicy(),
        routeOverrides: [String: String] = [:],
        storageConfigs: [String: StorageProviderConfig] = [:],
        connectorConfigs: [String: ConnectorOAuthConfig] = [:],
        activePreviewTarget: String = "macOS · SwiftUI",
        designSystemLightModeByID: [String: Bool] = [:],
        dismissedRepoRecommendationsByProject: [String: [String]] = [:],
        assistantConfig: AssistantExecutionConfig = AssistantExecutionConfig(),
        workspaceLayout: WorkspaceLayoutState = WorkspaceLayoutState(),
        assistantScopePreference: AssistantScopePreference = .activeProject
    ) {
        self.schemaVersion = schemaVersion
        self.activeScreen = activeScreen
        self.paletteID = paletteID
        self.followsSharedAppearance = followsSharedAppearance
        self.activeProjectID = activeProjectID
        self.activeDesignSystemID = activeDesignSystemID
        self.selectedModelID = selectedModelID
        self.aiEffort = aiEffort
        self.executionMode = executionMode
        self.policy = policy
        self.routeOverrides = routeOverrides
        self.storageConfigs = storageConfigs
        self.connectorConfigs = connectorConfigs
        self.activePreviewTarget = activePreviewTarget
        self.designSystemLightModeByID = designSystemLightModeByID
        self.dismissedRepoRecommendationsByProject = dismissedRepoRecommendationsByProject
        self.assistantConfig = assistantConfig
        self.workspaceLayout = workspaceLayout
        self.assistantScopePreference = assistantScopePreference
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = (try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 1
        self.activeScreen = (try? c.decodeIfPresent(StudioScreen.self, forKey: .activeScreen)) ?? .assetForge
        self.followsSharedAppearance = (try? c.decodeIfPresent(Bool.self, forKey: .followsSharedAppearance)) ?? true
        self.paletteID = (try? c.decodeIfPresent(ThemePaletteID.self, forKey: .paletteID)) ?? .ferro
        self.activeProjectID = try? c.decodeIfPresent(String.self, forKey: .activeProjectID)
        self.activeDesignSystemID = try? c.decodeIfPresent(String.self, forKey: .activeDesignSystemID)
        self.selectedModelID = try? c.decodeIfPresent(String.self, forKey: .selectedModelID)
        self.aiEffort = try? c.decodeIfPresent(String.self, forKey: .aiEffort)
        self.executionMode = (try? c.decodeIfPresent(ExecutionMode.self, forKey: .executionMode)) ?? .autoParallel
        self.policy = (try? c.decodeIfPresent(ProcessPolicy.self, forKey: .policy)) ?? ProcessPolicy()
        self.routeOverrides = (try? c.decodeIfPresent([String: String].self, forKey: .routeOverrides)) ?? [:]
        self.storageConfigs = (try? c.decodeIfPresent([String: StorageProviderConfig].self, forKey: .storageConfigs)) ?? [:]
        self.connectorConfigs = (try? c.decodeIfPresent([String: ConnectorOAuthConfig].self, forKey: .connectorConfigs)) ?? [:]
        self.activePreviewTarget = (try? c.decodeIfPresent(String.self, forKey: .activePreviewTarget)) ?? "macOS · SwiftUI"
        self.designSystemLightModeByID = (try? c.decodeIfPresent([String: Bool].self, forKey: .designSystemLightModeByID)) ?? [:]
        self.dismissedRepoRecommendationsByProject = (try? c.decodeIfPresent([String: [String]].self, forKey: .dismissedRepoRecommendationsByProject)) ?? [:]
        self.assistantConfig = (try? c.decodeIfPresent(AssistantExecutionConfig.self, forKey: .assistantConfig)) ?? AssistantExecutionConfig()
        self.workspaceLayout = (try? c.decodeIfPresent(WorkspaceLayoutState.self, forKey: .workspaceLayout)) ?? WorkspaceLayoutState()
        self.assistantScopePreference = (try? c.decodeIfPresent(AssistantScopePreference.self, forKey: .assistantScopePreference)) ?? .activeProject
    }
}

// MARK: - Persistence Contract & Atomic Disk Store

public struct BundleFileEntry: Identifiable, Equatable, Sendable {
    public var id: String { relativePath }
    public let relativePath: String
    public let name: String
    public let byteSize: Int64
    public let fileExtension: String
    public let fullURL: URL

    public init(relativePath: String, name: String, byteSize: Int64, fileExtension: String, fullURL: URL) {
        self.relativePath = relativePath
        self.name = name
        self.byteSize = byteSize
        self.fileExtension = fileExtension
        self.fullURL = fullURL
    }
}

public protocol PersistenceStoring: Sendable {
    var rootURL: URL { get }
    var systemsDirectoryURL: URL { get }

    func loadSettings() -> AppSettings
    func saveSettings(_ settings: AppSettings) throws

    func loadProjects() -> [GitHubProject]
    func saveProjects(_ projects: [GitHubProject]) throws

    func loadDesignSystems() -> [DesignSystemModel]
    func saveDesignSystem(_ system: DesignSystemModel) throws -> String
    func deleteDesignSystem(id: String) throws
    func bundleDirectoryURL(for id: String) -> URL
    func listBundleFiles(for id: String) -> [BundleFileEntry]
    func copyDirectoryResources(from sourceFiles: [(sourceURL: URL, relativeDestPath: String)], intoBundle id: String) throws

    func loadDeadLetters() -> [DeadLetterRecord]
    func saveDeadLetters(_ items: [DeadLetterRecord]) throws

    func loadForgeHistory() -> [ForgeAsset]
    /// Writes an asset and puts it first in the history: a new asset.
    func saveForgeAsset(_ asset: ForgeAsset) throws
    /// Writes an asset that is in the history and keeps its place there: a changed asset.
    func updateForgeAsset(_ asset: ForgeAsset) throws
    func deleteForgeAsset(id: String) throws

    func loadAdherenceBaselines() -> [String: Int]
    func saveAdherenceBaselines(_ baselines: [String: Int]) throws

    func loadWizardSessions() -> [WizardSession]
    func saveWizardSessions(_ sessions: [WizardSession]) throws

    func loadStagedPatches() -> [StagedRepoPatch]
    func saveStagedPatches(_ patches: [StagedRepoPatch]) throws
}

public extension PersistenceStoring {
    func loadAdherenceBaselines() -> [String: Int] { [:] }
    func saveAdherenceBaselines(_ baselines: [String: Int]) throws {}
    func loadWizardSessions() -> [WizardSession] { [] }
    func saveWizardSessions(_ sessions: [WizardSession]) throws {}
    func loadStagedPatches() -> [StagedRepoPatch] { [] }
    func saveStagedPatches(_ patches: [StagedRepoPatch]) throws {}
}

public final class DiskPersistenceStore: PersistenceStoring, Sendable {
    public let rootURL: URL
    public var systemsDirectoryURL: URL {
        rootURL.appendingPathComponent("systems", isDirectory: true)
    }
    private var legacySystemsDirectoryURL: URL {
        rootURL.appendingPathComponent("Systems", isDirectory: true)
    }
    private var forgeAssetsDirectoryURL: URL {
        rootURL.appendingPathComponent("forge-assets", isDirectory: true)
    }
    private var settingsURL: URL { rootURL.appendingPathComponent("settings.json") }
    private var projectsURL: URL { rootURL.appendingPathComponent("projects.json") }
    private var dlqURL: URL { rootURL.appendingPathComponent("dlq.json") }
    private var forgeHistoryURL: URL { rootURL.appendingPathComponent("forge-history.json") }
    private var adherenceBaselinesURL: URL { rootURL.appendingPathComponent("adherence-baselines.json") }
    private var wizardSessionsURL: URL { rootURL.appendingPathComponent("wizard-sessions.json") }
    private var stagedPatchesURL: URL { rootURL.appendingPathComponent("staged-patches.json") }

    public init(rootURL: URL? = nil) {
        if let rootURL {
            self.rootURL = rootURL
        } else if let envDir = ProcessInfo.processInfo.environment["FERRO_DESIGNER_DATA_DIR"], !envDir.isEmpty {
            self.rootURL = URL(fileURLWithPath: envDir, isDirectory: true)
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            self.rootURL = appSupport.appendingPathComponent("FerroDesigner", isDirectory: true)
        }
    }

    public func ensureSecureDirectory(_ url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }

    public func atomicWrite(_ data: Data, to url: URL) throws {
        try ensureSecureDirectory(url.deletingLastPathComponent())
        let tmpURL = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        try data.write(to: tmpURL, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmpURL.path)
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            _ = try fm.replaceItemAt(url, withItemAt: tmpURL)
        } else {
            try fm.moveItem(at: tmpURL, to: url)
        }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func encodeJSON<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(value)
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    // MARK: - Settings

    public func loadSettings() -> AppSettings {
        decodeJSON(AppSettings.self, from: settingsURL) ?? AppSettings()
    }

    public func saveSettings(_ settings: AppSettings) throws {
        try atomicWrite(encodeJSON(settings), to: settingsURL)
    }

    // MARK: - Projects

    private struct ProjectsEnvelope: Codable {
        var schemaVersion: Int = 1
        var projects: [GitHubProject]
    }

    public func loadProjects() -> [GitHubProject] {
        decodeJSON(ProjectsEnvelope.self, from: projectsURL)?.projects ?? []
    }

    public func saveProjects(_ projects: [GitHubProject]) throws {
        for project in projects {
            _ = try PathValidator.validateSlug(project.id)
            for repo in project.repos {
                _ = try PathValidator.validateRepoFullName(repo.fullName)
            }
        }
        try atomicWrite(encodeJSON(ProjectsEnvelope(projects: projects)), to: projectsURL)
    }

    // MARK: - Design Systems (.ferro-ds/ with legacy Systems/ read fallback)

    public func loadDesignSystems() -> [DesignSystemModel] {
        let fm = FileManager.default
        var byID: [String: DesignSystemModel] = [:]
        // Read legacy capitalized Systems/ first, then canonical lowercase systems/ takes precedence.
        for dir in [legacySystemsDirectoryURL, systemsDirectoryURL] {
            guard let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for url in children where url.pathExtension == "ferro-ds" {
                if let model = try? DesignSystemModel.loadBundle(from: url) {
                    byID[model.id] = model
                }
            }
        }
        return byID.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func saveDesignSystem(_ system: DesignSystemModel) throws -> String {
        let slug = try PathValidator.validateSlug(system.id)
        try ensureSecureDirectory(systemsDirectoryURL)
        let bundleURL = try PathValidator.ensureContained(
            child: systemsDirectoryURL.appendingPathComponent("\(slug).ferro-ds", isDirectory: true),
            within: systemsDirectoryURL
        )
        return try system.saveBundle(to: bundleURL)
    }

    public func deleteDesignSystem(id: String) throws {
        let slug = try PathValidator.validateSlug(id)
        let bundleURL = try PathValidator.ensureContained(
            child: systemsDirectoryURL.appendingPathComponent("\(slug).ferro-ds", isDirectory: true),
            within: systemsDirectoryURL
        )
        if FileManager.default.fileExists(atPath: bundleURL.path) {
            try FileManager.default.removeItem(at: bundleURL)
        }
    }

    public func bundleDirectoryURL(for id: String) -> URL {
        let slug = (try? PathValidator.validateSlug(id)) ?? PathValidator.slugify(id)
        return systemsDirectoryURL.appendingPathComponent("\(slug).ferro-ds", isDirectory: true)
    }

    public func listBundleFiles(for id: String) -> [BundleFileEntry] {
        let root = bundleDirectoryURL(for: id).resolvingSymlinksInPath()
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path),
              let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) else {
            return []
        }
        let rootPrefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        var out: [BundleFileEntry] = []
        for case let fileURL as URL in enumerator {
            let resolved = fileURL.resolvingSymlinksInPath()
            guard let vals = try? resolved.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  vals.isRegularFile == true else { continue }
            guard resolved.path.hasPrefix(rootPrefix) else { continue }
            let rel = String(resolved.path.dropFirst(rootPrefix.count))
            if rel.hasPrefix(".") { continue }
            out.append(BundleFileEntry(
                relativePath: rel,
                name: resolved.lastPathComponent,
                byteSize: Int64(vals.fileSize ?? 0),
                fileExtension: resolved.pathExtension.lowercased(),
                fullURL: resolved
            ))
        }
        return out.sorted { $0.relativePath.localizedCaseInsensitiveCompare($1.relativePath) == .orderedAscending }
    }

    public func copyDirectoryResources(from sourceFiles: [(sourceURL: URL, relativeDestPath: String)], intoBundle id: String) throws {
        let slug = try PathValidator.validateSlug(id)
        try ensureSecureDirectory(systemsDirectoryURL)
        let bundleRoot = try PathValidator.ensureContained(
            child: systemsDirectoryURL.appendingPathComponent("\(slug).ferro-ds", isDirectory: true),
            within: systemsDirectoryURL
        )
        try ensureSecureDirectory(bundleRoot)
        let fm = FileManager.default
        let maxFileBytes: Int64 = 15 * 1024 * 1024

        for entry in sourceFiles {
            guard fm.fileExists(atPath: entry.sourceURL.path) else { continue }
            let attrs = try? fm.attributesOfItem(atPath: entry.sourceURL.path)
            let size = (attrs?[.size] as? Int64) ?? 0
            guard size <= maxFileBytes else { continue }

            let cleanRel = entry.relativeDestPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !cleanRel.isEmpty, !cleanRel.contains("..") else { continue }
            let destURL = bundleRoot.appendingPathComponent(cleanRel)
            guard PathValidator.isContained(child: destURL, within: bundleRoot) else { continue }
            try ensureSecureDirectory(destURL.deletingLastPathComponent())
            if let data = try? Data(contentsOf: entry.sourceURL) {
                try atomicWrite(data, to: destURL)
            }
        }
    }

    // MARK: - Dead-Letter Queue

    private struct DlqEnvelope: Codable {
        var schemaVersion: Int = 1
        var items: [DeadLetterRecord]
    }

    public func loadDeadLetters() -> [DeadLetterRecord] {
        decodeJSON(DlqEnvelope.self, from: dlqURL)?.items ?? []
    }

    public func saveDeadLetters(_ items: [DeadLetterRecord]) throws {
        try atomicWrite(encodeJSON(DlqEnvelope(items: items)), to: dlqURL)
    }

    // MARK: - Asset Forge History

    private struct ForgeHistoryEnvelope: Codable {
        var schemaVersion: Int = 1
        var assetIds: [String]
    }

    public func loadForgeHistory() -> [ForgeAsset] {
        forgeAssetIDs().compactMap { id in
            guard let safeSlug = try? PathValidator.validateSlug(id) else { return nil }
            let url = forgeAssetsDirectoryURL.appendingPathComponent("\(safeSlug).json")
            return decodeJSON(ForgeAsset.self, from: url)
        }
    }

    /// Every asset in the library: first the listed ones in their order, then files that the list does not name, newest first.
    /// An earlier version kept only 100 names, and left the files of the others behind.
    private func forgeAssetIDs() -> [String] {
        let listed = decodeJSON(ForgeHistoryEnvelope.self, from: forgeHistoryURL)?.assetIds ?? []
        let known = Set(listed)
        let files = (try? FileManager.default.contentsOfDirectory(at: forgeAssetsDirectoryURL, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let forgotten: [(id: String, date: Date)] = files.compactMap { file in
            let id = file.deletingPathExtension().lastPathComponent
            guard file.pathExtension == "json", !known.contains(id) else { return nil }
            return (id, (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)
        }
        return listed + forgotten.sorted { ($0.date, $0.id) > ($1.date, $1.id) }.map(\.id)
    }

    public func saveForgeAsset(_ asset: ForgeAsset) throws {
        try writeForgeAsset(asset, first: true)
    }

    public func updateForgeAsset(_ asset: ForgeAsset) throws {
        try writeForgeAsset(asset, first: false)
    }

    /// Writes the asset's file. With `first`, or when the history does not list it yet, the asset goes to the front.
    private func writeForgeAsset(_ asset: ForgeAsset, first: Bool) throws {
        let safeID = (try? PathValidator.validateSlug(asset.id)) ?? {
            let s = PathValidator.slugify(asset.id)
            return s.isEmpty ? "asset-\(UUID().uuidString.lowercased().prefix(8))" : s
        }()
        var copy = asset
        copy.id = safeID
        try ensureSecureDirectory(forgeAssetsDirectoryURL)
        let assetURL = try PathValidator.ensureContained(
            child: forgeAssetsDirectoryURL.appendingPathComponent("\(safeID).json"),
            within: forgeAssetsDirectoryURL
        )
        var ids = forgeAssetIDs()
        try atomicWrite(encodeJSON(copy), to: assetURL)
        guard first || !ids.contains(safeID) else { return }
        ids.removeAll { $0 == safeID }
        ids.insert(safeID, at: 0)
        try atomicWrite(encodeJSON(ForgeHistoryEnvelope(assetIds: ids)), to: forgeHistoryURL)
    }

    public func deleteForgeAsset(id: String) throws {
        let safeID = try PathValidator.validateSlug(id)
        let assetURL = try PathValidator.ensureContained(
            child: forgeAssetsDirectoryURL.appendingPathComponent("\(safeID).json"),
            within: forgeAssetsDirectoryURL
        )
        if FileManager.default.fileExists(atPath: assetURL.path) {
            try FileManager.default.removeItem(at: assetURL)
        }
        let picture = assetURL.deletingPathExtension().appendingPathExtension("png")
        if FileManager.default.fileExists(atPath: picture.path) { try FileManager.default.removeItem(at: picture) }
        var ids = forgeAssetIDs()
        ids.removeAll { $0 == safeID }
        try atomicWrite(encodeJSON(ForgeHistoryEnvelope(assetIds: ids)), to: forgeHistoryURL)
    }

    // MARK: - Adherence Ratchet Baselines

    private struct AdherenceBaselinesEnvelope: Codable {
        var schemaVersion: Int = 1
        var baselines: [String: Int]
    }

    public func loadAdherenceBaselines() -> [String: Int] {
        decodeJSON(AdherenceBaselinesEnvelope.self, from: adherenceBaselinesURL)?.baselines ?? [:]
    }

    public func saveAdherenceBaselines(_ baselines: [String: Int]) throws {
        try atomicWrite(encodeJSON(AdherenceBaselinesEnvelope(baselines: baselines)), to: adherenceBaselinesURL)
    }

    // MARK: - Adaptive Wizard Sessions

    private struct WizardSessionsEnvelope: Codable {
        var schemaVersion: Int = 1
        var sessions: [WizardSession]
    }

    public func loadWizardSessions() -> [WizardSession] {
        decodeJSON(WizardSessionsEnvelope.self, from: wizardSessionsURL)?.sessions ?? []
    }

    public func saveWizardSessions(_ sessions: [WizardSession]) throws {
        try atomicWrite(encodeJSON(WizardSessionsEnvelope(sessions: sessions)), to: wizardSessionsURL)
    }

    // MARK: - Staged Repository Patches

    private struct StagedPatchesEnvelope: Codable {
        var schemaVersion: Int = 1
        var patches: [StagedRepoPatch]
    }

    public func loadStagedPatches() -> [StagedRepoPatch] {
        decodeJSON(StagedPatchesEnvelope.self, from: stagedPatchesURL)?.patches ?? []
    }

    public func saveStagedPatches(_ patches: [StagedRepoPatch]) throws {
        try atomicWrite(encodeJSON(StagedPatchesEnvelope(patches: patches)), to: stagedPatchesURL)
    }
}
