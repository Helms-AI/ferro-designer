import AppKit
import SwiftUI
import XCTest
@testable import FerroDesigner
@testable import FerroDesignerKit

/// The top bar and the panels beside the page: what fits in a small window, and the one button
/// that opens the MCP Stream.
final class TopBarAndSidePanelTests: XCTestCase {
    private typealias Layout = WorkspaceLayoutState

    private func center(_ layout: Layout, viewport: Double, panels: Int) -> Double {
        viewport - layout.assistantSideWidth - layout.mcpStreamDrawerWidth - Double(panels) * Layout.splitterWidth
    }

    // MARK: - Side panels that are open together

    func testBothPanelsFitBesideThePageInTheSmallestWindow() {
        let saved = Layout(assistantDockEdge: .right, assistantSideWidth: 360, mcpStreamDrawerWidth: 340)
        let fitted = saved.fitted(
            viewportWidth: Layout.minWindowWidth, viewportHeight: 700,
            sideAssistantOpen: true, mcpStreamOpen: true
        )
        // The drawer gives up width first, down to its minimum. Then the Assistant gives the rest.
        XCTAssertEqual(fitted.mcpStreamDrawerWidth, Layout.mcpWidthRange.lowerBound)
        XCTAssertEqual(fitted.assistantSideWidth, 324)
        XCTAssertEqual(center(fitted, viewport: Layout.minWindowWidth, panels: 2), Layout.minCenterWidth)
    }

    func testTheDrawerGivesUpWidthBeforeTheAssistant() {
        let saved = Layout(assistantDockEdge: .left, assistantSideWidth: 360, mcpStreamDrawerWidth: 340)
        let fitted = saved.fitted(viewportWidth: 1150, viewportHeight: 700, sideAssistantOpen: true, mcpStreamOpen: true)
        XCTAssertEqual(fitted.assistantSideWidth, 360)
        XCTAssertEqual(fitted.mcpStreamDrawerWidth, 294)
        XCTAssertEqual(center(fitted, viewport: 1150, panels: 2), Layout.minCenterWidth)
    }

    func testPanelsKeepTheirSavedWidthsWhenTheWindowHasRoom() {
        let saved = Layout(assistantDockEdge: .right, assistantSideWidth: 360, mcpStreamDrawerWidth: 340)
        let fitted = saved.fitted(viewportWidth: 1360, viewportHeight: 860, sideAssistantOpen: true, mcpStreamOpen: true)
        XCTAssertEqual(fitted.assistantSideWidth, 360)
        XCTAssertEqual(fitted.mcpStreamDrawerWidth, 340)
    }

    func testOnePanelAloneLeavesRoomForItsSplitter() {
        let wideAssistant = Layout(assistantDockEdge: .right, assistantSideWidth: 620, mcpStreamDrawerWidth: 340)
        let assistantOnly = wideAssistant.fitted(
            viewportWidth: Layout.minWindowWidth, viewportHeight: 700,
            sideAssistantOpen: true, mcpStreamOpen: false
        )
        XCTAssertEqual(assistantOnly.assistantSideWidth, Layout.minWindowWidth - Layout.minCenterWidth - Layout.splitterWidth)
        XCTAssertEqual(assistantOnly.mcpStreamDrawerWidth, 340, "a closed drawer keeps its saved width")

        let wideDrawer = Layout(assistantDockEdge: .right, assistantSideWidth: 360, mcpStreamDrawerWidth: 560)
        let drawerOnly = wideDrawer.fitted(
            viewportWidth: 1000, viewportHeight: 700,
            sideAssistantOpen: false, mcpStreamOpen: true
        )
        XCTAssertEqual(drawerOnly.mcpStreamDrawerWidth, 1000 - Layout.minCenterWidth - Layout.splitterWidth)
        XCTAssertEqual(drawerOnly.assistantSideWidth, 360, "a collapsed Assistant keeps its saved width")
    }

    func testAnAssistantAtTheBottomTakesNoWidthFromTheDrawer() {
        let saved = Layout(assistantDockEdge: .bottom, assistantSideWidth: 620, mcpStreamDrawerWidth: 560)
        let fitted = saved.fitted(
            viewportWidth: Layout.minWindowWidth, viewportHeight: 700,
            sideAssistantOpen: true, mcpStreamOpen: true
        )
        XCTAssertEqual(fitted.mcpStreamDrawerWidth, 560)
        XCTAssertEqual(fitted.assistantSideWidth, 620)
    }

    func testNoPanelGoesBelowItsMinimum() {
        let saved = Layout(assistantDockEdge: .right, assistantSideWidth: 500, mcpStreamDrawerWidth: 500)
        let fitted = saved.fitted(viewportWidth: 800, viewportHeight: 600, sideAssistantOpen: true, mcpStreamOpen: true)
        XCTAssertEqual(fitted.assistantSideWidth, Layout.sideWidthRange.lowerBound)
        XCTAssertEqual(fitted.mcpStreamDrawerWidth, Layout.mcpWidthRange.lowerBound)
    }

