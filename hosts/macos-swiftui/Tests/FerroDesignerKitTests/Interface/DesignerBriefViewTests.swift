import XCTest
@testable import FerroDesignerKit

@MainActor
final class DesignerBriefViewTests: XCTestCase {
    func testAnIncomingBriefOpensInTheDockAndFeedbackReachesTheTerminal() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        h.store.workspaceLayout.assistantDockEdge = .right
        h.store.aiDrawerOpen = true
        h.store.setAssistantScopePreference(.activeProject)
        let host = HostedStudio(store: h.store, width: 1220, height: 800)
        defer { host.close() }
        XCTAssertFalse(host.screen.controls().contains("Design brief"))
        let result = await h.call(.designerBrief, [
            "project": "demo", "request_id": "launch", "outcomes": ["Review the homepage"],
            "participant": "Studio terminal", "constraints": ["Preserve the switch"],
            "open_questions": ["Which navigation works best?"]
        ], origin: .mcp)
        let thread = try XCTUnwrap(result.body["thread_id"]?.textValue)
        let update = await h.call(.designerConverse, [
            "project": "demo", "thread_id": .string(thread), "request_id": "variant", "message": "Compare this version",
            "participant": "Studio terminal", "artifact_id": "Homepage", "revision": "B"
        ], origin: .mcp)
        XCTAssertFalse(update.isError)
        h.store.selectAssistantThread(id: thread)
        await host.screen.expect("Design brief")
        try host.screen.press("Design brief")
        let sheet = try await host.sheet()
        await sheet.expect("Preserve the switch")
        await sheet.expect("Studio terminal")
        await sheet.expect("Which navigation works best?")
        try sheet.press("Homepage · B")
        try sheet.type("Keep this header", into: "Feedback")
        _ = await sheet.wait { (try? sheet.isEnabled("Share feedback")) == true }
        try sheet.press("Share feedback")
        _ = await sheet.wait { h.store.activeDesignerEvents.last?.kind == .feedback }
        let read = await h.call(.designerProgress, ["project": "demo", "thread_id": .string(thread)], origin: .mcp)
        let last = try XCTUnwrap(read.body["events"]?.arrayValue?.last)
        XCTAssertEqual(last["message"], "Keep this header")
        XCTAssertEqual(last["artifact_id"], "Homepage")
        XCTAssertEqual(last["revision"], "B")
    }
}
