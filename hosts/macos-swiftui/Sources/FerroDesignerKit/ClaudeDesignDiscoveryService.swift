import Foundation

// MARK: - Discovered Local Claude Design Systems & Full-Bundle Importer

public enum DiscoveredSystemSourceKind: String, Codable, Equatable, Sendable {
    case claudePlugin = "claude_plugin"
    case workspaceRepo = "workspace_repo"
    case ferroBundle = "ferro_bundle"

    public var label: String {
        switch self {
        case .claudePlugin: return "Claude Plugin"
        case .workspaceRepo: return "Workspace Repo"
        case .ferroBundle: return "Ferro Bundle"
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
    public let processRunner: any ProcessRunning

    public init(
        claudeRootURL: URL? = nil,
        processRunner: any ProcessRunning = LiveProcessRunner()
    ) {
        self.claudeRootURL = claudeRootURL ?? URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".claude", isDirectory: true)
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
                    let displayBase = pluginKey.split(separator: "@").first.map(String.init) ?? pluginKey
                    if let item = inspectDirectory(
                        rootURL: rootURL,
                        fallbackName: Self.humanizeName(displayBase),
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

        return found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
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
        try importDiscoveredPayload(item, customName: customName, mode: mode).model
    }

    public func importDiscoveredPayload(
        _ item: DiscoveredDesignSystem,
        customName: String?,
        mode: InheritanceMode
    ) throws -> ImportedBundlePayload {
        let url = URL(fileURLWithPath: item.rootPath)
        var payload = try parseURL(url: url, fallbackName: customName ?? item.name, sourceId: item.id, mode: mode)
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
        try Self.validateContainedEntries(in: tmpDir)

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
                return .success(DesignSystemModel(
                    id: id,
                    name: cleanName,
                    version: "0.1.0",
                    defaultTheme: isLight ? "ferro-light" : "ferro",
                    principles: extracted.principles ?? [],
                    tokens: tokens,
                    typeScale: extracted.typeScale ?? [TypeScaleEntry(role: "Body", family: "System UI", sizePx: 14, weight: 400, lineHeightPct: 150)],
                    components: extracted.components ?? Self.defaultCoreComponents(),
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
            if fm.fileExists(atPath: url.appendingPathComponent("_ds_manifest.json").path) {
                return try parseDSManifestBundle(rootURL: url, id: id, name: fallbackName, sourceId: sourceId, mode: mode)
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
        if ext == "md" || ext == "markdown" {
            // Walk up to plugin root if file sits inside skills/<name>/references/DESIGN.md
            let siblingRoot = Self.inferPluginRoot(fromDesignMD: url)
            var payload = parseDesignMarkdown(text, id: id, name: fallbackName, sourceId: sourceId, mode: mode, siblingRootURL: siblingRoot)
            payload.bundledFiles.append(BundleResourceCopy(sourceURL: url, relativeDestPath: "source/\(url.lastPathComponent)"))
            return payload
        }
        if ext == "css" || ext == "html" || ext == "htm" {
            let model = parseCSSTokens(text, id: id, name: fallbackName, sourceId: sourceId, mode: mode)
            return ImportedBundlePayload(model: model, bundledFiles: [BundleResourceCopy(sourceURL: url, relativeDestPath: "source/\(url.lastPathComponent)")])
        }
        throw ConnectorError.importFailed("Unsupported file type '.\(ext)'. Use .zip, .ferro-ds, .json, .css, .html, or .md.")
    }

    // MARK: _ds_manifest.json Parser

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

        var rawVars: [String: String] = [:]
        var tokens: [DesignToken] = []
        var seenTokenNames = Set<String>()

        for entry in manifest.tokens ?? [] {
            rawVars[entry.name] = entry.value.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        for entry in manifest.tokens ?? [] {
            let cleanName = entry.name.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                .replacingOccurrences(of: "-", with: ".")
            guard !cleanName.isEmpty, !seenTokenNames.contains(cleanName) else { continue }
            seenTokenNames.insert(cleanName)

            let defIn = (entry.definedIn ?? "").lowercased()
            let tier: TokenTier
            if entry.name.hasPrefix("--button-") || entry.name.hasPrefix("--card-") || entry.name.hasPrefix("--input-") {
                tier = .component
            } else if defIn.contains("semantic") {
                tier = .semantic
            } else {
                tier = .primitive
            }

            let resolved = Self.resolveCSSVar(entry.value, vars: rawVars)
            let dtcgType = Self.classifyTokenType(rawName: entry.name, value: resolved, kindHint: entry.kind, definedIn: defIn)
            tokens.append(DesignToken(tier: tier, name: cleanName, dtcgType: dtcgType, value: resolved))
        }

        Self.ensureCanonicalSemanticTokens(tokens: &tokens, rawVars: rawVars)
        Self.ensureMotionAndRadiusBaseline(tokens: &tokens, squareControls: false)

        var principles: [String] = []
        var guidelineCards: [DesignGuidelineCard] = []
        var bundledFiles: [BundleResourceCopy] = [
            BundleResourceCopy(sourceURL: manifestURL, relativeDestPath: "source/_ds_manifest.json")
        ]

        var seenPrinciples = Set<String>()
        for card in manifest.cards ?? [] {
            let sub = card.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let cName = card.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Guideline"
            let grp = card.group ?? "Guidelines"
            var relDest: String? = nil
            if let path = card.path, !path.isEmpty {
                let srcURL = rootURL.appendingPathComponent(path)
                if fm.fileExists(atPath: srcURL.path) {
                    relDest = "guidelines/\(srcURL.lastPathComponent)"
                    bundledFiles.append(BundleResourceCopy(sourceURL: srcURL, relativeDestPath: relDest!))
                }
            }
            guidelineCards.append(DesignGuidelineCard(
                id: PathValidator.slugify(cName).isEmpty ? UUID().uuidString : PathValidator.slugify(cName),
                name: cName,
                subtitle: sub,
                group: grp,
                relativePath: relDest
            ))
            if !sub.isEmpty, !seenPrinciples.contains(sub), principles.count < 12 {
                seenPrinciples.insert(sub)
                principles.append(sub)
            }
        }

        // Copy tokens/*.css & README
        let tokensDir = rootURL.appendingPathComponent("tokens", isDirectory: true)
        if let cssFiles = try? fm.contentsOfDirectory(at: tokensDir, includingPropertiesForKeys: nil) {
            for f in cssFiles where f.pathExtension.lowercased() == "css" {
                bundledFiles.append(BundleResourceCopy(sourceURL: f, relativeDestPath: "tokens/\(f.lastPathComponent)"))
            }
        }
        for readmeName in ["README.md", "readme.md"] {
            let rURL = rootURL.appendingPathComponent(readmeName)
            if fm.fileExists(atPath: rURL.path) {
                bundledFiles.append(BundleResourceCopy(sourceURL: rURL, relativeDestPath: "source/README.md"))
                break
            }
        }

        // Collect visual assets
        let (assets, assetCopies) = Self.collectVisualAssets(in: rootURL)
        bundledFiles.append(contentsOf: assetCopies)

        var components: [ComponentSpec] = []
        for comp in manifest.components ?? [] {
            let sp = (comp.sourcePath ?? "").lowercased()
            let tierLabel: String
            if sp.contains("/core/") || sp.contains("/forms/") { tierLabel = "atom" }
            else if sp.contains("/layout/") { tierLabel = "organism" }
            else { tierLabel = "molecule" }
            components.append(ComponentSpec(
                name: comp.name,
                tierLabel: tierLabel,
                states: ["default", "hover", "focus", "disabled"],
                collapsePx: tierLabel == "organism" ? 480 : 280,
                roleContract: comp.name.lowercased()
            ))
        }
        if components.isEmpty { components = Self.defaultCoreComponents() }

        let brandFamilies = (manifest.brandFonts ?? []).map(\.family)
        let displayFam = brandFamilies.first ?? "System UI"
        let monoFam = brandFamilies.first(where: { $0.lowercased().contains("mono") }) ?? "IBM Plex Mono"
        let typeScale: [TypeScaleEntry] = [
            TypeScaleEntry(role: "Display", family: displayFam, sizePx: 48, weight: 700, lineHeightPct: 108),
            TypeScaleEntry(role: "Heading 1", family: displayFam, sizePx: 32, weight: 600, lineHeightPct: 118),
            TypeScaleEntry(role: "Heading 2", family: displayFam, sizePx: 20, weight: 600, lineHeightPct: 130),
            TypeScaleEntry(role: "Body", family: displayFam, sizePx: 15, weight: 400, lineHeightPct: 155),
            TypeScaleEntry(role: "Code", family: monoFam, sizePx: 12, weight: 400, lineHeightPct: 145)
        ]

        let canvasHex = tokens.first(where: { $0.name == "color.canvas" })?.value ?? "#0b0d12"
        let isLight = PaletteRGB(hex: canvasHex).relativeLuminance > 0.5
        let firstSubtitle = manifest.cards?.first?.subtitle ?? "Design system imported from Claude Design."

        let model = DesignSystemModel(
            id: id,
            name: name,
            version: "1.0.0",
            defaultTheme: isLight ? "ferro-light" : "ferro",
            tagline: firstSubtitle,
            overview: "\(name) includes \(tokens.count) design tokens, \(components.count) components, and \(assets.count) assets imported from Claude Design.",
            themesNotes: ["Switch between Dark and Light preview modes in the left rail to inspect contrast and semantic roles."],
            voiceGuidelines: Array(principles.prefix(5)),
            principles: principles,
            tokens: tokens,
            lightTokenOverrides: [:],
            typeScale: typeScale,
            components: components,
            assets: assets,
            guidelineCards: guidelineCards,
            origin: Self.claudeOrigin(sourceId: sourceId, sourceName: name, mode: mode)
        )
        return ImportedBundlePayload(model: model, bundledFiles: bundledFiles)
    }

    // MARK: DESIGN.md Parser (Rich Dark/Light Tables, Prose, Type, Spacing, Components & Assets)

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
        var overviewParagraphs: [String] = []
        var seenTokens = Set<String>()
        var sectionTitle = ""

        let hexRegex = try? NSRegularExpression(pattern: #"#[0-9A-Fa-f]{6}\b"#)
        let varRegex = try? NSRegularExpression(pattern: #"--[A-Za-z0-9_-]+"#)
        let componentMentionRegex = try? NSRegularExpression(pattern: #"`([A-Z][A-Za-z0-9]{2,}(?:Card|Explorer|Switch|Bar|Button|Input|Modal|Menu|Header|Footer|Nav))`"#)
        var discoveredComponentNames = Set<String>()

        let lowerAll = content.lowercased()
        let squareControls = lowerAll.contains("square controls") || lowerAll.contains("hard 1px") || lowerAll.contains("square corners")

        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            if line.hasPrefix("## ") {
                sectionTitle = String(line.dropFirst(3)).lowercased()
                continue
            }
            if line.hasPrefix("# ") {
                continue
            }

            // Capture opening overview paragraphs
            if !line.hasPrefix("|") && !line.hasPrefix("-") && !line.hasPrefix("*") && overviewParagraphs.count < 2 && line.count > 40 {
                overviewParagraphs.append(line.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression))
            }

            // Extract mentioned PascalCase component names
            if let componentMentionRegex {
                let ns = NSRange(line.startIndex..<line.endIndex, in: line)
                for m in componentMentionRegex.matches(in: line, range: ns) {
                    if let r = Range(m.range(at: 1), in: line) {
                        discoveredComponentNames.insert(String(line[r]))
                    }
                }
            }

            // Parse markdown tables (supports | Role | CSS token | Dark | Light | and 2+ col Type tables)
            if line.hasPrefix("|"), !line.contains("---") {
                let cols = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                let rowRange = NSRange(line.startIndex..<line.endIndex, in: line)
                let hexes: [String] = hexRegex.map { regex in
                    regex.matches(in: line, range: rowRange).compactMap { m in
                        Range(m.range, in: line).map { String(line[$0]).lowercased() }
                    }
                } ?? []
                if cols.count >= 3, let firstHex = hexes.first {
                    var tokenKey = ""
                    if let varRegex,
                       let vm = varRegex.firstMatch(in: line, range: rowRange),
                       let vr = Range(vm.range, in: line) {
                        let cssVar = String(line[vr])
                        rawVars[cssVar] = firstHex
                        tokenKey = cssVar.trimmingCharacters(in: CharacterSet(charactersIn: "-")).replacingOccurrences(of: "-", with: ".")
                    } else {
                        let prefix = cols[0]
                        tokenKey = "color.\(PathValidator.slugify(prefix).replacingOccurrences(of: "-", with: "."))"
                    }
                    if !tokenKey.isEmpty, !seenTokens.contains(tokenKey) {
                        seenTokens.insert(tokenKey)
                        tokens.append(DesignToken(tier: .semantic, name: tokenKey, dtcgType: "color", value: firstHex))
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
                let cleaned = String(line.dropFirst(2))
                    .replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
                    .trimmingCharacters(in: .whitespaces)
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

        // Propagate canonical semantic color tokens + their Light counterparts
        let canonicalMap: [(name: String, candidates: [String], fallback: String, lightFallback: String)] = [
            ("color.canvas", ["bg.000", "bg.100", "bg.canvas", "surface.page"], "#0b0d12", "#fbfdff"),
            ("color.surface", ["bg.200", "bg.surface", "surface.card"], "#131720", "#ffffff"),
            ("color.border", ["line.200", "line.100", "border.default"], "#272e3f", "#c9d8ef"),
            ("color.text.primary", ["text.100", "text.heading", "text.primary"], "#f1f5f9", "#080f20"),
            ("color.text.secondary", ["text.200", "text.body", "text.muted"], "#a1adbf", "#33435f"),
            ("color.accent", ["accent", "brand.primary", "primary"], "#347cff", "#1647ac"),
            ("color.signal", ["focus.ring", "signal"], "#ff6b16", "#b03e08")
        ]

        for m in canonicalMap {
            if !tokens.contains(where: { $0.name == m.name }) {
                let matchTok = m.candidates.compactMap { cand in tokens.first(where: { $0.name == cand }) }.first
                let darkHex = matchTok?.value ?? m.fallback
                tokens.append(DesignToken(tier: .semantic, name: m.name, dtcgType: "color", value: darkHex))
                if let matchName = matchTok?.name, let lv = lightOverrides[matchName] {
                    lightOverrides[m.name] = lv
                } else {
                    lightOverrides[m.name] = m.lightFallback
                }
            }
        }

        // Parse spacing scale mentions (e.g. "4, 8, 12, 16, 24, 32, 48 and 64px")
        let spacingSteps = [4, 8, 12, 16, 24, 32, 48, 64]
        for (idx, px) in spacingSteps.enumerated() {
            let sName = "space.\(idx + 1)"
            if !tokens.contains(where: { $0.name == sName }) {
                tokens.append(DesignToken(tier: .primitive, name: sName, dtcgType: "spacing", value: "\(px)px"))
            }
        }

        Self.ensureMotionAndRadiusBaseline(tokens: &tokens, squareControls: squareControls)

        if typeScale.isEmpty {
            typeScale = [
                TypeScaleEntry(role: "Display", family: "Space Grotesk", sizePx: 48, weight: 600, lineHeightPct: 105),
                TypeScaleEntry(role: "Heading 1", family: "Space Grotesk", sizePx: 32, weight: 500, lineHeightPct: 118),
                TypeScaleEntry(role: "Body", family: "Geist", sizePx: 15, weight: 400, lineHeightPct: 160),
                TypeScaleEntry(role: "Code", family: "Geist Mono", sizePx: 12, weight: 400, lineHeightPct: 145)
            ]
        }

        var components = Self.defaultCoreComponents()
        for cname in discoveredComponentNames.sorted() where !components.contains(where: { $0.name == cname }) {
            components.append(ComponentSpec(
                name: cname,
                tierLabel: "organism",
                states: ["default", "hover", "focus"],
                collapsePx: 420,
                roleContract: cname.lowercased()
            ))
        }

        var assets: [DesignAssetEntry] = []
        var bundledFiles: [BundleResourceCopy] = []
        if let root = siblingRootURL {
            let (foundAssets, assetCopies) = Self.collectVisualAssets(in: root)
            assets = foundAssets
            bundledFiles = assetCopies
        }

        let tagline = squareControls
            ? "Dark, dense and hard-lined. Built for agents at work."
            : "Structured design system imported from Claude Design."
        let overview = overviewParagraphs.first ?? "Imported from \(name) with Dark/Light tokens, typography, spacing, motion, components, and visual assets."
        if themesNotes.isEmpty && !lightOverrides.isEmpty {
            themesNotes = [
                "Dark is the primary theme and the default; Light is its daylight twin.",
                "Every color token keeps its name and role across both themes."
            ]
        }

        let canvasHex = tokens.first(where: { $0.name == "color.canvas" })?.value ?? "#0b0d12"
        let isLight = PaletteRGB(hex: canvasHex).relativeLuminance > 0.5

        let model = DesignSystemModel(
            id: id,
            name: name,
            version: "1.0.0",
            defaultTheme: isLight ? "ferro-light" : "ferro",
            tagline: tagline,
            overview: overview,
            themesNotes: themesNotes,
            voiceGuidelines: voiceGuidelines.isEmpty ? Array(principles.prefix(4)) : voiceGuidelines,
            principles: principles,
            tokens: tokens,
            lightTokenOverrides: lightOverrides,
            typeScale: typeScale,
            components: components,
            assets: assets,
            origin: Self.claudeOrigin(sourceId: sourceId, sourceName: name, mode: mode)
        )
        return ImportedBundlePayload(model: model, bundledFiles: bundledFiles)
    }

    // MARK: CSS / HTML Parser

    private func parseCSSTokens(
        _ content: String,
        id: String,
        name: String,
        sourceId: String,
        mode: InheritanceMode
    ) -> DesignSystemModel {
        var rawVars: [String: String] = [:]
        var orderedNames: [String] = []
        if let regex = try? NSRegularExpression(pattern: #"(--[A-Za-z0-9_-]+)\s*:\s*([^;}\n]+)"#) {
            let matches = regex.matches(in: content, range: NSRange(content.startIndex..<content.endIndex, in: content))
            for m in matches {
                guard let r1 = Range(m.range(at: 1), in: content),
                      let r2 = Range(m.range(at: 2), in: content) else { continue }
                let k = String(content[r1]).trimmingCharacters(in: .whitespacesAndNewlines)
                let v = String(content[r2]).trimmingCharacters(in: .whitespacesAndNewlines)
                if rawVars[k] == nil { orderedNames.append(k) }
                rawVars[k] = v
            }
        }

        var tokens: [DesignToken] = []
        for k in orderedNames.prefix(90) {
            let rawVal = rawVars[k] ?? ""
            let resolved = Self.resolveCSSVar(rawVal, vars: rawVars)
            let tokenName = k.trimmingCharacters(in: CharacterSet(charactersIn: "-")).replacingOccurrences(of: "-", with: ".")
            let dtcgType = Self.classifyTokenType(rawName: k, value: resolved, kindHint: nil, definedIn: "")
            let tier: TokenTier = (k.contains("surface") || k.contains("brand") || k.contains("bg") || k.contains("text") || k.contains("accent")) ? .semantic : .primitive
            tokens.append(DesignToken(tier: tier, name: tokenName, dtcgType: dtcgType, value: resolved))
        }

        if !tokens.isEmpty {
            Self.ensureCanonicalSemanticTokens(tokens: &tokens, rawVars: rawVars)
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
            typeScale: [
                TypeScaleEntry(role: "Display", family: "System UI", sizePx: 36, weight: 700, lineHeightPct: 112),
                TypeScaleEntry(role: "Body", family: "System UI", sizePx: 14, weight: 400, lineHeightPct: 150),
                TypeScaleEntry(role: "Code", family: "IBM Plex Mono", sizePx: 12, weight: 400, lineHeightPct: 145)
            ],
            components: Self.defaultCoreComponents(),
            origin: Self.claudeOrigin(sourceId: sourceId, sourceName: name, mode: mode)
        )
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

    // MARK: Helpers

    private static func classifyTokenType(rawName: String, value: String, kindHint: String?, definedIn: String) -> String {
        let n = rawName.lowercased()
        let v = value.lowercased()
        let k = (kindHint ?? "").lowercased()
        let d = definedIn.lowercased()
        if n.contains("ease") || v.contains("cubic-bezier") { return "cubicBezier" }
        if n.contains("dur-") || n.contains("duration") || (v.hasSuffix("ms") && !n.contains("radius")) { return "duration" }
        if n.contains("shadow") || n.contains("focus-ring") || d.contains("elevation") { return "shadow" }
        if n.contains("radius") || d.contains("radius") { return "radius" }
        if n.contains("space") || n.contains("gutter") || n.contains("container") || n.contains("section-y") || n.contains("gap") || d.contains("spacing") { return "spacing" }
        if k == "color" || v.hasPrefix("#") || v.hasPrefix("rgb(") || v.hasPrefix("rgba(") { return "color" }
        if k == "font" { return "fontFamily" }
        if k == "spacing" { return "spacing" }
        if k == "radius" { return "radius" }
        return "dimension"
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
            ("color.canvas", ["--surface-page", "--bg-canvas", "--bg-000", "--bg-100", "--white", "--background"], "#0b0d12"),
            ("color.surface", ["--surface-card", "--bg-surface", "--bg-200", "--surface-subtle", "--card"], "#131720"),
            ("color.text.primary", ["--text-heading", "--text-primary", "--text-100", "--ink-900", "--foreground"], "#f1f5f9"),
            ("color.accent", ["--brand-primary", "--accent", "--primary", "--color-accent", "--teal-500"], "#dc2626")
        ]

        for m in mappings where !tokens.contains(where: { $0.name == m.name }) {
            let hex = pickHex(m.candidates) ?? tokens.first(where: { $0.dtcgType == "color" && $0.value.hasPrefix("#") })?.value ?? m.fallback
            tokens.append(DesignToken(tier: .semantic, name: m.name, dtcgType: "color", value: hex))
        }
    }

    private static func ensureMotionAndRadiusBaseline(tokens: inout [DesignToken], squareControls: Bool) {
        if !tokens.contains(where: { $0.dtcgType == "radius" }) {
            let defaults: [(String, String)] = squareControls
                ? [("radius.control", "0px"), ("radius.card", "0px"), ("radius.panel", "0px"), ("radius.window", "8px")]
                : [("radius.xs", "2px"), ("radius.sm", "4px"), ("radius.md", "8px"), ("radius.lg", "16px"), ("radius.pill", "999px")]
            for (n, v) in defaults {
                tokens.append(DesignToken(tier: .primitive, name: n, dtcgType: "radius", value: v))
            }
        }
        if !tokens.contains(where: { $0.dtcgType == "shadow" }) {
            tokens.append(DesignToken(tier: .primitive, name: "shadow.none", dtcgType: "shadow", value: "none"))
            tokens.append(DesignToken(tier: .primitive, name: "shadow.control", dtcgType: "shadow", value: "0 1px 2px rgba(0,0,0,0.20)"))
            tokens.append(DesignToken(tier: .primitive, name: "shadow.card", dtcgType: "shadow", value: "0 8px 24px rgba(0,0,0,0.28)"))
            tokens.append(DesignToken(tier: .primitive, name: "shadow.overlay", dtcgType: "shadow", value: "0 20px 48px rgba(0,0,0,0.40)"))
        }
        if !tokens.contains(where: { $0.dtcgType == "duration" }) {
            for (n, v) in [("duration.micro", "90ms"), ("duration.fast", "120ms"), ("duration.base", "200ms"), ("duration.slow", "400ms"), ("duration.reveal", "600ms")] {
                tokens.append(DesignToken(tier: .primitive, name: n, dtcgType: "duration", value: v))
            }
        }
        if !tokens.contains(where: { $0.dtcgType == "cubicBezier" }) {
            for (n, v) in [
                ("ease.standard", "cubic-bezier(0.4, 0, 0.2, 1)"),
                ("ease.out", "cubic-bezier(0, 0, 0.2, 1)"),
                ("ease.exit", "cubic-bezier(0.4, 0, 1, 1)")
            ] {
                tokens.append(DesignToken(tier: .primitive, name: n, dtcgType: "cubicBezier", value: v))
            }
        }
    }

    private static func defaultCoreComponents() -> [ComponentSpec] {
        [
            ComponentSpec(name: "Button", tierLabel: "atom", states: ["default", "hover", "focus", "disabled"], collapsePx: 240, roleContract: "button"),
            ComponentSpec(name: "Input", tierLabel: "atom", states: ["default", "focus", "error", "disabled"], collapsePx: 260, roleContract: "textbox"),
            ComponentSpec(name: "Badge", tierLabel: "atom", states: ["default", "active"], collapsePx: 200, roleContract: "status"),
            ComponentSpec(name: "Card", tierLabel: "molecule", states: ["default", "hover"], collapsePx: 320, roleContract: "region"),
            ComponentSpec(name: "NavBar", tierLabel: "organism", states: ["default", "active"], collapsePx: 480, roleContract: "navigation")
        ]
    }

    private static func collectVisualAssets(in rootURL: URL) -> ([DesignAssetEntry], [BundleResourceCopy]) {
        let fm = FileManager.default
        let imageExts: Set<String> = ["svg", "png", "jpg", "jpeg", "webp"]
        var assets: [DesignAssetEntry] = []
        var copies: [BundleResourceCopy] = []
        var seenNames = Set<String>()

        let candidateDirs: [(URL, String)] = [
            (rootURL.appendingPathComponent("assets", isDirectory: true), "brand"),
            (rootURL.appendingPathComponent("skills", isDirectory: true), "screen")
        ]

        for (dir, defaultCategory) in candidateDirs {
            guard fm.fileExists(atPath: dir.path),
                  let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else {
                continue
            }
            for case let fileURL as URL in enumerator {
                let path = fileURL.path
                if path.contains("/.in_use/") || path.contains("/node_modules/") { continue }
                let ext = fileURL.pathExtension.lowercased()
                guard imageExts.contains(ext) else { continue }
                let name = fileURL.lastPathComponent
                guard !seenNames.contains(name), assets.count < 24 else { continue }
                seenNames.insert(name)
                let rel = "assets/\(name)"
                let mime = ext == "svg" ? "image/svg+xml" : (ext == "png" ? "image/png" : (ext == "webp" ? "image/webp" : "image/jpeg"))
                let cat = name.lowercased().contains("icon") || name.lowercased().contains("logo") ? "logo" : defaultCategory
                assets.append(DesignAssetEntry(
                    id: PathValidator.slugify(name).isEmpty ? UUID().uuidString : PathValidator.slugify(name),
                    name: name,
                    relativePath: rel,
                    mimeType: mime,
                    category: cat
                ))
                copies.append(BundleResourceCopy(sourceURL: fileURL, relativeDestPath: rel))
            }
        }
        return (assets, copies)
    }

    private static func inferPluginRoot(fromDesignMD url: URL) -> URL? {
        let parent = url.deletingLastPathComponent()
        if parent.lastPathComponent == "references" {
            // skills/<skill>/references/DESIGN.md -> plugin root is 3 levels up
            return parent.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        }
        return parent
    }

    private static func resolveCSSVar(_ value: String, vars: [String: String], depth: Int = 0) -> String {
        guard depth < 6 else { return value }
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

    private static func humanizeName(_ raw: String) -> String {
        raw.replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { $0.capitalized }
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
