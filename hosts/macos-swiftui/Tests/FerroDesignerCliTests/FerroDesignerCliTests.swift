import XCTest
import FerroDesignerKit

final class FerroDesignerCliTests: XCTestCase {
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

        // Locate built ferro-designer CLI binary relative to the test bundle directory
        let productsDir = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let cliURL = productsDir.appendingPathComponent("ferro-designer")
        XCTAssertTrue(FileManager.default.fileExists(atPath: cliURL.path), "Expected ferro-designer binary at \(cliURL.path)")

        let runCLI: ([String]) throws -> (Int32, String) = { args in
            let proc = Process()
            proc.executableURL = cliURL
            proc.arguments = args
            let outPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = outPipe
            try proc.run()
            let output = outPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let data = output
            return (proc.terminationStatus, String(decoding: data, as: UTF8.self))
        }

        let (code, output) = try runCLI(["audit", "--repo", tmp.path, "--data-dir", tmp.appendingPathComponent("data").path, "--json"])
        XCTAssertEqual(code, 0)
        let jsonData = Data(output.utf8)
        let parsed = try XCTUnwrap(try JSONSerialization.jsonObject(with: jsonData) as? [String: Any])
        XCTAssertEqual(parsed["schema_version"] as? Int, 1)
        let count = try XCTUnwrap(parsed["violation_count"] as? Int)
        XCTAssertGreaterThan(count, 0)
        let violations = try XCTUnwrap(parsed["violations"] as? [[String: Any]])
        XCTAssertTrue(violations.first?["location"] is String)

        let (strictCode, _) = try runCLI(["audit", "--repo", tmp.path, "--data-dir", tmp.appendingPathComponent("data").path, "--json", "--strict"])
        XCTAssertNotEqual(strictCode, 0)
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

        let productsDir = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let cliURL = productsDir.appendingPathComponent("ferro-designer")
        let proc = Process()
        proc.executableURL = cliURL
        proc.arguments = ["mcp"]
        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        try proc.run()

        let requests = [
            #"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}"#,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"repo_design_context","arguments":{"repo_path":"\#(repoDir.path)","data_dir":"\#(dataDir.path)"}}}"#,
            #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"audit_repo","arguments":{"repo_path":"\#(repoDir.path)","system":"\#(ds.id)","data_dir":"\#(dataDir.path)"}}}"#,
            #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"component_parity","arguments":{"project":"demo","data_dir":"\#(dataDir.path)"}}}"#,
            #"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"ds_assets","arguments":{"system":"\#(ds.id)","data_dir":"\#(dataDir.path)"}}}"#
        ]
        inPipe.fileHandleForWriting.write(Data((requests.joined(separator: "\n") + "\n").utf8))
        inPipe.fileHandleForWriting.closeFile()
        let output = outPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()

        let out = String(decoding: output, as: UTF8.self)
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

        let productsDir = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let cliURL = productsDir.appendingPathComponent("ferro-designer")
        let proc = Process()
        proc.executableURL = cliURL
        proc.arguments = ["audit", "--repo", tmp.path, "--data-dir", tmp.appendingPathComponent("data").path, "--json"]
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = outPipe
        try proc.run()
        let output = outPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        XCTAssertEqual(proc.terminationStatus, 0)

        let data = output
        let parsed = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let violations = try XCTUnwrap(parsed["violations"] as? [[String: Any]])
        XCTAssertTrue(violations.contains(where: { ($0["category"] as? String) == "guardrail_violation" }))
    }

    func testCapabilitiesVerbAndMcpToolsParityAt100Percent() throws {
        let productsDir = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let cliURL = productsDir.appendingPathComponent("ferro-designer")
        let proc = Process()
        proc.executableURL = cliURL
        proc.arguments = ["capabilities", "--json"]
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = outPipe
        try proc.run()
        let output = outPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        XCTAssertEqual(proc.terminationStatus, 0)

        let data = output
        let parsed = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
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
        let productsDir = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let cliURL = productsDir.appendingPathComponent("ferro-designer")

        let proc = Process()
        proc.executableURL = cliURL
        proc.arguments = ["connector", "list", "--connectors-dir", connDir.path, "--data-dir", dataDir.path, "--json"]
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = outPipe
        try proc.run()
        let output = outPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        XCTAssertEqual(proc.terminationStatus, 0)

        let data = output
        let parsed = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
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

        let productsDir = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let cliURL = productsDir.appendingPathComponent("ferro-designer")
        let proc = Process()
        proc.executableURL = cliURL
        proc.arguments = ["mcp"]
        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        try proc.run()

        let req = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"project_link_repos","arguments":{"project":"web","repos":["example-org/site"],"local_path":"\#(repoDir.path)","data_dir":"\#(dataDir.path)"}}}"#
        inPipe.fileHandleForWriting.write(Data((req + "\n").utf8))
        inPipe.fileHandleForWriting.closeFile()
        let output = outPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()

        let out = String(decoding: output, as: UTF8.self)
        XCTAssertTrue(out.contains(#""isError":false"#), "Expected success MCP response, got: \(out)")
        let loaded = try XCTUnwrap(store.loadProjects().first)
        XCTAssertEqual(loaded.repos.first?.fullName, "example-org/site")
        XCTAssertEqual(loaded.repos.first?.localPath, repoDir.path)
        XCTAssertEqual(loaded.repos.first?.syncStatus, "Cloned")
    }
}
