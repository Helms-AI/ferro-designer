import SwiftUI
import WebKit
import XCTest
import FerroDesignerKit
@testable import FerroDesigner

@MainActor
final class PreviewBrowserTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    private var window: NSWindow!
    private var store: StudioStore!
    private var host: NSHostingView<AppDesignerView>!
    private var web: WKWebView!

    override func setUp() async throws {
        _ = NSApplication.shared
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let page = root.appendingPathComponent("index.html")
        try #"<title>Home</title><a href="detail.html">Details</a>"#.write(to: page, atomically: true, encoding: .utf8)
        try "<title>Details</title>".write(to: root.appendingPathComponent("detail.html"), atomically: true, encoding: .utf8)
        store = StudioStore(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: root.appendingPathComponent("audit.jsonl")),
            persistence: DiskPersistenceStore(rootURL: root),
            webConnectorRegistry: WebConnectorRegistryBridge(configDirectory: root.appendingPathComponent("connectors"))
        )
        let repo = LinkedRepo(fullName: "example/site", platformTarget: "web-react", syncPath: "tokens.css", localPath: root.path)
        store.projects = [GitHubProject(id: "demo", name: "Demo", designSystemId: "", repos: [repo])]
        store.liveRepoURL = page
        store.liveRepoState = .running(url: page, pid: nil, command: "index.html")
        store.appDesigner.isInspectorOpen = false
        host = NSHostingView(rootView: AppDesignerView(store: store))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 600),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        web = try XCTUnwrap(descendants(of: host, matching: WKWebView.self).first)
    }

    override func tearDown() async throws {
        window?.contentView = nil
        web = nil
        host = nil
        window = nil
        store = nil
        try FileManager.default.removeItem(at: root)
    }

    func testRunningPageHasOneIconPickerForTheThreeViewportWidths() throws {
        let pickers = descendants(of: host, matching: NSSegmentedControl.self).filter { $0.segmentCount == 3 }
        XCTAssertEqual(pickers.count, 1)
        let picker = try XCTUnwrap(pickers.first)
        for (index, viewport) in CritiqueViewport.allCases.enumerated() {
            XCTAssertNotNil(picker.image(forSegment: index), "Give every viewport a device icon")
            XCTAssertTrue(picker.toolTip(forSegment: index)?.contains(viewport.label) == true)
            picker.selectedSegment = index
            XCTAssertTrue(picker.sendAction(picker.action, to: picker.target))
            XCTAssertEqual(store.appDesigner.viewport, viewport)
        }
        let pickerFrame = picker.convert(picker.bounds, to: nil)
        let pageFrame = web.convert(web.bounds, to: nil)
        XCTAssertLessThan(pickerFrame.minY - pageFrame.maxY, 20, "The picker belongs directly above the page")
        XCTAssertGreaterThan(pickerFrame.maxX, host.bounds.width - 24)
    }

    func testCenterOfToolbarStopsAndRestartsThePreviewAtBothWidths() async throws {
        showOffscreen()
        for width: CGFloat in [960, 480] {
            window.setContentSize(NSSize(width: width, height: 600))
            store.isLiveInspectMode = true
            try await clickToolbar(at: width / 2)
            XCTAssertEqual(store.liveRepoState, .stopped)
            XCTAssertNil(store.liveRepoURL)
            XCTAssertFalse(store.isLiveInspectMode)
            try await clickToolbar(at: width / 2)
            XCTAssertTrue(store.isAppPreviewActive)
            XCTAssertEqual(store.liveRepoURL?.lastPathComponent, "index.html")
        }
    }

    func testInspectRemainsReachableAtTheRightEdgeWithNoInspectorPane() async throws {
        store.designSystems = [.ferroCoreDefault()]
        store.projects[0].designSystemId = "ferro-core"
        window.setContentSize(NSSize(width: 480, height: 600))
        showOffscreen()
        let inspect = host.bounds.maxX - 32
        try await clickToolbar(at: inspect)
        XCTAssertTrue(store.isLiveInspectMode)
        XCTAssertEqual(store.appDesigner.inspectorTab, .inspect)
        try await clickToolbar(at: inspect)
        XCTAssertFalse(store.isLiveInspectMode)
    }

    func testEscapeLeavesInspectWithoutStoppingThePreview() async throws {
        store.designSystems = [.ferroCoreDefault()]
        store.projects[0].designSystemId = "ferro-core"
        window.setContentSize(NSSize(width: 480, height: 600))
        showOffscreen()
        try await clickToolbar(at: host.bounds.maxX - 32)
        XCTAssertTrue(store.isLiveInspectMode)
        host.layoutSubtreeIfNeeded()
        let escape = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false, keyCode: 53))
        XCTAssertTrue(window.performKeyEquivalent(with: escape))
        await Task.yield()
        XCTAssertFalse(store.isLiveInspectMode)
        XCTAssertTrue(store.isAppPreviewActive)
    }

    func testActualSizeScrollsThePageAndFitKeepsItsHistory() async throws {
        showOffscreen()
        let browser = try XCTUnwrap(store.appDesigner.surface as? LocalPreviewWebController)
        try await waitUntil { browser.isPageLoaded && web.bounds.width == 960 }
        _ = try await web.evaluateJavaScript("location.hash = '/details'; document.title = 'Unreloaded'")
        try await waitUntil { browser.canGoBack && web.title == "Unreloaded" }
        let picker = try zoomPicker()
        XCTAssertEqual(picker.selectedSegment, 0)
        XCTAssertEqual(web.pageZoom, 960.0 / 1440, accuracy: 0.001)
        try await selectZoom(1, in: picker)
        try await waitUntil { web.bounds.width == 1440 && web.pageZoom == 1 }
        XCTAssertEqual(browser.renderedSize?.width, 1440)
        let scroll = try XCTUnwrap(web.enclosingScrollView)
        let start = web.convert(web.bounds, to: nil).minX
        XCTAssertEqual(start, 0, accuracy: 1)
        let wheel = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                          wheel1: 0, wheel2: -300, wheel3: 0))
        web.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: wheel)))
        try await waitUntil { scroll.contentView.bounds.minX > 0 }
        XCTAssertLessThan(web.convert(web.bounds, to: nil).minX, start)
        XCTAssertGreaterThan(picker.convert(picker.bounds, to: nil).maxX, 920)
        try await selectZoom(0, in: picker)
        try await waitUntil { web.bounds.width == 960 && web.pageZoom < 1 && scroll.contentView.bounds.minX == 0 }
        XCTAssertEqual(web.title, "Unreloaded")
        XCTAssertEqual(browser.currentURL?.fragment, "/details")
        XCTAssertTrue(browser.canGoBack)
        try await selectZoom(1, in: picker)
        store.appDesigner.viewport = .compact390
        try await waitUntil { web.bounds.width == 390 && web.pageZoom == 1 }
        XCTAssertEqual(web.convert(web.bounds, to: nil).midX, 480, accuracy: 1)
    }

    func testCompactStatusBarKeepsLogAndZoomReachable() async throws {
        window.setContentSize(NSSize(width: 480, height: 600))
        store.liveRepoLogs = ["Serving local preview: index.html"]
        store.isLiveInspectMode = true
        showOffscreen()
        try await waitUntil { web.bounds.width == 480 }
        let picker = try zoomPicker()
        let footer = picker.convert(picker.bounds, to: nil)
        XCTAssertTrue(footer.maxY < 50 && footer.maxX <= 480)
        let height = web.bounds.height
        try await click(at: NSPoint(x: 44, y: footer.midY))
        try await waitUntil { web.bounds.height < height - 140 }
        XCTAssertEqual(picker.convert(picker.bounds, to: nil).midY, footer.midY, accuracy: 1)
        try await click(at: NSPoint(x: 44, y: footer.midY))
        try await waitUntil { web.bounds.height == height }
    }

    private func zoomPicker() throws -> NSSegmentedControl {
        try XCTUnwrap(descendants(of: host, matching: NSSegmentedControl.self).first {
            $0.segmentCount == 2 && $0.label(forSegment: 0) == "Fit" && $0.label(forSegment: 1) == "100%"
        }, "The status bar should offer Fit and 100%")
    }

    private func selectZoom(_ segment: Int, in picker: NSSegmentedControl) async throws {
        picker.selectedSegment = segment
        XCTAssertTrue(picker.sendAction(picker.action, to: picker.target))
        await Task.yield()
        host.layoutSubtreeIfNeeded()
    }

    private func showOffscreen() {
        window.setFrameOrigin(NSPoint(x: -3000, y: -3000))
        window.orderBack(nil)
    }

    /// Dispatch only to the fixture window. The user's cursor and keyboard stay put.
    private func clickToolbar(at x: CGFloat) async throws {
        host.layoutSubtreeIfNeeded()
        try await click(at: NSPoint(x: x, y: host.bounds.height - 24))
    }

    private func click(at point: NSPoint) async throws {
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            NSApp.sendEvent(event)
            await Task.yield()
        }
    }

    func testBackForwardAndReloadFollowTheCurrentPageAcrossSizeChanges() async throws {
        let browser = try XCTUnwrap(store.appDesigner.surface as? LocalPreviewWebController)
        try await waitUntil { web.title == "Home" && browser.isPageLoaded }
        XCTAssertFalse(browser.canGoBack)
        XCTAssertFalse(browser.canGoForward)
        _ = try await web.evaluateJavaScript("document.querySelector('a').click()")
        try await waitUntil { web.title == "Details" && browser.isPageLoaded && browser.canGoBack }
        XCTAssertEqual(browser.currentURL?.lastPathComponent, "detail.html")
        store.appDesigner.viewport = .compact390
        try await waitUntil { web.bounds.width == 390 }
        XCTAssertEqual(web.url?.lastPathComponent, "detail.html")
        browser.goBack()
        try await waitUntil { web.title == "Home" && browser.canGoForward && browser.isPageLoaded }
        XCTAssertFalse(browser.canGoBack)
        browser.goForward()
        try await waitUntil { web.title == "Details" && !browser.canGoForward && browser.isPageLoaded }
        _ = try await web.evaluateJavaScript("document.title = 'Edited'")
        try await waitUntil { web.title == "Edited" }
        browser.reload()
        try await waitUntil { web.title == "Details" && browser.isPageLoaded }
        XCTAssertTrue(browser.canGoBack)
        XCTAssertFalse(browser.canGoForward)
        XCTAssertEqual(store.liveRepoURL?.lastPathComponent, "index.html")
    }

    func testSameDocumentHistoryAndNewPreview() async throws {
        let browser = try XCTUnwrap(store.appDesigner.surface as? LocalPreviewWebController)
        try await waitUntil { browser.isPageLoaded }
        _ = try await web.evaluateJavaScript("location.hash = '/pricing'")
        try await waitUntil { browser.currentURL?.fragment == "/pricing" && browser.canGoBack }
        browser.goBack()
        try await waitUntil { browser.currentURL?.fragment == nil && browser.canGoForward }
        store.liveRepoURL = root.appendingPathComponent("detail.html")
        try await waitUntil { browser.currentURL?.lastPathComponent == "detail.html" && browser.isPageLoaded }
        XCTAssertFalse(browser.canGoForward)
        XCTAssertFalse(browser.canGoBack)
    }

    func testAddressKeepsRouteAndPortButOmitsPrivateParameters() throws {
        let url = try XCTUnwrap(URL(string: "http://demo@localhost:5173/app?code=example#/pricing?plan=example"))
        XCTAssertEqual(PreviewAddress(url: url, palette: store.activePalette).address,
                       "http://localhost:5173/app#/pricing")
        let callback = try XCTUnwrap(URL(string: "http://localhost:5173/callback#state=example"))
        XCTAssertEqual(PreviewAddress(url: callback, palette: store.activePalette).address,
                       "http://localhost:5173/callback")
    }

    func testCompactToolbarsLeaveRoomForThePageAndInspector() async throws {
        window.setContentSize(NSSize(width: 480, height: 600))
        try await waitUntil { web.bounds.width == 480 }
        XCTAssertLessThan(host.bounds.height - web.convert(web.bounds, to: nil).maxY, 100)
        store.appDesigner.isInspectorOpen = true
        store.workspaceLayout.appDesignerInspectorWidth = 452
        window.setContentSize(NSSize(width: 1200, height: 600))
        try await waitUntil { web.bounds.width == 1200 - 452 - WorkspaceLayoutState.splitterWidth }
        window.setContentSize(NSSize(width: 820, height: 600))
        try await waitUntil { host.bounds.width == 820 && web.bounds.width == 480 }
        let page = web.convert(web.bounds, to: nil)
        for control in descendants(of: host, matching: NSSegmentedControl.self) {
            let frame = control.convert(control.bounds, to: nil)
            XCTAssertLessThanOrEqual(frame.maxX, host.bounds.width)
            XCTAssertTrue(frame.maxX <= page.maxX || frame.minX >= page.maxX, "A picker crosses the preview edge")
        }
        XCTAssertEqual(store.workspaceLayout.appDesignerInspectorWidth, 452)
        window.setContentSize(NSSize(width: 1200, height: 600))
        try await waitUntil { web.bounds.width == 1200 - 452 - WorkspaceLayoutState.splitterWidth }
    }

    func testStoppingPreviewClearsHistoryAndRemovesTheSizePicker() async throws {
        let browser = try XCTUnwrap(store.appDesigner.surface as? LocalPreviewWebController)
        try await waitUntil { browser.isPageLoaded }
        _ = try await web.evaluateJavaScript("location.hash = '/pricing'")
        try await waitUntil { browser.canGoBack }
        store.liveRepoURL = nil
        store.liveRepoState = .stopped
        try await waitUntil { !browser.isPageLoaded && web.window == nil }
        XCTAssertNil(browser.currentURL)
        XCTAssertFalse(browser.canGoBack)
        XCTAssertFalse(browser.canGoForward)
        XCTAssertFalse(descendants(of: host, matching: NSSegmentedControl.self).contains { $0.segmentCount == 3 })
    }

    private func waitUntil(file: StaticString = #filePath, line: UInt = #line, _ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !ready() {
            guard .now < deadline else { return XCTFail("Timed out waiting for preview", file: file, line: line) }
            try await Task.sleep(for: .milliseconds(10))
            host.layoutSubtreeIfNeeded()
        }
    }

    private func descendants<T: NSView>(of view: NSView, matching type: T.Type) -> [T] {
        view.subviews.flatMap { child -> [T] in
            if let match = child as? T { return [match] }
            return descendants(of: child, matching: type)
        }
    }
}
