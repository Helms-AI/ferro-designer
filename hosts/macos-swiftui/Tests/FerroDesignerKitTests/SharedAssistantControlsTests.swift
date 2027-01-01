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
        harness.store.assistantConfig.accessMode = .workspace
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
        harness.store.assistantConfig.accessMode = .workspace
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

    // MARK: - Unrestricted mode

    /// Edits run without a question, also in Director mode. A deletion, a pull request or a
    /// sync still asks: see UnrestrictedApprovalTests. This test held a token deletion until
    /// that rule came in.
    @MainActor
    func testUnrestrictedModeRunsEditsWithoutAsking() async throws {
        let engine = ScriptedAssistant([
            AssistantReply(text: "Updating palette", modelLabel: "T", toolCalls: [
                AssistantToolCall(name: "studio_set_palette", arguments: StudioToolArguments(["palette": .string("obsidian")])),
                AssistantToolCall(name: "ds_update_token", arguments: StudioToolArguments([
                    "name": .string("color.accent"), "dark_value": .string("#112233")
                ]))
            ]),
            AssistantReply(text: "Done without prompting.", modelLabel: "T")
        ])
        let harness = try ToolHarness(assistantEngine: engine)
        defer { harness.cleanUp() }
        harness.store.assistantConfig.accessMode = .unrestricted
        harness.store.executionMode = .director
        let target = ResolvedDispatchTarget(
            specialty: .uiDesignEye,
            route: nil,
            providerId: "test",
            model: nil,
            modelID: "test-model",
            modelLabel: "Test",
            usedFallback: false
        )
        let ctx = AssistantContext(
            screen: .designSystem,
            executionMode: .director,
            palette: .resolve(.ferro),
            accessMode: .unrestricted
        )
        let result = await harness.store.respondUsingTools(engine: engine, prompt: "Apply directly", target: target, context: ctx)
        guard case .success(let reply) = result else {
            return XCTFail("Expected success, got \(result)")
        }
        XCTAssertNil(harness.store.pendingToolApproval)
        XCTAssertEqual(harness.store.paletteID, .obsidian)
        XCTAssertEqual(reply.toolTraces.count, 2)
        XCTAssertEqual(reply.toolTraces.map(\.status), ["succeeded", "succeeded"])
    }

    @MainActor
    func testUnrestrictedModeAutoAppliesProposalsInAutoParallel() async throws {
        let proposal = DesignProposal(
            id: "auto-p1",
            title: "Switch to cobalt",
            detail: "Auto-apply check",
            actions: [.setPalette(.cobalt)]
        )
        let engine = ScriptedAssistant([
            AssistantReply(text: "Applied cobalt.", modelLabel: "Test", proposal: proposal)
        ])
        let harness = try ToolHarness(assistantEngine: engine)
        defer { harness.cleanUp() }
        harness.store.assistantConfig.accessMode = .unrestricted
        harness.store.assistantConfig.autoApplyProposals = false
        harness.store.executionMode = .autoParallel
        harness.store.screen = .designSystem
        harness.store.aiInput = "Use cobalt"
        harness.store.submitAssistantPrompt()
        for _ in 0..<200 where harness.store.isAssisting {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(harness.store.paletteID, .cobalt)
    }

    @MainActor
    func testExternalMcpStillRequiresConfirmationEvenInUnrestrictedMode() async throws {
        let harness = try ToolHarness()
        defer { harness.cleanUp() }
        harness.store.assistantConfig.accessMode = .unrestricted
        let dispatcher = StudioToolDispatcher(store: harness.store, isLiveApp: true)
        let res = await dispatcher.execute(
            .dsTokenDelete,
            arguments: StudioToolArguments(["token": .string("color.accent")]),
            origin: .mcp,
            confirmed: false
        )
        XCTAssertTrue(res.isError)
        XCTAssertTrue(res.json.contains("confirmation_required"))
    }

    func testUnrestrictedInstructionDirectsImmediateExecution() {
        let ctx = AssistantContext(
            screen: .designSystem,
            executionMode: .autoParallel,
            palette: .resolve(.ferro),
            accessMode: .unrestricted
        )
        var withTools = ctx
        withTools.toolCatalog = "ds_list"
        let prompt = LiveAssistantEngine.buildInstruction(prompt: "Fix contrast", context: withTools)
        XCTAssertTrue(prompt.contains("without asking for confirmation or permission"))
        XCTAssertTrue(prompt.contains("Never stop to ask whether to run tools"))
    }

    // MARK: - Live Streaming & Smoothing Tests

    func testStreamingReplyExtractorPassesPlainMarkdownAndHidesToolEnvelopes() {
        var plain = StreamingReplyExtractor()
        XCTAssertEqual(plain.push("Hello "), "Hello ")
        XCTAssertEqual(plain.push("**world**!"), "**world**!")

        var json = StreamingReplyExtractor()
        XCTAssertEqual(json.push("{\"rep"), "")
        XCTAssertEqual(json.push("ly\":\"Line 1\\n"), "Line 1\n")
        XCTAssertEqual(json.push("\\\"quoted\\\"\\u0021\""), "\"quoted\"!")
        XCTAssertEqual(json.push(",\"tool_calls\":[{\"name\":\"ds_get\"}]}"), "")

        var fenced = StreamingReplyExtractor()
        XCTAssertEqual(fenced.push("```json\n"), "")
        XCTAssertEqual(fenced.push("{\"reply\":\"Clean"), "Clean")
        XCTAssertEqual(fenced.push(" text\"}\n```"), " text")
    }

    func testHarnessStreamLineParserHandlesClaudeCodexAndOllama() {
        let cThink = HarnessStreamLineParser.parseClaudeStreamJSONLine(
            #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"Analyzing..."}}}"#
        )
        XCTAssertEqual(cThink.thinkingDelta, "Analyzing...")

        let cText = HarnessStreamLineParser.parseClaudeStreamJSONLine(
            #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Hello"}}}"#
        )
        XCTAssertEqual(cText.textDelta, "Hello")

        let cDone = HarnessStreamLineParser.parseClaudeStreamJSONLine(
            #"{"type":"result","result":"Hello world","usage":{"input_tokens":10,"output_tokens":5}}"#
        )
        XCTAssertTrue(cDone.isDone)
        XCTAssertEqual(cDone.finalText, "Hello world")
        XCTAssertEqual(cDone.promptTokens, 10)
        XCTAssertEqual(cDone.completionTokens, 5)

        let xMsg = HarnessStreamLineParser.parseCodexJSONLLine(
            #"{"type":"item.completed","item":{"type":"agent_message","text":"Codex reply"}}"#
        )
        XCTAssertEqual(xMsg.finalText, "Codex reply")

        let oChunk = HarnessStreamLineParser.parseOllamaStreamLine(
            #"{"message":{"thinking":"Hmm","content":"Hi"},"done":false}"#
        )
        XCTAssertEqual(oChunk.thinkingDelta, "Hmm")
        XCTAssertEqual(oChunk.textDelta, "Hi")
        XCTAssertFalse(oChunk.isDone)
    }

    @MainActor
    func testSmoothTextStreamerDeliversProgressivelyAndFlushes() async throws {
        var emitted = ""
        let streamer = SmoothTextStreamer(intervalMilliseconds: 10) { chunk in
            emitted.append(chunk)
        }
        streamer.enqueue("Smooth streaming delivery works cleanly.")
        XCTAssertEqual(emitted, "")
        // A fixed wait is too short on a busy machine. Wait for the first chunk, two seconds at most.
        for _ in 0..<400 where emitted.isEmpty {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertFalse(emitted.isEmpty)
        streamer.flush()
        XCTAssertEqual(emitted, "Smooth streaming delivery works cleanly.")
    }

    @MainActor
    func testSubmitAssistantPromptShowsThinkingPlaceholderAndStreamsLive() async throws {
        final class StreamingMockAssistant: AssistantServing, @unchecked Sendable {
            func respond(prompt: String, modelID: String, modelLabel: String, context: AssistantContext) async -> Result<AssistantReply, AssistantError> {
                .success(AssistantReply(text: "Streamed answer", modelLabel: modelLabel))
            }
            func respondStreaming(
                prompt: String,
                modelID: String,
                modelLabel: String,
                context: AssistantContext,
                onEvent: @escaping @Sendable (FerroAssistantStreamEvent) -> Void
            ) async -> Result<AssistantReply, AssistantError> {
                onEvent(FerroAssistantStreamEvent(kind: .thinkingDelta, turnId: "", messageId: "", seq: 1, delta: "Checking tokens…"))
                try? await Task.sleep(nanoseconds: 25_000_000)
                onEvent(FerroAssistantStreamEvent(kind: .textDelta, turnId: "", messageId: "", seq: 2, delta: "Streamed "))
                try? await Task.sleep(nanoseconds: 25_000_000)
                onEvent(FerroAssistantStreamEvent(kind: .textDelta, turnId: "", messageId: "", seq: 3, delta: "answer"))
                return .success(AssistantReply(text: "Streamed answer", modelLabel: modelLabel))
            }
        }

        let harness = try ToolHarness(assistantEngine: StreamingMockAssistant())
        defer { harness.cleanUp() }
        harness.store.screen = .designSystem
        harness.store.aiInput = "Check tokens"
        harness.store.submitAssistantPrompt()

        // Immediately after submit, a thinking placeholder exists in place.
        XCTAssertEqual(harness.store.messages.count, 2)
        XCTAssertTrue(harness.store.messages[1].isStreaming)
        XCTAssertEqual(harness.store.messages[1].streamState, "thinking")

        for _ in 0..<200 where harness.store.isAssisting {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(harness.store.messages.count, 2)
        XCTAssertFalse(harness.store.messages[1].isStreaming)
        XCTAssertEqual(harness.store.messages[1].streamState, "complete")
        XCTAssertEqual(harness.store.messages[1].text, "Streamed answer")
        XCTAssertEqual(harness.store.messages[1].thinkingText, "Checking tokens…")
    }
}
