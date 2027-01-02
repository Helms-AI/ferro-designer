import WebKit
import XCTest
import AppKit
import Network
@testable import FerroDesignerKit

/// The real stage, which also counts the photographs it takes.
@MainActor
final class CountingStage: PageStaging {
    private let real = WebPageStage()
    private(set) var captures = 0

    var reducesMotion: Bool { get { real.reducesMotion } set { real.reducesMotion = newValue } }
    var url: URL? { real.url }
    var size: CGSize? { real.size }
    func show(_ url: URL, size: CGSize, reload: Bool) async throws { try await real.show(url, size: size, reload: reload) }
    func evaluate(_ body: String) async throws -> String { try await real.evaluate(body) }
    func capture(width: Int) async throws -> CGImage { captures += 1; return try await real.capture(width: width) }
    func point(_ action: PagePointerAction, at point: CGPoint) async throws { try await real.point(action, at: point) }
    func drag(from start: CGPoint, to end: CGPoint) async throws { try await real.drag(from: start, to: end) }
    func close() { real.close() }
}

/// A page that is never really opened.
@MainActor
final class FakeStage: PageStaging {
    private(set) var url: URL?
    private(set) var shown: [(url: URL, size: CGSize, reload: Bool)] = []
    private(set) var scripts: [String] = []
    private(set) var points: [(PagePointerAction, CGPoint)] = []
    /// How many scripts had run when the pointer first moved.
    private(set) var scriptsBeforePointer: Int?
    private(set) var captures = 0
    private(set) var closed = false
    var reducesMotion = false
    /// What the accessibility audit returns.
    var answer = "{}"
    /// Frames the page draws while a capture waits.
    var drawn = 1000

    var size: CGSize? { url == nil ? nil : shown.last?.size }

