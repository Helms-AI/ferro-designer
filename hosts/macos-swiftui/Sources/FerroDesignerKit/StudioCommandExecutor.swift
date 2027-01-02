import Foundation

// MARK: - Headless Unified CLI / MCP Command Executor

public struct StudioCommandResult: Equatable, Sendable {
    public let isError: Bool
    public let json: String

    public init(isError: Bool, json: String) {
        self.isError = isError
        self.json = json
    }
}

public enum StudioCommandExecutor {
    public static func execute(
        capabilityID: StudioCapabilityID,
        arguments: [String: String],
        bridge: FerroCoreBridge,
        allowStorage: Bool,
        allowConnector: Bool,
        allowLocal3d: Bool,
        source: String = "mcp",
        clientName: String = "MCP Client"
    ) -> StudioCommandResult {
        let startTime = Date()
        let dataDir = arguments["data_dir"]
        let rootURL = dataDir.map { URL(fileURLWithPath: $0, isDirectory: true) }
        let persistence = DiskPersistenceStore(rootURL: rootURL)
        let auditLogger = AuditLogger(fileURL: rootURL?.appendingPathComponent("audit.jsonl"))
        let trafficStore = McpTrafficStore(fileURL: rootURL?.appendingPathComponent("mcp-events.jsonl"))

        func finalize(_ result: StudioCommandResult, outcomeOverride: McpTrafficOutcome? = nil) -> StudioCommandResult {
            recordTraffic(
                capabilityID: capabilityID,
                arguments: arguments,
                result: result,
                source: source,
                clientName: clientName,
                startedAt: startTime,
                outcome: outcomeOverride ?? (result.isError ? .error : .ok),
                auditLogger: auditLogger,
                trafficStore: trafficStore
            )
            return result
        }

        if let desc = StudioCapabilityCatalog.descriptor(for: capabilityID),
           desc.mutatesDisk,
           source != StudioToolOrigin.assistant.rawValue,
           persistence.loadSettings().policy.pauseExternalMcpWrites {
            let blocked = StudioCommandResult(
                isError: true,
                json: #"{"schema_version":1,"ok":false,"policy_denied":true,"error":"read-only mode is enabled in Ferro Designer (external writes paused)"}"#
            )
            return finalize(blocked, outcomeOverride: .blockedReadOnly)
        }

        let result = runCapability(
            capabilityID: capabilityID,
            arguments: arguments,
            bridge: bridge,
            persistence: persistence,
            allowStorage: allowStorage,
            allowConnector: allowConnector,
            allowLocal3d: allowLocal3d,
            trafficStore: trafficStore
        )
        return finalize(result)
    }

    static func recordTraffic(
        capabilityID: StudioCapabilityID,
        arguments: [String: String],
        result: StudioCommandResult,
        source: String,
        clientName: String,
        startedAt: Date,
        outcome: McpTrafficOutcome,
        auditLogger: AuditLogger,
        trafficStore: McpTrafficStore
    ) {
        auditLogger.append(category: source, detail: "exec \(capabilityID.rawValue)")
        guard capabilityID != .mcpEvents else { return }
        let arguments = ToolLogRedactor.redact(arguments: arguments)
        let (narration, jumpTarget) = McpTrafficNarrator.narrate(
            capabilityID: capabilityID, arguments: arguments, resultJSON: result.json, outcome: outcome
        )
        let repo = (arguments["repo"]?.isEmpty == false ? arguments["repo"] : nil)
            ?? arguments["repo_path"].map { URL(fileURLWithPath: $0).lastPathComponent }
        let rawArguments = ToolValue.object(arguments.filter { $0.key != "data_dir" }.mapValues(ToolValue.string)).jsonString
        trafficStore.append(McpTrafficEvent(
            toolName: capabilityID.rawValue,
            source: source,
            clientName: McpTrafficNarrator.normalizeClientName(clientName),
            narration: narration,
            targetSystemId: arguments["system"],
            targetRepo: repo,
            mutatesDisk: StudioCapabilityCatalog.descriptor(for: capabilityID)?.mutatesDisk ?? false,
            outcome: outcome,
            durationMs: max(0, Int((Date().timeIntervalSince(startedAt) * 1000.0).rounded())),
            rawArgsJSON: rawArguments,
            rawResultPreview: ToolLogRedactor.redact(text: result.json),
            jumpTarget: jumpTarget
        ))
    }

    private static func runCapability(
        capabilityID: StudioCapabilityID,
        arguments: [String: String],
        bridge: FerroCoreBridge,
        persistence: DiskPersistenceStore,
        allowStorage: Bool,
        allowConnector: Bool,
        allowLocal3d: Bool,
        trafficStore: McpTrafficStore
    ) -> StudioCommandResult {
        let dataDir = arguments["data_dir"]
        let systemID = arguments["system"]
        let target = arguments["target"] ?? "ferro-ui"
        let templateName = arguments["template"]

        func resolveExplicitDS() -> Result<DesignSystemModel, ValidationError> {
            let systems = persistence.loadDesignSystems()
            let settings = persistence.loadSettings()
            if let systemID, !systemID.isEmpty {
                if let found = systems.first(where: { $0.id == systemID }) {
                    return .success(found)
                }
                return .failure(.invalidBundle("design system not found: \(systemID)"))
            }
            if let activeID = settings.activeDesignSystemID,
               let found = systems.first(where: { $0.id == activeID }) {
                return .success(found)
            }
            return .success(systems.first ?? DesignSystemModel.ferroCoreDefault())
        }

        func resolveDS() -> DesignSystemModel {
            switch resolveExplicitDS() {
            case .success(let ds): return ds
            case .failure: return DesignSystemModel.ferroCoreDefault()
            }
        }

        func encode(_ obj: [String: Any], isError: Bool = false) -> StudioCommandResult {
            guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes]) else {
                return StudioCommandResult(isError: true, json: #"{"schema_version":1,"ok":false,"error":"json encoding failed"}"#)
            }
            return StudioCommandResult(isError: isError, json: String(decoding: data, as: UTF8.self))
        }

