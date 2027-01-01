import XCTest
@testable import FerroDesignerKit

/// An element of the running page becomes a component of the design system: its own HTML, the
/// site's rules that apply to it, and every colour taken from a token.
final class ElementComponentTests: XCTestCase {
    private typealias Element = ElementCapture.Element
    private typealias Rule = ElementCapture.Rule
    private typealias Declaration = ElementCapture.Declaration

    private let colours = [
        ElementComponentBuilder.Colour(property: "--color-accent", hex: "#3366ff"),
        ElementComponentBuilder.Colour(property: "--color-surface", hex: "#101418"),
        ElementComponentBuilder.Colour(property: "--color-text", hex: "#ffffff")
    ]

    private func builder(_ name: String = "PlanBand") -> ElementComponentBuilder {
        ElementComponentBuilder(name: name, colours: colours, customProperties: Set(colours.map(\.property) + ["--space-4"]))
    }

    private func element(
        _ tag: String, _ index: Int, attributes: [(String, String)] = [], part: String? = nil, name: String? = nil,
        _ children: [ElementCapture.Node] = []
    ) -> Element {
        Element(
            tag: tag, index: index, attributes: attributes.map { ElementCapture.Attribute(name: $0.0, value: $0.1) }, part: part,
            name: name, children: children)
    }

    private func rule(_ elements: [Int], _ declarations: [(String, String)], state: String = "", context: [String] = []) -> Rule {
        Rule(elements: elements, state: state, context: context,
             declarations: declarations.map { Declaration(name: $0.0, value: $0.1, important: false) })
    }

    private func capture(_ root: Element, _ rules: [Rule], count: Int? = nil) -> ElementCapture {
        ElementCapture(page: "/", root: root, count: count ?? 1, rules: rules, skipped: ElementCapture.Skipped())
    }

    /// `section[h2, p, a]`, each with one rule.
    private var band: ElementCapture {
        capture(
            element("section", 0, [
                .element(element("h2", 1, [.text("Plans")])),
                .element(element("p", 2, [.text("Pick one.")])),
                .element(element("a", 3, attributes: [("href", "/pricing")], [.text("See pricing")]))
            ]),
            [
                rule([0], [("padding", "24px"), ("background", "rgba(16, 20, 24, 1)")]),
                rule([1], [("font-size", "32px")]),
                rule([2], [("margin", "0px")]),
                rule([3], [("color", "rgba(51, 102, 255, 1)")])
            ],
            count: 4)
    }

    // MARK: - Markup