    func testTheSmallestWindowHoldsBothPanelsAtTheirMinimum() {
        let needed = Layout.minCenterWidth + Layout.sideWidthRange.lowerBound
            + Layout.mcpWidthRange.lowerBound + 2 * Layout.splitterWidth
        XCTAssertGreaterThanOrEqual(Layout.minWindowWidth, needed)
    }

    func testFittingKeepsTheHeightAndPaneLimits() {
        let saved = Layout(assistantDockEdge: .bottom, assistantBottomHeight: 560)
        let fitted = saved.fitted(viewportWidth: 1080, viewportHeight: 700, sideAssistantOpen: false, mcpStreamOpen: false)
        XCTAssertEqual(fitted, saved.clamped(viewportWidth: 1080, viewportHeight: 700))
        XCTAssertEqual(fitted.assistantBottomHeight, 385, accuracy: 0.001)
    }

    // MARK: - The one MCP Stream button

    func testTheButtonCountsUnreadEventsOnlyWhileTheDrawerIsClosed() {
        let closed = McpStreamButton(isOpen: false, unreadCount: 3, latestNotice: nil, writesPaused: false)
        XCTAssertEqual(closed.title, "MCP Stream (3)")
        XCTAssertEqual(closed.unreadLabel, "3")

        let open = McpStreamButton(isOpen: true, unreadCount: 3, latestNotice: nil, writesPaused: false)
        XCTAssertEqual(open.title, "MCP Stream")
        XCTAssertNil(open.unreadLabel)

        let quiet = McpStreamButton(isOpen: false, unreadCount: 0, latestNotice: nil, writesPaused: false)
        XCTAssertEqual(quiet.title, "MCP Stream")
        XCTAssertNil(quiet.unreadLabel)

        let busy = McpStreamButton(isOpen: false, unreadCount: 240, latestNotice: nil, writesPaused: false)
        XCTAssertEqual(busy.title, "MCP Stream (99+)")
    }

    func testTheButtonHelpCarriesTheLatestNoticeAndThePause() {
        let plain = McpStreamButton(isOpen: false, unreadCount: 0, latestNotice: nil, writesPaused: false)
        XCTAssertEqual(plain.help, "Show the MCP Stream.")

        let open = McpStreamButton(isOpen: true, unreadCount: 0, latestNotice: "  ", writesPaused: false)
        XCTAssertEqual(open.help, "Hide the MCP Stream.")

        let live = McpStreamButton(
            isOpen: false, unreadCount: 1,
            latestNotice: "antigravity changed color.accent", writesPaused: true
        )
        XCTAssertEqual(
            live.help,
            "Show the MCP Stream. External writes are paused. Latest: antigravity changed color.accent"
        )
        XCTAssertTrue(live.writesPaused)
    }

    @MainActor
    func testTheStoreFeedsTheButtonFromTheDrawerState() async throws {
        let harness = try ToolHarness()
        defer { harness.cleanUp() }
        let store = harness.store
        XCTAssertEqual(store.mcpStreamButton.title, "MCP Stream")

        _ = StudioCommandExecutor.execute(
            capabilityID: .dsUpdateToken,
            arguments: ["data_dir": harness.root.path, "system": "ferro-core", "name": "color.accent", "dark_value": "#2563eb"],
            bridge: FerroCoreBridge(binaryURL: nil), allowStorage: false, allowConnector: false, allowLocal3d: false,
            source: "mcp", clientName: "antigravity"
        )
        store.reloadPersistedStateFromDisk()
        XCTAssertEqual(store.mcpStreamButton.title, "MCP Stream (1)")
        XCTAssertTrue(store.mcpStreamButton.help.contains("color.accent"))
        XCTAssertFalse(store.mcpStreamButton.isOpen)

        store.toggleMcpStreamDrawer()
        XCTAssertEqual(store.mcpStreamButton.title, "MCP Stream")
        XCTAssertTrue(store.mcpStreamButton.isOpen)

        store.toggleMcpReadOnlyPause()
        XCTAssertTrue(store.mcpStreamButton.writesPaused)
    }

    // MARK: - Names in a crowded top bar

    func testAShortNameIsShownWhole() {
        XCTAssertEqual(MiddleTruncation.fit("Ferro Core", limit: 24), "Ferro Core")
        XCTAssertEqual(MiddleTruncation.fit("exactly-twelve", limit: 14), "exactly-twelve")
    }

    func testALongNameKeepsItsStartAndItsEnd() {
        let name = "ferro-website-redesign-2027-marketing"
        let short = MiddleTruncation.fit(name, limit: 18)
        XCTAssertEqual(short.count, 18)
        XCTAssertEqual(short, "ferro-web…arketing")
        XCTAssertTrue(short.hasPrefix("ferro-web"))
        XCTAssertTrue(short.hasSuffix("arketing"), "the end tells two long names apart")
    }

    func testTruncationKeepsWholeCharactersAndNoSpaceAtTheCut() {
        // An emoji made of several code points counts as one character and is never split.
        XCTAssertEqual(MiddleTruncation.fit("👩‍👩‍👧‍👦 Family Design System Two", limit: 9), "👩‍👩‍👧‍👦 Fa…Two")
        XCTAssertEqual(MiddleTruncation.fit("Design System Number Two", limit: 15), "Design…ber Two")
        XCTAssertEqual(MiddleTruncation.fit("abcdefgh", limit: 1), "a…h", "a limit too small for both ends still shows both")
    }

