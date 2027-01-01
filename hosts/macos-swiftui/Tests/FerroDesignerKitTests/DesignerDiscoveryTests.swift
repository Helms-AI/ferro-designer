import XCTest
@testable import FerroDesignerKit

@MainActor
final class DesignerDiscoveryTests: XCTestCase {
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
