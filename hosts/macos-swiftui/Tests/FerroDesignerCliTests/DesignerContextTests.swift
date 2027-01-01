import XCTest
import FerroDesignerKit

final class DesignerContextTests: XCTestCase {
    func testFingerprintMatchesMCPAndCatalogAcrossProcesses() throws {
        let cli = ContainedCommandLine(testCase: Self.self)
        let catalog = try XCTUnwrap(ToolValue(json: cli.run(["capabilities", "--json"]).output))
        let fingerprint = try XCTUnwrap(catalog["catalog_fingerprint"]?.textValue)
        XCTAssertEqual(fingerprint.count, 64)
        let names = try XCTUnwrap(catalog["capabilities"]?.arrayValue)
        let message = #"{"jsonrpc":"2.0","id":3,"method":"tools/list"}"#
        let list = try XCTUnwrap(ToolValue(json: cli.run(["mcp"], input: message + "\n").output)?["result"])
        XCTAssertEqual(list["_meta"]?["catalog_fingerprint"]?.textValue, fingerprint)
        let definitions = try XCTUnwrap(list["tools"]?.arrayValue)
        XCTAssertEqual(names.count, definitions.count)
        for tool in definitions {
            let entry = try XCTUnwrap(names.first { $0["mcp_tool"] == tool["name"] })
            XCTAssertEqual(entry["input_schema"], tool["inputSchema"])
            XCTAssertNotNil(entry["effect"])
        }
    }

    private func workspace() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        let store = DiskPersistenceStore(rootURL: root)
        _ = try store.saveDesignSystem(.ferroCoreDefault())
        _ = try store.saveDesignSystem(.blank(id: "web-brand", name: "Website Brand"))
        try store.saveProjects([GitHubProject(id: "web", name: "Website", designSystemId: "web-brand", repos: [])])
        return root
    }

    func testSectionedInspectionMatchesScopedMCPResult() throws {
        let root = try workspace()
        let cli = ContainedCommandLine(testCase: Self.self)
        let result = try cli.run(["ds-inspect", "--system", "web-brand", "--sections", "tokens,components", "--data-dir", root.path, "--json"])
        let viaCLI = try XCTUnwrap(ToolValue(json: result.output))
        let request = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"ds_get","arguments":{"system":"web-brand","sections":["tokens","components"],"data_dir":"\#(root.path)"}}}"#
        let reply = try cli.run(["mcp"], input: request + "\n")
        let text = try XCTUnwrap(ToolValue(json: reply.output)?["result"]?["content"]?.arrayValue?.first?["text"]?.textValue)
        let viaMCP = try XCTUnwrap(ToolValue(json: text))
        XCTAssertEqual(viaMCP["name"], .string("Website Brand"))
        XCTAssertNotNil(viaMCP["design_system"]?["tokens"])
        for field in ["id", "name", "components_count", "tokens_count", "lock_sha256", "design_system"] {
            XCTAssertEqual(viaCLI[field], viaMCP[field], field)
        }
    }

    func testInspectionAcceptsProjectScopeAndRejectsConflictingTargets() throws {
        let root = try workspace()
        let cli = ContainedCommandLine(testCase: Self.self)
        let command = ["ds-inspect", "--project", "web", "--sections", "components", "--data-dir", root.path, "--json"]
        let viaCLI = try cli.run(command)
        XCTAssertEqual(ToolValue(json: viaCLI.output)?["id"], .string("web-brand"))
        XCTAssertNotEqual(try cli.run(command + ["--system", "ferro-core"]).status, 0)
        let req = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"ds_get","arguments":{"project":"missing","data_dir":"\#(root.path)"}}}"#
        let reply = try cli.run(["mcp"], input: req + "\n")
        XCTAssertEqual(ToolValue(json: reply.output)?["result"]?["isError"], .bool(true))
    }

    func testExplicitProjectWinsOverOpenSystemAndMismatchedRequestsFail() throws {
        let root = try workspace()
        let cli = ContainedCommandLine(testCase: Self.self)
        let command = ["designer", "context", "--project", "web", "--data-dir", root.path, "--json"]
        let response = try cli.run(command)
        let context = try XCTUnwrap(ToolValue(json: response.output))
        XCTAssertEqual(response.status, 0)
        XCTAssertEqual(context["system"], .string("web-brand"))
        XCTAssertEqual(context["project"], .string("web"))
        XCTAssertEqual(context["live"], .bool(false))
        XCTAssertFalse(context["catalog_fingerprint"]?.textValue?.isEmpty ?? true)
        let mismatch = try cli.run(command + ["--system", "ferro-core"])
        XCTAssertNotEqual(mismatch.status, 0)
        XCTAssertTrue(mismatch.output.contains("web-brand"))
    }

    func testToolLookupExplainsAbsentFieldsAndOnlyShowsRequestedTools() throws {
        let root = try workspace()
        let cli = ContainedCommandLine(testCase: Self.self)
        let run = try cli.run(["designer", "tools", "--query", "ds_upsert_component", "--known-inputs", "name,system",
                               "--data-dir", root.path, "--json"])
        let tools = try XCTUnwrap(ToolValue(json: run.output)?["tools"]?.arrayValue)
        XCTAssertEqual(tools.count, 1)
        let first = try XCTUnwrap(tools.first)
        XCTAssertEqual(first["name"], .string("ds_upsert_component"))
        XCTAssertEqual(first["input_schema"]?["properties"]?["markup"]?["type"], .string("string"))
        XCTAssertTrue(first["missing_inputs"]?.arrayValue?.contains(.string("styles")) == true)
        XCTAssertNotNil(first["effect"])
    }
}
