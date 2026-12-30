import Foundation

// MARK: - Discovered Local Claude Design Systems & Full-Bundle Importer

public enum DiscoveredSystemSourceKind: String, Codable, Equatable, Sendable {
    case claudePlugin = "claude_plugin"
    case workspaceRepo = "workspace_repo"
    case ferroBundle = "ferro_bundle"
    case downloadsArchive = "downloads_archive"

    public var label: String {
        switch self {
        case .claudePlugin: return "Claude Plugin"
        case .workspaceRepo: return "Workspace Repo"
        case .ferroBundle: return "Ferro Bundle"
        case .downloadsArchive: return "Downloads Archive"
        }
    }
}

public struct DiscoveredDesignSystem: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let version: String?
    public let sourceKind: DiscoveredSystemSourceKind
    public let sourceLabel: String
    public let rootPath: String
    public let summary: String
    public let tokenCountHint: Int?
    public let componentCountHint: Int?

    public init(
        id: String,
        name: String,
        version: String? = nil,
        sourceKind: DiscoveredSystemSourceKind,
        sourceLabel: String,
        rootPath: String,
        summary: String,
        tokenCountHint: Int? = nil,
        componentCountHint: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.sourceKind = sourceKind
        self.sourceLabel = sourceLabel
        self.rootPath = rootPath
        self.summary = summary
        self.tokenCountHint = tokenCountHint
        self.componentCountHint = componentCountHint
    }
}

public struct BundleResourceCopy: Sendable {
    public let sourceURL: URL
    public let relativeDestPath: String

    public init(sourceURL: URL, relativeDestPath: String) {
        self.sourceURL = sourceURL
        self.relativeDestPath = relativeDestPath
    }
}

public struct ImportedBundlePayload: Sendable {
    public var model: DesignSystemModel
    public var bundledFiles: [BundleResourceCopy]
    public var temporaryDirectoryToCleanup: URL?

    public init(
        model: DesignSystemModel,
        bundledFiles: [BundleResourceCopy] = [],
        temporaryDirectoryToCleanup: URL? = nil
    ) {
        self.model = model
        self.bundledFiles = bundledFiles
        self.temporaryDirectoryToCleanup = temporaryDirectoryToCleanup
    }
}

public protocol ClaudeDesignDiscovering: Sendable {
    func discoverAvailableSystems(linkedRepoPaths: [String]) -> [DiscoveredDesignSystem]
    func importDiscoveredSystem(_ item: DiscoveredDesignSystem, customName: String?, mode: InheritanceMode) throws -> DesignSystemModel
    func importDiscoveredPayload(_ item: DiscoveredDesignSystem, customName: String?, mode: InheritanceMode) throws -> ImportedBundlePayload
    func importHandoffFileOrArchive(from url: URL, customName: String?, mode: InheritanceMode) async throws -> DesignSystemModel
    func importHandoffPayload(from url: URL, customName: String?, mode: InheritanceMode) async throws -> ImportedBundlePayload
    func extractFromPastedContent(_ rawText: String, name: String, mode: InheritanceMode) async -> Result<DesignSystemModel, ConnectorError>
}

// MARK: - Live Implementation

public struct LiveClaudeDesignDiscoveryService: ClaudeDesignDiscovering, Sendable {
    public let claudeRootURL: URL
    public let downloadsURL: URL?
    public let processRunner: any ProcessRunning