    func testEachDenserTopBarShowsLess() {
        XCTAssertEqual(TopBarDensity.allCases, [.regular, .compact, .narrow, .tight, .minimal])
        // The project and design system names get shorter first, and never longer.
        XCTAssertEqual(TopBarDensity.allCases.map(\.nameLimit), [28, 18, 12, 12, 12])

        // Every Ferro app carries its wordmark, so it stays until the names are as short as they get.
        XCTAssertEqual(TopBarDensity.allCases.map(\.showsBrandName), [true, true, true, false, false])
        // Labels that explain an icon go last.
        XCTAssertEqual(TopBarDensity.allCases.map(\.showsAccountName), [true, true, true, true, false])
        XCTAssertEqual(TopBarDensity.allCases.map(\.showsStreamTitle), [true, true, true, true, false])

        // Every step shows less than the one before it, so the bar never skips a step that fits.
        for (wider, denser) in zip(TopBarDensity.allCases, TopBarDensity.allCases.dropFirst()) {
            XCTAssertNotEqual(
                [wider.nameLimit, wider.showsBrandName ? 1 : 0, wider.showsAccountName ? 1 : 0],
                [denser.nameLimit, denser.showsBrandName ? 1 : 0, denser.showsAccountName ? 1 : 0],
                "\(denser) must differ from \(wider)"
            )
        }

        XCTAssertEqual(TopBarDensity.compact.name("ferro-website-redesign-2027"), "ferro-web…ign-2027")
    }

    // MARK: - The frame every Ferro app shares

    func testTheTabsSitInTheMiddleOfTheWindowWhateverIsBesideThem() {
        let bar = TopBarGeometry(leading: 300, center: 400, trailing: 120, gap: 12)
        // Room for the wider side on both sides, so the tabs can be centered.
        XCTAssertEqual(bar.idealWidth, 400 + 2 * (300 + 12))
        XCTAssertEqual(bar.centerOrigin(in: 1360), 480)
        XCTAssertEqual(bar.centerOrigin(in: bar.idealWidth), 312)
    }

    func testTheTabsMoveOffCenterBeforeTheyCoverTheirNeighbor() {
        let wideStart = TopBarGeometry(leading: 300, center: 400, trailing: 120, gap: 12)
        XCTAssertEqual(wideStart.centerOrigin(in: 900), 312)
        let wideEnd = TopBarGeometry(leading: 120, center: 400, trailing: 300, gap: 12)
        XCTAssertEqual(wideEnd.centerOrigin(in: 900), 900 - 300 - 12 - 400)
    }

    @MainActor
    func testTheBarIsFiftyPointsHighAtEveryWidth() throws {
        let harness = try ToolHarness()
        defer { harness.cleanUp() }
        for width in [WorkspaceLayoutState.minWindowWidth, 1360, 1800] {
            let host = NSHostingView(rootView: StudioTopBar(store: harness.store).frame(width: width))
            XCTAssertEqual(host.fittingSize.height, 50, "at \(width) points")
        }
    }

    @MainActor
    func testTheWordmarkHasItsFontAndItsIcon() {
        BrandAssets.registerFonts()
        XCTAssertNotNil(NSFont(name: BrandAssets.wordmarkFont, size: 13.5))
        XCTAssertNotNil(BrandAssets.appIcon)
    }

    // MARK: - What the shell does with them

    func testTheTopBarHasOneMcpStreamButtonAndTheDrawerOpensWheneverItSaysOpen() throws {
        let app = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FerroDesigner", isDirectory: true)
        let shell = try String(contentsOf: app.appendingPathComponent("StudioShellView.swift"), encoding: .utf8)

        // One control in the top bar toggles the drawer. The drawer's own close button is the only other caller.
        var callers: [String: Int] = [:]
        var showsTheNoticeItself: [String] = []
        let files = try XCTUnwrap(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        for case let file as URL in files where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            let calls = text.components(separatedBy: "store.toggleMcpStreamDrawer()").count - 1
            if calls > 0 { callers[file.lastPathComponent] = calls }
            if text.contains("lastLiveSyncNotice") { showsTheNoticeItself.append(file.lastPathComponent) }
        }
        XCTAssertEqual(callers, ["StudioTopBar.swift": 1, "McpEventStreamView.swift": 1])
        XCTAssertEqual(showsTheNoticeItself, [], "the latest notice lives in the button's help")

        // The drawer is shown whenever the store says it is open: no width decides that.
        XCTAssertTrue(shell.contains("let showMcpDrawer = store.isMcpStreamDrawerOpen\n"))
        XCTAssertTrue(shell.contains(".fitted("))

        // The window minimum that the fit relies on comes from the same place.
        let window = try String(contentsOf: app.appendingPathComponent("FerroDesignerApp.swift"), encoding: .utf8)
        XCTAssertTrue(window.contains("minWidth: WorkspaceLayoutState.minWindowWidth"))
    }
}