        func fail(_ msg: String) -> StudioCommandResult {
            encode(["schema_version": 1, "ok": false, "error": msg], isError: true)
        }

        // An ID that doesn't exist is an error; falling back would act on the wrong system.
        if case .failure = resolveExplicitDS() {
            return fail("design system not found: \(systemID ?? "")")
        }

        switch capabilityID {
        case .designerStatus:
            let r = bridge.run(args: ["status", "--json"]); return StudioCommandResult(isError: r.exitCode != 0, json: r.stdout)
        case .designerTck:
            let r = bridge.run(args: ["tck", "--json"]); return StudioCommandResult(isError: r.exitCode != 0, json: r.stdout)
        case .routerGet:
            let r = bridge.run(args: ["router", "--json"]); return StudioCommandResult(isError: r.exitCode != 0, json: r.stdout)
        case .gateAuditWcag:
            var args = ["gate-audit", "--json"]
            if let systemID {
                guard !systemID.isEmpty else { return fail("Choose a saved design system.") }
                args += ["--system", systemID, "--data-dir", persistence.rootURL.path]
            }
            if let variant = arguments["variant"] {
                guard systemID != nil, ThemeVariant(rawValue: variant) != nil else {
                    return fail("Choose a saved system and valid theme variant.")
                }
                args += ["--variant", variant]
            }
            let result = bridge.run(args: args)
            return StudioCommandResult(isError: result.exitCode != 0, json: result.stdout)
        case .projectList:
            var args = ["projects", "--json"]
            if let dataDir { args.append(contentsOf: ["--data-dir", dataDir]) }
            let r = bridge.run(args: args); return StudioCommandResult(isError: r.exitCode != 0, json: r.stdout)
        case .widgetCatalogExport:
            guard case .success(let ds) = resolveExplicitDS() else {
                return fail("design system not found: \(systemID ?? "")")
            }
            return StudioCommandResult(isError: false, json: ds.exportTarget("widget-catalog"))
        case .exportBundle:
            guard case .success(let ds) = resolveExplicitDS() else {
                return fail("design system not found: \(systemID ?? "")")
            }
            let requested = arguments["variant"]
            let mode = requested.flatMap(ThemeVariant.init(rawValue:))
            if let mode, !ds.themeVariants.contains(mode) { return fail("Variant unavailable.") }
            if target == "ferro-theme" {
                guard systemID == ds.id, templateName == nil, let name = arguments["theme_name"],
                      let slug = arguments["theme_id"], let version = arguments["version"],
                      mode != nil || requested == "all" else {
                    return fail("Choose a saved system, variant, theme ID, name and version.")
                }
                var draft = ThemeDraft()
                draft.id = slug
                draft.name = name
                draft.version = version
                for selection in mode.map({ [$0] }) ?? ds.themeVariants {
                    draft.bases[selection] = selection.defaultBase(for: ds)
                }
                if let raw = arguments["base"] {
                    guard let mode, let base = ThemePaletteID(rawValue: raw) else { return fail("Choose one variant and a valid base.") }
                    draft.bases[mode] = base
                }
                do {
                    let export = try draft.export(from: ds)
                    let left = export.omissions.map { item -> [String: Any] in
                        ["names": item.names, "variants": item.variants.map(\.rawValue), "reason": item.reason.text]
                    }
                    var result: [String: Any] = ["schema_version": 1, "ok": true, "target": target, "not_exported": left,
                                                 "filename": export.package.filename, "content": export.package.json]
                    result["style_filename"] = export.style?.filename
                    result["style_content"] = export.style?.json
                    result["style_refused"] = export.styleRefusal
                    return encode(result)
                } catch { return fail(error.localizedDescription) }
            }
            if requested != nil && mode == nil { return fail("Unknown variant.") }
            // A named template is the core's own example, not a saved system.
            if let templateName, systemID == nil {
                guard mode == nil else { return fail("Choose a saved system to export a variant.") }
                var args = ["ds-export", "--target", target == "widget-catalog" ? "gen-ui-catalog" : target, "--template", templateName]
                if let dataDir { args.append(contentsOf: ["--data-dir", dataDir]) }
                let r = bridge.run(args: args)
                return StudioCommandResult(isError: r.exitCode != 0, json: r.stdout)
            }
            guard DesignSystemModel.exportFormats.contains(target) else {
                return fail("unknown target '\(target)'; use one of \(DesignSystemModel.exportFormats.joined(separator: ", "))")
            }
            let content = exportContent(for: ds, target: target, variant: mode)
            return encode(["schema_version": 1, "ok": true, "target": target, "design_system_id": ds.id, "content": content])
        case .storageSync:
            if !allowStorage {
                return StudioCommandResult(isError: true, json: #"{"schema_version":1,"ok":false,"policy_denied":true,"error":"pass --allow-storage-sync to enable remote sync"}"#)
            }
            let r = bridge.run(args: ["storage-sync", "--json", "--allow-storage-sync"])
            return StudioCommandResult(isError: r.exitCode != 0, json: r.stdout)
        case .connectorConnect:
            if !allowConnector {
                return StudioCommandResult(isError: true, json: #"{"schema_version":1,"ok":false,"policy_denied":true,"error":"pass --allow-connector-network to enable connector OAuth"}"#)
            }
            let r = bridge.run(args: ["connector-connect", "--json", "--allow-connector-network"])
            return StudioCommandResult(isError: r.exitCode != 0, json: r.stdout)
        case .repoDesignContext:
            let projects = persistence.loadProjects()
            let systems = persistence.loadDesignSystems()
            let repoPath = arguments["repo_path"] ?? ""
            let repoName = arguments["repo"] ?? ""
            var matchedProject: GitHubProject? = nil
            var matchedRepo: LinkedRepo? = nil
            for p in projects {
                if let r = p.repos.first(where: {
                    (!repoName.isEmpty && $0.fullName.lowercased() == repoName.lowercased())
                    || (!repoPath.isEmpty && $0.localPath == repoPath)
                }) {
                    matchedProject = p
                    matchedRepo = r
                    break
                }
            }
            let ds = matchedProject.flatMap { p in systems.first(where: { $0.id == p.designSystemId }) } ?? resolveDS()
            let bundleDir = persistence.bundleDirectoryURL(for: ds.id)
            let assets: [[String: String]] = ds.assets.map { a in
                ["id": a.id, "name": a.name, "category": a.category, "relative_path": a.relativePath, "absolute_path": bundleDir.appendingPathComponent(a.relativePath).path]
            }
            let resolvedPath = !repoPath.isEmpty ? repoPath : (matchedRepo?.localPath ?? "")
            var violations: [[String: Any]] = []
            if !resolvedPath.isEmpty {
                let report = DesignAdherenceScanner.scan(
                    repoRoot: URL(fileURLWithPath: resolvedPath, isDirectory: true),
                    repoFullName: matchedRepo?.fullName ?? URL(fileURLWithPath: resolvedPath).lastPathComponent,
                    syncPath: matchedRepo?.syncPath ?? "",
                    designSystem: ds
                )
                violations = report.violations.map {
                    ["location": $0.location, "category": $0.category.rawValue, "severity": $0.severity.rawValue, "found_value": $0.foundValue, "message": $0.message]
                }
            }
            return encode([
                "schema_version": 1,
                "project_id": matchedProject?.id ?? "",
                "design_system": ["id": ds.id, "name": ds.name, "version": ds.version, "default_theme": ds.defaultTheme],
                "tokens": ds.tokens.map { ["name": $0.name, "tier": $0.tier.rawValue, "type": $0.dtcgType, "value": $0.value] },
                "light_token_overrides": ds.lightTokenOverrides,
                "dark_token_overrides": ds.darkTokenOverrides,
                "components": ds.components.map { ["name": $0.name, "tier": $0.tierLabel, "role": $0.roleContract] },
                "assets": assets,
                "violations": violations
            ])
        case .auditRepo, .designCritiqueDiff:
            guard let repoPath = arguments["repo_path"], !repoPath.isEmpty else {
                return fail("missing required argument: repo_path")
            }
            let ds = resolveDS()
            let repoURL = URL(fileURLWithPath: repoPath, isDirectory: true).standardizedFileURL
            let detected = LiveGitHubService().detectRepoStack(at: repoURL)
            let syncPath = detected?.syncPath ?? ""
            let expected = syncPath.isEmpty ? nil : ds.expectedTokenFileContent(platformTarget: detected?.platformTarget ?? "", syncPath: syncPath)
            let report = DesignAdherenceScanner.scan(repoRoot: repoURL, repoFullName: repoURL.lastPathComponent, syncPath: syncPath, designSystem: ds, expectedSyncedContent: expected)
            return encode([
                "schema_version": 1,
                "repo_path": report.localPath,
                "design_system_id": ds.id,
                "scanned_files": report.scannedFiles,
                "violation_count": report.violationCount,
                "violations": report.violations.map {
                    ["location": $0.location, "category": $0.category.rawValue, "severity": $0.severity.rawValue, "found_value": $0.foundValue, "message": $0.message]
                }
            ])
        case .componentParity:
            let projects = persistence.loadProjects()
            let systems = persistence.loadDesignSystems()
            let projectID = arguments["project"]
            if let projectID, !projectID.isEmpty, !projects.contains(where: { $0.id == projectID }) {
                return fail("project not found: \(projectID)")
            }
            guard let proj = projectID.flatMap({ id in projects.first(where: { $0.id == id }) }) ?? projects.first else {
                return encode(["schema_version": 1, "rows": []])
            }
            let ds = systems.first(where: { $0.id == proj.designSystemId }) ?? resolveDS()
            let rows = ComponentParityService.scanParity(designSystem: ds, repos: proj.repos)
            let encoded = rows.map { row -> [String: Any] in
                [
                    "component_name": row.componentName,
                    "ferro_ui_control_id": row.ferroUIControlId,
                    "matches": row.matches.map { ["repo": $0.repoFullName, "platform": $0.platformLabel, "status": $0.status.rawValue, "file_path": $0.filePath, "symbol": $0.symbolName] }
                ]
            }
            return encode(["schema_version": 1, "project_id": proj.id, "design_system_id": ds.id, "rows": encoded])
        case .dsAssets:
            guard case .success(let ds) = resolveExplicitDS() else {
                return fail("design system not found: \(systemID ?? "")")
            }
            let bundleDir = persistence.bundleDirectoryURL(for: ds.id)
            let assets = ds.assets.map { a in
                ["id": a.id, "name": a.name, "category": a.category, "mime_type": a.mimeType, "relative_path": a.relativePath, "absolute_path": bundleDir.appendingPathComponent(a.relativePath).path]
            }
            return encode(["schema_version": 1, "design_system_id": ds.id, "assets": assets])

        // ProposalAction Mutations (persist atomically for live hot-reload)
        case .studioSetPalette:
            guard let raw = arguments["palette"], let id = ThemePaletteID(rawValue: raw) else {
                return fail("invalid or missing palette argument")
            }
            var settings = persistence.loadSettings()
            settings.paletteID = id
            settings.followsSharedAppearance = false
            do { try persistence.saveSettings(settings) } catch { return fail(error.localizedDescription) }
            return encode(["schema_version": 1, "ok": true, "palette": id.rawValue])

        case .dsUpdateToken:
            guard let name = arguments["name"], !name.isEmpty else { return fail("missing required argument: name") }
            guard case .success(var ds) = resolveExplicitDS() else {
                return fail("design system not found: \(systemID ?? "")")
            }
            let darkVal = arguments["dark_value"]
            let lightVal = arguments["light_value"]
            let dtcgType = arguments["type"] ?? ((darkVal ?? lightVal ?? "").hasPrefix("#") ? "color" : "dimension")
            if let darkVal, !darkVal.isEmpty {
                if let idx = ds.tokens.firstIndex(where: { $0.name == name }) {
                    ds.tokens[idx].value = darkVal
                } else {
                    ds.tokens.append(DesignToken(tier: .semantic, name: name, dtcgType: dtcgType, value: darkVal, cssVar: "--\(name.replacingOccurrences(of: ".", with: "-"))", group: "semantic"))
                }
                ds.darkTokenOverrides[name] = darkVal
                if name.hasPrefix("font.") {
                    let role = String(name.dropFirst("font.".count))
                    if ["display", "sans", "mono"].contains(role) {
                        ds.fontFamilies[role] = darkVal
                    }
                }
            }
            if let lightVal, !lightVal.isEmpty {
                ds.lightTokenOverrides[name] = lightVal
            }
            do {
                let lock = try persistence.saveDesignSystem(ds)
                return encode(["schema_version": 1, "ok": true, "design_system_id": ds.id, "token": name, "lock_sha256": lock])
            } catch {
                return fail(error.localizedDescription)
            }

        case .repoStagePatch:
            guard let repo = arguments["repo"], !repo.isEmpty else { return fail("missing required argument: repo") }
            let relPath = arguments["relative_path"] ?? "src/tokens.css"
            let summary = arguments["summary"] ?? "Staged design sync patch"
            let patchContent = arguments["patch_content"] ?? ""
            var patches = persistence.loadStagedPatches()
            let patch = StagedRepoPatch(proposalID: arguments["proposal_id"] ?? "cli-\(UUID().uuidString.prefix(8))", repoFullName: repo, relativePath: relPath, summary: summary, patchContent: patchContent)
            patches.insert(patch, at: 0)
            do { try persistence.saveStagedPatches(patches) } catch { return fail(error.localizedDescription) }
            return encode(["schema_version": 1, "ok": true, "patch_id": patch.id, "repo": repo, "relative_path": relPath])

        case .projectLinkRepos:
            let rawRepos = (arguments["repos"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let names: [String]
            if rawRepos.hasPrefix("["),
               let data = rawRepos.data(using: .utf8),
               let parsedArray = try? JSONSerialization.jsonObject(with: data) as? [String] {
                names = parsedArray.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            } else {
                names = rawRepos.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            }
            guard !names.isEmpty else { return fail("missing required argument: repos") }
            var projects = persistence.loadProjects()
            let projID = arguments["project"]
            guard let pIdx = projects.firstIndex(where: { projID == nil ? true : $0.id == projID }) else {
                return fail("no matching project found")
            }
            let localPathArg = arguments["local_path"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasLocalPath = (localPathArg != nil && !localPathArg!.isEmpty && names.count == 1)
            let detectedStack: DetectedRepoStack? = hasLocalPath
                ? LiveGitHubService().detectRepoStack(at: URL(fileURLWithPath: localPathArg!, isDirectory: true))
                : nil
            for fullName in names {
                if let rIdx = projects[pIdx].repos.firstIndex(where: { $0.fullName.lowercased() == fullName.lowercased() }) {
                    if hasLocalPath {
                        projects[pIdx].repos[rIdx].localPath = localPathArg
                        projects[pIdx].repos[rIdx].syncStatus = "Cloned"
                        if let detectedStack {
                            projects[pIdx].repos[rIdx].platformTarget = detectedStack.platformTarget
                            projects[pIdx].repos[rIdx].syncPath = detectedStack.syncPath
                        }
                    }
                } else {
                    projects[pIdx].repos.append(LinkedRepo(
                        fullName: fullName,
                        platformTarget: detectedStack?.platformTarget ?? "web-react",
                        syncPath: detectedStack?.syncPath ?? "src/theme/tokens.css",
                        localPath: hasLocalPath ? localPathArg : nil,
                        syncStatus: hasLocalPath ? "Cloned" : "Pending check"
                    ))
                }
            }
            do { try persistence.saveProjects(projects) } catch { return fail(error.localizedDescription) }
            return encode(["schema_version": 1, "ok": true, "project_id": projects[pIdx].id, "linked_count": names.count])

        // Background Design Ops
        case .designGuardrails:
            guard case .success(let ds) = resolveExplicitDS() else {
                return fail("design system not found: \(systemID ?? "")")
            }
            let g = ds.guardrails
            return encode([
                "schema_version": 1, "ok": true, "design_system_id": ds.id,
                "max_badges_per_row": g.maxBadgesPerRow,
                "single_primary_cta_per_surface": g.singlePrimaryCtaPerSurface,
                "min_desktop_hit_target_px": g.minDesktopHitTargetPx,
                "min_touch_hit_target_px": g.minTouchHitTargetPx,
                "forbid_double_arrow_pickers": g.forbidDoubleArrowPickers,
                "preserve_technical_casing": g.preserveTechnicalCasing,
                "min_wcag_contrast": g.minWcagContrast,
                "min_apca_body_lc": g.minApcaBodyLc
            ])
        case .designSuggestCopy:
            let text = arguments["text"] ?? ""
            let ds = resolveDS()
            let findings = MicrocopyLinter.lint(text: text, rules: ds.microcopyRules)
            return encode([
                "schema_version": 1, "ok": true, "finding_count": findings.count,
                "findings": findings.map { ["rule": $0.rule, "found": $0.found, "message": $0.message, "severity": $0.severity.rawValue] }
            ])
        case .designScaffoldPattern:
            guard let patternID = arguments["pattern"], let pat = PagePatternSpec.builtIns.first(where: { $0.id == patternID }) else {
                return fail("unknown or missing pattern argument")
            }
            guard let repoPath = arguments["repo_path"], !repoPath.isEmpty else { return fail("missing required argument: repo_path") }
            let ds = resolveDS()
            let repoURL = URL(fileURLWithPath: repoPath, isDirectory: true)
            let stack = LiveGitHubService().detectRepoStack(at: repoURL)
            switch PagePatternService.scaffold(pattern: pat, designSystem: ds, repoRoot: repoURL, detectedStack: stack) {
            case .success(let preview):
                return encode(["schema_version": 1, "ok": true, "pattern": patternID, "relative_path": preview.relativePath, "stack": preview.stackLabel, "content": preview.content])
            case .failure(let err):
                return fail(err.localizedDescription)
            }
        case .designExtractRepo:
            guard let repoPath = arguments["repo_path"], !repoPath.isEmpty else { return fail("missing required argument: repo_path") }
            let repoURL = URL(fileURLWithPath: repoPath, isDirectory: true)
            let fullName = arguments["repo"] ?? repoURL.lastPathComponent
            switch RepoDesignExtractorService.extract(repoRoot: repoURL, repoFullName: fullName) {
            case .success(let ext):
                return encode([
                    "schema_version": 1, "ok": true, "scanned_files": ext.scannedFiles,
                    "cluster_count": ext.colorClusters.count,
                    "clusters": ext.colorClusters.map { ["hex": $0.representativeHex, "token": $0.suggestedTokenName, "occurrences": $0.occurrences] },
                    "spacing_px": ext.spacingValuesPx, "radius_px": ext.radiusValuesPx,
                    "fonts": ext.fontFamilies, "components": ext.detectedComponents
                ])
            case .failure(let err):
                return fail(err.localizedDescription)
            }

        // Studio Control & Dogfooding Parity
        case .dsCreate:
            guard let name = arguments["name"], !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return fail("missing required argument: name")
            }
            let slug = PathValidator.slugify(name)
            var ds = (arguments["template"] == "blank") ? DesignSystemModel.blank(id: slug, name: name) : DesignSystemModel.ferroCoreDefault()
            ds.id = slug
            ds.name = name
            if arguments["template"] != "blank" {
                ds.overview = ds.overview.replacingOccurrences(of: "Ferro Core", with: name)
                ds.tagline = ds.tagline.replacingOccurrences(of: "Ferro Core", with: name)
            }
            do {
                let lock = try persistence.saveDesignSystem(ds)
                if arguments["select"] == "true" || arguments["select"] == "1" {
                    var settings = persistence.loadSettings()
                    settings.activeDesignSystemID = slug
                    try persistence.saveSettings(settings)
                }
                return encode(["schema_version": 1, "ok": true, "design_system_id": slug, "name": name, "lock_sha256": lock])
            } catch {
                return fail(error.localizedDescription)
            }

        case .dsSelect:
            guard let id = arguments["system"], !id.isEmpty else { return fail("missing required argument: system") }
            guard persistence.loadDesignSystems().contains(where: { $0.id == id }) else {
                return fail("design system not found: \(id)")
            }
            var settings = persistence.loadSettings()
            settings.activeDesignSystemID = id
            do { try persistence.saveSettings(settings) } catch { return fail(error.localizedDescription) }
            return encode(["schema_version": 1, "ok": true, "active_design_system_id": id])

        case .projectCreate:
            guard let name = arguments["name"], !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return fail("missing required argument: name")
            }
            let slug = PathValidator.slugify(name)
            let dsID = arguments["system"] ?? resolveDS().id
            var projects = persistence.loadProjects()
            if !projects.contains(where: { $0.id == slug }) {
                projects.append(GitHubProject(id: slug, name: name, designSystemId: dsID, repos: []))
            }
            var settings = persistence.loadSettings()
            settings.activeProjectID = slug
            do {
                try persistence.saveProjects(projects)
                try persistence.saveSettings(settings)
                return encode(["schema_version": 1, "ok": true, "project_id": slug, "design_system_id": dsID])
            } catch {
                return fail(error.localizedDescription)
            }

        case .designExtractReferenceDNA:
            guard let imgPath = arguments["image_path"], !imgPath.isEmpty else { return fail("missing required argument: image_path") }
            let url = URL(fileURLWithPath: imgPath)
            switch ReferenceDNAExtractorService.sampleDominantPalette(imageURL: url) {
            case .success(let swatches):
                return encode(["schema_version": 1, "ok": true, "swatches": swatches.map { ["hex": $0.hex, "role": $0.role, "proportion": $0.proportion] }])
            case .failure(let err):
                return fail(err.localizedDescription)
            }

        case .repoHealDrift:
            guard let repoPath = arguments["repo_path"], !repoPath.isEmpty else { return fail("missing required argument: repo_path") }
            let ds = resolveDS()
            let repoURL = URL(fileURLWithPath: repoPath, isDirectory: true)
            let detected = LiveGitHubService().detectRepoStack(at: repoURL)
            let repo = LinkedRepo(fullName: repoURL.lastPathComponent, platformTarget: detected?.platformTarget ?? "web-react", syncPath: detected?.syncPath ?? "src/tokens.css", localPath: repoURL.path)
            let report = DesignAdherenceScanner.scan(repoRoot: repoURL, repoFullName: repo.fullName, syncPath: repo.syncPath, designSystem: ds)
            let patch = RepoDriftPatchBuilder.buildPatch(repo: repo, report: report, designSystem: ds)
            return encode(["schema_version": 1, "ok": true, "patched_files": patch.patchedFiles, "violation_count": patch.violationCount, "diff_preview": patch.diffPreview])

        case .mcpEvents:
            let limit = max(1, min(300, Int(arguments["limit"] ?? "60") ?? 60))
            let events = trafficStore.loadRecent(limit: limit)
            let clusters = McpTrafficCluster.groupBursts(events)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let eventObjs: [[String: Any]] = events.compactMap { ev in
                guard let d = try? encoder.encode(ev) else { return nil }
                return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
            }
            return encode([
                "schema_version": 1,
                "ok": true,
                "event_count": events.count,
                "cluster_count": clusters.count,
                "events": eventObjs
            ])

        case .assistantThreads:
            guard let scope = Self.resolveConversationScope(arguments: arguments, persistence: persistence) else {
                return fail("Choose an existing project or the global conversation scope.")
            }
            let convStore = ConversationPersistenceStore(rootURL: persistence.rootURL)
            let archive = convStore.loadArchive(for: scope)
            let threadRows: [[String: Any]] = archive.threads.map { t in
                [
                    "id": t.id,
                    "title": t.title,
                    "message_count": t.messages.count,
                    "updated_at": t.updatedAt
                ]
            }
            return encode([
                "schema_version": 1,
                "ok": true,
                "scope": scope.storageKey,
                "is_global": scope.isGlobal,
                "active_thread_id": archive.activeThreadID ?? "",
                "thread_count": threadRows.count,
                "threads": threadRows,
                "project_scopes": convStore.listProjectScopeKeys()
            ])

        case .assistantThreadCreate:
            guard let scope = Self.resolveConversationScope(arguments: arguments, persistence: persistence) else {
                return fail("Choose an existing project or the global conversation scope.")
            }
            let convStore = ConversationPersistenceStore(rootURL: persistence.rootURL)
            let rawTitle = (arguments["title"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let title = rawTitle.isEmpty ? "New conversation" : rawTitle
            let now = ConversationPersistenceStore.isoTimestamp()
            let thread = AssistantThread(id: UUID().uuidString, title: title, scope: scope, createdAt: now, updatedAt: now, messages: [])
            do {
                try convStore.updateArchive(for: scope) { archive in
                    archive.threads.insert(thread, at: 0)
                    archive.activeThreadID = thread.id
                }
                return encode(["schema_version": 1, "ok": true, "scope": scope.storageKey, "thread_id": thread.id, "title": thread.title])
            } catch {
                return fail(error.localizedDescription)
            }

        case .assistantThreadSelect:
            guard let threadID = arguments["thread_id"], !threadID.isEmpty else {
                return fail("missing required argument: thread_id")
            }
            guard let scope = Self.resolveConversationScope(arguments: arguments, persistence: persistence) else {
                return fail("Choose an existing project or the global conversation scope.")
            }
            let convStore = ConversationPersistenceStore(rootURL: persistence.rootURL)
            do {
                let found = try convStore.updateArchive(for: scope) { archive in
                    let index = try archive.index(of: threadID)
                    archive.activeThreadID = threadID
                    return archive.threads[index]
                }
                return encode(["schema_version": 1, "ok": true, "scope": scope.storageKey, "thread_id": found.id, "title": found.title, "message_count": found.messages.count])
            } catch {
                return fail(error.localizedDescription)
            }

        case .assistantThreadClear:
            guard let scope = Self.resolveConversationScope(arguments: arguments, persistence: persistence) else {
                return fail("Choose an existing project or the global conversation scope.")
            }
            let convStore = ConversationPersistenceStore(rootURL: persistence.rootURL)
            let archive = convStore.loadArchive(for: scope)
            let targetID = arguments["thread_id"].flatMap { $0.isEmpty ? nil : $0 } ?? archive.activeThreadID
            guard let targetID else {
                return fail("thread not found")
            }
            do {
                try convStore.updateArchive(for: scope) { current in
                    let index = try current.index(of: targetID)
                    current.retireThread(at: index, delete: false)
                }
                return encode(["schema_version": 1, "ok": true, "scope": scope.storageKey, "thread_id": targetID])
            } catch {
                return fail(error.localizedDescription)
            }

        case .assistantConfigSet:
            var settings = persistence.loadSettings()
            var cfg = settings.assistantConfig
            if let modeRaw = arguments["access_mode"], !modeRaw.isEmpty {
                guard let mode = AssistantAccessMode(rawValue: modeRaw.lowercased()) else {
                    return fail("invalid access_mode: \(modeRaw) (expected unrestricted, workspace, or read_only)")
                }
                cfg.accessMode = mode
            }
            if let raw = arguments["auto_apply"], !raw.isEmpty {
                cfg.autoApplyProposals = (raw == "true" || raw == "1")
            }
            if let raw = arguments["inherit_cwd"], !raw.isEmpty {
                cfg.inheritActiveRepoCwd = (raw == "true" || raw == "1")
            }
            if let raw = arguments["timeout_seconds"], let val = Int(raw) {
                cfg.timeoutSeconds = max(30, min(600, val))
            }
            if let raw = arguments["max_history_turns"], let val = Int(raw) {
                cfg.maxHistoryTurns = max(0, min(40, val))
            }
            settings.assistantConfig = cfg
            do {
                try persistence.saveSettings(settings)
                return encode([
                    "schema_version": 1,
                    "ok": true,
                    "access_mode": cfg.accessMode.rawValue,
                    "auto_apply": cfg.autoApplyProposals,
                    "inherit_cwd": cfg.inheritActiveRepoCwd,
                    "timeout_seconds": cfg.timeoutSeconds,
                    "max_history_turns": cfg.maxHistoryTurns
                ])
            } catch {
                return fail(error.localizedDescription)
            }

        case .layoutPanelSet:
            var settings = persistence.loadSettings()
            var layout = (arguments["reset"] == "true" || arguments["reset"] == "1")
                ? WorkspaceLayoutState()
                : settings.workspaceLayout
            if let edgeRaw = arguments["assistant_dock_edge"], !edgeRaw.isEmpty {
                guard let edge = AssistantDockEdge(rawValue: edgeRaw.lowercased()) else {
                    return fail("invalid assistant_dock_edge: \(edgeRaw) (expected bottom, left, or right)")
                }
                layout.assistantDockEdge = edge
            }
            if let raw = arguments["assistant_pinned"], !raw.isEmpty {
                layout.assistantPinned = (raw == "true" || raw == "1")
            }
            if let raw = arguments["assistant_bottom_height"], let val = Double(raw) {
                layout.assistantBottomHeight = WorkspaceLayoutState.clamp(val, to: WorkspaceLayoutState.bottomHeightRange)
            }
            if let raw = arguments["assistant_side_width"], let val = Double(raw) {
                layout.assistantSideWidth = WorkspaceLayoutState.clamp(val, to: WorkspaceLayoutState.sideWidthRange)
            }
            if let raw = arguments["mcp_stream_pinned"], !raw.isEmpty {
                layout.mcpStreamPinned = (raw == "true" || raw == "1")
            }
            if let raw = arguments["mcp_stream_width"], let val = Double(raw) {
                layout.mcpStreamDrawerWidth = WorkspaceLayoutState.clamp(val, to: WorkspaceLayoutState.mcpWidthRange)
            }
            if let raw = arguments["ds_sidebar_width"], let val = Double(raw) {
                layout.designSystemSidebarWidth = WorkspaceLayoutState.clamp(val, to: WorkspaceLayoutState.dsSidebarWidthRange)
            }
            if let raw = arguments["app_inspector_width"], let val = Double(raw) {
                layout.appDesignerInspectorWidth = WorkspaceLayoutState.clamp(val, to: WorkspaceLayoutState.appInspectorWidthRange)
            }
            if let raw = arguments["asset_inspector_width"], let val = Double(raw) {
                layout.assetForgeInspectorWidth = WorkspaceLayoutState.clamp(val, to: WorkspaceLayoutState.forgeInspectorWidthRange)
            }
            settings.workspaceLayout = layout
            do {
                try persistence.saveSettings(settings)
                return encode([
                    "schema_version": 1,
                    "ok": true,
                    "assistant_dock_edge": layout.assistantDockEdge.rawValue,
                    "assistant_pinned": layout.assistantPinned,
                    "assistant_bottom_height": layout.assistantBottomHeight,
                    "assistant_side_width": layout.assistantSideWidth,
                    "mcp_stream_pinned": layout.mcpStreamPinned,
                    "mcp_stream_width": layout.mcpStreamDrawerWidth,
                    "ds_sidebar_width": layout.designSystemSidebarWidth,
                    "app_inspector_width": layout.appDesignerInspectorWidth,
                    "asset_inspector_width": layout.assetForgeInspectorWidth
                ])
            } catch {
                return fail(error.localizedDescription)
            }

        case .connectorAddCustom:
            guard let id = arguments["id"], !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return fail("missing required argument: id")
            }
            let displayName = arguments["display_name"] ?? id
            let issuerURL = arguments["issuer_url"] ?? ""
            let authURL = arguments["authorize_url"] ?? ""
            let tokenURL = arguments["token_url"] ?? ""
            let scopes = (arguments["scopes"] ?? "")
                .split(whereSeparator: { $0 == " " || $0 == "," })
                .map(String.init)
            let accountLabel = arguments["account_label"]
            let connectorsDir = arguments["connectors_dir"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
            let registry = connectorsDir.map { WebConnectorRegistryBridge(configDirectory: $0) } ?? WebConnectorRegistryBridge()
            do {
                let spec = try registry.addCustomService(
                    id: id,
                    displayName: displayName,
                    issuerURL: issuerURL,
                    authorizeURL: authURL,
                    tokenURL: tokenURL,
                    scopes: scopes,
                    accountLabel: accountLabel
                )
                return encode([
                    "schema_version": 1,
                    "ok": true,
                    "id": spec.id,
                    "display_name": spec.displayName,
                    "issuer_url": spec.issuer,
                    "source_layer": "user_custom",
                    "connectors_dir": registry.configDirectory.path
                ])
            } catch {
                return fail(error.localizedDescription)
            }

        case .connectorDiscoverOAuth:
            if !allowConnector {
                return StudioCommandResult(isError: true, json: #"{"schema_version":1,"ok":false,"policy_denied":true,"error":"pass --allow-connector-network to run RFC 9728/8414 OAuth discovery"}"#)
            }
            guard let rawURL = arguments["url"], !rawURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return fail("missing required argument: url")
            }
            let connectorsDir = arguments["connectors_dir"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
            let registry = connectorsDir.map { WebConnectorRegistryBridge(configDirectory: $0) } ?? WebConnectorRegistryBridge()
            final class DiscBox: @unchecked Sendable { var result: Result<OAuthDiscoverySummary, Error>? }
            let box = DiscBox()
            let sem = DispatchSemaphore(value: 0)
            Task {
                do {
                    box.result = .success(try await registry.discoverOAuth(resourceOrIssuerURL: rawURL))
                } catch {
                    box.result = .failure(error)
                }
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 20)
            guard let res = box.result else { return fail("OAuth discovery timed out") }
            switch res {
            case .success(let meta):
                var payload: [String: Any] = [
                    "schema_version": 1,
                    "ok": true,
                    "issuer": meta.issuer,
                    "authorize_url": meta.authorizeURL,
                    "token_url": meta.tokenURL,
                    "supports_pkce_s256": meta.supportsPKCES256
                ]
                if let reg = meta.registrationURL { payload["registration_url"] = reg }
                if let dev = meta.deviceAuthorizeURL { payload["device_authorize_url"] = dev }
                return encode(payload)
            case .failure(let err):
                return fail(err.localizedDescription)
            }

        case .mobbinSearch:
            guard let query = arguments["query"], !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return fail("missing required argument: query")
            }
            let platform = arguments["platform"] ?? "web"
            let limit = arguments["limit"].flatMap(Int.init) ?? 12
            let connectorsDir = arguments["connectors_dir"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
            let registry = connectorsDir.map { WebConnectorRegistryBridge(configDirectory: $0) } ?? WebConnectorRegistryBridge()
            let mobbin = MobbinBridgeService(registry: registry)
            final class MobbinBox: @unchecked Sendable { var result: Result<[MobbinScreenSummary], Error>? }
            let box = MobbinBox()
            let sem = DispatchSemaphore(value: 0)
            Task {
                do {
                    box.result = .success(try await mobbin.searchScreens(query: query, platform: platform, limit: limit))
                } catch {
                    box.result = .failure(error)
                }
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 25)
            guard let res = box.result else { return fail("Mobbin search timed out") }
            switch res {
            case .success(let screens):
                let list: [[String: Any]] = screens.map { s in
                    var row: [String: Any] = [
                        "id": s.id,
                        "app_name": s.appName,
                        "title": s.title,
                        "platform": s.platform,
                        "platform_display": s.platformDisplay
                    ]
                    if let img = s.imageURL { row["image_url"] = img }
                    return row
                }
                return encode([
                    "schema_version": 1,
                    "ok": true,
                    "query": query,
                    "platform": platform,
                    "count": list.count,
                    "screens": list
                ])
            case .failure(let err):
                return fail(MobbinBridgeService.toolMessage(for: err))
            }
        default:
            return fail("\(capabilityID.rawValue) runs through StudioToolDispatcher, not the disk executor")
        }
    }

    private static func resolveConversationScope(
        arguments: [String: String], persistence: DiskPersistenceStore
    ) -> ConversationScope? {
        let scope = (arguments["scope"] ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard ["", "global", "project"].contains(scope) else { return nil }
        if scope == "global" { return .global }
        let settings = persistence.loadSettings()
        let projects = persistence.loadProjects()
        if let projectID = arguments["project"]?.trimmingCharacters(in: .whitespacesAndNewlines), !projectID.isEmpty {
            return projects.contains { $0.id == projectID } ? .project(projectID) : nil
        }
        if scope.isEmpty && settings.assistantScopePreference == .global { return .global }
        if let active = settings.activeProjectID, projects.contains(where: { $0.id == active }) {
            return .project(active)
        }
        if let first = projects.first { return .project(first.id) }
        return scope.isEmpty ? .global : nil
    }

    static func exportContent(for ds: DesignSystemModel, target: String, variant: ThemeVariant?) -> String {
        guard let variant else { return ds.exportTarget(target) }
        // CSS needs the original variant tables to resolve values under the selected theme name.
        if target == "web-css" { return generateWebCSS(for: ds, variants: [variant]) }
        return ds.exportSnapshot(for: variant).exportTarget(target)
    }

    /// The CSS custom properties of every variant the system has, one block per variant.
    public static func generateWebCSS(for ds: DesignSystemModel) -> String {
        generateWebCSS(for: ds, variants: ds.themeVariants)
    }

    private static func generateWebCSS(for ds: DesignSystemModel, variants: [ThemeVariant]) -> String {
        let blocks = variants.map { ds.cssBlock(selector: "html[data-theme=\"\($0.rawValue)\"]", variant: $0) }
        return "/* Generated by Ferro Designer for \(ds.name) v\(ds.version) */\n" + blocks.joined(separator: "\n\n") + "\n"
    }
}
