import XCTest
@testable import FerroDesignerKit

@MainActor
final class TrialToolsTests: XCTestCase {
    private var h: ToolHarness!
    override func setUp() async throws { h = try ToolHarness() }
    override func tearDown() async throws { h.cleanUp() }

    func testSuggestionsAreNewDistinctAndRepeatable() async throws {
        let first = h.store.suggestTrials(count: 6)
        XCTAssertEqual(first.count, 6)
        XCTAssertEqual(Set(first).count, 6)
        XCTAssertEqual(first, h.store.suggestTrials(count: 6))
        XCTAssertNotEqual(first, h.store.suggestTrials(count: 6, seed: 1))
        XCTAssertEqual(Set(first.compactMap { $0["layout"] }).count, 6, "each suggestion uses another layout while there are any")
        let fixed = await h.call(.trialSuggest, ["count": 3, "medium": "type-only"])
        XCTAssertEqual(fixed.body["suggestions"]?.arrayValue?.count, 3, fixed.body.jsonString)
        for item in fixed.body["suggestions"]?.arrayValue ?? [] { XCTAssertEqual(item["medium"], "type-only") }
    }

    func testAChoiceThatOnlyFailedIsNotSuggestedAgain() async throws {
        let bad = await h.call(.trialSave, ["subject": "One", "layout": "map", "verdict": "bad", "notes": .strings(["Lost at 390"])])
        XCTAssertFalse(bad.isError, bad.body.jsonString)
        XCTAssertFalse(h.store.suggestTrials(count: 24).contains { $0["layout"] == "map" })
        _ = await h.call(.trialSave, ["subject": "Two", "layout": "map", "verdict": "good", "notes": .strings(["Clear at 1440"])])
        XCTAssertTrue(h.store.suggestTrials(count: 24).contains { $0["layout"] == "map" })
    }

    func testPlanJudgeListAndDelete() async throws {
        let plan = await h.call(.trialSave, ["subject": "Ferro site", "layout": "Split pinned", "motion": "melt", "sources": .strings(["https://example.com"])])
        XCTAssertEqual(plan.body["trial"]?["verdict"], "planned", plan.body.jsonString)
        XCTAssertEqual(plan.body["trial"]?["choices"]?["layout"], "split-pinned")
        let unproven = await h.call(.trialSave, ["id": "ferro-site", "verdict": "neutral"])
        XCTAssertTrue(unproven.isError, "a verdict needs what was seen")
        XCTAssertEqual(h.store.designTrials.first?.verdict, .planned)
        let judged = await h.call(.trialSave, ["id": "ferro-site", "verdict": "neutral", "notes": .strings(["Fine, not memorable"])])
        XCTAssertEqual(judged.body["trial"]?["choices"]?["motion"], "melt", judged.body.jsonString)
        XCTAssertEqual(h.store.persistence.loadDesignTrials(), h.store.designTrials)
        let listed = await h.call(.trialList, ["verdict": "neutral"])
        XCTAssertEqual(listed.body["trials"]?.arrayValue?.count, 1)
        let melt = listed.body["choices"]?.arrayValue?.first { $0["option"] == "melt" }
        XCTAssertEqual(melt?["neutral"], 1, "a new choice joins the list")
        let opened = await h.call(.studioNavigate, ["screen": "knowledge", "item": "ferro-site"])
        XCTAssertFalse(opened.isError, opened.body.jsonString)
        XCTAssertEqual(h.store.knowledgeFocus, "ferro-site")
        let empty = await h.call(.trialSave, ["subject": "Nothing chosen"])
        XCTAssertTrue(empty.isError)
        let deleted = await h.call(.trialDelete, ["id": "ferro-site", "confirm": true])
        XCTAssertFalse(deleted.isError, deleted.body.jsonString)
        XCTAssertTrue(h.store.designTrials.isEmpty)
    }
}
