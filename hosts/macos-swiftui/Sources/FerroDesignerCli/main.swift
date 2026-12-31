import Foundation
import FerroDesignerKit

enum FerroDesignerCLI {
    static let version = "0.2.0"

    static var mcpTools: [[String: Any]] {
        StudioCapabilityCatalog.mcpToolDefinitions()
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

        if cmd == "capabilities" {
            FileHandle.standardOutput.write(Data(StudioCapabilityCatalog.parityMatrixJSON().utf8))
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

        // Check unified StudioCapabilityCatalog verbs & subverbs (100% parity)
        let subverb: String? = (args.count > 1 && !args[1].hasPrefix("-")) ? args[1] : nil
        if let desc = StudioCapabilityCatalog.descriptor(cliVerb: cmd, subverb: subverb),
           !["status", "tck", "router", "gate-audit", "projects", "ds-inspect", "storage-sync", "connector-connect"].contains(cmd) {
            var execArgs: [String: String] = [:]
            var i = (subverb == nil) ? 1 : 2
            while i < args.count {
                let token = args[i]
                if token.hasPrefix("--") {
                    let key = String(token.dropFirst(2)).replacingOccurrences(of: "-", with: "_")
                    if i + 1 < args.count && !args[i + 1].hasPrefix("--") {
                        execArgs[key] = args[i + 1]
                        i += 2
                        continue
                    } else {
                        execArgs[key] = "true"
                    }
                }
                i += 1
            }
            if let repoPath = execArgs["repo"], desc.inputProperties["repo_path"] != nil, execArgs["repo_path"] == nil {
                execArgs["repo_path"] = repoPath
            }
            let res = StudioCommandExecutor.execute(
                capabilityID: desc.id,
                arguments: execArgs,
                bridge: bridge,
                allowStorage: allowStorage,
                allowConnector: allowConnector,
                allowLocal3d: allowLocal3d,
                source: "cli",
                clientName: "CLI"
            )
            FileHandle.standardOutput.write(Data((res.json + (res.json.hasSuffix("\n") ? "" : "\n")).utf8))
            return res.isError ? 1 : 0
        }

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
            if ["web-css", "dtcg-2025", "llms-txt", "design-agent-md"].contains(target) {
                var execArgs: [String: String] = ["target": target]
                if let dataDir { execArgs["data_dir"] = dataDir }
                if let systemID { execArgs["system"] = systemID }
                let res = StudioCommandExecutor.execute(
                    capabilityID: .exportBundle,
                    arguments: execArgs,
                    bridge: bridge,
                    allowStorage: allowStorage,
                    allowConnector: allowConnector,
                    allowLocal3d: allowLocal3d,
                    source: "cli",
                    clientName: "CLI"
                )
                FileHandle.standardOutput.write(Data((res.json + "\n").utf8))
                return res.isError ? 1 : 0
            }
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
        allowLocal3d: Bool = false,
        clientNameOverride: String? = nil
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
            let rawArgs = params["arguments"] as? [String: Any] ?? [:]
            var stringArgs: [String: String] = [:]
            for (k, v) in rawArgs {
                if let s = v as? String { stringArgs[k] = s }
                else if let b = v as? Bool { stringArgs[k] = b ? "true" : "false" }
                else if let n = v as? NSNumber { stringArgs[k] = n.stringValue }
                else if let arr = v as? [String] { stringArgs[k] = arr.joined(separator: ",") }
            }
            if let desc = StudioCapabilityCatalog.descriptor(mcpToolName: name) {
                let res = StudioCommandExecutor.execute(
                    capabilityID: desc.id,
                    arguments: stringArgs,
                    bridge: bridge,
                    allowStorage: allowStorage,
                    allowConnector: allowConnector,
                    allowLocal3d: allowLocal3d,
                    source: "mcp",
                    clientName: clientNameOverride ?? "MCP Client"
                )
                response = [
                    "jsonrpc": "2.0",
                    "id": id,
                    "result": [
                        "isError": res.isError,
                        "content": [["type": "text", "text": res.json]]
                    ]
                ]
            } else {
                response = [
                    "jsonrpc": "2.0",
                    "id": id,
                    "result": [
                        "isError": true,
                        "content": [["type": "text", "text": #"{"schema_version":1,"ok":false,"error":"unknown tool: \#(name)"}"#]]
                    ]
                ]
            }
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

    private static func extractClientName(from line: String) -> String? {
        guard let data = line.data(using: .utf8),
              let req = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (req["method"] as? String) == "initialize",
              let params = req["params"] as? [String: Any],
              let clientInfo = params["clientInfo"] as? [String: Any],
              let name = clientInfo["name"] as? String else {
            return nil
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func runMcpStdioLoop(allowStorage: Bool, allowConnector: Bool, allowLocal3d: Bool) {
        let bridge = FerroCoreBridge()
        var activeClientName = "MCP Client"
        while let line = readLine(strippingNewline: true) {
            if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            if let discoveredName = extractClientName(from: line) {
                activeClientName = discoveredName
            }
            if let resp = handleMcpRequest(
                line,
                bridge: bridge,
                allowStorage: allowStorage,
                allowConnector: allowConnector,
                allowLocal3d: allowLocal3d,
                clientNameOverride: activeClientName
            ) {
                FileHandle.standardOutput.write(Data((resp + "\n").utf8))
            }
        }
    }
}

exit(FerroDesignerCLI.run())
