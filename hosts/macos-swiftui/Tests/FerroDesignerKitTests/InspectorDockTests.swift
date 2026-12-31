import XCTest
@testable import FerroDesignerKit

/// App Designer's inspector shows as a tab in the Assistant's dock while that dock is open
/// at the window's side, and in its own pane otherwise.
@MainActor
final class InspectorDockTests: XCTestCase {
    private var h: ToolHarness!
    private let repoName = "example-org/sample"
    private let elementJSON = """
    {"selector":"#buy","tag":"button","text":"Buy","computedColorHex":"#112233","computedBackgroundHex":"#445566","computedRadiusPx":4,"computedPadding":"8px"}
    """

    override func setUp() async throws {
        h = try ToolHarness()
        let clone = h.root.appendingPathComponent("clone", isDirectory: true)
        try FileManager.default.createDirectory(at: clone, withIntermediateDirectories: true)
        try "<html><body>Hi</body></html>".write(
            to: clone.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        h.store.projects[0].repos = [
            LinkedRepo(fullName: repoName, platformTarget: "web-react", syncPath: "tokens.css", localPath: clone.path)
        ]
        h.store.navigate(to: .appDesigner)
        h.store.setAssistantDockEdge(.right)
        h.store.aiDrawerOpen = true
    }

    override func tearDown() async throws {
        h.store.cancelAssistant()
        h.store.stopLiveRepoPreviewSync()
        h.cleanUp()
    }

    // MARK: - When the inspector shares the dock

    func testInspectorSharesTheDockWhileTheAssistantIsOpenAtTheSide() {
        XCTAssertTrue(h.store.inspectorSharesAssistantDock)
        h.store.setAssistantDockEdge(.left)
        XCTAssertTrue(h.store.inspectorSharesAssistantDock)
    }

    func testInspectorKeepsItsOwnPaneWhileTheAssistantIsClosed() {
        h.store.aiDrawerOpen = false
        XCTAssertFalse(h.store.inspectorSharesAssistantDock)
    }

    func testInspectorKeepsItsOwnPaneWhileTheAssistantIsDockedAtTheBottom() {
        h.store.setAssistantDockEdge(.bottom)
        XCTAssertFalse(h.store.inspectorSharesAssistantDock)
    }

    func testOnlyARepositoryInAppDesignerHasAnInspectorToShare() throws {
        try h.store.selectAppPreviewSource(nil)
        XCTAssertFalse(h.store.inspectorSharesAssistantDock, "the sandbox has no inspector")
        try h.store.selectAppPreviewSource(repoName)
        XCTAssertTrue(h.store.inspectorSharesAssistantDock)
        h.store.navigate(to: .projects)
        h.store.aiDrawerOpen = true
        XCTAssertFalse(h.store.inspectorSharesAssistantDock, "other screens have no inspector")
    }

    // MARK: - Which panel is in front

    func testTheDockStartsOnTheAssistant() {
        XCTAssertEqual(h.store.appDesigner.dockPanel, .assistant)
    }

    func testOpeningTheDockPutsTheAssistantInFront() {
        h.store.appDesigner.dockPanel = .inspector
        h.store.aiDrawerOpen = false
        XCTAssertEqual(h.store.appDesigner.dockPanel, .inspector, "closing changes nothing")
        h.store.aiDrawerOpen = true
        XCTAssertEqual(h.store.appDesigner.dockPanel, .assistant)
    }

    func testBringingTheInspectorForwardSelectsItsTabAndPanel() {
        h.store.appDesigner.isInspectorOpen = false
        h.store.appDesigner.bringInspectorForward(.critique)
        XCTAssertEqual(h.store.appDesigner.dockPanel, .inspector)
        XCTAssertEqual(h.store.appDesigner.inspectorTab, .critique)
        XCTAssertTrue(h.store.appDesigner.isInspectorOpen, "its own pane opens too, for when the dock closes")
    }

    func testBringingTheInspectorForwardKeepsItsTabWhenNoneIsNamed() {
        h.store.appDesigner.inspectorTab = .inspect
        h.store.appDesigner.bringInspectorForward()
        XCTAssertEqual(h.store.appDesigner.dockPanel, .inspector)
        XCTAssertEqual(h.store.appDesigner.inspectorTab, .inspect)
    }

    /// A result that arrives while the person reads the Assistant must not hide the reply.
    // MARK: - What the person does in the dock

    func testChoosingTheInspectorTabOpensTheInspector() {
        h.store.appDesigner.hideInspector()
        h.store.selectDockPanel(.inspector)
        XCTAssertEqual(h.store.appDesigner.dockPanel, .inspector)
        XCTAssertTrue(h.store.appDesigner.isInspectorOpen, "it stays in view when the dock moves to the bottom")
        h.store.setAssistantDockEdge(.bottom)
        XCTAssertTrue(h.store.isInspectorShown)
    }

    func testChoosingTheAssistantTabLeavesTheInspectorOpenBehindIt() {
        h.store.selectDockPanel(.inspector)
        h.store.selectDockPanel(.assistant)
        XCTAssertEqual(h.store.appDesigner.dockPanel, .assistant)
        XCTAssertFalse(h.store.isInspectorShown)
        XCTAssertTrue(h.store.appDesigner.isInspectorOpen)
    }

    func testCollapsingTheDockTakesTheInspectorInFrontWithIt() {
        h.store.selectDockPanel(.inspector)
        h.store.collapseSideDock()
        XCTAssertFalse(h.store.aiDrawerOpen)
        XCTAssertFalse(h.store.isInspectorShown, "the collapsed inspector does not come back as its own pane")
    }

    func testCollapsingTheDockLeavesAnInspectorThatWasBehindTheAssistant() {
        h.store.appDesigner.showInspector(.drift)
        h.store.collapseSideDock()
        XCTAssertFalse(h.store.aiDrawerOpen)
        XCTAssertTrue(h.store.isInspectorShown, "an open inspector takes its own pane again")
    }

    func testCollapsingTheDockOnAnotherScreenOnlyClosesTheAssistant() {
        h.store.appDesigner.bringInspectorForward(.critique)
        h.store.navigate(to: .projects)
        h.store.aiDrawerOpen = true
        h.store.collapseSideDock()
        XCTAssertFalse(h.store.aiDrawerOpen)
        XCTAssertTrue(h.store.appDesigner.isInspectorOpen)
    }

    func testAResultSelectsItsTabButLeavesTheAssistantInFront() throws {
        try h.store.recordInspectedElement(elementJSON)
        XCTAssertEqual(h.store.appDesigner.inspectorTab, .inspect)
        XCTAssertEqual(h.store.appDesigner.dockPanel, .assistant)
    }

    func testAnApprovalRequestBringsTheAssistantForward() async {
        h.store.appDesigner.dockPanel = .inspector
        let store = h.store
        let asking = Task { await store.requestToolApproval([AssistantToolCall(name: "ds_update_token")]) }
        while h.store.pendingToolApproval == nil { await Task.yield() }
        XCTAssertEqual(h.store.appDesigner.dockPanel, .assistant)
        h.store.resolveToolApproval(approved: false)
        _ = await asking.value
    }

    func testSendingAPromptBringsTheAssistantForward() {
        h.store.appDesigner.dockPanel = .inspector
        h.store.aiInput = "What drifted?"
        h.store.submitAssistantPrompt()
        XCTAssertEqual(h.store.appDesigner.dockPanel, .assistant)
    }

    // MARK: - Tools

    func testInspectorToolBringsTheInspectorForward() async {
        var res = await h.call(.appInspectorSet, ["tab": "critique"])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.appDesigner.dockPanel, .inspector)
        XCTAssertEqual(res.body["inspector"]?["tab"], "critique")
        XCTAssertEqual(res.body["inspector"]?["open"], true)
        XCTAssertEqual(res.body["inspector"]?["docked_with_assistant"], true)

        res = await h.call(.appInspectorSet, ["open": false])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.appDesigner.dockPanel, .assistant)
        XCTAssertEqual(res.body["inspector"]?["open"], false)

