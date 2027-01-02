import FerroDesignerKit
import WebKit
import XCTest

/// The script that reads one element of a real page: the elements inside it and the site's
/// rules that apply to each, with colours in one form and the site's own variables resolved.
@MainActor
final class ElementCaptureScriptTests: XCTestCase {
    private var web: WKWebView!

    override func setUp() async throws {
        _ = NSApplication.shared
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        web.loadHTMLString("""
        <!DOCTYPE html><title>Capture</title>
        <style>
          :root { --brand: #3366ff; --space: 24px; --color-accent: #112233; }
          * { box-sizing: border-box; }
          .hero { padding: var(--space); background: var(--brand); color: white; --own: 1; }
          .hero h1 { font-size: 40px; }
          .hero .cta { color: var(--color-accent, #f00); border: 1px solid rgba(255, 255, 255, 0.5); }
          .hero .cta:hover { background: hsl(0 0% 100%); }
          h1 { font-size: 10px; }
          @media (max-width: 500px) { .hero h1 { font-size: 28px; } }
          .hero:hover .note { opacity: 1; }
          .banner { background-image: url(x.png); }
          .note { margin: 0; font-size: 12px; opacity: 0.8; }
          .other { color: red; }
        </style>
        <style id="__ferro_design_preview">.hero { outline: 9px solid red; }</style>
        <main id="page">
          <section class="hero banner" id="hero" onclick="window.ran = true" style="margin-top: 8px" data-x="1">
            <h1 class="hero__title">Ship   faster</h1>
            <script>window.inner = 1</script>
            <a class="cta" href="start?x=1" onclick="go()">Start</a>
            <p class="note" data-ferro-placement="p1">Placed</p>
            <p class="note">Note</p>
            <img src="logo.png" alt="Logo" id="logo">
          </section>
          <p class="other">Outside</p>
        </main>
        """, baseURL: URL(string: "http://localhost:4175/docs/"))
        try await waitForThePage()
    }

