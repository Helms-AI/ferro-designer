import XCTest
@testable import FerroDesignerKit

@MainActor
final class LiveOverrideReviewTests: XCTestCase {
    private var h: ToolHarness!

    override func setUp() async throws {
        h = try ToolHarness()
        var web = DesignSystemModel.ferroCoreDefault()
        web.id = "web"
        web.name = "Web"
        web.version = "1.1.0"
        web.tokens = [
            DesignToken(tier: .semantic, name: "text", dtcgType: "color", value: "{ink}"),
            DesignToken(tier: .primitive, name: "ink", dtcgType: "color", value: "#123")
        ]
        web.darkTokenOverrides = ["ink": "#FFCCAA"]
        web.lightTokenOverrides = ["ink": "#556677"]
        h.store.designSystems.append(web)
        h.store.projects[0].designSystemId = web.id
        h.store.designSystemPreviewLightMode = false
        h.store.appDesigner.overrideDraft = TokenOverrideDraft(tokenName: " text ", value: "#fca")
    }

    override func tearDown() async throws {
        h.store.stopWorkspaceWatcher()
        h.cleanUp()
        h = nil
    }

    func testSelectionReplacesThePromptAndLeavesTheMatchingAliasIntact() throws {
        h.store.isLiveInspectMode = true
        XCTAssertNotNil(h.store.inspectPrompt)
        let page = ##"{"selector":"section.hero","computedColorHex":"#ffccaa","computedBackgroundHex":"#334455"}"##
        let element = try h.store.recordInspectedElement(page)
        XCTAssertEqual(element.matchedTokens["color"], "text")
        XCTAssertNil(h.store.inspectPrompt)
        h.store.isLiveInspectMode = false
        XCTAssertNil(h.store.inspectPrompt)
        XCTAssertFalse(h.store.overrideReview.canCommit)
        XCTAssertEqual(h.store.projectDesignSystem?.tokens.first?.value, "{ink}")
    }

    func testReviewUsesTheProjectSystemAndActiveMode() {
        XCTAssertEqual(h.store.activeDesignSystem?.id, "ferro-core")
        let review = h.store.overrideReview
        XCTAssertEqual(review.commitTitle, "Commit to Web")
        XCTAssertEqual(review.original, "#FFCCAA")
        XCTAssertFalse(review.canCommit, "Case and shorthand do not change the resolved color")
        XCTAssertEqual(review.status, "No changes")
        h.store.designSystemPreviewLightMode = true
        XCTAssertEqual(h.store.overrideReview.original, "#556677")
        XCTAssertTrue(h.store.overrideReview.canCommit)
        h.store.appDesigner.overrideDraft.value = " #556677ff "
        XCTAssertFalse(h.store.overrideReview.canCommit)
        h.store.appDesigner.overrideDraft.value = "{ink}"
        XCTAssertFalse(h.store.overrideReview.canCommit, "A repeated alias also preserves the original")
    }

    func testAnEditBecomesTheNewOriginalAfterCommit() {
        h.store.appDesigner.overrideDraft.value = " #123456 "
        let review = h.store.overrideReview
        XCTAssertTrue(review.canCommit)
        XCTAssertEqual(review.status, "1 token changed")
        h.store.commitLiveTokenOverride(tokenName: review.tokenName, value: review.proposed, lightMode: false)
        XCTAssertEqual(h.store.overrideReview.original, "#123456")
        XCTAssertFalse(h.store.overrideReview.canCommit)
        h.store.appDesigner.overrideDraft.committedNote = "Committed"
        h.store.editOverrideValue("#334455")
        XCTAssertEqual(h.store.appDesigner.overrideDraft.committedNote, "")
    }

    func testAnIncompleteColorDoesNotCommitAndAlphaChangesCount() {
        h.store.appDesigner.overrideDraft.value = "#ffcca"
        XCTAssertFalse(h.store.overrideReview.canCommit)
        XCTAssertFalse(h.store.overrideReview.status.isEmpty)
        h.store.appDesigner.overrideDraft.value = "#ffccaa80"
        XCTAssertTrue(h.store.overrideReview.canCommit)
        h.store.appDesigner.overrideDraft.value = "#fcaf"
        XCTAssertFalse(h.store.overrideReview.canCommit)
    }

    func testChangingTheTargetClearsThePreviousCommitMessage() {
        h.store.appDesigner.overrideDraft.committedNote = "Committed"
        h.store.appDesigner.overrideDraft.tokenName = "ink"
        XCTAssertEqual(h.store.appDesigner.overrideDraft.committedNote, "")
        h.store.appDesigner.overrideDraft.committedNote = "Committed"
        h.store.appDesigner.overrideDraft.variable = "--ink"
        XCTAssertEqual(h.store.appDesigner.overrideDraft.committedNote, "")
    }

    func testANewTokenIsAllowedButMissingInputsAndMissingSystemsHaveReasons() {
        h.store.appDesigner.overrideDraft = TokenOverrideDraft(tokenName: "size.new", value: "8px")
        XCTAssertNil(h.store.overrideReview.original)
        XCTAssertTrue(h.store.overrideReview.canCommit)
        h.store.appDesigner.overrideDraft.value = " \n"
        XCTAssertFalse(h.store.overrideReview.canCommit)
        XCTAssertFalse(h.store.overrideReview.status.isEmpty)
        h.store.appDesigner.overrideDraft = TokenOverrideDraft(tokenName: "\n", value: "8px")
        XCTAssertFalse(h.store.overrideReview.canCommit)
        XCTAssertFalse(h.store.overrideReview.status.isEmpty)
        h.store.appDesigner.overrideDraft.tokenName = "size.new"
        h.store.projects[0].designSystemId = "missing"
        XCTAssertFalse(h.store.overrideReview.canCommit)
        XCTAssertFalse(h.store.overrideReview.status.isEmpty)
    }
}