    func testMarkupHasTheRootClassNamedPartsAndTextAsProperties() throws {
        let draft = try builder().draft(from: band)

        XCTAssertEqual(
            draft.definition.markup,
            #"<section class="fd-plan-band"><h2 class="fd-plan-band__title">{{title}}</h2>"#
                + #"<p class="fd-plan-band__text">{{text}}</p>"#
                + #"<a class="fd-plan-band__link" href="/pricing">{{link}}</a></section>"#)
        XCTAssertEqual(draft.definition.properties, [
            ComponentProperty(name: "title", example: "Plans"),
            ComponentProperty(name: "text", example: "Pick one."),
            ComponentProperty(name: "link", example: "See pricing")
        ])
    }

    func testAnElementWithoutRulesGetsNoClass() throws {
        let draft = try builder().draft(from: capture(
            element("div", 0, [.element(element("span", 1, [.text("New")]))]),
            [rule([0], [("padding", "4px")])], count: 2))

        XCTAssertEqual(draft.definition.markup, #"<div class="fd-plan-band"><span>{{text}}</span></div>"#)
    }

    func testRepeatedPartsAndPropertiesAreNumbered() throws {
        let draft = try builder().draft(from: capture(
            element("div", 0, [
                .element(element("p", 1, [.text("One")])),
                .element(element("p", 2, [.text("Two")]))
            ]),
            [rule([1], [("margin", "0px")]), rule([2], [("margin", "8px")])], count: 3))

        XCTAssertEqual(
            draft.definition.markup,
            #"<div class="fd-plan-band"><p class="fd-plan-band__text">{{text}}</p><p class="fd-plan-band__text-2">{{text2}}</p></div>"#)
        XCTAssertEqual(draft.definition.properties.map(\.name), ["text", "text2"])
    }

    func testAPartTheSiteNamedKeepsItsName() throws {
        let draft = try builder("Hero").draft(from: capture(
            element("header", 0, [.element(element("span", 1, part: "eyebrow", [.text("New")]))]),
            [rule([1], [("letter-spacing", "1px")])], count: 2))

        XCTAssertEqual(draft.definition.markup, #"<header class="fd-hero"><span class="fd-hero__eyebrow">{{eyebrow}}</span></header>"#)
    }

    /// The class that styles an element most is the site's name for it. What it shares with
    /// the name of the whole is left off.
    func testAPartTakesTheNameTheSitesStylesGiveIt() throws {
        let draft = try builder("HeroCopy").draft(from: capture(
            element("div", 0, name: "hero-copy", [
                .element(element("p", 1, name: "hero-lead", [.text("Fast.")])),
                .element(element("div", 2, name: "hero_actions", [
                    .element(element("button", 3, name: "btn", [.text("Go")])),
                    .element(element("button", 4, name: "btn", [.text("Stop")]))
                ])),
                .element(element("span", 5, name: "hero-copy", [.text("Same as the whole")])),
                .element(element("span", 6, name: "w-1/2", [.text("Not a name")]))
            ]),
            [rule([1], [("margin", "0px")]), rule([2], [("display", "flex")]), rule([3, 4], [("cursor", "pointer")]),
             rule([5], [("opacity", "1")]), rule([6], [("opacity", "0.5")])],
            count: 7))

        XCTAssertEqual(
            draft.definition.markup,
            #"<div class="fd-hero-copy"><p class="fd-hero-copy__lead">{{lead}}</p>"#
                + #"<div class="fd-hero-copy__actions"><button class="fd-hero-copy__btn">{{button}}</button>"#
                + #"<button class="fd-hero-copy__btn-2">{{button2}}</button></div>"#
                + #"<span class="fd-hero-copy__span">{{text}}</span><span class="fd-hero-copy__span-2">{{text2}}</span></div>"#)
    }

    func testTheNameOfTheComponentIsLeftOffAPartToo() throws {
        let draft = try builder("PricingCard").draft(from: capture(
            element("article", 0, [.element(element("h3", 1, name: "pricing-card-heading", [.text("Team")]))]),
            [rule([1], [("margin", "0px")])], count: 2))

        XCTAssertEqual(
            draft.definition.markup,
            #"<article class="fd-pricing-card"><h3 class="fd-pricing-card__heading">{{title}}</h3></article>"#)
    }

    func testMixedContentStaysTextAndIsEscaped() throws {
        let draft = try builder().draft(from: capture(
            element("p", 0, [
                .text("Save <20% & {{more}} "),
                .element(element("strong", 1, [.text("today")])),
                .text(".")
            ]),
            [], count: 2))

        XCTAssertEqual(
            draft.definition.markup,
            #"<p class="fd-plan-band">Save &lt;20% &amp; &#123;&#123;more}} <strong>{{text}}</strong>.</p>"#)
        XCTAssertEqual(draft.definition.properties, [ComponentProperty(name: "text", example: "today")])
    }

    func testAnElementWithoutAnEndTagIsWrittenWithoutOne() throws {
        let draft = try builder().draft(from: capture(
            element("figure", 0, [
                .element(element("img", 1, attributes: [("src", "/a.png"), ("alt", #"A "quoted" <b>"#)])),
                .element(element("br", 2))
            ]),
            [], count: 3))

        XCTAssertEqual(
            draft.definition.markup,
            #"<figure class="fd-plan-band"><img src="/a.png" alt="A &quot;quoted&quot; &lt;b&gt;"><br></figure>"#)
    }

    func testTextInsideADrawingIsNotAProperty() throws {
        let draft = try builder().draft(from: capture(
            element("a", 0, [
                .element(element("svg", 1, attributes: [("viewBox", "0 0 8 8")], [.element(element("title", 2, [.text("Arrow")]))])),
                .text(" Next")
            ]),
            [], count: 3))

        XCTAssertEqual(
            draft.definition.markup,
            #"<a class="fd-plan-band"><svg viewBox="0 0 8 8"><title>Arrow</title></svg> Next</a>"#)
        XCTAssertTrue(draft.definition.properties.isEmpty)
    }

    func testAtMostTwelveTextsBecomeProperties() throws {
        let items = (1...14).map { ElementCapture.Node.element(element("li", $0, [.text("Item \($0)")])) }
        let draft = try builder().draft(from: capture(element("ul", 0, items), [], count: 15))

        XCTAssertEqual(draft.definition.properties.count, 12)
        XCTAssertTrue(draft.definition.markup.hasSuffix("<li>Item 13</li><li>Item 14</li></ul>"))
    }

    // MARK: - Styles

    func testStylesStartAtTheRootClassAndTakeColoursFromTokens() throws {
        let draft = try builder().draft(from: band)

        XCTAssertEqual(draft.definition.styles, """
        .fd-plan-band {
          padding: 24px;
          background: var(--color-surface);
        }
        .fd-plan-band__title {
          font-size: 32px;
        }
        .fd-plan-band__text {
          margin: 0px;
        }
        .fd-plan-band__link {
          color: var(--color-accent);
        }

        """)
        XCTAssertEqual(draft.notes, [])
    }

    func testAColourWithAlphaIsMixedFromItsToken() throws {
        let draft = try builder().draft(from: capture(element("div", 0), [
            rule([0], [
                ("border", "1px solid rgba(255, 255, 255, 0.5)"),
                ("background-color", "rgba(0, 0, 0, 0)"),
                ("box-shadow", "rgba(51, 102, 255, 0.25) 0px 4px 12px 0px")
            ])
        ]))

        XCTAssertEqual(draft.definition.styles, """
        .fd-plan-band {
          border: 1px solid color-mix(in srgb, var(--color-text) 50%, transparent);
          background-color: transparent;
          box-shadow: color-mix(in srgb, var(--color-accent) 25%, transparent) 0px 4px 12px 0px;
        }

        """)
    }

    func testAColourNoTokenHasTakesTheNearestAndSaysSo() throws {
        let draft = try builder().draft(from: capture(element("div", 0), [
            rule([0], [("color", "rgba(54, 100, 250, 1)"), ("outline-color", "rgba(54, 100, 250, 1)")])
        ]))

        XCTAssertTrue(draft.definition.styles.contains("color: var(--color-accent);"))
        XCTAssertEqual(draft.notes, ["1 colour has no token of its own. The nearest token stands in: #3664fa became --color-accent."])
    }

    func testWithoutColourTokensColoursAreLeftOut() throws {
        let plain = ElementComponentBuilder(name: "PlanBand", colours: [], customProperties: [])
        let draft = try plain.draft(from: capture(element("div", 0), [
            rule([0], [("color", "rgba(54, 100, 250, 1)"), ("padding", "4px")])
        ]))

        XCTAssertEqual(draft.definition.styles, ".fd-plan-band {\n  padding: 4px;\n}\n")
        XCTAssertEqual(draft.notes, ["1 colour is left out. The design system has no colour tokens."])
    }

    func testStatesAndMediaRulesKeepTheirShape() throws {
        let draft = try builder().draft(from: capture(
            element("div", 0, [.element(element("a", 1, [.text("Go")]))]),
            [
                rule([1], [("color", "rgba(255, 255, 255, 1)")]),
                rule([1], [("text-decoration", "underline")], state: ":hover"),
                rule([0], [("content", #""→""#)], state: "::after"),
                rule([0, 1], [("padding", "8px")], context: ["@media (max-width: 600px)", "@supports (display: grid)"])
            ], count: 2))

        XCTAssertEqual(draft.definition.styles, """
        .fd-plan-band__link {
          color: var(--color-text);
        }
        .fd-plan-band__link:hover {
          text-decoration: underline;
        }
        .fd-plan-band::after {
          content: "→";
        }
        @media (max-width: 600px) {
        @supports (display: grid) {
        .fd-plan-band, .fd-plan-band * {
          padding: 8px;
        }
        }
        }

        """)
        XCTAssertEqual(draft.states, ["default", "hover"])
    }

    /// A reset such as `* { box-sizing: border-box }` holds for every element of the component.
    func testARuleForEveryElementIsWrittenOnceForTheWholeComponent() throws {
        let draft = try builder().draft(from: capture(
            element("div", 0, [.element(element("p", 1, [.text("One")])), .element(element("p", 2, [.text("Two")]))]),
            [
                rule([0, 1, 2], [("box-sizing", "border-box")]),
                rule([0, 1, 2], [("outline", "2px solid rgba(51, 102, 255, 1)")], state: ":focus-visible"),
                rule([1, 2], [("margin", "0px")])
            ], count: 3))

        XCTAssertEqual(draft.definition.styles, """
        .fd-plan-band, .fd-plan-band * {
          box-sizing: border-box;
        }
        .fd-plan-band:focus-visible, .fd-plan-band *:focus-visible {
          outline: 2px solid var(--color-accent);
        }
        .fd-plan-band__text, .fd-plan-band__text-2 {
          margin: 0px;
        }

        """)
    }

    func testARuleForEveryElementGivesNoElementAClass() throws {
        let draft = try builder().draft(from: capture(
            element("div", 0, [.element(element("p", 1, [.text("One")]))]),
            [rule([0, 1], [("box-sizing", "border-box")])], count: 2))

        XCTAssertEqual(draft.definition.markup, #"<div class="fd-plan-band"><p>{{text}}</p></div>"#)
    }

    func testImportantDeclarationsStayImportant() throws {
        let draft = try builder().draft(from: capture(element("div", 0), [
            Rule(elements: [0], state: "", context: [], declarations: [Declaration(name: "display", value: "grid", important: true)])
        ]))

        XCTAssertEqual(draft.definition.styles, ".fd-plan-band {\n  display: grid !important;\n}\n")
    }

    func testWhatAComponentCannotHaveIsLeftOutAndCounted() throws {
        let draft = try builder().draft(from: capture(element("div", 0), [
            rule([0], [
                ("background-image", #"url("/hero.png")"#),
                ("gap", "var(--site-gap)"),
                ("padding", "var(--space-4)"),
                ("color", "oklch(0.7 0.1 200)")
            ])
        ]))

        XCTAssertEqual(draft.definition.styles, ".fd-plan-band {\n  padding: var(--space-4);\n}\n")
        XCTAssertEqual(draft.notes, ["3 declarations are left out, because a component cannot have them: background-image, gap and color."])
    }

    func testWhatThePageCouldNotGiveIsSaid() throws {
        var captured = capture(element("div", 0), [rule([0], [("padding", "4px")])])
        captured.skipped = ElementCapture.Skipped(sheets: 2, ancestorStates: 1)

        XCTAssertEqual(try builder().draft(from: captured).notes, [
            "2 stylesheets of another site could not be read. Their rules are missing.",
            "1 rule that depends on the state of an element around it is left out."
        ])
    }

    /// A stylesheet of fonts has no rules for an element. The name of its site lets the person judge.
    func testAStylesheetThatCouldNotBeReadIsNamedByItsSite() throws {
        var captured = capture(element("div", 0), [rule([0], [("padding", "4px")])])
        captured.skipped = ElementCapture.Skipped(sheets: 1, ancestorStates: 0, sheetHosts: ["fonts.example.com"])
        XCTAssertEqual(try builder().draft(from: captured).notes, [
            "1 stylesheet of another site could not be read (fonts.example.com). Its rules are missing."
        ])

        captured.skipped = ElementCapture.Skipped(sheets: 3, ancestorStates: 0, sheetHosts: ["fonts.example.com", "cdn.example.org"])
        XCTAssertEqual(try builder().draft(from: captured).notes, [
            "3 stylesheets of another site could not be read (fonts.example.com and cdn.example.org). Their rules are missing."
        ])
    }

    // MARK: - The whole definition

    func testTheDraftPassesTheDefinitionCheckOfARealSystem() throws {
        let system = DesignSystemModel.ferroCoreDefault()
        let rich = capture(
            element("section", 0, attributes: [("aria-label", "Plans")], [
                .element(element("h2", 1, part: "title", [.text("Plans {{for}} teams")])),
                .element(element("a", 2, attributes: [("href", "/pricing")], [.text("See pricing")])),
                .element(element("img", 3, attributes: [("src", "/logo.svg"), ("alt", "")]))
            ]),
            [
                rule([0], [("color", "rgba(250, 250, 250, 1)"), ("background", "linear-gradient(rgba(1, 2, 3, 1), rgba(9, 9, 9, 0.4))")]),
                rule([0, 1, 2, 3], [("box-sizing", "border-box")]),
                rule([2], [("border-bottom", "2px solid rgba(80, 90, 255, 1)")], state: ":focus-visible"),
                rule([1], [("font-size", "clamp(2rem, 4vw, 3rem)")], context: ["@media (min-width: 800px)"]),
                rule([3], [("background-image", "url(x.png)"), ("--site", "1"), ("width", "var(--nope)")])
            ], count: 4)

        let draft = try ElementComponentBuilder(name: "PlanBand", designSystem: system, lightMode: false).draft(from: rich)
        let problems = ComponentDefinitionCheck(rootClass: "fd-plan-band", designSystem: system).problems(in: draft.definition)

        XCTAssertEqual(problems.map(\.message), [])
        XCTAssertFalse(draft.definition.styles.contains("rgba("))
        XCTAssertTrue(draft.definition.styles.contains("var(--"))
    }

    func testAnElementTooLargeForOneComponentIsRefused() throws {
        let long = String(repeating: "word ", count: 5_000)
        XCTAssertThrowsError(try builder().draft(from: capture(element("p", 0, [.text(long), .element(element("br", 1))]), [], count: 2))) { error in
            XCTAssertEqual(
                error.localizedDescription,
                "This element is too large for one component: its markup is 25032 characters and the limit is 20000. Pick a smaller part of it.")
        }
    }

    // MARK: - What the page sends

    func testTheCaptureIsReadFromThePagesAnswer() throws {
        let json = #"""
        {"page":"/pricing","count":2,
         "root":{"tag":"div","index":0,"attributes":[{"name":"role","value":"note"}],"children":[
            {"text":"Hi "},{"tag":"b","index":1,"attributes":[],"part":"name","name":"user-name","children":[{"text":"Ada"}]}]},
         "rules":[{"elements":[0,1],"state":":hover","context":["@media print"],
                   "declarations":[{"name":"color","value":"rgba(1, 2, 3, 1)","important":true}]}],
         "skipped":{"sheets":1,"ancestorStates":0}}
        """#
        let capture = try JSONDecoder().decode(ElementCapture.self, from: Data(json.utf8))

        XCTAssertEqual(capture.page, "/pricing")
        XCTAssertEqual(capture.root, element("div", 0, attributes: [("role", "note")], [
            .text("Hi "), .element(element("b", 1, part: "name", name: "user-name", [.text("Ada")]))
        ]))
        XCTAssertEqual(capture.rules, [
            Rule(elements: [0, 1], state: ":hover", context: ["@media print"],
                 declarations: [Declaration(name: "color", value: "rgba(1, 2, 3, 1)", important: true)])
        ])
        XCTAssertEqual(capture.skipped, ElementCapture.Skipped(sheets: 1, ancestorStates: 0))
    }

    // MARK: - A name and a tier to start from

    func testTheNameComesFromWhatTheSiteCallsTheElement() {
        XCTAssertEqual(ElementComponentNaming.suggestedName(selector: "section.hero.dark", tag: "section", taken: []), "Hero")
        XCTAssertEqual(ElementComponentNaming.suggestedName(selector: "#site-footer", tag: "footer", taken: []), "SiteFooter")
        XCTAssertEqual(ElementComponentNaming.suggestedName(selector: "div.pricing__card", tag: "div", taken: []), "PricingCard")
        XCTAssertEqual(ElementComponentNaming.suggestedName(selector: "nav", tag: "nav", taken: []), "Nav")
        XCTAssertEqual(ElementComponentNaming.suggestedName(selector: "div.mt-4.w-1\\/2", tag: "div", taken: []), "Div")
    }

    func testATakenNameGetsANumber() {
        XCTAssertEqual(ElementComponentNaming.suggestedName(selector: "section.hero", tag: "section", taken: ["hero", "Hero2"]), "Hero3")
    }

    func testTheTierFollowsTheKindOfElement() {
        XCTAssertEqual(ElementComponentNaming.suggestedTier(tag: "button"), .atom)
        XCTAssertEqual(ElementComponentNaming.suggestedTier(tag: "h2"), .atom)
        XCTAssertEqual(ElementComponentNaming.suggestedTier(tag: "div"), .molecule)
        XCTAssertEqual(ElementComponentNaming.suggestedTier(tag: "li"), .molecule)
        XCTAssertEqual(ElementComponentNaming.suggestedTier(tag: "section"), .organism)
        XCTAssertEqual(ElementComponentNaming.suggestedTier(tag: "footer"), .organism)
        XCTAssertEqual(ElementComponentNaming.suggestedTier(tag: "main"), .template)
    }
}
