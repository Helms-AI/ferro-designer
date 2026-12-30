import Foundation
import FerroDesignerKit

enum FerroDesignerCLI {
    static let version = "0.1.0"

    static var mcpTools: [[String: Any]] { [
        tool("designer_status", "Emit runtime version, 7 contracts, execution modes, and targets"),
        tool("designer_tck", "Run all 7 zero-vtable contract TCK suites"),
        tool("ds_get", "Inspect a persisted design system bundle and SHA-256 lock", props: [
            "system": ["type": "string", "description": "Design system slug ID"],
            "data_dir": ["type": "string", "description": "Optional Ferro Designer data directory"]
        ]),
        tool("export_bundle", "Compile a design system to a target format", props: [
            "system": ["type": "string", "description": "Design system slug ID (or omit with template='ferro-core')"],
            "target": ["type": "string", "description": "ferro-ui, dtcg-json, tailwind-v4, react-ts, swiftui, three-3d, html-pdf, or widget-catalog"],
            "template": ["type": "string", "description": "Optional template name (ferro-core)"],
            "data_dir": ["type": "string", "description": "Optional Ferro Designer data directory"]
        ]),
        tool("router_get", "List actually detected local AI harnesses alphabetically"),
        tool("gate_audit_wcag", "Audit all 6 official palettes against WCAG 2.1 AA/AAA"),
        tool("project_list", "List persisted GitHub Projects from projects.json", props: [
            "data_dir": ["type": "string", "description": "Optional Ferro Designer data directory"]
        ]),
        tool("storage_sync", "Sync design system bundle to configured storage provider (requires --allow-storage-sync)", props: [
            "system": ["type": "string", "description": "Design system slug ID"],
            "provider": ["type": "string", "description": "Storage provider ID (default: local-vault)"]
        ]),
        tool("connector_connect", "Start PKCE OAuth flow for a connector (requires --allow-connector-network)", props: [
            "connector": ["type": "string", "description": "claude-design, figma, or mobbin"]
        ]),
        tool("forge_object_3d", "Generate a live 2D/3D asset using an installed local harness (requires --allow-local-3d-tools)", props: [
            "prompt": ["type": "string", "description": "Object description"],
            "model_id": ["type": "string", "description": "Optional model ID from router_get"]
        ]),
        tool("widget_catalog_export", "Export constrained token-bound adaptive widget catalog", props: [
            "system": ["type": "string", "description": "Design system slug ID"],
            "data_dir": ["type": "string", "description": "Optional Ferro Designer data directory"]
        ]),
        tool("repo_design_context", "Return live bound Design System tokens, component contracts, assets, and adherence violations for a repo", props: [
            "repo_path": ["type": "string", "description": "Local repository checkout path"],
            "repo": ["type": "string", "description": "GitHub owner/repo full name"],
            "data_dir": ["type": "string", "description": "Optional Ferro Designer data directory"]
        ]),
        tool("audit_repo", "Scan repository against active Design System adherence rules (schema_version: 1)", props: [
            "repo_path": ["type": "string", "description": "Local repository checkout path"],
            "system": ["type": "string", "description": "Design system slug ID"],
            "data_dir": ["type": "string", "description": "Optional Ferro Designer data directory"]
        ]),
        tool("component_parity", "Return cross-repo component implementation parity matrix for a project", props: [
            "project": ["type": "string", "description": "Project slug ID"],
            "data_dir": ["type": "string", "description": "Optional Ferro Designer data directory"]
        ]),
        tool("ds_assets", "List bundled assets with absolute paths and categories for a design system", props: [
            "system": ["type": "string", "description": "Design system slug ID"],
            "data_dir": ["type": "string", "description": "Optional Ferro Designer data directory"]
        ])
    ] }

    private static func tool(_ name: String, _ description: String, props: [String: [String: String]] = [:]) -> [String: Any] {
        [
            "name": name,
            "description": description,
            "inputSchema": ["type": "object", "properties": props]
        ]
    }

