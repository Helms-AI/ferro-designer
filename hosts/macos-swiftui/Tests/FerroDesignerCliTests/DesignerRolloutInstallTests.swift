import FerroDesignerKit
import XCTest

/// Exercise the actual plugin launcher. Each terminal or MCP call starts a fresh process.
final class DesignerRolloutInstallTests: XCTestCase {
    private let files = FileManager.default

    private func install(in root: URL) throws -> ContainedCommandLine {
        var checkout = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { checkout.deleteLastPathComponent() }
        let source = checkout.appendingPathComponent("plugin")
        let plugin = root.appendingPathComponent("Test install/plugin")
        let runtime = plugin.appendingPathComponent("runtime")
        try files.createDirectory(at: runtime, withIntermediateDirectories: true)
        for path in ["mcp.json", "runtime/ferro-designer"] {
            try files.copyItem(at: source.appendingPathComponent(path), to: plugin.appendingPathComponent(path))
        }
        let manifest = try JSONDecoder().decode(ToolValue.self, from: Data(contentsOf: plugin.appendingPathComponent("mcp.json")))
        let entry = try XCTUnwrap(manifest["mcpServers"]?["ferro-designer"])
        XCTAssertEqual(entry["command"], "./runtime/ferro-designer")
        XCTAssertEqual(entry["args"], ["mcp"])
        let launcher = ContainedCommandLine(installedRuntime: runtime)
        let missing = try launcher.run(["capabilities", "--json"])
        XCTAssertNotEqual(missing.status, 0)
        XCTAssertEqual(ToolValue(json: missing.output)?["error"]?["code"], "RUNTIME_MISSING")
        #if arch(arm64)
        let target = "ferro-designer-macos-arm64"
        #else
        let target = "ferro-designer-macos-x86_64"
        #endif
        let program = ContainedCommandLine(testCase: Self.self).program
        try files.copyItem(at: program, to: runtime.appendingPathComponent(target))
        return launcher
    }

    private func mcp(_ client: ContainedCommandLine, _ name: String, _ arguments: ToolValue) throws -> ToolValue {
        let request: ToolValue = [
            "jsonrpc": "2.0", "id": 1, "method": "tools/call",
            "params": ["name": .string(name), "arguments": arguments]
        ]
        let run = try client.run(["mcp"], input: request.jsonString + "\n")
        XCTAssertEqual(run.status, 0)
        let response = try XCTUnwrap(ToolValue(json: run.output)?["result"])
        let text = try XCTUnwrap(response["content"]?.arrayValue?.first?["text"]?.textValue)
        return try XCTUnwrap(ToolValue(json: text))
    }

    func testInstalledClientsResumeAndDrainOneProjectAndPreserveThePriorArchive() throws {
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let client = try install(in: root)
        let data = root.appendingPathComponent("data")
        let store = DiskPersistenceStore(rootURL: data)
        _ = try store.saveDesignSystem(.ferroCoreDefault())
        try store.saveProjects(["demo", "other"].map { GitHubProject(id: $0, name: $0, designSystemId: "ferro-core", repos: []) })
        let scope = ConversationScope.project("demo")
        let thread = AssistantThread(id: "old", title: "Header", scope: scope, messages: [
            AssistantMessage(id: "first", isUser: true, author: "You", modelLabel: "", text: "Keep the switch visible")
        ])
        let original = AssistantScopeArchive(schemaVersion: 1, activeThreadID: thread.id, threads: [thread])
        let archive = try ConversationPersistenceStore(rootURL: data).archiveURL(for: scope)
        try files.createDirectory(at: archive.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bytes = try JSONEncoder().encode(original)
        try bytes.write(to: archive)

        let common = ["--project", "demo", "--data-dir", data.path, "--json"]
        let brief = ["designer", "brief", "--request-id", "new", "--thread-id", "old", "--outcomes", "Focus order"] + common
        let created = try client.run(brief)
        XCTAssertEqual(created.status, 0, created.output)
        XCTAssertEqual(ToolValue(json: created.output)?["brief"]?["revision"], 1)
        XCTAssertEqual(ToolValue(json: try client.run(brief).output), ToolValue(json: created.output))
        let progress = try mcp(client, "designer_progress", ["project": "demo", "thread_id": "old", "data_dir": .string(data.path)])
        XCTAssertEqual(progress["events"]?.arrayValue?.first?["id"], "first")
        XCTAssertEqual(progress["next_cursor"], 2)
        let denied = try mcp(client, "designer_progress", ["project": "other", "thread_id": "old", "data_dir": .string(data.path)])
        XCTAssertEqual(denied["ok"], false)
        XCTAssertFalse(denied.jsonString.contains("Keep the switch visible"))

        let drain = ["designer", "rollout-set", "--mode", "drain", "--request-id", "hold"] + common
        XCTAssertNotEqual(try client.run(drain).status, 0)
        XCTAssertEqual(try client.run(drain + ["--confirm"]).status, 0)
        let status = try mcp(client, "designer_rollout", ["project": "demo", "data_dir": .string(data.path)])
        XCTAssertEqual(status["mode"], "drain")
        XCTAssertEqual(status["unfinished"], 0)
        let other = try mcp(client, "designer_rollout", ["project": "other", "data_dir": .string(data.path)])
        XCTAssertEqual(other["mode"], "open")
        let offline = try client.run(["designer", "delegate", "--thread-id", "old", "--request-id", "check",
                                      "--brief-revision", "1", "--task", "Check focus"] + common)
        XCTAssertNotEqual(offline.status, 0)
        XCTAssertTrue(offline.output.contains("app to be open"))

        let backup = try Data(contentsOf: archive.appendingPathExtension("v1-backup"))
        XCTAssertEqual(backup, bytes)
        let restored = ConversationPersistenceStore(rootURL: root.appendingPathComponent("restored"))
        let file = try restored.archiveURL(for: scope)
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try backup.write(to: file)
        XCTAssertEqual(restored.loadArchive(for: scope), original)
    }
}