        res = await h.call(.appInspectorSet, ["open": true])
        XCTAssertEqual(h.store.appDesigner.dockPanel, .inspector)
        XCTAssertEqual(h.store.appDesigner.inspectorTab, .critique, "showing it again keeps its tab")
        XCTAssertEqual(res.body["inspector"]?["open"], true)
    }

    func testInspectorToolReportsItsOwnPaneWhileTheAssistantIsClosed() async {
        h.store.aiDrawerOpen = false
        var res = await h.call(.appInspectorSet, ["tab": "drift"])
        XCTAssertEqual(res.body["inspector"]?["docked_with_assistant"], false)
        XCTAssertEqual(res.body["inspector"]?["open"], true)
        res = await h.call(.appInspectorSet, ["open": false])
        XCTAssertEqual(res.body["inspector"]?["open"], false)
        XCTAssertFalse(h.store.appDesigner.isInspectorOpen)
    }

    // MARK: - Inspect tab fields

    func testInspectingAnElementFillsTheOverrideFields() throws {
        h.store.appDesigner.overrideDraft.committedNote = "Committed color.accent = #000000"
        try h.store.recordInspectedElement(elementJSON)
        XCTAssertEqual(h.store.appDesigner.overrideDraft.value, "#112233")
        XCTAssertEqual(h.store.appDesigner.overrideDraft.committedNote, "")
    }

    func testChangingTheSourceClearsTheCritiqueError() throws {
        h.store.appDesigner.critiqueError = "Critique failed: no page"
        try h.store.selectAppPreviewSource(nil)
        XCTAssertNil(h.store.appDesigner.critiqueError)
    }
}

