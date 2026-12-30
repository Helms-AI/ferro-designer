import Foundation
import FerroDesignerKit

enum FerroDesignerCLI {
    static let version = "0.1.0"

    static var mcpTools: [[String: Any]] { [
        tool("designer_status", "Emit runtime version, 7 contracts, execution modes, and targets"),
        tool("designer_tck", "Run all 7 zero-vtable contract TCK suites"),
        tool("ds_get", "Inspect default 5-section design system bundle and SHA-256 lock"),
        tool("export_bundle", "Compile design system to one of 8 targets (ferro-ui, dtcg-json, tailwind-v4, react-ts, swiftui, three-3d, html-pdf, gen-ui-catalog)"),
        tool("router_get", "List detected harnesses alphabetically with latest models first"),
        tool("gate_audit_wcag", "Audit all 6 official palettes against WCAG 2.1 AA/AAA"),
        tool("project_list", "List linked GitHub Projects and per-repo sync plans"),
        tool("storage_sync", "Sync design system bundle to configured storage provider (requires --allow-storage-sync)"),
        tool("connector_connect", "Start PKCE OAuth flow for Claude Design, Figma, or Mobbin (requires --allow-connector-network)"),
        tool("forge_object_3d", "Describe a 4-stage live-streaming 3D object forge job"),
        tool("gen_ui_export_catalog", "Export safe token-bound adaptive widget catalog")
    ] }

    private static func tool(_ name: String, _ description: String) -> [String: Any] {
        [
            "name": name,
            "description": description,
            "inputSchema": ["type": "object", "properties": [:] as [String: Any]]
        ]
    }

    static func run() -> Int32 {
        let args = Array(CommandLine.arguments.dropFirst())
        let cmd = args.first ?? "help"
        let jsonMode = args.contains("--json")
        let allowStorage = args.contains("--allow-storage-sync")
        let allowConnector = args.contains("--allow-connector-network")
        let targetIdx = args.firstIndex(of: "--target")
        let target = (targetIdx != nil && targetIdx! + 1 < args.count) ? args[targetIdx! + 1] : "ferro-ui"

        if cmd == "--version" || cmd == "-V" {
            print("ferro-designer \(version)")
            return 0
        }

        if cmd == "mcp" {
            runMcpStdioLoop(allowStorage: allowStorage, allowConnector: allowConnector)
            return 0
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
            return emitCore(bridge, args: ["projects", "--json"])
        case "ds-inspect":
            return emitCore(bridge, args: ["ds-inspect", "--json"])
        case "ds-export":
            return emitCore(bridge, args: ["ds-export", "--target", target])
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

    public static func handleMcpRequest(_ line: String, bridge: FerroCoreBridge, allowStorage: Bool, allowConnector: Bool) -> String? {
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
            let (isErr, text) = dispatchTool(name: name, bridge: bridge, allowStorage: allowStorage, allowConnector: allowConnector)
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
        guard let outData = try? JSONSerialization.data(withJSONObject: response, options: [.sortedKeys]) else {
            return nil
        }
        return String(decoding: outData, as: UTF8.self)
    }

    private static func dispatchTool(name: String, bridge: FerroCoreBridge, allowStorage: Bool, allowConnector: Bool) -> (Bool, String) {
        switch name {
        case "designer_status":
            let r = bridge.run(args: ["status", "--json"]); return (r.exitCode != 0, r.stdout)
        case "designer_tck":
            let r = bridge.run(args: ["tck", "--json"]); return (r.exitCode != 0, r.stdout)
        case "ds_get":
            let r = bridge.run(args: ["ds-inspect", "--json"]); return (r.exitCode != 0, r.stdout)
        case "export_bundle":
            let r = bridge.run(args: ["ds-export", "--target", "ferro-ui"]); return (r.exitCode != 0, r.stdout)
        case "gen_ui_export_catalog":
            let r = bridge.run(args: ["ds-export", "--target", "gen-ui-catalog"]); return (r.exitCode != 0, r.stdout)
        case "router_get":
            let r = bridge.run(args: ["router", "--json"]); return (r.exitCode != 0, r.stdout)
        case "gate_audit_wcag":
            let r = bridge.run(args: ["gate-audit", "--json"]); return (r.exitCode != 0, r.stdout)
        case "project_list":
            let r = bridge.run(args: ["projects", "--json"]); return (r.exitCode != 0, r.stdout)
        case "forge_object_3d":
            return (false, #"{"schema_version":1,"ok":true,"stages":["spatial_scaffold","live_geometry","palette_locked_pbr","parametric_binding"]}"#)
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

    private static func runMcpStdioLoop(allowStorage: Bool, allowConnector: Bool) {
        let bridge = FerroCoreBridge()
        while let line = readLine(strippingNewline: true) {
            if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            if let resp = handleMcpRequest(line, bridge: bridge, allowStorage: allowStorage, allowConnector: allowConnector) {
                FileHandle.standardOutput.write(Data((resp + "\n").utf8))
            }
        }
    }
}

exit(FerroDesignerCLI.run())
