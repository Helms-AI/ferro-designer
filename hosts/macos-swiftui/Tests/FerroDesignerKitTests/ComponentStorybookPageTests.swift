import WebKit
import XCTest
@testable import FerroDesignerKit

/// The storybook's page as a browser lays it out. The page runs no script of its own; the
/// questions here are asked from outside it.
@MainActor
final class ComponentStorybookPageTests: XCTestCase {
    private var h: ToolHarness!
    private var web: WKWebView!

    override func setUp() async throws {
        h = try ToolHarness()
    }

    override func tearDown() async throws {
        web = nil
        h.cleanUp()
        h = nil
    }

    private func component(_ name: String, _ tier: String) -> ComponentSpec {
        let root = "fd-" + ComponentNaming.kebabCase(name)
        return ComponentSpec(
            name: name, tierLabel: tier, states: [], collapsePx: 0, roleContract: "",
            definition: ComponentDefinition(
                markup: "<div class=\"\(root)\"><span>Brand</span><span>Links</span></div>",
                styles: ".\(root) { display: flex; justify-content: space-between; }", properties: []))
    }

    private var book: ComponentStorybook {
        var system = h.store.designSystems[0]
        system.components = [component("StatusTag", "atom"), component("SiteHeader", "organism")]
        return ComponentStorybook(designSystem: system)
    }

    private func open(width: CGFloat) async throws {
        _ = NSApplication.shared
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: width, height: 700), configuration: configuration)
        web.loadHTMLString(book.html, baseURL: nil)
        let deadline = ContinuousClock.now + .seconds(5)
        while web.title != "Ferro Core storybook" || web.isLoading {
            guard .now < deadline else { return XCTFail("The storybook did not load") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func number(_ expression: String) async throws -> Double {
        let answer = try await web.evaluateJavaScript("Number(\(expression))")
        return try XCTUnwrap(answer as? Double, expression)
    }

    private func text(_ expression: String) async throws -> String {
        let answer = try await web.evaluateJavaScript("String(\(expression))")
        return try XCTUnwrap(answer as? String, expression)
    }

    private let stage = "document.querySelector('#story-site-header .sb-stage')"
    private let note = "getComputedStyle(document.querySelector('#story-site-header .sb-wide-note')).display"

    func testAnOrganismKeepsItsDesktopWidthInANarrowWindow() async throws {
        try await open(width: 900)

        let component = try await number("document.querySelector('.fd-site-header').getBoundingClientRect().width")
        XCTAssertGreaterThanOrEqual(component, 1024, "It is laid out as in a desktop window")
        let inside = try await number("\(stage).scrollWidth")
        let shown = try await number("\(stage).clientWidth")
        XCTAssertGreaterThan(inside, shown, "The stage scrolls sideways")
        let page = try await number("document.documentElement.scrollWidth")
        XCTAssertLessThanOrEqual(page, 900, "The page itself does not")
        let shownNote = try await text(note)
        XCTAssertEqual(shownNote, "block", "The reader is told that there is more")
    }

    func testAnAtomTakesTheWidthThereIs() async throws {
        try await open(width: 900)

        let atom = try await number("document.querySelector('.fd-status-tag').getBoundingClientRect().width")
        let available = try await number("document.querySelector('#story-status-tag .sb-stage').clientWidth")
        XCTAssertLessThanOrEqual(atom, available)
    }

    func testAWindowThatShowsAllOfItSaysNothingAboutScrolling() async throws {
        try await open(width: 1500)

        let inside = try await number("\(stage).scrollWidth")
        let shown = try await number("\(stage).clientWidth")
        XCTAssertEqual(inside, shown, "Nothing is hidden")
        let shownNote = try await text(note)
        XCTAssertEqual(shownNote, "none")
    }

    func testTheListOfComponentsIsAsTallAsTheWindow() async throws {
        try await open(width: 900)

        let list = try await number("document.querySelector('.sb-nav').getBoundingClientRect().height")
        let window = try await number("window.innerHeight")
        XCTAssertEqual(list, window, "Its line runs from the top of the window to the bottom")
    }
}
