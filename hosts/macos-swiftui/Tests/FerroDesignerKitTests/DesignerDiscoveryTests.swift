import XCTest
@testable import FerroDesignerKit

@MainActor
final class DesignerDiscoveryTests: XCTestCase {
    func testDiscoveryDistinguishesExternalRequestsFromLocalRecords() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        for (tool, effect) in [
            ("designer_review", "capture"),
            ("designer_consult", "model_request"),
            ("designer_delegate", "model_job"),
            ("designer_converse", "optional_model_request"),
            ("designer_brief", "local_write"),
            ("designer_control", "job_control"),
            ("designer_progress", "read")
        ] {
            let result = await h.call(.designerTools, ["query": .string(tool)], origin: .mcp)
            let entry = try XCTUnwrap(result.body["tools"]?.arrayValue?.first)
            XCTAssertEqual(entry["effect"], .string(effect), tool)
        }
    }

    func testConsultationCannotSwitchSourcesOrTriggerAnotherModel() async throws {
        let engine = ScriptedAssistant([
            AssistantReply(text: "", modelLabel: "Fixture", toolCalls: [
                AssistantToolCall(name: "app_source_select", arguments: StudioToolArguments(["source": "sandbox"])),
                AssistantToolCall(name: "designer_tools", arguments: StudioToolArguments(["query": "ds_get"]))
            ]),
            AssistantReply(text: "Read", modelLabel: "Fixture")
        ])
        let harness = try ToolHarness(assistantEngine: engine)
        defer { harness.cleanUp() }
        let result = await harness.call(.assistantAsk, ["prompt": "Check the typography"], origin: .mcp, live: true)
        XCTAssertFalse(result.isError)
        let context = try XCTUnwrap(engine.contexts.last)
        XCTAssertLessThan(context.toolCatalog.split(separator: "\n").count, 30)
        XCTAssertTrue(context.toolCatalog.contains("designer_tools"))
        XCTAssertTrue(context.toolCatalog.contains("ds_get"))
        XCTAssertFalse(context.toolCatalog.contains("app_source_select"))
        XCTAssertFalse(context.toolCatalog.contains("assistant_ask"))
        XCTAssertEqual(context.toolExchanges.map(\.isError), [true, false])
    }
}