    func show(_ url: URL, size: CGSize, reload: Bool) async throws {
        self.url = url
        shown.append((url, size, reload))
    }
    /// How many more reads the page loses by loading again.
    var reloads = 0
    func evaluate(_ body: String) async throws -> String {
        scripts.append(body)
        if reloads > 0 { reloads -= 1; throw PageReloadedError() }
        if body.contains("aaa_issues") { return answer }
        if body.contains("getBoundingClientRect") && body.contains("x:") { return #"{"x":40,"y":50}"# }
        if body.contains("problems") { return #"{"problems":[{"kind":"gpu","text":"bad shader","count":1}],"fps":60}"# }
        if body.contains("const needed") { return String(drawn) }
        if body.contains("visible:") { return #"{"y":120,"height":4000,"visible":900}"# }
        return "ok"
    }
    func capture(width: Int) async throws -> CGImage {
        captures += 1
        return PageStageTests.image(width: 90, height: 60)
    }
    func point(_ action: PagePointerAction, at point: CGPoint) async throws {
        scriptsBeforePointer = scriptsBeforePointer ?? scripts.count
        points.append((action, point)) }
    private(set) var drags: [(from: CGPoint, to: CGPoint)] = []
    func drag(from start: CGPoint, to end: CGPoint) async throws { drags.append((start, end)) }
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

    func testSeveralSizesComeBackOnOneSheet() async throws {
        let r = await h.call(.appCapture, ["sizes": .strings(["1440x900", "820x1180", "390x844"]), "selector": "#install", "reload": true, "wait": 0])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertEqual(stage.shown.map(\.size), [CGSize(width: 1440, height: 900), CGSize(width: 820, height: 1180), CGSize(width: 390, height: 844)])
        XCTAssertEqual(stage.shown.map(\.reload), [true, false, false], "the page loads once")
        XCTAssertEqual(stage.captures, 3)
        let labels = r.body["frames"]?.arrayValue?.compactMap(\.textValue) ?? []
        XCTAssertEqual(labels.map { $0.components(separatedBy: "  ").first }, ["1440x900", "820x1180", "390x844"])
        XCTAssertEqual(ToolImages.attachments(in: r.body.jsonString).count, 1)
        for wrong in [["1440"], ["100x900"], ["1440x900", "9000x900"]] {
            let bad = await h.call(.appCapture, ["sizes": .strings(wrong)])
            XCTAssertTrue(bad.isError, wrong.joined())
        }
        let both = await h.call(.appCapture, ["sizes": .strings(["390x844"]), "frames": 4])
        XCTAssertTrue(both.isError)
    }

    func testFramesOfDifferentSizesKeepTheirShapeAndNeverOverlap() throws {
        let sizes = [CGSize(width: 900, height: 562), CGSize(width: 900, height: 506), CGSize(width: 389, height: 560)]
        let places = CaptureSheet.places(for: sizes)
        XCTAssertEqual(places.map(\.size), sizes)
        for (i, a) in places.enumerated() { for b in places[(i + 1)...] { XCTAssertFalse(a.intersects(b)) } }
    }

    func testACaptureOfASlowPageSaysThatItMayBeBehind() async throws {
        let fine = await h.call(.appCapture, ["frames": 2, "wait": 0.5])
        XCTAssertNil(fine.body["warning"]?.textValue)
        stage.drawn = 3
        let slow = await h.call(.appCapture, ["frames": 2, "wait": 0.5])
        XCTAssertTrue(slow.body["warning"]?.textValue?.contains("2 of 2") ?? false, slow.body.jsonString)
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

    func testDragGoesFromOneElementToAPoint() async throws {
        let r = await h.call(.appInteract, ["action": "drag", "selector": "#card", "to_x": 300, "to_y": 80, "wait": 0])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertEqual(stage.drags.first?.from, CGPoint(x: 40, y: 50))
        XCTAssertEqual(stage.drags.first?.to, CGPoint(x: 300, y: 80))
        let lost = await h.call(.appInteract, ["action": "drag", "selector": "#card", "wait": 0])
        XCTAssertTrue(lost.isError)
        XCTAssertTrue(lost.body.jsonString.contains("to_selector"), lost.body.jsonString)
        let outside = await h.call(.appInteract, ["action": "drag", "selector": "#card", "to_x": 9000, "to_y": 80, "wait": 0])
        XCTAssertTrue(outside.isError)
        XCTAssertEqual(stage.drags.count, 1)
    }

    /// A page that follows the pointer must see it move between the press and the release.
    func testARealPageFeelsTheDrag() async throws {
        _ = NSApplication.shared
        let html = """
        <!doctype html><html lang="en"><head><title>Drag</title></head><body style="margin:0"><div id="card" style="width:80px;height:80px"></div>
        <div id="slot" style="position:absolute;left:400px;top:300px;width:100px;height:100px"></div><script>
        const seen = { moves: 0, down: '', up: '' }; window.seen = seen; let held = false;
        addEventListener('pointerdown', e => { held = true; seen.down = e.clientX + ',' + e.clientY });
        addEventListener('pointermove', e => { if (held) { seen.moves++; seen.buttons = e.buttons } });
        addEventListener('pointerup', e => { held = false; seen.up = e.clientX + ',' + e.clientY });</script></body></html>
        """
        let server = try CachingPictureServer(html: html)
        defer { server.stop() }
        let page = try await server.start()
        let real = WebPageStage()
        defer { real.close() }
        h.store.appDesigner.stage = real
        h.store.liveRepoURL = page
        let r = await h.call(.appInteract, ["action": "drag", "selector": "#card", "to_selector": "#slot", "width": 800, "height": 600, "wait": 0.1])
        XCTAssertFalse(r.isError, r.body.jsonString)
        let raw = try await real.evaluate("return JSON.stringify(window.seen)")
        let seen = try XCTUnwrap(ToolValue(json: raw))
        XCTAssertEqual(seen["down"], "40,40")
        XCTAssertEqual(seen["up"], "450,350")
        XCTAssertGreaterThan(Int(seen["moves"]?.textValue ?? "") ?? 0, 3, seen.jsonString)
    }

    func testACaptureWaitsEvenWhenItDoesNotScroll() async throws {
        _ = NSApplication.shared
        let server = try CachingPictureServer(html: "<!doctype html><html lang=en><title>Wait</title><body>Wait</body></html>")
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let real = WebPageStage()
        defer { real.close() }
        h.store.appDesigner.stage = real
        _ = await h.call(.appCapture, ["width": 800, "height": 600, "reload": true, "wait": 0])
        let start = Date()
        let r = await h.call(.appCapture, ["width": 500, "height": 600, "wait": 1])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 1)
    }

    func testThePointerWaitsForTheNewSize() async throws {
        _ = await h.call(.appCapture, ["width": 390, "height": 844, "wait": 0])
        let r = await h.call(.appInteract, ["action": "hover", "x": 300, "y": 200, "width": 1440, "height": 900, "wait": 0])
        XCTAssertFalse(r.isError, r.body.jsonString)
        let wait = try XCTUnwrap(stage.scripts.firstIndex { $0.contains("innerWidth") && $0.contains("1440") && $0.contains("900") })
        XCTAssertLessThan(wait, try XCTUnwrap(stage.scriptsBeforePointer))
    }

    /// A page measures its parts when the pointer moves, so it must have its new size by then.
    /// The page doesn't scroll, because a classic scroll bar would take some of its width.
    func testThePointerMovesOnlyAfterThePageHasItsNewSize() async throws {
        _ = NSApplication.shared
        let server = try CachingPictureServer(html: """
        <!doctype html><html lang="en"><head><title>Size</title><style>body{margin:0}</style></head><body><main>Size</main><script>
        window.seen = []; addEventListener('pointermove', () => seen.push(innerWidth + ' ' + document.querySelector('main').getBoundingClientRect().width));</script></body></html>
        """)
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let real = WebPageStage()
        defer { real.close() }
        h.store.appDesigner.stage = real
        for width in [1440] {
            _ = await h.call(.appCapture, ["width": 390, "height": 844, "reload": true, "wait": 0])
            let r = await h.call(.appInteract, ["action": "hover", "x": 300, "y": 200, "width": .int(width), "height": 900, "wait": 0.2])
            XCTAssertFalse(r.isError, r.body.jsonString)
            let first = try await real.evaluate("return seen[0] || 'nothing'")
            XCTAssertEqual(first, "\(width) \(width)")
        }
    }

    /// Frames after a click show its animation, so the first one can't come late.
    func testFramesAfterAClickStartAtOnce() async throws {
        _ = NSApplication.shared
        let server = try CachingPictureServer(html: "<!doctype html><html lang=en><title>Click</title><body><button>Go</button></body></html>")
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let real = WebPageStage()
        defer { real.close() }
        h.store.appDesigner.stage = real
        _ = await h.call(.appCapture, ["width": 800, "height": 600, "reload": true, "wait": 0])
        let start = Date()
        let r = await h.call(.appInteract, ["action": "click", "selector": "button", "width": 800, "height": 600, "frames": 2, "seconds": 0.1, "wait": 3])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.55)
    }

    private func hoverPage(_ css: String, _ body: String) -> String {
        "<!doctype html><html lang=en><head><title>Hover</title><style>body{background:#0b0d12;color:#f1f5f9;font:18px sans-serif}button,label span{display:inline-block;padding:20px;border:0;background:#0b0d12;color:#f1f5f9}\(css)</style></head><body><main><h1>Hover</h1>\(body)</main></body></html>"
    }

    func testAuditFindsALabelThatFadesUnderThePointer() async throws {
        let chosen = "[aria-pressed=true]{background:#f1f5f9;color:#0f172a}", buttons = "<button aria-pressed=true>Chosen</button><button aria-pressed=false>Other</button>"
        let bad = try await audit(hoverPage(chosen + "button:hover{background:#1c212e}", buttons))
        let found = bad["aa_issues"]?.arrayValue?.filter { $0["rule"] == "text contrast under the pointer" } ?? []
        XCTAssertEqual(found.map { $0["text"]?.textValue }, ["Chosen"], bad.jsonString)
        let good = try await audit(hoverPage(chosen + "button:not([aria-pressed=true]):hover{background:#1c212e}", buttons))
        XCTAssertFalse(rules(good, "aa_issues").contains("text contrast under the pointer"), good.jsonString)
    }

    /// A section may paint its color with a layer from ::before, so that a canvas can sit between the two.
    func testAuditReadsTheColorOfALayerDrawnBeforeTheContent() async throws {
        func page(_ ink: String, _ extra: String = "") -> String {
            hoverPage("section{position:relative;padding:40px}section::before{content:'';position:absolute;inset:0;background:#f1f5f9}p{position:relative;color:\(ink)}\(extra)", "<section><p>On a layer</p></section>")
        }
        let good = try await audit(page("#0f172a"))
        XCTAssertFalse(rules(good, "aa_issues").contains("text contrast"), good.jsonString)
        let bad = try await audit(page("#cbd5e1"))
        let found = bad["aa_issues"]?.arrayValue?.filter { $0["rule"] == "text contrast" } ?? []
        XCTAssertEqual(found.map { $0["text"]?.textValue }, ["On a layer"], bad.jsonString)
        // A small mark before the words is not their background.
        let mark = try await audit(page("#f1f5f9", "section::before{inset:0 auto auto 0;width:8px;height:8px}"))
        XCTAssertFalse(rules(mark, "aa_issues").contains("text contrast"), mark.jsonString)
    }

    /// Nobody can read or press what lies behind an open modal dialog, so only the dialog counts.
    func testAuditLooksOnlyAtAnOpenModalDialog() async throws {
        let page = { (ink: String, open: String) in
            "<!doctype html><html lang=en><head><title>Dialog</title><style>body{background:#0b0d12;color:#f1f5f9;font:18px sans-serif}.low{color:#333}dialog{background:#fff;color:\(ink)}</style></head><body><main><h1>Behind</h1><p class=low>Hard to read</p></main><dialog id=d><p>In the dialog</p></dialog><script>\(open)</script></body></html>"
        }
        let good = try await audit(page("#000", "d.showModal()"))
        XCTAssertEqual(good["aaa"], true, good.jsonString)
        let bad = try await audit(page("#ccc", "d.showModal()"))
        XCTAssertEqual(bad["aa_issues"]?.arrayValue?.compactMap { $0["text"]?.textValue }, ["In the dialog"], bad.jsonString)
        let closed = try await audit(page("#000", ""))
        XCTAssertEqual(closed["aa_issues"]?.arrayValue?.compactMap { $0["text"]?.textValue }, ["Hard to read"], closed.jsonString)
        let plain = try await audit(page("#000", "d.show()"))
        XCTAssertEqual(plain["aa"], false, "a dialog that isn't modal leaves the page in use")
    }

    func testAuditFollowsHoverToTheLabelBesideARadio() async throws {
        let r = try await audit(hoverPage("label{position:relative}input{position:absolute;inset:0;opacity:0}:checked+span{background:#f1f5f9;color:#0f172a}@media (min-width:1px){input:hover + span{background:#131720}}",
                                          "<label><input type=radio name=a checked><span>Ferro</span></label><label><input type=radio name=a><span>Paper</span></label>"))
        let found = r["aa_issues"]?.arrayValue?.filter { $0["rule"] == "text contrast under the pointer" } ?? []
        XCTAssertEqual(found.map { $0["text"]?.textValue }, ["Ferro"], r.jsonString)
    }

    /// A development server reloads the page when a file changes, and that can happen during a capture.
    func testACaptureSurvivesAPageThatReloadsItself() async throws {
        _ = NSApplication.shared
        let html = """
        <!doctype html><html lang="en"><head><title>Reload</title></head><body><h1>Hello</h1><script>
        if (!sessionStorage.again) { sessionStorage.again = '1'; setTimeout(() => location.reload(), 700); }</script></body></html>
        """
        let server = try CachingPictureServer(html: html)
        defer { server.stop() }
        let page = try await server.start()
        let real = WebPageStage()
        defer { real.close() }
        h.store.appDesigner.stage = real
        h.store.liveRepoURL = page
        let start = Date()
        let r = await h.call(.appCapture, ["width": 800, "height": 600, "reload": true, "wait": 1.5])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertLessThan(Date().timeIntervalSince(start), 15, "a covered page may wait five seconds for its frames")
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

    func testWithoutAPageTheToolsStayOnTheOpenPage() async throws {
        _ = await h.call(.appCapture, ["page": "/docs/install/", "wait": 0])
        _ = await h.call(.appCapture, ["width": 390, "motion": "reduced", "wait": 0])
        _ = await h.call(.appInteract, ["action": "press", "key": "Tab", "wait": 0])
        XCTAssertEqual(stage.shown.map(\.url.path), Array(repeating: URL(string: "/docs/install/")!.path, count: 3))
        _ = await h.call(.appCapture, ["page": "/", "wait": 0])
        XCTAssertEqual(stage.shown.last?.url.path, "/", "a path still wins")
        h.store.liveRepoURL = URL(string: "http://localhost:4000/")
        _ = await h.call(.appCapture, ["wait": 0])
        XCTAssertEqual(stage.shown.last?.url.absoluteString, "http://localhost:4000/", "another site starts at its own front page")
    }

    func testAPageThatReloadsIsReadAgain() async throws {
        for tool in [StudioCapabilityID.appDiagnostics, .appAccessibility] {
            stage.reloads = 1
            let r = await h.call(tool, [:])
            XCTAssertFalse(r.isError, r.body.jsonString)
        }
        stage.reloads = 9
        let r = await h.call(.appDiagnostics, [:])
        XCTAssertTrue(r.isError, "a page that never stops loading is still an error")
    }

    /// A browser ignores the default action of a key that a script sends, so the tool has to do it.
    func testKeysWorkTheControlsOfARealPage() async throws {
        _ = NSApplication.shared
        let server = try CachingPictureServer(html: """
        <!doctype html><html lang="en"><head><title>Keys</title></head><body><input id="pull" type="range" min="0" max="100" value="38">
        <input type="range" id="held" min="0" max="100" value="38"><input type="radio" name="a" id="one" checked><input type="radio" name="a" id="two" disabled>
        <input type="radio" name="a" id="three"><input type="checkbox" id="tick"><button id="go">Go</button><script>
        window.seen = { input: 0, change: 0, go: 0 };
        pull.addEventListener('input', () => seen.input++); document.body.addEventListener('change', () => seen.change++);
        go.addEventListener('click', () => seen.go++); held.addEventListener('keydown', e => e.preventDefault());</script></body></html>
        """)
        defer { server.stop() }
        let page = try await server.start()
        let real = WebPageStage()
        defer { real.close() }
        h.store.appDesigner.stage = real
        h.store.liveRepoURL = page
        func press(_ selector: String, _ key: String) async -> Bool {
            await h.call(.appInteract, ["action": "press", "selector": .string(selector), "key": .string(key), "wait": 0]).isError
        }
        func read(_ script: String) async throws -> String { try await real.evaluate("return String(\(script))") }
        _ = await press("#pull", "ArrowRight")
        let stepped = try await read("pull.value + ' ' + seen.input + ' ' + seen.change")
        XCTAssertEqual(stepped, "39 1 1")
        _ = await press("#pull", "End")
        let end = try await read("pull.value")
        XCTAssertEqual(end, "100")
        _ = await press("#held", "End")
        let held = try await read("held.value")
        XCTAssertEqual(held, "38", "the page took the key for itself")
        _ = await press("#one", "ArrowDown")
        let chosen = try await read("three.checked && document.activeElement === three")
        XCTAssertEqual(chosen, "true", "a disabled choice is passed over")
        _ = await press("#tick", "Space")
        _ = await press("#go", "Enter")
        let used = try await read("tick.checked + ' ' + seen.go")
        XCTAssertEqual(used, "true 1")
        let lost = await press("#nothing", "Enter")
        XCTAssertTrue(lost, "a selector that finds nothing must not press the key somewhere else")
    }

    func testStartingAnotherSiteClosesThePage() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("site-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        h.store.projects[0].repos = [LinkedRepo(fullName: "acme/web", platformTarget: "web-react", syncPath: "tokens.css", localPath: folder.path)]
        h.store.startLiveRepoPreview(fullName: "acme/web")
        defer { h.store.stopAppPreview() }
        XCTAssertTrue(stage.closed, "both sites can use the same port, so the old page must go")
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

    /// Browsers keep pictures for a while. A reload must still show the file as it is now.
    func testAReloadShowsChangedPictures() async throws {
        _ = NSApplication.shared
        let server = try CachingPictureServer()
        defer { server.stop() }
        let page = try await server.start()
        let real = WebPageStage()
        defer { real.close() }
        let width = "return String(document.images[0].naturalWidth)"
        try await real.show(page, size: CGSize(width: 400, height: 300), reload: true)
        let before = try await real.evaluate(width)
        XCTAssertEqual(before, "10")
        server.pictureWidth = 20
        try await real.show(page, size: CGSize(width: 400, height: 300), reload: true)
        let after = try await real.evaluate(width)
        XCTAssertEqual(after, "20")
    }

    /// Words in a pinned scene fade with the scroll position, so scrolling to measure them would change them.
    func testWordsInViewAreMeasuredWhereTheyAre() async throws {
        _ = NSApplication.shared
        let server = try CachingPictureServer(html: """
        <!doctype html><html lang="en"><head><title>Pinned</title></head><body style="margin:0;background:#fff"><main style="height:3000px">
        <div style="position:sticky;top:0;height:600px;background-image:linear-gradient(#000,#000)"><h1 id="words" style="margin:0;padding-top:20px;color:#fff">Readable here</h1></div></main><script>
        const fade = () => { words.style.opacity = Math.abs(scrollY - 1000) < 30 ? 1 : 0.1 }; addEventListener('scroll', fade); fade();</script></body></html>
        """)
        defer { server.stop() }
        let page = try await server.start()
        let real = WebPageStage()
        defer { real.close() }
        h.store.appDesigner.stage = real
        h.store.liveRepoURL = page
        _ = await h.call(.appCapture, ["width": 800, "height": 600, "scroll": "1000", "wait": 0.1])
        let r = await h.call(.appAccessibility, ["width": 800, "height": 600])
        XCTAssertEqual(r.body["measured_over_pictures"]?.arrayValue?.first?["found"], "21.00:1", r.body.jsonString)
        let place = try await real.evaluate("return String(Math.round(scrollY))")
        XCTAssertEqual(place, "1000", "an audit leaves the page where it was")
    }

    /// An audit after a phone-sized look must not quietly measure the desktop page.
    func testALookWithoutASizeKeepsTheSizeOfThePageAndSaysIt() async throws {
        _ = await h.call(.appCapture, ["width": 390, "height": 844, "wait": 0])
        let audit = await h.call(.appAccessibility)
        let report = await h.call(.appDiagnostics)
        XCTAssertEqual(stage.shown.map(\.size), Array(repeating: CGSize(width: 390, height: 844), count: 3))
        let phone: ToolValue = ["width": 390, "height": 844]
        XCTAssertEqual(audit.body["viewport"], phone, audit.body.jsonString)
        XCTAssertEqual(report.body["viewport"], phone, report.body.jsonString)

        _ = await h.call(.appAccessibility, ["width": 1920])
        XCTAssertEqual(stage.shown.last?.size, CGSize(width: 1920, height: 900), "a new width does not keep the old height")
        stage.close()
        _ = await h.call(.appDiagnostics)
        XCTAssertEqual(stage.shown.last?.size, CGSize(width: 1440, height: 900))
    }

    /// Links that look alike share one line in the report. The line names the worst of them, not the first.
    /// Each line is measured by itself, so many good labels can't outvote one that nobody can read.
    func testOneBadLineAmongManyIsFound() throws {
        let side = 400
        let context = try XCTUnwrap(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 20, height: 10))
        let boxes = [TextGround.Box(x: 0, y: 0, width: 400, height: 300), TextGround.Box(x: 0, y: 390, width: 20, height: 10)]
        let found = try XCTUnwrap(TextGround.lowestContrast(ink: [1, 1, 1, 1], on: try XCTUnwrap(context.makeImage()), boxes: boxes, pageWidth: side))
        XCTAssertEqual(found.ratio, 1, accuracy: 0.01)
        XCTAssertEqual(found.box, 1)
    }

    func testAlikeWordsOverAPictureAreAllMeasured() async throws {
        _ = NSApplication.shared
        let server = try CachingPictureServer(html: """
        <!doctype html><html lang="en"><head><title>Bar</title></head><body style="margin:0;background:#000">
        <nav style="background-image:linear-gradient(90deg,#000 50%,#eee 50%);display:flex;color:#fff;font-size:20px">
        <span style="width:400px">On black</span><span style="width:400px">On white</span></nav></body></html>
        """)
        defer { server.stop() }
        let real = WebPageStage()
        defer { real.close() }
        h.store.appDesigner.stage = real
        h.store.liveRepoURL = try await server.start()
        let r = await h.call(.appAccessibility, ["width": 800, "height": 600, "reload": true])
        XCTAssertEqual(r.body["measured_over_pictures"]?.arrayValue?.first?["found"], "1.16:1", r.body.jsonString)
        let line = r.body["aa_issues"]?.arrayValue?.first { $0["rule"] == "text contrast over a picture" }
        XCTAssertEqual(line?["text"], "On white", "the line names the words that are hardest to read")
        XCTAssertEqual(r.body["aa"], false)
    }

    /// A pressed button can turn its words white. They are measured in white, not in the color of their neighbour.
    func testAlikeWordsOverAPictureKeepTheirOwnColor() async throws {
        _ = NSApplication.shared
        func audit(pressed: String) async throws -> ToolValue {
            let server = try CachingPictureServer(html: """
            <!doctype html><html lang="en"><head><title>Keys</title></head><body style="margin:0">
            <main style="background-image:linear-gradient(90deg,#fff 50%,#000 50%);display:flex;font-size:20px">
            <span style="width:400px;color:#000">Up</span><span style="width:400px;color:\(pressed)">Pressed</span></main></body></html>
            """)
            defer { server.stop() }
            let real = WebPageStage()
            defer { real.close() }
            h.store.appDesigner.stage = real
            h.store.liveRepoURL = try await server.start()
            return await h.call(.appAccessibility, ["width": 800, "height": 600, "reload": true]).body
        }
        let clear = try await audit(pressed: "#fff")
        XCTAssertEqual(clear["measured_over_pictures"]?.arrayValue?.map { $0["found"] }, ["21.00:1"], clear.jsonString)
        let dark = try await audit(pressed: "#333")
        XCTAssertEqual(dark["measured_over_pictures"]?.arrayValue?.map { $0["found"] }, ["1.66:1"], dark.jsonString)
    }

    /// A page with a choice of themes is a different page in each one.
    func testDiagnosticsNameStretchedPictures() async throws {
        _ = NSApplication.shared
        // A bitmap of 200 by 100 pixels. WebKit versions differ on the natural size of a drawing without a viewBox.
        let picture = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAMgAAABkAQAAAADr/UKmAAAAGUlEQVR42u3BgQAAAADDoPlTH+AKVQEAwBsKKAAB54Y7KQAAAABJRU5ErkJggg=="
        let server = try CachingPictureServer(html: """
        <!doctype html><html lang="en"><head><title>Pictures</title></head><body>
        <img id="tall" alt="" src="\(picture)" style="width:200px;height:300px">
        <img id="right" alt="" src="\(picture)" style="width:300px;height:150px">
        <img id="cropped" alt="" src="\(picture)" style="width:200px;height:300px;object-fit:cover">
        <img id="hidden" alt="" src="\(picture)" style="display:none"></body></html>
        """)
        defer { server.stop() }
        let real = WebPageStage()
        defer { real.close() }
        h.store.appDesigner.stage = real
        h.store.liveRepoURL = try await server.start()
        _ = await h.call(.appCapture, ["width": 800, "height": 900, "wait": 0.3])
        let r = await h.call(.appDiagnostics)
        XCTAssertFalse(r.isError, r.body.jsonString)
        let found = r.body["stretched_images"]?.arrayValue ?? []
        XCTAssertEqual(found.compactMap { $0["where"]?.textValue }, ["img#tall"], r.body.jsonString)
        XCTAssertEqual(found.first?["drawn"]?.textValue, "200 x 300")
        XCTAssertEqual(found.first?["own_size"]?.textValue, "200 x 100")
    }

    /// A field that the bottom of the first screen cuts in two looks broken before anyone scrolls.
    func testDiagnosticsNameControlsThatTheFirstScreenCuts() async throws {
        _ = NSApplication.shared
        let server = try CachingPictureServer(html: """
        <!doctype html><html lang="en"><head><title>First screen</title><style>body { margin:0 } main { position:relative; height:2000px }
        main > * { position:absolute; margin:0; box-sizing:border-box } .bar { position:fixed; top:0 }</style></head><body><button class="bar">Menu</button><main><h1 style="top:40px">Title</h1>
        <button id="whole" style="top:200px;height:44px">Push</button><textarea id="file" aria-label="Your file" style="top:500px;height:200px"></textarea>
        <button id="split" style="top:580px;left:300px;height:44px">Try it</button><button id="below" style="top:900px">Later</button></main></body></html>
        """)
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let real = WebPageStage()
        defer { real.close() }
        h.store.appDesigner.stage = real
        _ = await h.call(.appCapture, ["width": 800, "height": 600, "scroll": "300", "wait": 0.1])
        let r = await h.call(.appDiagnostics, ["width": 800, "height": 600])
        let found = r.body["cut_by_first_screen"]?.arrayValue ?? []
        XCTAssertEqual(found.compactMap { $0["where"]?.textValue }, ["textarea#file", "button#split"], r.body.jsonString)
        XCTAssertEqual(found.first?["hidden_pixels"], 100)
        XCTAssertEqual(found.last?["text"], "Try it")
    }

    /// `overflow: clip` hides the scroll bar that used to give a page that is too wide away.
    func testDiagnosticsFindsWordsThatAreCutOff() async throws {
        _ = NSApplication.shared
        let server = try CachingPictureServer(html: """
        <!doctype html><html lang="en"><head><title>Cut off</title><style>
        html, body { overflow-x:clip } body { margin:0; font:20px sans-serif } p { margin:0; white-space:nowrap }
        .box { width:100px; overflow:hidden } .scroll { width:200px; overflow-x:auto } .dots { width:100px; overflow:hidden; text-overflow:ellipsis }
        .skip { position:absolute; left:-900px } .track { width:200px; overflow:hidden } .track p { margin-left:300px }
        .sr { position:absolute; width:1px; height:1px; overflow:hidden }</style></head><body><main><h1>Short</h1>
        <p id="page" style="width:900px">These words run on past the right edge of a narrow page and nobody can reach them</p>
        <p id="box" class="box">A box that is too small for its words</p>
        <p class="scroll">These can be scrolled into view by anyone who wants to read them</p>
        <p class="dots">This one ends in three dots on purpose</p>
        <div class="track"><p>The next slide waits outside</p></div>
        <a class="skip" href="#x">Skip to content</a><span class="sr">For screen readers only</span><p>Fits</p></main></body></html>
        """)
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let real = WebPageStage()
        defer { real.close() }
        h.store.appDesigner.stage = real
        let r = await h.call(.appDiagnostics, ["width": 400, "height": 700])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertEqual(r.body["overflows_sideways"], false)
        let found = r.body["cut_off_words"]?.arrayValue ?? []
        XCTAssertEqual(found.compactMap { $0["where"]?.textValue }, ["p#page", "p#box"], r.body.jsonString)
        XCTAssertEqual(found.first?["text"]?.textValue, "These words run on past the right edge of a narrow page and n")
    }

    func testTheAuditChecksEachChoice() async throws {
        _ = NSApplication.shared
        let server = try CachingPictureServer(html: """
        <!doctype html><html lang="en"><head><title>Themes</title><style>
        body { margin:0; background:#fff; color:#111 } label { display:inline-block; width:90px; height:48px } input { width:44px; height:44px }
        body:has([value=faint]:checked) p { color:#aaa }</style></head><body><main><h1>Themes</h1><p>Words to read</p>
        <label><input type="radio" name="t" value="plain" checked>Plain</label><label><input type="radio" name="t" value="faint">Faint</label></main></body></html>
        """)
        defer { server.stop() }
        let page = try await server.start()
        let real = WebPageStage()
        defer { real.close() }
        h.store.appDesigner.stage = real
        h.store.liveRepoURL = page
        let r = await h.call(.appAccessibility, ["width": 800, "height": 600, "each": "[name=t]", "wait": 0.1])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertEqual(r.body["aa"], false, r.body.jsonString)
        let states = r.body["states"]?.arrayValue ?? []
        XCTAssertEqual(states.compactMap { $0["state"]?.textValue }, ["Plain", "Faint"])
        XCTAssertEqual(states.map { $0["aa"] }, [true, false])
        XCTAssertEqual(rules(states.last ?? .null, "aa_issues"), ["text contrast"])
        let chosen = try await real.evaluate("return document.querySelector('[name=t]:checked').value")
        XCTAssertEqual(chosen, "plain", "the audit puts the first choice back")
        let none = await h.call(.appAccessibility, ["width": 800, "height": 600, "each": ".missing"])
        XCTAssertTrue(none.isError)
    }

    private func audit(_ html: String) async throws -> ToolValue {
        _ = NSApplication.shared
        let file = h.root.appendingPathComponent("audit-\(UUID().uuidString).html")
        try html.write(to: file, atomically: true, encoding: .utf8)
        let real = WebPageStage()
        defer { real.close() }
        try await real.show(file, size: CGSize(width: 800, height: 600), reload: true)
        let raw = try await real.evaluate(PageStageScripts.accessibility)
        return try XCTUnwrap(ToolValue(json: raw))
    }

    private func rules(_ report: ToolValue, _ list: String) -> Set<String> {
        Set((report[list]?.arrayValue ?? []).compactMap { $0["rule"]?.textValue })
    }

    func testTheAuditPassesAPageThatMeetsAAA() async throws {
        let report = try await audit("""
        <!doctype html><html lang="en"><head><title>Good</title></head><body style="margin:0;background:#fff;color:#111"><main><h1>Hello</h1>
        <p>Plain text with <a href="#x" style="color:#111">a link</a> in it.</p><button style="width:120px;height:48px;color:#111;background:#eee">Go</button></main></body></html>
        """)
        XCTAssertEqual(report["aa"], true, report.jsonString)
        XCTAssertEqual(report["aaa"], true, report.jsonString)
    }

    func testTheAuditFindsWhatFails() async throws {
        let report = try await audit("""
        <!doctype html><html><head><title>Bad</title></head><body style="margin:0;background:#fff">
        <h1>One</h1><h3>Skipped</h3><p id="same" style="color:#aaa">Too faint</p><p id="same" style="color:#666">Only AA</p>
        <button style="width:60px;height:30px"></button><img src="data:," width="50" height="50">
        <input style="border:1px solid #eee;background:#fff" aria-label="Name"></body></html>
        """)
        XCTAssertEqual(report["aa"], false)
        XCTAssertEqual(report["aaa"], false)
        let needed: Set<String> = ["text contrast", "control without a name", "field edge contrast", "page language", "main area", "picture without alt", "skipped heading level", "id used twice"]
        XCTAssertTrue(rules(report, "aa_issues").isSuperset(of: needed), report.jsonString)
        XCTAssertTrue(rules(report, "aaa_issues").isSuperset(of: ["text contrast", "small target"]), report.jsonString)
    }

    /// WCAG 2.2.2: motion that starts by itself and lasts over five seconds needs a way to stop it.
    func testLastingMotionNeedsAPauseButton() async throws {
        func page(_ style: String, _ body: String) -> String {
            """
            <!doctype html><html lang="en"><head><title>Motion</title><style>@keyframes slide { to { transform: translateX(40px) } } .box { width: 50px; height: 50px; background: #123; \(style) }</style></head>
            <body style="margin:0;background:#fff;color:#111"><main><h1>Hello</h1><div class="box"></div>\(body)</main></body></html>
            """
        }
        let pause = #"<button style="width:120px;height:48px;color:#111;background:#eee">Pause motion</button>"#
        let endless = try await audit(page("animation: slide 2s infinite", ""))
        XCTAssertTrue(rules(endless, "aa_issues").contains("motion without a pause"), endless.jsonString)
        let long = try await audit(page("animation: slide 2s 4", ""))
        XCTAssertTrue(rules(long, "aa_issues").contains("motion without a pause"), long.jsonString)
        let short = try await audit(page("animation: slide 2s 2", ""))
        XCTAssertFalse(rules(short, "aa_issues").contains("motion without a pause"), short.jsonString)
        let stoppable = try await audit(page("animation: slide 2s infinite", pause))
        XCTAssertFalse(rules(stoppable, "aa_issues").contains("motion without a pause"), stoppable.jsonString)
    }

    func testAMovingCanvasIsReported() async throws {
        func page(_ script: String) -> String {
            """
            <!doctype html><html lang="en"><head><title>Canvas</title></head><body style="margin:0;background:#fff;color:#111"><main><h1>Hello</h1>
            <canvas aria-hidden="true" width="100" height="100"></canvas></main>
            <script>const pen = document.querySelector('canvas').getContext('2d'); let n = 0; \(script)</script></body></html>
            """
        }
        let moving = try await audit(page("setInterval(() => { pen.fillStyle = n++ % 2 ? '#000' : '#f00'; pen.fillRect(0, 0, 100, 100) }, 130)"))
        XCTAssertTrue(rules(moving, "check_by_eye").contains("moving picture"), moving.jsonString)
        let flashing = try await audit(page("const paint = c => { pen.fillStyle = c; pen.fillRect(0, 0, 100, 100) }; paint('#000'); setInterval(() => { paint('#f00'); setTimeout(() => paint('#000'), 50) }, 400)"))
        XCTAssertTrue(rules(flashing, "check_by_eye").contains("moving picture"), "a short flash moves too: " + flashing.jsonString)
        let still = try await audit(page("pen.fillRect(0, 0, 100, 100)"))
        XCTAssertFalse(rules(still, "check_by_eye").contains("moving picture"), still.jsonString)
    }

    /// A WebGPU canvas that rests can read back an earlier frame, or an empty one, while the screen shows the last.
    func testAWebGPUPictureAtRestIsNotMovement() async throws {
        let report = try await audit("""
        <!doctype html><html lang="en"><head><title>GPU</title></head><body style="margin:0;background:#fff;color:#111"><main><h1>Hello</h1>
        <canvas aria-hidden="true" width="100" height="100"></canvas></main><script type="module">
        const adapter = await navigator.gpu?.requestAdapter(), device = await adapter?.requestDevice();
        if (device) {
          const context = document.querySelector('canvas').getContext('webgpu');
          context.configure({ device, format: navigator.gpu.getPreferredCanvasFormat(), alphaMode: 'opaque' });
          for (const clearValue of [[1, 0, 0, 1], [0, 1, 0, 1], [0, 0, 1, 1]]) {
            await new Promise(requestAnimationFrame);
            const encoder = device.createCommandEncoder();
            encoder.beginRenderPass({ colorAttachments: [{ view: context.getCurrentTexture().createView(), clearValue, loadOp: 'clear', storeOp: 'store' }] }).end();
            device.queue.submit([encoder.finish()]);
          }
        }</script></body></html>
        """)
        XCTAssertNotNil(report["aa"], report.jsonString)
        XCTAssertFalse(rules(report, "check_by_eye").contains("moving picture"), report.jsonString)
    }

    /// WCAG 2.2.2 is about movement that lasts over five seconds.
    func testAPictureThatComesToRestNeedsNoPauseButton() async throws {
        let report = try await audit("""
        <!doctype html><html lang="en"><head><title>Rest</title></head><body style="margin:0;background:#fff;color:#111"><main><h1>Hello</h1>
        <canvas aria-hidden="true" width="100" height="100"></canvas></main>
        <script>const pen = document.querySelector('canvas').getContext('2d'); let n = 0;
        const timer = setInterval(() => { pen.fillStyle = n++ % 2 ? '#000' : '#f00'; pen.fillRect(0, 0, 100, 100); if (performance.now() > 2000) clearInterval(timer) }, 130)</script></body></html>
        """)
        XCTAssertNotNil(report["aa"], report.jsonString)
        XCTAssertFalse(rules(report, "check_by_eye").contains("moving picture"), report.jsonString)
    }

    /// Words that have slid under a fixed bar are not read there, so the bar is not their background.
    func testWordsUnderAFixedBarAreMeasuredInTheOpen() async throws {
        _ = NSApplication.shared
        let server = try CachingPictureServer(html: """
        <!doctype html><html lang="en"><head><title>Bar</title></head><body style="margin:0;background:#fff">
        <header style="position:sticky;top:0;height:60px;background:#111;z-index:2"></header>
        <main style="height:3000px;background-image:linear-gradient(#fff,#fff)"><div style="height:400px"></div><h1 style="margin:0;font-size:20px;line-height:24px;color:#111">Dark on light</h1></main></body></html>
        """)
        defer { server.stop() }
        let page = try await server.start()
        let real = WebPageStage()
        defer { real.close() }
        h.store.appDesigner.stage = real
        h.store.liveRepoURL = page
        _ = await h.call(.appCapture, ["width": 800, "height": 600, "scroll": "430", "wait": 0.1])
        let r = await h.call(.appAccessibility, ["width": 800, "height": 600])
        XCTAssertEqual(r.body["aa_issues"]?.arrayValue?.compactMap { $0["text"]?.textValue }, [], r.body.jsonString)
        XCTAssertEqual(r.body["measured_over_pictures"]?.arrayValue?.first?["found"], "18.88:1", r.body.jsonString)
        let place = try await real.evaluate("return String(Math.round(scrollY))")
        XCTAssertEqual(place, "430", "an audit leaves the page where it was")
    }

    /// Contrast on a photograph cannot be read from the styles, so it is measured from the pixels behind the words.
    func testTextOverAPictureIsMeasured() async throws {
        _ = NSApplication.shared
        let html = """
        <!doctype html><html lang="en"><head><title>Picture</title></head><body style="margin:0;background:#fff"><main>
        <h1 style="margin:0;height:200px;color:#fff;background-image:linear-gradient(#000,#000)">Readable</h1>
        <p style="margin:0;height:200px;color:#fff;background-image:linear-gradient(#ccc,#ccc)">Too faint</p></main></body></html>
        """
        let server = try CachingPictureServer(html: html)
        defer { server.stop() }
        let page = try await server.start()
        let real = WebPageStage()
        defer { real.close() }
        h.store.appDesigner.stage = real
        h.store.liveRepoURL = page
        let r = await h.call(.appAccessibility, ["width": 800, "height": 600])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertEqual(r.body["measured_over_pictures"]?.arrayValue?.first?["found"], "21.00:1", r.body.jsonString)
        XCTAssertEqual(r.body["aa"], false)
        XCTAssertEqual(r.body["aa_issues"]?.arrayValue?.map { $0["text"]?.textValue }, ["Too faint"], r.body.jsonString)
    }

    /// A wall of labels over a picture took a photograph for each label, and a large page took minutes.
    func testWordsInTheSameViewShareOnePhotograph() async throws {
        _ = NSApplication.shared
        let labels = (1...50).map { "<b class=\"l\($0)\" style=\"flex:0 0 150px;height:40px\">Label \($0)</b>" }.joined()
        let server = try CachingPictureServer(html: """
        <!doctype html><html lang="en"><head><title>Wall</title></head><body style="margin:0"><main>
        <div style="display:flex;flex-wrap:wrap;color:#fff;background-image:linear-gradient(#000,#000)">\(labels)</div>
        <p class="far" style="margin:900px 0 0;color:#fff;background-image:linear-gradient(#ccc,#ccc)">Far down</p></main></body></html>
        """)
        defer { server.stop() }
        let stage = CountingStage()
        defer { stage.close() }
        h.store.appDesigner.stage = stage
        h.store.liveRepoURL = try await server.start()
        let r = await h.call(.appAccessibility, ["width": 800, "height": 600])
        XCTAssertEqual(r.body["measured_over_pictures"]?.arrayValue?.map { $0["found"] }, Array(repeating: "21.00:1", count: 50) + ["1.60:1"], r.body.jsonString)
        XCTAssertEqual(r.body["check_by_eye"]?.arrayValue?.count, 0, r.body.jsonString)
        XCTAssertEqual(stage.captures, 2, "one photograph for the labels in view, and one for the words further down")
    }

    /// Showing hidden words again must not start the page's own fade, or the next words are read while see-through.
    func testWordsWithAColorTransitionAreAllMeasured() async throws {
        _ = NSApplication.shared
        let server = try CachingPictureServer(html: """
        <!doctype html><html lang="en"><head><title>Answer</title></head><body style="margin:0"><main>
        <h1 style="margin:0;color:#fff;transition:color 3s;background-image:linear-gradient(#000,#000)">
        <strong>Ten</strong> <span>four times two and a half</span></h1></main></body></html>
        """)
        defer { server.stop() }
        let real = WebPageStage()
        defer { real.close() }
        h.store.appDesigner.stage = real
        h.store.liveRepoURL = try await server.start()
        let r = await h.call(.appAccessibility, ["width": 800, "height": 600])
        XCTAssertEqual(r.body["measured_over_pictures"]?.arrayValue?.map { $0["found"] }, ["21.00:1", "21.00:1"], r.body.jsonString)
        XCTAssertEqual(r.body["check_by_eye"]?.arrayValue?.count, 0, r.body.jsonString)
    }

    func testReducedMotionReachesStylesAndScripts() async throws {
        _ = NSApplication.shared
        let file = h.root.appendingPathComponent("motion.html")
        try """
        <!doctype html><style>body { color: rgb(1, 1, 1) } @media (prefers-reduced-motion: reduce) { body { color: rgb(2, 2, 2) } }
        @media (prefers-reduced-motion: no-preference) { body { margin: 7px } }</style><body>x
        <script>document.title = String(matchMedia('(prefers-reduced-motion: reduce)').matches)</script></body>
        """.write(to: file, atomically: true, encoding: .utf8)
        let real = WebPageStage()
        defer { real.close() }
        let state = "return [document.title, getComputedStyle(document.body).color, getComputedStyle(document.body).marginTop].join('|')"
        let size = CGSize(width: 400, height: 300)
        try await real.show(file, size: size, reload: false)
        let full = try await real.evaluate(state)
        real.reducesMotion = true
        try await real.show(file, size: size, reload: false)
        let calm = try await real.evaluate(state)
        XCTAssertTrue(full.hasSuffix("|7px") || full.hasPrefix("true"), full)
        XCTAssertEqual(calm, "true|rgb(2, 2, 2)|8px")
    }

    func testExplicitFullMotionReplacesInheritedPreferenceBeforePageScriptsRun() async throws {
        _ = NSApplication.shared
        let file = h.root.appendingPathComponent("motion-review.html")
        try """
        <!doctype html><style>body { margin: 0 } @media (prefers-reduced-motion: no-preference) { body { margin: 7px } }
        @media (prefers-reduced-motion: reduce) { body { margin: 9px } }</style><body>
        <script>document.title = String(matchMedia('(prefers-reduced-motion: reduce)').matches)</script></body>
        """.write(to: file, atomically: true, encoding: .utf8)
        let stage = WebPageStage()
        defer { stage.close() }
        let size = CGSize(width: 390, height: 800)
        try await stage.show(file, size: size, reload: false)
        _ = try await stage.evaluate("document.title = 'inherited'; return 'ok'")
        stage.setReviewMotion(reduced: false)
        try await stage.show(file, size: size, reload: false)
        let state = "return [document.title, matchMedia('(prefers-reduced-motion: no-preference)').matches, getComputedStyle(document.body).marginTop].join('|')"
        let full = try await stage.evaluate(state)
        XCTAssertEqual(full, "false|true|7px")
        stage.setReviewMotion(reduced: true)
        try await stage.show(file, size: size, reload: false)
        let reduced = try await stage.evaluate(state)
        XCTAssertEqual(reduced, "true|false|9px")
    }

    func testMotionIsPassedToThePage() async throws {
        _ = await h.call(.appCapture, ["motion": "reduced", "wait": 0])
        XCTAssertTrue(stage.reducesMotion)
        _ = await h.call(.appCapture, ["wait": 0])
        XCTAssertFalse(stage.reducesMotion)
        let wrong = await h.call(.appCapture, ["motion": "none"])
        XCTAssertTrue(wrong.isError)
    }

    func testTheAuditToolReturnsTheReport() async throws {
        stage.answer = #"{"aa":true,"aaa":false,"aa_issues":[],"aaa_issues":[{"rule":"small target"}],"check_by_eye":[]}"#
        let r = await h.call(.appAccessibility, ["width": 390, "height": 844])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertEqual(r.body["aa"], true)
        XCTAssertEqual(r.body["aaa"], false)
    }

    /// A page lit by the pointer, or a menu that opens under it, must react without a click first.
    func testHoverReachesAPageThatNobodyClicked() async throws {
        _ = NSApplication.shared
        let file = h.root.appendingPathComponent("hover.html")
        try """
        <!doctype html><style>b{position:fixed;left:0;top:0;width:200px;height:100px;opacity:1}b:hover{opacity:.5}</style><body><b id=b>go</b>
        <script>const seen = new Set(); for (const n of ['pointermove', 'mousemove', 'mouseenter']) b.addEventListener(n, e => seen.add(n + (e.pointerType ?? '')));</script>
        """.write(to: file, atomically: true, encoding: .utf8)
        let real = WebPageStage()
        defer { real.close() }
        try await real.show(file, size: CGSize(width: 800, height: 600), reload: true)
        try await real.point(.hover, at: CGPoint(x: 50, y: 50))
        let state = try await settled(real, "return [...seen].sort().join() + '|' + getComputedStyle(b).opacity", on: "mouseenter,mousemove,pointermovemouse|0.5")
        XCTAssertEqual(state, "mouseenter,mousemove,pointermovemouse|0.5")
        try await real.point(.hover, at: CGPoint(x: 500, y: 400))
        let left = try await settled(real, "return getComputedStyle(b).opacity", on: "1")
        XCTAssertEqual(left, "1", "the style goes when the pointer leaves")
    }

    /// The answer of `script`, as soon as it is `wanted`. A busy Mac can take a while to restyle a page; after five seconds the last answer counts.
    private func settled(_ page: WebPageStage, _ script: String, on wanted: String) async throws -> String {
        let deadline = Date().addingTimeInterval(5)
        var answer = try await page.evaluate(script)
        while answer != wanted, Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
            answer = try await page.evaluate(script)
        }
        return answer
    }

    /// macOS can report the stage's window as covered at any time. WebKit then hides the page and holds back every move after the first.
    func testThePointerWorksWhenTheWindowIsCovered() async throws {
        _ = NSApplication.shared
        let file = h.root.appendingPathComponent("covered.html")
        try """
        <!doctype html><style>b{position:fixed;left:0;top:0;width:200px;height:100px}</style><body><b id=b>go</b>
        """.write(to: file, atomically: true, encoding: .utf8)
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        let real = WebPageStage()
        defer { real.close() }
        try await real.show(file, size: CGSize(width: 800, height: 600), reload: true)
        let window = try XCTUnwrap(NSApp.windows.first { !before.contains(ObjectIdentifier($0)) && $0.contentView is WKWebView })
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        try await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertFalse(window.occlusionState.contains(.visible), "the test needs a window that macOS counts as covered")
        for (x, over) in [(50, "true"), (500, "false"), (60, "true"), (510, "false")] {
            try await real.point(.hover, at: CGPoint(x: x, y: 50))
            let state = try await settled(real, "return String(b.matches(':hover')) + ' ' + document.hidden", on: over + " false")
            XCTAssertEqual(state, over + " false", "at \(x)")
        }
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

/// Serves one page with one picture, and lets the browser keep the picture for an hour.
final class CachingPictureServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "picture-server")
    private let lock = NSLock()
    private var width = 10
    var pictureWidth: Int {
        get { lock.withLock { width } }
        set { lock.withLock { width = newValue } }
    }

    /// A page to serve instead of the one with a picture.
    private let html: String?

    init(html: String? = nil) throws {
        self.html = html
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
    }

    func start() async throws -> URL {
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: self.queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, _ in
                let isPicture = String(decoding: data ?? Data(), as: UTF8.self).hasPrefix("GET /a.svg")
                let body = isPicture
                    ? "<svg xmlns='http://www.w3.org/2000/svg' width='\(self.pictureWidth)' height='10'></svg>"
                    : self.html ?? "<!doctype html><link rel=preload as=image href=/a.svg><img src=/a.svg>"
                let head = "HTTP/1.1 200 OK\r\nContent-Type: \(isPicture ? "image/svg+xml" : "text/html")\r\nCache-Control: max-age=3600\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        listener.start(queue: queue)
        for _ in 0..<100 {
            if let port = listener.port, port.rawValue != 0 { return URL(string: "http://127.0.0.1:\(port.rawValue)/")! }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        throw URLError(.cannotConnectToHost)
    }

    func stop() { listener.cancel() }
}
