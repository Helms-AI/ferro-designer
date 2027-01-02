import XCTest
@testable import FerroDesignerKit

/// The storybook of a design system: one page, made from the components themselves, that shows
/// each of them by tier of atomic design.
@MainActor
final class ComponentStorybookTests: XCTestCase {
    private var h: ToolHarness!

    override func setUp() async throws {
        h = try ToolHarness()
    }

    override func tearDown() async throws {
        h.cleanUp()
        h = nil
    }

    private func component(
        _ name: String, _ tier: String, markup: String? = nil, styles: String = "", summary: String = "",
        properties: [ComponentProperty] = [], states: [String] = []
    ) -> ComponentSpec {
        let root = "fd-" + ComponentNaming.kebabCase(name)
        return ComponentSpec(
            name: name, tierLabel: tier, states: states, collapsePx: 0, roleContract: "", summary: summary,
            definition: ComponentDefinition(markup: markup ?? "<div class=\"\(root)\">\(name)</div>", styles: styles, properties: properties))
    }

    private func system(_ components: [ComponentSpec]) -> DesignSystemModel {
        var system = h.store.designSystems[0]
        system.components = components
        return system
    }

    private var library: DesignSystemModel {
        system([
            component("SiteHeader", "organism"),
            component(
                "PricingCard", "Molecule",
                markup: "<article class=\"fd-pricing-card\"><h3>{{title}}</h3><p>{{price}}</p></article>",
                styles: ".fd-pricing-card { padding: 16px; }", summary: "A plan and its price.",
                properties: [ComponentProperty(name: "title", example: "Team"), ComponentProperty(name: "price", example: "$12 <a month>")],
                states: ["default", "hover"]),
            component("StatusTag", "atom"),
            component("Badge", "atom"),
            component("Landing", "page"),
            component("Loose", "Core"),
            ComponentSpec(name: "Sketch", tierLabel: "atom", states: [], collapsePx: 0, roleContract: "")
        ])
    }

    // MARK: - What it shows

    func testTheChaptersAreTheTiersFromTheSmallest() {
        let book = ComponentStorybook(designSystem: library)

        XCTAssertEqual(book.systemName, "Ferro Core")
        XCTAssertEqual(book.chapters.map(\.title), ["Atoms", "Molecules", "Organisms", "Pages", "Other"], "A tier with nothing in it has no chapter")
        XCTAssertEqual(book.chapters[0].stories.map(\.name), ["Badge", "StatusTag"], "By name; a component without markup has no story")
        XCTAssertEqual(book.chapters[4].stories.map(\.name), ["Loose"], "A tier that is none of the five")
        XCTAssertEqual(book.storyCount, 6)
        XCTAssertEqual(book.chapters[1].stories.first?.anchor, "story-pricing-card")
    }

