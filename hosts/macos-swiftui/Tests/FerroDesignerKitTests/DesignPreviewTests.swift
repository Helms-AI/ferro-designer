import XCTest
import JavaScriptCore
@testable import FerroDesignerKit

/// App Designer shows a running page two ways: Before, the site as it is, and After, the same
/// page with the project's design system applied.
@MainActor
final class DesignPreviewTests: XCTestCase {
    private var h: ToolHarness!
    private let repoName = "example-org/sample"

    override func setUp() async throws {
        h = try ToolHarness()
        let repoURL = h.root.appendingPathComponent("clone", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try "<html><body>Hi</body></html>".write(
            to: repoURL.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        h.store.projects[0].repos = [
            LinkedRepo(fullName: repoName, platformTarget: "web-react", syncPath: "tokens.css", localPath: repoURL.path)
        ]
        h.store.appDesigner.surfaceTimeout = 0.2
    }

    override func tearDown() async throws {
        h.store.stopLiveRepoPreviewSync()
        h.cleanUp()
    }

    private func showPage(_ surface: FakePreviewSurface) {
        h.store.navigate(to: .appDesigner)
        h.store.selectedPreviewRepoFullName = repoName
        h.store.liveRepoURL = URL(string: "http://localhost:5173/")
        h.store.liveRepoState = .running(url: h.store.liveRepoURL, pid: nil, command: "npm run dev")
        h.store.appDesigner.surface = surface
    }

    private func system() throws -> DesignSystemModel { try XCTUnwrap(h.store.projectDesignSystem) }

    /// What a page answers: its colour mode, and each property's value before and after.
    private func reply(light: Bool = false, _ changes: [(String, String, String)] = []) -> String {
        let rows = changes.map { #"{"name":"\#($0.0)","before":"\#($0.1)","after":"\#($0.2)"}"# }.joined(separator: ",")
        return #"{"light":\#(light),"changes":[\#(rows)]}"#
    }

    // MARK: - The stylesheet

    /// A site may switch themes with an attribute, with a class, or not at all. After covers all three.
    func testStylesheetReachesSitesWithAThemeAttributeAClassOrNeither() throws {
        let ds = try system()
        let sheet = DesignPreviewStylesheet(designSystem: ds)
        let dark = ds.cssTokenValues(lightMode: false)
        let light = ds.cssTokenValues(lightMode: true)
        let differing = try XCTUnwrap(dark.first { item in light.contains { $0.name == item.name && $0.value != item.value } })
        let lightValue = try XCTUnwrap(light.first { $0.name == differing.name }).value

        let onDarkPage = sheet.css(pageIsLight: false)
        let blocks = onDarkPage.components(separatedBy: "}\n")
        XCTAssertEqual(blocks.count, 4, "three rule blocks and the end of the text")
        XCTAssertTrue(blocks[0].contains("html:root {"))
        XCTAssertTrue(blocks[0].contains("\(differing.name): \(differing.value);"), "a page with no theme switch gets the mode it shows")
        XCTAssertTrue(blocks[1].hasPrefix(#"html:root[data-theme="dark"], html:root.dark {"#))
        XCTAssertTrue(blocks[1].contains("\(differing.name): \(differing.value);"))
        XCTAssertTrue(blocks[2].hasPrefix(#"html:root[data-theme="light"], html:root.light {"#))
        XCTAssertTrue(blocks[2].contains("\(differing.name): \(lightValue);"))

        let onLightPage = sheet.css(pageIsLight: true).components(separatedBy: "}\n")
        XCTAssertTrue(onLightPage[0].contains("\(differing.name): \(lightValue);"))
        XCTAssertEqual(sheet.propertyNames, dark.map(\.name))
    }

    /// A value that could close the rule block would let a token add rules of its own.
    func testAValueThatCouldEndTheRuleIsLeftOutAndNamed() throws {
        var ds = try system()
        ds.tokens.append(DesignToken(tier: .primitive, name: "color.trap", dtcgType: "color", value: "red; } body { display: none"))
        ds.name = "Trap */ body { display: none } /*"
        let sheet = DesignPreviewStylesheet(designSystem: ds)
        XCTAssertEqual(sheet.skippedPropertyNames, ["--color-trap"])
        XCTAssertFalse(sheet.propertyNames.contains("--color-trap"))
        let css = sheet.css(pageIsLight: false)
        XCTAssertFalse(css.contains("display: none"))
        XCTAssertEqual(css.components(separatedBy: "*/").count, 2, "the system's name cannot end the comment early")
    }

    // MARK: - The script on a page

    /// A small page: custom properties come from the site until a preview stylesheet is added.
    private func page(theme: String? = nil, classes: [String] = [], background: String = "rgb(11, 13, 18)",
                      site: [String: String], after: [String: String]) throws -> JSContext {
        let context = try XCTUnwrap(JSContext())
        context.setObject(site, forKeyedSubscript: "site" as NSString)
        context.setObject(after, forKeyedSubscript: "after" as NSString)
        context.setObject(theme as Any, forKeyedSubscript: "theme" as NSString)
        context.setObject(classes, forKeyedSubscript: "classes" as NSString)
        context.setObject(background, forKeyedSubscript: "background" as NSString)
        context.evaluateScript("""
        var pwned = false, styles = [];
        function getComputedStyle() {
          return {
            backgroundColor: background,
            getPropertyValue: function(name) { return (styles.length ? after[name] : site[name]) || ""; }
          };
        }
        var window = {matchMedia: function() { return {matches: false}; }};
        var document = {
          documentElement: {
            getAttribute: function(name) { return name === "data-theme" ? theme : null; },
            classList: {contains: function(name) { return classes.indexOf(name) >= 0; }}
          },
          body: {},
          head: {appendChild: function(el) { styles.push(el); }},
          createElement: function() {
            return {id: "", textContent: "", remove: function() { styles.splice(styles.indexOf(this), 1); }};
          },
          getElementById: function(id) {
            for (var i = 0; i < styles.length; i++) { if (styles[i].id === id) return styles[i]; }
            return null;
          }
        };
        """)
        return context
    }

    private func styles(_ context: JSContext) -> [[String: String]] {
        (context.evaluateScript("styles.map(function(s) { return {id: s.id, text: s.textContent}; })")?.toArray() as? [[String: String]]) ?? []
    }

    private func run(_ side: DesignPreviewSide, sheet: DesignPreviewStylesheet, on context: JSContext) throws -> DesignPreviewBridge.Reply {
        let raw = try XCTUnwrap(context.evaluateScript(DesignPreviewBridge.showScript(sheet, side: side))?.toString())
        XCTAssertNil(context.exception)
        return try JSONDecoder().decode(DesignPreviewBridge.Reply.self, from: Data(raw.utf8))
    }

    func testAfterAddsOneStylesheetAndReportsWhatItChanges() throws {
        let sheet = DesignPreviewStylesheet(designSystem: try system())
        let names = Array(sheet.propertyNames.prefix(3))
        // The site has the first property with another value, the second with the same value
        // written another way, and does not define the third.
        let context = try page(
            site: [names[0]: "#FFF", names[1]: "8px"],
            after: [names[0]: "#000000", names[1]: " 8px ", names[2]: "4px"])

        var answer = try run(.after, sheet: sheet, on: context)
        XCTAssertFalse(answer.light)
        XCTAssertEqual(answer.changes, [
            DesignPreviewChange(name: names[0], before: "#ffffff", after: "#000000"),
            DesignPreviewChange(name: names[2], before: "", after: "4px")
        ])
        XCTAssertEqual(styles(context), [["id": DesignPreviewBridge.styleElementID, "text": sheet.css(pageIsLight: false)]])

        // Showing After again replaces the stylesheet and still compares with the site's own values.
        answer = try run(.after, sheet: sheet, on: context)
        XCTAssertEqual(styles(context).count, 1)
        XCTAssertEqual(answer.changes.count, 2)
    }

    func testBeforeTakesTheStylesheetAwayButStillReportsWhatAfterWouldChange() throws {
        let sheet = DesignPreviewStylesheet(designSystem: try system())
        let name = try XCTUnwrap(sheet.propertyNames.first)
        let context = try page(site: [name: "#111111"], after: [name: "#222222"])
        _ = try run(.after, sheet: sheet, on: context)
        let answer = try run(.before, sheet: sheet, on: context)
        XCTAssertTrue(styles(context).isEmpty)
        XCTAssertEqual(answer.changes, [DesignPreviewChange(name: name, before: "#111111", after: "#222222")])
    }

    /// The page's own mode decides which values a site without a theme switch gets.
    func testThePageModeComesFromItsThemeThenItsClassThenItsBackground() throws {
        let sheet = DesignPreviewStylesheet(designSystem: try system())
        let cases: [(theme: String?, classes: [String], background: String, light: Bool)] = [
            ("light", ["dark"], "rgb(0, 0, 0)", true),
            ("dark", [], "rgb(255, 255, 255)", false),
            (nil, ["light"], "rgb(0, 0, 0)", true),
            (nil, ["dark"], "rgb(255, 255, 255)", false),
            (nil, [], "rgb(250, 250, 250)", true),
            (nil, [], "rgb(11, 13, 18)", false),
            (nil, [], "rgba(0, 0, 0, 0)", false)
        ]
        for item in cases {
            let context = try page(theme: item.theme, classes: item.classes, background: item.background, site: [:], after: [:])
            let answer = try run(.after, sheet: sheet, on: context)
            XCTAssertEqual(answer.light, item.light, "\(item)")
            XCTAssertEqual(styles(context).first?["text"], sheet.css(pageIsLight: item.light), "\(item)")
        }
    }

    func testTheScriptKeepsHostileTextInsideStrings() throws {
        var ds = try system()
        ds.name = "a\"'); pwned = true;//\\\n\u{2028}</script>"
        let sheet = DesignPreviewStylesheet(designSystem: ds)
        let context = try page(site: [:], after: [:])
        _ = try run(.after, sheet: sheet, on: context)
        XCTAssertEqual(context.objectForKeyedSubscript("pwned")?.toBool(), false)
        XCTAssertEqual(styles(context).first?["text"], sheet.css(pageIsLight: false))
    }

    // MARK: - A page whose styles change later

    /// Adds what a browser has and the small page does not: a mutation observer, timers and the
    /// app's message port.
    private func watchablePage() throws -> JSContext {
        let context = try page(site: [:], after: [:])
        context.evaluateScript("""
        var observers = [], timers = [], posted = [];
        function MutationObserver(callback) { this.callback = callback; this.watched = []; observers.push(this); }
        MutationObserver.prototype.observe = function(target, options) { this.watched.push({target: target, options: options}); };
        function setTimeout(callback) { timers.push(callback); return timers.length; }
        function clearTimeout(handle) { if (handle) timers[handle - 1] = null; }
        function runTimers() { var due = timers; timers = []; due.forEach(function(t) { if (t) t(); }); }
        window.webkit = {messageHandlers: {\(DesignPreviewBridge.messageHandlerName): {postMessage: function(m) { posted.push(m); }}}};
        function report(records) { observers[0].callback(records); runTimers(); return posted.length; }
        var own = {id: "\(DesignPreviewBridge.styleElementID)", nodeName: "STYLE"};
        var siteStyle = {id: "", nodeName: "STYLE"};
        """)
        XCTAssertNil(context.exception)
        return context
    }

    private func posts(_ context: JSContext, after records: String) -> Int32 {
        let count = context.evaluateScript("report(\(records))")?.toInt32() ?? -1
        XCTAssertNil(context.exception, records)
        return count
    }

    /// A dev server adds the site's styles after the page has loaded. The first comparison is
    /// too early, so the page says when its styles change and the app compares again.
    func testThePageSaysWhenItsOwnStylesChange() throws {
        let sheet = DesignPreviewStylesheet(designSystem: try system())
        let context = try watchablePage()
        _ = try run(.after, sheet: sheet, on: context)
        _ = try run(.after, sheet: sheet, on: context)
        XCTAssertEqual(context.evaluateScript("observers.length")?.toInt32(), 2, "one watcher for styles and one for placed components, however often a side is shown")
        XCTAssertEqual(context.evaluateScript("observers[0].watched.length")?.toInt32(), 3, "the root, the head and the body")

        XCTAssertEqual(posts(context, after: "[{target: document.head, addedNodes: [siteStyle], removedNodes: []}]"), 1, "a new stylesheet")
        XCTAssertEqual(posts(context, after: "[{target: document.documentElement, type: 'attributes', addedNodes: [], removedNodes: []}]"), 2, "a theme switch")
        XCTAssertEqual(posts(context, after: "[{target: {nodeName: '#text', parentNode: siteStyle}, addedNodes: [], removedNodes: []}]"), 3, "a hot reload rewrites a stylesheet")
        XCTAssertEqual(context.evaluateScript("posted[0]")?.toString(), "styles-changed")
    }

    /// The preview adds and removes its own stylesheet. Reporting that would compare for ever.
    func testThePageStaysQuietAboutThePreviewsOwnStylesheetAndOtherNodes() throws {
        let sheet = DesignPreviewStylesheet(designSystem: try system())
        let context = try watchablePage()
        _ = try run(.after, sheet: sheet, on: context)
        XCTAssertEqual(posts(context, after: "[{target: document.head, addedNodes: [own], removedNodes: []}]"), 0)
        XCTAssertEqual(posts(context, after: "[{target: document.head, addedNodes: [], removedNodes: [own]}]"), 0)
        XCTAssertEqual(posts(context, after: "[{target: own, addedNodes: [{nodeName: '#text'}], removedNodes: []}]"), 0)
        XCTAssertEqual(posts(context, after: "[{target: document.head, addedNodes: [{id: '', nodeName: 'TITLE'}], removedNodes: []}]"), 0, "a page that updates its title is not restyled")
    }

    /// Many changes in one burst ask for one comparison.
    func testABurstOfStyleChangesAsksOnce() throws {
        let sheet = DesignPreviewStylesheet(designSystem: try system())
        let context = try watchablePage()
        _ = try run(.after, sheet: sheet, on: context)
        context.evaluateScript("""
        for (var i = 0; i < 5; i++) observers[0].callback([{target: document.head, addedNodes: [siteStyle], removedNodes: []}]);
        runTimers();
        """)
        XCTAssertEqual(context.evaluateScript("posted.length")?.toInt32(), 1)
    }

    // MARK: - The store

    func testAfterIsTheSideAPageOpensOn() async throws {
        let surface = FakePreviewSurface()
        let name = try XCTUnwrap(DesignPreviewStylesheet(designSystem: try system()).propertyNames.first)
        surface.replies = [DesignPreviewBridge.styleElementID: reply([(name, "#111111", "#222222")])]
        showPage(surface)
        XCTAssertEqual(h.store.appDesigner.previewSide, .after)

        let report = await h.store.syncDesignPreview()
        XCTAssertEqual(surface.scripts.count, 1)
        XCTAssertTrue(surface.scripts[0].contains(#""after""#))
        let ds = try system()
        XCTAssertEqual(report, DesignPreviewReport(
            side: .after, systemName: ds.name, systemVersion: ds.version, pageIsLight: false,
            propertyCount: DesignPreviewStylesheet(designSystem: ds).propertyNames.count,
            changes: [DesignPreviewChange(name: name, before: "#111111", after: "#222222")], skippedPropertyNames: []))
        XCTAssertEqual(h.store.appDesigner.previewReport, report)
        XCTAssertNil(h.store.appDesigner.previewError)
    }

    func testChoosingBeforeShowsTheSiteAsItIs() async throws {
        let surface = FakePreviewSurface()
        surface.replies = [DesignPreviewBridge.styleElementID: reply()]
        showPage(surface)
        let report = try await h.store.setDesignPreviewSide(.before)
        XCTAssertEqual(report.side, .before)
        XCTAssertEqual(h.store.appDesigner.previewSide, .before)
        XCTAssertTrue(surface.scripts.last?.contains(#""before""#) ?? false)
    }

    func testAChangeToTheDesignSystemReachesThePage() async throws {
        let surface = FakePreviewSurface()
        surface.replies = [DesignPreviewBridge.styleElementID: reply()]
        showPage(surface)
        let before = try XCTUnwrap(h.store.designPreviewStylesheet)
        let res = await h.call(.dsUpdateToken, ["name": "color.accent", "dark_value": "#12ab34", "light_value": "#56cd78"])
        XCTAssertFalse(res.isError)
        XCTAssertNotEqual(h.store.designPreviewStylesheet, before, "the view sends the page a new stylesheet when this changes")
        await h.store.syncDesignPreview()
        XCTAssertTrue(surface.scripts.last?.contains("#12ab34") ?? false)
        XCTAssertTrue(surface.scripts.last?.contains("#56cd78") ?? false)
    }

    /// The comparison is with the project's system, whichever system is open in the title bar.
    func testAfterUsesTheProjectsSystemNotTheOpenOne() async throws {
        var other = DesignSystemModel.ferroCoreDefault()
        other.id = "other"
        other.name = "Other System"
        other.tokens.append(DesignToken(tier: .primitive, name: "color.other.only", dtcgType: "color", value: "#00aa55"))
        _ = try h.store.persistence.saveDesignSystem(other)
        h.store.loadPersistedState()
        h.store.selectDesignSystem(id: "other")
        XCTAssertEqual(h.store.activeDesignSystem?.id, "other")

        let sheet = try XCTUnwrap(h.store.designPreviewStylesheet)
        XCTAssertEqual(sheet.systemName, try system().name)
        XCTAssertFalse(sheet.propertyNames.contains("--color-other-only"))
    }

    func testWithoutALoadedPageNothingIsSent() async throws {
        let surface = FakePreviewSurface()
        showPage(surface)
        surface.isPageLoaded = false
        let waiting = await h.store.syncDesignPreview()
        XCTAssertNil(waiting)
        h.store.liveRepoURL = nil
        surface.isPageLoaded = true
        let stopped = await h.store.syncDesignPreview()
        XCTAssertNil(stopped)
        XCTAssertTrue(surface.scripts.isEmpty)
        XCTAssertNil(h.store.appDesigner.previewError, "no page is not a failure")

        do {
            _ = try await h.store.setDesignPreviewSide(.before)
            XCTFail("a tool that asks for a side needs a running page")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("no page is running"), error.localizedDescription)
        }
    }

    func testAnUnreadableAnswerIsShownAsAnError() async throws {
        let surface = FakePreviewSurface()
        showPage(surface)
        let first = await h.store.syncDesignPreview()
        XCTAssertNil(first)
        XCTAssertEqual(h.store.appDesigner.previewError, "The page gave no comparison. Reload it and choose a side again.")
        XCTAssertNil(h.store.appDesigner.previewReport)

        surface.replies = [DesignPreviewBridge.styleElementID: reply()]
        let second = await h.store.syncDesignPreview()
        XCTAssertNotNil(second)
        XCTAssertNil(h.store.appDesigner.previewError, "a good answer clears the error")
    }

    func testStoppingThePreviewForgetsTheComparison() async throws {
        let surface = FakePreviewSurface()
        surface.replies = [DesignPreviewBridge.styleElementID: reply()]
        showPage(surface)
        await h.store.syncDesignPreview()
        XCTAssertNotNil(h.store.appDesigner.previewReport)
        h.store.stopAppPreview()
        XCTAssertNil(h.store.appDesigner.previewReport)
    }

    // MARK: - What the person reads

    func testTheSummarySaysWhatAfterChanges() {
        func report(_ side: DesignPreviewSide, changes: [DesignPreviewChange]) -> DesignPreviewReport {
            DesignPreviewReport(side: side, systemName: "Ferro Web", systemVersion: "1.1.0", pageIsLight: false,
                                propertyCount: 54, changes: changes, skippedPropertyNames: [])
        }
        let changed = DesignPreviewChange(name: "--color-accent", before: "#111111", after: "#222222")
        let other = DesignPreviewChange(name: "--color-canvas", before: "#000000", after: "#0b0d12")
        let added = DesignPreviewChange(name: "--color-new", before: "", after: "#333333")

        XCTAssertEqual(report(.after, changes: [changed, other, added]).summary, "Ferro Web v1.1.0 changes 2 properties")
        XCTAssertEqual(report(.after, changes: [changed, added]).summary, "Ferro Web v1.1.0 changes 1 property")
        XCTAssertEqual(report(.after, changes: [added]).summary, "Ferro Web v1.1.0 matches the site")
        XCTAssertEqual(report(.after, changes: []).summary, "Ferro Web v1.1.0 matches the site")
        XCTAssertEqual(report(.before, changes: [changed, other]).summary, "The site as it runs now. After changes 2 properties")
        XCTAssertEqual(report(.before, changes: []).summary, "The site as it runs now")
        XCTAssertEqual(report(.after, changes: [changed, other]).shortSummary, "2 changed")
        XCTAssertEqual(report(.after, changes: []).shortSummary, "No changes")
    }

    /// A site that defines none of the system's properties looks the same on both sides.
    func testASiteThatDoesNotUseTheSystemsPropertiesIsNamed() {
        let all = (1...3).map { DesignPreviewChange(name: "--p\($0)", before: "", after: "x") }
        let report = DesignPreviewReport(side: .after, systemName: "Ferro Web", systemVersion: "1.1.0", pageIsLight: false,
                                         propertyCount: 3, changes: all, skippedPropertyNames: [])
        XCTAssertFalse(report.siteUsesTheSystem)
        XCTAssertEqual(report.summary, "This site does not use Ferro Web's properties, so both sides look the same")
        XCTAssertEqual(report.shortSummary, "Not used")
    }

    // MARK: - The tool

    func testTheToolChoosesASideAndReportsTheComparison() async throws {
        let surface = FakePreviewSurface()
        let name = try XCTUnwrap(DesignPreviewStylesheet(designSystem: try system()).propertyNames.first)
        surface.replies = [DesignPreviewBridge.styleElementID: reply(light: true, [(name, "#111111", "#222222")])]
        showPage(surface)

        var res = await h.call(.appDesignPreviewSet, ["side": "before"])
        XCTAssertFalse(res.isError, res.body["error"]?.textValue ?? "")
        let preview = try XCTUnwrap(res.body["design_preview"])
        XCTAssertEqual(preview["side"]?.textValue, "before")
        XCTAssertEqual(preview["system"]?.textValue, try system().name)
        XCTAssertEqual(preview["page_mode"]?.textValue, "light")
        XCTAssertEqual(preview["changed"]?.arrayValue?.first?["name"]?.textValue, name)
        XCTAssertEqual(h.store.appDesigner.previewSide, .before)

        res = await h.call(.appDesignPreviewSet, ["side": "sideways"])
        XCTAssertTrue(res.isError)
        res = await h.call(.appDesignPreviewSet)
        XCTAssertTrue(res.isError, "a side is required")

        let status = await h.call(.appPreviewStatus)
        XCTAssertEqual(status.body["design_preview"]?["side"]?.textValue, "before")
    }
}
