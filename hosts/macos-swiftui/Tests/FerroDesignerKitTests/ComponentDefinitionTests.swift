import XCTest
@testable import FerroDesignerKit

@MainActor
final class ComponentDefinitionTests: XCTestCase {
    private let card = ComponentDefinition(
        markup: """
        <article class="fd-pricing-card">
          <h3 class="fd-pricing-card__title">{{title}}</h3>
          <p class="fd-pricing-card__price">{{price}}</p>
          <a class="fd-pricing-card__action" href="{{link}}">Choose plan</a>
        </article>
        """,
        styles: """
        .fd-pricing-card { background: var(--color-surface); color: var(--color-text-primary); border: 1px solid var(--color-border); border-radius: var(--radius-md); padding: var(--space-5); }
        .fd-pricing-card__title { margin: 0 0 var(--space-2); }
        .fd-pricing-card__action { color: var(--color-accent); }
        .fd-pricing-card__action:hover { text-decoration: underline; }
        @media (max-width: 480px) { .fd-pricing-card { padding: var(--space-3); } }
        """,
        properties: [
            ComponentProperty(name: "title", example: "Team"),
            ComponentProperty(name: "price", example: "$12 per seat"),
            ComponentProperty(name: "link", example: "https://example.com/pricing")
        ]
    )

    private func spec(_ definition: ComponentDefinition? = nil, name: String = "PricingCard") -> ComponentSpec {
        ComponentSpec(name: name, tierLabel: "molecule", states: ["default"], collapsePx: 320, roleContract: "article", definition: definition)
    }

    private func problems(markup: String? = nil, styles: String? = nil, properties: [ComponentProperty]? = nil) -> [String] {
        var definition = card
        if let markup { definition.markup = markup }
        if let styles { definition.styles = styles }
        if let properties { definition.properties = properties }
        let system = DesignSystemModel.ferroCoreDefault()
        return ComponentDefinitionCheck(rootClass: "fd-pricing-card", designSystem: system).problems(in: definition).map(\.message)
    }

    // MARK: Model

    func testAComponentSavedBeforeDefinitionsStillLoads() throws {
        let old = #"{"name":"Chip","tierLabel":"atom","states":["default"],"collapsePx":200,"roleContract":"status"}"#
        let loaded = try JSONDecoder().decode(ComponentSpec.self, from: Data(old.utf8))
        XCTAssertNil(loaded.definition)
        let saved = try JSONEncoder().encode(spec(card))
        XCTAssertEqual(try JSONDecoder().decode(ComponentSpec.self, from: saved).definition, card)
    }

    func testTheRootClassComesFromTheName() {
        XCTAssertEqual(spec(name: "PricingCard").rootClass, "fd-pricing-card")
        XCTAssertEqual(spec(name: "Button").rootClass, "fd-button")
        XCTAssertEqual(spec(name: "CTA Banner").rootClass, "fd-cta-banner")
        XCTAssertEqual(spec(name: "FAQItem").rootClass, "fd-faq-item")
        XCTAssertEqual(spec(name: "hero_split 2").rootClass, "fd-hero-split-2")
    }

    func testTheTierIsOneOfTheFiveAtomicTiers() {
        XCTAssertEqual(ComponentTier.allCases.map(\.rawValue), ["atom", "molecule", "organism", "template", "page"])
        XCTAssertEqual(spec().tier, .molecule)
        XCTAssertNil(ComponentSpec(name: "Old", tierLabel: "widget", states: [], collapsePx: 0, roleContract: "").tier)
    }

    // MARK: Check

    func testADefinitionThatFollowsTheRulesHasNoProblems() {
        XCTAssertEqual(problems(), [])
    }

