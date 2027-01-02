import FerroDesignerKit
import WebKit
import XCTest

/// The script that finds the site's own components on a real page. The page here says which
/// component drew each element the way a development build of React does.
@MainActor
final class SiteComponentSightingsScriptTests: XCTestCase {
    private var web: WKWebView!

    private let names = ["StatusTag", "ThemeSwitch", "SiteHeader", "HeroSection", "ProofSection", "SiteFooter", "HomePage"]

    private func load(_ body: String) async throws {
        _ = NSApplication.shared
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        web.loadHTMLString("<!DOCTYPE html><title>Sightings</title>\(body)", baseURL: URL(string: "http://localhost:4175/"))
        let deadline = ContinuousClock.now + .seconds(5)
        while web.title != "Sightings" || web.isLoading {
            guard .now < deadline else { return XCTFail("The fixture did not load") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func sightings(_ names: [String]? = nil) async throws -> SiteComponentSightings {
        let answer = try await web.evaluateJavaScript(SiteComponentSightingsBridge.script(names: names ?? self.names))
        let raw = try XCTUnwrap(answer as? String)
        return try JSONDecoder().decode(SiteComponentSightings.self, from: Data(raw.utf8))
    }

    /// A page as React leaves it: each element knows the component above it.
    private let reactPage = """
    <div id="root">
      <header class="top"><nav><a href="#">Home</a></nav></header>
      <main>
        <section class="hero"><h1>Ship</h1><span>Active</span></section>
        <section class="proof"><span>Preview</span></section>
      </main>
      <footer id="site-footer">Footer</footer>
    </div>
    <script>
      function named(name) { var made = function() {}; Object.defineProperty(made, "name", {value: name}); return made; }
      function element(selector, above) {
        var el = document.querySelector(selector);
        var fiber = {tag: 5, type: el.tagName.toLowerCase(), stateNode: el, return: above};
        el["__reactFiber$test"] = fiber;
        return fiber;
      }
      function component(name, above) { return {tag: 0, type: named(name), return: above}; }
      var root = element("#root", {tag: 3, type: null, return: null});
      var app = component("App", root);
      var header = element("header", component("SiteHeader", app));
      element("nav", header);
      var main = element("main", app);
      var home = component("HomePage", main);
      var hero = element(".hero", component("HeroSection", home));
      element("h1", hero);
      element(".hero span", component("StatusTag", hero));
      // The second section hangs on React's other copy of the page, and its tag is wrapped in memo.
      var homeCopy = {tag: 0, type: home.type, return: main, alternate: home};
      home.alternate = homeCopy;
      var proof = element(".proof", component("ProofSection", homeCopy));
      element(".proof span", {tag: 15, type: {type: named("StatusTag")}, return: proof});
    </script>
    """

    func testReactSaysWhichComponentDrewEachElement() async throws {
        try await load(reactPage)
        let seen = try await sightings()

        XCTAssertEqual(seen.page, "/")
        XCTAssertEqual(seen.framework, "react")
        XCTAssertEqual(seen.found.map(\.name), ["SiteHeader", "HeroSection", "HomePage", "StatusTag", "ProofSection", "SiteFooter"],
                       "In the order the page shows them; ThemeSwitch is not on this page")
        XCTAssertEqual(seen.sighting(of: "SiteHeader"), SiteComponentSighting(name: "SiteHeader", anchor: "#root > header:nth-of-type(1)"))
        XCTAssertEqual(seen.sighting(of: "HeroSection")?.anchor, "#root > main:nth-of-type(1) > section:nth-of-type(1)")
    }

    func testAComponentShownTwiceIsCountedTwice() async throws {
        try await load(reactPage)
        let seen = try await sightings()
        let tag = try XCTUnwrap(seen.sighting(of: "StatusTag"))

        XCTAssertEqual(tag.count, 2, "Also the one wrapped in memo")
        XCTAssertEqual(tag.elements, 1)
        XCTAssertEqual(tag.anchor, "#root > main:nth-of-type(1) > section:nth-of-type(1) > span:nth-of-type(1)")
    }

    func testAComponentThatDrawsSeveralElementsSaysSo() async throws {
        try await load(reactPage)
        let seen = try await sightings()
        let page = try XCTUnwrap(seen.sighting(of: "HomePage"))

        XCTAssertEqual(page.count, 1, "React's two copies are one component")
        XCTAssertEqual(page.elements, 2, "Both sections")
        XCTAssertEqual(page.anchor, "#root > main:nth-of-type(1) > section:nth-of-type(1)", "The first of them")
    }

    func testANameNoFrameworkKnowsIsFoundByWhatTheElementCarries() async throws {
        try await load(reactPage)
        let seen = try await sightings()
        let footer = try XCTUnwrap(seen.sighting(of: "SiteFooter"))

        XCTAssertEqual(footer, SiteComponentSighting(name: "SiteFooter", anchor: "#site-footer", evidence: .name))
    }

    func testAPlainPageIsReadByItsClassesAndAttributes() async throws {
        try await load("""
        <header class="site-header"><button class="theme-switch">Dark</button></header>
        <article data-component="ProofSection"><div class="proof-section">Inner</div></article>
        <span class="status-tag">A</span><span class="status-tag is-live">B</span>
        <aside data-ferro-placement="p1" class="site-header">Placed</aside>
        """)
        let seen = try await sightings()

        XCTAssertNil(seen.framework)
        XCTAssertEqual(seen.found.map(\.name), ["StatusTag", "ThemeSwitch", "SiteHeader", "ProofSection"], "In the order they were asked for")
        XCTAssertEqual(Set(seen.found.map(\.evidence)), [.name])
        XCTAssertEqual(seen.sighting(of: "SiteHeader")?.count, 1, "A placed component is not the site's")
        XCTAssertEqual(seen.sighting(of: "ProofSection")?.count, 1, "An element inside another that carries the name is the same one")
        XCTAssertEqual(seen.sighting(of: "StatusTag")?.count, 2)
        XCTAssertEqual(seen.sighting(of: "ThemeSwitch")?.anchor, "body > header:nth-of-type(1) > button:nth-of-type(1)")
    }

    func testVueSaysWhichComponentAnElementIsTheRootOf() async throws {
        try await load("""
        <div id="app"><header><nav>Home</nav></header></div>
        <script>
          var header = document.querySelector("header"), nav = document.querySelector("nav");
          var app = {type: {__name: "App"}, subTree: {el: document.querySelector("#app")}, parent: null};
          var owner = {type: {__file: "/src/organisms/SiteHeader.vue"}, subTree: {el: header}, parent: app};
          header.__vueParentComponent = owner;
          nav.__vueParentComponent = owner;
        </script>
        """)
        let seen = try await sightings()

        XCTAssertEqual(seen.framework, "vue")
        XCTAssertEqual(seen.found, [SiteComponentSighting(name: "SiteHeader", anchor: "#app > header:nth-of-type(1)")],
                       "The nav is a part of the header, not the header")
    }

    func testAnElementAComponentReplacedSaysSo() async throws {
        try await load(#"<header class="site-header" data-ferro-replaced="">Old</header>"#)
        let seen = try await sightings()
        let header = try XCTUnwrap(seen.sighting(of: "SiteHeader"))

        XCTAssertTrue(header.isReplaced)
    }

    func testAPageWithNoneOfThemFindsNothingAndStaysAsItWas() async throws {
        try await load("<main><p>Plain</p></main>")
        let before = try await web.evaluateJavaScript("document.documentElement.outerHTML") as? String
        let seen = try await sightings()
        let after = try await web.evaluateJavaScript("document.documentElement.outerHTML") as? String

        XCTAssertEqual(seen, SiteComponentSightings(page: "/", framework: nil, found: []))
        XCTAssertEqual(before, after)
    }
}
