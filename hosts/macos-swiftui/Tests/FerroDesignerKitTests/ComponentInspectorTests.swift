import XCTest
import JavaScriptCore
@testable import FerroDesignerKit

/// The inspector's Components tab: what is placed on the page, what can be placed, and
/// placing next to the element the person picked.
@MainActor
final class ComponentInspectorTests: XCTestCase {
    private var h: ToolHarness!
    private var shownPage: FakePreviewSurface?
    private let repoName = "example-org/sample"

    private let cardArguments: [String: ToolValue] = [
        "name": "PricingCard", "tier": "molecule",
        "markup": #"<article class="fd-pricing-card"><h3>{{title}}</h3></article>"#,
        "styles": ".fd-pricing-card { background: var(--color-surface); }",
        "properties": .array([.object(["name": "title", "example": "Team"])])
    ]

    override func setUp() async throws {
        h = try ToolHarness()
        let repoURL = h.root.appendingPathComponent("clone", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        h.store.projects[0].repos = [
            LinkedRepo(fullName: repoName, platformTarget: "web-react", syncPath: "tokens.css", localPath: repoURL.path)
        ]
        h.store.appDesigner.surfaceTimeout = 0.2
    }

    override func tearDown() async throws {
        h.store.stopLiveRepoPreviewSync()
        h.cleanUp()
    }

    /// `path` is the page the site says it shows.
    private func showPage(placed: [(String, Bool, String)] = [], path: String? = "/") {
        let surface = FakePreviewSurface()
        let rows = placed.map { #"{"id":"\#($0.0)","placed":\#($0.1),"reason":"\#($0.2)"}"# }.joined(separator: ",")
        let page = path.map { #","page":"\#($0)""# } ?? ""
        surface.replies = [
            ComponentPlacementBridge.anchorCheckMarker: #"{"matches":1\#(page)}"#,
            DesignPreviewBridge.styleElementID: #"{"light":false,"changes":[],"placements":[\#(rows)]\#(page)}"#
        ]
        shownPage = surface
        h.store.navigate(to: .appDesigner)
        h.store.selectedPreviewRepoFullName = repoName
        h.store.liveRepoURL = URL(string: "http://localhost:5173/")
        h.store.liveRepoState = .running(url: h.store.liveRepoURL, pid: nil, command: "npm run dev")
        h.store.appDesigner.surface = surface
    }

    private func pick(path: String) throws {
        try h.store.recordInspectedElement(#"{"selector":"p.lead","tag":"p","text":"Hello","path":"\#(path)"}"#)
    }

    // MARK: - The tab

    func testTheInspectorHasAComponentsTab() async {
        XCTAssertEqual(AppInspectorTab.allCases.map(\.label), ["Drift", "Critique", "Inspect", "Components"])
        showPage()
        let res = await h.call(.appInspectorSet, ["tab": "components"])
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(h.store.appDesigner.inspectorTab, .components)
    }

    /// On this tab a pick chooses where a component goes, so the tab stays in front.
    func testPickingKeepsTheComponentsTabInFront() throws {
        showPage()
        h.store.appDesigner.showInspector(.components)
        XCTAssertEqual(h.store.appDesigner.pickingTab, .components)
        h.store.setLiveInspectMode(true)
        XCTAssertEqual(h.store.appDesigner.inspectorTab, .components)
        try pick(path: "#lead")
        XCTAssertEqual(h.store.appDesigner.inspectorTab, .components)

        h.store.appDesigner.showInspector(.drift)
        XCTAssertEqual(h.store.appDesigner.pickingTab, .inspect)
        try pick(path: "#lead")
        XCTAssertEqual(h.store.appDesigner.inspectorTab, .inspect, "from any other tab a pick shows the element's styles")
    }

    func testEachPositionHasALabelForAMenu() {
        XCTAssertEqual(ComponentPlacementPosition.allCases.map(\.label), [
            "Before it", "After it", "Inside, at the start", "Inside, at the end", "In its place"
        ])
    }

    // MARK: - The path of a picked element

    /// A small tree: `html > body > div#root > main > [section, section > [p, p#lead, p]]`.
    private func tree() throws -> JSContext {
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript("""
        function El(tag, id, parent) {
          this.tagName = tag.toUpperCase(); this.id = id || ""; this.parentElement = parent || null; this.children = [];
          this.nodeType = 1; this.attrs = {};
          if (parent) parent.children.push(this);
        }
        El.prototype.hasAttribute = function(name) { return name in this.attrs; };
        // A component the preview put on the page, in front of `next`.
        function placedBefore(tag, next) {
          var el = new El(tag), siblings = next.parentElement.children;
          el.attrs["data-ferro-placement"] = "card-1";
          el.parentElement = next.parentElement;
          siblings.splice(siblings.indexOf(next), 0, el);
          return el;
        }
        Object.defineProperty(El.prototype, "previousElementSibling", {get: function() {
          if (!this.parentElement) return null;
          var siblings = this.parentElement.children;
          return siblings[siblings.indexOf(this) - 1] || null;
        }});
        var html = new El("html"), body = new El("body", "", html), root = new El("div", "root", body);
        var main = new El("main", "", root), first = new El("section", "", main), second = new El("section", "", main);
        var a = new El("p", "", second), lead = new El("p", "lead", second), c = new El("p", "", second);
        var odd = new El("div", "a:b c", main), inOdd = new El("span", "", odd);
        var loose = new El("aside", "", body), inLoose = new El("em", "", loose);
        \(LiveInspectBridge.elementPathFunction)
        """)
        XCTAssertNil(context.exception)
        return context
    }

    func testAPickedElementGetsAPathThatFindsOnlyIt() throws {
        let context = try tree()
        func path(_ name: String) -> String { context.evaluateScript("elementPath(\(name))")?.toString() ?? "" }
        XCTAssertEqual(path("lead"), "#lead")
        XCTAssertEqual(path("c"), "#root > main:nth-of-type(1) > section:nth-of-type(2) > p:nth-of-type(3)")
        XCTAssertEqual(path("first"), "#root > main:nth-of-type(1) > section:nth-of-type(1)")
        XCTAssertEqual(path("root"), "#root")
        XCTAssertEqual(path("inLoose"), "body > aside:nth-of-type(1) > em:nth-of-type(1)")
        XCTAssertEqual(path("body"), "body")
        XCTAssertEqual(path("html"), "html")
        XCTAssertEqual(path("inOdd"), #"[id="a:b c"] > span:nth-of-type(1)"#, "an id that is not a plain name is matched as an attribute")
        XCTAssertNil(context.exception)
    }

    /// A path names an element of the site's own page. A placed component is not part of it:
    /// it is not counted, and nothing in it has a path.
    func testAPathLeavesPlacedComponentsOut() throws {
        let context = try tree()
        context.evaluateScript("""
        var card = placedBefore("section", first), inCard = new El("p", "", card), named = new El("p", "price", card);
        var between = placedBefore("p", c);
        """)
        func path(_ name: String) -> String { context.evaluateScript("elementPath(\(name))")?.toString() ?? "?" }
        XCTAssertEqual(path("first"), "#root > main:nth-of-type(1) > section:nth-of-type(1)")
        XCTAssertEqual(path("c"), "#root > main:nth-of-type(1) > section:nth-of-type(2) > p:nth-of-type(3)")
        XCTAssertEqual(path("card"), "")
        XCTAssertEqual(path("inCard"), "")
        XCTAssertEqual(path("named"), "", "an id does not make it part of the site's page")
        XCTAssertNil(context.exception)
    }

    func testTheInspectScriptReportsThePath() {
        XCTAssertTrue(LiveInspectBridge.ClickInspectScript.contains(LiveInspectBridge.elementPathFunction))
        XCTAssertTrue(LiveInspectBridge.ClickInspectScript.contains("path: elementPath(target)"))
    }

    func testAPickedElementKeepsItsPath() throws {
        showPage()
        try pick(path: "#root > main:nth-of-type(1) > p:nth-of-type(2)")
        XCTAssertEqual(h.store.inspectedElement?.path, "#root > main:nth-of-type(1) > p:nth-of-type(2)")
        XCTAssertEqual(h.store.pickedElementAnchor, "#root > main:nth-of-type(1) > p:nth-of-type(2)")
        try h.store.recordInspectedElement(#"{"selector":"p.lead","tag":"p","text":"Hello"}"#)
        XCTAssertEqual(h.store.inspectedElement?.path, "")
        XCTAssertNil(h.store.pickedElementAnchor, "a page that sent no path gives no anchor")
    }

    /// The Assistant can place next to the element the person picked: the status gives its path.
    func testTheStatusToolGivesThePickedElementsPath() async throws {
        showPage()
        var res = await h.call(.appPreviewStatus)
        XCTAssertEqual(res.body["inspector"]?["picked"], .null)
        try pick(path: "#root > main:nth-of-type(1) > p:nth-of-type(2)")
        res = await h.call(.appPreviewStatus)
        XCTAssertEqual(res.body["inspector"]?["picked"], "#root > main:nth-of-type(1) > p:nth-of-type(2)")
    }

    // MARK: - Placing by hand

    func testPlacingByHandUsesThePickedElement() async throws {
        showPage(placed: [("pricing-card-1", true, "")])
        await h.call(.dsUpsertComponent, cardArguments)
        do {
            try await h.store.placeComponentAtPickedElement(named: "PricingCard", position: .before)
            XCTFail("nothing is picked yet")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Pick an element with Inspect first. The component goes next to it.")
        }
        try pick(path: "")
        do {
            try await h.store.placeComponentAtPickedElement(named: "PricingCard", position: .before)
            XCTFail("the picked element is not part of the site's page")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Pick an element of the page itself. A component goes next to it.")
        }
        XCTAssertEqual(h.store.componentPlacements, [])
        try pick(path: "#lead")
        let result = try await h.store.placeComponentAtPickedElement(named: "PricingCard", position: .before)
        XCTAssertEqual(
            result.placement,
            ComponentPlacement(id: "pricing-card-1", component: "PricingCard", anchor: "#lead", position: .before, page: "/"))
        XCTAssertEqual(h.store.componentPlacements.map(\.anchor), ["#lead"])
    }

    /// The site can draw its page again after the pick. The message is for a person, not a tool.
    func testAPickedElementThatIsGoneAsksForANewPick() async throws {
        showPage()
        await h.call(.dsUpsertComponent, cardArguments)
        try pick(path: "#lead")
        shownPage?.replies[ComponentPlacementBridge.anchorCheckMarker] = #"{"matches":0}"#
        do {
            try await h.store.placeComponentAtPickedElement(named: "PricingCard", position: .after)
            XCTFail("the page no longer has the element")
        } catch {
            XCTAssertEqual(error.localizedDescription, "The picked element is no longer on this page. Pick it again.")
        }
        XCTAssertEqual(h.store.componentPlacements, [])
    }

    // MARK: - What the tab shows

    func testTheTabSaysWhatIsMissingBeforeAnythingCanBePlaced() async throws {
        showPage()
        var model = h.store.componentInspector
        XCTAssertEqual(model.status, "No component has markup yet. Ask the Assistant to add one to this page.")
        XCTAssertEqual(model.placeable, [])
        XCTAssertNil(model.placingHint)

        await h.call(.dsUpsertComponent, cardArguments)
        await h.call(.dsUpsertComponent, ["name": "Chip", "tier": "atom"])
        model = h.store.componentInspector
        XCTAssertEqual(model.status, "1 can be placed")
        XCTAssertEqual(model.placeable, [ComponentInspectorModel.Placeable(name: "PricingCard", tier: "Molecule", detail: "1 property")])
        XCTAssertEqual(model.placingHint, "Pick an element with Inspect. A component goes next to it.")
        XCTAssertNil(model.target)

        h.store.setLiveInspectMode(true)
        XCTAssertEqual(
            h.store.componentInspector.placingHint, "Click an element in the page. A component goes next to it.",
            "Inspect is on already, so the hint gives the next step")
        h.store.setLiveInspectMode(false)

        let url = h.store.liveRepoURL
        h.store.liveRepoURL = nil
        XCTAssertEqual(h.store.componentInspector.placingHint, "Run the app, then pick an element with Inspect.")
        h.store.liveRepoURL = url

        try pick(path: "")
        model = h.store.componentInspector
        XCTAssertEqual(model.placingHint, "Pick an element of the page itself. A component goes next to it.")
        XCTAssertNil(model.target, "a placed component, or a part of one, is not a place for another")

        try pick(path: "#lead")
        model = h.store.componentInspector
        XCTAssertNil(model.placingHint)
        XCTAssertEqual(model.target, "#lead")

        h.store.projects[0].designSystemId = "a-system-that-is-gone"
        XCTAssertEqual(h.store.componentInspector.status, "Bind a design system to this project to use components.")
    }

    func testTheTabListsWhatIsPlacedAndWhyOneIsNotShown() async throws {
        showPage(placed: [("pricing-card-1", true, ""), ("pricing-card-2", false, "missing")])
        await h.call(.dsUpsertComponent, cardArguments)
        await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#hero"])
        await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#pricing", "position": "first"])
        let model = h.store.componentInspector
        XCTAssertEqual(model.status, "1 of 2 on this page · 1 can be placed")
        XCTAssertEqual(model.placed, [
            ComponentInspectorModel.Placed(id: "pricing-card-1", component: "PricingCard", place: "after #hero", problem: nil),
            ComponentInspectorModel.Placed(
                id: "pricing-card-2", component: "PricingCard", place: "at the start of #pricing",
                problem: "Nothing on this page matches #pricing")
        ])

        await h.call(.appComponentRemove, ["placement": "pricing-card-2"])
        XCTAssertEqual(h.store.componentInspector.status, "1 on this page · 1 can be placed")
    }

    /// Before shows the site untouched, so nothing is "on this page" there.
    func testOnBeforeTheTabSaysWhatAfterShows() async throws {
        showPage(placed: [("pricing-card-1", true, "")])
        await h.call(.dsUpsertComponent, cardArguments)
        await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#hero"])
        try await h.store.setDesignPreviewSide(.before)
        XCTAssertEqual(h.store.componentInspector.status, "After shows 1 · 1 can be placed")
        XCTAssertNil(h.store.componentInspector.placed.first?.problem)
    }

    // MARK: - Pages

    /// The tab is about the page on show. A component of another page is listed apart, with
    /// its page, so it can still be removed from here.
    func testTheTabKeepsTheComponentsOfOtherPagesApart() async throws {
        showPage(placed: [("pricing-card-1", true, ""), ("pricing-card-2", false, "page"), ("pricing-card-3", true, "")], path: "/")
        await h.call(.dsUpsertComponent, cardArguments)
        await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#hero"])
        await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#plans"])
        await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#footer", "every_page": true])
        h.store.projects[0].repos[0].placements[1].page = "/pricing"
        await h.store.syncDesignPreview()

        let model = h.store.componentInspector
        XCTAssertEqual(model.status, "2 on this page · 1 can be placed")
        XCTAssertEqual(model.placed, [
            ComponentInspectorModel.Placed(id: "pricing-card-1", component: "PricingCard", place: "after #hero", problem: nil),
            ComponentInspectorModel.Placed(
                id: "pricing-card-3", component: "PricingCard", place: "after #footer", problem: nil, isOnEveryPage: true)
        ])
        XCTAssertEqual(model.elsewhere, [
            ComponentInspectorModel.Elsewhere(id: "pricing-card-2", component: "PricingCard", page: "/pricing")
        ])
        XCTAssertEqual(model.removeAllNote, "1 of them is on another page.")

        await h.call(.appComponentRemove, ["placement": "pricing-card-2"])
        XCTAssertEqual(h.store.componentInspector.elsewhere, [])
        XCTAssertNil(h.store.componentInspector.removeAllNote)
    }

    /// A pick names an element of the page that was on show. Another page has other elements,
    /// and a path could find the wrong one there.
    func testAnotherPageDropsThePick() async throws {
        showPage(path: "/")
        await h.call(.dsUpsertComponent, cardArguments)
        await h.store.syncDesignPreview()
        try pick(path: "#lead")
        await h.store.syncDesignPreview()
        XCTAssertEqual(h.store.componentInspector.target, "#lead", "the same page keeps the pick")

        shownPage?.replies[DesignPreviewBridge.styleElementID] = #"{"light":false,"changes":[],"placements":[],"page":"/pricing"}"#
        await h.store.syncDesignPreview()
        XCTAssertNil(h.store.inspectedElement)
        XCTAssertNil(h.store.componentInspector.target)
    }

    func testPlacingByHandIsForThisPageUnlessEveryPageIsChosen() async throws {
        showPage(placed: [("pricing-card-1", true, ""), ("pricing-card-2", true, "")], path: "/docs")
        await h.call(.dsUpsertComponent, cardArguments)
        try pick(path: "#lead")
        let here = try await h.store.placeComponentAtPickedElement(named: "PricingCard", position: .after)
        XCTAssertEqual(here.placement.page, "/docs")
        let everywhere = try await h.store.placeComponentAtPickedElement(named: "PricingCard", position: .after, onEveryPage: true)
        XCTAssertNil(everywhere.placement.page)
        XCTAssertEqual(h.store.componentInspector.placed.map(\.isOnEveryPage), [false, true])
    }

    func testAPlacementWaitsForThePageBeforeItCountsAsShown() async throws {
        showPage(placed: [("pricing-card-1", true, "")])
        await h.call(.dsUpsertComponent, cardArguments)
        await h.call(.appComponentPlace, ["component": "PricingCard", "anchor": "#hero"])
        h.store.appDesigner.previewReport = nil
        let model = h.store.componentInspector
        XCTAssertEqual(model.placed.first?.problem, "Not checked on this page yet")
        XCTAssertEqual(model.status, "0 of 1 on this page · 1 can be placed")
    }
}