    private func waitForThePage() async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while web.title != "Capture" || web.isLoading {
            guard .now < deadline else { return XCTFail("The capture fixture did not load") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func run(_ anchor: String, known: Set<String> = ["--color-accent"]) async throws -> String {
        let script = ElementCaptureBridge.captureScript(anchor: anchor, knownProperties: known)
        let answer = try await web.evaluateJavaScript(script)
        return try XCTUnwrap(answer as? String)
    }

    private func capture(_ anchor: String = "#hero") async throws -> ElementCapture {
        let raw = try await run(anchor)
        return try JSONDecoder().decode(ElementCapture.self, from: Data(raw.utf8))
    }

    private func declarations(_ capture: ElementCapture, of element: Int, state: String = "", context: [String] = []) -> [String] {
        capture.rules.filter { $0.elements.contains(element) && $0.state == state && $0.context == context }
            .flatMap(\.declarations).map { "\($0.name): \($0.value)" }
    }

    func testTheTreeIsTheSitesOwnInertMarkup() async throws {
        let capture = try await capture()

        XCTAssertEqual(capture.page, "/docs")
        XCTAssertEqual(capture.count, 5)
        XCTAssertEqual(capture.root.tag, "section")
        XCTAssertEqual(capture.root.attributes, [], "No id, class, style, handler or data attribute is kept")
        let children = capture.root.children.compactMap { node -> ElementCapture.Element? in
            if case .element(let element) = node { return element }
            return nil
        }
        XCTAssertEqual(children.map(\.tag), ["h1", "a", "p", "img"], "A script and a placed component are not part of it")
        XCTAssertEqual(children.map(\.index), [1, 2, 3, 4])
        XCTAssertEqual(children[0].part, "title")
        XCTAssertEqual(children[0].children, [.text("Ship faster")], "Runs of white space are one space")
        XCTAssertEqual(children[1].attributes, [ElementCapture.Attribute(name: "href", value: "/docs/start?x=1")])
        XCTAssertEqual(children[3].attributes, [
            ElementCapture.Attribute(name: "src", value: "/docs/logo.png"), ElementCapture.Attribute(name: "alt", value: "Logo")
        ])
    }

    func testEachElementGetsTheSitesRulesInTheOrderTheyWin() async throws {
        let capture = try await capture()

        XCTAssertEqual(declarations(capture, of: 0), [
            "color: rgba(255, 255, 255, 1)",
            "box-sizing: border-box",
            "padding: 24px", "background: rgba(51, 102, 255, 1)", "color: rgba(255, 255, 255, 1)",
            "background-image: url(\"x.png\")",
            "margin-top: 8px"
        ], "The text colour it has now, then the site's rules from weakest to strongest, then its own style attribute")
        XCTAssertEqual(
            declarations(capture, of: 1), ["box-sizing: border-box", "font-size: 10px", "font-size: 40px"],
            "h1 is weaker than .hero h1, though the site wrote it later")
        XCTAssertEqual(declarations(capture, of: 1, context: ["@media (max-width: 500px)"]), ["font-size: 28px"])
    }

    func testVariablesOfTheSiteAreResolvedAndThoseOfTheDesignSystemStay() async throws {
        let capture = try await capture()

        XCTAssertEqual(declarations(capture, of: 2), [
            "box-sizing: border-box", "color: var(--color-accent)", "border: 1px solid rgba(255, 255, 255, 0.5)"
        ])
        XCTAssertFalse(capture.rules.flatMap(\.declarations).contains { $0.name.hasPrefix("--") }, "A site's own variable is not a declaration of the component")
    }

    func testAStateOfTheElementIsKeptAndAStateAroundItIsCounted() async throws {
        let capture = try await capture()

        XCTAssertEqual(declarations(capture, of: 2, state: ":hover"), ["background: rgba(255, 255, 255, 1)"])
        XCTAssertEqual(capture.skipped.ancestorStates, 1)
        XCTAssertEqual(declarations(capture, of: 3), ["box-sizing: border-box", "margin: 0px", "font-size: 12px", "opacity: 0.8"])
    }

    /// The class that gives an element three or more declarations is what the site calls it.
    func testAnElementIsNamedByTheClassThatStylesItMost() async throws {
        let capture = try await capture()
        let children = capture.root.children.compactMap { node -> ElementCapture.Element? in
            if case .element(let element) = node { return element }
            return nil
        }

        XCTAssertEqual(capture.root.name, "hero", "Three declarations, against one for banner")
        XCTAssertEqual(children.map(\.name), [nil, nil, "note", nil], "Two declarations are too few to be a name")
    }

    func testTheAppsOwnPreviewStylesAreNotTheSites() async throws {
        let capture = try await capture()

        XCTAssertFalse(capture.rules.flatMap(\.declarations).contains { $0.name.hasPrefix("outline") })
    }

    func testRulesForOtherElementsAreNotTaken() async throws {
        let capture = try await capture("#hero > h1")

        XCTAssertEqual(capture.count, 1)
        XCTAssertEqual(
            capture.rules.flatMap(\.declarations).map { "\($0.name): \($0.value)" },
            ["color: rgba(255, 255, 255, 1)", "box-sizing: border-box", "font-size: 10px", "font-size: 40px", "font-size: 28px"])
    }

    func testWhatCannotBeCapturedIsSaid() async throws {
        let none = try await run("#nothing")
        XCTAssertEqual(none, #"{"error":"no element matches this selector"}"#)
        let invalid = try await run("#hero >")
        XCTAssertEqual(invalid, #"{"error":"not a valid CSS selector"}"#)
        let page = try await run("body")
        XCTAssertEqual(page, #"{"error":"pick an element inside the page, not the whole page"}"#)
        let placed = try await run("[data-ferro-placement]")
        XCTAssertEqual(placed, #"{"error":"this element is a placed component, not a part of the site"}"#)
    }

    func testAnElementWithTooMuchInsideIsRefused() async throws {
        _ = try await web.evaluateJavaScript("""
        var list = document.createElement("ul"); list.id = "long";
        for (var i = 0; i < 200; i++) list.appendChild(document.createElement("li"));
        document.body.appendChild(list); "ok"
        """)
        let raw = try await run("#long")
        XCTAssertEqual(raw, #"{"error":"this element has more than 150 elements inside it; pick a smaller part"}"#)
    }

    func testThePageStaysAsItWas() async throws {
        let before = try await web.evaluateJavaScript("document.documentElement.outerHTML") as? String
        _ = try await capture()
        let after = try await web.evaluateJavaScript("document.documentElement.outerHTML") as? String
        XCTAssertEqual(before, after)
    }

    /// A page cannot read a stylesheet that another site serves. The capture counts it and names the site.
    func testAStylesheetOfAnotherSiteIsCountedWithItsSite() async throws {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(OtherSiteStylesheet(), forURLScheme: "fixture")
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        web.loadHTMLString("""
        <!DOCTYPE html><title>Capture</title>
        <link rel="stylesheet" href="fixture://fonts.example/site.css">
        <style>.card { padding: 4px; }</style>
        <div class="card" id="card">Text</div>
        """, baseURL: URL(string: "http://localhost:4175/docs/"))
        try await waitForThePage()

        let capture = try await capture("#card")

        XCTAssertEqual(capture.skipped.sheets, 1)
        XCTAssertEqual(capture.skipped.sheetHosts, ["fonts.example"])
        XCTAssertTrue(declarations(capture, of: 0).contains("padding: 4px"), "The site's own stylesheet is still read")
        XCTAssertFalse(declarations(capture, of: 0).contains { $0.hasPrefix("letter-spacing") }, "The other site's rule is not")
    }
}

/// Serves one stylesheet from an address that is not the page's own site.
private final class OtherSiteStylesheet: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let body = Data(".card { letter-spacing: 2px; }".utf8)
        task.didReceive(URLResponse(url: url, mimeType: "text/css", expectedContentLength: body.count, textEncodingName: "utf-8"))
        task.didReceive(body)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}
