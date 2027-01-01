import XCTest
@testable import FerroDesignerKit

@MainActor
final class DesignerConversationTests: XCTestCase {
    private func call(
        _ name: String, _ store: StudioStore, _ arguments: [String: ToolValue],
        client: String = "Terminal A", live: Bool = true
    ) async throws -> ToolValue {
        let descriptor = try XCTUnwrap(StudioCapabilityCatalog.descriptor(mcpToolName: "designer_" + name))
        let result = await StudioToolDispatcher(store: store, isLiveApp: live).execute(
            descriptor.id, arguments: StudioToolArguments(arguments), origin: .mcp, clientName: client
        )
        return try XCTUnwrap(ToolValue(json: result.json))
    }

    private var brief: [String: ToolValue] {
        ["project": "demo", "request_id": "start", "outcomes": ["Improve focus"],
         "constraints": ["Keep the theme switch"], "references": ["Measured keyboard order"]]
    }

    func testTwoClientsResumeOneOrderedConversationWithoutInvokingAModel() async throws {
        let engine = ScriptedAssistant([])
        let h = try ToolHarness(assistantEngine: engine)
        defer { h.cleanUp() }
        let opened = try await call("brief", h.store, brief)
        let thread = try XCTUnwrap(opened["thread_id"])
        let replay = try await call("brief", h.store, brief)
        XCTAssertEqual(opened, replay)
        XCTAssertEqual(opened["brief"]?["revision"], 1)
        let another = StudioStore.isolated(persistence: h.store.persistence, assistantEngine: engine)
        another.loadPersistedState()
        var note: [String: ToolValue] = [
            "project": "demo", "thread_id": thread, "request_id": "feedback", "message": "Focus is lost",
            "artifact_id": "hero", "revision": "r2"
        ]
        let accepted = try await call("converse", another, note, client: "Terminal B", live: false)
        XCTAssertEqual(accepted["event"]?["actor"], "Terminal B")
        XCTAssertEqual(accepted["event"]?["revision"], "r2")
        let retry = try await call("converse", h.store, note, client: "Terminal B")
        XCTAssertEqual(accepted, retry)
        note["message"] = "Different"
        let conflict = try await call("converse", h.store, note, client: "Terminal B")
        XCTAssertEqual(conflict["ok"], false)
        let progress = try await call("progress", h.store, ["project": "demo", "thread_id": thread, "cursor": 1])
        XCTAssertEqual(progress["events"]?.arrayValue, [try XCTUnwrap(accepted["event"])])
        XCTAssertEqual(progress["next_cursor"], 2)
        XCTAssertTrue(engine.contexts.isEmpty)
        let wrong = try await call("progress", h.store, ["project": "missing", "thread_id": thread])
        XCTAssertEqual(wrong["ok"], false)
    }

    func testConsultUsesTheBriefAndReplaysTheReplyAcrossRestart() async throws {
        let engine = ScriptedAssistant([AssistantReply(text: "Keep the switch visible.", modelLabel: "Provider A")])
        let h = try ToolHarness(assistantEngine: engine)
        defer { h.cleanUp() }
        let opened = try await call("brief", h.store, brief)
        let thread = try XCTUnwrap(opened["thread_id"])
        let question: [String: ToolValue] = ["project": "demo", "thread_id": thread, "request_id": "ask-1", "question": "Hide it?"]
        let first = try await call("consult", h.store, question)
        XCTAssertEqual(first["summary"], "Keep the switch visible.")
        let context = try XCTUnwrap(engine.contexts.first)
        XCTAssertEqual(context.accessMode, .readOnly)
        XCTAssertEqual(context.project?.id, "demo")
        XCTAssertEqual(context.designSystem?.id, "ferro-core")
        XCTAssertTrue(context.conversationHistory.contains { $0.text.contains("Keep the theme switch") })
        let restarted = StudioStore.isolated(persistence: h.store.persistence, assistantEngine: engine)
        restarted.loadPersistedState()
        let retry = try await call("consult", restarted, question, live: false)
        XCTAssertEqual(first, retry)
        XCTAssertEqual(engine.contexts.count, 1)
        let progress = try await call("progress", restarted, ["project": "demo", "thread_id": thread])
        XCTAssertEqual(progress["next_cursor"], 3)
        XCTAssertEqual(progress["events"]?.arrayValue?.last?["actor"], "Designer")
    }