    static func run() -> Int32 {
        let args = Array(CommandLine.arguments.dropFirst())
        let cmd = args.first ?? "help"
        let jsonMode = args.contains("--json")
        let allowStorage = args.contains("--allow-storage-sync")
        let allowConnector = args.contains("--allow-connector-network")
        let allowLocal3d = args.contains("--allow-local-3d-tools")

        func flagValue(_ name: String) -> String? {
            guard let idx = args.firstIndex(of: name), idx + 1 < args.count else { return nil }
            return args[idx + 1]
        }

        let target = flagValue("--target") ?? "ferro-ui"
        let dataDir = flagValue("--data-dir")
        let systemID = flagValue("--system")
        let templateName = flagValue("--template")

        if cmd == "--version" || cmd == "-V" {
            print("ferro-designer \(version)")
            return 0
        }

        if cmd == "mcp" {
            runMcpStdioLoop(allowStorage: allowStorage, allowConnector: allowConnector, allowLocal3d: allowLocal3d)
            return 0
        }

        if cmd == "audit" {
            return runAuditCommand(args: Array(args.dropFirst()), jsonMode: jsonMode)
        }

        let bridge = FerroCoreBridge()
        switch cmd {
        case "status":
            return emitCore(bridge, args: jsonMode ? ["status", "--json"] : ["status"])
        case "tck":
            return emitCore(bridge, args: ["tck", "--json"])
        case "router":
            return emitCore(bridge, args: ["router", "--json"])
        case "gate-audit":
            return emitCore(bridge, args: ["gate-audit", "--json"])
        case "projects":
            var coreArgs = ["projects", "--json"]
            if let dataDir { coreArgs.append(contentsOf: ["--data-dir", dataDir]) }
            return emitCore(bridge, args: coreArgs)
        case "ds-inspect":
            var coreArgs = ["ds-inspect", "--json"]
            if let dataDir { coreArgs.append(contentsOf: ["--data-dir", dataDir]) }
            if let systemID { coreArgs.append(contentsOf: ["--system", systemID]) }
            if let templateName { coreArgs.append(contentsOf: ["--template", templateName]) }
            return emitCore(bridge, args: coreArgs)
        case "ds-export":
            var coreArgs = ["ds-export", "--target", target]
            if let dataDir { coreArgs.append(contentsOf: ["--data-dir", dataDir]) }
            if let systemID { coreArgs.append(contentsOf: ["--system", systemID]) }
            if let templateName { coreArgs.append(contentsOf: ["--template", templateName]) }
            return emitCore(bridge, args: coreArgs)
        case "storage-sync":
            var coreArgs = ["storage-sync"]
            if jsonMode { coreArgs.append("--json") }
            if allowStorage { coreArgs.append("--allow-storage-sync") }
            return emitCore(bridge, args: coreArgs)
        case "connector-connect":
            var coreArgs = ["connector-connect"]
            if jsonMode { coreArgs.append("--json") }
            if allowConnector { coreArgs.append("--allow-connector-network") }
            return emitCore(bridge, args: coreArgs)
        case "help", "--help", "-h":
            return emitCore(bridge, args: jsonMode ? ["help", "--json"] : ["help", "--llms"])
        default:
            print(#"{"schema_version":1,"ok":false,"error":"unknown command: \#(cmd)"}"#)
            return 1
        }
    }

    private static func runAuditCommand(args: [String], jsonMode: Bool) -> Int32 {
        func flagValue(_ name: String) -> String? {
            guard let idx = args.firstIndex(of: name), idx + 1 < args.count else { return nil }
            return args[idx + 1]
        }

        guard let repoPath = flagValue("--repo"), !repoPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            print(#"{"schema_version":1,"ok":false,"error":"missing required flag: --repo <path>"}"#)
            return 2
        }
        let strict = args.contains("--strict")
        let dataDir = flagValue("--data-dir")
        let systemID = flagValue("--system")

        let persistence = DiskPersistenceStore(
            rootURL: dataDir.map { URL(fileURLWithPath: $0, isDirectory: true) }
        )
        let systems = persistence.loadDesignSystems()
        let selectedDS: DesignSystemModel
        if let systemID, !systemID.isEmpty {
            if let found = systems.first(where: { $0.id == systemID }) {
                selectedDS = found
            } else if systemID == "ferro-core" {
                selectedDS = DesignSystemModel.ferroCoreDefault()
            } else {
                print(#"{"schema_version":1,"ok":false,"error":"design system not found: \#(systemID)"}"#)
                return 2
            }
        } else {
            selectedDS = systems.first ?? DesignSystemModel.ferroCoreDefault()
        }

        let repoURL = URL(fileURLWithPath: repoPath, isDirectory: true).standardizedFileURL
        let detected = LiveGitHubService().detectRepoStack(at: repoURL)
        let syncPath = detected?.syncPath ?? ""
        let expected = syncPath.isEmpty ? nil : selectedDS.expectedTokenFileContent(platformTarget: detected?.platformTarget ?? "", syncPath: syncPath)
        let baselines = persistence.loadAdherenceBaselines()
        let repoKey = repoURL.path
        let report = DesignAdherenceScanner.scan(
            repoRoot: repoURL,
            repoFullName: repoURL.lastPathComponent,
            syncPath: syncPath,
            designSystem: selectedDS,
            expectedSyncedContent: expected,
            previousBaseline: baselines[repoKey]
        )

        if jsonMode {
            let violationRows: [[String: Any]] = report.violations.map { v in
                var row: [String: Any] = [
                    "location": v.location,
                    "file_path": v.filePath,
                    "line": v.line,
                    "column": v.column,
                    "category": v.category.rawValue,
                    "severity": v.severity.rawValue,
                    "snippet": v.snippet,
                    "found_value": v.foundValue,
                    "message": v.message
                ]
                if let tok = v.suggestedToken { row["suggested_token"] = tok }
                if let val = v.suggestedValue { row["suggested_value"] = val }
                return row
            }
            let payload: [String: Any] = [
                "schema_version": 1,
                "ok": !strict || report.violationCount == 0,
                "repo_path": report.localPath,
                "design_system_id": selectedDS.id,
                "scanned_files": report.scannedFiles,
                "violation_count": report.violationCount,
                "baseline_count": report.baselineCount,
                "delta": report.delta,
                "violations": violationRows
            ]
            if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
                FileHandle.standardOutput.write(data)
                FileHandle.standardOutput.write(Data("\n".utf8))
            }
        } else {
            print("Audit \(report.repoFullName) (\(selectedDS.id)): \(report.violationCount) violations across \(report.scannedFiles) files (baseline \(report.baselineCount), delta \(report.delta))")
            for v in report.violations {
                print("  [\(v.severity.rawValue)] \(v.location) \(v.category.rawValue): \(v.message)")
            }
        }
        return (strict && report.violationCount > 0) ? 1 : 0
    }

    private static func emitCore(_ bridge: FerroCoreBridge, args: [String]) -> Int32 {
        let res = bridge.run(args: args)
        if !res.stdout.isEmpty {
            FileHandle.standardOutput.write(Data(res.stdout.utf8))
        }
        if !res.stderr.isEmpty {
            FileHandle.standardError.write(Data(res.stderr.utf8))
        }
        return res.exitCode
    }

    public static func handleMcpRequest(
        _ line: String,
        bridge: FerroCoreBridge,
        allowStorage: Bool,
        allowConnector: Bool,
        allowLocal3d: Bool = false
    ) -> String? {
        guard let data = line.data(using: .utf8),
              let req = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let method = req["method"] as? String else {
            return nil
        }
        if method.hasPrefix("notifications/") { return nil }
        let id = req["id"] ?? NSNull()

        let response: [String: Any]
        switch method {
        case "initialize":
            response = [
                "jsonrpc": "2.0",
                "id": id,
                "result": [
                    "protocolVersion": "2024-11-05",
                    "serverInfo": ["name": "ferro-designer", "version": version],
                    "capabilities": ["tools": [:] as [String: Any]]
                ]
            ]
        case "tools/list":
            response = [
                "jsonrpc": "2.0",
                "id": id,
                "result": ["tools": mcpTools]
            ]
        case "tools/call":
            let params = req["params"] as? [String: Any] ?? [:]
            let name = params["name"] as? String ?? ""
            let toolArgs = params["arguments"] as? [String: Any] ?? [:]
            let (isErr, text) = dispatchTool(
                name: name,
                arguments: toolArgs,
                bridge: bridge,
                allowStorage: allowStorage,
                allowConnector: allowConnector,
                allowLocal3d: allowLocal3d
            )
            response = [
                "jsonrpc": "2.0",
                "id": id,
                "result": [
                    "isError": isErr,
                    "content": [["type": "text", "text": text]]
                ]
            ]
        default:
            response = [
                "jsonrpc": "2.0",
                "id": id,
                "error": ["code": -32601, "message": "Method not found: \(method)"]
            ]
        }
        guard let outData = try? JSONSerialization.data(withJSONObject: response, options: [.sortedKeys, .withoutEscapingSlashes]) else {
            return nil
        }
        return String(decoding: outData, as: UTF8.self)
    }

    private static func dispatchTool(
        name: String,
        arguments: [String: Any],
        bridge: FerroCoreBridge,
        allowStorage: Bool,
        allowConnector: Bool,
        allowLocal3d: Bool
    ) -> (Bool, String) {
        let dataDir = arguments["data_dir"] as? String
        let systemID = arguments["system"] as? String
        let target = (arguments["target"] as? String) ?? "ferro-ui"
        let templateName = arguments["template"] as? String

        let auditURL = dataDir.map { URL(fileURLWithPath: $0, isDirectory: true).appendingPathComponent("audit.jsonl") }
        let auditLogger = AuditLogger(fileURL: auditURL)
        defer {
            auditLogger.append(category: "mcp", detail: "tools/call \(name)")
        }

        switch name {
        case "repo_design_context":
            let persistence = DiskPersistenceStore(rootURL: dataDir.map { URL(fileURLWithPath: $0, isDirectory: true) })
            let projects = persistence.loadProjects()
            let systems = persistence.loadDesignSystems()
            let repoPath = (arguments["repo_path"] as? String) ?? ""
            let repoName = (arguments["repo"] as? String) ?? ""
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
            let ds = matchedProject.flatMap { p in systems.first(where: { $0.id == p.designSystemId }) }
                ?? systems.first
                ?? DesignSystemModel.ferroCoreDefault()
            let bundleDir = persistence.bundleDirectoryURL(for: ds.id)
            let assets: [[String: String]] = ds.assets.map { a in
                [
                    "id": a.id,
                    "name": a.name,
                    "category": a.category,
                    "relative_path": a.relativePath,
                    "absolute_path": bundleDir.appendingPathComponent(a.relativePath).path
                ]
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
            let payload: [String: Any] = [
                "schema_version": 1,
                "project_id": matchedProject?.id ?? "",
                "design_system": ["id": ds.id, "name": ds.name, "version": ds.version, "default_theme": ds.defaultTheme],
                "tokens": ds.tokens.map { ["name": $0.name, "tier": $0.tier.rawValue, "type": $0.dtcgType, "value": $0.value] },
                "light_token_overrides": ds.lightTokenOverrides,
                "dark_token_overrides": ds.darkTokenOverrides,
                "components": ds.components.map { ["name": $0.name, "tier": $0.tierLabel, "role": $0.roleContract] },
                "assets": assets,
                "violations": violations
            ]
            if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .withoutEscapingSlashes]) {
                return (false, String(decoding: data, as: UTF8.self))
            }
            return (true, #"{"schema_version":1,"ok":false,"error":"failed to encode repo_design_context"}"#)
        case "audit_repo":
            guard let repoPath = arguments["repo_path"] as? String, !repoPath.isEmpty else {
                return (true, #"{"schema_version":1,"ok":false,"error":"missing required argument: repo_path"}"#)
            }
            let persistence = DiskPersistenceStore(rootURL: dataDir.map { URL(fileURLWithPath: $0, isDirectory: true) })
            let systems = persistence.loadDesignSystems()
            let ds = systemID.flatMap { id in systems.first(where: { $0.id == id }) }
                ?? systems.first
                ?? DesignSystemModel.ferroCoreDefault()
            let repoURL = URL(fileURLWithPath: repoPath, isDirectory: true).standardizedFileURL
            let detected = LiveGitHubService().detectRepoStack(at: repoURL)
            let syncPath = detected?.syncPath ?? ""
            let expected = syncPath.isEmpty ? nil : ds.expectedTokenFileContent(platformTarget: detected?.platformTarget ?? "", syncPath: syncPath)
            let report = DesignAdherenceScanner.scan(
                repoRoot: repoURL,
                repoFullName: repoURL.lastPathComponent,
                syncPath: syncPath,
                designSystem: ds,
                expectedSyncedContent: expected
            )
            let payload: [String: Any] = [
                "schema_version": 1,
                "repo_path": report.localPath,
                "design_system_id": ds.id,
                "scanned_files": report.scannedFiles,
                "violation_count": report.violationCount,
                "violations": report.violations.map {
                    ["location": $0.location, "category": $0.category.rawValue, "severity": $0.severity.rawValue, "found_value": $0.foundValue, "message": $0.message]
                }
            ]
            if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .withoutEscapingSlashes]) {
                return (false, String(decoding: data, as: UTF8.self))
            }
            return (true, #"{"schema_version":1,"ok":false,"error":"failed to encode audit_repo"}"#)
        case "component_parity":
            let persistence = DiskPersistenceStore(rootURL: dataDir.map { URL(fileURLWithPath: $0, isDirectory: true) })
            let projects = persistence.loadProjects()
            let systems = persistence.loadDesignSystems()
            let projectID = arguments["project"] as? String
            guard let proj = projectID.flatMap({ id in projects.first(where: { $0.id == id }) }) ?? projects.first else {
                return (false, #"{"schema_version":1,"rows":[]}"#)
            }
            let ds = systems.first(where: { $0.id == proj.designSystemId }) ?? systems.first ?? DesignSystemModel.ferroCoreDefault()
            let rows = ComponentParityService.scanParity(designSystem: ds, repos: proj.repos)
            let encoded = rows.map { row -> [String: Any] in
                [
                    "component_name": row.componentName,
                    "ferro_ui_control_id": row.ferroUIControlId,
                    "matches": row.matches.map {
                        ["repo": $0.repoFullName, "platform": $0.platformLabel, "status": $0.status.rawValue, "file_path": $0.filePath, "symbol": $0.symbolName]
                    }
                ]
            }
            if let data = try? JSONSerialization.data(withJSONObject: ["schema_version": 1, "project_id": proj.id, "design_system_id": ds.id, "rows": encoded], options: [.sortedKeys, .withoutEscapingSlashes]) {
                return (false, String(decoding: data, as: UTF8.self))
            }
            return (true, #"{"schema_version":1,"ok":false,"error":"failed to encode component_parity"}"#)
        case "ds_assets":
            let persistence = DiskPersistenceStore(rootURL: dataDir.map { URL(fileURLWithPath: $0, isDirectory: true) })
            let systems = persistence.loadDesignSystems()
            let ds = systemID.flatMap { id in systems.first(where: { $0.id == id }) }
                ?? systems.first
                ?? DesignSystemModel.ferroCoreDefault()
            let bundleDir = persistence.bundleDirectoryURL(for: ds.id)
            let assets: [[String: String]] = ds.assets.map { a in
                [
                    "id": a.id,
                    "name": a.name,
                    "category": a.category,
                    "mime_type": a.mimeType,
                    "relative_path": a.relativePath,
                    "absolute_path": bundleDir.appendingPathComponent(a.relativePath).path
                ]
            }
            if let data = try? JSONSerialization.data(withJSONObject: ["schema_version": 1, "design_system_id": ds.id, "assets": assets], options: [.sortedKeys, .withoutEscapingSlashes]) {
                return (false, String(decoding: data, as: UTF8.self))
            }
            return (true, #"{"schema_version":1,"ok":false,"error":"failed to encode ds_assets"}"#)
        case "designer_status":
            let r = bridge.run(args: ["status", "--json"]); return (r.exitCode != 0, r.stdout)
        case "designer_tck":
            let r = bridge.run(args: ["tck", "--json"]); return (r.exitCode != 0, r.stdout)
        case "ds_get":
            var args = ["ds-inspect", "--json"]
            if let dataDir { args.append(contentsOf: ["--data-dir", dataDir]) }
            if let systemID { args.append(contentsOf: ["--system", systemID]) }
            if let templateName { args.append(contentsOf: ["--template", templateName]) }
            let r = bridge.run(args: args); return (r.exitCode != 0, r.stdout)
        case "export_bundle":
            let mappedTarget = (target == "widget-catalog") ? "gen-ui-catalog" : target
            var args = ["ds-export", "--target", mappedTarget]
            if let dataDir { args.append(contentsOf: ["--data-dir", dataDir]) }
            if let systemID { args.append(contentsOf: ["--system", systemID]) }
            if let templateName { args.append(contentsOf: ["--template", templateName]) }
            let r = bridge.run(args: args); return (r.exitCode != 0, r.stdout)
        case "widget_catalog_export":
            var args = ["ds-export", "--target", "gen-ui-catalog"]
            if let dataDir { args.append(contentsOf: ["--data-dir", dataDir]) }
            if let systemID { args.append(contentsOf: ["--system", systemID]) }
            let r = bridge.run(args: args); return (r.exitCode != 0, r.stdout)
        case "router_get":
            let r = bridge.run(args: ["router", "--json"]); return (r.exitCode != 0, r.stdout)
        case "gate_audit_wcag":
            let r = bridge.run(args: ["gate-audit", "--json"]); return (r.exitCode != 0, r.stdout)
        case "project_list":
            var args = ["projects", "--json"]
            if let dataDir { args.append(contentsOf: ["--data-dir", dataDir]) }
            let r = bridge.run(args: args); return (r.exitCode != 0, r.stdout)
        case "forge_object_3d":
            if !allowLocal3d {
                return (true, #"{"schema_version":1,"ok":false,"policy_denied":true,"error":"pass --allow-local-3d-tools to invoke live asset generation"}"#)
            }
            guard let prompt = arguments["prompt"] as? String, !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return (true, #"{"schema_version":1,"ok":false,"error":"missing required argument: prompt"}"#)
            }
            let modelID = (arguments["model_id"] as? String) ?? "claude-sonnet"
            final class ResultBox: @unchecked Sendable { var result: Result<ForgeAsset, ForgeGenerationError>? }
            let box = ResultBox()
            let sem = DispatchSemaphore(value: 0)
            Task {
                box.result = await LiveHarnessAssetGenerator().generate(
                    prompt: prompt, modelID: modelID, providerLabel: modelID, palette: .resolve(.ferro), currentAsset: nil
                )
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 55)
            guard let res = box.result else {
                return (true, #"{"schema_version":1,"ok":false,"error":"asset generation timed out"}"#)
            }
            switch res {
            case .success(let asset):
                if let encoded = try? JSONEncoder().encode(asset) {
                    return (false, String(decoding: encoded, as: UTF8.self))
                }
                return (true, #"{"schema_version":1,"ok":false,"error":"failed to encode generated asset"}"#)
            case .failure(let err):
                let msg = (err.errorDescription ?? "generation failed").replacingOccurrences(of: "\"", with: "\\\"")
                return (true, #"{"schema_version":1,"ok":false,"error":"\#(msg)"}"#)
            }
        case "storage_sync":
            if !allowStorage {
                return (true, #"{"schema_version":1,"ok":false,"policy_denied":true,"error":"pass --allow-storage-sync to enable remote sync"}"#)
            }
            let r = bridge.run(args: ["storage-sync", "--json", "--allow-storage-sync"])
            return (r.exitCode != 0, r.stdout)
        case "connector_connect":
            if !allowConnector {
                return (true, #"{"schema_version":1,"ok":false,"policy_denied":true,"error":"pass --allow-connector-network to enable connector OAuth"}"#)
            }
            let r = bridge.run(args: ["connector-connect", "--json", "--allow-connector-network"])
            return (r.exitCode != 0, r.stdout)
        default:
            return (true, #"{"schema_version":1,"ok":false,"error":"unknown tool: \#(name)"}"#)
        }
    }

    private static func runMcpStdioLoop(allowStorage: Bool, allowConnector: Bool, allowLocal3d: Bool) {
        let bridge = FerroCoreBridge()
        while let line = readLine(strippingNewline: true) {
            if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            if let resp = handleMcpRequest(line, bridge: bridge, allowStorage: allowStorage, allowConnector: allowConnector, allowLocal3d: allowLocal3d) {
                FileHandle.standardOutput.write(Data((resp + "\n").utf8))
            }
        }
    }
}

exit(FerroDesignerCLI.run())
