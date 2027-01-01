import XCTest
import FerroDesignerKit

final class DesignerHandoffCliTests: XCTestCase {
    func testCatalogFindsSourceAndMatchesTheMCPRead() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let root = directory.appendingPathComponent("studio")
        let checkout = directory.appendingPathComponent("website")
        let control = checkout.appendingPathComponent("src/atoms/ThemeSwitch.tsx")
        try FileManager.default.createDirectory(at: control.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("export function ThemeSwitch() { return <button>Theme</button>; }".utf8).write(to: control)
        let store = DiskPersistenceStore(rootURL: root)
        _ = try store.saveDesignSystem(.ferroCoreDefault())
        let repo = LinkedRepo(fullName: "example/web", platformTarget: "web-react", syncPath: "", localPath: checkout.path)
        try store.saveProjects([GitHubProject(id: "demo", name: "Demo", designSystemId: "ferro-core", repos: [repo])])
        let cli = ContainedCommandLine(testCase: Self.self)
        let fromCLI = try cli.run(["designer", "handoff", "--action", "catalog", "--project", "demo",
                                   "--repo", "example/web", "--data-dir", root.path, "--json"])
        let viaCLI = try XCTUnwrap(ToolValue(json: fromCLI.output))
        XCTAssertTrue(viaCLI["components"]?.arrayValue?.contains(where: { $0["source"] == "src/atoms/ThemeSwitch.tsx" }) == true)
        let request = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"designer_handoff","arguments":{"action":"catalog","project":"demo","repo":"example/web","data_dir":"\#(root.path)"}}}"#
        let reply = try cli.run(["mcp"], input: request + "\n")
        let text = try XCTUnwrap(ToolValue(json: reply.output)?["result"]?["content"]?.arrayValue?.first?["text"]?.textValue)
        XCTAssertEqual(viaCLI, ToolValue(json: text))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("handoffs").path))
    }
}