final class TokenOverrideDraftTests: XCTestCase {
    private func element(
        color: String = "#112233",
        background: String = "#445566",
        matched: [String: String] = [:],
        token: String? = nil,
        cssVar: String? = nil
    ) -> InspectedElementSnapshot {
        InspectedElementSnapshot(
            selector: "#buy", tag: "button", text: "Buy",
            computedColorHex: color, computedBackgroundHex: background,
            computedRadiusPx: 4, computedPadding: "8px",
            matchedTokens: matched, suggestedTokenName: token, suggestedCssVar: cssVar)
    }

    func testStartsOnTheAccent() {
        let draft = TokenOverrideDraft()
        XCTAssertEqual(draft.variable, "--color-accent")
        XCTAssertEqual(draft.tokenName, "color.accent")
        XCTAssertEqual(draft.value, "")
        XCTAssertFalse(draft.canCommit)
    }

    func testFillUsesTheSuggestedVariableAndToken() {
        var draft = TokenOverrideDraft()
        draft.fill(from: element(matched: ["color.border": "#445566"], token: "color.surface", cssVar: "--color-surface"))
        XCTAssertEqual(draft.variable, "--color-surface")
        XCTAssertEqual(draft.tokenName, "color.surface")
    }

    func testFillFallsBackToTheFirstMatchedTokenByName() {
        var draft = TokenOverrideDraft()
        draft.fill(from: element(matched: ["color.text": "#112233", "color.border": "#445566"]))
        XCTAssertEqual(draft.tokenName, "color.border")
        XCTAssertEqual(draft.variable, "--color-accent")
    }

    func testFillFallsBackToTheAccent() {
        var draft = TokenOverrideDraft(variable: "--color-surface", tokenName: "color.surface")
        draft.fill(from: element(token: "", cssVar: ""))
        XCTAssertEqual(draft.variable, "--color-accent")
        XCTAssertEqual(draft.tokenName, "color.accent")
    }

    func testFillTakesTheTextColorThenTheBackground() {
        var draft = TokenOverrideDraft()
        draft.fill(from: element())
        XCTAssertEqual(draft.value, "#112233")
        draft.fill(from: element(color: ""))
        XCTAssertEqual(draft.value, "#445566")
    }

    func testFillKeepsTheValueWhenTheElementHasNoColor() {
        var draft = TokenOverrideDraft(value: "#abcdef")
        draft.fill(from: element(color: "", background: ""))
        XCTAssertEqual(draft.value, "#abcdef")
    }

    func testFillClearsTheCommitNote() {
        var draft = TokenOverrideDraft(committedNote: "Committed color.accent = #000000")
        draft.fill(from: element())
        XCTAssertEqual(draft.committedNote, "")
    }

    func testCommitNeedsATokenAndAValue() {
        XCTAssertTrue(TokenOverrideDraft(tokenName: "color.accent", value: "#000000").canCommit)
        XCTAssertFalse(TokenOverrideDraft(tokenName: "  ", value: "#000000").canCommit)
        XCTAssertFalse(TokenOverrideDraft(tokenName: "color.accent", value: " ").canCommit)
    }
}
