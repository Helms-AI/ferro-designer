import XCTest
@testable import FerroDesignerKit
import FerroUIKit

final class SharedAssistantControlsTests: XCTestCase {
    func testLegacyAssistantMessageJSONDecodesWithEmptyNewFields() throws {
        let legacyJSON = #"""
        {
          "id": "m-legacy",
          "isUser": false,
          "author": "Claude",
          "modelLabel": "Claude Sonnet",
          "text": "Updated **color.accent**.",
          "timestamp": "2026-12-31T00:00:00Z"
        }
        """#
        let decoded = try JSONDecoder().decode(AssistantMessage.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.id, "m-legacy")
        XCTAssertEqual(decoded.toolTraces, [])
        XCTAssertEqual(decoded.citations, [])
        XCTAssertNil(decoded.thinkingText)
        XCTAssertNil(decoded.latencyMs)
        XCTAssertNil(decoded.feedback)
    }

    func testAssistantMessageRoundTripsRichMetadata() throws {
        let original = AssistantMessage(
            id: "m-rich",
            isUser: false,
            author: "Claude",
            modelLabel: "Claude · Director",
            text: "Done.",
            proposal: nil,
            timestamp: "2026-12-31T12:00:00Z",
            toolTraces: [
                AssistantToolTrace(
                    id: "tc-1",
                    toolName: "ds_list",
                    status: "succeeded",
                    durationMs: 42,
                    inputJSON: "{}",
                    outputJSON: "{\"ok\":true}"
                )
            ],
            citations: [
                AssistantCitation(
                    id: "c-1",
                    index: 1,
                    label: "Tokens",
                    sourcePath: "design-system.json",
                    excerpt: "color.accent",
                    url: nil
                )
            ],
            thinkingText: "Checking contrast first.",
            latencyMs: 310,
            feedback: "up"
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AssistantMessage.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    @MainActor
    func testRespondUsingToolsRecordsToolTracesAndLatency() async throws {
        let engine = ScriptedAssistant([
            AssistantReply(text: "Checking systems", modelLabel: "T", toolCalls: [
                AssistantToolCall(name: "ds_list")
            ]),
            AssistantReply(text: "Found them.", modelLabel: "T")
        ])
        let harness = try ToolHarness(assistantEngine: engine)
        defer { harness.cleanUp() }
        let target = ResolvedDispatchTarget(
            specialty: .uiDesignEye,
            route: nil,
            providerId: "test",
            model: nil,
            modelID: "test-model",
            modelLabel: "Test",
            usedFallback: false
        )
        let ctx = AssistantContext(screen: .designSystem, executionMode: .director, palette: .resolve(.ferro))
        let result = await harness.store.respondUsingTools(engine: engine, prompt: "List systems", target: target, context: ctx)
        guard case .success(let reply) = result else {
            return XCTFail("Expected success, got \(result)")
        }
        XCTAssertEqual(reply.toolTraces.count, 1)
        XCTAssertEqual(reply.toolTraces[0].toolName, "ds_list")
        XCTAssertEqual(reply.toolTraces[0].status, "succeeded")
        XCTAssertNotNil(reply.latencyMs)
        XCTAssertFalse(reply.toolTraces[0].outputJSON.isEmpty)
    }

    @MainActor
    func testRespondUsingToolsMarksDeclinedToolAsDenied() async throws {
        let engine = ScriptedAssistant([
            AssistantReply(text: "Changing palette", modelLabel: "T", toolCalls: [
                AssistantToolCall(name: "studio_set_palette", arguments: StudioToolArguments(["palette": .string("paper")]))
            ]),
            AssistantReply(text: "Skipped palette change.", modelLabel: "T")
        ])
        let harness = try ToolHarness(assistantEngine: engine)
        defer { harness.cleanUp() }
        let target = ResolvedDispatchTarget(
            specialty: .uiDesignEye,
            route: nil,
            providerId: "test",
            model: nil,
            modelID: "test-model",
            modelLabel: "Test",
            usedFallback: false
        )
        let ctx = AssistantContext(screen: .designSystem, executionMode: .director, palette: .resolve(.ferro))
        let task = Task {
            await harness.store.respondUsingTools(engine: engine, prompt: "Switch palette", target: target, context: ctx)
        }
        while harness.store.pendingToolApproval == nil {
            await Task.yield()
        }
        harness.store.resolveToolApproval(approved: false)
        let result = await task.value
        guard case .success(let reply) = result else {
            return XCTFail("Expected success, got \(result)")
        }
        XCTAssertEqual(reply.toolTraces.count, 1)
        XCTAssertEqual(reply.toolTraces[0].status, "denied")
    }

    @MainActor
    func testFeedbackAndSlashCommandsUpdateStoreState() throws {
        let harness = try ToolHarness()
        defer { harness.cleanUp() }
        let store = harness.store
        store.handleAssistantSlashCommand("/help")
        XCTAssertEqual(store.messages.count, 1)
        let msgID = store.messages[0].id
        XCTAssertTrue(store.messages[0].text.contains("/audit"))
        XCTAssertTrue(store.messages[0].text.contains("/clear"))

        store.setAssistantMessageFeedback(messageID: msgID, feedback: "up")
        XCTAssertEqual(store.messages[0].feedback, "up")

        store.handleAssistantSlashCommand("/components")
        XCTAssertEqual(store.screen, StudioScreen.designSystem)
        XCTAssertEqual(store.designSystemSection, DesignSystemSection.components.rawValue)

        store.handleAssistantSlashCommand("/palette")
        XCTAssertEqual(store.messages.count, 2)
        XCTAssertTrue(store.messages[1].text.contains("ferro-light"))

        store.handleAssistantSlashCommand("/clear")
        XCTAssertTrue(store.messages.isEmpty)
    }

    @MainActor
    func testExportActiveAssistantThreadMarkdownUsesFerroUIKitReducer() throws {
        let harness = try ToolHarness()
        defer { harness.cleanUp() }
        let store = harness.store
        store.messages.append(AssistantMessage(
            id: "u-exp",
            isUser: true,
            author: "You",
            modelLabel: "Claude",
            text: "Audit contrast",
            timestamp: "10:00"
        ))
        store.messages.append(AssistantMessage(
            id: "a-exp",
            isUser: false,
            author: "Claude",
            modelLabel: "Claude · Director",
            text: "All **accent** pairs pass AA.",
            timestamp: "10:01",
            toolTraces: [
                AssistantToolTrace(toolName: "ds_get", status: "succeeded", durationMs: 18)
            ],
            citations: [
                AssistantCitation(index: 1, label: "design-system.json", sourcePath: "design-system.json")
            ],
            thinkingText: "Checking ratios."
        ))
        let md = store.exportActiveAssistantThreadMarkdown()
        XCTAssertTrue(md.contains("## You · 10:00"))
        XCTAssertTrue(md.contains("Tool `ds_get` (18 ms)"))
        XCTAssertTrue(md.contains("All **accent** pairs pass AA."))
        XCTAssertTrue(md.contains("[1] design-system.json"))
        XCTAssertTrue(md.contains("**Reasoning:** Checking ratios."))
    }

    func testFerroChatThreadReducerAppliesAssistantStreamEvents() throws {
        var messages: [FerroChatMessage] = []
        XCTAssertTrue(FerroChatThreadReducer.apply(
            FerroAssistantStreamEvent(
                kind: .turnStart, turnId: "t1", messageId: "m1", seq: 1, modelLabel: "Claude"
            ),
            to: &messages
        ))
        XCTAssertTrue(FerroChatThreadReducer.apply(
            FerroAssistantStreamEvent(
                kind: .thinkingDelta, turnId: "t1", messageId: "m1", seq: 2, delta: "Inspecting…", durationMs: 120
            ),
            to: &messages
        ))
        XCTAssertTrue(FerroChatThreadReducer.apply(
            FerroAssistantStreamEvent(
                kind: .toolStart, turnId: "t1", messageId: "m1", seq: 3, toolId: "tc1", toolName: "ds_list", toolInputJSON: "{}"
            ),
            to: &messages
        ))
        XCTAssertTrue(FerroChatThreadReducer.apply(
            FerroAssistantStreamEvent(
                kind: .toolResult, turnId: "t1", messageId: "m1", seq: 4, toolId: "tc1", toolName: "ds_list", toolStatus: "succeeded", toolOutputJSON: "{\"ok\":true}", durationMs: 25
            ),
            to: &messages
        ))
        XCTAssertTrue(FerroChatThreadReducer.apply(
            FerroAssistantStreamEvent(
                kind: .textDelta, turnId: "t1", messageId: "m1", seq: 5, delta: "**Done.**"
            ),
            to: &messages
        ))
        XCTAssertTrue(FerroChatThreadReducer.apply(
            FerroAssistantStreamEvent(
                kind: .turnDone, turnId: "t1", messageId: "m1", seq: 6, latencyMs: 300
            ),
            to: &messages
        ))
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0].streamState, .complete)
        XCTAssertEqual(messages[0].thinkingMarkdown, "Inspecting…")
        XCTAssertEqual(messages[0].bodyMarkdown, "**Done.**")
        XCTAssertEqual(messages[0].toolCalls.count, 1)
        XCTAssertEqual(messages[0].toolCalls[0].status, .succeeded)
        XCTAssertEqual(messages[0].toolCalls[0].durationMs, 25)
        XCTAssertEqual(messages[0].latencyMs, 300)
    }
}