    func testMarkupMustBeInertAndHaveOneRootWithTheRootClass() {
        XCTAssertEqual(problems(markup: "  ", properties: []), ["The markup is empty."])
        XCTAssertEqual(
            problems(markup: #"<div class="fd-pricing-card"><script>alert(1)</script></div>"#, properties: []),
            ["The markup has a <script> element. A component is HTML and CSS only."])
        XCTAssertEqual(
            problems(markup: #"<div class="fd-pricing-card"><style>a{}</style><iframe src="x"></iframe></div>"#, properties: []),
            ["The markup has a <style> element. A component is HTML and CSS only.",
             "The markup has a <iframe> element. A component is HTML and CSS only."])
        XCTAssertEqual(
            problems(markup: #"<button class="fd-pricing-card" onclick="go()">Go</button>"#, properties: []),
            ["The markup sets onclick. A component cannot run code."])
        XCTAssertEqual(
            problems(markup: #"<a class="fd-pricing-card" href="JavaScript:go()">Go</a>"#, properties: []),
            ["The markup has a javascript: link. A component cannot run code."])
        XCTAssertEqual(
            problems(markup: #"<article class="fd-pricing-card" style="color:#fff">Team</article>"#, properties: []),
            ["The markup sets a style attribute. Put styles in the component's styles."])
        XCTAssertEqual(
            problems(markup: #"<article class="card pricing">Team</article>"#, properties: []),
            ["The first element must have the class fd-pricing-card."])
        XCTAssertEqual(
            problems(markup: #"<article class="fd-pricing-card">A</article><article class="fd-pricing-card">B</article>"#, properties: []),
            ["The markup must have one root element. It has 2."])
        XCTAssertEqual(
            problems(markup: #"Plans <article class="fd-pricing-card">A</article>"#, properties: []),
            ["The markup must start with its root element, not with text."])
        XCTAssertEqual(
            problems(markup: #"<article class="fd-pricing-card"><p>Team</article>"#, properties: []),
            ["The markup closes </article> while <p> is still open."])
        XCTAssertEqual(
            problems(markup: #"<article class="fd-pricing-card"><p>Team</p>"#, properties: []),
            ["The markup does not close <article>."])
    }

    func testVoidAndSelfClosingElementsNeedNoClosingTag() {
        let markup = #"<figure class="fd-pricing-card"><img src="{{link}}" alt="{{title}}"><br><hr/><svg viewBox="0 0 8 8"><path d="M0 0h8"/></svg><figcaption>{{price}}</figcaption></figure>"#
        XCTAssertEqual(problems(markup: markup), [])
    }

    func testEveryPlaceholderIsADeclaredPropertyAndEveryPropertyIsUsed() {
        XCTAssertEqual(
            problems(markup: #"<article class="fd-pricing-card">{{title}} {{price}} {{link}} {{badge}}</article>"#),
            ["The markup uses {{badge}}, which is not in the properties."])
        XCTAssertEqual(
            problems(markup: #"<article class="fd-pricing-card">{{title}} {{price}}</article>"#),
            ["The property link is not used in the markup."])
        XCTAssertEqual(
            problems(properties: card.properties + [ComponentProperty(name: "Card Title", example: "x"), ComponentProperty(name: "title", example: "y")]),
            ["The property name 'Card Title' must start with a lower-case letter and have only letters and digits.",
             "The property title is listed twice."])
    }

    func testEverySelectorStartsAtTheRootClass() {
        XCTAssertEqual(problems(styles: ".card { margin: 0; }"), ["The selector .card must start with .fd-pricing-card."])
        XCTAssertEqual(problems(styles: "body, .fd-pricing-card { margin: 0; }"), ["The selector body must start with .fd-pricing-card."])
        XCTAssertEqual(problems(styles: ".fd-pricing-cardx { margin: 0; }"), ["The selector .fd-pricing-cardx must start with .fd-pricing-card."])
        XCTAssertEqual(problems(styles: ".fd-pricing-card-title { margin: 0; }"), ["The selector .fd-pricing-card-title must start with .fd-pricing-card."])
        XCTAssertEqual(
            problems(styles: "@media (min-width: 600px) { h3 { margin: 0; } }"),
            ["The selector h3 must start with .fd-pricing-card."])
        let allowed = """
        .fd-pricing-card, .fd-pricing-card--featured { margin: 0; }
        .fd-pricing-card:hover .fd-pricing-card__title, .fd-pricing-card > p, .fd-pricing-card[data-open="true"] { margin: 0; }
        @supports (display: grid) { @media (min-width: 600px) { .fd-pricing-card.is-wide { display: grid; } } }
        @keyframes fd-pricing-card-rise { from { opacity: 0; } to { opacity: 1; } }
        """
        XCTAssertEqual(problems(styles: allowed), [])
    }

    func testColoursComeFromTheDesignSystem() {
        XCTAssertEqual(
            problems(styles: ".fd-pricing-card { color: #fff; background: rgb(0 0 0 / 0.5); }"),
            ["The styles set color to #fff. Take colours from the design system, for example var(--color-accent).",
             "The styles set background to rgb(0 0 0 / 0.5). Take colours from the design system, for example var(--color-accent)."])
        XCTAssertEqual(
            problems(styles: ".fd-pricing-card { border: 1px solid white; box-shadow: 0 1px 2px black; }"),
            ["The styles set border to 1px solid white. Take colours from the design system, for example var(--color-accent).",
             "The styles set box-shadow to 0 1px 2px black. Take colours from the design system, for example var(--color-accent)."])
        let allowed = """
        .fd-pricing-card { color: inherit; background: transparent; border-color: currentColor; outline: 2px solid color-mix(in srgb, var(--color-accent) 40%, transparent); white-space: nowrap; }
        """
        XCTAssertEqual(problems(styles: allowed), [])
    }

    func testOnlyCustomPropertiesOfTheSystemOrOfTheComponentAreUsed() {
        XCTAssertEqual(
            problems(styles: ".fd-pricing-card { color: var(--color-brand); gap: var(--space-4, 16px); }"),
            ["The styles use var(--color-brand), which the design system does not define. Use a token it has, or add this one with ds_update_token."])
        XCTAssertEqual(
            problems(styles: ".fd-pricing-card { --fd-pricing-card-gap: var(--space-3); gap: var(--fd-pricing-card-gap); }"), [])
        XCTAssertEqual(
            problems(styles: ".fd-pricing-card { --gap: 4px; gap: var(--gap); }"),
            ["The styles set --gap. A component's own custom properties start with --fd-pricing-card-.",
             "The styles use var(--gap), which the design system does not define. Use a token it has, or add this one with ds_update_token."])
    }

    func testStylesCannotLoadFilesOrLeaveTheirStyleElement() {
        XCTAssertEqual(problems(styles: #"@import "x.css"; .fd-pricing-card { margin: 0; }"#), ["The styles use @import, which a component cannot use."])
        XCTAssertEqual(
            problems(styles: #".fd-pricing-card { background-image: url(https://example.com/a.png); }"#),
            ["The styles load a file with url(). A component cannot load files."])
        XCTAssertEqual(problems(styles: ".fd-pricing-card { margin: 0; } </style><p>"), ["The styles contain <, which CSS does not need."])
        XCTAssertEqual(problems(styles: ".fd-pricing-card { margin: 0; "), ["The styles open a { that is never closed."])
        XCTAssertEqual(problems(styles: ".fd-pricing-card { margin: 0; } }"), ["The styles close a } that was never opened."])
        XCTAssertEqual(
            problems(styles: "@keyframes rise { from { opacity: 0; } }"),
            ["The animation rise must have a name that starts with fd-pricing-card-."])
    }

    // MARK: Rendering

    func testRenderingFillsPropertiesWithEscapedText() throws {
        let html = try XCTUnwrap(ComponentRendering.html(of: spec(card), values: ["title": "R&D <Team>", "link": "javascript:alert(1)"]))
        XCTAssertTrue(html.contains(#"<h3 class="fd-pricing-card__title">R&amp;D &lt;Team&gt;</h3>"#), html)
        XCTAssertTrue(html.contains(#"<p class="fd-pricing-card__price">$12 per seat</p>"#), html)
        XCTAssertTrue(html.contains(##"href="#""##), html)
        XCTAssertFalse(html.contains("javascript"), html)
        let quoted = try XCTUnwrap(ComponentRendering.html(of: spec(card), values: ["link": #"x" onmouseover="go()"#]))
        XCTAssertTrue(quoted.contains(#"href="x&quot; onmouseover=&quot;go()""#), quoted)
        XCTAssertNil(ComponentRendering.html(of: spec()))
    }

    func testTheStylesheetHoldsEveryDefinedComponentInOrder() {
        var system = DesignSystemModel.ferroCoreDefault()
        XCTAssertEqual(ComponentRendering.stylesheet(for: system), "")
        var badge = ComponentDefinition(markup: #"<span class="fd-badge">New</span>"#, styles: ".fd-badge { color: var(--color-accent); }", properties: [])
        system.components = [spec(card), spec(name: "Plain"), spec(badge, name: "Badge")]
        let css = ComponentRendering.stylesheet(for: system)
        XCTAssertTrue(css.hasPrefix("/* PricingCard */\n.fd-pricing-card {"), css)
        XCTAssertTrue(css.contains("\n/* Badge */\n.fd-badge { color: var(--color-accent); }\n"), css)
        XCTAssertFalse(css.contains("Plain"), css)
        badge.styles = "  "
        system.components = [spec(badge, name: "Badge")]
        XCTAssertEqual(ComponentRendering.stylesheet(for: system), "")
    }

    // MARK: Tool

    private var cardArguments: [String: ToolValue] {
        [
            "name": "PricingCard", "tier": "molecule", "markup": .string(card.markup), "styles": .string(card.styles),
            "properties": .array(card.properties.map { .object(["name": .string($0.name), "example": .string($0.example)]) })
        ]
    }

    func testTheToolSavesADefinitionAndReturnsItsPreview() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let made = await h.call(.dsUpsertComponent, cardArguments)
        XCTAssertFalse(made.isError, "\(made.body)")
        XCTAssertEqual(made.body["root_class"], "fd-pricing-card")
        XCTAssertEqual(made.body["preview_html"]?.textValue.map { $0.contains(">Team</h3>") }, true)
        let saved = try XCTUnwrap(h.store.persistence.loadDesignSystems().first?.components.first { $0.name == "PricingCard" })
        XCTAssertEqual(saved.definition, card)
    }

    func testTheToolRefusesADefinitionWithProblemsAndSavesNothing() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        var arguments = cardArguments
        arguments["styles"] = ".card { color: #fff; }"
        let refused = await h.call(.dsUpsertComponent, arguments)
        XCTAssertTrue(refused.isError)
        XCTAssertEqual(refused.body["error"], """
        PricingCard was not saved. Fix these and call again:
        - The selector .card must start with .fd-pricing-card.
        - The styles set color to #fff. Take colours from the design system, for example var(--color-accent).
        """)
        XCTAssertNil(h.store.persistence.loadDesignSystems().first?.components.first { $0.name == "PricingCard" })
    }

    func testAnEditKeepsThePartsOfTheDefinitionItDoesNotName() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        await h.call(.dsUpsertComponent, cardArguments)
        let summary = await h.call(.dsUpsertComponent, ["name": "PricingCard", "summary": "One plan with its price"])
        XCTAssertFalse(summary.isError, "\(summary.body)")
        let restyled = await h.call(.dsUpsertComponent, ["name": "pricingcard", "styles": ".fd-pricing-card { padding: var(--space-4); }"])
        XCTAssertFalse(restyled.isError, "\(restyled.body)")
        let saved = try XCTUnwrap(h.store.designSystems.first?.components.first { $0.name == "PricingCard" })
        XCTAssertEqual(saved.summary, "One plan with its price")
        XCTAssertEqual(saved.definition?.markup, card.markup)
        XCTAssertEqual(saved.definition?.properties, card.properties)
        XCTAssertEqual(saved.definition?.styles, ".fd-pricing-card { padding: var(--space-4); }")
    }

    func testStylesWithoutMarkupAreRefused() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let refused = await h.call(.dsUpsertComponent, ["name": "Badge", "styles": ".fd-badge { margin: 0; }"])
        XCTAssertTrue(refused.isError)
        XCTAssertEqual(refused.body["error"], "Badge was not saved. Fix these and call again:\n- The markup is empty.")
    }

    func testTheToolTakesTemplatesAndPages() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let page = await h.call(.dsUpsertComponent, ["name": "PricingPage", "tier": "Page"])
        XCTAssertFalse(page.isError, "\(page.body)")
        XCTAssertEqual(h.store.designSystems.first?.components.first { $0.name == "PricingPage" }?.tierLabel, "page")
        let template = await h.call(.dsUpsertComponent, ["name": "TwoColumn", "tier": "template"])
        XCTAssertFalse(template.isError, "\(template.body)")
        let unknown = await h.call(.dsUpsertComponent, ["name": "Thing", "tier": "widget"])
        XCTAssertEqual(unknown.body["error"], "invalid tier: 'widget' is not one of atom, molecule, organism, template, page")
    }

    func testADefinitionIsCheckedAgainstTheSystemItIsSavedIn() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        var other = DesignSystemModel.ferroCoreDefault()
        other.id = "brand"
        other.name = "Brand"
        other.tokens.append(DesignToken(tier: .semantic, name: "color.brand", dtcgType: "color", value: "#0f766e"))
        _ = try h.store.persistence.saveDesignSystem(other)
        h.store.loadPersistedState()
        var arguments = cardArguments
        arguments["styles"] = ".fd-pricing-card { color: var(--color-brand); }"
        arguments["system"] = "ferro-core"
        let inCore = await h.call(.dsUpsertComponent, arguments)
        XCTAssertEqual(inCore.body["error"], """
        PricingCard was not saved. Fix these and call again:
        - The styles use var(--color-brand), which the design system does not define. Use a token it has, or add this one with ds_update_token.
        """)
        arguments["system"] = "brand"
        let inBrand = await h.call(.dsUpsertComponent, arguments)
        XCTAssertFalse(inBrand.isError, "\(inBrand.body)")
    }
}
