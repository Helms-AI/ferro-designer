import XCTest
@testable import FerroDesignerKit

@MainActor
final class DesignerDirectionsViewTests: XCTestCase {
    func testReviewAnIncomingBriefAndPinTwoLayersInTheNativeSheet() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        h.store.workspaceLayout.assistantDockEdge = .right
        h.store.aiDrawerOpen = true
        h.store.setAssistantScopePreference(.activeProject)
        let host = HostedStudio(store: h.store, width: 1250, height: 830)
        defer { host.close() }
        let result = await h.call(.designerBrief, [
            "project": "demo", "request_id": "start", "outcomes": ["Design a homepage"]
        ], origin: .mcp)
        let thread = try XCTUnwrap(result.body["thread_id"]?.textValue)
        h.store.selectAssistantThread(id: thread)
        await host.screen.expect("Design brief")
        try host.screen.press("Design brief")
        let briefSheet = try await host.sheet()
        await briefSheet.expect("Explore directions")
        try briefSheet.press("Explore directions")
        // A second larger sheet can render beyond its parent while assistive
        // controls outside the parent's bounds are reported as offscreen.
        let sheet = briefSheet
        await sheet.expect("Back to brief")
        await sheet.expect("Compare directions")
        XCTAssertFalse(try sheet.isEnabled("Compare directions"))
        try sheet.type("Spaces for every team", into: "Headline")
        try sheet.type("Plan and review work together.", into: "Description")
        try sheet.type("Explore workspaces", into: "Action label")
        _ = await sheet.wait { (try? sheet.isEnabled("Compare directions")) == true }
        try sheet.press("Compare directions")
        await sheet.expect("Editorial lead")
        try sheet.type("Keep the introduction compact", into: "Reason")
        try sheet.press("Keep hero")
        await sheet.expect("Hero kept")
        try sheet.press("Editorial lead")
        try sheet.press("Navigation")
        try sheet.type("The centered menu reads well", into: "Reason")
        try sheet.press("Keep navigation")
        await sheet.expect("Navigation kept")
        try sheet.press("My mix")
        await sheet.expect("Kept choices")
        let board = try XCTUnwrap(h.store.directionBoards.first)
        XCTAssertEqual(board.selection(for: .hero), board.directions[0].id)
        XCTAssertEqual(board.selection(for: .navigation), board.directions[1].id)
        let terminal = await h.call(.designerBoard, [
            "project": "demo", "board_id": .string(board.id), "preview": true
        ], origin: .mcp)
        XCTAssertEqual(terminal.body["revision"], 3)
        XCTAssertTrue(terminal.body["html"]?.textValue?.contains("data-navigation=\"editorial\"") == true)
        try sheet.press("Back to brief")
        await sheet.expect("Explore directions")
        try sheet.press("Explore directions")
        await sheet.expect("Kept choices")
    }
}
