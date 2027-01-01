import XCTest
@testable import FerroDesignerKit

/// A component of the design system written as code for a repository's stack.
final class ComponentSourceTests: XCTestCase {
    private func spec(_ name: String, markup: String, styles: String = "", properties: [ComponentProperty] = []) -> ComponentSpec {
        ComponentSpec(
            name: name, tierLabel: "Molecule", states: [], collapsePx: 0, roleContract: "",
            definition: ComponentDefinition(markup: markup, styles: styles, properties: properties))
    }

    private func system(_ components: [ComponentSpec], name: String = "Ferro Web") -> DesignSystemModel {
        var system = DesignSystemModel.ferroCoreDefault()
        system.name = name
        system.components = components
        return system
    }

    private var pricingCard: ComponentSpec {
        spec(
            "PricingCard",
            markup: """
            <article class="fd-pricing-card">
              <h3 class="fd-pricing-card__title">{{title}}</h3>
              <p class="fd-pricing-card__price">{{price}} <small>per month</small></p>
              <a class="fd-pricing-card__cta" href="{{href}}">Choose {{title}}</a>
            </article>
            """,
            styles: ".fd-pricing-card { padding: 16px; }",
            properties: [
                ComponentProperty(name: "title", example: "Team"),
                ComponentProperty(name: "price", example: "$9"),
                ComponentProperty(name: "href", example: "#/pricing")
            ])
    }

    // MARK: - React

    func testAComponentBecomesATypedReactComponent() throws {
        let files = ComponentSource.files(for: system([pricingCard]), dialect: .reactTypeScript, folder: "src/components/design-system")
        XCTAssertEqual(files["src/components/design-system/PricingCard.tsx"], """
        // Written by Ferro Designer from the Ferro Web design system. Change the component there, not here.
        import "./components.css";

        export interface PricingCardProps {
          title?: string;
          price?: string;
          href?: string;
        }

        export function PricingCard({ title = "Team", price = "$9", href = "#/pricing" }: PricingCardProps) {
          return (
            <article className="fd-pricing-card">
              <h3 className="fd-pricing-card__title">{title}</h3>
              <p className="fd-pricing-card__price">{price} <small>per month</small></p>
              <a className="fd-pricing-card__cta" href={href}>Choose {title}</a>
            </article>
          );
        }

        """)
    }

    func testTheFolderHasOneStylesheetAndOneIndex() throws {
        let banner = spec("Notice Banner", markup: "<aside class=\"fd-notice-banner\">{{text}}</aside>",
                          styles: ".fd-notice-banner { margin: 0; }", properties: [ComponentProperty(name: "text", example: "Heads up")])
        let plain = ComponentSpec(name: "Sketch", tierLabel: "Atom", states: [], collapsePx: 0, roleContract: "")
        let files = ComponentSource.files(for: system([pricingCard, plain, banner]), dialect: .reactTypeScript, folder: "src/ds")

        XCTAssertEqual(files.keys.sorted(), ["src/ds/NoticeBanner.tsx", "src/ds/PricingCard.tsx", "src/ds/components.css", "src/ds/index.ts", "src/ds/storybook.html"])
        XCTAssertEqual(files["src/ds/index.ts"], """
        // Written by Ferro Designer from the Ferro Web design system. Change the components there, not here.
        export { PricingCard } from "./PricingCard";
        export type { PricingCardProps } from "./PricingCard";
        export { NoticeBanner } from "./NoticeBanner";
        export type { NoticeBannerProps } from "./NoticeBanner";

        """)
        let styles = try XCTUnwrap(files["src/ds/components.css"])
        XCTAssertTrue(styles.hasPrefix("/* Written by Ferro Designer from the Ferro Web design system. Change the components there, not here. */\n"))
        XCTAssertTrue(styles.contains(".fd-pricing-card { padding: 16px; }"))
        XCTAssertTrue(styles.contains(".fd-notice-banner { margin: 0; }"))
    }

