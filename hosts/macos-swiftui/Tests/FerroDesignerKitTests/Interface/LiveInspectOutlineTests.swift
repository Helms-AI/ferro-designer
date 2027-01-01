import FerroDesignerKit
import WebKit
import XCTest

@MainActor
final class LiveInspectOutlineTests: XCTestCase {
    private final class Picks: NSObject, WKScriptMessageHandler {
        var snapshots: [InspectedElementSnapshot] = []

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let json = message.body as? String,
                  let pick = LiveInspectBridge.resolveSnapshot(from: json, designSystem: .ferroCoreDefault(), lightMode: false)
            else { return XCTFail("Expected an inspected element") }
            snapshots.append(pick)
        }
    }

    private let picks = Picks()
    private var web: WKWebView!

    override func setUp() async throws {
        _ = NSApplication.shared
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(picks, name: "ferroInspect")
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 600, height: 400), configuration: configuration)
        web.loadHTMLString("""
        <!DOCTYPE html><title>Inspect</title>
        <style>
          main { height: 240px; overflow: auto; }
          section { height: 90px; background: #305070; }
          footer { height: 600px; }
        </style>
        <main id="page"><section data-ferro-placement="preview">Placed</section><section>Site</section>
        <button onclick="window.ran = true">Next</button><footer></footer></main>
        <script>
          const page = document.querySelector("main"), site = page.children[1], next = page.children[2];
          const original = document.body.innerHTML;
          function hover(el) { el.dispatchEvent(new MouseEvent("mousemove", {bubbles: true})); }
          function outlines() {
            return Array.from(document.querySelectorAll("html > :not(head):not(body)"))
              .filter(el => el.getClientRects().length);
          }
          function matches(el, kind) {
            const rect = el.getBoundingClientRect();
            return outlines().some(o => {
              const style = getComputedStyle(o), box = o.getBoundingClientRect();
              return style.pointerEvents === "none" && style.backgroundColor === "rgba(0, 0, 0, 0)"
                && style.borderTopStyle === kind && parseFloat(style.borderTopWidth) <= 2
                && ["top", "left", "width", "height"].every(k => Math.abs(box[k] - rect[k]) < 0.5);
            });
          }
        </script>
        """, baseURL: nil)
        let deadline = ContinuousClock.now + .seconds(5)
        while web.title != "Inspect" || web.isLoading {
            guard .now < deadline else { return XCTFail("The inspection fixture did not load") }
            try await Task.sleep(for: .milliseconds(10))
        }
        _ = try await web.evaluateJavaScript(LiveInspectBridge.ClickInspectScript)
        _ = try await web.evaluateJavaScript(LiveInspectBridge.clickInspectToggleScript(enabled: true))
    }

    func testHoverLeavesOriginalColorsAndSelectionSurvivesPointerExit() async throws {
        try await check("hover(site); matches(site, 'dashed') && outlines().length === 1")
        try await check("site.click(); matches(site, 'solid') && outlines().length === 1")
        try await check("hover(next); matches(site, 'solid') && matches(next, 'dashed')")
        try await check("document.dispatchEvent(new MouseEvent('mouseleave')); matches(site, 'solid') && outlines().length === 1")
        try await check("document.body.innerHTML === original")
        let snapshot = try XCTUnwrap(picks.snapshots.first)
        XCTAssertEqual(snapshot.path, "#page > section:nth-of-type(1)", "Placed components must not shift the path")
        XCTAssertEqual(snapshot.computedBackgroundHex, "#305070")
        XCTAssertEqual(snapshot.text, "Site")
    }

    func testSelectionTracksAResizedAndScrolledElement() async throws {
        try await check("site.click(); page.scrollTop = 48; page.scrollTop === 48")
        try await waitUntil("matches(site, 'solid')")
        try await check("site.style.width = '220px'; site.offsetWidth === 220")
        try await waitUntil("matches(site, 'solid')")
        _ = try await web.evaluateJavaScript("site.remove()")
        try await waitUntil("outlines().length === 0")
    }

    func testExitingClearsBothOutlinesAndRestoresClicksAndCritique() async throws {
        _ = try await web.evaluateJavaScript(LiveInspectBridge.ClickInspectScript)
        let before = try await web.evaluateJavaScript(LiveInspectBridge.DOMProbeScript) as? String
        try await check("next.click(); hover(site); !window.ran && outlines().length === 2")
        _ = try await web.evaluateJavaScript(LiveInspectBridge.clickInspectToggleScript(enabled: false))
        try await check("next.click(); hover(site); window.ran && outlines().length === 0")
        XCTAssertEqual(picks.snapshots.count, 1)
        let after = try await web.evaluateJavaScript(LiveInspectBridge.DOMProbeScript) as? String
        XCTAssertEqual(before, after)
        _ = try await web.evaluateJavaScript(LiveInspectBridge.clickInspectToggleScript(enabled: true))
        try await check("hover(site); matches(site, 'dashed') && outlines().length === 1")
    }

    private func check(_ script: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let result = try await web.evaluateJavaScript(script) as? Bool
        XCTAssertEqual(result, true, script, file: file, line: line)
    }

    private func waitUntil(_ condition: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while try await web.evaluateJavaScript(condition) as? Bool != true {
            guard .now < deadline else { return XCTFail(condition, file: file, line: line) }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