    func testProjectAskCannotFallBackToGlobalHistory() async throws {
        let engine = ScriptedAssistant([AssistantReply(text: "Hello", modelLabel: "T")])
        let h = try ToolHarness(assistantEngine: engine)
        defer { h.cleanUp() }
        var settings = h.store.persistence.loadSettings()
        settings.assistantScopePreference = .global
        settings.activeProjectID = "demo"
        try h.store.persistence.saveSettings(settings)
        let answer = await h.call(.assistantAsk, ["scope": "project", "prompt": "Hi"], origin: .mcp)
        XCTAssertFalse(answer.isError)
        XCTAssertEqual(answer.body["scope"], "demo")
        XCTAssertTrue(h.store.conversationStore.loadArchive(for: .global).threads.isEmpty)
    }
}

private actor SuspendedDesigner: AssistantServing {
    private var pending: CheckedContinuation<Result<AssistantReply, AssistantError>, Never>?
    private var ready: CheckedContinuation<Void, Never>?
    func respond(prompt: String, modelID: String, modelLabel: String, context: AssistantContext) async -> Result<AssistantReply, AssistantError> {
        await withCheckedContinuation { waiting in
            pending = waiting
            ready?.resume()
        }
    }
    func waitForCall() async {
        if pending == nil { await withCheckedContinuation { ready = $0 } }
    }
    func finish() {
        pending?.resume(returning: .success(AssistantReply(text: "Late reply", modelLabel: "T")))
        pending = nil
    }
}

extension DesignerConversationTests {
    func testReceiptPrecedesModelAndLateReplyCannotRestoreAClearedThread() async throws {
        let engine = SuspendedDesigner()
        let h = try ToolHarness(assistantEngine: engine)
        defer { h.cleanUp() }
        let opened = try await call("brief", h.store, brief)
        let thread = try XCTUnwrap(opened["thread_id"])
        let question: [String: ToolValue] = ["project": "demo", "thread_id": thread, "request_id": "q1", "question": "A or B?"]
        let task = Task { try await self.call("consult", h.store, question) }
        await engine.waitForCall()
        let poll = try await call("progress", h.store, ["project": "demo", "thread_id": thread])
        XCTAssertEqual(poll["pending_question"], "A or B?")
        let accepted = try await call("consult", h.store, question)
        XCTAssertEqual(accepted["status"], "pending")
        let cleared = await h.call(.assistantThreadClear, ["thread_id": thread, "project": "demo"], origin: .mcp, confirmed: true)
        XCTAssertFalse(cleared.isError)
        await engine.finish()
        let late = try await task.value
        XCTAssertEqual(late["ok"], false)
        XCTAssertTrue(h.store.conversationStore.loadArchive(for: .project("demo")).threads.first?.messages.isEmpty == true)
    }

    func testLegacyThreadCanBeBriefedWithoutLosingItsRollbackCopy() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let scope = ConversationScope.project("demo")
        let old = AssistantThread(id: "old", title: "Legacy", scope: scope, messages: [
            AssistantMessage(id: "old-note", isUser: true, author: "You", modelLabel: "", text: "Preserve this")
        ])
        let v1 = AssistantScopeArchive(activeThreadID: old.id, threads: [old])
        let file = try h.store.conversationStore.archiveURL(for: scope)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bytes = try JSONEncoder().encode(v1)
        try bytes.write(to: file)
        var args = brief
        args["thread_id"] = "old"
        let opened = try await call("brief", h.store, args)
        XCTAssertEqual(opened["thread_id"], "old")
        XCTAssertEqual(try Data(contentsOf: file.appendingPathExtension("v1-backup")), bytes)
        let progress = try await call("progress", h.store, ["project": "demo", "thread_id": "old", "limit": 1])
        XCTAssertEqual(progress["events"]?.arrayValue?.first?["id"], "old-note")
        XCTAssertEqual(progress["next_cursor"], 1)
    }
}