    func testEachStoryShowsTheComponentWithItsExamples() {
        let html = ComponentStorybook(designSystem: library).html

        XCTAssertTrue(html.contains(#"<article class="sb-story" id="story-pricing-card">"#))
        XCTAssertTrue(html.contains(#"<article class="fd-pricing-card"><h3>Team</h3><p>$12 &lt;a month&gt;</p></article>"#), "Shown with each property's example")
        XCTAssertTrue(html.contains("A plan and its price."))
        XCTAssertTrue(html.contains("<td><code>title</code></td><td>Team</td>"))
        XCTAssertTrue(html.contains("<td><code>price</code></td><td>$12 &lt;a month&gt;</td>"))
        XCTAssertTrue(html.contains("States: default, hover"))
        XCTAssertTrue(
            html.contains("&lt;article class=&quot;fd-pricing-card&quot;&gt;&lt;h3&gt;{{title}}&lt;/h3&gt;"),
            "The markup as it is written, for reading")
    }

    func testThePageLinksToEveryStory() {
        let html = ComponentStorybook(designSystem: library).html

        for name in ["Badge", "StatusTag", "PricingCard", "SiteHeader", "Landing", "Loose"] {
            let anchor = "story-" + ComponentNaming.kebabCase(name)
            XCTAssertTrue(html.contains("<a href=\"#\(anchor)\" target=\"_self\">\(name)</a>"), name)
            XCTAssertTrue(html.contains("id=\"\(anchor)\""), name)
        }
        XCTAssertTrue(html.contains(#"<base target="_blank">"#), "A link inside a component does not take the reader away from the storybook")
        XCTAssertTrue(html.contains(#"<h2 id="chapter-atoms">Atoms</h2>"#))
        XCTAssertFalse(html.contains("Sketch"))
    }

    func testThePageBringsItsOwnStylesAndRunsNothing() {
        let html = ComponentStorybook(designSystem: library).html

        XCTAssertTrue(html.hasPrefix("<!DOCTYPE html>\n<!-- Written by Ferro Designer from the Ferro Core design system."))
        XCTAssertTrue(html.contains("--color-accent:"), "The design system's custom properties")
        XCTAssertTrue(html.contains(".fd-pricing-card { padding: 16px; }"), "The components' styles")
        XCTAssertEqual(html.components(separatedBy: ".fd-pricing-card { padding: 16px; }").count, 2, "Once")
        XCTAssertFalse(html.lowercased().contains("<script"))
        XCTAssertTrue(html.contains("default-src 'none'"), "A page that can load no script")
        XCTAssertFalse(html.contains("http://"), "It needs nothing from a server")
    }

    func testBothAppearancesAreInThePageAndOneIsChosen() {
        let dark = ComponentStorybook(designSystem: library, lightMode: false).html
        let light = ComponentStorybook(designSystem: library, lightMode: true).html

        XCTAssertTrue(dark.contains(":root:has(#sb-light:checked) {"), "The light values, for the switch in the page")
        XCTAssertTrue(dark.contains(#"<input type="radio" name="sb-appearance" id="sb-dark" checked>"#))
        XCTAssertTrue(light.contains(#"<input type="radio" name="sb-appearance" id="sb-light" checked>"#))
        XCTAssertFalse(light.contains(#"id="sb-dark" checked"#))
        XCTAssertTrue(dark.contains("--sb-canvas:"), "The colour of the page the components stand on")
    }

    func testALargeComponentStandsAtDesktopWidth() {
        let html = ComponentStorybook(designSystem: library).html

        for name in ["site-header", "landing"] {
            XCTAssertTrue(
                html.contains("id=\"story-\(name)\">") && html.contains("<div class=\"sb-stage sb-stage-wide\">\n<div class=\"sb-frame\">\n<div class=\"fd-\(name)\">"),
                "An organism, a template and a page are made for a whole window: \(name)")
        }
        XCTAssertTrue(html.contains("<div class=\"sb-stage\">\n<article class=\"fd-pricing-card\">"), "A molecule stands as it is")
        XCTAssertTrue(html.contains("<div class=\"sb-stage\">\n<div class=\"fd-loose\">"), "So does a component without one of the five tiers")
        XCTAssertEqual(
            html.components(separatedBy: "<p class=\"sb-wide-note\">Shown at desktop width. Scroll the frame sideways to see the rest.</p>").count, 3,
            "Each wide stage says how to see the rest")
    }

    func testTheRunningSiteOfTheProjectLendsItsFiles() throws {
        let system = try XCTUnwrap(h.store.projectDesignSystem)
        XCTAssertNil(h.store.storybookSite(for: system), "No site runs")

        h.store.liveRepoURL = URL(string: "http://localhost:5173/themes?tab=2#/dark")
        XCTAssertEqual(
            h.store.storybookSite(for: system)?.absoluteString, "http://localhost:5173/themes",
            "A picture the component names by its path in the site loads from the site")

        var other = system
        other.id = "another-system"
        XCTAssertNil(h.store.storybookSite(for: other), "The site that runs belongs to another design system")

        h.store.liveRepoURL = URL(fileURLWithPath: "/tmp/site/index.html")
        XCTAssertNil(h.store.storybookSite(for: system), "A page opened from a file lends nothing")
    }

    func testNamesAndSummariesAreText() {
        let html = ComponentStorybook(designSystem: system([
            component("Card", "atom", summary: "Use <b>once</b> & only once.")
        ])).html

        XCTAssertTrue(html.contains("Use &lt;b&gt;once&lt;/b&gt; &amp; only once."))
    }

    func testADesignSystemWithoutMarkupSaysWhatToDo() {
        let book = ComponentStorybook(designSystem: system([
            ComponentSpec(name: "Sketch", tierLabel: "atom", states: [], collapsePx: 0, roleContract: "")
        ]))

        XCTAssertEqual(book.chapters, [])
        XCTAssertEqual(book.storyCount, 0)
        XCTAssertTrue(book.html.contains(
            "No component of Ferro Core has markup yet. Make one from an element of a running site in App Designer, or ask the Assistant for one."))
    }

    func testTheSummaryCountsTheStories() {
        XCTAssertEqual(ComponentStorybook(designSystem: library).summary, "6 components in 5 tiers")
        XCTAssertEqual(ComponentStorybook(designSystem: system([component("Card", "atom")])).summary, "1 component")
        XCTAssertEqual(ComponentStorybook(designSystem: system([])).summary, "No component has markup yet")
    }

    // MARK: - The tool

    func testTheToolGivesTheChaptersAndThePage() async throws {
        _ = try h.store.persistence.saveDesignSystem(library)
        h.store.loadPersistedState()
        let res = await h.call(.dsStorybook, ["system": "ferro-core"])

        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["design_system"], "Ferro Core")
        XCTAssertEqual(res.body["components"], .int(6))
        let chapters = try XCTUnwrap(res.body["chapters"]?.arrayValue)
        XCTAssertEqual(chapters.map { $0["title"]?.textValue }, ["Atoms", "Molecules", "Organisms", "Pages", "Other"])
        XCTAssertEqual(chapters[0]["components"], .strings(["Badge", "StatusTag"]))
        XCTAssertEqual(res.body["html"]?.textValue?.hasPrefix("<!DOCTYPE html>"), true)
        XCTAssertEqual(res.body["file_name"], "storybook.html")
    }

    func testTheToolCanLeaveThePageOut() async throws {
        _ = try h.store.persistence.saveDesignSystem(library)
        h.store.loadPersistedState()
        let res = await h.call(.dsStorybook, ["system": "ferro-core", "html": false])

        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertNil(res.body["html"])
        XCTAssertEqual(res.body["components"], .int(6))
    }
}