    /// The storybook is written with the components, whatever the site is written in.
    func testTheFolderHasTheStorybookOfTheWrittenComponents() throws {
        let plain = ComponentSpec(name: "Sketch", tierLabel: "Atom", states: [], collapsePx: 0, roleContract: "")
        for dialect in ComponentSourceDialect.allCases {
            let files = ComponentSource.files(for: system([pricingCard, plain]), dialect: dialect, folder: "src/ds")
            let book = try XCTUnwrap(files["src/ds/storybook.html"], dialect.rawValue)
            XCTAssertTrue(book.hasPrefix("<!DOCTYPE html>\n<!-- Written by Ferro Designer from the Ferro Web design system."), dialect.rawValue)
            XCTAssertTrue(book.contains(#"id="story-pricing-card""#), dialect.rawValue)
            XCTAssertFalse(book.contains("Sketch"), "A component without markup is not written, so it has no story")
        }
    }

    func testAReactSiteWithoutTypeScriptGetsPlainComponents() throws {
        let files = ComponentSource.files(for: system([pricingCard]), dialect: .reactJavaScript, folder: "src/ds")
        XCTAssertEqual(files.keys.sorted(), ["src/ds/PricingCard.jsx", "src/ds/components.css", "src/ds/index.js", "src/ds/storybook.html"])
        let code = try XCTUnwrap(files["src/ds/PricingCard.jsx"])
        XCTAssertFalse(code.contains("interface"))
        XCTAssertTrue(code.contains("export function PricingCard({ title = \"Team\", price = \"$9\", href = \"#/pricing\" }) {"))
        XCTAssertEqual(files["src/ds/index.js"]?.contains("export type"), false)
    }

    func testAComponentWithoutPropertiesTakesNone() throws {
        let rule = spec("Rule", markup: "<hr class=\"fd-rule\">")
        let code = try XCTUnwrap(ComponentSource.files(for: system([rule]), dialect: .reactTypeScript, folder: "ds")["ds/Rule.tsx"])
        XCTAssertFalse(code.contains("RuleProps"))
        XCTAssertTrue(code.contains("export function Rule() {\n  return (\n    <hr className=\"fd-rule\" />\n  );\n}\n"))
        let index = try XCTUnwrap(ComponentSource.files(for: system([rule]), dialect: .reactTypeScript, folder: "ds")["ds/index.ts"])
        XCTAssertFalse(index.contains("export type"))
    }

    // MARK: - Markup as JSX

    func testAttributesTakeTheNamesReactUses() {
        let jsx = ComponentSource.jsx(of: """
        <form class="fd-form" novalidate>
          <label for="email" class="fd-form__label">Email</label>
          <input id="email" type="email" value="{{email}}" maxlength="80" tabindex="0" readonly="" autocomplete="email">
          <input type="checkbox" checked disabled="disabled" aria-hidden="true" data-state="on">
          <img src="mark.png" alt=''>
          <br>
          <td colspan="2" CLASS="wide">x</td>
        </form>
        """, properties: ["email"])
        XCTAssertEqual(jsx, """
        <form className="fd-form" noValidate>
          <label htmlFor="email" className="fd-form__label">Email</label>{" "}
          <input id="email" type="email" defaultValue={email} maxLength={80} tabIndex={0} readOnly autoComplete="email" />{" "}
          <input type="checkbox" defaultChecked disabled aria-hidden="true" data-state="on" />{" "}
          <img src="mark.png" alt="" />
          <br />
          <td colSpan={2} className="wide">x</td>
        </form>
        """)
    }

    func testVectorAttributesAreCamelCase() {
        let jsx = ComponentSource.jsx(of: """
        <svg class="fd-icon" viewbox="0 0 24 24" aria-hidden="true" xmlns:xlink="http://www.w3.org/1999/xlink">
          <path d="M4 12h16" stroke-width="2" stroke-linecap="round" fill-rule="evenodd"/>
          <use xlink:href="#a"></use>
          <linearGradient id="g" gradientUnits="userSpaceOnUse"></linearGradient>
        </svg>
        """, properties: [])
        XCTAssertEqual(jsx, """
        <svg className="fd-icon" viewBox="0 0 24 24" aria-hidden="true" xmlnsXlink="http://www.w3.org/1999/xlink">
          <path d="M4 12h16" strokeWidth="2" strokeLinecap="round" fillRule="evenodd" />
          <use xlinkHref="#a"></use>
          <linearGradient id="g" gradientUnits="userSpaceOnUse"></linearGradient>
        </svg>
        """)
    }

    func testTextThatJSXWouldReadAsCodeIsWrittenOut() {
        let jsx = ComponentSource.jsx(of: """
        <p class="fd-note"><!-- a note -->Use { braces } and a > b, Tom &amp; Jerry &copy;</p>
        """, properties: [])
        XCTAssertEqual(jsx, """
        <p className="fd-note">Use {"{"} braces {"}"} and a &gt; b, Tom &amp; Jerry &copy;</p>
        """)
    }

    func testACommentOnItsOwnLineLeavesNoEmptyLine() {
        let jsx = ComponentSource.jsx(of: """
        <div class="fd-a">
          <!-- the heading
               of the card -->
          <h3>Title</h3> <!-- beside -->
          <p>Text</p>
        </div>
        """, properties: [])
        XCTAssertEqual(jsx, """
        <div className="fd-a">
          <h3>Title</h3>
          <p>Text</p>
        </div>
        """)
    }

    func testAnElementNameCannotBecomeAComponentName() {
        XCTAssertEqual(
            ComponentSource.jsx(of: "<DIV class=\"fd-a\"><Span>x</Span></DIV>", properties: []),
            "<div className=\"fd-a\"><span>x</span></div>")
    }

    /// JSX drops the white space around a line break. HTML shows it as one space.
    func testASpaceBetweenInlinePartsOnTwoLinesIsKept() {
        let jsx = ComponentSource.jsx(of: """
        <p class="fd-price">
          <strong>{{price}}</strong>
          <span>per month</span>
          {{note}}
          billed yearly
          <em>save</em>
        </p>
        <ul class="fd-list">
          <li>One</li>
          <li>Two</li>
        </ul>
        """, properties: ["price", "note"])
        XCTAssertEqual(jsx, """
        <p className="fd-price">
          <strong>{price}</strong>{" "}
          <span>per month</span>{" "}
          {note}{" "}
          billed yearly{" "}
          <em>save</em>
        </p>
        <ul className="fd-list">
          <li>One</li>
          <li>Two</li>
        </ul>
        """)
    }

    func testAnAttributeWithTextAndAPropertyBecomesATemplate() {
        let jsx = ComponentSource.jsx(
            of: "<a class=\"fd-link\" href=\"{{href}}\" title=\"Go to {{name}} &amp; `more` ${x}\" aria-label='Say \"hi\"'>x</a>",
            properties: ["href", "name"])
        XCTAssertEqual(
            jsx,
            "<a className=\"fd-link\" href={href} title={`Go to ${name} & \\`more\\` \\${x}`} aria-label=\"Say &quot;hi&quot;\">x</a>")
    }

    // MARK: - Names

    func testAPropertyNamedLikeAKeywordGetsAnotherLocalName() throws {
        let tag = spec("Tag", markup: "<span class=\"fd-tag {{class}}\">{{default}}</span>", properties: [
            ComponentProperty(name: "class", example: "is-new"), ComponentProperty(name: "default", example: "New")
        ])
        let code = try XCTUnwrap(ComponentSource.files(for: system([tag]), dialect: .reactTypeScript, folder: "ds")["ds/Tag.tsx"])
        XCTAssertTrue(code.contains("  class?: string;\n  default?: string;\n"))
        XCTAssertTrue(code.contains("export function Tag({ class: class_ = \"is-new\", default: default_ = \"New\" }: TagProps) {"))
        XCTAssertTrue(code.contains("<span className={`fd-tag ${class_}`}>{default_}</span>"))
    }

    func testEveryComponentGetsItsOwnCodeName() {
        let names = ComponentSource.codeNames(for: [
            spec("PricingCard", markup: "<i class=\"fd-pricing-card\"></i>"),
            spec("pricing card", markup: "<i class=\"fd-pricing-card\"></i>"),
            spec("FAQItem", markup: "<i class=\"fd-faq-item\"></i>"),
            spec("3 column grid", markup: "<i class=\"fd-3-column-grid\"></i>"),
            spec("hero/banner!", markup: "<i class=\"fd-hero-banner\"></i>")
        ])
        XCTAssertEqual(names, ["PricingCard", "PricingCard2", "FAQItem", "Component3ColumnGrid", "HeroBanner"])
    }

    func testAnExampleIsWrittenAsTextNotAsCode() throws {
        let risky = spec("Link", markup: "<a class=\"fd-link\" href=\"{{href}}\">{{label}}</a>", properties: [
            ComponentProperty(name: "href", example: "javascript:alert(1)"),
            ComponentProperty(name: "label", example: "He said \"hi\"\\ \n</script> ${x}")
        ])
        let code = try XCTUnwrap(ComponentSource.files(for: system([risky], name: "Ferro\nWeb */ x"), dialect: .reactTypeScript, folder: "ds")["ds/Link.tsx"])
        XCTAssertTrue(code.contains("href = \"#\""))
        XCTAssertTrue(code.contains(#"label = "He said \"hi\"\\ \n<\/script> ${x}""#), code)
        XCTAssertTrue(code.hasPrefix("// Written by Ferro Designer from the Ferro Web x design system."), code)
    }

    // MARK: - HTML and CSS

    func testAnotherStackGetsTheMarkupAndTheStyles() throws {
        let files = ComponentSource.files(for: system([pricingCard]), dialect: .html, folder: "design-system")
        XCTAssertEqual(files.keys.sorted(), ["design-system/components.css", "design-system/pricing-card.html", "design-system/storybook.html"])
        let markup = try XCTUnwrap(files["design-system/pricing-card.html"])
        XCTAssertTrue(markup.hasPrefix("""
        <!-- Written by Ferro Designer from the Ferro Web design system. Change the component there, not here.
             PricingCard. Each {{name}} is a property: title, price, href. -->
        <article class="fd-pricing-card">
        """), markup)
        XCTAssertTrue(markup.contains("href=\"{{href}}\">Choose {{title}}</a>"))
        XCTAssertTrue(markup.hasSuffix("</article>\n"))
    }

    func testNothingIsWrittenForASystemWithoutMarkup() {
        let plain = ComponentSpec(name: "Sketch", tierLabel: "Atom", states: [], collapsePx: 0, roleContract: "")
        XCTAssertEqual(ComponentSource.files(for: system([plain]), dialect: .reactTypeScript, folder: "ds"), [:])
    }
}
