import XCTest
@testable import FerroDesignerKit

final class FerroDesignerCliTests: XCTestCase {
    func testSavedThemeExportAndContrastThroughCLI() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var model = DesignSystemModel.ferroCoreDefault()
        model.lightTokenOverrides["color.text.primary"] = "{color.canvas}"
        _ = try DiskPersistenceStore(rootURL: root).saveDesignSystem(model)
        let command = ContainedCommandLine(testCase: Self.self)
        let args = ["--system", model.id, "--variant", "light", "--data-dir", root.path, "--json"]
        let result = try command.run(["ds-export", "--target", "ferro-theme", "--theme-id", "day",
                                      "--theme-name", "Day", "--version", "1.0.0"] + args)
        XCTAssertNotEqual(result.status, 0, "Inherited contrast failures must block portable export")
        var repaired = model
        repaired.lightTokenOverrides["color.text.primary"] = "#0f172a"
        _ = try DiskPersistenceStore(rootURL: root).saveDesignSystem(repaired)
        let passing = try command.run(["ds-export", "--target", "ferro-theme", "--theme-id", "day",
                                      "--theme-name", "Day", "--version", "1.0.0"] + args)
        XCTAssertEqual(passing.status, 0, passing.output)
        let output = try XCTUnwrap(ToolValue(json: passing.output)?["content"]?.textValue)
        let package = try PortableTheme(reading: Data(output.utf8))
        XCTAssertEqual(package.palettes.map(\.id), [.ferroLight])
        XCTAssertTrue(package.palettes[0].passesWCAG)
        try ThemeEngine.validate(package.data)
        _ = try DiskPersistenceStore(rootURL: root).saveDesignSystem(model)
        guard FerroCoreBridge.locateCoreBinary() != nil else { return }
        let check = try command.run(["gate-audit"] + args)
        XCTAssertTrue(check.output.contains("text_primary_on_bg_canvas"), check.output)
        XCTAssertEqual(ToolValue(json: check.output)?["all_passed"], false)
    }

    func testMcpThemeExportAfterALargeCatalogReply() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try DiskPersistenceStore(rootURL: root).saveDesignSystem(.ferroCoreDefault())
        // Exceed pipe capacity in both directions, so the reader must drain the catalog during the write.
        let padding = String(repeating: "x", count: 256 * 1024)
        let requests = [
            #"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}"#,
            #"{"jsonrpc":"2.0","method":"notifications/message","params":{"message":"\#(padding)"}}"#,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"export_bundle","arguments":{"system":"ferro-core","data_dir":"\#(root.path)","target":"ferro-theme","theme_id":"day","theme_name":"Day","version":"1.0.0","variant":"all"}}}"#
        ]
        let response = try ContainedCommandLine(testCase: Self.self).run(["mcp"], input: requests.joined(separator: "\n") + "\n")
        XCTAssertEqual(response.status, 0)
        let lines = response.output.split(separator: "\n")
        XCTAssertEqual(lines.count, 2)
        let reply = try XCTUnwrap(lines.last.flatMap { ToolValue(json: String($0)) }?["result"])
        XCTAssertEqual(reply["isError"], false)
        let body = try XCTUnwrap(reply["content"]?.arrayValue?.first?["text"]?.textValue)
        let file = try XCTUnwrap(ToolValue(json: body)?["content"]?.textValue)
        XCTAssertFalse(file.contains("ferro-core"))
        XCTAssertEqual(try PortableTheme(reading: Data(file.utf8)).palettes.map(\.id), [.ferro, .ferroLight])
    }

    func testCliBinaryIntegrationWhenCoreAvailable() {
        guard let core = FerroCoreBridge.locateCoreBinary() else { return }
        let bridge = FerroCoreBridge(binaryURL: core)
        let res = bridge.run(args: ["tck", "--json"])
        XCTAssertEqual(res.exitCode, 0)
        XCTAssertTrue(res.stdout.contains("\"all_passed\":true"))
        XCTAssertTrue(res.stdout.contains("\"contracts_verified\":7"))

        let denied = bridge.run(args: ["storage-sync", "--json"])
        XCTAssertNotEqual(denied.exitCode, 0)
        XCTAssertTrue(denied.stdout.contains("\"policy_denied\":true"))

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-cli-empty-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let projects = bridge.run(args: ["projects", "--json", "--data-dir", tmp.path])
        XCTAssertEqual(projects.exitCode, 0)
        XCTAssertTrue(projects.stdout.contains("\"projects\":[]"))

        let router = bridge.run(args: ["router", "--json"])
        XCTAssertEqual(router.exitCode, 0)
        XCTAssertTrue(router.stdout.contains("\"detected_ids\":["))
    }

    func testAuditSubcommandJsonAndStrictExitCode() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-cli-audit-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp.appendingPathComponent("src"), withIntermediateDirectories: true)
        try Data(".card { color: #123456; padding: 13px; }\n".utf8)
            .write(to: tmp.appendingPathComponent("src/card.css"))

        let commandLine = ContainedCommandLine(testCase: Self.self)
        XCTAssertTrue(FileManager.default.fileExists(atPath: commandLine.program.path), "Expected ferro-designer binary at \(commandLine.program.path)")

        let first = try commandLine.run(["audit", "--repo", tmp.path, "--data-dir", tmp.appendingPathComponent("data").path, "--json"])
        XCTAssertEqual(first.status, 0)
        let jsonData = Data(first.output.utf8)
        let parsed = try XCTUnwrap(try JSONSerialization.jsonObject(with: jsonData) as? [String: Any])
        XCTAssertEqual(parsed["schema_version"] as? Int, 1)
        let count = try XCTUnwrap(parsed["violation_count"] as? Int)
        XCTAssertGreaterThan(count, 0)
        let violations = try XCTUnwrap(parsed["violations"] as? [[String: Any]])
        XCTAssertTrue(violations.first?["location"] is String)

        let strict = try commandLine.run(["audit", "--repo", tmp.path, "--data-dir", tmp.appendingPathComponent("data").path, "--json", "--strict"])
        XCTAssertNotEqual(strict.status, 0)
    }

    func testNewMcpToolsAndAuditLogging() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-cli-mcp-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let dataDir = tmp.appendingPathComponent("data", isDirectory: true)
        let repoDir = tmp.appendingPathComponent("web-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: repoDir.appendingPathComponent("src"), withIntermediateDirectories: true)
        try Data(".card { color: #123456; }\n".utf8).write(to: repoDir.appendingPathComponent("src/card.css"))

        let store = DiskPersistenceStore(rootURL: dataDir)
        var ds = DesignSystemModel.ferroCoreDefault()
        ds.assets = [DesignAssetEntry(id: "mark", name: "Mark", relativePath: "assets/mark.svg", mimeType: "image/svg+xml", category: "brand")]
        _ = try store.saveDesignSystem(ds)
        let proj = GitHubProject(
            id: "demo",
            name: "Demo",
            designSystemId: ds.id,
            repos: [LinkedRepo(fullName: "example-org/web-repo", platformTarget: "web-react", syncPath: "src/tokens.css", localPath: repoDir.path)]
        )
        try store.saveProjects([proj])

        let requests = [
            #"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}"#,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"repo_design_context","arguments":{"repo_path":"\#(repoDir.path)","data_dir":"\#(dataDir.path)"}}}"#,
            #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"audit_repo","arguments":{"repo_path":"\#(repoDir.path)","system":"\#(ds.id)","data_dir":"\#(dataDir.path)"}}}"#,
            #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"component_parity","arguments":{"project":"demo","data_dir":"\#(dataDir.path)"}}}"#,
            #"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"ds_assets","arguments":{"system":"\#(ds.id)","data_dir":"\#(dataDir.path)"}}}"#
        ]
        let out = try ContainedCommandLine(testCase: Self.self)
            .run(["mcp"], input: requests.joined(separator: "\n") + "\n").output
        XCTAssertTrue(out.contains("repo_design_context"))
        XCTAssertTrue(out.contains("audit_repo"))
        XCTAssertTrue(out.contains("component_parity"))
        XCTAssertTrue(out.contains("ds_assets"))
        XCTAssertTrue(out.contains("src/card.css"))
        XCTAssertTrue(out.contains("assets/mark.svg"))

        let auditEvents = AuditLogger(fileURL: dataDir.appendingPathComponent("audit.jsonl")).loadRecent(limit: 20)
        XCTAssertGreaterThanOrEqual(auditEvents.count, 4)
    }

    func testAuditSubcommandReportsGuardrailViolations() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-cli-guardrails-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        let swiftSample = """
        import SwiftUI
        struct Demo: View {
            @State var choice = "a"
            var filePath = "a/b/c.swift"
            var body: some View {
                VStack {
                    Picker("Sort", selection: $choice) { Text("A").tag("a") }
                    Text(filePath.uppercased())
                }
            }
        }
        """
        try Data(swiftSample.utf8).write(to: tmp.appendingPathComponent("Sources/Demo.swift"))

        let run = try ContainedCommandLine(testCase: Self.self)
            .run(["audit", "--repo", tmp.path, "--data-dir", tmp.appendingPathComponent("data").path, "--json"])
        XCTAssertEqual(run.status, 0)

        let parsed = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(run.output.utf8)) as? [String: Any])
        let violations = try XCTUnwrap(parsed["violations"] as? [[String: Any]])
        XCTAssertTrue(violations.contains(where: { ($0["category"] as? String) == "guardrail_violation" }))
    }

    func testCapabilitiesVerbAndMcpToolsParityAt100Percent() throws {
        let run = try ContainedCommandLine(testCase: Self.self).run(["capabilities", "--json"])
        XCTAssertEqual(run.status, 0)

        let parsed = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(run.output.utf8)) as? [String: Any])
        XCTAssertEqual(parsed["schema_version"] as? Int, 1)
        XCTAssertEqual(parsed["parity_percent"] as? Int, 100)
        let caps = try XCTUnwrap(parsed["capabilities"] as? [[String: Any]])
        XCTAssertEqual(caps.count, StudioCapabilityID.allCases.count)
        XCTAssertEqual(caps.count, StudioCapabilityID.allCases.count)
    }

    func testCliConnectorListReturnsOfficialProviders() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-cli-conn-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let connDir = tmp.appendingPathComponent("connectors", isDirectory: true)
        let dataDir = tmp.appendingPathComponent("data", isDirectory: true)
        let run = try ContainedCommandLine(testCase: Self.self)
            .run(["connector", "list", "--connectors-dir", connDir.path, "--data-dir", dataDir.path, "--json"])
        XCTAssertEqual(run.status, 0)

        let parsed = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(run.output.utf8)) as? [String: Any])
        XCTAssertEqual(parsed["schema_version"] as? Int, 1)
        XCTAssertEqual(parsed["ok"] as? Bool, true)
        XCTAssertEqual(parsed["provider_count"] as? Int, 12)
    }

    func testMcpProjectLinkReposAcceptsJsonArrayAndLocalPath() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-cli-linkarray-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let dataDir = tmp.appendingPathComponent("data", isDirectory: true)
        let repoDir = tmp.appendingPathComponent("site", isDirectory: true)
        try FileManager.default.createDirectory(at: repoDir, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: repoDir.appendingPathComponent("package.json"))

        let store = DiskPersistenceStore(rootURL: dataDir)
        _ = try store.saveDesignSystem(DesignSystemModel.ferroCoreDefault())
        try store.saveProjects([GitHubProject(id: "web", name: "Web", designSystemId: "ferro-core", repos: [])])

        let req = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"project_link_repos","arguments":{"project":"web","repos":["example-org/site"],"local_path":"\#(repoDir.path)","data_dir":"\#(dataDir.path)"}}}"#
        let out = try ContainedCommandLine(testCase: Self.self).run(["mcp"], input: req + "\n").output
        XCTAssertTrue(out.contains(#""isError":false"#), "Expected success MCP response, got: \(out)")
        let loaded = try XCTUnwrap(store.loadProjects().first)
        XCTAssertEqual(loaded.repos.first?.fullName, "example-org/site")
        XCTAssertEqual(loaded.repos.first?.localPath, repoDir.path)
        XCTAssertEqual(loaded.repos.first?.syncStatus, "Cloned")
    }
}
