import Foundation

// MARK: - Discovered Local Claude Design Systems & Handoff Bundle Importer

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

public protocol ClaudeDesignDiscovering: Sendable {
    func discoverAvailableSystems(linkedRepoPaths: [String]) -> [DiscoveredDesignSystem]
    func importDiscoveredSystem(_ item: DiscoveredDesignSystem, customName: String?, mode: InheritanceMode) throws -> DesignSystemModel
    func importHandoffFileOrArchive(from url: URL, customName: String?, mode: InheritanceMode) async throws -> DesignSystemModel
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

        // 1. Installed Claude plugins from ~/.claude/plugins/installed_plugins.json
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

        // 2. Linked workspace repositories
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

        // Priority 1: .ferro-ds bundle (design-system.json)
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

        // Priority 2: _ds_manifest.json (Claude Design plugin / export bundle)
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

        // Priority 3: tokens/*.css or styles.css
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

        // Priority 4: DESIGN.md (root, skills/*/DESIGN.md, or skills/*/references/DESIGN.md)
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

        // Priority 5: tokens.dtcg.json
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

    // MARK: Import Discovered / File / Archive

    public func importDiscoveredSystem(
        _ item: DiscoveredDesignSystem,
        customName: String?,
        mode: InheritanceMode
    ) throws -> DesignSystemModel {
        let url = URL(fileURLWithPath: item.rootPath)
        var model = try parseURL(url: url, fallbackName: customName ?? item.name, sourceId: item.id, mode: mode)
        if let version = item.version, !version.isEmpty {
            model.version = version
        }
        if let customName, !customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let cleaned = customName.trimmingCharacters(in: .whitespacesAndNewlines)
            model.name = cleaned
            let slug = PathValidator.slugify(cleaned)
            if !slug.isEmpty { model.id = slug }
        }
        return model
    }

    public func importHandoffFileOrArchive(
        from url: URL,
        customName: String?,
        mode: InheritanceMode
    ) async throws -> DesignSystemModel {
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
    ) async throws -> DesignSystemModel {
        guard let unzipBin = processRunner.resolveExecutable("unzip") else {
            throw ConnectorError.importFailed("unzip utility not found on PATH.")
        }
        let fm = FileManager.default
        let tmpDir = fm.temporaryDirectory.appendingPathComponent("ferro-handoff-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: tmpDir) }

        let res = await processRunner.run(
            executable: unzipBin,
            args: ["-qq", "-o", zipURL.path, "-d", tmpDir.path],
            timeoutSeconds: 30
        )
        guard res.exitCode == 0 else {
            throw ConnectorError.importFailed("Failed to extract archive: \(SecretRedactor.redact(res.stderr))")
        }

        // Reject zip-slip symlinks or escaped entries.
        try Self.validateContainedEntries(in: tmpDir)

        // Unwrap single top-level directory if present.
        var importRoot = tmpDir
        let topEntries = ((try? fm.contentsOfDirectory(at: tmpDir, includingPropertiesForKeys: nil)) ?? [])
            .filter { !$0.lastPathComponent.hasPrefix(".") && $0.lastPathComponent != "__MACOSX" }
        if topEntries.count == 1 {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: topEntries[0].path, isDirectory: &isDir), isDir.boolValue {
                importRoot = topEntries[0]
            } else {
                importRoot = topEntries[0]
            }
        }

        let fallback = (customName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? Self.humanizeName(zipURL.deletingPathExtension().lastPathComponent)
        return try parseURL(url: importRoot, fallbackName: fallback, sourceId: zipURL.lastPathComponent, mode: mode)
    }

    // MARK: Paste Extraction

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

        // 1. Try deterministic JSON / CSS / Markdown parsing first.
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

        let mdModel = parseDesignMarkdown(trimmed, id: id, name: cleanName, sourceId: "pasted-markdown", mode: mode)
        if mdModel.tokens.count >= 3 {
            return .success(mdModel)
        }

        // 2. Fallback to signed-in Claude CLI to extract structured tokens via stdin.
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
                    components: extracted.components ?? [],
                    origin: Self.claudeOrigin(sourceId: "pasted-handoff", sourceName: cleanName, mode: mode)
                ))
            }
        }

        if !cssModel.tokens.isEmpty { return .success(cssModel) }
        if !mdModel.tokens.isEmpty { return .success(mdModel) }
        return .failure(.importFailed("Could not extract design tokens from pasted content."))
    }

    // MARK: Parsers

    private func parseURL(url: URL, fallbackName: String, sourceId: String, mode: InheritanceMode) throws -> DesignSystemModel {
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
                return model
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
                    if !model.tokens.isEmpty { return model }
                }
            }
            if let mdURL = findDesignMarkdown(in: url),
               let mdText = try? String(contentsOf: mdURL, encoding: .utf8) {
                return parseDesignMarkdown(mdText, id: id, name: fallbackName, sourceId: sourceId, mode: mode)
            }
            let dtcgURL = url.appendingPathComponent("tokens.dtcg.json")
            if let data = try? Data(contentsOf: dtcgURL),
               let model = parseDTCGData(data, id: id, name: fallbackName, sourceId: sourceId, mode: mode) {
                return model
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
                return model
            }
            if let dtcg = parseDTCGData(data, id: id, name: fallbackName, sourceId: sourceId, mode: mode) {
                return dtcg
            }
            if url.lastPathComponent == "_ds_manifest.json" {
                return try parseDSManifestBundle(rootURL: url.deletingLastPathComponent(), id: id, name: fallbackName, sourceId: sourceId, mode: mode)
            }
            throw ConnectorError.importFailed("JSON file does not match Ferro or DTCG token schema.")
        }
        if ext == "md" || ext == "markdown" {
            return parseDesignMarkdown(text, id: id, name: fallbackName, sourceId: sourceId, mode: mode)
        }
        if ext == "css" || ext == "html" || ext == "htm" {
            return parseCSSTokens(text, id: id, name: fallbackName, sourceId: sourceId, mode: mode)
        }
        throw ConnectorError.importFailed("Unsupported file type '.\(ext)'. Use .zip, .ferro-ds, .json, .css, .html, or .md.")
    }

    private func parseDSManifestBundle(
        rootURL: URL,
        id: String,
        name: String,
        sourceId: String,
        mode: InheritanceMode
    ) throws -> DesignSystemModel {
        let data = try Data(contentsOf: rootURL.appendingPathComponent("_ds_manifest.json"))
        let manifest = try JSONDecoder().decode(RawDSManifest.self, from: data)

        var rawVars: [String: String] = [:]
        var tokens: [DesignToken] = []
        var seenTokenNames = Set<String>()

        for entry in manifest.tokens ?? [] {
            let varName = entry.name
            let val = entry.value.trimmingCharacters(in: .whitespacesAndNewlines)
            rawVars[varName] = val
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

            let dtcgType: String
            switch (entry.kind ?? "").lowercased() {
            case "color": dtcgType = "color"
            case "font": dtcgType = entry.value.hasPrefix("#") || entry.value.hasPrefix("var(") ? "color" : "fontFamily"
            case "spacing", "radius": dtcgType = "dimension"
            default: dtcgType = entry.value.hasPrefix("#") ? "color" : "dimension"
            }

            let resolved = Self.resolveCSSVar(entry.value, vars: rawVars)
            tokens.append(DesignToken(tier: tier, name: cleanName, dtcgType: dtcgType, value: resolved))
        }

        Self.ensureCanonicalSemanticTokens(tokens: &tokens, rawVars: rawVars)

        var principles: [String] = []
        var seenPrinciples = Set<String>()
        for card in manifest.cards ?? [] {
            guard let sub = card.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !sub.isEmpty, !seenPrinciples.contains(sub), principles.count < 12 else { continue }
            seenPrinciples.insert(sub)
            principles.append(sub)
        }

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

        var typeScale: [TypeScaleEntry] = []
        let brandFamilies = (manifest.brandFonts ?? []).map(\.family)
        let displayFam = brandFamilies.first ?? "System UI"
        let monoFam = brandFamilies.first(where: { $0.lowercased().contains("mono") }) ?? "IBM Plex Mono"
        typeScale.append(TypeScaleEntry(role: "Display", family: displayFam, sizePx: 32, weight: 700, lineHeightPct: 115))
        typeScale.append(TypeScaleEntry(role: "Heading 1", family: displayFam, sizePx: 24, weight: 600, lineHeightPct: 120))
        typeScale.append(TypeScaleEntry(role: "Body", family: displayFam, sizePx: 14, weight: 400, lineHeightPct: 150))
        typeScale.append(TypeScaleEntry(role: "Code", family: monoFam, sizePx: 12, weight: 400, lineHeightPct: 145))

        let canvasHex = tokens.first(where: { $0.name == "color.canvas" })?.value ?? "#0b0d12"
        let isLight = PaletteRGB(hex: canvasHex).relativeLuminance > 0.5

        return DesignSystemModel(
            id: id,
            name: name,
            version: "1.0.0",
            defaultTheme: isLight ? "ferro-light" : "ferro",
            principles: principles,
            tokens: tokens,
            typeScale: typeScale,
            components: components,
            origin: Self.claudeOrigin(sourceId: sourceId, sourceName: name, mode: mode)
        )
    }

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
        for k in orderedNames.prefix(80) {
            let rawVal = rawVars[k] ?? ""
            let resolved = Self.resolveCSSVar(rawVal, vars: rawVars)
            let tokenName = k.trimmingCharacters(in: CharacterSet(charactersIn: "-")).replacingOccurrences(of: "-", with: ".")
            let isColor = resolved.hasPrefix("#") || resolved.lowercased().hasPrefix("rgb(") || k.contains("color") || k.contains("bg") || k.contains("surface") || k.contains("brand") || k.contains("accent") || k.contains("text")
            let tier: TokenTier = (k.contains("surface") || k.contains("brand") || k.contains("bg") || k.contains("text") || k.contains("accent")) ? .semantic : .primitive
            tokens.append(DesignToken(tier: tier, name: tokenName, dtcgType: isColor ? "color" : "dimension", value: resolved))
        }

        if !tokens.isEmpty {
            Self.ensureCanonicalSemanticTokens(tokens: &tokens, rawVars: rawVars)
        }

        let canvasHex = tokens.first(where: { $0.name == "color.canvas" })?.value ?? "#0b0d12"
        let isLight = PaletteRGB(hex: canvasHex).relativeLuminance > 0.5
        return DesignSystemModel(
            id: id,
            name: name,
            version: "0.1.0",
            defaultTheme: isLight ? "ferro-light" : "ferro",
            principles: [],
            tokens: tokens,
            typeScale: [TypeScaleEntry(role: "Body", family: "System UI", sizePx: 14, weight: 400, lineHeightPct: 150)],
            components: [],
            origin: Self.claudeOrigin(sourceId: sourceId, sourceName: name, mode: mode)
        )
    }

    private func parseDesignMarkdown(
        _ content: String,
        id: String,
        name: String,
        sourceId: String,
        mode: InheritanceMode
    ) -> DesignSystemModel {
        var tokens: [DesignToken] = []
        var rawVars: [String: String] = [:]
        var principles: [String] = []
        var seenTokens = Set<String>()

        let hexRegex = try? NSRegularExpression(pattern: #"#[0-9A-Fa-f]{6}\b"#)
        let varRegex = try? NSRegularExpression(pattern: #"--[A-Za-z0-9_-]+"#)

        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            // Extract markdown token table rows containing hex colors.
            if line.contains("#"), let hexRegex {
                let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
                if let hexMatch = hexRegex.firstMatch(in: line, range: nsRange),
                   let hexRange = Range(hexMatch.range, in: line) {
                    let hex = String(line[hexRange]).lowercased()
                    var tokenKey = ""
                    if let varRegex,
                       let vm = varRegex.firstMatch(in: line, range: nsRange),
                       let vr = Range(vm.range, in: line) {
                        let cssVar = String(line[vr])
                        rawVars[cssVar] = hex
                        tokenKey = cssVar.trimmingCharacters(in: CharacterSet(charactersIn: "-")).replacingOccurrences(of: "-", with: ".")
                    } else {
                        let prefix = line.components(separatedBy: "|").first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? "color"
                        tokenKey = "color.\(PathValidator.slugify(prefix).replacingOccurrences(of: "-", with: "."))"
                    }
                    if !tokenKey.isEmpty, !seenTokens.contains(tokenKey) {
                        seenTokens.insert(tokenKey)
                        tokens.append(DesignToken(tier: .semantic, name: tokenKey, dtcgType: "color", value: hex))
                    }
                }
            } else if (line.hasPrefix("- ") || line.hasPrefix("* ")) && line.count > 20 && line.count < 220 && principles.count < 12 {
                let cleaned = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !cleaned.hasPrefix("[") {
                    principles.append(cleaned)
                }
            }
        }

        if !tokens.isEmpty {
            Self.ensureCanonicalSemanticTokens(tokens: &tokens, rawVars: rawVars)
        }

        let canvasHex = tokens.first(where: { $0.name == "color.canvas" })?.value ?? "#0b0d12"
        let isLight = PaletteRGB(hex: canvasHex).relativeLuminance > 0.5
        return DesignSystemModel(
            id: id,
            name: name,
            version: "0.1.0",
            defaultTheme: isLight ? "ferro-light" : "ferro",
            principles: principles,
            tokens: tokens,
            typeScale: [TypeScaleEntry(role: "Body", family: "System UI", sizePx: 14, weight: 400, lineHeightPct: 150)],
            components: [],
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
            principles: [],
            tokens: tokens,
            typeScale: [TypeScaleEntry(role: "Body", family: "System UI", sizePx: 14, weight: 400, lineHeightPct: 150)],
            components: [],
            origin: Self.claudeOrigin(sourceId: sourceId, sourceName: name, mode: mode)
        )
    }

    // MARK: Helpers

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