    public init(
        claudeRootURL: URL? = nil,
        downloadsURL: URL? = nil,
        processRunner: any ProcessRunning = LiveProcessRunner()
    ) {
        self.claudeRootURL = claudeRootURL ?? URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".claude", isDirectory: true)
        if let downloadsURL {
            self.downloadsURL = downloadsURL
        } else if claudeRootURL == nil {
            self.downloadsURL = URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("Downloads", isDirectory: true)
        } else {
            self.downloadsURL = nil
        }
        self.processRunner = processRunner
    }

    // MARK: Discovery

    public func discoverAvailableSystems(linkedRepoPaths: [String]) -> [DiscoveredDesignSystem] {
        var found: [DiscoveredDesignSystem] = []
        var seenPaths = Set<String>()
        let fm = FileManager.default

        let installedURL = claudeRootURL.appendingPathComponent("plugins/installed_plugins.json")
        if let data = try? Data(contentsOf: installedURL),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let plugins = json["plugins"] as? [String: Any] {
            for (pluginKey, rawValue) in plugins.sorted(by: { $0.key < $1.key }) {
                let entries: [[String: Any]]
                if let arr = rawValue as? [[String: Any]] {
                    entries = arr
                } else if let dict = rawValue as? [String: Any] {
                    entries = [dict]
                } else {
                    continue
                }
                for entry in entries {
                    guard let installPath = entry["installPath"] as? String, !installPath.isEmpty else { continue }
                    let rootURL = URL(fileURLWithPath: installPath, isDirectory: true).resolvingSymlinksInPath()
                    guard fm.fileExists(atPath: rootURL.path), !seenPaths.contains(rootURL.path) else { continue }
                    let version = entry["version"] as? String
                    let parts = pluginKey.split(separator: "@").map(String.init)
                    let displayBase = parts.first ?? pluginKey
                    let vendorPart = parts.count > 1 ? parts[1] : nil
                    let displayName = Self.disambiguatedDisplayName(base: displayBase, vendor: vendorPart)
                    if let item = inspectDirectory(
                        rootURL: rootURL,
                        fallbackName: displayName,
                        version: version,
                        sourceKind: .claudePlugin,
                        sourceLabel: "Plugin · \(pluginKey)"
                    ) {
                        seenPaths.insert(rootURL.path)
                        found.append(item)
                    }
                }
            }
        }

        for repoPath in linkedRepoPaths where !repoPath.isEmpty {
            let repoURL = URL(fileURLWithPath: repoPath, isDirectory: true).resolvingSymlinksInPath()
            guard fm.fileExists(atPath: repoURL.path), !seenPaths.contains(repoURL.path) else { continue }
            if let item = inspectDirectory(
                rootURL: repoURL,
                fallbackName: Self.humanizeName(repoURL.lastPathComponent),
                version: nil,
                sourceKind: .workspaceRepo,
                sourceLabel: "Repo · \(repoURL.lastPathComponent)"
            ) {
                seenPaths.insert(repoURL.path)
                found.append(item)
            }
        }

        if let dlURL = downloadsURL, fm.fileExists(atPath: dlURL.path) {
            for item in discoverZipArchives(in: dlURL) where !seenPaths.contains(item.rootPath) {
                seenPaths.insert(item.rootPath)
                found.append(item)
            }
        }

        return found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func discoverZipArchives(in directory: URL) -> [DiscoveredDesignSystem] {
        let fm = FileManager.default
        let maxArchiveBytes: Int64 = 50 * 1024 * 1024
        guard let unzipBin = processRunner.resolveExecutable("unzip"),
              let entries = try? fm.contentsOfDirectory(
                  at: directory,
                  includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                  options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
              ) else {
            return []
        }

        var results: [DiscoveredDesignSystem] = []
        for zipURL in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard zipURL.pathExtension.lowercased() == "zip" else { continue }
            let vals = try? zipURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard vals?.isRegularFile == true else { continue }
            let size = Int64(vals?.fileSize ?? 0)
            guard size > 0 && size <= maxArchiveBytes else { continue }

            guard let listing = Self.listZipEntriesSync(unzipExecutable: unzipBin, zipURL: zipURL),
                  !listing.isEmpty else { continue }
            if let item = Self.classifyZipArchive(zipURL: zipURL, entries: listing) {
                results.append(item)
            }
        }
        return results
    }

    private static func listZipEntriesSync(unzipExecutable: String, zipURL: URL) -> [String]? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: unzipExecutable)
        proc.arguments = ["-Z1", zipURL.path]
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
        } catch {
            return nil
        }
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .filter { !$0.hasPrefix("__MACOSX/") && !$0.hasSuffix(".DS_Store") }
    }

    private static func classifyZipArchive(zipURL: URL, entries: [String]) -> DiscoveredDesignSystem? {
        let baseName = zipURL.deletingPathExtension().lastPathComponent
        let displayName = humanizeName(baseName)
        let slug = PathValidator.slugify(baseName)
        let id = slug.isEmpty ? "archive-system" : slug

        let hasAPITokens = entries.contains { $0.hasSuffix("api/tokens.md") }
        let previewComponents = Set(entries.compactMap { entry -> String? in
            if entry.contains("/archived/") || entry.hasPrefix("archived/") { return nil }
            let parts = entry.split(separator: "/").map(String.init)
            guard parts.count >= 3, parts.last == "preview.html",
                  let compIdx = parts.firstIndex(of: "components"),
                  compIdx + 2 < parts.count else { return nil }
            let compName = parts[compIdx + 1]
            return compName.lowercased() == "cover" ? nil : compName
        })

        if hasAPITokens || !previewComponents.isEmpty {
            let count = previewComponents.count
            let summary = count > 0
                ? "Claude Design export · \(count) components"
                : "Claude Design export (api/tokens.md)"
            return DiscoveredDesignSystem(
                id: id,
                name: displayName,
                version: nil,
                sourceKind: .downloadsArchive,
                sourceLabel: "Archive · \(zipURL.lastPathComponent)",
                rootPath: zipURL.path,
                summary: summary,
                tokenCountHint: nil,
                componentCountHint: count > 0 ? count : nil
            )
        }

        if entries.contains(where: { $0.hasSuffix("/design-system.json") || $0 == "design-system.json" }) {
            return DiscoveredDesignSystem(
                id: id,
                name: displayName,
                version: nil,
                sourceKind: .downloadsArchive,
                sourceLabel: "Archive · \(zipURL.lastPathComponent)",
                rootPath: zipURL.path,
                summary: "Ferro design system bundle"
            )
        }

        if entries.contains(where: { $0.hasSuffix("/_ds_manifest.json") || $0 == "_ds_manifest.json" }) {
            return DiscoveredDesignSystem(
                id: id,
                name: displayName,
                version: nil,
                sourceKind: .downloadsArchive,
                sourceLabel: "Archive · \(zipURL.lastPathComponent)",
                rootPath: zipURL.path,
                summary: "Design system manifest (_ds_manifest.json)"
            )
        }

        if entries.contains(where: { $0.hasSuffix("/DESIGN.md") || $0 == "DESIGN.md" }) {
            return DiscoveredDesignSystem(
                id: id,
                name: displayName,
                version: nil,
                sourceKind: .downloadsArchive,
                sourceLabel: "Archive · \(zipURL.lastPathComponent)",
                rootPath: zipURL.path,
                summary: "Design spec (DESIGN.md)"
            )
        }

        let gplCount = entries.filter { $0.lowercased().hasSuffix(".gpl") }.count
        if gplCount > 0 {
            let cssCount = entries.filter { $0.lowercased().hasSuffix(".css") }.count
            let summary = cssCount > 0
                ? "\(gplCount) palette\(gplCount == 1 ? "" : "s") · \(cssCount) CSS stud\(cssCount == 1 ? "y" : "ies")"
                : "\(gplCount) color palette\(gplCount == 1 ? "" : "s") (.gpl)"
            return DiscoveredDesignSystem(
                id: id,
                name: displayName,
                version: nil,
                sourceKind: .downloadsArchive,
                sourceLabel: "Archive · \(zipURL.lastPathComponent)",
                rootPath: zipURL.path,
                summary: summary
            )
        }

        let tokenCSSCount = entries.filter { ($0.contains("/tokens/") || $0.hasPrefix("tokens/")) && $0.lowercased().hasSuffix(".css") }.count
        if tokenCSSCount > 0 {
            return DiscoveredDesignSystem(
                id: id,
                name: displayName,
                version: nil,
                sourceKind: .downloadsArchive,
                sourceLabel: "Archive · \(zipURL.lastPathComponent)",
                rootPath: zipURL.path,
                summary: "\(tokenCSSCount) CSS token stylesheet\(tokenCSSCount == 1 ? "" : "s")"
            )
        }

        return nil
    }

    private func inspectDirectory(
        rootURL: URL,
        fallbackName: String,
        version: String?,
        sourceKind: DiscoveredSystemSourceKind,
        sourceLabel: String
    ) -> DiscoveredDesignSystem? {
        let fm = FileManager.default
        let slug = PathValidator.slugify(fallbackName)
        let id = slug.isEmpty ? "claude-system" : slug

        let ferroManifest = rootURL.appendingPathComponent("design-system.json")
        if fm.fileExists(atPath: ferroManifest.path),
           let model = try? DesignSystemModel.loadBundle(from: rootURL, verifyLock: false) {
            return DiscoveredDesignSystem(
                id: model.id,
                name: model.name,
                version: model.version,
                sourceKind: .ferroBundle,
                sourceLabel: sourceLabel,
                rootPath: rootURL.path,
                summary: "\(model.tokens.count) tokens · \(model.components.count) components",
                tokenCountHint: model.tokens.count,
                componentCountHint: model.components.count
            )
        }

        if Self.isClaudeDesignExportRoot(rootURL) {
            let comps = Self.listPreviewComponentDirs(in: rootURL).count
            return DiscoveredDesignSystem(
                id: id,
                name: fallbackName,
                version: version,
                sourceKind: sourceKind,
                sourceLabel: sourceLabel,
                rootPath: rootURL.path,
                summary: comps > 0 ? "Claude Design export · \(comps) components" : "Claude Design export",
                tokenCountHint: nil,
                componentCountHint: comps > 0 ? comps : nil
            )
        }

        let dsManifestURL = rootURL.appendingPathComponent("_ds_manifest.json")
        if fm.fileExists(atPath: dsManifestURL.path),
           let data = try? Data(contentsOf: dsManifestURL),
           let manifest = try? JSONDecoder().decode(RawDSManifest.self, from: data) {
            let tokCount = manifest.tokens?.count ?? 0
            let compCount = manifest.components?.count ?? 0
            return DiscoveredDesignSystem(
                id: id,
                name: fallbackName,
                version: version,
                sourceKind: sourceKind,
                sourceLabel: sourceLabel,
                rootPath: rootURL.path,
                summary: "\(tokCount) tokens · \(compCount) components",
                tokenCountHint: tokCount,
                componentCountHint: compCount
            )
        }

        let tokensDir = rootURL.appendingPathComponent("tokens", isDirectory: true)
        if let cssFiles = try? fm.contentsOfDirectory(at: tokensDir, includingPropertiesForKeys: nil),
           cssFiles.contains(where: { $0.pathExtension.lowercased() == "css" }) {
            let count = cssFiles.filter { $0.pathExtension.lowercased() == "css" }.count
            return DiscoveredDesignSystem(
                id: id,
                name: fallbackName,
                version: version,
                sourceKind: sourceKind,
                sourceLabel: sourceLabel,
                rootPath: rootURL.path,
                summary: "\(count) CSS token stylesheet\(count == 1 ? "" : "s")",
                tokenCountHint: nil,
                componentCountHint: nil
            )
        }

        if let designMDURL = findDesignMarkdown(in: rootURL) {
            return DiscoveredDesignSystem(
                id: id,
                name: fallbackName,
                version: version,
                sourceKind: sourceKind,
                sourceLabel: sourceLabel,
                rootPath: designMDURL.path,
                summary: "Design spec (\(designMDURL.lastPathComponent))",
                tokenCountHint: nil,
                componentCountHint: nil
            )
        }

        let gplFiles = Self.collectFiles(in: rootURL, extensions: ["gpl"], maxCount: 40)
        if !gplFiles.isEmpty {
            return DiscoveredDesignSystem(
                id: id,
                name: fallbackName,
                version: version,
                sourceKind: sourceKind,
                sourceLabel: sourceLabel,
                rootPath: rootURL.path,
                summary: "\(gplFiles.count) color palette\(gplFiles.count == 1 ? "" : "s") (.gpl)",
                tokenCountHint: nil,
                componentCountHint: nil
            )
        }

        let dtcgURL = rootURL.appendingPathComponent("tokens.dtcg.json")
        if fm.fileExists(atPath: dtcgURL.path) {
            return DiscoveredDesignSystem(
                id: id,
                name: fallbackName,
                version: version,
                sourceKind: sourceKind,
                sourceLabel: sourceLabel,
                rootPath: dtcgURL.path,
                summary: "DTCG token bundle (tokens.dtcg.json)",
                tokenCountHint: nil,
                componentCountHint: nil
            )
        }

        return nil
    }

    private func findDesignMarkdown(in rootURL: URL) -> URL? {
        let fm = FileManager.default
        let direct = rootURL.appendingPathComponent("DESIGN.md")
        if fm.fileExists(atPath: direct.path) { return direct }

        let skillsDir = rootURL.appendingPathComponent("skills", isDirectory: true)
        guard let skills = try? fm.contentsOfDirectory(at: skillsDir, includingPropertiesForKeys: nil) else {
            return nil
        }
        for skill in skills.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = skill.lastPathComponent
            if name == ".in_use" || name == "node_modules" { continue }
            let directSkill = skill.appendingPathComponent("DESIGN.md")
            if fm.fileExists(atPath: directSkill.path) { return directSkill }
            let refSkill = skill.appendingPathComponent("references/DESIGN.md")
            if fm.fileExists(atPath: refSkill.path) { return refSkill }
        }
        return nil
    }

    // MARK: Import Entrypoints

    public func importDiscoveredSystem(
        _ item: DiscoveredDesignSystem,
        customName: String?,
        mode: InheritanceMode
    ) throws -> DesignSystemModel {
        let payload = try importDiscoveredPayload(item, customName: customName, mode: mode)
        if let dir = payload.temporaryDirectoryToCleanup {
            try? FileManager.default.removeItem(at: dir)
        }
        return payload.model
    }

    public func importDiscoveredPayload(
        _ item: DiscoveredDesignSystem,
        customName: String?,
        mode: InheritanceMode
    ) throws -> ImportedBundlePayload {
        let url = URL(fileURLWithPath: item.rootPath)
        var payload: ImportedBundlePayload
        if url.pathExtension.lowercased() == "zip" {
            payload = try importZipArchiveSync(from: url, customName: customName ?? item.name, mode: mode)
        } else {
            payload = try parseURL(url: url, fallbackName: customName ?? item.name, sourceId: item.id, mode: mode)
        }
        if let version = item.version, !version.isEmpty {
            payload.model.version = version
        }
        if let customName, !customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let cleaned = customName.trimmingCharacters(in: .whitespacesAndNewlines)
            payload.model.name = cleaned
            let slug = PathValidator.slugify(cleaned)
            if !slug.isEmpty { payload.model.id = slug }
        }
        return payload
    }

    public func importHandoffFileOrArchive(
        from url: URL,
        customName: String?,
        mode: InheritanceMode
    ) async throws -> DesignSystemModel {
        let payload = try await importHandoffPayload(from: url, customName: customName, mode: mode)
        if let dir = payload.temporaryDirectoryToCleanup {
            try? FileManager.default.removeItem(at: dir)
        }
        return payload.model
    }

    public func importHandoffPayload(
        from url: URL,
        customName: String?,
        mode: InheritanceMode
    ) async throws -> ImportedBundlePayload {
        let ext = url.pathExtension.lowercased()
        if ext == "zip" {
            return try await importZipArchive(from: url, customName: customName, mode: mode)
        }
        let fallback = (customName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? Self.humanizeName(url.deletingPathExtension().lastPathComponent)
        return try parseURL(url: url, fallbackName: fallback, sourceId: url.lastPathComponent, mode: mode)
    }

    private func importZipArchiveSync(
        from zipURL: URL,
        customName: String?,
        mode: InheritanceMode
    ) throws -> ImportedBundlePayload {
        guard let unzipBin = processRunner.resolveExecutable("unzip") else {
            throw ConnectorError.importFailed("unzip utility not found on PATH.")
        }
        let fm = FileManager.default
        let tmpDir = fm.temporaryDirectory.appendingPathComponent("ferro-handoff-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var retainTempDir = false
        defer {
            if !retainTempDir { try? fm.removeItem(at: tmpDir) }
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: unzipBin)
        proc.arguments = ["-qq", "-o", zipURL.path, "-d", tmpDir.path]
        let errPipe = Pipe()
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = errPipe
        try proc.run()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            let errStr = String(decoding: errData, as: UTF8.self)
            throw ConnectorError.importFailed("Failed to extract archive: \(SecretRedactor.redact(errStr))")
        }

        return try finalizeExtractedZip(tmpDir: tmpDir, zipURL: zipURL, customName: customName, mode: mode, retainTempDir: &retainTempDir)
    }

    private func importZipArchive(
        from zipURL: URL,
        customName: String?,
        mode: InheritanceMode
    ) async throws -> ImportedBundlePayload {
        guard let unzipBin = processRunner.resolveExecutable("unzip") else {
            throw ConnectorError.importFailed("unzip utility not found on PATH.")
        }
        let fm = FileManager.default
        let tmpDir = fm.temporaryDirectory.appendingPathComponent("ferro-handoff-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var retainTempDir = false
        defer {
            if !retainTempDir { try? fm.removeItem(at: tmpDir) }
        }

        let res = await processRunner.run(
            executable: unzipBin,
            args: ["-qq", "-o", zipURL.path, "-d", tmpDir.path],
            timeoutSeconds: 30
        )
        guard res.exitCode == 0 else {
            throw ConnectorError.importFailed("Failed to extract archive: \(SecretRedactor.redact(res.stderr))")
        }

        return try finalizeExtractedZip(tmpDir: tmpDir, zipURL: zipURL, customName: customName, mode: mode, retainTempDir: &retainTempDir)
    }

    private func finalizeExtractedZip(
        tmpDir: URL,
        zipURL: URL,
        customName: String?,
        mode: InheritanceMode,
        retainTempDir: inout Bool
    ) throws -> ImportedBundlePayload {
        try Self.validateContainedEntries(in: tmpDir)
        let fm = FileManager.default
        var importRoot = tmpDir
        let topEntries = ((try? fm.contentsOfDirectory(at: tmpDir, includingPropertiesForKeys: nil)) ?? [])
            .filter { !$0.lastPathComponent.hasPrefix(".") && $0.lastPathComponent != "__MACOSX" }
        if topEntries.count == 1 {
            importRoot = topEntries[0]
        }

        let fallback = (customName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? Self.humanizeName(zipURL.deletingPathExtension().lastPathComponent)
        var payload = try parseURL(url: importRoot, fallbackName: fallback, sourceId: zipURL.lastPathComponent, mode: mode)
        if !payload.bundledFiles.isEmpty {
            retainTempDir = true
            payload.temporaryDirectoryToCleanup = tmpDir
        }
        return payload
    }

    public func extractFromPastedContent(
        _ rawText: String,
        name: String,
        mode: InheritanceMode
    ) async -> Result<DesignSystemModel, ConnectorError> {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.importFailed("Paste a DESIGN.md spec, CSS variables, HTML handoff, or DTCG JSON first."))
        }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Imported System" : name.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = PathValidator.slugify(cleanName)
        let id = slug.isEmpty ? "imported-system" : slug

        if let jsonData = trimmed.data(using: .utf8) {
            if let decoded = try? JSONDecoder().decode(DesignSystemModel.self, from: jsonData) {
                var model = decoded
                model.name = cleanName
                model.id = id
                model.origin = Self.claudeOrigin(sourceId: "pasted-json", sourceName: cleanName, mode: mode)
                return .success(model)
            }
            if let dtcg = parseDTCGData(jsonData, id: id, name: cleanName, sourceId: "pasted-dtcg", mode: mode) {
                return .success(dtcg)
            }
        }

        if trimmed.hasPrefix("GIMP Palette") {
            let gplModel = parseGPLText(trimmed, id: id, name: cleanName, sourceId: "pasted-gpl", mode: mode)
            if !gplModel.tokens.isEmpty { return .success(gplModel) }
        }

        let cssModel = parseCSSTokens(trimmed, id: id, name: cleanName, sourceId: "pasted-css", mode: mode)
        if cssModel.tokens.count >= 3 {
            return .success(cssModel)
        }

        let mdModel = parseDesignMarkdown(trimmed, id: id, name: cleanName, sourceId: "pasted-markdown", mode: mode, siblingRootURL: nil).model
        if mdModel.tokens.count >= 3 {
            return .success(mdModel)
        }

        if let claudeBin = processRunner.resolveExecutable("claude") {
            let prompt = """
            Extract a structured design system JSON object from the pasted handoff below.
            Return ONLY raw JSON (no markdown fences, no commentary):
            {"principles":["..."],"tokens":[{"tier":"semantic","name":"color.canvas","dtcgType":"color","value":"#0b0d12"}],"typeScale":[{"role":"Body","family":"System UI","sizePx":14,"weight":400,"lineHeightPct":150}],"components":[{"name":"Button","tierLabel":"atom","states":["default","hover","focus","disabled"],"collapsePx":260,"roleContract":"button"}]}
            Always include semantic tokens color.canvas, color.surface, color.text.primary, and color.accent as hex colors.

            Pasted content:
            \(trimmed.prefix(24000))
            """
            let res = await processRunner.run(
                executable: claudeBin,
                args: ["-p", "--no-session-persistence", "--tools", "", "--model", "sonnet"],
                stdinData: Data(prompt.utf8),
                cwd: nil,
                timeoutSeconds: 45
            )
            if res.exitCode == 0,
               let jsonStr = LiveHarnessAssetGenerator.extractOutermostJSONObject(from: res.stdout),
               let data = jsonStr.data(using: .utf8),
               let extracted = try? JSONDecoder().decode(RawExtractedSystem.self, from: data),
               !(extracted.tokens ?? []).isEmpty {
                let tokens = (extracted.tokens ?? []).map {
                    DesignToken(
                        tier: TokenTier(rawValue: ($0.tier ?? "semantic").lowercased()) ?? .semantic,
                        name: $0.name,
                        dtcgType: $0.dtcgType ?? "color",
                        value: $0.value
                    )
                }
                let canvasHex = tokens.first(where: { $0.name == "color.canvas" })?.value ?? "#0b0d12"
                let isLight = PaletteRGB(hex: canvasHex).relativeLuminance > 0.5
                let comps = (extracted.components ?? Self.defaultCoreComponents()).map { spec -> ComponentSpec in
                    var c = spec
                    if c.ferroUIControlId.isEmpty {
                        c.ferroUIControlId = FerroUIControlMapper.controlId(for: c)
                    }
                    return c
                }
                return .success(DesignSystemModel(
                    id: id,
                    name: cleanName,
                    version: "0.1.0",
                    defaultTheme: isLight ? "ferro-light" : "ferro",
                    principles: extracted.principles ?? [],
                    tokens: tokens,
                    typeScale: extracted.typeScale ?? [TypeScaleEntry(role: "Body", family: "System UI", sizePx: 14, weight: 400, lineHeightPct: 150)],
                    components: comps,
                    origin: Self.claudeOrigin(sourceId: "pasted-handoff", sourceName: cleanName, mode: mode)
                ))
            }
        }

        if !cssModel.tokens.isEmpty { return .success(cssModel) }
        if !mdModel.tokens.isEmpty { return .success(mdModel) }
        return .failure(.importFailed("Could not extract design tokens from pasted content."))
    }

    // MARK: URL Dispatcher

    private func parseURL(url: URL, fallbackName: String, sourceId: String, mode: InheritanceMode) throws -> ImportedBundlePayload {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw ConnectorError.importFailed("Path not found: \(url.lastPathComponent)")
        }

        let slug = PathValidator.slugify(fallbackName)
        let id = slug.isEmpty ? "claude-system" : slug

        if isDir.boolValue {
            if fm.fileExists(atPath: url.appendingPathComponent("design-system.json").path) {
                var model = try DesignSystemModel.loadBundle(from: url, verifyLock: false)
                model.origin = Self.claudeOrigin(sourceId: sourceId, sourceName: model.name, mode: mode)
                return ImportedBundlePayload(model: model, bundledFiles: [])
            }
            if Self.isClaudeDesignExportRoot(url) {
                return try parseClaudeDesignExport(rootURL: url, id: id, name: fallbackName, sourceId: sourceId, mode: mode)
            }
            if fm.fileExists(atPath: url.appendingPathComponent("_ds_manifest.json").path) {
                return try parseDSManifestBundle(rootURL: url, id: id, name: fallbackName, sourceId: sourceId, mode: mode)
            }
            let gplFiles = Self.collectFiles(in: url, extensions: ["gpl"], maxCount: 40)
            if !gplFiles.isEmpty {
                return try parsePaletteAndCSSStudyBundle(rootURL: url, gplFiles: gplFiles, id: id, name: fallbackName, sourceId: sourceId, mode: mode)
            }
            let tokensDir = url.appendingPathComponent("tokens", isDirectory: true)
            if let files = try? fm.contentsOfDirectory(at: tokensDir, includingPropertiesForKeys: nil) {
                let cssFiles = files.filter { $0.pathExtension.lowercased() == "css" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
                if !cssFiles.isEmpty {
                    let combined = cssFiles.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
                    let model = parseCSSTokens(combined, id: id, name: fallbackName, sourceId: sourceId, mode: mode)
                    let copies = cssFiles.map { BundleResourceCopy(sourceURL: $0, relativeDestPath: "tokens/\($0.lastPathComponent)") }
                    if !model.tokens.isEmpty { return ImportedBundlePayload(model: model, bundledFiles: copies) }
                }
            }
            if let mdURL = findDesignMarkdown(in: url),
               let mdText = try? String(contentsOf: mdURL, encoding: .utf8) {
                return parseDesignMarkdown(mdText, id: id, name: fallbackName, sourceId: sourceId, mode: mode, siblingRootURL: url)
            }
            let dtcgURL = url.appendingPathComponent("tokens.dtcg.json")
            if let data = try? Data(contentsOf: dtcgURL),
               let model = parseDTCGData(data, id: id, name: fallbackName, sourceId: sourceId, mode: mode) {
                return ImportedBundlePayload(model: model, bundledFiles: [BundleResourceCopy(sourceURL: dtcgURL, relativeDestPath: "tokens.dtcg.json")])
            }
            throw ConnectorError.importFailed("No supported design system files found in \(url.lastPathComponent).")
        }

        let ext = url.pathExtension.lowercased()
        let data = try Data(contentsOf: url)
        let text = String(decoding: data, as: UTF8.self)

        if ext == "json" {
            if let decoded = try? JSONDecoder().decode(DesignSystemModel.self, from: data) {
                var model = decoded
                model.origin = Self.claudeOrigin(sourceId: sourceId, sourceName: model.name, mode: mode)
                return ImportedBundlePayload(model: model, bundledFiles: [])
            }
            if let dtcg = parseDTCGData(data, id: id, name: fallbackName, sourceId: sourceId, mode: mode) {
                return ImportedBundlePayload(model: dtcg, bundledFiles: [BundleResourceCopy(sourceURL: url, relativeDestPath: "tokens.dtcg.json")])
            }
            if url.lastPathComponent == "_ds_manifest.json" {
                return try parseDSManifestBundle(rootURL: url.deletingLastPathComponent(), id: id, name: fallbackName, sourceId: sourceId, mode: mode)
            }
            throw ConnectorError.importFailed("JSON file does not match Ferro or DTCG token schema.")
        }
        if ext == "gpl" {
            let model = parseGPLText(text, id: id, name: fallbackName, sourceId: sourceId, mode: mode)
            return ImportedBundlePayload(model: model, bundledFiles: [BundleResourceCopy(sourceURL: url, relativeDestPath: "source/\(url.lastPathComponent)")])
        }
        if ext == "md" || ext == "markdown" {
            let siblingRoot = Self.inferPluginRoot(fromDesignMD: url)
            var payload = parseDesignMarkdown(text, id: id, name: fallbackName, sourceId: sourceId, mode: mode, siblingRootURL: siblingRoot)
            payload.bundledFiles.append(BundleResourceCopy(sourceURL: url, relativeDestPath: "source/\(url.lastPathComponent)"))
            return payload
        }
        if ext == "css" || ext == "html" || ext == "htm" {
            let model = parseCSSTokens(text, id: id, name: fallbackName, sourceId: sourceId, mode: mode)
            return ImportedBundlePayload(model: model, bundledFiles: [BundleResourceCopy(sourceURL: url, relativeDestPath: "source/\(url.lastPathComponent)")])
        }
        throw ConnectorError.importFailed("Unsupported file type '.\(ext)'. Use .zip, .ferro-ds, .json, .gpl, .css, .html, or .md.")
    }

    // MARK: Format 1 — Full claude.ai/design Export (api/tokens.md + README.md + Motion.md + components/*/preview.html)

    private static func isClaudeDesignExportRoot(_ rootURL: URL) -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: rootURL.appendingPathComponent("api/tokens.md").path) {
            return true
        }
        return !listPreviewComponentDirs(in: rootURL).isEmpty
    }

    private static func listPreviewComponentDirs(in rootURL: URL) -> [URL] {
        let fm = FileManager.default
        let compsDir = rootURL.appendingPathComponent("components", isDirectory: true)
        guard let children = try? fm.contentsOfDirectory(
            at: compsDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return children.filter { url in
            let vals = try? url.resourceValues(forKeys: [.isDirectoryKey])
            guard vals?.isDirectory == true else { return false }
            let name = url.lastPathComponent.lowercased()
            if name == "archived" { return false }
            return fm.fileExists(atPath: url.appendingPathComponent("preview.html").path)
        }.sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    private func parseClaudeDesignExport(
        rootURL: URL,
        id: String,
        name: String,
        sourceId: String,
        mode: InheritanceMode
    ) throws -> ImportedBundlePayload {
        let fm = FileManager.default
        var tokens: [DesignToken] = []
        var lightOverrides: [String: String] = [:]
        var lightShadowOverrides: [String: String] = [:]
        var darkOverrides: [String: String] = [:]
        var typeScale: [TypeScaleEntry] = []
        var fontFamilies: [String: String] = [:]
        var seenTokenNames = Set<String>()
        var squareFromRadiusPolicy = false
        var tokensDocIsLightFirst = false

        let apiTokensURL = rootURL.appendingPathComponent("api/tokens.md")
        if let tokensMD = try? String(contentsOf: apiTokensURL, encoding: .utf8) {
            let parsed = Self.parseAPITokensMarkdown(tokensMD)
            tokens = parsed.tokens
            lightOverrides = parsed.lightTokenOverrides
            lightShadowOverrides = parsed.lightShadowOverrides
            darkOverrides = parsed.darkTokenOverrides
            typeScale = parsed.typeScale
            fontFamilies = parsed.fontFamilies
            squareFromRadiusPolicy = parsed.prefersSquarePolicy
            tokensDocIsLightFirst = parsed.isLightFirst
            seenTokenNames = Set(tokens.map(\.name))
        }

        // Propagate canonical semantic aliases with exact dark & light values
        let canonicalColorAliases: [(name: String, candidates: [String])] = [
            ("color.canvas.deep", ["bg.000", "surface.subtle", "canvas.deep"]),
            ("color.canvas", ["bg.100", "bg.canvas", "surface.page", "bg.000"]),
            ("color.surface", ["bg.200", "bg.surface", "surface.card"]),
            ("color.elevated", ["bg.300", "bg.elevated", "surface.elevated"]),
            ("color.overlay", ["bg.400", "surface.overlay"]),
            ("color.border.subtle", ["line.100", "border.subtle"]),
            ("color.border", ["line.200", "border.default", "border"]),
            ("color.border.strong", ["line.300", "border.strong"]),
            ("color.text.primary", ["text.100", "text.primary", "text.heading"]),
            ("color.text.secondary", ["text.200", "text.secondary", "text.body"]),
            ("color.text.muted", ["text.300", "text.muted"]),
            ("color.accent", ["accent", "brand.primary", "primary"]),
            ("color.on.accent", ["on.accent", "text.on.brand", "accent.fg"]),
            ("color.accent.text", ["accent.text", "text.link"]),
            ("color.accent.soft", ["accent.soft", "brand.tint"]),
            ("color.accent.hover", ["accent.hover", "brand.primary.hover"]),
            ("color.signal", ["signal", "focus.ring"]),
            ("color.signal.soft", ["signal.soft"]),
            ("color.signal.node", ["signal.node", "signal"]),
            ("color.node.ring", ["node.ring", "signal.node"]),
            ("color.focus.ring", ["focus.ring", "signal"]),
            ("color.success", ["success"]),
            ("color.warning", ["warning"]),
            ("color.danger", ["rose", "danger", "error"]),
            ("color.info", ["info"])
        ]

        for alias in canonicalColorAliases where !seenTokenNames.contains(alias.name) {
            guard let source = alias.candidates.compactMap({ cand in
                tokens.first(where: { $0.name == cand })
            }).first else { continue }
            seenTokenNames.insert(alias.name)
            tokens.append(DesignToken(
                tier: .semantic,
                name: alias.name,
                dtcgType: "color",
                value: source.value,
                usage: source.usage,
                cssVar: source.cssVar,
                group: "Semantic Aliases"
            ))
            if let lv = lightOverrides[source.name] {
                lightOverrides[alias.name] = lv
            }
            if let dv = darkOverrides[source.name] {
                darkOverrides[alias.name] = dv
            }
        }

        // Derive explicit radius.control / radius.panel = 0px if document radius policy declares square default
        if squareFromRadiusPolicy {
            if !seenTokenNames.contains("radius.control") {
                tokens.append(DesignToken(
                    tier: .primitive,
                    name: "radius.control",
                    dtcgType: "radius",
                    value: "0px",
                    usage: "Square default declared in Radius section.",
                    cssVar: "--radius-control",
                    group: "Radius"
                ))
                seenTokenNames.insert("radius.control")
            }
            if !seenTokenNames.contains("radius.panel") {
                tokens.append(DesignToken(
                    tier: .primitive,
                    name: "radius.panel",
                    dtcgType: "radius",
                    value: "0px",
                    usage: "Square default declared in Radius section.",
                    cssVar: "--radius-panel",
                    group: "Radius"
                ))
                seenTokenNames.insert("radius.panel")
            }
        }

        Self.ensureMotionAndRadiusBaseline(tokens: &tokens, squareControls: squareFromRadiusPolicy)

        // README.md generic parsing
        var overview = ""
        var tagline = ""
        var atAGlance: [DesignAtAGlanceRow] = []
        var principles: [String] = []
        var voiceGuidelines: [String] = []
        var themesNotes: [String] = []
        let readmeURL = ["README.md", "readme.md"]
            .map { rootURL.appendingPathComponent($0) }
            .first { fm.fileExists(atPath: $0.path) }
        if let readmeURL, let readmeText = try? String(contentsOf: readmeURL, encoding: .utf8) {
            let parsed = Self.parseReadmeMarkdown(readmeText)
            overview = parsed.overview
            tagline = parsed.tagline
            atAGlance = parsed.atAGlance
            principles = parsed.principles
            voiceGuidelines = parsed.voiceGuidelines
            themesNotes = parsed.themesNotes
        }

        // Motion.md generic parsing
        var motionRules: [String] = []
        var motionEffects: [DesignMotionEffect] = []
        let motionURL = rootURL.appendingPathComponent("Motion.md")
        if fm.fileExists(atPath: motionURL.path),
           let motionText = try? String(contentsOf: motionURL, encoding: .utf8) {
            let parsed = Self.parseMotionMarkdown(motionText)
            motionRules = parsed.rules
            motionEffects = parsed.effects
        }

        // Components from components/<Name>/preview.html + api/components/<Name>.md
        var components: [ComponentSpec] = []
        var coverArtRelativePath: String? = nil
        let compDirs = Self.listPreviewComponentDirs(in: rootURL)
        for compDir in compDirs {
            let compName = compDir.lastPathComponent
            let previewURL = compDir.appendingPathComponent("preview.html")
            let relPreview = "components/\(compName)/preview.html"
            let previewHead = (try? String(contentsOf: previewURL, encoding: .utf8)).map { String($0.prefix(1024)) } ?? ""
            let cardMeta = Self.parseDSCardComment(in: previewHead)

            if compName.lowercased() == "cover" {
                coverArtRelativePath = relPreview
                continue
            }

            let apiDocURL = rootURL.appendingPathComponent("api/components/\(compName).md")
            let apiSummary = (try? String(contentsOf: apiDocURL, encoding: .utf8)).flatMap { Self.extractAPIComponentSummary($0) }
            let group = cardMeta.group ?? apiSummary?.group ?? "Core"
            let summary = apiSummary?.summary ?? ""
            let tierLabel = Self.inferComponentTier(name: compName, group: group)
            let ferroCtrl = FerroUIControlMapper.controlId(forName: compName, group: group, roleContract: compName.lowercased())

            components.append(ComponentSpec(
                name: compName,
                tierLabel: tierLabel,
                states: ["default", "hover", "focus", "disabled"],
                collapsePx: tierLabel == "organism" ? 480 : (tierLabel == "atom" ? 240 : 320),
                roleContract: compName.lowercased(),
                group: group,
                summary: summary,
                ferroUIControlId: ferroCtrl,
                previewRelativePath: relPreview,
                cardHeight: cardMeta.height,
                cardWidth: cardMeta.width
            ))
        }
        // Check Cover/preview.html explicitly (since listPreviewComponentDirs includes Cover)
        let coverPreview = rootURL.appendingPathComponent("components/Cover/preview.html")
        if fm.fileExists(atPath: coverPreview.path) {
            coverArtRelativePath = "components/Cover/preview.html"
        }

        // Bundle ALL top-level docs + api/** + assets/** + components/** respecting PathValidator & 15 MB cap
        var bundledFiles: [BundleResourceCopy] = []
        var seenRelPaths = Set<String>()
        func addCopy(source: URL, rel: String) {
            guard PathValidator.isContained(child: source, within: rootURL) else { return }
            let clean = rel.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !clean.isEmpty, !clean.contains(".."), !seenRelPaths.contains(clean) else { return }
            let attrs = try? fm.attributesOfItem(atPath: source.path)
            let size = (attrs?[.size] as? Int64) ?? 0
            guard size <= 15 * 1024 * 1024 else { return }
            seenRelPaths.insert(clean)
            bundledFiles.append(BundleResourceCopy(sourceURL: source, relativeDestPath: clean))
        }

        for topFile in ["README.md", "readme.md", "Motion.md", "Proposed changes.md"] {
            let fURL = rootURL.appendingPathComponent(topFile)
            if fm.fileExists(atPath: fURL.path) {
                addCopy(source: fURL, rel: topFile)
            }
        }
        for subDir in ["api", "assets", "components"] {
            let dirURL = rootURL.appendingPathComponent(subDir, isDirectory: true)
            guard fm.fileExists(atPath: dirURL.path),
                  let enumerator = fm.enumerator(at: dirURL, includingPropertiesForKeys: [.isRegularFileKey]) else { continue }
            let rootPrefix = rootURL.resolvingSymlinksInPath().path
            let prefix = rootPrefix.hasSuffix("/") ? rootPrefix : rootPrefix + "/"
            for case let fileURL as URL in enumerator {
                let resolved = fileURL.resolvingSymlinksInPath()
                let vals = try? resolved.resourceValues(forKeys: [.isRegularFileKey])
                guard vals?.isRegularFile == true else { continue }
                guard resolved.path.hasPrefix(prefix) else { continue }
                let rel = String(resolved.path.dropFirst(prefix.count))
                if rel.hasPrefix(".") || rel.contains("/.DS_Store") || rel.contains("/archived/") { continue }
                addCopy(source: resolved, rel: rel)
            }
        }

        // Visual assets catalog from bundled assets/**
        let imageExts: Set<String> = ["svg", "png", "jpg", "jpeg", "webp"]
        var assets: [DesignAssetEntry] = []
        var seenAssetIDs = Set<String>()
        for copy in bundledFiles {
            guard copy.relativeDestPath.hasPrefix("assets/") else { continue }
            let ext = copy.sourceURL.pathExtension.lowercased()
            guard imageExts.contains(ext) else { continue }
            let fileName = copy.sourceURL.lastPathComponent
            let rawID = PathValidator.slugify(copy.relativeDestPath)
            let entryID = rawID.isEmpty ? UUID().uuidString : rawID
            guard !seenAssetIDs.contains(entryID) else { continue }
            seenAssetIDs.insert(entryID)
            let mime = Self.mimeType(forExtension: ext)
            let lowerName = fileName.lowercased()
            let cat = (lowerName.contains("icon") || lowerName.contains("logo") || lowerName.contains("symbol") || lowerName.contains("horizontal")) ? "logo" : "brand"
            assets.append(DesignAssetEntry(
                id: entryID,
                name: fileName,
                relativePath: copy.relativeDestPath,
                mimeType: mime,
                category: cat
            ))
        }

        if overview.isEmpty {
            overview = "\(name) imported with \(tokens.count) tokens, \(components.count) components, and \(assets.count) assets."
        }
        if tagline.isEmpty {
            tagline = Self.firstSentence(from: overview)
        }
        if themesNotes.isEmpty && (!lightOverrides.isEmpty || !darkOverrides.isEmpty) {
            themesNotes = [
                tokensDocIsLightFirst
                    ? "Light is the default theme; Dark overrides are preserved under the same token names."
                    : "Dark is the default theme; Light overrides are preserved under the same token names."
            ]
        }

        let canvasHex = tokens.first(where: { $0.name == "color.canvas" })?.value ?? "#0b0d12"
        let isLight = tokensDocIsLightFirst || PaletteRGB(hex: canvasHex).relativeLuminance > 0.5

        let model = DesignSystemModel(
            id: id,
            name: name,
            version: "1.0.0",
            defaultTheme: isLight ? "ferro-light" : "ferro",
            tagline: tagline,
            overview: overview,
            atAGlance: atAGlance,
            themesNotes: themesNotes,
            voiceGuidelines: voiceGuidelines,
            principles: principles,
            motionRules: motionRules,
            motionEffects: motionEffects,
            fontFamilies: fontFamilies,
            tokens: tokens,
            lightTokenOverrides: lightOverrides,
            lightShadowOverrides: lightShadowOverrides,
            darkTokenOverrides: darkOverrides,
            typeScale: typeScale.isEmpty ? [TypeScaleEntry(role: "Body", family: "System UI", sizePx: 14, weight: 400, lineHeightPct: 150)] : typeScale,
            components: components,
            assets: assets,
            coverArtRelativePath: coverArtRelativePath,
            origin: Self.claudeOrigin(sourceId: sourceId, sourceName: name, mode: mode)
        )
        return ImportedBundlePayload(model: model, bundledFiles: bundledFiles)
    }

    private struct ParsedAPITokens {
        var tokens: [DesignToken] = []
        var lightTokenOverrides: [String: String] = [:]
        var lightShadowOverrides: [String: String] = [:]
        var darkTokenOverrides: [String: String] = [:]
        var typeScale: [TypeScaleEntry] = []
        var fontFamilies: [String: String] = [:]
        var prefersSquarePolicy: Bool = false
        var isLightFirst: Bool = false
    }

    private static func parseAPITokensMarkdown(_ markdown: String) -> ParsedAPITokens {
        var result = ParsedAPITokens()
        var seenTokens = Set<String>()
        var currentH2 = ""
        var currentH3 = ""
        var tableHeaders: [String] = []
        var inCodeFence = false
        var familyStacks: [String: String] = [:]
        var pendingTypeRows: [(role: String, cssVar: String, sizeSpec: String, weightStr: String, familyKey: String, usage: String)] = []

        func cleanBackticks(_ s: String) -> String {
            s.trimmingCharacters(in: CharacterSet(charactersIn: "` "))
        }

        func addToken(_ tok: DesignToken, lightVal: String? = nil, darkVal: String? = nil) {
            if !seenTokens.contains(tok.name) {
                seenTokens.insert(tok.name)
                result.tokens.append(tok)
            }
            if let lightVal, !lightVal.isEmpty {
                result.lightTokenOverrides[tok.name] = lightVal
                if tok.dtcgType == "shadow" {
                    result.lightShadowOverrides[tok.name] = lightVal
                }
            }
            if let darkVal, !darkVal.isEmpty {
                result.darkTokenOverrides[tok.name] = darkVal
            }
        }

        func dtcgType(forSection section: String, name: String, value: String) -> String {
            let s = section.lowercased()
            if s.contains("color") { return "color" }
            if s.contains("spacing") { return "spacing" }
            if s.contains("radius") { return "radius" }
            if s.contains("shadow") { return "shadow" }
            if s.contains("duration") { return "duration" }
            if s.contains("easing") { return "cubicBezier" }
            if s.contains("font size") { return "fontSize" }
            if s.contains("leading") { return "lineHeight" }
            if s.contains("tracking") { return "letterSpacing" }
            if s.contains("weight") { return "fontWeight" }
            if s.contains("border") { return "borderWidth" }
            if s.contains("z index") || s.contains("z-index") { return "zIndex" }
            if s.contains("layout") || s.contains("size") || s.contains("motion distance") { return "dimension" }
            return classifyTokenType(rawName: name, value: value, kindHint: nil, definedIn: section)
        }

        func groupLabel(forSection section: String) -> String {
            if let dotIdx = section.firstIndex(of: "·") {
                return section[section.index(after: dotIdx)...].trimmingCharacters(in: .whitespaces)
            }
            return section.trimmingCharacters(in: .whitespaces)
        }

        for rawLine in markdown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                inCodeFence.toggle()
                tableHeaders = []
                continue
            }
            if inCodeFence { continue }
            if line.isEmpty {
                tableHeaders = []
                continue
            }

            if line.hasPrefix("## ") {
                currentH2 = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                currentH3 = ""
                tableHeaders = []
                continue
            }
            if line.hasPrefix("### ") {
                currentH3 = String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                tableHeaders = []
                continue
            }

            if currentH2.lowercased().contains("radius") {
                let low = line.lowercased()
                if low.contains("square by default") || low.contains("corners are square") || low.contains("square corners") || low.contains("square surfaces") {
                    result.prefersSquarePolicy = true
                }
            }

            guard line.hasPrefix("|") else {
                tableHeaders = []
                continue
            }

            let cols = splitMarkdownTableRow(line)
            guard !cols.isEmpty else { continue }
            if cols.allSatisfy({ $0.allSatisfy({ $0 == "-" || $0 == ":" || $0 == " " }) }) {
                continue
            }

            if tableHeaders.isEmpty {
                tableHeaders = cols.map { $0.lowercased() }
                continue
            }

            let h2Low = currentH2.lowercased()
            let h3Low = currentH3.lowercased()

            // Type -> Families table
            if h2Low == "type" && h3Low.contains("famil") && cols.count >= 3 {
                let key = cleanBackticks(cols[0]).lowercased()
                let stack = cleanBackticks(cols[2])
                if !key.isEmpty && !stack.isEmpty {
                    result.fontFamilies[key] = stack
                    let primary = stack.split(separator: ",").first.map {
                        String($0).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                    } ?? stack
                    familyStacks[key] = primary
                }
                continue
            }

            // Type -> Styles table
            if h2Low == "type" && h3Low.contains("style") && cols.count >= 5 {
                let role = cleanBackticks(cols[0])
                let cssCol = cols[1]
                let cssVar = extractFirstRegexMatch(#"--[A-Za-z0-9_-]+"#, in: cssCol) ?? ""
                let sizeSpec = cols[2]
                let weightStr = cols[3]
                let familyKey = cleanBackticks(cols[4]).lowercased()
                let usage = cols.count >= 6 ? cols[5] : ""
                pendingTypeRows.append((role, cssVar, sizeSpec, weightStr, familyKey, usage))
                continue
            }

            // Color ramp table: | ramp | step and value (dark) | step and value (light) |
            if h2Low.contains("color"), tableHeaders.first == "ramp", cols.count >= 3 {
                let rampPattern = cleanBackticks(cols[0]) // e.g. --line-*
                let basePrefix = rampPattern
                    .replacingOccurrences(of: "-*", with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                let darkIdx = tableHeaders.firstIndex(where: { $0.contains("dark") }) ?? 1
                let lightIdx = tableHeaders.firstIndex(where: { $0.contains("light") }) ?? 2
                let darkSteps = parseRampSteps(cols.indices.contains(darkIdx) ? cols[darkIdx] : "")
                let lightSteps = parseRampSteps(cols.indices.contains(lightIdx) ? cols[lightIdx] : "")
                var lightMap: [String: String] = [:]
                for (step, val) in lightSteps { lightMap[step] = val }
                for (step, val) in darkSteps {
                    let cssVar = "--\(basePrefix)-\(step)"
                    let tokName = "\(basePrefix).\(step)"
                    let lv = lightMap[step]
                    addToken(
                        DesignToken(tier: .primitive, name: tokName, dtcgType: "color", value: val, usage: "Ramp step \(step) of \(rampPattern)", cssVar: cssVar, group: "Ramp"),
                        lightVal: lv
                    )
                }
                continue
            }

            // Standard Color tables: | token | dark | light | usage? |
            if h2Low.contains("color"), let tokRaw = cols.first {
                let cssVar = cleanBackticks(tokRaw)
                guard cssVar.hasPrefix("--") else { continue }
                let tokName = cssVar.trimmingCharacters(in: CharacterSet(charactersIn: "-")).replacingOccurrences(of: "-", with: ".")
                let darkIdx = tableHeaders.firstIndex(where: { $0.contains("dark") })
                let lightIdx = tableHeaders.firstIndex(where: { $0.contains("light") })
                let usageIdx = tableHeaders.firstIndex(where: { $0.contains("usage") })
                let usage = usageIdx.flatMap { cols.indices.contains($0) ? cols[$0] : nil } ?? ""
                let darkVal = darkIdx.flatMap { cols.indices.contains($0) ? cleanBackticks(cols[$0]) : nil } ?? ""
                let lightVal = lightIdx.flatMap { cols.indices.contains($0) ? cleanBackticks(cols[$0]) : nil } ?? ""

                if let dIdx = darkIdx, let lIdx = lightIdx, lIdx < dIdx {
                    result.isLightFirst = true
                }

                let tier: TokenTier = (h2Low.contains("fills") || h2Low.contains("text")) ? .semantic : .primitive
                let grp = groupLabel(forSection: currentH2)

                if result.isLightFirst {
                    let baseVal = lightVal.isEmpty ? darkVal : lightVal
                    addToken(
                        DesignToken(tier: tier, name: tokName, dtcgType: "color", value: baseVal, usage: usage, cssVar: cssVar, group: grp),
                        darkVal: darkVal.isEmpty ? nil : darkVal
                    )
                } else {
                    let baseVal = darkVal.isEmpty ? lightVal : darkVal
                    addToken(
                        DesignToken(tier: tier, name: tokName, dtcgType: "color", value: baseVal, usage: usage, cssVar: cssVar, group: grp),
                        lightVal: lightVal.isEmpty ? nil : lightVal
                    )
                }
                continue
            }

            // General token tables: | token | value | usage? |
            if cols.count >= 2 {
                let cssVar = cleanBackticks(cols[0])
                guard cssVar.hasPrefix("--") else { continue }
                let tokName = cssVar.trimmingCharacters(in: CharacterSet(charactersIn: "-")).replacingOccurrences(of: "-", with: ".")
                let rawVal = cleanBackticks(cols[1])
                let usageIdx = tableHeaders.firstIndex(where: { $0.contains("usage") }) ?? (cols.count >= 3 ? 2 : -1)
                let usage = (usageIdx >= 0 && cols.indices.contains(usageIdx)) ? cols[usageIdx] : ""
                let tType = dtcgType(forSection: currentH2, name: cssVar, value: rawVal)
                let grp = groupLabel(forSection: currentH2)

                // Split dual-theme values like `0 12px ... · light: 0 12px ...`
                var baseValue = rawVal
                var lightSplit: String? = nil
                if let splitRange = rawVal.range(of: "· light:", options: .caseInsensitive) {
                    baseValue = rawVal[..<splitRange.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                    lightSplit = rawVal[splitRange.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                } else if let splitRange = rawVal.range(of: "·light:", options: .caseInsensitive) {
                    baseValue = rawVal[..<splitRange.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                    lightSplit = rawVal[splitRange.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                }

                addToken(
                    DesignToken(tier: .primitive, name: tokName, dtcgType: tType, value: baseValue, usage: usage, cssVar: cssVar, group: grp),
                    lightVal: lightSplit
                )
            }
        }

        // Resolve pending type scale rows against parsed font families
        for row in pendingTypeRows {
            let sizePx = extractFirstInt(pattern: #"(\d+)\s*px"#, in: row.sizeSpec) ?? 14
            let lineHeightPct = parseLineHeightPct(from: row.sizeSpec, sizePx: sizePx)
            let tracking = extractFirstRegexMatch(#"letter-spacing\s+(-?[0-9.]+(?:em|px|rem))"#, in: row.sizeSpec, group: 1) ?? ""
            let weight = Int(row.weightStr.trimmingCharacters(in: .whitespaces)) ?? 400
            let family = familyStacks[row.familyKey] ?? (row.familyKey.isEmpty ? "System UI" : row.familyKey.capitalized)
            let isUpper = row.usage.contains("UPPERCASE")
            result.typeScale.append(TypeScaleEntry(
                role: row.role,
                family: family,
                sizePx: sizePx,
                weight: weight,
                lineHeightPct: lineHeightPct,
                cssVar: row.cssVar,
                tracking: tracking,
                usage: row.usage,
                isUppercase: isUpper,
                fontCategory: row.familyKey.isEmpty ? "sans" : row.familyKey
            ))
        }

        return result
    }

    private struct ParsedReadme {
        var overview: String = ""
        var tagline: String = ""
        var atAGlance: [DesignAtAGlanceRow] = []
        var principles: [String] = []
        var voiceGuidelines: [String] = []
        var themesNotes: [String] = []
    }

    private static func parseReadmeMarkdown(_ text: String) -> ParsedReadme {
        var out = ParsedReadme()
        var section = ""
        var overviewParagraphs: [String] = []
        var inCodeFence = false

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                inCodeFence.toggle()
                continue
            }
            if inCodeFence || line.isEmpty { continue }
            if line.hasPrefix("## ") {
                section = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces).lowercased()
                continue
            }
            if line.hasPrefix("# ") { continue }

            let cleaned = stripMarkdownFormatting(line)

            if section.isEmpty && !line.hasPrefix("|") && !line.hasPrefix("-") && !line.hasPrefix("*") && overviewParagraphs.count < 2 && cleaned.count > 25 {
                overviewParagraphs.append(cleaned)
                continue
            }

            if section.contains("at a glance") && line.hasPrefix("|") {
                let cols = splitMarkdownTableRow(line)
                if cols.count >= 2,
                   !cols[0].isEmpty,
                   !cols.allSatisfy({ $0.allSatisfy({ $0 == "-" || $0 == ":" || $0 == " " }) }) {
                    let lbl = stripMarkdownFormatting(cols[0])
                    let det = stripMarkdownFormatting(cols[1])
                    if !lbl.isEmpty && !det.isEmpty {
                        out.atAGlance.append(DesignAtAGlanceRow(
                            id: PathValidator.slugify(lbl).isEmpty ? UUID().uuidString : PathValidator.slugify(lbl),
                            label: lbl,
                            detail: det
                        ))
                    }
                }
                continue
            }

            let isBullet = line.hasPrefix("- ") || line.hasPrefix("* ")
            let isNumbered = line.range(of: #"^\d+\.\s+"#, options: .regularExpression) != nil
            if isBullet || isNumbered {
                let body: String
                if isBullet {
                    body = stripMarkdownFormatting(String(line.dropFirst(2)))
                } else {
                    body = stripMarkdownFormatting(line.replacingOccurrences(of: #"^\d+\.\s+"#, with: "", options: .regularExpression))
                }
                guard body.count > 10 && body.count < 320 else { continue }
                if section.contains("rule") || section.contains("principle") {
                    if out.principles.count < 20 { out.principles.append(body) }
                } else if section.contains("writing") || section.contains("voice") {
                    if out.voiceGuidelines.count < 16 { out.voiceGuidelines.append(body) }
                } else if section.contains("colour") || section.contains("color") || section.contains("theme") {
                    if out.themesNotes.count < 16 { out.themesNotes.append(body) }
                }
            }
        }

        out.overview = overviewParagraphs.first ?? ""
        if !out.overview.isEmpty {
            out.tagline = firstSentence(from: out.overview)
        } else if let idea = out.atAGlance.first {
            out.tagline = idea.detail
        }
        return out
    }

    private struct ParsedMotion {
        var rules: [String] = []
        var effects: [DesignMotionEffect] = []
    }

    private static func parseMotionMarkdown(_ text: String) -> ParsedMotion {
        var out = ParsedMotion()
        var section = ""
        var tableHeaders: [String] = []
        var idx = 0

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("## ") {
                section = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                tableHeaders = []
                continue
            }
            if line.hasPrefix("# ") { continue }

            let secLow = section.lowercased()
            if (secLow.contains("rule") || secLow.contains("do not")) {
                let isBullet = line.hasPrefix("- ") || line.hasPrefix("* ")
                let isNumbered = line.range(of: #"^\d+\.\s+"#, options: .regularExpression) != nil
                if isBullet || isNumbered {
                    let item = stripMarkdownFormatting(
                        isBullet
                            ? String(line.dropFirst(2))
                            : line.replacingOccurrences(of: #"^\d+\.\s+"#, with: "", options: .regularExpression)
                    )
                    if !item.isEmpty {
                        out.rules.append(secLow.contains("do not") ? "Avoid: \(item)" : item)
                    }
                }
                continue
            }

            if secLow.contains("effect") && line.hasPrefix("|") {
                let cols = splitMarkdownTableRow(line)
                if cols.allSatisfy({ $0.allSatisfy({ $0 == "-" || $0 == ":" || $0 == " " }) }) { continue }
                if tableHeaders.isEmpty {
                    tableHeaders = cols.map { $0.lowercased() }
                    continue
                }
                if cols.count >= 3 {
                    idx += 1
                    let whereLbl = stripMarkdownFormatting(cols[0])
                    let whenTrig = stripMarkdownFormatting(cols[1])
                    let whatHap = stripMarkdownFormatting(cols[2])
                    let eid = PathValidator.slugify("\(whereLbl)-\(whenTrig)-\(idx)")
                    out.effects.append(DesignMotionEffect(
                        id: eid.isEmpty ? "effect-\(idx)" : eid,
                        whereLabel: whereLbl,
                        whenTrigger: whenTrig,
                        whatHappens: whatHap,
                        category: section
                    ))
                }
            }
        }
        return out
    }

    private static func parseDSCardComment(in html: String) -> (group: String?, height: Int?, width: Int?) {
        guard let comment = extractFirstRegexMatch(#"<!--\s*@dsCard\b(.*?)-->"#, in: html, group: 1) else {
            return (nil, nil, nil)
        }
        let group = extractFirstRegexMatch(#"group\s*=\s*"([^"]+)""#, in: comment, group: 1)
        let height = extractFirstInt(pattern: #"height\s*=\s*(\d+)"#, in: comment)
        let width = extractFirstInt(pattern: #"width\s*=\s*(\d+)"#, in: comment)
        return (group, height, width)
    }

    private static func extractAPIComponentSummary(_ md: String) -> (summary: String, group: String?)? {
        var summaryLines: [String] = []
        var group: String? = nil
        var pastTitle = false
        for rawLine in md.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("<!--") { continue }
            if line.isEmpty {
                if !summaryLines.isEmpty { break }
                continue
            }
            if line.hasPrefix("# ") {
                pastTitle = true
                continue
            }
            if line.hasPrefix("## ") { break }
            if pastTitle {
                if line.hasPrefix("`"), line.contains("·") {
                    let parts = line.components(separatedBy: "·")
                    if let last = parts.last?.trimmingCharacters(in: .whitespaces), !last.isEmpty {
                        group = last
                    }
                    break
                }
                summaryLines.append(stripMarkdownFormatting(line))
            }
        }
        let summary = cleanSummaryPunctuation(summaryLines.joined(separator: " "))
        // Also scan for the `Namespace.Comp · Group` metadata line even after a blank line
        if group == nil {
            for rawLine in md.split(whereSeparator: \.isNewline) {
                let line = String(rawLine).trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("## ") { break }
                if line.hasPrefix("`"), line.contains("·") {
                    let parts = line.components(separatedBy: "·")
                    if let last = parts.last?.trimmingCharacters(in: .whitespaces), !last.isEmpty {
                        group = last
                    }
                    break
                }
            }
        }
        if summary.isEmpty && group == nil { return nil }
        return (summary, group)
    }

    private static func cleanSummaryPunctuation(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Collapse accidental double periods (preserving ellipses "...")
        s = s.replacingOccurrences(of: #"(?<!\.)\.\.(?!\.)"#, with: ". ", options: .regularExpression)
        // Prevent confusing sentence-end + CSS selector ". .primary"
        s = s.replacingOccurrences(of: #"\.\s+\.([A-Za-z_-]+)"#, with: " — .$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return s
    }

    // MARK: Format 2 — _ds_manifest.json + tokens/*.css + theme-dark.css + app/components/**

    private func parseDSManifestBundle(
        rootURL: URL,
        id: String,
        name: String,
        sourceId: String,
        mode: InheritanceMode
    ) throws -> ImportedBundlePayload {
        let fm = FileManager.default
        let manifestURL = rootURL.appendingPathComponent("_ds_manifest.json")
        let data = try Data(contentsOf: manifestURL)
        let manifest = try JSONDecoder().decode(RawDSManifest.self, from: data)

        // Collect all CSS files under tokens/ (including tokens/app/)
        let tokensDir = rootURL.appendingPathComponent("tokens", isDirectory: true)
        let cssFiles = Self.collectFiles(in: tokensDir, extensions: ["css"], maxCount: 60)

        var baseVars: [String: String] = [:]
        var darkVars: [String: String] = [:]
        var lightVars: [String: String] = [:]
        var varDefinedIn: [String: String] = [:]

        for entry in manifest.tokens ?? [] {
            baseVars[entry.name] = entry.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if let defIn = entry.definedIn { varDefinedIn[entry.name] = defIn }
        }

        for cssURL in cssFiles {
            guard let cssText = try? String(contentsOf: cssURL, encoding: .utf8) else { continue }
            let blocks = Self.parseCSSThemeBlocks(cssText)
            let isDarkFile = cssURL.lastPathComponent.lowercased().contains("dark")
            for (k, v) in blocks.rootVars {
                if isDarkFile {
                    darkVars[k] = v
                } else {
                    if baseVars[k] == nil { baseVars[k] = v }
                    if varDefinedIn[k] == nil { varDefinedIn[k] = cssURL.lastPathComponent }
                }
            }
            for (k, v) in blocks.darkVars {
                darkVars[k] = v
            }
            for (k, v) in blocks.lightVars {
                lightVars[k] = v
            }
        }

        var combinedDarkMap = baseVars
        for (k, v) in darkVars { combinedDarkMap[k] = v }
        var combinedLightMap = baseVars
        for (k, v) in lightVars { combinedLightMap[k] = v }

        var tokens: [DesignToken] = []
        var darkTokenOverrides: [String: String] = [:]
        var lightTokenOverrides: [String: String] = [:]
        var seenTokenNames = Set<String>()

        func addTokenEntry(rawName: String, rawValue: String, kindHint: String?, definedIn: String) {
            let cleanName = rawName.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                .replacingOccurrences(of: "-", with: ".")
            guard !cleanName.isEmpty, !seenTokenNames.contains(cleanName) else { return }
            seenTokenNames.insert(cleanName)

            let defIn = definedIn.lowercased()
            let tier: TokenTier
            if rawName.hasPrefix("--button-") || rawName.hasPrefix("--card-") || rawName.hasPrefix("--input-") {
                tier = .component
            } else if defIn.contains("semantic") || rawName.hasPrefix("--surface-") || rawName.hasPrefix("--text-") || rawName.hasPrefix("--brand-") || rawName.hasPrefix("--border-") {
                tier = .semantic
            } else {
                tier = .primitive
            }

            let resolved = Self.resolveCSSVar(rawValue, vars: baseVars)
            let dtcgType = Self.classifyTokenType(rawName: rawName, value: resolved, kindHint: kindHint, definedIn: defIn)
            tokens.append(DesignToken(
                tier: tier,
                name: cleanName,
                dtcgType: dtcgType,
                value: resolved,
                cssVar: rawName,
                group: Self.groupFromDefinedIn(definedIn, rawName: rawName)
            ))

            if let darkRaw = darkVars[rawName] {
                let darkResolved = Self.resolveCSSVar(darkRaw, vars: combinedDarkMap)
                if !darkResolved.isEmpty && darkResolved != resolved {
                    darkTokenOverrides[cleanName] = darkResolved
                }
            }
            if let lightRaw = lightVars[rawName] {
                let lightResolved = Self.resolveCSSVar(lightRaw, vars: combinedLightMap)
                if !lightResolved.isEmpty && lightResolved != resolved {
                    lightTokenOverrides[cleanName] = lightResolved
                }
            }
        }

        for entry in manifest.tokens ?? [] {
            addTokenEntry(
                rawName: entry.name,
                rawValue: entry.value,
                kindHint: entry.kind,
                definedIn: entry.definedIn ?? ""
            )
        }
        // Also add any CSS custom properties defined in tokens/*.css that weren't listed in _ds_manifest.json
        for k in baseVars.keys.sorted() {
            addTokenEntry(rawName: k, rawValue: baseVars[k] ?? "", kindHint: nil, definedIn: varDefinedIn[k] ?? "tokens")
        }

        // Canonical semantic aliases + dark/light overrides
        let semanticAliasSpecs: [(name: String, candidates: [String])] = [
            ("color.canvas", ["--surface-page", "--bg-canvas", "--bg-100", "--bg-000", "--white", "--background"]),
            ("color.surface", ["--surface-card", "--bg-surface", "--bg-200", "--surface-subtle", "--card"]),
            ("color.elevated", ["--surface-subtle", "--bg-300", "--bg-elevated"]),
            ("color.border", ["--border-default", "--line-200", "--border"]),
            ("color.border.subtle", ["--border-subtle", "--line-100", "--border-default"]),
            ("color.border.strong", ["--border-strong-color", "--border-strong", "--line-300"]),
            ("color.text.primary", ["--text-heading", "--text-primary", "--text-100", "--ink-900", "--foreground"]),
            ("color.text.secondary", ["--text-body", "--text-secondary", "--text-200", "--ink-600"]),
            ("color.text.muted", ["--text-muted", "--text-300", "--ink-500"]),
            ("color.accent", ["--brand-primary", "--accent", "--primary", "--color-accent", "--teal-500"]),
            ("color.on.accent", ["--text-on-brand", "--on-accent", "--accent-fg"]),
            ("color.accent.text", ["--text-link", "--accent-text", "--brand-primary"]),
            ("color.accent.soft", ["--brand-tint", "--accent-soft"]),
            ("color.accent.hover", ["--brand-primary-hover", "--accent-hover"])
        ]

        for spec in semanticAliasSpecs where !seenTokenNames.contains(spec.name) {
            guard let chosenVar = spec.candidates.first(where: { cand in
                guard let raw = baseVars[cand] else { return false }
                let resolved = Self.resolveCSSVar(raw, vars: baseVars)
                return resolved.hasPrefix("#")
            }) else { continue }
            let resolvedBase = Self.resolveCSSVar(baseVars[chosenVar] ?? "", vars: baseVars)
            seenTokenNames.insert(spec.name)
            tokens.append(DesignToken(
                tier: .semantic,
                name: spec.name,
                dtcgType: "color",
                value: resolvedBase,
                cssVar: chosenVar,
                group: "Semantic Aliases"
            ))
            if let darkRaw = darkVars[chosenVar] {
                let darkResolved = Self.resolveCSSVar(darkRaw, vars: combinedDarkMap)
                if darkResolved.hasPrefix("#") {
                    darkTokenOverrides[spec.name] = darkResolved
                }
            }
            if let lightRaw = lightVars[chosenVar] {
                let lightResolved = Self.resolveCSSVar(lightRaw, vars: combinedLightMap)
                if lightResolved.hasPrefix("#") {
                    lightTokenOverrides[spec.name] = lightResolved
                }
            }
        }

        // Handle systems where dark overrides exist without an explicit semantic alias match
        if darkTokenOverrides["color.canvas"] == nil, let d = darkVars["--surface-page"] ?? darkVars["--bg-100"] {
            let r = Self.resolveCSSVar(d, vars: combinedDarkMap)
            if r.hasPrefix("#") { darkTokenOverrides["color.canvas"] = r }
        }
        if darkTokenOverrides["color.accent"] == nil, let d = darkVars["--brand-primary"] ?? darkVars["--accent"] {
            let r = Self.resolveCSSVar(d, vars: combinedDarkMap)
            if r.hasPrefix("#") { darkTokenOverrides["color.accent"] = r }
        }

        Self.ensureCanonicalSemanticTokens(tokens: &tokens, rawVars: baseVars)
        let explicitSquare = tokens.contains(where: {
            ["radius.control", "radius.panel", "button.radius", "card.radius"].contains($0.name)
                && ["0", "0px", "0rem", "none"].contains($0.value.trimmingCharacters(in: .whitespaces).lowercased())
        })
        Self.ensureMotionAndRadiusBaseline(tokens: &tokens, squareControls: explicitSquare)

        var principles: [String] = []
        var guidelineCards: [DesignGuidelineCard] = []
        var bundledFiles: [BundleResourceCopy] = []
        var seenRel = Set<String>()

        func addBundleFile(_ src: URL, rel: String) {
            guard fm.fileExists(atPath: src.path), PathValidator.isContained(child: src, within: rootURL) else { return }
            let clean = rel.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !clean.isEmpty, !clean.contains(".."), !seenRel.contains(clean) else { return }
            let attrs = try? fm.attributesOfItem(atPath: src.path)
            guard ((attrs?[.size] as? Int64) ?? 0) <= 15 * 1024 * 1024 else { return }
            seenRel.insert(clean)
            bundledFiles.append(BundleResourceCopy(sourceURL: src, relativeDestPath: clean))
        }

        addBundleFile(manifestURL, rel: "source/_ds_manifest.json")

        var voiceGuidelines: [String] = []
        var seenPrinciples = Set<String>()
        var seenVoice = Set<String>()
        for card in manifest.cards ?? [] {
            let sub = card.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let cName = card.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Guideline"
            let grp = card.group ?? "Guidelines"
            var relDest: String? = nil
            if let path = card.path, !path.isEmpty {
                let srcURL = rootURL.appendingPathComponent(path)
                if fm.fileExists(atPath: srcURL.path) {
                    relDest = path.hasPrefix("guidelines/") ? path : "guidelines/\(srcURL.lastPathComponent)"
                    addBundleFile(srcURL, rel: relDest!)
                }
            }
            guidelineCards.append(DesignGuidelineCard(
                id: PathValidator.slugify(cName).isEmpty ? UUID().uuidString : PathValidator.slugify(cName),
                name: cName,
                subtitle: sub,
                group: grp,
                relativePath: relDest
            ))
            let cardText = "\(cName) \(grp)".lowercased()
            let isVoiceCard = cardText.contains("voice") || cardText.contains("writing") || cardText.contains("tone") || cardText.contains("copy")
            if !sub.isEmpty {
                if isVoiceCard {
                    if !seenVoice.contains(sub), voiceGuidelines.count < 12 {
                        seenVoice.insert(sub)
                        voiceGuidelines.append(sub)
                    }
                } else if !seenPrinciples.contains(sub), principles.count < 16 {
                    seenPrinciples.insert(sub)
                    principles.append(sub)
                }
            }
        }

        // Copy ALL tokens/** (including tokens/app/*.css), guidelines/*.card.html, README, and components/**/*.card.html
        let rootPrefix = rootURL.resolvingSymlinksInPath().path
        let prefix = rootPrefix.hasSuffix("/") ? rootPrefix : rootPrefix + "/"
        for cssURL in cssFiles {
            let resolved = cssURL.resolvingSymlinksInPath()
            if resolved.path.hasPrefix(prefix) {
                addBundleFile(resolved, rel: String(resolved.path.dropFirst(prefix.count)))
            }
        }
        let guidelinesDir = rootURL.appendingPathComponent("guidelines", isDirectory: true)
        for gURL in Self.collectFiles(in: guidelinesDir, extensions: ["html"], maxCount: 60) where gURL.lastPathComponent.hasSuffix(".card.html") {
            let resolved = gURL.resolvingSymlinksInPath()
            if resolved.path.hasPrefix(prefix) {
                addBundleFile(resolved, rel: String(resolved.path.dropFirst(prefix.count)))
            }
        }
        var readmeOverview = ""
        var readmeTagline = ""
        for readmeName in ["README.md", "readme.md"] {
            let rURL = rootURL.appendingPathComponent(readmeName)
            if fm.fileExists(atPath: rURL.path) {
                addBundleFile(rURL, rel: "source/README.md")
                if let rText = try? String(contentsOf: rURL, encoding: .utf8) {
                    let para = Self.extractFirstProseParagraph(from: rText)
                    if !para.isEmpty {
                        readmeOverview = para
                        readmeTagline = Self.firstSentence(from: para)
                    }
                }
                break
            }
        }
        let compsDir = rootURL.appendingPathComponent("components", isDirectory: true)
        for cCard in Self.collectFiles(in: compsDir, extensions: ["html"], maxCount: 40) where cCard.lastPathComponent.hasSuffix(".card.html") {
            let resolved = cCard.resolvingSymlinksInPath()
            if resolved.path.hasPrefix(prefix) {
                addBundleFile(resolved, rel: String(resolved.path.dropFirst(prefix.count)))
            }
        }

        // Collect visual assets
        let (assets, assetCopies) = Self.collectVisualAssets(in: rootURL)
        for ac in assetCopies {
            addBundleFile(ac.sourceURL, rel: ac.relativeDestPath)
        }

        // Discover components from BOTH manifest.components AND app/components/atoms|molecules|organisms/
        var components: [ComponentSpec] = []
        var seenCompNames = Set<String>()
        for comp in manifest.components ?? [] {
            guard !seenCompNames.contains(comp.name) else { continue }
            seenCompNames.insert(comp.name)
            let sp = (comp.sourcePath ?? "").lowercased()
            let tierLabel: String
            let grp: String
            if sp.contains("/core/") || sp.contains("/forms/") || sp.contains("/atoms/") {
                tierLabel = "atom"
                grp = sp.contains("/forms/") ? "Forms" : "Core"
            } else if sp.contains("/layout/") || sp.contains("/organisms/") {
                tierLabel = "organism"
                grp = "Layout"
            } else if sp.contains("/brand/") {
                tierLabel = "atom"
                grp = "Brand"
            } else if sp.contains("/cards/") {
                tierLabel = "molecule"
                grp = "Cards"
            } else {
                tierLabel = "molecule"
                grp = "Components"
            }
            let ctrl = FerroUIControlMapper.controlId(forName: comp.name, group: grp, roleContract: comp.name.lowercased(), path: sp)
            components.append(ComponentSpec(
                name: comp.name,
                tierLabel: tierLabel,
                states: ["default", "hover", "focus", "disabled"],
                collapsePx: tierLabel == "organism" ? 480 : 280,
                roleContract: comp.name.lowercased(),
                group: grp,
                ferroUIControlId: ctrl
            ))
        }

        for tierFolder in [("atoms", "atom"), ("molecules", "molecule"), ("organisms", "organism")] {
            let tierURL = rootURL.appendingPathComponent("app/components/\(tierFolder.0)", isDirectory: true)
            guard let items = try? fm.contentsOfDirectory(
                at: tierURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for item in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let isDirVal = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                guard isDirVal else { continue }
                let compName = item.lastPathComponent
                guard !seenCompNames.contains(compName) else { continue }
                seenCompNames.insert(compName)
                let grp = "App · \(tierFolder.0.capitalized)"
                let ctrl = FerroUIControlMapper.controlId(forName: compName, group: grp, roleContract: compName.lowercased(), path: item.path)
                components.append(ComponentSpec(
                    name: compName,
                    tierLabel: tierFolder.1,
                    states: ["default", "hover", "focus", "disabled"],
                    collapsePx: tierFolder.1 == "organism" ? 480 : 280,
                    roleContract: compName.lowercased(),
                    group: grp,
                    ferroUIControlId: ctrl
                ))
            }
        }

        if components.isEmpty { components = Self.defaultCoreComponents() }

        var fontFamilies: [String: String] = [:]
        for bf in manifest.brandFonts ?? [] {
            let key = bf.family.lowercased().contains("mono") ? "mono" : (fontFamilies["display"] == nil ? "display" : "sans")
            if fontFamilies[key] == nil { fontFamilies[key] = bf.family }
        }
        let brandFamilies = (manifest.brandFonts ?? []).map(\.family)
        let displayFam = brandFamilies.first ?? "System UI"
        let monoFam = brandFamilies.first(where: { $0.lowercased().contains("mono") }) ?? "IBM Plex Mono"
        let typeScale: [TypeScaleEntry] = [
            TypeScaleEntry(role: "Display", family: displayFam, sizePx: 48, weight: 700, lineHeightPct: 108, fontCategory: "display"),
            TypeScaleEntry(role: "Heading 1", family: displayFam, sizePx: 32, weight: 600, lineHeightPct: 118, fontCategory: "display"),
            TypeScaleEntry(role: "Heading 2", family: displayFam, sizePx: 20, weight: 600, lineHeightPct: 130, fontCategory: "sans"),
            TypeScaleEntry(role: "Body", family: displayFam, sizePx: 15, weight: 400, lineHeightPct: 155, fontCategory: "sans"),
            TypeScaleEntry(role: "Code", family: monoFam, sizePx: 12, weight: 400, lineHeightPct: 145, fontCategory: "mono")
        ]

        let canvasHex = tokens.first(where: { $0.name == "color.canvas" })?.value ?? "#0b0d12"
        let isLight = PaletteRGB(hex: canvasHex).relativeLuminance > 0.5
        let heroTagline = !readmeTagline.isEmpty
            ? readmeTagline
            : (manifest.cards?.first?.subtitle ?? "\(name) design system bundle.")
        let heroOverview = !readmeOverview.isEmpty
            ? readmeOverview
            : "\(name) includes \(tokens.count) design \(tokens.count == 1 ? "token" : "tokens"), \(components.count) \(components.count == 1 ? "component" : "components"), and \(assets.count) \(assets.count == 1 ? "asset" : "assets") imported from Claude Design."

        let model = DesignSystemModel(
            id: id,
            name: name,
            version: "1.0.0",
            defaultTheme: isLight ? "ferro-light" : "ferro",
            tagline: heroTagline,
            overview: heroOverview,
            themesNotes: [
                isLight
                    ? "Light is the default theme; dark overrides are loaded from theme stylesheets."
                    : "Dark is the default theme; light overrides are loaded from theme stylesheets."
            ],
            voiceGuidelines: voiceGuidelines,
            principles: principles,
            fontFamilies: fontFamilies,
            tokens: tokens,
            lightTokenOverrides: lightTokenOverrides,
            darkTokenOverrides: darkTokenOverrides,
            typeScale: typeScale,
            components: components,
            assets: assets,
            guidelineCards: guidelineCards,
            origin: Self.claudeOrigin(sourceId: sourceId, sourceName: name, mode: mode)
        )
        return ImportedBundlePayload(model: model, bundledFiles: bundledFiles)
    }

    // MARK: Format 3 — .gpl Palette & Multi-CSS Study Bundle (Chromatic Atlas, Color Studies)

    private func parsePaletteAndCSSStudyBundle(
        rootURL: URL,
        gplFiles: [URL],
        id: String,
        name: String,
        sourceId: String,
        mode: InheritanceMode
    ) throws -> ImportedBundlePayload {
        var tokens: [DesignToken] = []
        var lightOverrides: [String: String] = [:]
        var darkOverrides: [String: String] = [:]
        var seenTokenNames = Set<String>()
        var allSwatchHexes: [String] = []
        var studyNames: [String] = []
        var isLightFirst = false

        let cssFiles = Self.collectFiles(in: rootURL, extensions: ["css"], maxCount: 30)
        var primaryCSSVars: [String: String] = [:]
        var primaryDarkOverrides: [String: String] = [:]
        var primaryLightOverrides: [String: String] = [:]

        // Parse CSS files first so explicit semantic variables take precedence over synthesized ones
        for (idx, cssURL) in cssFiles.enumerated() {
            guard let cssText = try? String(contentsOf: cssURL, encoding: .utf8) else { continue }
            let studyName = Self.humanizeName(cssURL.deletingPathExtension().lastPathComponent)
            studyNames.append(studyName)
            let blocks = Self.parseCSSThemeBlocks(cssText)
            var baseVars = blocks.rootVars
            let altDark = blocks.darkVars
            let altLight = blocks.lightVars

            if baseVars.isEmpty && !altDark.isEmpty {
                baseVars = altDark
            }
            if idx == 0 {
                primaryCSSVars = baseVars
                primaryDarkOverrides = altDark
                primaryLightOverrides = altLight
                let canvasRaw = Self.resolveCSSVar(baseVars["--bg-100"] ?? baseVars["--bg-canvas"] ?? baseVars["--surface-page"] ?? baseVars["--bg-000"] ?? "", vars: baseVars)
                if canvasRaw.hasPrefix("#") {
                    isLightFirst = PaletteRGB(hex: canvasRaw).relativeLuminance > 0.5
                }
            }

            let studySlug = PathValidator.slugify(studyName).replacingOccurrences(of: "-", with: ".")
            var resolvedMap = baseVars
            for (k, v) in altDark { if resolvedMap[k] == nil { resolvedMap[k] = v } }
            for (k, v) in altLight { if resolvedMap[k] == nil { resolvedMap[k] = v } }

            for k in baseVars.keys.sorted() {
                let rawV = baseVars[k] ?? ""
                let resolved = Self.resolveCSSVar(rawV, vars: resolvedMap)
                let cleanKey = k.trimmingCharacters(in: CharacterSet(charactersIn: "-")).replacingOccurrences(of: "-", with: ".")
                let tokName = idx == 0 ? cleanKey : "\(studySlug).\(cleanKey)"
                guard !seenTokenNames.contains(tokName) else { continue }
                seenTokenNames.insert(tokName)
                let dtcgType = Self.classifyTokenType(rawName: k, value: resolved, kindHint: nil, definedIn: studyName)
                let tier: TokenTier = idx == 0 && (k.contains("bg") || k.contains("text") || k.contains("accent") || k.contains("line") || k.contains("signal")) ? .semantic : .primitive
                tokens.append(DesignToken(
                    tier: tier,
                    name: tokName,
                    dtcgType: dtcgType,
                    value: resolved,
                    usage: studyName,
                    cssVar: k,
                    group: studyName
                ))
                if resolved.hasPrefix("#") { allSwatchHexes.append(resolved.lowercased()) }
                if let lv = altLight[k] {
                    let lr = Self.resolveCSSVar(lv, vars: resolvedMap)
                    if !lr.isEmpty { lightOverrides[tokName] = lr }
                }
                if let dv = altDark[k] {
                    let dr = Self.resolveCSSVar(dv, vars: resolvedMap)
                    if !dr.isEmpty && dr != resolved { darkOverrides[tokName] = dr }
                }
            }
        }

        // Parse .gpl palette files
        for gplURL in gplFiles {
            guard let text = try? String(contentsOf: gplURL, encoding: .utf8) else { continue }
            let parsed = Self.parseGPLSwatches(text, fallbackPaletteName: Self.humanizeName(gplURL.deletingPathExtension().lastPathComponent))
            if !studyNames.contains(parsed.name) { studyNames.append(parsed.name) }
            let palSlug = PathValidator.slugify(parsed.name).replacingOccurrences(of: "-", with: ".")
            for sw in parsed.swatches {
                allSwatchHexes.append(sw.hex)
                let cleanLabel = PathValidator.slugify(sw.label).replacingOccurrences(of: "-", with: ".")
                let tokName = "\(palSlug).\(cleanLabel.isEmpty ? sw.hex.dropFirst() : cleanLabel[...])"
                if sw.isLightVariant {
                    let baseKey = tokName.replacingOccurrences(of: ".light.", with: ".")
                    lightOverrides[baseKey] = sw.hex
                    continue
                }
                guard !seenTokenNames.contains(tokName) else { continue }
                seenTokenNames.insert(tokName)
                tokens.append(DesignToken(
                    tier: .primitive,
                    name: tokName,
                    dtcgType: "color",
                    value: sw.hex,
                    usage: sw.label,
                    cssVar: sw.cssVar,
                    group: parsed.name
                ))
            }
        }

        // Map canonical semantic aliases from primary CSS study or synthesize via luminance/contrast
        if !primaryCSSVars.isEmpty {
            let aliasMap: [(String, [String])] = [
                ("color.canvas.deep", ["--bg-000", "--surface-subtle"]),
                ("color.canvas", ["--bg-100", "--bg-canvas", "--surface-page", "--bg-000"]),
                ("color.surface", ["--bg-200", "--bg-surface", "--surface-card"]),
                ("color.elevated", ["--bg-300", "--bg-elevated"]),
                ("color.border.subtle", ["--line-100", "--border-subtle"]),
                ("color.border", ["--line-200", "--border-default"]),
                ("color.border.strong", ["--line-300", "--border-strong"]),
                ("color.text.primary", ["--text-100", "--text-primary", "--text-heading"]),
                ("color.text.secondary", ["--text-200", "--text-secondary", "--text-body"]),
                ("color.text.muted", ["--text-300", "--text-muted"]),
                ("color.accent", ["--accent", "--brand-primary", "--primary"]),
                ("color.on.accent", ["--on-accent", "--text-on-brand"]),
                ("color.accent.text", ["--accent-text", "--text-link"]),
                ("color.signal", ["--signal", "--focus-ring"]),
                ("color.success", ["--success"]),
                ("color.warning", ["--warning"]),
                ("color.danger", ["--rose", "--danger"])
            ]
            for (alias, cands) in aliasMap where !seenTokenNames.contains(alias) {
                guard let key = cands.first(where: { cand in
                    guard let raw = primaryCSSVars[cand] else { return false }
                    return Self.resolveCSSVar(raw, vars: primaryCSSVars).hasPrefix("#")
                }) else { continue }
                let val = Self.resolveCSSVar(primaryCSSVars[key] ?? "", vars: primaryCSSVars)
                seenTokenNames.insert(alias)
                tokens.append(DesignToken(tier: .semantic, name: alias, dtcgType: "color", value: val, cssVar: key, group: "Semantic Aliases"))
                if let lv = primaryLightOverrides[key] {
                    let lr = Self.resolveCSSVar(lv, vars: primaryLightOverrides)
                    if lr.hasPrefix("#") { lightOverrides[alias] = lr }
                }
                if let dv = primaryDarkOverrides[key] {
                    let dr = Self.resolveCSSVar(dv, vars: primaryDarkOverrides)
                    if dr.hasPrefix("#") && dr != val { darkOverrides[alias] = dr }
                }
            }
        } else {
            Self.synthesizeSemanticAliasesFromSwatches(allSwatchHexes, tokens: &tokens, lightOverrides: &lightOverrides, seenTokenNames: &seenTokenNames, isLightFirst: &isLightFirst)
        }

        Self.ensureCanonicalSemanticTokens(tokens: &tokens, rawVars: primaryCSSVars)
        Self.ensureMotionAndRadiusBaseline(tokens: &tokens, squareControls: false)

        // Bundle preview HTML, PNG, SVG, GPL, CSS, CSV files
        let fm = FileManager.default
        let rootPrefix = rootURL.resolvingSymlinksInPath().path
        let prefix = rootPrefix.hasSuffix("/") ? rootPrefix : rootPrefix + "/"
        let bundleFiles = Self.collectFiles(in: rootURL, extensions: ["gpl", "css", "html", "htm", "png", "svg", "jpg", "jpeg", "webp", "csv"], maxCount: 80)
        var bundledCopies: [BundleResourceCopy] = []
        var assets: [DesignAssetEntry] = []
        var coverArtRelativePath: String? = nil

        for fURL in bundleFiles {
            let resolved = fURL.resolvingSymlinksInPath()
            guard resolved.path.hasPrefix(prefix) else { continue }
            let attrs = try? fm.attributesOfItem(atPath: resolved.path)
            guard ((attrs?[.size] as? Int64) ?? 0) <= 15 * 1024 * 1024 else { continue }
            let rel = String(resolved.path.dropFirst(prefix.count))
            bundledCopies.append(BundleResourceCopy(sourceURL: resolved, relativeDestPath: rel))
            let ext = resolved.pathExtension.lowercased()
            if ["png", "svg", "jpg", "jpeg", "webp"].contains(ext) {
                assets.append(DesignAssetEntry(
                    id: PathValidator.slugify(rel),
                    name: resolved.lastPathComponent,
                    relativePath: rel,
                    mimeType: Self.mimeType(forExtension: ext),
                    category: "palette"
                ))
            }
            if coverArtRelativePath == nil && (ext == "html" || ext == "htm") {
                coverArtRelativePath = rel
            }
        }

        let studyList = studyNames.prefix(4).joined(separator: ", ")
        let model = DesignSystemModel(
            id: id,
            name: name,
            version: "1.0.0",
            defaultTheme: isLightFirst ? "ferro-light" : "ferro",
            tagline: "\(gplFiles.count) palette\(gplFiles.count == 1 ? "" : "s")\(cssFiles.isEmpty ? "" : " and \(cssFiles.count) CSS theme stud\(cssFiles.count == 1 ? "y" : "ies")").",
            overview: "Color study collection including \(studyList)\(studyNames.count > 4 ? " and \(studyNames.count - 4) more" : "").",
            themesNotes: cssFiles.isEmpty ? ["Semantic roles synthesized by luminance and saturation from imported swatches."] : ["Switch Dark and Light preview to inspect alternate theme declarations."],
            principles: [],
            tokens: tokens,
            lightTokenOverrides: lightOverrides,
            darkTokenOverrides: darkOverrides,
            typeScale: [
                TypeScaleEntry(role: "Display", family: "System UI", sizePx: 36, weight: 600, lineHeightPct: 110),
                TypeScaleEntry(role: "Body", family: "System UI", sizePx: 14, weight: 400, lineHeightPct: 150),
                TypeScaleEntry(role: "Code", family: "IBM Plex Mono", sizePx: 12, weight: 400, lineHeightPct: 145)
            ],
            components: Self.defaultCoreComponents(),
            assets: assets,
            coverArtRelativePath: coverArtRelativePath,
            origin: Self.claudeOrigin(sourceId: sourceId, sourceName: name, mode: mode)
        )
        return ImportedBundlePayload(model: model, bundledFiles: bundledCopies)
    }

    private func parseGPLText(_ text: String, id: String, name: String, sourceId: String, mode: InheritanceMode) -> DesignSystemModel {
        let parsed = Self.parseGPLSwatches(text, fallbackPaletteName: name)
        var tokens: [DesignToken] = []
        var seen = Set<String>()
        var hexes: [String] = []
        var lightOverrides: [String: String] = [:]
        var isLightFirst = false
        for sw in parsed.swatches {
            hexes.append(sw.hex)
            let tokName = PathValidator.slugify(sw.label).replacingOccurrences(of: "-", with: ".")
            let key = tokName.isEmpty ? "color.\(sw.hex.dropFirst())" : tokName
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            tokens.append(DesignToken(tier: .primitive, name: key, dtcgType: "color", value: sw.hex, usage: sw.label, cssVar: sw.cssVar, group: parsed.name))
        }
        Self.synthesizeSemanticAliasesFromSwatches(hexes, tokens: &tokens, lightOverrides: &lightOverrides, seenTokenNames: &seen, isLightFirst: &isLightFirst)
        return DesignSystemModel(
            id: id,
            name: name,
            version: "1.0.0",
            defaultTheme: isLightFirst ? "ferro-light" : "ferro",
            tagline: "\(parsed.swatches.count) swatches imported from GIMP Palette.",
            principles: [],
            tokens: tokens,
            lightTokenOverrides: lightOverrides,
            typeScale: [TypeScaleEntry(role: "Body", family: "System UI", sizePx: 14, weight: 400, lineHeightPct: 150)],
            components: Self.defaultCoreComponents(),
            origin: Self.claudeOrigin(sourceId: sourceId, sourceName: name, mode: mode)
        )
    }

    private struct GPLSwatch {
        let hex: String
        let label: String
        let cssVar: String
        let isLightVariant: Bool
    }

    private static func parseGPLSwatches(_ text: String, fallbackPaletteName: String) -> (name: String, swatches: [GPLSwatch]) {
        var paletteName = fallbackPaletteName
        var swatches: [GPLSwatch] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line == "GIMP Palette" || line.hasPrefix("Columns:") {
                continue
            }
            if line.hasPrefix("Name:") {
                let n = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { paletteName = n }
                continue
            }
            guard let regex = try? NSRegularExpression(pattern: #"^(\d{1,3})\s+(\d{1,3})\s+(\d{1,3})\s*(.*)$"#),
                  let m = regex.firstMatch(in: line, range: NSRange(line.startIndex..<line.endIndex, in: line)),
                  let r1 = Range(m.range(at: 1), in: line),
                  let r2 = Range(m.range(at: 2), in: line),
                  let r3 = Range(m.range(at: 3), in: line) else { continue }
            let r = UInt8(min(255, Int(line[r1]) ?? 0))
            let g = UInt8(min(255, Int(line[r2]) ?? 0))
            let b = UInt8(min(255, Int(line[r3]) ?? 0))
            let hex = PaletteRGB(r: r, g: g, b: b).hexString
            let label = Range(m.range(at: 4), in: line).map { String(line[$0]).trimmingCharacters(in: .whitespaces) } ?? hex
            let cssVar = extractFirstRegexMatch(#"--[A-Za-z0-9_-]+"#, in: label) ?? ""
            let isLightVariant = label.lowercased().hasPrefix("light /")
            swatches.append(GPLSwatch(hex: hex, label: label, cssVar: cssVar, isLightVariant: isLightVariant))
        }
        return (paletteName, swatches)
    }

    private static func synthesizeSemanticAliasesFromSwatches(
        _ hexes: [String],
        tokens: inout [DesignToken],
        lightOverrides: inout [String: String],
        seenTokenNames: inout Set<String>,
        isLightFirst: inout Bool
    ) {
        let uniqueHexes = Array(NSOrderedSet(array: hexes.map { $0.lowercased() })) as? [String] ?? []
        guard !uniqueHexes.isEmpty else { return }
        let sortedByLum = uniqueHexes.sorted { PaletteRGB(hex: $0).relativeLuminance < PaletteRGB(hex: $1).relativeLuminance }
        let darkest = sortedByLum.first ?? "#0b0d12"
        let lightest = sortedByLum.last ?? "#f8fafc"
        let mostSaturated = uniqueHexes.max { saturation(of: $0) < saturation(of: $1) } ?? darkest
        let surface = sortedByLum.count >= 3 ? sortedByLum[1] : darkest
        let elevated = sortedByLum.count >= 4 ? sortedByLum[2] : surface
        let border = sortedByLum.count >= 5 ? sortedByLum[sortedByLum.count / 2] : surface

        let canvas = darkest
        let textPrimary = lightest
        let textSecondary = sortedByLum.count >= 3 ? sortedByLum[sortedByLum.count - 2] : lightest
        let onAccent = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#080f20"), PaletteRGB(hex: mostSaturated))
            >= PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#ffffff"), PaletteRGB(hex: mostSaturated))
            ? "#080f20" : "#ffffff"
        isLightFirst = false

        let synthesized: [(String, String)] = [
            ("color.canvas", canvas),
            ("color.surface", surface),
            ("color.elevated", elevated),
            ("color.border", border),
            ("color.text.primary", textPrimary),
            ("color.text.secondary", textSecondary),
            ("color.accent", mostSaturated),
            ("color.on.accent", onAccent)
        ]
        for (k, v) in synthesized where !seenTokenNames.contains(k) {
            seenTokenNames.insert(k)
            tokens.append(DesignToken(tier: .semantic, name: k, dtcgType: "color", value: v, usage: "Synthesized from palette luminance/saturation", group: "Semantic Aliases"))
        }

        // Synthesize corresponding Light-mode overrides from the lightest/darkest swatches
        let lightSurface = sortedByLum.count >= 3 ? sortedByLum[sortedByLum.count - 2] : "#ffffff"
        let lightElevated = sortedByLum.count >= 4 ? sortedByLum[sortedByLum.count - 3] : lightSurface
        let lightCanvasRGB = PaletteRGB(hex: lightest)
        let lightAccent = uniqueHexes
            .filter { PaletteRGB.wcagContrastRatio(PaletteRGB(hex: $0), lightCanvasRGB) >= 3.0 }
            .max { saturation(of: $0) < saturation(of: $1) } ?? darkest
        let lightOnAccent = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#080f20"), PaletteRGB(hex: lightAccent))
            >= PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#ffffff"), PaletteRGB(hex: lightAccent))
            ? "#080f20" : "#ffffff"

        let synthesizedLight: [(String, String)] = [
            ("color.canvas", lightest),
            ("color.surface", lightSurface),
            ("color.elevated", lightElevated),
            ("color.border", border),
            ("color.text.primary", darkest),
            ("color.text.secondary", surface),
            ("color.accent", lightAccent),
            ("color.on.accent", lightOnAccent)
        ]
        for (k, v) in synthesizedLight where lightOverrides[k] == nil {
            lightOverrides[k] = v
        }
    }

    private static func saturation(of hex: String) -> Double {
        let rgb = PaletteRGB(hex: hex)
        let r = Double(rgb.r) / 255.0
        let g = Double(rgb.g) / 255.0
        let b = Double(rgb.b) / 255.0
        let hi = max(r, g, b)
        let lo = min(r, g, b)
        return hi == 0 ? 0 : (hi - lo) / hi
    }

    // MARK: Format 4 — DESIGN.md Parser (YAML Frontmatter + Markdown Tables + Sibling Assets & Previews)

    private func parseDesignMarkdown(
        _ content: String,
        id: String,
        name: String,
        sourceId: String,
        mode: InheritanceMode,
        siblingRootURL: URL?
    ) -> ImportedBundlePayload {
        var tokens: [DesignToken] = []
        var lightOverrides: [String: String] = [:]
        var rawVars: [String: String] = [:]
        var principles: [String] = []
        var themesNotes: [String] = []
        var voiceGuidelines: [String] = []
        var typeScale: [TypeScaleEntry] = []
        var fontFamilies: [String: String] = [:]
        var overviewParagraphs: [String] = []
        var seenTokens = Set<String>()
        var sectionTitle = ""
        var frontmatterDescription = ""
        var frontmatterVersion = "1.0.0"

        // Parse optional YAML frontmatter (--- ... ---)
        var bodyContent = content
        if content.hasPrefix("---\n") || content.hasPrefix("---\r\n") {
            let afterOpen = content.index(content.startIndex, offsetBy: 4)
            if let closeRange = content.range(of: "\n---", range: afterOpen..<content.endIndex) {
                let yamlText = String(content[afterOpen..<closeRange.lowerBound])
                bodyContent = String(content[closeRange.upperBound...])
                let fmParsed = Self.parseDesignMDFrontmatter(yamlText)
                frontmatterDescription = fmParsed.description
                if !fmParsed.version.isEmpty { frontmatterVersion = fmParsed.version }
                for t in fmParsed.tokens where !seenTokens.contains(t.name) {
                    seenTokens.insert(t.name)
                    tokens.append(t)
                    if t.dtcgType == "color" { rawVars["--\(t.name.replacingOccurrences(of: ".", with: "-"))"] = t.value }
                }
                for (k, v) in fmParsed.lightOverrides {
                    lightOverrides[k] = v
                }
                typeScale.append(contentsOf: fmParsed.typeScale)
                for (k, v) in fmParsed.fontFamilies { fontFamilies[k] = v }
            }
        }

        let hexRegex = try? NSRegularExpression(pattern: #"#[0-9A-Fa-f]{6}\b"#)
        let varRegex = try? NSRegularExpression(pattern: #"--[A-Za-z0-9_-]+"#)
        let componentMentionRegex = try? NSRegularExpression(pattern: #"`([A-Z][A-Za-z0-9]{2,}(?:Card|Explorer|Switch|Bar|Button|Input|Modal|Menu|Header|Footer|Nav))`"#)
        var discoveredComponentNames = Set<String>()

        let lowerAll = content.lowercased()
        let squareControls = lowerAll.contains("square controls") || lowerAll.contains("hard 1px") || lowerAll.contains("square corners") || lowerAll.contains("square by default")

        for rawLine in bodyContent.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            if line.hasPrefix("## ") {
                sectionTitle = String(line.dropFirst(3)).lowercased()
                continue
            }
            if line.hasPrefix("# ") {
                continue
            }

            if !line.hasPrefix("|") && !line.hasPrefix("-") && !line.hasPrefix("*") && !line.hasPrefix(">") && overviewParagraphs.count < 2 && line.count > 30 {
                overviewParagraphs.append(Self.stripMarkdownFormatting(line))
            }

            if let componentMentionRegex {
                let ns = NSRange(line.startIndex..<line.endIndex, in: line)
                for m in componentMentionRegex.matches(in: line, range: ns) {
                    if let r = Range(m.range(at: 1), in: line) {
                        discoveredComponentNames.insert(String(line[r]))
                    }
                }
            }

            if line.hasPrefix("|"), !line.contains("---") {
                let cols = Self.splitMarkdownTableRow(line)
                let rowRange = NSRange(line.startIndex..<line.endIndex, in: line)
                let hexes: [String] = hexRegex.map { regex in
                    regex.matches(in: line, range: rowRange).compactMap { m in
                        Range(m.range, in: line).map { String(line[$0]).lowercased() }
                    }
                } ?? []
                if cols.count >= 3, let firstHex = hexes.first {
                    var tokenKey = ""
                    var cssVar = ""
                    if let varRegex,
                       let vm = varRegex.firstMatch(in: line, range: rowRange),
                       let vr = Range(vm.range, in: line) {
                        cssVar = String(line[vr])
                        rawVars[cssVar] = firstHex
                        tokenKey = cssVar.trimmingCharacters(in: CharacterSet(charactersIn: "-")).replacingOccurrences(of: "-", with: ".")
                    } else {
                        let prefix = cols[0]
                        tokenKey = "color.\(PathValidator.slugify(prefix).replacingOccurrences(of: "-", with: "."))"
                    }
                    if !tokenKey.isEmpty, !seenTokens.contains(tokenKey) {
                        seenTokens.insert(tokenKey)
                        tokens.append(DesignToken(tier: .semantic, name: tokenKey, dtcgType: "color", value: firstHex, cssVar: cssVar, group: "Colors"))
                        if hexes.count >= 2 {
                            lightOverrides[tokenKey] = hexes[1]
                        }
                    }
                } else if sectionTitle.contains("type") && cols.count >= 2 {
                    let role = cols[0]
                    if role.lowercased() != "role" {
                        let spec = cols[1]
                        let fam = spec.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? "System UI"
                        let px: Int = {
                            if role.lowercased().contains("hero") { return 48 }
                            if role.lowercased().contains("title") || role.lowercased().contains("heading") { return 32 }
                            if role.lowercased().contains("label") || role.lowercased().contains("code") { return 12 }
                            return 15
                        }()
                        let wt = spec.contains("600") ? 600 : (spec.contains("500") ? 500 : 400)
                        typeScale.append(TypeScaleEntry(role: role, family: fam, sizePx: px, weight: wt, lineHeightPct: role.lowercased().contains("hero") ? 105 : 145))
                    }
                }
                continue
            }

            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                let cleaned = Self.stripMarkdownFormatting(String(line.dropFirst(2)))
                if cleaned.count > 16 && cleaned.count < 260 && !cleaned.hasPrefix("[") {
                    if sectionTitle.contains("theme") {
                        themesNotes.append(cleaned)
                    } else if sectionTitle.contains("voice") {
                        voiceGuidelines.append(cleaned)
                    }
                    if principles.count < 12 {
                        principles.append(cleaned)
                    }
                }
            }
        }

        // Canonical semantic color aliases
        let canonicalMap: [(name: String, candidates: [String])] = [
            ("color.canvas.deep", ["bg.000", "dark.canvas", "canvas"]),
            ("color.canvas", ["bg.000", "bg.100", "bg.canvas", "surface.page", "dark.page", "dark.canvas"]),
            ("color.surface", ["bg.200", "bg.surface", "surface.card", "dark.panel"]),
            ("color.border", ["line.200", "line.100", "border.default", "dark.border"]),
            ("color.text.primary", ["text.100", "text.heading", "text.primary", "dark.text"]),
            ("color.text.secondary", ["text.200", "text.body", "text.muted", "dark.secondary", "dark.supporting"]),
            ("color.text.muted", ["text.300", "dark.muted"]),
            ("color.accent", ["accent", "brand.primary", "primary", "dark.action"]),
            ("color.on.accent", ["on.accent", "dark.on.action"]),
            ("color.accent.text", ["accent.text", "dark.link"]),
            ("color.signal", ["focus.ring", "signal", "dark.signal"])
        ]

        for m in canonicalMap {
            if !seenTokens.contains(m.name) {
                if let matchTok = m.candidates.compactMap({ cand in tokens.first(where: { $0.name == cand }) }).first {
                    seenTokens.insert(m.name)
                    tokens.append(DesignToken(tier: .semantic, name: m.name, dtcgType: "color", value: matchTok.value, cssVar: matchTok.cssVar, group: "Semantic Aliases"))
                    if let lv = lightOverrides[matchTok.name] {
                        lightOverrides[m.name] = lv
                    }
                }
            }
        }

        Self.ensureCanonicalSemanticTokens(tokens: &tokens, rawVars: rawVars)

        let spacingSteps = [4, 8, 12, 16, 24, 32, 48, 64]
        for (idx, px) in spacingSteps.enumerated() {
            let sName = "space.\(idx + 1)"
            if !tokens.contains(where: { $0.name == sName }) {
                tokens.append(DesignToken(tier: .primitive, name: sName, dtcgType: "spacing", value: "\(px)px", group: "Spacing"))
            }
        }

        Self.ensureMotionAndRadiusBaseline(tokens: &tokens, squareControls: squareControls)

        if typeScale.isEmpty {
            typeScale = [
                TypeScaleEntry(role: "Display", family: "System UI", sizePx: 48, weight: 600, lineHeightPct: 105),
                TypeScaleEntry(role: "Heading 1", family: "System UI", sizePx: 32, weight: 500, lineHeightPct: 118),
                TypeScaleEntry(role: "Body", family: "System UI", sizePx: 15, weight: 400, lineHeightPct: 160),
                TypeScaleEntry(role: "Code", family: "IBM Plex Mono", sizePx: 12, weight: 400, lineHeightPct: 145)
            ]
        }

        var components = Self.defaultCoreComponents()
        for cname in discoveredComponentNames.sorted() where !components.contains(where: { $0.name == cname }) {
            components.append(ComponentSpec(
                name: cname,
                tierLabel: "organism",
                states: ["default", "hover", "focus"],
                collapsePx: 420,
                roleContract: cname.lowercased(),
                group: "Components",
                ferroUIControlId: FerroUIControlMapper.controlId(forName: cname, group: "Components", roleContract: cname.lowercased())
            ))
        }

        var assets: [DesignAssetEntry] = []
        var bundledFiles: [BundleResourceCopy] = []
        var coverArtRelativePath: String? = nil
        if let root = siblingRootURL {
            let (foundAssets, assetCopies) = Self.collectVisualAssets(in: root)
            assets = foundAssets
            bundledFiles = assetCopies
            let fm = FileManager.default
            for topPreview in ["Preview.html", "preview.html", "Preview.png", "preview.png"] {
                let pURL = root.appendingPathComponent(topPreview)
                if fm.fileExists(atPath: pURL.path) {
                    bundledFiles.append(BundleResourceCopy(sourceURL: pURL, relativeDestPath: topPreview))
                    if topPreview.lowercased().hasSuffix(".html") && coverArtRelativePath == nil {
                        coverArtRelativePath = topPreview
                    }
                    if topPreview.lowercased().hasSuffix(".png") && !assets.contains(where: { $0.relativePath == topPreview }) {
                        assets.append(DesignAssetEntry(id: PathValidator.slugify(topPreview), name: topPreview, relativePath: topPreview, mimeType: "image/png", category: "preview"))
                    }
                }
            }
            let designMDFile = root.appendingPathComponent("DESIGN.md")
            if fm.fileExists(atPath: designMDFile.path) {
                bundledFiles.append(BundleResourceCopy(sourceURL: designMDFile, relativeDestPath: "DESIGN.md"))
            }
        }

        // Derive tagline & overview strictly from the document itself (zero hardcoded brand taglines!)
        let overview = !frontmatterDescription.isEmpty
            ? frontmatterDescription
            : (overviewParagraphs.first ?? "\(name) design system specification.")
        let tagline = Self.firstSentence(from: overview)
        if themesNotes.isEmpty && !lightOverrides.isEmpty {
            themesNotes = [
                "Dark and Light token values are both extracted from this specification."
            ]
        }

        let canvasHex = tokens.first(where: { $0.name == "color.canvas" })?.value ?? "#0b0d12"
        let isLight = PaletteRGB(hex: canvasHex).relativeLuminance > 0.5

        let model = DesignSystemModel(
            id: id,
            name: name,
            version: frontmatterVersion,
            defaultTheme: isLight ? "ferro-light" : "ferro",
            tagline: tagline,
            overview: overview,
            themesNotes: themesNotes,
            voiceGuidelines: voiceGuidelines,
            principles: principles,
            fontFamilies: fontFamilies,
            tokens: tokens,
            lightTokenOverrides: lightOverrides,
            typeScale: typeScale,
            components: components,
            assets: assets,
            coverArtRelativePath: coverArtRelativePath,
            origin: Self.claudeOrigin(sourceId: sourceId, sourceName: name, mode: mode)
        )
        return ImportedBundlePayload(model: model, bundledFiles: bundledFiles)
    }

    private struct ParsedFrontmatter {
        var description: String = ""
        var version: String = ""
        var tokens: [DesignToken] = []
        var lightOverrides: [String: String] = [:]
        var typeScale: [TypeScaleEntry] = []
        var fontFamilies: [String: String] = [:]
    }

    private static func parseDesignMDFrontmatter(_ yaml: String) -> ParsedFrontmatter {
        var out = ParsedFrontmatter()
        var section = ""
        var subSection = ""
        var currentTypeRole = ""
        var currentTypeProps: [String: String] = [:]

        func flushTypeRole() {
            guard !currentTypeRole.isEmpty else { return }
            let fam = currentTypeProps["fontFamily"] ?? "System UI"
            let sizePx = extractFirstInt(pattern: #"(\d+)"#, in: currentTypeProps["fontSize"] ?? "14") ?? 14
            let wt = Int(currentTypeProps["fontWeight"] ?? "400") ?? 400
            let lhPct = parseLineHeightPct(from: currentTypeProps["lineHeight"] ?? "1.5", sizePx: sizePx)
            let tracking = currentTypeProps["letterSpacing"] ?? ""
            let cat = fam.lowercased().contains("mono") ? "mono" : (currentTypeRole.lowercased().contains("display") || currentTypeRole.lowercased().contains("head") ? "display" : "sans")
            if out.fontFamilies[cat] == nil { out.fontFamilies[cat] = fam }
            out.typeScale.append(TypeScaleEntry(
                role: currentTypeRole,
                family: fam,
                sizePx: sizePx,
                weight: wt,
                lineHeightPct: lhPct,
                tracking: tracking,
                fontCategory: cat
            ))
            currentTypeRole = ""
            currentTypeProps = [:]
        }

        for rawLine in yaml.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            let indent = line.prefix(while: { $0 == " " }).count
            guard let colon = trimmed.firstIndex(of: ":") else { continue }
            let key = trimmed[..<colon].trimmingCharacters(in: .whitespaces)
            let val = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))

            if indent == 0 {
                flushTypeRole()
                section = key
                subSection = ""
                if key == "description" { out.description = val }
                if key == "version" { out.version = val }
                continue
            }

            if section == "colors" {
                if indent == 2 {
                    if val.hasPrefix("#") {
                        let tokName = "color.\(key)"
                        out.tokens.append(DesignToken(tier: .semantic, name: tokName, dtcgType: "color", value: val.lowercased(), group: "Colors"))
                    } else {
                        subSection = key
                    }
                } else if indent >= 4 && val.hasPrefix("#") {
                    let normKey = key.replacingOccurrences(of: "-", with: ".")
                    if subSection == "dark" {
                        out.tokens.append(DesignToken(tier: .semantic, name: "dark.\(normKey)", dtcgType: "color", value: val.lowercased(), group: "Dark"))
                    } else if subSection == "light" {
                        let darkKey = "dark.\(normKey)"
                        out.lightOverrides[darkKey] = val.lowercased()
                        let aliasMap: [String: String] = [
                            "canvas": "color.canvas.deep",
                            "page": "color.canvas",
                            "panel": "color.surface",
                            "text": "color.text.primary",
                            "secondary": "color.text.secondary",
                            "supporting": "color.text.secondary",
                            "muted": "color.text.muted",
                            "action": "color.accent",
                            "on.action": "color.on.accent",
                            "link": "color.accent.text",
                            "signal": "color.signal",
                            "border": "color.border"
                        ]
                        if let mapped = aliasMap[normKey] {
                            out.lightOverrides[mapped] = val.lowercased()
                        }
                    }
                }
            } else if section == "typography" {
                if indent == 2 {
                    flushTypeRole()
                    currentTypeRole = key
                } else if indent >= 4 {
                    currentTypeProps[key] = val
                }
            } else if section == "spacing" && indent == 2 && !val.isEmpty {
                out.tokens.append(DesignToken(tier: .primitive, name: "space.\(key)", dtcgType: "spacing", value: val, group: "Spacing"))
            }
        }
        flushTypeRole()
        return out
    }

    // MARK: CSS / HTML Parser

    private func parseCSSTokens(
        _ content: String,
        id: String,
        name: String,
        sourceId: String,
        mode: InheritanceMode
    ) -> DesignSystemModel {
        let blocks = Self.parseCSSThemeBlocks(content)
        var rawVars = blocks.rootVars
        if rawVars.isEmpty && !blocks.darkVars.isEmpty {
            rawVars = blocks.darkVars
        }
        if rawVars.isEmpty {
            rawVars = Self.extractFlatCSSVars(content).dict
        }

        var lightOverrides: [String: String] = [:]
        var darkOverrides: [String: String] = [:]
        var combined = rawVars
        for (k, v) in blocks.lightVars where combined[k] == nil { combined[k] = v }
        for (k, v) in blocks.darkVars where combined[k] == nil { combined[k] = v }

        var tokens: [DesignToken] = []
        for k in rawVars.keys.sorted().prefix(120) {
            let rawVal = rawVars[k] ?? ""
            let resolved = Self.resolveCSSVar(rawVal, vars: combined)
            let tokenName = k.trimmingCharacters(in: CharacterSet(charactersIn: "-")).replacingOccurrences(of: "-", with: ".")
            let dtcgType = Self.classifyTokenType(rawName: k, value: resolved, kindHint: nil, definedIn: "")
            let tier: TokenTier = (k.contains("surface") || k.contains("brand") || k.contains("bg") || k.contains("text") || k.contains("accent")) ? .semantic : .primitive
            tokens.append(DesignToken(tier: tier, name: tokenName, dtcgType: dtcgType, value: resolved, cssVar: k))
            if let lv = blocks.lightVars[k] {
                let lr = Self.resolveCSSVar(lv, vars: combined)
                if !lr.isEmpty && lr != resolved { lightOverrides[tokenName] = lr }
            }
            if let dv = blocks.darkVars[k] {
                let dr = Self.resolveCSSVar(dv, vars: combined)
                if !dr.isEmpty && dr != resolved { darkOverrides[tokenName] = dr }
            }
        }

        if !tokens.isEmpty {
            Self.ensureCanonicalSemanticTokens(tokens: &tokens, rawVars: combined)
            Self.ensureMotionAndRadiusBaseline(tokens: &tokens, squareControls: false)
        }

        let canvasHex = tokens.first(where: { $0.name == "color.canvas" })?.value ?? "#0b0d12"
        let isLight = PaletteRGB(hex: canvasHex).relativeLuminance > 0.5
        return DesignSystemModel(
            id: id,
            name: name,
            version: "0.1.0",
            defaultTheme: isLight ? "ferro-light" : "ferro",
            tagline: "Imported from CSS / HTML handoff.",
            overview: "\(name) extracted \(tokens.count) design tokens from stylesheet custom properties.",
            principles: [],
            tokens: tokens,
            lightTokenOverrides: lightOverrides,
            darkTokenOverrides: darkOverrides,
            typeScale: [
                TypeScaleEntry(role: "Display", family: "System UI", sizePx: 36, weight: 700, lineHeightPct: 112),
                TypeScaleEntry(role: "Body", family: "System UI", sizePx: 14, weight: 400, lineHeightPct: 150),
                TypeScaleEntry(role: "Code", family: "IBM Plex Mono", sizePx: 12, weight: 400, lineHeightPct: 145)
            ],
            components: Self.defaultCoreComponents(),
            origin: Self.claudeOrigin(sourceId: sourceId, sourceName: name, mode: mode)
        )
    }

    private struct CSSThemeBlocks {
        var rootVars: [String: String] = [:]
        var darkVars: [String: String] = [:]
        var lightVars: [String: String] = [:]
    }

    private static func parseCSSThemeBlocks(_ rawCSS: String) -> CSSThemeBlocks {
        var out = CSSThemeBlocks()
        // Strip /* ... */ comments
        let css = rawCSS.replacingOccurrences(of: #"/\*[\s\S]*?\*/"#, with: "", options: .regularExpression)
        guard let blockRegex = try? NSRegularExpression(pattern: #"([^{}]+)\{([^{}]+)\}"#) else {
            out.rootVars = extractFlatCSSVars(css).dict
            return out
        }
        let nsRange = NSRange(css.startIndex..<css.endIndex, in: css)
        for m in blockRegex.matches(in: css, range: nsRange) {
            guard let selRange = Range(m.range(at: 1), in: css),
                  let bodyRange = Range(m.range(at: 2), in: css) else { continue }
            let selector = String(css[selRange]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let body = String(css[bodyRange])
            let vars = extractFlatCSSVars(body).dict
            if vars.isEmpty { continue }

            let isDark = selector.contains("data-theme=\"dark\"") || selector.contains("data-theme='dark'")
            let isLight = selector.contains("data-theme=\"light\"") || selector.contains("data-theme='light'")
            let isRoot = selector.contains(":root")

            if isDark && !isRoot {
                for (k, v) in vars { out.darkVars[k] = v }
            } else if isLight && !isRoot {
                for (k, v) in vars { out.lightVars[k] = v }
            } else if isDark && isRoot {
                for (k, v) in vars { out.darkVars[k] = v }
            } else if isLight && isRoot {
                for (k, v) in vars { out.lightVars[k] = v }
            } else if isRoot {
                for (k, v) in vars { out.rootVars[k] = v }
            }
        }
        if out.rootVars.isEmpty && out.darkVars.isEmpty && out.lightVars.isEmpty {
            out.rootVars = extractFlatCSSVars(css).dict
        }
        return out
    }

    private static func extractFlatCSSVars(_ text: String) -> (dict: [String: String], order: [String]) {
        var dict: [String: String] = [:]
        var order: [String] = []
        if let regex = try? NSRegularExpression(pattern: #"(--[A-Za-z0-9_-]+)\s*:\s*([^;}\n]+)"#) {
            let matches = regex.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text))
            for m in matches {
                guard let r1 = Range(m.range(at: 1), in: text),
                      let r2 = Range(m.range(at: 2), in: text) else { continue }
                let k = String(text[r1]).trimmingCharacters(in: .whitespacesAndNewlines)
                let v = String(text[r2]).trimmingCharacters(in: .whitespacesAndNewlines)
                if dict[k] == nil { order.append(k) }
                dict[k] = v
            }
        }
        return (dict, order)
    }

    private func parseDTCGData(
        _ data: Data,
        id: String,
        name: String,
        sourceId: String,
        mode: InheritanceMode
    ) -> DesignSystemModel? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        var tokens: [DesignToken] = []
        for tier in TokenTier.allCases {
            guard let group = root[tier.rawValue] as? [String: Any] else { continue }
            for (tName, rawEntry) in group.sorted(by: { $0.key < $1.key }) {
                guard let dict = rawEntry as? [String: Any], let val = dict["$value"] as? String else { continue }
                tokens.append(DesignToken(tier: tier, name: tName, dtcgType: (dict["$type"] as? String) ?? "color", value: val))
            }
        }
        guard !tokens.isEmpty else { return nil }
        let canvasHex = tokens.first(where: { $0.name == "color.canvas" })?.value ?? "#0b0d12"
        let isLight = PaletteRGB(hex: canvasHex).relativeLuminance > 0.5
        return DesignSystemModel(
            id: id,
            name: name,
            version: "0.1.0",
            defaultTheme: isLight ? "ferro-light" : "ferro",
            tagline: "Imported from DTCG token specification.",
            principles: [],
            tokens: tokens,
            typeScale: [TypeScaleEntry(role: "Body", family: "System UI", sizePx: 14, weight: 400, lineHeightPct: 150)],
            components: Self.defaultCoreComponents(),
            origin: Self.claudeOrigin(sourceId: sourceId, sourceName: name, mode: mode)
        )
    }

    // MARK: Shared Helpers

    private static func classifyTokenType(rawName: String, value: String, kindHint: String?, definedIn: String) -> String {
        let n = rawName.lowercased()
        let v = value.lowercased()
        let k = (kindHint ?? "").lowercased()
        let d = definedIn.lowercased()
        if n.contains("ease") || v.contains("cubic-bezier") { return "cubicBezier" }
        if n.contains("dur-") || n.contains("duration") || (v.hasSuffix("ms") && !n.contains("radius")) { return "duration" }
        if n.contains("shadow") || n.contains("glow") || n.contains("focus-ring") || d.contains("elevation") { return "shadow" }
        if n.contains("radius") || d.contains("radius") { return "radius" }
        if n.contains("space") || n.contains("gutter") || n.contains("container") || n.contains("section-y") || n.contains("gap") || d.contains("spacing") { return "spacing" }
        if k == "color" || v.hasPrefix("#") || v.hasPrefix("rgb(") || v.hasPrefix("rgba(") { return "color" }
        if k == "font" { return "fontFamily" }
        if k == "spacing" { return "spacing" }
        if k == "radius" { return "radius" }
        return "dimension"
    }

    private static func groupFromDefinedIn(_ definedIn: String, rawName: String) -> String {
        let d = definedIn.trimmingCharacters(in: .whitespacesAndNewlines)
        if !d.isEmpty {
            let base = URL(fileURLWithPath: d).deletingPathExtension().lastPathComponent
            if !base.isEmpty { return humanizeName(base) }
        }
        if let firstSeg = rawName.trimmingCharacters(in: CharacterSet(charactersIn: "-")).split(separator: "-").first {
            return String(firstSeg).capitalized
        }
        return "Tokens"
    }

    private static func ensureCanonicalSemanticTokens(tokens: inout [DesignToken], rawVars: [String: String]) {
        func pickHex(_ candidates: [String]) -> String? {
            for key in candidates {
                if let raw = rawVars[key] {
                    let resolved = resolveCSSVar(raw, vars: rawVars)
                    if resolved.hasPrefix("#") { return resolved }
                }
            }
            return nil
        }

        let mappings: [(name: String, candidates: [String], fallback: String)] = [
            ("color.canvas", ["--surface-page", "--bg-canvas", "--bg-100", "--bg-000", "--white", "--background"], "#0b0d12"),
            ("color.surface", ["--surface-card", "--bg-surface", "--bg-200", "--surface-subtle", "--card"], "#131720"),
            ("color.text.primary", ["--text-heading", "--text-primary", "--text-100", "--ink-900", "--foreground"], "#f1f5f9"),
            ("color.accent", ["--brand-primary", "--accent", "--primary", "--color-accent", "--teal-500"], "#347cff")
        ]

        for m in mappings where !tokens.contains(where: { $0.name == m.name }) {
            let hex = pickHex(m.candidates) ?? tokens.first(where: { $0.dtcgType == "color" && $0.value.hasPrefix("#") })?.value ?? m.fallback
            tokens.append(DesignToken(tier: .semantic, name: m.name, dtcgType: "color", value: hex, group: "Semantic Aliases"))
        }
    }

    private static func ensureMotionAndRadiusBaseline(tokens: inout [DesignToken], squareControls: Bool) {
        if !tokens.contains(where: { $0.dtcgType == "radius" }) {
            let defaults: [(String, String)] = squareControls
                ? [("radius.control", "0px"), ("radius.card", "0px"), ("radius.panel", "0px"), ("radius.window", "8px")]
                : [("radius.xs", "2px"), ("radius.sm", "4px"), ("radius.md", "8px"), ("radius.lg", "16px"), ("radius.pill", "999px")]
            for (n, v) in defaults {
                tokens.append(DesignToken(tier: .primitive, name: n, dtcgType: "radius", value: v, group: "Radius"))
            }
        }
        if !tokens.contains(where: { $0.dtcgType == "shadow" }) {
            tokens.append(DesignToken(tier: .primitive, name: "shadow.none", dtcgType: "shadow", value: "none", group: "Shadow"))
            tokens.append(DesignToken(tier: .primitive, name: "shadow.control", dtcgType: "shadow", value: "0 1px 2px rgba(0,0,0,0.20)", group: "Shadow"))
            tokens.append(DesignToken(tier: .primitive, name: "shadow.card", dtcgType: "shadow", value: "0 8px 24px rgba(0,0,0,0.28)", group: "Shadow"))
            tokens.append(DesignToken(tier: .primitive, name: "shadow.overlay", dtcgType: "shadow", value: "0 20px 48px rgba(0,0,0,0.40)", group: "Shadow"))
        }
        if !tokens.contains(where: { $0.dtcgType == "duration" }) {
            for (n, v) in [("duration.micro", "90ms"), ("duration.fast", "120ms"), ("duration.base", "200ms"), ("duration.slow", "400ms"), ("duration.reveal", "600ms")] {
                tokens.append(DesignToken(tier: .primitive, name: n, dtcgType: "duration", value: v, group: "Duration"))
            }
        }
        if !tokens.contains(where: { $0.dtcgType == "cubicBezier" }) {
            for (n, v) in [
                ("ease.standard", "cubic-bezier(0.4, 0, 0.2, 1)"),
                ("ease.out", "cubic-bezier(0, 0, 0.2, 1)"),
                ("ease.exit", "cubic-bezier(0.4, 0, 1, 1)")
            ] {
                tokens.append(DesignToken(tier: .primitive, name: n, dtcgType: "cubicBezier", value: v, group: "Easing"))
            }
        }
    }

    private static func defaultCoreComponents() -> [ComponentSpec] {
        [
            ComponentSpec(name: "Button", tierLabel: "atom", states: ["default", "hover", "focus", "disabled"], collapsePx: 240, roleContract: "button", group: "Actions", ferroUIControlId: "UiButton"),
            ComponentSpec(name: "Input", tierLabel: "atom", states: ["default", "focus", "error", "disabled"], collapsePx: 260, roleContract: "textbox", group: "Forms", ferroUIControlId: "FormField"),
            ComponentSpec(name: "Badge", tierLabel: "atom", states: ["default", "active"], collapsePx: 200, roleContract: "status", group: "Status", ferroUIControlId: "UiBadge"),
            ComponentSpec(name: "Card", tierLabel: "molecule", states: ["default", "hover"], collapsePx: 320, roleContract: "region", group: "Containers", ferroUIControlId: "UiCard"),
            ComponentSpec(name: "NavBar", tierLabel: "organism", states: ["default", "active"], collapsePx: 480, roleContract: "navigation", group: "Navigation", ferroUIControlId: "SiteHeader")
        ]
    }

    private static func inferComponentTier(name: String, group: String) -> String {
        let g = group.lowercased()
        let n = name.lowercased()
        if g.contains("status") || g.contains("text") || n == "button" || n == "avatar" || n == "badge" || n == "tag" || n == "kind" || n == "node" || n == "label" {
            return "atom"
        }
        if g.contains("navigation") || g.contains("console") || n.contains("stage") || n.contains("header") || n.contains("footer") || n.contains("list") || n.contains("table") {
            return "organism"
        }
        return "molecule"
    }

    private static func collectVisualAssets(in rootURL: URL) -> ([DesignAssetEntry], [BundleResourceCopy]) {
        let fm = FileManager.default
        let imageExts: Set<String> = ["svg", "png", "jpg", "jpeg", "webp"]
        var assets: [DesignAssetEntry] = []
        var copies: [BundleResourceCopy] = []
        var seenPaths = Set<String>()

        let candidateDirs: [(URL, String)] = [
            (rootURL.appendingPathComponent("assets", isDirectory: true), "brand"),
            (rootURL.appendingPathComponent("skills", isDirectory: true), "screen"),
            (rootURL.appendingPathComponent("references/screens", isDirectory: true), "screen")
        ]

        let rootResolved = rootURL.resolvingSymlinksInPath().path
        let prefix = rootResolved.hasSuffix("/") ? rootResolved : rootResolved + "/"

        for (dir, defaultCategory) in candidateDirs {
            guard fm.fileExists(atPath: dir.path),
                  let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else {
                continue
            }
            for case let fileURL as URL in enumerator {
                let resolved = fileURL.resolvingSymlinksInPath()
                let path = resolved.path
                if path.contains("/.in_use/") || path.contains("/node_modules/") { continue }
                let ext = resolved.pathExtension.lowercased()
                guard imageExts.contains(ext) else { continue }
                guard path.hasPrefix(prefix) else { continue }
                let rel = String(path.dropFirst(prefix.count))
                guard !seenPaths.contains(rel), assets.count < 48 else { continue }
                seenPaths.insert(rel)
                let name = resolved.lastPathComponent
                let cat = (name.lowercased().contains("icon") || name.lowercased().contains("logo") || name.lowercased().contains("mark")) ? "logo" : defaultCategory
                assets.append(DesignAssetEntry(
                    id: PathValidator.slugify(rel).isEmpty ? UUID().uuidString : PathValidator.slugify(rel),
                    name: name,
                    relativePath: rel,
                    mimeType: mimeType(forExtension: ext),
                    category: cat
                ))
                copies.append(BundleResourceCopy(sourceURL: resolved, relativeDestPath: rel))
            }
        }
        return (assets, copies)
    }

    private static func collectFiles(in directory: URL, extensions: Set<String>, maxCount: Int) -> [URL] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.path),
              let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) else {
            return []
        }
        var out: [URL] = []
        for case let fileURL as URL in enumerator {
            let path = fileURL.path
            if path.contains("/.in_use/") || path.contains("/node_modules/") || path.contains("/__MACOSX/") { continue }
            guard extensions.contains(fileURL.pathExtension.lowercased()) else { continue }
            let isFile = (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
            guard isFile else { continue }
            out.append(fileURL)
            if out.count >= maxCount { break }
        }
        return out.sorted { $0.path.localizedCaseInsensitiveCompare($1.path) == .orderedAscending }
    }

    private static func mimeType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "webp": return "image/webp"
        default: return "image/jpeg"
        }
    }

    private static func splitMarkdownTableRow(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.split(separator: "|", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
    }

    private static func parseRampSteps(_ cell: String) -> [(String, String)] {
        var out: [(String, String)] = []
        guard let regex = try? NSRegularExpression(pattern: #"(\d+)\s+(#[0-9A-Fa-f]{3,8})"#) else { return out }
        let ns = NSRange(cell.startIndex..<cell.endIndex, in: cell)
        for m in regex.matches(in: cell, range: ns) {
            if let r1 = Range(m.range(at: 1), in: cell),
               let r2 = Range(m.range(at: 2), in: cell) {
                out.append((String(cell[r1]), String(cell[r2]).lowercased()))
            }
        }
        return out
    }

    private static func extractFirstRegexMatch(_ pattern: String, in text: String, group: Int = 0) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
              m.numberOfRanges > group,
              let r = Range(m.range(at: group), in: text) else {
            return nil
        }
        return String(text[r])
    }

    private static func extractFirstInt(pattern: String, in text: String) -> Int? {
        extractFirstRegexMatch(pattern, in: text, group: 1).flatMap(Int.init)
    }

    private static func parseLineHeightPct(from spec: String, sizePx: Int) -> Int {
        if let slashPart = extractFirstRegexMatch(#"/\s*([0-9.]+)(px)?"#, in: spec, group: 1),
           let num = Double(slashPart) {
            if spec.contains("\(slashPart)px") {
                return sizePx > 0 ? Int((num / Double(sizePx) * 100.0).rounded()) : 140
            }
            return num <= 4.0 ? Int((num * 100.0).rounded()) : Int(num.rounded())
        }
        if let px = Double(spec.replacingOccurrences(of: "px", with: "").trimmingCharacters(in: .whitespaces)) {
            if spec.lowercased().contains("px") {
                return sizePx > 0 ? Int((px / Double(sizePx) * 100.0).rounded()) : 140
            }
            return px <= 4.0 ? Int((px * 100.0).rounded()) : Int(px.rounded())
        }
        return 145
    }

    private static func stripMarkdownFormatting(_ s: String) -> String {
        s.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    private static func extractFirstProseParagraph(from markdown: String) -> String {
        var lines: [String] = []
        var inCodeFence = false
        for rawLine in markdown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                inCodeFence.toggle()
                continue
            }
            if inCodeFence || line.hasPrefix("<!--") { continue }
            if line.isEmpty {
                if !lines.isEmpty { break }
                continue
            }
            if line.hasPrefix("#") || line.hasPrefix("|") || line.hasPrefix("![") {
                if !lines.isEmpty { break }
                continue
            }
            lines.append(stripMarkdownFormatting(line))
        }
        return cleanSummaryPunctuation(lines.joined(separator: " "))
    }

    private static func firstSentence(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        // Match a real sentence boundary (`.`, `!`, `?` followed by whitespace or end-of-string),
        // skipping dots inside domains like `adaggroup.com`, versions like `1.0.0`, or decimals.
        if let regex = try? NSRegularExpression(pattern: #"^(.{12,}?[.!?])(?:\s|$)"#),
           let m = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)),
           let r = Range(m.range(at: 1), in: trimmed) {
            return String(trimmed[r])
        }
        return String(trimmed.prefix(160))
    }

    private static func inferPluginRoot(fromDesignMD url: URL) -> URL? {
        let parent = url.deletingLastPathComponent()
        if parent.lastPathComponent == "references" {
            return parent.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        }
        return parent
    }

    private static func resolveCSSVar(_ value: String, vars: [String: String], depth: Int = 0) -> String {
        guard depth < 8 else { return value }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("var("), trimmed.hasSuffix(")") else { return trimmed }
        let inner = String(trimmed.dropFirst(4).dropLast())
        let parts = inner.split(separator: ",", maxSplits: 1)
        let refName = String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines)
        if let target = vars[refName] {
            return resolveCSSVar(target, vars: vars, depth: depth + 1)
        }
        if parts.count > 1 {
            return resolveCSSVar(String(parts[1]), vars: vars, depth: depth + 1)
        }
        return trimmed
    }

    private static func validateContainedEntries(in rootDir: URL) throws {
        let fm = FileManager.default
        if let enumerator = fm.enumerator(at: rootDir, includingPropertiesForKeys: nil) {
            for case let fileURL as URL in enumerator {
                guard PathValidator.isContained(child: fileURL, within: rootDir) else {
                    throw ConnectorError.importFailed("Archive contains an unsafe path outside extraction folder.")
                }
            }
        }
    }

    private static func claudeOrigin(sourceId: String, sourceName: String, mode: InheritanceMode) -> DesignSystemOrigin {
        DesignSystemOrigin(
            connector: "claude-design",
            sourceId: sourceId,
            sourceName: sourceName,
            syncedAt: ISO8601DateFormatter().string(from: Date()),
            inheritanceMode: mode
        )
    }

    private static func disambiguatedDisplayName(base: String, vendor: String?) -> String {
        let genericBases: Set<String> = ["design-system", "design_system", "design", "tokens", "theme", "themes", "styles", "ui", "brand"]
        let humanizedBase = humanizeName(base)
        let normBase = base.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard genericBases.contains(normBase),
              let vendor,
              !vendor.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return humanizedBase
        }
        let humanizedVendor = humanizeName(vendor)
        if humanizedVendor.isEmpty || humanizedBase.lowercased().contains(humanizedVendor.lowercased()) {
            return humanizedBase
        }
        return "\(humanizedVendor) \(humanizedBase)"
    }

    private static func humanizeName(_ raw: String) -> String {
        let preservedAcronyms: Set<String> = [
            "ai", "api", "cli", "css", "dtcg", "gpl", "html", "http", "https",
            "id", "io", "json", "mcp", "md", "pdf", "png", "rgb", "sdk", "spi",
            "svg", "ts", "ui", "uri", "url", "ux", "wcag", "xml", "yaml"
        ]
        let domainTLDs: Set<String> = ["ai", "io", "dev", "app", "co", "com", "org", "net", "design"]

        return raw.replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { token -> String in
                let word = String(token)
                let low = word.lowercased()
                // Preserve domain-like tokens (e.g. "helms.ai" stays "helms.ai")
                if word.contains("."),
                   let lastDot = low.lastIndex(of: "."),
                   domainTLDs.contains(String(low[low.index(after: lastDot)...])) {
                    return low
                }
                // Preserve known acronyms in uppercase (e.g. "spi" -> "SPI", "ai" -> "AI")
                if preservedAcronyms.contains(low) {
                    return low.uppercased()
                }
                // Preserve already mixed/upper-case identifiers (e.g. "iOS", "macOS", "ADAG")
                if word.contains(where: { $0.isUppercase }) {
                    return word
                }
                return word.capitalized
            }
            .joined(separator: " ")
    }
}

// MARK: - Manifest Decoders

private struct RawDSManifest: Decodable {
    let namespace: String?
    let components: [RawDSComponent]?
    let cards: [RawDSCard]?
    let tokens: [RawDSToken]?
    let brandFonts: [RawDSFont]?
}

private struct RawDSComponent: Decodable {
    let name: String
    let sourcePath: String?
}

private struct RawDSCard: Decodable {
    let name: String?
    let subtitle: String?
    let group: String?
    let path: String?
}

private struct RawDSToken: Decodable {
    let name: String
    let value: String
    let kind: String?
    let definedIn: String?
}

private struct RawDSFont: Decodable {
    let family: String
    let tokens: [String]?
}

private struct RawExtractedSystem: Decodable {
    let principles: [String]?
    let tokens: [RawExtractedToken]?
    let typeScale: [TypeScaleEntry]?
    let components: [ComponentSpec]?
}

private struct RawExtractedToken: Decodable {
    let tier: String?
    let name: String
    let dtcgType: String?
    let value: String
}
