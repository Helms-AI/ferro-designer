import XCTest
import AppKit
@testable import FerroDesignerKit

/// A page that is never really opened.
@MainActor
final class FakeStage: PageStaging {
    private(set) var url: URL?
    private(set) var shown: [(url: URL, size: CGSize, reload: Bool)] = []
    private(set) var scripts: [String] = []
    private(set) var points: [(PagePointerAction, CGPoint)] = []
    private(set) var captures = 0
    private(set) var closed = false

    func show(_ url: URL, size: CGSize, reload: Bool) async throws {
        self.url = url
        shown.append((url, size, reload))
    }
    func evaluate(_ body: String) async throws -> String {
        scripts.append(body)
        if body.contains("getBoundingClientRect") && body.contains("x:") { return #"{"x":40,"y":50}"# }
        if body.contains("problems") { return #"{"problems":[{"kind":"gpu","text":"bad shader","count":1}],"fps":60}"# }
        if body.contains("visible:") { return #"{"y":120,"height":4000,"visible":900}"# }
        return "ok"
    }
    func capture(width: Int) async throws -> CGImage {
        captures += 1
        return PageStageTests.image(width: 90, height: 60)
    }
    func point(_ action: PagePointerAction, at point: CGPoint) async throws { points.append((action, point)) }
    func close() { closed = true; url = nil }
}

@MainActor
final class PageStageTests: XCTestCase {
    private var h: ToolHarness!
    private var stage: FakeStage!

    nonisolated static func image(width: Int, height: Int) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    override func setUp() async throws {
        h = try ToolHarness()
        stage = FakeStage()
        h.store.appDesigner.stage = stage
        h.store.liveRepoURL = URL(string: "http://localhost:5173/")
    }

    override func tearDown() async throws { h.cleanUp() }

    func testCaptureReturnsAPictureThatMcpClientsCanSee() async throws {
        let r = await h.call(.appCapture, ["width": 390, "height": 844, "scroll": "50%", "wait": 0])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertEqual(stage.shown.first?.size, CGSize(width: 390, height: 844))
        XCTAssertTrue(stage.scripts.contains { $0.contains("max * 0.5") })
        let pictures = ToolImages.attachments(in: r.body.jsonString)
        XCTAssertEqual(pictures.map(\.mimeType), ["image/jpeg"])
        XCTAssertNotNil(NSImage(data: Data(base64Encoded: pictures[0].base64)!))
    }

    func testAScrollSheetCoversThePageFromTopToEnd() async throws {
        let r = await h.call(.appCapture, ["frames": 5, "wait": 0])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertEqual(stage.captures, 5)
        for part in ["max * 0.0", "max * 0.25", "max * 1.0"] { XCTAssertTrue(stage.scripts.contains { $0.contains(part) }, part) }
        XCTAssertEqual(r.body["frames"]?.arrayValue?.count, 5)
    }

    func testATimeSheetKeepsItsPlace() async throws {
        let r = await h.call(.appCapture, ["frames": 3, "across": "time", "seconds": 0.1, "wait": 0])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertEqual(stage.captures, 3)
        XCTAssertFalse(stage.scripts.contains { $0.contains("scrollTo") })
    }

    func testClickUsesTheMiddleOfTheElement() async throws {
        let r = await h.call(.appInteract, ["action": "click", "selector": "#buy", "wait": 0])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertEqual(stage.points.first?.0, .click)
        XCTAssertEqual(stage.points.first?.1, CGPoint(x: 40, y: 50))
        XCTAssertEqual(stage.shown.count, 1, "the picture after a click must not open the first page again")
    }

    func testTypedTextCannotBreakOutOfTheScript() async throws {
        let text = #"");alert("x"#
        _ = await h.call(.appInteract, ["action": "type", "selector": "input", "text": .string(text), "wait": 0])
        XCTAssertTrue(stage.scripts.contains { $0.contains(#""\");alert(\"x""#) })
    }

    func testDiagnosticsReportPageProblems() async throws {
        let r = await h.call(.appDiagnostics)
        XCTAssertEqual(r.body["problems"]?.arrayValue?.first?["text"], "bad shader")
        XCTAssertEqual(r.body["fps"], 60)
    }

    func testOnlyPagesOnThisMacOpen() async throws {
        for page in ["https://example.com/", "file:///etc/hosts", "//example.com/x"] {
            let r = await h.call(.appCapture, ["page": .string(page)])
            XCTAssertTrue(r.isError, page)
        }
        XCTAssertTrue(stage.shown.isEmpty)
        let path = await h.call(.appCapture, ["page": "/pricing", "wait": 0])
        XCTAssertFalse(path.isError)
        XCTAssertEqual(stage.shown.first?.url.absoluteString, "http://localhost:5173/pricing")
    }

    func testBadInputsAreRefusedBeforeThePageOpens() async throws {
        let calls: [[String: ToolValue]] = [["scroll": "120%"], ["scroll": "left"], ["frames": 13], ["width": 10],
                                            ["scroll": "top", "selector": "h1"], ["scroll": "50%", "frames": 3]]
        for arguments in calls {
            let r = await h.call(.appCapture, arguments)
            XCTAssertTrue(r.isError, "\(arguments)")
        }
        XCTAssertTrue(stage.shown.isEmpty)
    }

    func testStoppingThePreviewClosesThePage() {
        h.store.stopAppPreview()
        XCTAssertTrue(stage.closed)
    }

    func testAResultCannotAttachOtherFiles() throws {
        let outside = h.root.appendingPathComponent("private.jpg")
        try Data("secret".utf8).write(to: outside)
        let sneaky = ToolImages.folder.appendingPathComponent("../private.jpg").path
        for path in [outside.path, sneaky, "/etc/hosts"] {
            let result: ToolValue = ["images": [["path": .string(path)]]]
            XCTAssertTrue(ToolImages.attachments(in: result.jsonString).isEmpty, path)
        }
    }

    func testSheetKeepsFramesLarge() {
        XCTAssertEqual(CaptureSheet.columns(count: 6, frame: CGSize(width: 1440, height: 900)), 2)
        XCTAssertEqual(CaptureSheet.columns(count: 4, frame: CGSize(width: 390, height: 844)), 4)
        let frames = (0..<3).map { CaptureFrame(image: Self.image(width: 100, height: 80), label: "\($0)") }
        XCTAssertGreaterThan(CaptureSheet.compose(frames)!.width, 100)
    }

    /// Opens a real page: scripts run, problems are recorded, a click arrives, and the picture is not blank.
    func testARealPageRunsOffScreen() async throws {
        _ = NSApplication.shared
        let file = h.root.appendingPathComponent("index.html")
        try """
        <!doctype html><body style="margin:0;height:3000px;background:#00ff00"><button id=b style="position:fixed;left:0;top:0;width:200px;height:100px">go</button>
        <script>b.onclick = () => document.title = 'clicked'; b.onmouseenter = () => document.body.dataset.hover = '1'; console.error('broken on purpose');</script>
        """.write(to: file, atomically: true, encoding: .utf8)
        let real = WebPageStage()
        defer { real.close() }
        try await real.show(file, size: CGSize(width: 800, height: 600), reload: true)
        try await real.point(.click, at: CGPoint(x: 50, y: 50))
        try await Task.sleep(nanoseconds: 300_000_000)
        let state = try await real.evaluate("return document.title + '|' + document.body.dataset.hover + '|' + innerWidth")
        XCTAssertEqual(state, "clicked|1|800")
        let report = ToolValue(json: try await real.evaluate(PageStageScripts.diagnostics))
        XCTAssertEqual(report?["problems"]?.arrayValue?.first?["text"], "broken on purpose")
        // The frame rate needs a running app, so it is checked there and not here.
        XCTAssertNotNil(report?["fps"])
        let shot = NSBitmapImageRep(cgImage: try await real.capture(width: 800))
        let color = shot.colorAt(x: shot.pixelsWide / 2, y: shot.pixelsHigh - 20)?.usingColorSpace(.sRGB)
        XCTAssertGreaterThan(color?.greenComponent ?? 0, 0.8)
        XCTAssertLessThan(color?.redComponent ?? 1, 0.5)
    }
}
