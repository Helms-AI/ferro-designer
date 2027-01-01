import XCTest
@testable import FerroDesignerKit

@MainActor
final class DesignerRefinementTests: XCTestCase {
    private func exercise(
        _ replies: [String], reviewers: [String] = ["critic"], limit: Int = 6, director: Bool = false,
        invalid: Bool = false, expectedCalls: Int, stop: String = "", expected: String = ""
    ) async throws {
        let engine = ScriptedAssistant(replies.map { AssistantReply(text: $0, modelLabel: "Fixture") })
        let h = try ToolHarness(assistantEngine: engine)
        defer { h.cleanUp() }
        let start = await h.call(.designerBrief, [
            "project": "demo", "request_id": "brief", "outcomes": ["Keep visible focus"]
        ], origin: .mcp)
        let thread = try XCTUnwrap(start.body["thread_id"])
        h.store.providerGroups = [DetectedProviderGroup(
            provider: "Local (Ollama)", harnessName: "Ollama", authSummary: "", models:
                ["lead", "critic", "independent"].map {
                    DetectedModel(id: $0, label: $0, harnessId: "ollama", localCompletion: true)
                })]
        h.store.selectedModelID = "lead"
        h.store.executionMode = director ? .director : .autoParallel
        let args: [String: ToolValue] = [
            "project": "demo", "thread_id": thread, "request_id": "review", "brief_revision": 1,
            "task": "Review the toolbar", "specialist": "accessibility", "review_models": .strings(reviewers),
            "refinement_passes": 2, "max_calls": .int(limit), "acceptance_tests": ["Keyboard focus stays visible"]
        ]
        let receipt = await h.call(.designerDelegate, args, origin: .mcp)
        if invalid {
            XCTAssertTrue(receipt.isError)
            XCTAssertTrue(h.store.designerJobs.isEmpty)
            XCTAssertTrue(engine.contexts.isEmpty)
            return
        }
        let id = try XCTUnwrap(receipt.body["job_id"], receipt.body.jsonString)
        XCTAssertTrue(engine.contexts.isEmpty)
        let approval = try XCTUnwrap(h.store.designerJobs.first?.pendingApproval)
        XCTAssertTrue(approval.summary.contains("critic"))
        try h.store.decideDesignerJob(approval, approve: true)
        for _ in 0..<200 where h.store.designerJobs.first?.state != .completed {
            try await Task.sleep(for: .milliseconds(5))
        }
        let result = await h.call(.designerProgress, ["project": "demo", "job_id": id], origin: .mcp)
        XCTAssertEqual(result.body["state"], "completed", result.body.jsonString)
        XCTAssertEqual(result.body["result"], .string(expected))
        XCTAssertEqual(result.body["comparison"]?["reason"], .string(stop))
        XCTAssertEqual(result.body["comparison"]?["calls"], .int(expectedCalls))
        let duplicate = await h.call(.designerDelegate, args, origin: .mcp)
        XCTAssertEqual(duplicate.body["job_id"], id)
        XCTAssertEqual(engine.contexts.count, expectedCalls)
        XCTAssertEqual(engine.contexts.first?.modelRun?.modelID, "lead")
        XCTAssertEqual(engine.contexts.dropFirst().first?.modelRun?.modelID, "critic")
        XCTAssertEqual(h.store.selectedModelID, "lead")
    }

    func testLeadAndReviewerKeepImprovedDraft() async throws {
        try await exercise(["Menu", "REVISE 50\nRequires two key presses", "Visible switch", "PASS 92\nOne press"],
                           expectedCalls: 4, stop: "passed", expected: "Visible switch")
    }

    func testConflictingIndependentReviewsStopWithoutAnEdit() async throws {
        try await exercise(["Switch", "PASS 90\nGood", "REVISE 49\nNeeds labels"], reviewers: ["critic","independent"],
                           expectedCalls: 3, stop: "disagreement", expected: "Switch")
    }

    func testBudgetRepeatAndRegressionKeepEarlierDraft() async throws {
        let first = ["Switch", "REVISE 70\nCheck contrast"]
        try await exercise(first, limit: 3, expectedCalls: 2, stop: "budget", expected: "Switch")
        try await exercise(first + [" Switch  "], expectedCalls: 3, stop: "repeated", expected: "Switch")
        try await exercise(first + ["Menu", "PASS 50\nLost focus"], expectedCalls: 4, stop: "regression", expected: "Switch")
        try await exercise(first + ["Menu", "REVISE 70\nUnchanged"], expectedCalls: 4, stop: "unchanged", expected: "Switch")
        try await exercise(first + ["Icon", "REVISE 80\nNo label", "Toggle", "REVISE 89\nLong label"],
                           expectedCalls: 6, stop: "limit", expected: "Toggle")
    }

    func testUnusableReviewDoesNotCauseAnotherModelCall() async throws {
        try await exercise(["Switch","No verdict"], expectedCalls: 2, stop: "unverified", expected: "Switch")
    }

    func testUnknownDuplicateOrPinnedReviewerAndDirectorAutoLoopAreRejected() async throws {
        for reviewers in [["missing"], ["lead"], ["critic", "critic"]] {
            try await exercise([], reviewers: reviewers, invalid: true, expectedCalls: 0)
        }
        try await exercise([], director: true, invalid: true, expectedCalls: 0)
    }
}
