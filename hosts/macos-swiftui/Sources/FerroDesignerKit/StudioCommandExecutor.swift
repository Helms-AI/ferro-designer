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

        switch capabilityID {
        case .designerStatus:
            let r = bridge.run(args: ["status", "--json"]); return StudioCommandResult(isError: r.exitCode != 0, json: r.stdout)
        case .designerTck:
            let r = bridge.run(args: ["tck", "--json"]); return StudioCommandResult(isError: r.exitCode != 0, json: r.stdout)
        case .dsGet:
            let systems = persistence.loadDesignSystems()
            let settings = persistence.loadSettings()
            let matchedDS: DesignSystemModel? = {
                if let systemID, !systemID.isEmpty {
                    return systems.first(where: { $0.id == systemID })
                }
                if let activeID = settings.activeDesignSystemID,
                   let active = systems.first(where: { $0.id == activeID }) {
                    return active
                }
                return systems.first
            }()
            if let ds = matchedDS {
                return encode([
                    "schema_version": 1,
                    "ok": true,
                    "id": ds.id,
                    "name": ds.name,
                    "version": ds.version,
                    "default_theme": ds.defaultTheme,
                    "lock_sha256": ds.computeLockSha256(),
                    "principles_count": ds.principles.count,
                    "tokens_count": ds.tokens.count,
                    "light_overrides_count": ds.lightTokenOverrides.count,
                    "type_scale_count": ds.typeScale.count,
                    "components_count": ds.components.count,
                    "component_names": ds.components.map(\.name),
                    "assets_count": ds.assets.count
                ])
            }
            if let systemID, !systemID.isEmpty {
                return fail("design system not found: \(systemID)")
            }
            var args = ["ds-inspect", "--json"]
            if let dataDir { args.append(contentsOf: ["--data-dir", dataDir]) }
            if let systemID { args.append(contentsOf: ["--system", systemID]) }
            if let templateName { args.append(contentsOf: ["--template", templateName]) }
            let r = bridge.run(args: args); return StudioCommandResult(isError: r.exitCode != 0, json: r.stdout)
        case .routerGet:
            let r = bridge.run(args: ["router", "--json"]); return StudioCommandResult(isError: r.exitCode != 0, json: r.stdout)
        case .gateAuditWcag:
            let r = bridge.run(args: ["gate-audit", "--json"]); return StudioCommandResult(isError: r.exitCode != 0, json: r.stdout)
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
            switch target {
            case "web-css":
                return encode(["schema_version": 1, "ok": true, "target": "web-css", "design_system_id": ds.id, "content": generateWebCSS(for: ds)])
            case "dtcg-2025":
                return encode(["schema_version": 1, "ok": true, "target": "dtcg-2025", "design_system_id": ds.id, "content": ds.exportDTCG2025JSON()])
            case "llms-txt":
                return encode(["schema_version": 1, "ok": true, "target": "llms-txt", "design_system_id": ds.id, "content": DesignAgentContractGenerator.generateLLMsTxt(designSystem: ds)])
            case "design-agent-md":
                return encode(["schema_version": 1, "ok": true, "target": "design-agent-md", "design_system_id": ds.id, "content": DesignAgentContractGenerator.generateDesignAgentMarkdown(designSystem: ds)])
            default:
                let mappedTarget = (target == "widget-catalog") ? "gen-ui-catalog" : target
                var args = ["ds-export", "--target", mappedTarget]
                if let dataDir { args.append(contentsOf: ["--data-dir", dataDir]) }
                if let systemID { args.append(contentsOf: ["--system", systemID]) }
                if let templateName { args.append(contentsOf: ["--template", templateName]) }
                let r = bridge.run(args: args)
                return StudioCommandResult(isError: r.exitCode != 0, json: r.stdout)
            }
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
        case .forgeObject3d:
            if !allowLocal3d {
                return StudioCommandResult(isError: true, json: #"{"schema_version":1,"ok":false,"policy_denied":true,"error":"pass --allow-local-3d-tools to invoke live asset generation"}"#)
            }
            guard let prompt = arguments["prompt"], !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return fail("missing required argument: prompt")
            }
            let modelID = arguments["model_id"] ?? "claude-sonnet"
            final class ResultBox: @unchecked Sendable { var result: Result<ForgeAsset, ForgeGenerationError>? }
            let box = ResultBox()
            let sem = DispatchSemaphore(value: 0)
            Task {
                box.result = await LiveHarnessAssetGenerator().generate(prompt: prompt, modelID: modelID, providerLabel: modelID, palette: .resolve(.ferro), currentAsset: nil)
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 55)
            guard let res = box.result else { return fail("asset generation timed out") }
            switch res {
            case .success(let asset):
                if let encoded = try? JSONEncoder().encode(asset) {
                    return StudioCommandResult(isError: false, json: String(decoding: encoded, as: UTF8.self))
                }
                return fail("failed to encode generated asset")
            case .failure(let err):
                return fail(err.errorDescription ?? "generation failed")
            }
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

        case .dsUpsertComponent:
            guard let name = arguments["name"], !name.isEmpty else { return fail("missing required argument: name") }
            guard case .success(var ds) = resolveExplicitDS() else {
                return fail("design system not found: \(systemID ?? "")")
            }
            let tier = arguments["tier"] ?? "molecule"
            let role = arguments["role"] ?? name.lowercased()
            let spec = ComponentSpec(name: name, tierLabel: tier, states: ["default", "hover", "focus", "disabled"], collapsePx: 320, roleContract: role)
            if let idx = ds.components.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) {
                ds.components[idx] = spec
            } else {
                ds.components.append(spec)
            }
            do {
                let lock = try persistence.saveDesignSystem(ds)
                return encode(["schema_version": 1, "ok": true, "design_system_id": ds.id, "component": name, "lock_sha256": lock])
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

        case .assistantAsk:
            let ds = resolveDS()
            let prompt = (arguments["prompt"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let settings = persistence.loadSettings()
            let scope = Self.resolveConversationScope(arguments: arguments, settings: settings)
            let convStore = ConversationPersistenceStore(rootURL: persistence.rootURL)
            var archive = convStore.loadArchive(for: scope)
            var active = ConversationPersistenceStore.ensureActiveThread(in: &archive, scope: scope)
            let summary = "Routed context prepared for \(ds.name) v\(ds.version) (\(ds.tokens.count) tokens, \(ds.components.count) components)."
            if !prompt.isEmpty {
                let now = ConversationPersistenceStore.isoTimestamp()
                if active.messages.isEmpty && active.title == "New conversation" {
                    active.title = ConversationPersistenceStore.deriveThreadTitle(from: prompt)
                }
                active.messages.append(AssistantMessage(
                    id: UUID().uuidString,
                    isUser: true,
                    author: "CLI/MCP",
                    modelLabel: "External",
                    text: prompt,
                    proposal: nil,
                    timestamp: now
                ))
                active.messages.append(AssistantMessage(
                    id: UUID().uuidString,
                    isUser: false,
                    author: "Ferro Assistant",
                    modelLabel: settings.assistantConfig.accessMode.label,
                    text: summary,
                    proposal: nil,
                    timestamp: now
                ))
                active.updatedAt = now
                if let idx = archive.threads.firstIndex(where: { $0.id == active.id }) {
                    archive.threads[idx] = active
                }
                archive.activeThreadID = active.id
                try? convStore.saveArchive(archive, for: scope)
            }
            return encode([
                "schema_version": 1,
                "ok": true,
                "design_system_id": ds.id,
                "scope": scope.storageKey,
                "thread_id": active.id,
                "prompt": prompt,
                "summary": summary
            ])

        case .designExtractReferenceDNA:
            guard let imgPath = arguments["image_path"], !imgPath.isEmpty else { return fail("missing required argument: image_path") }
            let url = URL(fileURLWithPath: imgPath)
            switch ReferenceDNAExtractorService.sampleDominantPalette(imageURL: url) {
            case .success(let swatches):
                return encode(["schema_version": 1, "ok": true, "swatches": swatches.map { ["hex": $0.hex, "role": $0.role, "proportion": $0.proportion] }])
            case .failure(let err):
                return fail(err.localizedDescription)
            }

        case .releaseCut:
            guard case .success(var ds) = resolveExplicitDS() else {
                return fail("design system not found: \(systemID ?? "")")
            }
            let prev = ds
            let bump = SemVerBump(rawValue: (arguments["bump"] ?? "patch").lowercased()) ?? .patch
            let nextVersion = ReleaseManagerService.bumpVersion(ds.version, by: bump)
            ds.version = nextVersion
            let bundleURL = persistence.bundleDirectoryURL(for: ds.id)
            do {
                let lock = try persistence.saveDesignSystem(ds)
                try ReleaseManagerService.writeAgentContracts(for: ds, bundleURL: bundleURL, version: nextVersion, lockSha256: lock)
                let rel = DesignSystemRelease(version: nextVersion, previousVersion: prev.version, lockSha256: lock, changelogLines: ReleaseManagerService.computeChangelog(previous: prev, current: ds), storageResults: [], syncedRepos: [])
                var hist = ReleaseManagerService.loadReleases(bundleURL: bundleURL)
                hist.insert(rel, at: 0)
                try ReleaseManagerService.saveReleases(hist, bundleURL: bundleURL)
                return encode(["schema_version": 1, "ok": true, "design_system_id": ds.id, "version": nextVersion, "lock_sha256": lock])
            } catch {
                return fail(error.localizedDescription)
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

        case .wizardStart:
            let flow = WizardFlowKind(rawValue: arguments["flow"] ?? "creativeDirection") ?? .creativeDirection
            let goal = arguments["goal"] ?? flow.title
            let domainTag = arguments["domain_tag"]
            let ds = resolveDS()
            let ctx = AssistantContext(screen: .designSystem, executionMode: .autoParallel, palette: .resolve(.ferro), designSystem: ds)
            final class WizBox: @unchecked Sendable { var session: WizardSession? }
            let box = WizBox()
            let sem = DispatchSemaphore(value: 0)
            Task {
                box.session = await AdaptiveWizardEngine.startSession(flow: flow, goal: goal, domainTag: domainTag, context: ctx)
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 10)
            guard let session = box.session else { return fail("failed to start wizard session") }
            var sessions = persistence.loadWizardSessions()
            sessions.insert(session, at: 0)
            try? persistence.saveWizardSessions(sessions)
            return encode(["schema_version": 1, "ok": true, "session_id": session.id, "flow": session.flow.rawValue, "step_index": session.currentStepIndex])

        case .wizardStep:
            guard let sessionID = arguments["session_id"], !sessionID.isEmpty else { return fail("missing required argument: session_id") }
            var sessions = persistence.loadWizardSessions()
            guard let sIdx = sessions.firstIndex(where: { $0.id == sessionID }) else { return fail("wizard session not found: \(sessionID)") }
            let current = sessions[sIdx]
            let optIDs = (arguments["option_id"] ?? "").split(separator: ",").map(String.init).filter { !$0.isEmpty }
            let sel = WizardStepSelection(selectedOptionIds: optIDs, controlOverrides: [:], freeformText: arguments["freeform_text"] ?? "")
            let ctx = AssistantContext(screen: .designSystem, executionMode: .autoParallel, palette: .resolve(.ferro), designSystem: current.accumulatedDraft.designSystem ?? resolveDS())
            final class WizBox: @unchecked Sendable { var session: WizardSession? }
            let box = WizBox()
            let sem = DispatchSemaphore(value: 0)
            Task {
                box.session = await AdaptiveWizardEngine.advanceSession(current, selection: sel, context: ctx)
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 10)
            guard let next = box.session else { return fail("failed to advance wizard session") }
            sessions[sIdx] = next
            try? persistence.saveWizardSessions(sessions)
            return encode(["schema_version": 1, "ok": true, "session_id": next.id, "step_index": next.currentStepIndex])

        case .wizardApply:
            guard let sessionID = arguments["session_id"], !sessionID.isEmpty else { return fail("missing required argument: session_id") }
            var sessions = persistence.loadWizardSessions()
            guard let sIdx = sessions.firstIndex(where: { $0.id == sessionID }) else { return fail("wizard session not found: \(sessionID)") }
            var session = sessions[sIdx]
            if let draftDS = session.accumulatedDraft.designSystem {
                let targetDS = resolveDS()
                var updated = draftDS
                updated.id = targetDS.id
                updated.name = targetDS.name
                _ = try? persistence.saveDesignSystem(updated)
            }
            session.applied = true
            session.updatedAt = ISO8601DateFormatter().string(from: Date())
            sessions[sIdx] = session
            try? persistence.saveWizardSessions(sessions)
            return encode(["schema_version": 1, "ok": true, "session_id": session.id, "applied": true])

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
            let settings = persistence.loadSettings()
            let scope = Self.resolveConversationScope(arguments: arguments, settings: settings)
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
            let settings = persistence.loadSettings()
            let scope = Self.resolveConversationScope(arguments: arguments, settings: settings)
            let convStore = ConversationPersistenceStore(rootURL: persistence.rootURL)
            var archive = convStore.loadArchive(for: scope)
            let rawTitle = (arguments["title"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let title = rawTitle.isEmpty ? "New conversation" : rawTitle
            let now = ConversationPersistenceStore.isoTimestamp()
            let thread = AssistantThread(id: UUID().uuidString, title: title, scope: scope, createdAt: now, updatedAt: now, messages: [])
            archive.threads.insert(thread, at: 0)
            archive.activeThreadID = thread.id
            do {
                try convStore.saveArchive(archive, for: scope)
                return encode(["schema_version": 1, "ok": true, "scope": scope.storageKey, "thread_id": thread.id, "title": thread.title])
            } catch {
                return fail(error.localizedDescription)
            }

        case .assistantThreadSelect:
            guard let threadID = arguments["thread_id"], !threadID.isEmpty else {
                return fail("missing required argument: thread_id")
            }
            let settings = persistence.loadSettings()
            let scope = Self.resolveConversationScope(arguments: arguments, settings: settings)
            let convStore = ConversationPersistenceStore(rootURL: persistence.rootURL)
            var archive = convStore.loadArchive(for: scope)
            guard let found = archive.threads.first(where: { $0.id == threadID }) else {
                return fail("thread not found: \(threadID)")
            }
            archive.activeThreadID = found.id
            do {
                try convStore.saveArchive(archive, for: scope)
                return encode(["schema_version": 1, "ok": true, "scope": scope.storageKey, "thread_id": found.id, "title": found.title, "message_count": found.messages.count])
            } catch {
                return fail(error.localizedDescription)
            }

        case .assistantThreadClear:
            let settings = persistence.loadSettings()
            let scope = Self.resolveConversationScope(arguments: arguments, settings: settings)
            let convStore = ConversationPersistenceStore(rootURL: persistence.rootURL)
            var archive = convStore.loadArchive(for: scope)
            let targetID = arguments["thread_id"].flatMap { $0.isEmpty ? nil : $0 } ?? archive.activeThreadID
            guard let targetID, let idx = archive.threads.firstIndex(where: { $0.id == targetID }) else {
                return fail("thread not found")
            }
            archive.threads[idx].messages = []
            archive.threads[idx].updatedAt = ConversationPersistenceStore.isoTimestamp()
            do {
                try convStore.saveArchive(archive, for: scope)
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

        case .connectorList:
            let connectorsDir = arguments["connectors_dir"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
            let registry = connectorsDir.map { WebConnectorRegistryBridge(configDirectory: $0) } ?? WebConnectorRegistryBridge()
            let records = registry.buildConnectorRecords(
                secretStore: KeychainSecretStore(),
                configuredMcpServers: [],
                claudeAuth: nil
            )
            let rows: [[String: Any]] = records.map { rec in
                var row: [String: Any] = [
                    "id": rec.id,
                    "name": rec.name,
                    "category": rec.category,
                    "category_display": rec.categoryDisplayName,
                    "status": rec.status,
                    "is_connected": rec.isConnected,
                    "source_layer": rec.sourceLayer,
                    "blocked_by_policy": rec.blockedByPolicy,
                    "account_count": rec.accounts.count,
                    "accounts": rec.accounts.map { ["account": $0.accountHandleID, "label": $0.label, "is_default": $0.isDefault, "status": $0.status] as [String: Any] }
                ]
                if let label = rec.defaultAccountLabel { row["default_account"] = label }
                if let portal = rec.portalURL { row["portal_url"] = portal }
                return row
            }
            return encode([
                "schema_version": 1,
                "ok": true,
                "connectors_dir": registry.configDirectory.path,
                "provider_count": rows.count,
                "providers": rows
            ])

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
                return fail(err.localizedDescription)
            }
        default:
            return fail("\(capabilityID.rawValue) runs through StudioToolDispatcher, not the disk executor")
        }
    }

    private static func resolveConversationScope(arguments: [String: String], settings: AppSettings) -> ConversationScope {
        let explicitScope = (arguments["scope"] ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if explicitScope == "global" {
            return .global
        }
        if let explicitProj = arguments["project"], !explicitProj.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .project(explicitProj.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if settings.assistantScopePreference == .global {
            return .global
        }
        if let activeProj = settings.activeProjectID, !activeProj.isEmpty {
            return .project(activeProj)
        }
        return .global
    }

    /// Generates complete Dark & Light CSS custom properties safe for direct web consumption.
    public static func generateWebCSS(for ds: DesignSystemModel) -> String {
        func formatCSSFontStack(role: String, rawFamily: String) -> String {
            let trimmed = rawFamily.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.contains(",") { return trimmed }
            let lower = trimmed.lowercased()
            if lower == "system ui" || lower == "system-ui" || lower == "sf pro" {
                return #"-apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif"#
            }
            let isMono = (role.lowercased() == "mono") || lower.contains("mono") || lower.contains("code") || lower.contains("courier")
            let quoted = trimmed.contains(" ") ? "\"\(trimmed)\"" : trimmed
            if isMono {
                return "\(quoted), ui-monospace, SFMono-Regular, Menlo, monospace"
            }
            if role.lowercased() == "sans" {
                return #"\#(quoted), -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif"#
            }
            return "\(quoted), sans-serif"
        }

        func buildBlock(selector: String, lightMode: Bool) -> String {
            var lines = ["\(selector) {"]
            var seen = Set<String>()
            var resolvedByName: [String: String] = [:]
            for tok in ds.tokens {
                let cssName = "--" + tok.name.replacingOccurrences(of: ".", with: "-")
                guard seen.insert(cssName).inserted else { continue }
                let resolved = ds.resolvedTokenValue(named: tok.name, lightMode: lightMode, fallback: tok.value)
                    .replacingOccurrences(of: "{", with: "")
                    .replacingOccurrences(of: "}", with: "")
                resolvedByName[tok.name] = resolved
                if tok.name.hasPrefix("font.") {
                    let role = String(tok.name.dropFirst("font.".count))
                    lines.append("  \(cssName): \(formatCSSFontStack(role: role, rawFamily: resolved));")
                } else {
                    lines.append("  \(cssName): \(resolved);")
                }
            }
            // Ensure canonical font stacks are valid CSS with sensible fallbacks
            var resolvedFonts = ds.fontFamilies
            if resolvedFonts["display"] == nil, let f = ds.typeScale.first(where: { $0.role.lowercased().contains("display") })?.family {
                resolvedFonts["display"] = f
            }
            if resolvedFonts["sans"] == nil, let f = ds.typeScale.first(where: { $0.role.lowercased().contains("body") })?.family {
                resolvedFonts["sans"] = f
            }
            if resolvedFonts["mono"] == nil, let f = ds.typeScale.first(where: { $0.role.lowercased().contains("code") })?.family {
                resolvedFonts["mono"] = f
            }
            for (role, family) in resolvedFonts.sorted(by: { $0.key < $1.key }) {
                let key = "--font-\(role)"
                if seen.insert(key).inserted {
                    lines.append("  \(key): \(formatCSSFontStack(role: role, rawFamily: family));")
                }
            }
            // Mirror resolved canvas/surface/elevated onto elevation variables so Light/Dark polarity never diverges
            for step in ds.surfaceElevation {
                let key = "--elevation-\(step.level)-bg"
                if seen.insert(key).inserted {
                    let mirror: String?
                    switch step.level {
                    case 0: mirror = resolvedByName["color.canvas"]
                    case 1: mirror = resolvedByName["color.surface"]
                    case 2: mirror = resolvedByName["color.elevated"]
                    default: mirror = nil
                    }
                    let val = mirror ?? (lightMode ? step.lightHex : step.darkHex)
                    lines.append("  \(key): \(val);")
                }
            }
            if !seen.contains("--radius-sm") { lines.append("  --radius-sm: 4px;") }
            if !seen.contains("--space-4") { lines.append("  --space-4: 16px;") }
            lines.append("}")
            return lines.joined(separator: "\n")
        }
        return [
            "/* Generated by Ferro Designer for \(ds.name) v\(ds.version) */",
            buildBlock(selector: "html[data-theme=\"dark\"]", lightMode: false),
            "",
            buildBlock(selector: "html[data-theme=\"light\"]", lightMode: true)
        ].joined(separator: "\n") + "\n"
    }
}
