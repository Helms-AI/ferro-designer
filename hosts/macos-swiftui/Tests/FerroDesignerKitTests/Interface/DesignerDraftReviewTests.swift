import XCTest
@testable import FerroDesignerKit

@MainActor
final class DesignerDraftReviewTests: XCTestCase {
    func testEarlierVersionCanBeChosenWithoutSendingAnotherRequest() async throws {
        let replies = ["One button", "REVISE 55\nLabel the control", "Theme toggle", "PASS 92\nLabel is clear"]
        let engine = ScriptedAssistant(replies.map { AssistantReply(text: $0, modelLabel: "Local") })
        let h = try ToolHarness(assistantEngine: engine)
        defer { h.cleanUp() }
        h.store.workspaceLayout.assistantDockEdge = .right
        h.store.aiDrawerOpen = true
        h.store.setAssistantScopePreference(.activeProject)
        let host = HostedStudio(store: h.store, width: 1220, height: 800)
        defer { host.close() }
        let start = await h.call(.designerBrief, [
            "project": "demo", "request_id": "brief", "outcomes": ["Keep the switch visible"]
        ], origin: .mcp)
        let thread = try XCTUnwrap(start.body["thread_id"])
        h.store.selectAssistantThread(id: try XCTUnwrap(thread.textValue))
        h.store.providerGroups = [DetectedProviderGroup(
            provider: "Local (Ollama)", harnessName: "Ollama", authSummary: "", models:
                ["lead","critic"].map { DetectedModel(id: $0, label: $0, harnessId: "ollama", localCompletion: true) })]
        h.store.selectedModelID = "lead"
        h.store.executionMode = .autoParallel
        let receipt = await h.call(.designerDelegate, [
            "project": "demo", "thread_id": thread, "request_id": "review", "brief_revision": 1,
            "task": "Review the toolbar", "specialist": "accessibility", "review_models": ["critic"],
            "refinement_passes": 1, "max_calls": 4
        ], origin: .mcp)
        let jobID = try XCTUnwrap(receipt.body["job_id"])
        await host.screen.expect("Design brief")
        try host.screen.press("Design brief")
        let sheet = try await host.sheet()
        let request = try XCTUnwrap(h.store.designerJobs.first?.pendingApproval)
        XCTAssertTrue(request.summary.contains("1 revision, 4 calls"))
        await sheet.expect("Approve once")
        try sheet.press("Approve once")
        await sheet.expect("Theme toggle")
        await sheet.expect("Compare drafts")
        try sheet.press("Compare drafts")
        await sheet.expect("Label the control")
        try sheet.press("Keep draft 1")
        _ = await sheet.wait { h.store.activeDesignerEvents.last?.kind == .feedback }
        let events = await h.call(.designerProgress, ["project": "demo", "thread_id": thread], origin: .mcp)
        let last = try XCTUnwrap(events.body["events"]?.arrayValue?.last)
        XCTAssertEqual(last["kind"], "feedback")
        XCTAssertEqual(last["job_id"], jobID)
        XCTAssertEqual(last["revision"], "Draft 1")
        XCTAssertTrue(last["message"]?.textValue?.contains("One button") == true)
        XCTAssertEqual(engine.contexts.count, 4)
    }
}