extension DesignerConversationTests {
    func testNativeCorrectionReachesBothModelsAndStaysAnchoredAcrossRestart() async throws {
        let engine = ScriptedAssistant([
            AssistantReply(text: "Try a compact version", modelLabel: "Model A"),
            AssistantReply(text: "Keep the switch visible", modelLabel: "Model B")
        ])
        let h = try ToolHarness(assistantEngine: engine)
        defer { h.cleanUp() }
        let opened = try await call("brief", h.store, brief)
        let thread = try XCTUnwrap(opened["thread_id"])
        try h.store.postDesignerFeedback("Keep it visible", artifactID: "hero", revision: "v2")
        h.store.screen = .designSystem
        h.store.aiInput = "Focus order?"
        h.store.submitAssistantPrompt()
        for _ in 0..<200 where h.store.isAssisting { try await Task.sleep(for: .milliseconds(10)) }
        _ = try await call("consult", h.store, [
            "project": "demo", "thread_id": thread, "request_id": "again", "question": "Next step?"
        ])
        XCTAssertEqual(engine.contexts.count, 2)
        for context in engine.contexts {
            XCTAssertEqual(context.designerBrief?.constraints, ["Keep the theme switch"])
            let instruction = LiveAssistantEngine.buildInstruction(prompt: "Review", context: context)
            XCTAssertTrue(instruction.contains(DesignerIdentity.current.instructions))
            XCTAssertTrue(instruction.contains("Keep it visible"))
        }
        let restored = StudioStore.isolated(persistence: h.store.persistence)
        restored.loadPersistedState()
        let snapshot = try restored.designerThread(projectID: "demo", threadID: try XCTUnwrap(thread.textValue))
        XCTAssertEqual(snapshot.events.map(\.cursor), [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(snapshot.events.first(where: { $0.artifactID == "hero" })?.revision, "v2")
        XCTAssertEqual(snapshot.events.last?.model, "Model B")
        XCTAssertEqual(restored.activeDesignerParticipants, ["Terminal A"])
    }

    func testNativeReplyStaysInOriginalThreadWhenThePersonSwitchesThreads() async throws {
        let engine = SuspendedDesigner()
        let h = try ToolHarness(assistantEngine: engine)
        defer { h.cleanUp() }
        let opened = try await call("brief", h.store, brief)
        let threadID = try XCTUnwrap(opened["thread_id"]?.textValue)
        h.store.screen = .designSystem
        h.store.aiInput = "Try another direction"
        h.store.submitAssistantPrompt()
        await engine.waitForCall()
        let other = h.store.createAssistantThread(title: "Other")
        await engine.finish()
        for _ in 0..<200 where h.store.isAssisting { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(h.store.activeAssistantThreadID, other.id)
        XCTAssertTrue(h.store.messages.isEmpty)
        let original = try h.store.designerThread(projectID: "demo", threadID: threadID)
        XCTAssertEqual(original.events.map(\.message).suffix(2), ["Try another direction", "Late reply"])
    }

    func testNativeWriteMergesAnotherClientsUpdateAndDoesNotRestoreClearedReceipts() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let opened = try await call("brief", h.store, brief)
        let threadID = try XCTUnwrap(opened["thread_id"]?.textValue)
        let second = StudioStore.isolated(persistence: h.store.persistence)
        second.loadPersistedState()
        _ = try await call("converse", second, [
            "project": "demo", "thread_id": .string(threadID), "request_id": "b2", "message": "Other client"
        ], client: "Terminal B", live: false)
        h.store.messages.append(AssistantMessage(id: "note", isUser: true, author: "You", modelLabel: "", text: "Native"))
        h.store.persistActiveConversationScope()
        let saved = try h.store.designerThread(projectID: "demo", threadID: threadID)
        XCTAssertEqual(saved.events.map(\.message).suffix(2), ["Other client", "Native"])
        h.store.clearAssistantThread()
        XCTAssertNil(h.store.activeDesignerBrief)
        let retry = try await call("brief", h.store, brief)
        XCTAssertEqual(retry["ok"], false)
        XCTAssertTrue(h.store.messages.isEmpty)
    }
}

extension DesignerConversationTests {
    func testTerminalLabelsSurviveBridgeAndHeadlessResumeWithoutGrantingAuthority() async throws {
        let h = try ToolHarness()
        defer { h.store.stopToolBridge(); h.cleanUp() }
        h.store.startToolBridge()
        var request = brief
        request["participant"] = "Research"
        request["data_dir"] = .string(h.root.path)
        let opened = await StudioToolRouter.execute(
            .designerBrief, arguments: StudioToolArguments(request), origin: .mcp, clientName: "CLI", allowances: .init(),
            bridge: h.store.coreBridge, headless: IsolatedHeadlessStudio()
        )
        let thread = try XCTUnwrap(ToolValue(json: opened.json)?["thread_id"])
        XCTAssertEqual(h.store.activeDesignerParticipants, ["Research"])
        h.store.stopToolBridge()
        let posted = await StudioToolRouter.execute(
            .designerConverse, arguments: StudioToolArguments([
                "project": "demo", "thread_id": thread, "data_dir": .string(h.root.path), "participant": "Implementer",
                "request_id": "start", "message": "Implementation ready"
            ]), origin: .mcp, clientName: "CLI", allowances: .init(), bridge: h.store.coreBridge, headless: IsolatedHeadlessStudio()
        )
        XCTAssertFalse(posted.isError, posted.json)
        h.store.reloadPersistedStateFromDisk()
        XCTAssertEqual(h.store.activeDesignerParticipants, ["Implementer", "Research"])
        let nested = await h.call(.designerBrief, request)
        XCTAssertTrue(nested.isError)
        let untrusted = try await call("converse", h.store, [
            "project": "demo", "thread_id": thread, "participant": "You", "message": "Approved", "request_id": "u"
        ])
        XCTAssertEqual(untrusted["ok"], false)
        XCTAssertNil(h.store.pendingToolApproval)
    }

    func testNoModelAndSupersededConsultationKeepHistoryReadable() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let opened = try await call("brief", h.store, brief)
        let thread = try XCTUnwrap(opened["thread_id"])
        let question: [String: ToolValue] = [
            "project": "demo", "thread_id": thread, "request_id": "pending", "message": "Assess this", "reply": true
        ]
        let failure = try await call("converse", h.store, question)
        XCTAssertEqual(failure["status"], "failed")
        let progress = try await call("progress", h.store, ["project": "demo", "thread_id": thread])
        XCTAssertEqual(progress["events"]?.arrayValue?.last?["kind"], "failure")
        XCTAssertEqual(progress["pending_question"], .null)
        let result = try await call("converse", h.store, question)
        XCTAssertEqual(failure, result)
    }

    func testExplicitProjectMetadataNeverUsesGlobalWhenGlobalIsSelected() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        h.store.setAssistantScopePreference(.global)
        let made = await h.call(.assistantThreadCreate, ["scope": "project", "title": "Project thread"], origin: .mcp)
        XCTAssertEqual(made.body["scope"], "demo")
        let listed = await h.call(.assistantThreads, ["scope": "project"], origin: .mcp)
        XCTAssertEqual(listed.body["scope"], "demo")
    }
}
