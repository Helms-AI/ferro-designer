import XCTest
import JavaScriptCore
@testable import FerroDesignerKit

/// A component of the design system can be put into the running page. After shows it; Before
/// and the repository stay as they are.
@MainActor
final class ComponentPlacementTests: XCTestCase {
    private var h: ToolHarness!
    private let repoName = "example-org/sample"
    private let anchorCheck = ComponentPlacementBridge.anchorCheckMarker

    private let cardArguments: [String: ToolValue] = [
        "name": "PricingCard", "tier": "molecule",
        "markup": #"<article class="fd-pricing-card"><h3>{{title}}</h3><p>{{price}}</p></article>"#,
        "styles": ".fd-pricing-card { background: var(--color-surface); }",
        "properties": .array([
            .object(["name": "title", "example": "Team"]), .object(["name": "price", "example": "$12"])
        ])
    ]

    override func setUp() async throws {
        h = try ToolHarness()
        let repoURL = h.root.appendingPathComponent("clone", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try "<html><body>Hi</body></html>".write(to: repoURL.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        h.store.projects[0].repos = [
            LinkedRepo(fullName: repoName, platformTarget: "web-react", syncPath: "tokens.css", localPath: repoURL.path),
            LinkedRepo(fullName: "example-org/other", platformTarget: "web-react", syncPath: "tokens.css", localPath: repoURL.path)
        ]
        h.store.appDesigner.surfaceTimeout = 0.2
    }

    override func tearDown() async throws {
        h.store.stopLiveRepoPreviewSync()
        h.cleanUp()
    }

    /// The store holds its page weakly, as it does the app's web view.
    private var shownPage: FakePreviewSurface?

    private func showPage(_ surface: FakePreviewSurface) {
        shownPage = surface
        h.store.navigate(to: .appDesigner)
        h.store.selectedPreviewRepoFullName = repoName
        h.store.liveRepoURL = URL(string: "http://localhost:5173/")
        h.store.liveRepoState = .running(url: h.store.liveRepoURL, pid: nil, command: "npm run dev")
        h.store.appDesigner.surface = surface
    }

    /// A page that finds one element for every anchor and places everything it is sent.
    /// `path` is the page it says it shows. Without one it answers as a page did before
    /// placements had pages.
    private func agreeablePage(matches: Int = 1, placed: [(String, Bool, String)] = [], path: String? = nil) -> FakePreviewSurface {
        let surface = FakePreviewSurface()
        let rows = placed.map { #"{"id":"\#($0.0)","placed":\#($0.1),"reason":"\#($0.2)"}"# }.joined(separator: ",")
        let page = path.map { #","page":"\#($0)""# } ?? ""
        surface.replies = [
            anchorCheck: #"{"matches":\#(matches)\#(page)}"#,
            DesignPreviewBridge.styleElementID: #"{"light":false,"changes":[],"placements":[\#(rows)]\#(page)}"#
        ]
        return surface
    }

    private func sheet() throws -> DesignPreviewStylesheet { try XCTUnwrap(h.store.designPreviewStylesheet) }

    // MARK: - The script on a page

    /// A page with a small tree: `main#main[section#hero, section#features]` and `footer#footer`.
    private func page() throws -> JSContext {
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript("""
        var pwned = false, styles = [], observers = [], timers = [], posted = [];
        function El(tag, id) { this.tag = tag; this.id = id || ""; this.attrs = {}; this.children = []; this.parentNode = null; this.html = ""; }
        El.prototype.setAttribute = function(k, v) { this.attrs[k] = String(v); };
        El.prototype.removeAttribute = function(k) { delete this.attrs[k]; };
        El.prototype.getAttribute = function(k) { return k in this.attrs ? this.attrs[k] : null; };
        El.prototype.insertBefore = function(node, ref) {
          node.parentNode = this;
          var at = ref ? this.children.indexOf(ref) : -1;
          if (at < 0) this.children.push(node); else this.children.splice(at, 0, node);
          return node;
        };
        El.prototype.appendChild = function(node) { return this.insertBefore(node, null); };
        El.prototype.remove = function() {
          if (!this.parentNode) return;
          var siblings = this.parentNode.children;
          siblings.splice(siblings.indexOf(this), 1);
          this.parentNode = null;
        };
        Object.defineProperty(El.prototype, "firstChild", {get: function() { return this.children[0] || null; }});
        Object.defineProperty(El.prototype, "nextSibling", {get: function() {
          if (!this.parentNode) return null;
          var siblings = this.parentNode.children;
          return siblings[siblings.indexOf(this) + 1] || null;
        }});
        function everything(node, out) { node.children.forEach(function(c) { out.push(c); everything(c, out); }); return out; }
        function matches(node, selector) {
          var m;
          if ((m = selector.match(/^#([\\w-]+)$/))) return node.id === m[1];
          if ((m = selector.match(/^\\[([\\w-]+)\\]$/))) return m[1] in node.attrs;
          if ((m = selector.match(/^\\[([\\w-]+)="([^"]*)"\\]$/))) return node.attrs[m[1]] === m[2];
          if ((m = selector.match(/^([a-z][a-z0-9]*):nth-of-type\\((\\d+)\\)$/))) {
            if (node.tag !== m[1] || !node.parentNode) return false;
            var alike = node.parentNode.children.filter(function(c) { return c.tag === m[1]; });
            return alike.indexOf(node) === parseInt(m[2], 10) - 1;
          }
          throw new Error("not a selector");
        }
        function describe(node) {
          var placed = node.attrs["data-ferro-placement"];
          var text = placed ? "placed{" + placed + "}" : node.tag + (node.id ? "#" + node.id : "");
          if ("data-ferro-replaced" in node.attrs) text += "~";
          return text + (node.children.length ? "[" + node.children.map(describe).join(",") + "]" : "");
        }
        function getComputedStyle() { return {backgroundColor: "rgb(11, 13, 18)", getPropertyValue: function() { return ""; }}; }
        function MutationObserver(callback) { this.callback = callback; this.watched = []; observers.push(this); }
        MutationObserver.prototype.observe = function(target, options) { this.watched.push({target: target, options: options}); };
        function setTimeout(callback) { timers.push(callback); return timers.length; }
        function clearTimeout(handle) { if (handle) timers[handle - 1] = null; }
        function runTimers() { var due = timers; timers = []; due.forEach(function(t) { if (t) t(); }); }
        var listeners = {};
        var window = {
          location: {pathname: "/", hash: ""},
          addEventListener: function(name, callback) { listeners[name] = callback; },
          matchMedia: function() { return {matches: false}; },
          webkit: {messageHandlers: {\(DesignPreviewBridge.messageHandlerName): {postMessage: function(m) { posted.push(m); }}}}
        };
        var body = new El("body");
        var main = body.appendChild(new El("main", "main"));
        var hero = main.appendChild(new El("section", "hero"));
        main.appendChild(new El("section", "features"));
        var footer = body.appendChild(new El("footer", "footer"));
        var html = new El("html");
        html.classList = {contains: function() { return false; }};
        html.appendChild(body);
        function copyOf(node) {
          var copy = new El(node.tag, node.id);
          Object.keys(node.attrs).forEach(function(k) { copy.attrs[k] = node.attrs[k]; });
          node.children.forEach(function(child) { copy.appendChild(copyOf(child)); });
          return copy;
        }
        // A second document, as `document.implementation.createHTMLDocument` gives one.
        function PageCopy() { this.documentElement = new El("html"); }
        PageCopy.prototype.importNode = function(node) { return copyOf(node); };
        PageCopy.prototype.replaceChild = function(next) { this.documentElement = next; };
        PageCopy.prototype.querySelectorAll = function(selector) {
          return everything(this.documentElement, []).filter(function(n) { return matches(n, selector); });
        };
        var document = {
          documentElement: html,
          implementation: {createHTMLDocument: function() { return new PageCopy(); }},
          body: body,
          head: {appendChild: function(el) { styles.push(el); }},
          createElement: function(tag) {
            if (tag === "template") {
              var holder = {content: {firstElementChild: null}};
              Object.defineProperty(holder, "innerHTML", {set: function(html) {
                var tag = (html.match(/^\\s*<([a-z][a-z0-9]*)/) || [0, "placed"])[1];
                var node = html.trim() ? new El(tag) : null;
                if (node) node.html = html;
                holder.content.firstElementChild = node;
              }});
              return holder;
            }
            return {id: "", textContent: "", remove: function() { styles.splice(styles.indexOf(this), 1); }};
          },
          getElementById: function(id) {
            for (var i = 0; i < styles.length; i++) { if (styles[i].id === id) return styles[i]; }
            return null;
          },
          querySelectorAll: function(selector) { return everything(body, []).filter(function(n) { return matches(n, selector); }); },
          querySelector: function(selector) { return this.querySelectorAll(selector)[0] || null; }
        };
        """)
        XCTAssertNil(context.exception)
        return context
    }

    private func tree(_ context: JSContext) -> String { context.evaluateScript("describe(body)")?.toString() ?? "" }

    private func run(
        _ side: DesignPreviewSide, _ components: DesignPreviewComponents, on context: JSContext
    ) throws -> DesignPreviewBridge.Reply {
        let raw = try XCTUnwrap(context.evaluateScript(DesignPreviewBridge.showScript(try sheet(), side: side, components: components))?.toString())
        XCTAssertNil(context.exception)
        return try JSONDecoder().decode(DesignPreviewBridge.Reply.self, from: Data(raw.utf8))
    }

    private func placed(
        _ id: String, _ anchor: String, _ position: ComponentPlacementPosition, html: String = "<i>x</i>", page: String? = nil
    ) -> DesignPreviewComponents.Placed {
        DesignPreviewComponents.Placed(id: id, anchor: anchor, position: position, html: html, page: page)
    }

    func testAfterPutsEachComponentAtItsAnchor() throws {
        let context = try page()
        let components = DesignPreviewComponents(styles: ".fd-badge { color: var(--color-accent); }", placed: [
            placed("a", "#hero", .after, html: #"<span class="fd-badge">New</span>"#), placed("b", "#footer", .before),
            placed("c", "#main", .first), placed("d", "#main", .last)
        ])
        let answer = try run(.after, components, on: context)
        XCTAssertEqual(tree(context), "body[main#main[placed{c},section#hero,placed{a},section#features,placed{d}],placed{b},footer#footer]")
        XCTAssertEqual(answer.placements, ["a", "b", "c", "d"].map { DesignPreviewBridge.Placed(id: $0, placed: true, reason: "") })
        XCTAssertEqual(context.evaluateScript("hero.nextSibling.html")?.toString(), #"<span class="fd-badge">New</span>"#)
        let css = try XCTUnwrap(context.evaluateScript("styles[0].textContent")?.toString())
        XCTAssertEqual(css, try sheet().css(pageIsLight: false) + components.css)
        XCTAssertTrue(components.css.contains(".fd-badge { color: var(--color-accent); }"))
        XCTAssertTrue(components.css.contains("[data-ferro-replaced] { display: none !important; }"))
    }

    func testReplaceHidesTheOriginalAndBeforeBringsThePageBack() throws {
        let context = try page()
        let components = DesignPreviewComponents(styles: "", placed: [placed("a", "#hero", .replace)])
        _ = try run(.after, components, on: context)
        XCTAssertEqual(tree(context), "body[main#main[placed{a},section#hero~,section#features],footer#footer]")
        let answer = try run(.before, components, on: context)
        XCTAssertEqual(tree(context), "body[main#main[section#hero,section#features],footer#footer]")
        XCTAssertEqual(answer.placements, [DesignPreviewBridge.Placed(id: "a", placed: true, reason: "")], "Before says what After would place")
        XCTAssertEqual(context.evaluateScript("styles.length")?.toInt32(), 0)
    }

    func testShowingAfterAgainPlacesEachComponentOnce() throws {
        let context = try page()
        let components = DesignPreviewComponents(styles: "", placed: [placed("a", "#hero", .after)])
        _ = try run(.after, components, on: context)
        _ = try run(.after, components, on: context)
        XCTAssertEqual(tree(context), "body[main#main[section#hero,placed{a},section#features],footer#footer]")
        _ = try run(.after, .none, on: context)
        XCTAssertEqual(tree(context), "body[main#main[section#hero,section#features],footer#footer]", "a removed placement leaves the page")
    }

    func testAnAnchorThatIsMissingOrNotASelectorIsReported() throws {
        let context = try page()
        let components = DesignPreviewComponents(styles: "", placed: [
            placed("gone", "#pricing", .after), placed("bad", "!!", .after), placed("blank", "#hero", .after, html: "  "), placed("ok", "#hero", .before)
        ])
        let answer = try run(.after, components, on: context)
        XCTAssertEqual(answer.placements, [
            DesignPreviewBridge.Placed(id: "gone", placed: false, reason: "missing"),
            DesignPreviewBridge.Placed(id: "bad", placed: false, reason: "selector"),
            DesignPreviewBridge.Placed(id: "blank", placed: false, reason: "empty"),
            DesignPreviewBridge.Placed(id: "ok", placed: true, reason: "")
        ])
        XCTAssertEqual(tree(context), "body[main#main[placed{ok},section#hero,section#features],footer#footer]")
    }

    /// An anchor names an element of the site's own page. A component placed earlier must not
    /// change which element a later anchor finds.
    func testAnchorsAreFoundOnThePageWithoutPlacedComponents() throws {
        let context = try page()
        let components = DesignPreviewComponents(styles: "", placed: [
            placed("a", "section:nth-of-type(2)", .before, html: "<section>New</section>"),
            placed("b", "section:nth-of-type(2)", .after)
        ])
        let shown = "body[main#main[section#hero,placed{a},section#features,placed{b}],footer#footer]"
        _ = try run(.after, components, on: context)
        XCTAssertEqual(tree(context), shown, "both anchors are the second section of the site, not the placed one")
        _ = try run(.after, components, on: context)
        XCTAssertEqual(tree(context), shown, "showing again finds the same elements")
    }

    /// The question asked before a placement is stored looks at the same page.
    func testTheAnchorCheckLooksAtThePageWithoutPlacedComponents() throws {
        let context = try page()
        let components = DesignPreviewComponents(styles: "", placed: [
            placed("a", "#features", .before, html: "<section>New</section>"),
            placed("b", "#features", .before, html: "<section>Newer</section>"),
            placed("c", "#main", .last, html: "<section>Last</section>")
        ])
        _ = try run(.after, components, on: context)
        let shown = "body[main#main[section#hero,placed{a},placed{b},section#features,placed{c}],footer#footer]"
        XCTAssertEqual(tree(context), shown)

        func matches(_ anchor: String) throws -> Int {
            let raw = try XCTUnwrap(context.evaluateScript(ComponentPlacementBridge.anchorCheckScript(anchor))?.toString())
            XCTAssertNil(context.exception)
            return try JSONDecoder().decode(ComponentPlacementBridge.AnchorReply.self, from: Data(raw.utf8)).matches
        }
        XCTAssertEqual(try matches("section:nth-of-type(2)"), 1, "the second section of the site's own page")
        XCTAssertEqual(try matches("section:nth-of-type(3)"), 0, "placed sections do not count")
        XCTAssertEqual(try matches("[data-ferro-placement]"), 0, "a placed component is not an anchor")
        XCTAssertEqual(try matches("!!"), -1)
        XCTAssertEqual(tree(context), shown, "the check leaves every placed component where it was")
    }

    func testWithoutComponentsThePageGetsTheTokensOnly() throws {
        let context = try page()
        let answer = try run(.after, .none, on: context)
        XCTAssertEqual(context.evaluateScript("styles[0].textContent")?.toString(), try sheet().css(pageIsLight: false))
        XCTAssertEqual(answer.placements, [])
        XCTAssertEqual(DesignPreviewComponents.none.css, "")
    }

    func testMarkupAndAnchorsStayInsideStrings() throws {
        let context = try page()
        let hostile = "</script><script>pwned = true</script>\"'); pwned = true;//\\\n\u{2028}"
        let components = DesignPreviewComponents(styles: "", placed: [placed("a", "#hero", .after, html: hostile), placed("b", hostile, .after)])
        let answer = try run(.after, components, on: context)
        XCTAssertEqual(context.objectForKeyedSubscript("pwned")?.toBool(), false)
        XCTAssertEqual(context.evaluateScript("hero.nextSibling.html")?.toString(), hostile)
        XCTAssertEqual(answer.placements.map(\.reason), ["", "selector"])
    }

    /// A site can draw its page again and drop what was placed. The page then asks for it back.
    func testThePageAsksAgainWhenAPlacedComponentIsGone() throws {
        let context = try page()
        let components = DesignPreviewComponents(styles: "", placed: [placed("a", "#hero", .after), placed("far", "#pricing", .after)])
        _ = try run(.after, components, on: context)
        XCTAssertEqual(context.evaluateScript("observers.length")?.toInt32(), 2, "one watcher for styles, one for placed components")
        func ask() -> Int32 { context.evaluateScript("observers[1].callback([]); runTimers(); posted.length")?.toInt32() ?? -1 }

        XCTAssertEqual(ask(), 0, "everything that has an anchor is in place")
        context.evaluateScript("hero.nextSibling.remove()")
        XCTAssertEqual(ask(), 1)
        XCTAssertEqual(context.evaluateScript("posted[0]")?.toString(), "components-changed")

        _ = try run(.before, components, on: context)
        XCTAssertEqual(ask(), 1, "Before places nothing, so nothing is missing")
    }

    /// A component that has no place yet is asked for when its anchor appears, and only then.
    func testThePageAsksWhenAnAnchorAppears() throws {
        let context = try page()
        let components = DesignPreviewComponents(styles: "", placed: [
            placed("a", "#features", .before, html: "<section>New</section>"),
            placed("shifted", "section:nth-of-type(3)", .after),
            placed("late", "#pricing", .after)
        ])
        let answer = try run(.after, components, on: context)
        XCTAssertEqual(answer.placements.map(\.reason), ["", "missing", "missing"])
        func ask() -> Int32 { context.evaluateScript("observers[1].callback([]); runTimers(); posted.length")?.toInt32() ?? -1 }

        XCTAssertEqual(ask(), 0, "the third section is the placed one; the site's page did not change")
        context.evaluateScript(#"main.appendChild(new El("section", "pricing"))"#)
        XCTAssertEqual(ask(), 1, "the site drew the element the last component waits for")
    }

    /// A site that removes a placed component every time would otherwise be asked for ever.
    func testThePageAsksAtMostTwentyTimesAMinute() throws {
        let context = try page()
        _ = try run(.after, DesignPreviewComponents(styles: "", placed: [placed("a", "#hero", .after)]), on: context)
        context.evaluateScript("hero.nextSibling.remove(); for (var i = 0; i < 30; i++) { observers[1].callback([]); runTimers(); }")
        XCTAssertEqual(context.evaluateScript("posted.length")?.toInt32(), 20)
    }

    // MARK: - Pages

    /// A placement belongs to the page it was made on. Another page of the site does not show
    /// it, even when its anchor finds an element there.
    func testAComponentShowsOnlyOnItsPage() throws {
        let context = try page()
        let components = DesignPreviewComponents(styles: "", placed: [
            placed("home", "#hero", .after, page: "/"),
            placed("pricing", "#hero", .before, page: "/pricing"),
            placed("everywhere", "#footer", .before)
        ])
        var answer = try run(.after, components, on: context)
        XCTAssertEqual(answer.page, "/")
        XCTAssertEqual(answer.placements.map(\.reason), ["", "page", ""])
        XCTAssertEqual(tree(context), "body[main#main[section#hero,placed{home},section#features],placed{everywhere},footer#footer]")

        context.evaluateScript(#"window.location.pathname = "/pricing/""#)
        answer = try run(.after, components, on: context)
        XCTAssertEqual(answer.page, "/pricing", "a slash at the end is the same page")
        XCTAssertEqual(answer.placements.map(\.reason), ["page", "", ""])
        XCTAssertEqual(tree(context), "body[main#main[placed{pricing},section#hero,section#features],placed{everywhere},footer#footer]")

        answer = try run(.before, components, on: context)
        XCTAssertEqual(answer.placements.map(\.reason), ["page", "", ""], "Before says what After would place on this page")
    }

    func testAPageIsNamedByItsPathAndItsHashRoute() throws {
        let context = try page()
        let text = LiveInspectBridge.jsString
        func name(_ path: String, _ hash: String = "") -> String {
            context.evaluateScript("""
            window.location = {pathname: \(text(path)), hash: \(text(hash))};
            (function() { \(DesignPreviewBridge.pageNameFunction) return pageName(); })()
            """)?.toString() ?? ""
        }
        XCTAssertEqual(name("/"), "/")
        XCTAssertEqual(name("/index.html"), "/")
        XCTAssertEqual(name("/docs/index.html"), "/docs")
        XCTAssertEqual(name("/docs/"), "/docs")
        XCTAssertEqual(name("/docs", "#install"), "/docs", "a link to a heading stays on the page")
        XCTAssertEqual(name("/", "#/pricing?plan=team"), "/#/pricing", "a site that keeps its pages in the hash")
        XCTAssertEqual(name("/app/", "#!/settings"), "/app#!/settings")
        XCTAssertEqual(name("/", "#/"), "/", "the first page has one name, with or without the hash")
        XCTAssertEqual(name("/", "#/pricing/"), "/#/pricing")
        XCTAssertNil(context.exception)
    }

    /// A site can show another page without loading one. The page then asks to be shown again.
    func testThePageAsksWhenTheSiteShowsAnotherPage() throws {
        let context = try page()
        let components = DesignPreviewComponents(styles: "", placed: [
            placed("home", "#hero", .after, page: "/"), placed("pricing", "#hero", .before, page: "/pricing")
        ])
        _ = try run(.after, components, on: context)
        func ask() -> Int32 { context.evaluateScript("observers[1].callback([]); runTimers(); posted.length")?.toInt32() ?? -1 }

        XCTAssertEqual(ask(), 0, "a component of another page is not waited for here")
        context.evaluateScript(#"window.location.pathname = "/pricing""#)
        XCTAssertEqual(ask(), 1)
        XCTAssertEqual(context.evaluateScript("posted[0]")?.toString(), "components-changed")

        _ = try run(.after, components, on: context)
        XCTAssertEqual(tree(context), "body[main#main[placed{pricing},section#hero,section#features],footer#footer]")
        XCTAssertEqual(ask(), 1, "the page on show is the page that was reported")

        _ = try run(.before, components, on: context)
        context.evaluateScript(#"window.location.pathname = "/""#)
        XCTAssertEqual(context.evaluateScript("listeners.popstate(); runTimers(); posted.length")?.toInt32(), 2, "Before follows the page too")
        XCTAssertNotNil(context.evaluateScript("listeners.hashchange")?.toObject())
    }

    func testAPlacementIsStoredWithThePageItWasMadeOn() async throws {
        let surface = agreeablePage(placed: [("pricing-card-1", true, "")], path: "/pricing")
        showPage(surface)
        await h.call(.dsUpsertComponent, cardArguments)

        let here = await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#hero"])
        XCTAssertFalse(here.isError, "\(here.body)")
        XCTAssertEqual(h.store.componentPlacements.first?.page, "/pricing")
        XCTAssertEqual(here.body["page"], "/pricing")
        XCTAssertTrue(surface.scripts.last?.contains(#"page: "/pricing""#) ?? false, surface.scripts.last ?? "")
        XCTAssertEqual(h.store.appDesigner.previewReport?.page, "/pricing")

        let everywhere = await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#footer", "every_page": true])
        XCTAssertFalse(everywhere.isError, "\(everywhere.body)")
        XCTAssertNil(h.store.componentPlacements.last?.page)
        XCTAssertEqual(everywhere.body["page"], .null)
        XCTAssertTrue(surface.scripts.last?.contains("page: null") ?? false, surface.scripts.last ?? "")
        XCTAssertEqual(h.store.persistence.loadProjects().first?.repos.first?.placements.map(\.page), ["/pricing", nil])
    }

    func testTheReportCountsTheComponentsOfThisPage() async throws {
        let surface = agreeablePage(placed: [("pricing-card-1", true, ""), ("pricing-card-2", false, "page")], path: "/")
        showPage(surface)
        await h.call(.dsUpsertComponent, cardArguments)
        await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#hero"])
        await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#footer"])
        h.store.projects[0].repos[0].placements[1].page = "/pricing"

        let synced = await h.store.syncDesignPreview()
        let report = try XCTUnwrap(synced)
        XCTAssertEqual(report.placements.map(\.outcome), [.placed, .otherPage])
        XCTAssertEqual(report.placementsHere.map(\.id), ["pricing-card-1"])
        XCTAssertTrue(report.summary.hasSuffix("adds 1 component"), report.summary)
        XCTAssertEqual(report.shortSummary.components(separatedBy: ", ").last, "1 added")
        XCTAssertEqual(report.placements[1].note(on: .after), "PricingCard is placed on /pricing, not on this page")
        XCTAssertNil(report.placements[1].problem, "a component of another page is not a fault of this one")

        let list = await h.call(.appComponentPlacements)
        XCTAssertEqual(list.body["page"], "/")
        let rows = list.body["placements"]?.arrayValue ?? []
        XCTAssertEqual(rows.map { $0["page"] }, ["/", "/pricing"])
        XCTAssertEqual(rows.map { $0["on_this_page"] }, [true, false])
        XCTAssertEqual(rows.last?["note"], "PricingCard is placed on /pricing, not on this page")
    }

    // MARK: - Placing

    func testPlacingAComponentStoresItAndShowsItOnAfter() async throws {
        let surface = agreeablePage(placed: [("pricing-card-1", true, "")])
        showPage(surface)
        h.store.appDesigner.previewSide = .before
        await h.call(.dsUpsertComponent, cardArguments)

        let res = await h.call(.appComponentPlace, [
            "component": "pricingcard", "anchor": "#hero", "values": .object(["title": "Pro"])
        ])
        XCTAssertFalse(res.isError, "\(res.body)")
        let placement = ComponentPlacement(id: "pricing-card-1", component: "PricingCard", anchor: "#hero", position: .after, values: ["title": "Pro"])
        XCTAssertEqual(h.store.componentPlacements, [placement])
        XCTAssertEqual(h.store.persistence.loadProjects().first?.repos.first?.placements, [placement])
        XCTAssertEqual(res.body["placement"]?["id"], "pricing-card-1")
        XCTAssertEqual(res.body["placed"], true)
        XCTAssertEqual(res.body["note"], "PricingCard is on the page, after #hero")
        XCTAssertEqual(h.store.appDesigner.previewSide, .after)

        let script = try XCTUnwrap(surface.scripts.last)
        let html = #"<article class="fd-pricing-card"><h3>Pro</h3><p>$12</p></article>"#
        XCTAssertTrue(script.contains("html: \(LiveInspectBridge.jsString(html))"), script)
        XCTAssertTrue(script.contains(".fd-pricing-card { background: var(--color-surface); }"), script)
        XCTAssertEqual(h.store.appDesigner.previewReport?.placements, [
            DesignPreviewPlacement(id: "pricing-card-1", component: "PricingCard", anchor: "#hero", position: .after, outcome: .placed)
        ])
    }

    func testASecondPlacementOfAComponentGetsTheNextNumber() async throws {
        showPage(agreeablePage())
        await h.call(.dsUpsertComponent, cardArguments)
        let first = await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#hero"])
        XCTAssertFalse(first.isError, "\(first.body)")
        let second = await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#footer", "position": "before"])
        XCTAssertFalse(second.isError, "\(second.body)")
        XCTAssertEqual(second.body["placement"]?["id"], "pricing-card-2")
        XCTAssertEqual(h.store.componentPlacements.map(\.position), [.after, .before])
    }

    func testPlacingIsRefusedWithAReasonAndStoresNothing() async throws {
        let surface = agreeablePage()
        showPage(surface)
        await h.call(.dsUpsertComponent, cardArguments)
        await h.call(.dsUpsertComponent, ["name": "Chip", "tier": "atom"])
        func refusal(_ arguments: [String: ToolValue]) async -> ToolValue? {
            let res = await h.call(.appComponentPlace, arguments)
            XCTAssertTrue(res.isError, "\(arguments)")
            return res.body["error"]
        }

        let unknown = await refusal(["component": "Nope", "anchor": "#hero"])
        XCTAssertEqual(unknown, "Nope is not a component of Ferro Core. It has PricingCard.")
        let bodiless = await refusal(["component": "Chip", "anchor": "#hero"])
        XCTAssertEqual(bodiless, "Chip has no markup yet. Give it markup and styles with ds_upsert_component.")
        let badValue = await refusal(["component": "PricingCard", "anchor": "#hero", "values": .object(["badge": "New"])])
        XCTAssertEqual(badValue, "invalid values: badge is not a property of PricingCard. It has title, price.")
        let badPosition = await refusal(["component": "PricingCard", "anchor": "#hero", "position": "under"])
        XCTAssertEqual(badPosition, "invalid position: 'under' is not one of before, after, first, last, replace")

        surface.replies[anchorCheck] = #"{"matches":0}"#
        let missing = await refusal(["component": "PricingCard", "anchor": "#pricing"])
        XCTAssertEqual(missing, "No element on the page matches #pricing. Find a selector with app_dom_probe.")
        surface.replies[anchorCheck] = #"{"matches":-1}"#
        let notASelector = await refusal(["component": "PricingCard", "anchor": "!!"])
        XCTAssertEqual(notASelector, "invalid anchor: '!!' is not a CSS selector")
        XCTAssertEqual(h.store.componentPlacements, [])
    }

    func testPlacingNeedsARunningPage() async throws {
        await h.call(.dsUpsertComponent, cardArguments)
        h.store.navigate(to: .appDesigner)
        h.store.selectedPreviewRepoFullName = repoName
        let res = await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#hero"])
        XCTAssertTrue(res.isError)
        XCTAssertEqual(h.store.componentPlacements, [])
    }

    func testPlacementsBelongToTheRepositoryOnScreen() async throws {
        showPage(agreeablePage())
        await h.call(.dsUpsertComponent, cardArguments)
        await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#hero"])
        h.store.selectedPreviewRepoFullName = "example-org/other"
        XCTAssertEqual(h.store.componentPlacements, [])
        XCTAssertEqual(h.store.designPreviewComponents.placed, [])
        h.store.selectedPreviewRepoFullName = repoName
        XCTAssertEqual(h.store.componentPlacements.map(\.id), ["pricing-card-1"])
    }

    // MARK: - Removing and listing

    func testRemovingAPlacementTakesItOffThePage() async throws {
        let surface = agreeablePage()
        showPage(surface)
        await h.call(.dsUpsertComponent, cardArguments)
        await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#hero"])
        await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#footer"])

        let one = await h.call(.appComponentRemove, ["placement": "pricing-card-1"])
        XCTAssertFalse(one.isError, "\(one.body)")
        XCTAssertEqual(one.body["removed"], ["pricing-card-1"])
        XCTAssertEqual(h.store.componentPlacements.map(\.id), ["pricing-card-2"])
        XCTAssertFalse(surface.scripts.last?.contains("pricing-card-1") ?? true)

        let unknown = await h.call(.appComponentRemove, ["placement": "pricing-card-9"])
        XCTAssertEqual(unknown.body["error"], "placement not found: pricing-card-9")
        let neither = await h.call(.appComponentRemove, [:])
        XCTAssertEqual(neither.body["error"], "missing required argument: placement or all")

        // Removing every placement needs the person's agreement: UnrestrictedApprovalTests.
        let all = await h.call(.appComponentRemove, ["all": true], confirmed: true)
        XCTAssertEqual(all.body["removed"], ["pricing-card-2"])
        XCTAssertEqual(h.store.componentPlacements, [])
        XCTAssertNil(h.store.persistence.loadProjects().first?.repos.first?.componentPlacements)
    }

    func testListingShowsWhatIsPlacedAndWhatCanBePlaced() async throws {
        showPage(agreeablePage(placed: [("pricing-card-1", false, "missing")]))
        await h.call(.dsUpsertComponent, cardArguments)
        await h.call(.dsUpsertComponent, ["name": "Chip", "tier": "atom"])
        await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#hero"])
        let list = await h.call(.appComponentPlacements)
        XCTAssertFalse(list.isError, "\(list.body)")
        XCTAssertEqual(list.body["placements"]?.arrayValue?.count, 1)
        XCTAssertEqual(list.body["placements"]?.arrayValue?.first?["note"], "Nothing on this page matches #hero, so PricingCard is not shown")
        XCTAssertEqual(list.body["placements"]?.arrayValue?.first?["placed"], false)
        XCTAssertEqual(list.body["components"], .array([
            .object(["name": "PricingCard", "tier": "molecule", "properties": ["title", "price"]])
        ]))
    }

    /// A component deleted from the design system cannot be drawn any more. Its placement says so.
    func testADeletedComponentLeavesItsPlacementUnshown() async throws {
        let surface = agreeablePage()
        showPage(surface)
        await h.call(.dsUpsertComponent, cardArguments)
        await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#hero"])
        h.store.deleteComponent(named: "PricingCard", in: "ferro-core")
        XCTAssertEqual(h.store.designPreviewComponents, .none)
        let report = await h.store.syncDesignPreview()
        XCTAssertEqual(report?.placements.map(\.outcome), [.noComponent])
        XCTAssertEqual(report?.placements.first?.note(on: .after), "PricingCard is no longer a component with markup in the design system")
    }

    /// Before shows the site untouched, so a note there says what After shows.
    func testAPlacementNoteFitsTheSideOnShow() async throws {
        let placed = DesignPreviewPlacement(id: "card-1", component: "Card", anchor: "#main", position: .first, outcome: .placed)
        XCTAssertEqual(placed.note(on: .after), "Card is on the page, at the start of #main")
        XCTAssertEqual(placed.note(on: .before), "After shows Card at the start of #main")
        let missing = DesignPreviewPlacement(id: "card-1", component: "Card", anchor: "#main", position: .replace, outcome: .anchorMissing)
        XCTAssertEqual(missing.note(on: .before), "Nothing on this page matches #main, so Card is not shown")

        let surface = agreeablePage(placed: [("pricing-card-1", true, "")])
        showPage(surface)
        await h.call(.dsUpsertComponent, cardArguments)
        await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#hero", "position": "replace"])
        let before = await h.call(.appDesignPreviewSet, ["side": "before"])
        XCTAssertEqual(before.body["design_preview"]?["components"]?.arrayValue?.first?["note"], "After shows PricingCard in place of #hero")
        let list = await h.call(.appComponentPlacements)
        XCTAssertEqual(list.body["placements"]?.arrayValue?.first?["note"], "After shows PricingCard in place of #hero")
    }

    // MARK: - What the bar and the assistant say

    func testTheReportCountsPlacedComponents() {
        func report(_ side: DesignPreviewSide, changes: Int, _ outcomes: [DesignPreviewPlacement.Outcome], uses: Bool = true) -> DesignPreviewReport {
            DesignPreviewReport(
                side: side, systemName: "Ferro Web", systemVersion: "1.1.0", pageIsLight: false, propertyCount: 3,
                changes: (0..<changes).map { DesignPreviewChange(name: "--c\($0)", before: uses ? "#111111" : "", after: "#222222") }
                    + (uses ? [] : (changes..<3).map { DesignPreviewChange(name: "--c\($0)", before: "", after: "#222222") }),
                skippedPropertyNames: [],
                placements: outcomes.enumerated().map {
                    DesignPreviewPlacement(id: "card-\($0.offset)", component: "Card", anchor: "#hero", position: .after, outcome: $0.element)
                })
        }
        XCTAssertEqual(report(.after, changes: 2, []).summary, "Ferro Web v1.1.0 changes 2 properties")
        XCTAssertEqual(report(.after, changes: 2, [.placed]).summary, "Ferro Web v1.1.0 changes 2 properties and adds 1 component")
        XCTAssertEqual(report(.after, changes: 0, [.placed, .placed]).summary, "Ferro Web v1.1.0 matches the site and adds 2 components")
        XCTAssertEqual(report(.after, changes: 0, [.placed, .anchorMissing]).summary, "Ferro Web v1.1.0 matches the site and adds 1 of 2 components")
        XCTAssertEqual(report(.before, changes: 0, [.placed]).summary, "The site as it runs now. After adds 1 component")
        XCTAssertEqual(report(.before, changes: 2, [.placed]).summary, "The site as it runs now. After changes 2 properties and adds 1 component")
        XCTAssertEqual(report(.after, changes: 0, [.placed], uses: false).summary, "Ferro Web adds 1 component. This site does not use its properties")
        XCTAssertEqual(report(.after, changes: 0, [.placed]).shortSummary, "1 added")
        XCTAssertEqual(report(.after, changes: 2, [.placed]).shortSummary, "2 changed, 1 added")
        XCTAssertEqual(report(.after, changes: 2, []).shortSummary, "2 changed")
    }

    func testTheAssistantIsToldHowToAddToThePage() {
        let scope = AssistantDesignScope(systemID: "ferro-web", systemName: "Ferro Web", repositoryName: repoName, repositoryPath: "/work/site")
        XCTAssertTrue(scope.instruction.contains(
            "To add something to the page, save it as a component with ds_upsert_component (markup, styles, properties), then put it on the page with app_component_place."), scope.instruction)
        XCTAssertTrue(scope.instruction.contains("A placed component shows on the After side only. The repository does not change."), scope.instruction)
        XCTAssertTrue(scope.instruction.contains(
            "It belongs to the page on show when it is placed. Pass every_page=true to show it on every page of the site."), scope.instruction)
        XCTAssertTrue(scope.instruction.contains(
            "A component's root element has the class fd- plus its name in kebab-case (QuoteBand gives fd-quote-band), and every selector in its styles starts with that class."), scope.instruction)
        XCTAssertTrue(scope.instruction.contains(
            "Text that differs from one use to the next is a property: {{name}} in the markup, listed in properties with an example."), scope.instruction)
    }

    // MARK: - Stored form

    func testARepositorySavedBeforePlacementsStillLoads() throws {
        let old = #"{"fullName":"a/b","platformTarget":"web-react","syncPath":"tokens.css","syncStatus":"Synced","syncMode":"pr"}"#
        let loaded = try JSONDecoder().decode(LinkedRepo.self, from: Data(old.utf8))
        XCTAssertEqual(loaded.placements, [])
        var repo = loaded
        repo.placements = [ComponentPlacement(id: "card-1", component: "Card", anchor: "#hero", position: .replace, values: [:])]
        XCTAssertEqual(try JSONDecoder().decode(LinkedRepo.self, from: JSONEncoder().encode(repo)).placements, repo.placements)
        repo.placements = []
        XCTAssertNil(repo.componentPlacements, "a repository without placements is stored as before")
    }

    func testAPlacementSavedBeforePagesShowsOnEveryPage() throws {
        let old = ##"{"id":"card-1","component":"Card","anchor":"#hero","position":"after","values":{}}"##
        let loaded = try JSONDecoder().decode(ComponentPlacement.self, from: Data(old.utf8))
        XCTAssertNil(loaded.page)
        let stored = String(decoding: try JSONEncoder().encode(loaded), as: UTF8.self)
        XCTAssertFalse(stored.contains("page"), "a placement for every page is stored as before: \(stored)")
        var here = loaded
        here.page = "/pricing"
        XCTAssertEqual(try JSONDecoder().decode(ComponentPlacement.self, from: JSONEncoder().encode(here)), here)
    }
}
