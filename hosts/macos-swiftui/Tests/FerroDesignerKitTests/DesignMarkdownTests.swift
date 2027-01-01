import XCTest
@testable import FerroDesignerKit

/// A light DESIGN.md file in the published format, with made-up values.
private let lightFixture = """
---
version: alpha
name: Harbor
description: A calm paper canvas with one teal action colour: quiet, editorial, generous.

colors:
  primary: "#0f766e"
  primary-active: "#115e59"
  on-primary: "#ffffff"
  ink: "#1c1917"
  body: "#44403c"
  muted: "#78716c"
  hairline: "#e7e5e4"
  hairline-strong: "#a8a29e"
  canvas: "#fafaf9"
  surface-soft: "#f5f5f4"
  surface-card: "#ecebe9"
  accent-amber: "#d97706"
  error: "#b91c1c"

typography:
  display-xl:
    fontFamily: "Fraunces, Georgia, serif"
    fontSize: 64px
    fontWeight: 400
    lineHeight: 1.05
    letterSpacing: -1.5px
  body-md:
    fontFamily: "Inter, sans-serif"
    fontSize: 16px
    fontWeight: 400
    lineHeight: 1.55
    letterSpacing: 0
  code:
    fontFamily: "JetBrains Mono, monospace"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 1.6
    letterSpacing: 0

rounded:
  xs: 3px
  sm: 6px
  md: 10px
  lg: 14px
  pill: 9999px

spacing:
  xxs: 4px
  xs: 8px
  sm: 12px
  md: 20px
  lg: 28px
  section: 96px

components:
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    rounded: "{rounded.md}"
    padding: 12px 20px
  card:
    backgroundColor: "{colors.surface-card}"
    rounded: "{rounded.lg}"
---

## Overview

Harbor is a reading surface first. One teal action per view.

It stays quiet everywhere else.

## Do's and Don'ts

### Do
- Keep one teal action per view.
- Set long text on the paper canvas.

### Don't
- Don't use teal for decoration.

## Known Gaps

Dark mode is not specified.
"""

/// A dark file with the role names a second vendor uses.
private let darkFixture = """
---
version: alpha
name: Nightline
description: Near-black canvas, indigo action.
colors:
  primary: "#5e6ad2"
  primary-hover: "#828fff"
  on-primary: "#ffffff"
  ink: "#f7f8f8"
  ink-muted: "#d0d6e0"
  ink-subtle: "#8a8f98"
  canvas: "#010102"
  surface-1: "#0f1011"
  surface-2: "#141516"
  hairline: "#23252a"
rounded:
  md: 10px
---

## Overview

Dense and dark.
"""

final class DesignMarkdownReaderTests: XCTestCase {
    private func read(_ text: String) throws -> DesignMarkdownDocument {
        try DesignMarkdownReader().document(from: text)
    }

    func testReadsTheNameTheSummaryAndTheColourRolesInFileOrder() throws {
        let document = try read(lightFixture)
        XCTAssertEqual(document.name, "Harbor")
        XCTAssertEqual(document.formatVersion, "alpha")
        XCTAssertEqual(document.summary, "A calm paper canvas with one teal action colour: quiet, editorial, generous.")
        XCTAssertEqual(document.colors.prefix(3).map(\.role), ["primary", "primary-active", "on-primary"])
        XCTAssertEqual(document.color("primary"), "#0f766e")
        XCTAssertEqual(document.color("canvas"), "#fafaf9")
        XCTAssertNil(document.color("nope"))
        XCTAssertEqual(document.colors.count, 13)
    }

    func testReadsEachTypeStyle() throws {
        let display = try XCTUnwrap(read(lightFixture).typography.first)
        XCTAssertEqual(display, DesignMarkdownTypeStyle(
            role: "display-xl", fontFamily: "Fraunces, Georgia, serif", sizePx: 64, weight: 400,
            lineHeightPct: 105, letterSpacing: "-1.5px"
        ))
        XCTAssertEqual(try read(lightFixture).typography.map(\.role), ["display-xl", "body-md", "code"])
    }

    func testReadsTheRoundedAndSpacingScales() throws {
        let document = try read(lightFixture)
        XCTAssertEqual(document.rounded.map(\.role), ["xs", "sm", "md", "lg", "pill"])
        XCTAssertEqual(document.rounded.first { $0.role == "md" }?.value, "10px")
        XCTAssertEqual(document.spacing.map(\.value), ["4px", "8px", "12px", "20px", "28px", "96px"])
        XCTAssertEqual(document.spacing.last?.pixels, 96)
    }

    func testAComponentPropertyThatPointsAtAScaleReadsAsItsValue() throws {
        let button = try XCTUnwrap(read(lightFixture).components.first { $0.name == "button-primary" })
        XCTAssertEqual(button.value(of: "backgroundColor"), "#0f766e")
        XCTAssertEqual(button.value(of: "rounded"), "10px")
        XCTAssertEqual(button.value(of: "padding"), "12px 20px")
    }

    func testReadsTheProseSectionsByTitle() throws {
        let document = try read(lightFixture)
        XCTAssertEqual(document.sections.map(\.title), ["Overview", "Do's and Don'ts", "Known Gaps"])
        XCTAssertEqual(document.section("overview")?.paragraphs.first, "Harbor is a reading surface first. One teal action per view.")
        XCTAssertEqual(document.section("Do's and Don'ts")?.bullets, [
            "Keep one teal action per view.", "Set long text on the paper canvas.", "Don't use teal for decoration."
        ])
    }

    func testALightCanvasMakesALightDocumentAndADarkCanvasADarkOne() throws {
        XCTAssertTrue(try read(lightFixture).isLight)
        XCTAssertFalse(try read(darkFixture).isLight)
    }

    func testWindowsLineEndingsCommentsAndSingleQuotesAreRead() throws {
        let text = "---\r\nname: 'Quoted'\r\n# a comment\r\ncolors:\r\n  primary: '#ABCDEF' # brand\r\n  canvas: \"#fff\"\r\n---\r\n"
        let document = try read(text)
        XCTAssertEqual(document.name, "Quoted")
        XCTAssertEqual(document.color("primary"), "#abcdef")
        XCTAssertEqual(document.color("canvas"), "#ffffff")
    }

    func testAFoldedDescriptionIsJoinedIntoOneLine() throws {
        let text = "---\nname: Folded\ndescription: >\n  First line\n  second line.\ncolors:\n  primary: \"#112233\"\n---\n"
        XCTAssertEqual(try read(text).summary, "First line second line.")
    }

    func testTheDisplayNameDropsTheAnalysisSuffixSomeFilesCarry() throws {
        func displayName(_ name: String) throws -> String {
            try read("---\nname: \(name)\ncolors:\n  primary: \"#112233\"\n---\n").displayName
        }
        XCTAssertEqual(try displayName("Linear-design-analysis"), "Linear")
        XCTAssertEqual(try displayName("Vercel Analysis"), "Vercel")
        XCTAssertEqual(try displayName("Harbor"), "Harbor")
        XCTAssertEqual(try displayName("Analysis"), "Analysis")
    }

    func testAFileWithoutFrontMatterIsRefusedWithAReason() {
        XCTAssertThrowsError(try read("# Just notes\n\nNo tokens here.")) { error in
            XCTAssertEqual(error as? DesignMarkdownProblem, .noFrontMatter)
            XCTAssertEqual(error.localizedDescription, "This file has no front matter. A DESIGN.md file starts with its tokens between two --- lines.")
        }
    }

    func testAFileWithoutColoursIsRefused() {
        XCTAssertThrowsError(try read("---\nname: Empty\n---\n")) { error in
            XCTAssertEqual(error as? DesignMarkdownProblem, .noColors)
        }
    }

    func testAColourThatIsNotAHexValueIsKeptButHasNoHex() throws {
        let text = "---\nname: Mixed\ncolors:\n  primary: \"#112233\"\n  scrim: rgba(0, 0, 0, 0.4)\n---\n"
        let document = try read(text)
        XCTAssertEqual(document.colors.map(\.role), ["primary", "scrim"])
        XCTAssertNil(document.color("scrim"))
    }
}

final class DesignMarkdownPlanTests: XCTestCase {
    private func plan(
        _ text: String,
        on system: DesignSystemModel = .ferroCoreDefault(),
        layers: Set<DesignMarkdownLayer> = DesignMarkdownLayer.standard
    ) throws -> DesignMarkdownPlan {
        let document = try DesignMarkdownReader().document(from: text)
        return DesignMarkdownApplication(document: document, source: "https://example.test/harbor/DESIGN.md").plan(for: system, layers: layers)
    }

    private func value(_ token: String, light: Bool, in system: DesignSystemModel) -> String {
        system.resolvedTokenValue(named: token, lightMode: light, fallback: "")
    }

    private func lightness(_ hex: String) -> Double { PaletteRGB(hex: hex).toOklch().l }

    func testALightFileSetsTheLightSideFromItsRoles() throws {
        let result = try plan(lightFixture).result
        XCTAssertEqual(value("color.accent", light: true, in: result), "#0f766e")
        XCTAssertEqual(value("color.canvas", light: true, in: result), "#fafaf9")
        XCTAssertEqual(value("color.surface", light: true, in: result), "#ecebe9")
        XCTAssertEqual(value("color.elevated", light: true, in: result), "#f5f5f4")
        XCTAssertEqual(value("color.border", light: true, in: result), "#e7e5e4")
        XCTAssertEqual(value("color.text.primary", light: true, in: result), "#1c1917")
        XCTAssertEqual(value("color.text.secondary", light: true, in: result), "#44403c")
    }

    func testALightFileGetsADarkSideWorkedOutFromItsColours() throws {
        let plan = try plan(lightFixture)
        let canvas = value("color.canvas", light: false, in: plan.result)
        let text = value("color.text.primary", light: false, in: plan.result)
        let accent = value("color.accent", light: false, in: plan.result)
        XCTAssertLessThan(lightness(canvas), 0.3)
        XCTAssertGreaterThan(lightness(text), 0.85)
        XCTAssertNotEqual(accent, "#dc2626", "the old brand colour is gone from the dark side too")
        XCTAssertEqual(PaletteRGB(hex: accent).toOklch().h, PaletteRGB(hex: "#0f766e").toOklch().h, accuracy: 12)
        let change = try XCTUnwrap(plan.changes.first { $0.token == "color.canvas" && $0.light == false })
        XCTAssertEqual(change.origin, .derived)
        XCTAssertNil(change.role)
    }

    func testADarkFileSetsTheDarkSideAndGetsALightSideWorkedOut() throws {
        let plan = try plan(darkFixture)
        XCTAssertFalse(plan.documentIsLight)
        XCTAssertEqual(value("color.canvas", light: false, in: plan.result), "#010102")
        XCTAssertEqual(value("color.accent", light: false, in: plan.result), "#5e6ad2")
        XCTAssertEqual(value("color.surface", light: false, in: plan.result), "#0f1011")
        XCTAssertEqual(value("color.elevated", light: false, in: plan.result), "#141516")
        XCTAssertEqual(value("color.text.secondary", light: false, in: plan.result), "#d0d6e0")
        XCTAssertGreaterThan(lightness(value("color.canvas", light: true, in: plan.result)), 0.9)
    }

    func testAFileThatNamesBothSidesGivesItsOwnSideByTheSuffix() throws {
        let text = """
        ---
        name: Two Sides
        colors:
          primary: "#fcd535"
          ink: "#181a20"
          body-on-light: "#30343c"
          body-on-dark: "#eaecef"
          hairline-on-light: "#eaecef"
          hairline-on-dark: "#2b3139"
          canvas-light: "#ffffff"
          canvas-dark: "#0b0e11"
        ---
        """
        let plan = try plan(text)
        XCTAssertTrue(plan.documentIsLight)
        XCTAssertEqual(value("color.canvas", light: true, in: plan.result), "#ffffff")
        XCTAssertEqual(value("color.border", light: true, in: plan.result), "#eaecef")
        XCTAssertEqual(value("color.text.secondary", light: true, in: plan.result), "#30343c")
        XCTAssertEqual(plan.changes.first { $0.token == "color.text.secondary" && $0.light == true }?.role, "body-on-light")
    }

    func testANeutralNamedByItsColourCanBeTheSecondaryText() throws {
        let text = """
        ---
        name: Newsroom
        colors:
          primary: "#fa9000"
          ink: "#111111"
          charcoal: "#333333"
          slate: "#666666"
          night: "#0a0a0a"
          brand-teal: "#0d6e6e"
          canvas: "#ffffff"
        ---
        """
        let plan = try plan(text)
        XCTAssertEqual(value("color.text.secondary", light: true, in: plan.result), "#333333")
        XCTAssertEqual(plan.changes.first { $0.token == "color.text.secondary" && $0.light == true }?.role, "charcoal")
    }

    func testEachChangeNamesItsRoleAndItsOldValue() throws {
        let change = try XCTUnwrap(try plan(lightFixture).changes.first { $0.token == "color.accent" && $0.light == true })
        XCTAssertEqual(change, DesignMarkdownChange(
            token: "color.accent", light: true, before: "#b91c1c", after: "#0f766e", origin: .document, role: "primary"
        ))
    }

    func testAModeOverrideFollowsTheNewValue() throws {
        var system = DesignSystemModel.ferroCoreDefault()
        system.darkTokenOverrides["color.accent"] = "#ff0000"
        let result = try plan(darkFixture, on: system).result
        XCTAssertEqual(value("color.accent", light: false, in: result), "#5e6ad2")
        XCTAssertEqual(result.darkTokenOverrides["color.accent"], "#5e6ad2")
    }

    func testAMissingBasicColourIsCreated() throws {
        let system = DesignSystemModel.ferroCoreDefault()
        XCTAssertNil(system.tokens.first { $0.name == "color.on.accent" })
        let result = try plan(lightFixture, on: system).result
        XCTAssertEqual(value("color.on.accent", light: true, in: result), "#ffffff")
        XCTAssertEqual(result.tokens.first { $0.name == "color.on.accent" }?.tier, .semantic)
    }

    func testAFurtherColourIsSetOnlyWhereTheSystemHasIt() throws {
        var system = DesignSystemModel.ferroCoreDefault()
        XCTAssertNil(try plan(lightFixture, on: system).result.tokens.first { $0.name == "color.text.tertiary" })
        system.tokens.append(DesignToken(tier: .semantic, name: "color.text.tertiary", dtcgType: "color", value: "#7c8aa3"))
        system.tokens.append(DesignToken(tier: .semantic, name: "color.border.strong", dtcgType: "color", value: "#374359"))
        system.tokens.append(DesignToken(tier: .semantic, name: "color.accent.hover", dtcgType: "color", value: "#ef4444"))
        system.tokens.append(DesignToken(tier: .semantic, name: "color.accent.text", dtcgType: "color", value: "#f87171"))
        let result = try plan(lightFixture, on: system).result
        XCTAssertEqual(value("color.text.tertiary", light: true, in: result), "#78716c")
        XCTAssertEqual(value("color.border.strong", light: true, in: result), "#a8a29e")
        XCTAssertEqual(value("color.accent.hover", light: true, in: result), "#115e59")
        let link = value("color.accent.text", light: true, in: result)
        XCTAssertGreaterThanOrEqual(PaletteRGB.wcagContrastRatio(PaletteRGB(hex: link), PaletteRGB(hex: "#fafaf9")), 4.5)
    }

    func testAComponentTokenThatMatchedAChangedTokenNowPointsAtIt() throws {
        let plan = try plan(darkFixture)
        XCTAssertEqual(plan.result.tokens.first { $0.name == "input.border" }?.value, "{color.border}")
        XCTAssertEqual(value("input.border", light: false, in: plan.result), "#23252a")
        XCTAssertEqual(plan.result.tokens.first { $0.name == "card.radius" }?.value, "{radius.md}")
        XCTAssertEqual(plan.changes.first { $0.token == "input.border" }?.origin, .matched)
        XCTAssertEqual(plan.result.tokens.first { $0.name == "button.primary.bg" }?.value, "{color.accent}")
    }

    func testAPrimitiveThatHappensToMatchKeepsItsValue() throws {
        let result = try plan(darkFixture).result
        XCTAssertEqual(result.tokens.first { $0.name == "palette.forge.600" }?.value, "#dc2626")
    }

    func testTheLayersLimitWhatChanges() throws {
        let system = DesignSystemModel.ferroCoreDefault()
        let plan = try plan(lightFixture, on: system, layers: [.shape])
        XCTAssertEqual(plan.result.lightTokenOverrides, system.lightTokenOverrides)
        XCTAssertEqual(plan.result.typeScale, system.typeScale)
        XCTAssertEqual(value("color.accent", light: false, in: plan.result), "#dc2626")
        XCTAssertEqual(value("radius.md", light: false, in: plan.result), "10px")
        XCTAssertTrue(plan.changes.allSatisfy { $0.token.hasPrefix("radius.") || $0.token.hasPrefix("space.") || $0.token == "card.radius" })
    }

    func testTheShapeLayerSetsRadiusByNameAndSpacingByStep() throws {
        let result = try plan(lightFixture, layers: [.shape]).result
        func token(_ name: String) -> String? { result.tokens.first { $0.name == name }?.value }
        XCTAssertEqual(["radius.none", "radius.xs", "radius.sm", "radius.md", "radius.lg", "radius.pill"].map(token), ["0px", "3px", "6px", "10px", "14px", "9999px"])
        XCTAssertEqual((1...8).map { token("space.\($0)") }, ["4px", "8px", "12px", "20px", "28px", "32px", "48px", "96px"])
    }

    func testTheTypeLayerSetsTheFontsAndTheTypeScale() throws {
        var system = DesignSystemModel.ferroCoreDefault()
        system.tokens.append(DesignToken(tier: .semantic, name: "font.display", dtcgType: "fontFamily", value: "Syne"))
        system.darkTokenOverrides["font.display"] = "Space Grotesk"
        let plan = try plan(lightFixture, on: system, layers: [.typography])
        // The font the system had stays in the stack, so a page that does not load the new font keeps its look.
        XCTAssertEqual(plan.result.fontFamilies, ["display": "Fraunces, Georgia, Space Grotesk, serif", "sans": "Inter, sans-serif", "mono": "JetBrains Mono, monospace"])
        XCTAssertEqual(value("font.display", light: false, in: plan.result), "Fraunces, Georgia, Space Grotesk, serif")
        XCTAssertEqual(value("font.display", light: true, in: plan.result), "Fraunces, Georgia, Space Grotesk, serif")
        XCTAssertEqual(plan.changes.first { $0.token == "font.display" }?.before, "Space Grotesk")
        let again = try self.plan(lightFixture, on: plan.result, layers: [.typography])
        XCTAssertFalse(again.changesTheSystem, "\(again.changes)")
        XCTAssertEqual(plan.result.typeScale.map(\.role), ["Display xl", "Body md", "Code"])
        XCTAssertEqual(plan.result.typeScale.first, TypeScaleEntry(
            role: "Display xl", family: "Fraunces, Georgia, serif", sizePx: 64, weight: 400, lineHeightPct: 105,
            tracking: "-1.5px", fontCategory: "display"
        ))
        XCTAssertEqual(plan.result.typeScale.last?.fontCategory, "mono")
        XCTAssertTrue(plan.notes.contains { $0.contains("Fraunces") && $0.contains("loads") }, "\(plan.notes)")
    }

    func testTryingASecondFileDoesNotKeepTheFirstFilesFonts() throws {
        var system = DesignSystemModel.ferroCoreDefault()
        system.tokens.append(DesignToken(tier: .semantic, name: "font.display", dtcgType: "fontFamily", value: "Space Grotesk"))
        let first = try plan(lightFixture, on: system, layers: [.typography]).result
        let second = lightFixture
            .replacingOccurrences(of: "name: Harbor", with: "name: Quay")
            .replacingOccurrences(of: "Fraunces, Georgia, serif", with: "Tiempos, serif")
        let result = try plan(second, on: first, layers: [.typography]).result
        XCTAssertEqual(value("font.display", light: false, in: result), "Tiempos, Space Grotesk, serif")
    }

    func testTheRulesLayerAddsTheFileRulesOnce() throws {
        let system = DesignSystemModel.ferroCoreDefault()
        let once = try plan(lightFixture, on: system, layers: [.guidance])
        XCTAssertEqual(Array(once.result.principles.suffix(3)), [
            "Keep one teal action per view.", "Set long text on the paper canvas.", "Don't use teal for decoration."
        ])
        XCTAssertEqual(once.result.principles.count, system.principles.count + 3)
        XCTAssertEqual(once.rulesAdded.count, 3)
        let twice = try plan(lightFixture, on: once.result, layers: [.guidance])
        XCTAssertEqual(twice.result.principles, once.result.principles)
        XCTAssertTrue(twice.rulesAdded.isEmpty)
    }

    func testTheSystemRecordsWhereTheDesignCameFrom() throws {
        let result = try plan(lightFixture).result
        let reference = try XCTUnwrap(result.references.first)
        XCTAssertEqual(reference.source, "design-md")
        XCTAssertEqual(reference.title, "Harbor")
        XCTAssertEqual(reference.urlOrPath, "https://example.test/harbor/DESIGN.md")
        XCTAssertEqual(reference.notes, "Applied: Colors, Type, Shape and spacing. Fonts: Fraunces, Georgia, JetBrains Mono, Inter")
    }

    func testThePlanNamesTheRolesThatFoundNoPlace() throws {
        let plan = try plan(lightFixture)
        XCTAssertEqual(plan.unusedColorRoles, ["primary-active", "muted", "hairline-strong", "accent-amber", "error"])
    }

    func testApplyingTheSameFileAgainChangesNothing() throws {
        let first = try plan(lightFixture)
        let second = try plan(lightFixture, on: first.result)
        XCTAssertTrue(second.changes.isEmpty, "\(second.changes)")
        XCTAssertEqual(second.result, first.result)
        XCTAssertFalse(second.changesTheSystem)
        XCTAssertTrue(first.changesTheSystem)
    }

    func testTheAfterStylesheetCarriesTheFileColours() throws {
        let css = DesignPreviewStylesheet(designSystem: try plan(lightFixture).result).css(pageIsLight: true)
        XCTAssertTrue(css.contains("--color-accent: #0f766e;"), css)
        XCTAssertTrue(css.contains("--color-canvas: #fafaf9;"), css)
        XCTAssertTrue(css.contains("--font-display: Fraunces, Georgia, serif;"), css)
    }

    func testTheSummarySaysWhatWasTakenAndWhatWasWorkedOut() throws {
        let plan = try plan(lightFixture)
        XCTAssertEqual(
            plan.summary,
            "Harbor is a light design. It sets 8 colors, 3 fonts, 5 radius steps and 3 spacing steps in Ferro Core. The dark side is worked out from the file's colors."
        )
        XCTAssertEqual(try self.plan(lightFixture, on: plan.result).summary, "Ferro Core already follows Harbor.")
    }

    func testTextThatIsHardToReadIsReported() throws {
        let faint = lightFixture.replacingOccurrences(of: "ink: \"#1c1917\"", with: "ink: \"#c8c8c8\"")
        let plan = try plan(faint)
        XCTAssertTrue(plan.notes.contains { $0.hasPrefix("Contrast is below the system's floor in light mode: color.text.primary on color.canvas") }, "\(plan.notes)")
        XCTAssertFalse(try self.plan(lightFixture).notes.contains { $0.hasPrefix("Contrast") })
    }
}

/// A library held in memory, with the checksums a real index would carry.
struct FakeDesignMarkdownLibrary: DesignMarkdownLibrary {
    var files: [String: String] = ["harbor": lightFixture, "nightline.app": darkFixture, "night-owl": darkFixture]

    func entries() async throws -> [DesignMarkdownLibraryEntry] {
        files.keys.sorted().map {
            DesignMarkdownLibraryEntry(id: $0, url: URL(string: "https://library.test/design-md/\($0)/DESIGN.md")!, sha256: "")
        }
    }

    func text(of entry: DesignMarkdownLibraryEntry) async throws -> String {
        guard let text = files[entry.id] else { throw DesignMarkdownLibraryProblem.unknownDesign(entry.id, suggestions: []) }
        return text
    }
}

final class DesignMarkdownLibraryTests: XCTestCase {
    private let indexURL = URL(string: "https://library.test/.well-known/agent-skills/index.json")!

    private func library(index: String, files: [String: String] = [:]) -> PublicDesignMarkdownLibrary {
        let indexURL = indexURL
        return PublicDesignMarkdownLibrary(indexURL: indexURL) { url in
            if url == indexURL { return Data(index.utf8) }
            guard let text = files[url.absoluteString] else { throw URLError(.fileDoesNotExist) }
            return Data(text.utf8)
        }
    }

    private func index(_ skills: [[String: String]]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: ["skills": skills]), as: UTF8.self)
    }

    private func entry(_ name: String, url: String, sha256: String = "") -> [String: String] {
        ["name": name, "type": "design-system", "url": url, "sha256": sha256]
    }

    func testListsTheDesignFilesOfTheIndexAndNothingElse() async throws {
        let library = library(index: try index([
            entry("harbor/DESIGN", url: "https://library.test/design-md/harbor/DESIGN.md"),
            entry("elsewhere/DESIGN", url: "https://other.test/design-md/elsewhere/DESIGN.md"),
            entry("plain/DESIGN", url: "http://library.test/design-md/plain/DESIGN.md"),
            entry("harbor/README", url: "https://library.test/design-md/harbor/README.md"),
            ["name": "tool/DESIGN", "type": "agent-skill", "url": "https://library.test/design-md/tool/DESIGN.md"]
        ]))
        let entries = try await library.entries()
        XCTAssertEqual(entries.map(\.id), ["harbor"])
        XCTAssertEqual(entries.first?.url.absoluteString, "https://library.test/design-md/harbor/DESIGN.md")
    }

    func testAnIndexThatCannotBeReadIsReported() async {
        do {
            _ = try await library(index: "<html>not json</html>").entries()
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? DesignMarkdownLibraryProblem, .unreadableIndex)
        }
    }

    func testAFileIsReturnedWhenItsChecksumMatches() async throws {
        let address = "https://library.test/design-md/harbor/DESIGN.md"
        let digest = DesignMarkdownLibraryEntry.sha256(of: Data(lightFixture.utf8))
        let library = library(index: try index([entry("harbor/DESIGN", url: address, sha256: "sha256-\(digest)")]), files: [address: lightFixture])
        let found = try await library.entries()
        let text = try await library.text(of: try XCTUnwrap(found.first))
        XCTAssertEqual(text, lightFixture)
    }

    func testAFileWhoseChecksumDoesNotMatchIsRefused() async throws {
        let address = "https://library.test/design-md/harbor/DESIGN.md"
        let library = library(index: try index([entry("harbor/DESIGN", url: address, sha256: "sha256-\(String(repeating: "0", count: 64))")]), files: [address: lightFixture])
        let found = try await library.entries()
        do {
            _ = try await library.text(of: try XCTUnwrap(found.first))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? DesignMarkdownLibraryProblem, .checksumMismatch("harbor"))
            XCTAssertEqual(error.localizedDescription, "The file for harbor is not the one the library lists, so it was not used.")
        }
    }

    func testAnEntryThatPointsAwayFromTheLibraryIsNotFetched() async {
        let stray = DesignMarkdownLibraryEntry(id: "stray", url: URL(string: "https://other.test/DESIGN.md")!, sha256: "")
        do {
            _ = try await library(index: "{}").text(of: stray)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? DesignMarkdownLibraryProblem, .untrustedAddress("https://other.test/DESIGN.md"))
        }
    }

    func testANameResolvesExactlyThenWithoutCaseThenByUniqueStart() async throws {
        let library = FakeDesignMarkdownLibrary()
        let harbor = try await library.entry(named: "Harbor")
        XCTAssertEqual(harbor.id, "harbor")
        let nightline = try await library.entry(named: "nightline")
        XCTAssertEqual(nightline.id, "nightline.app")
        do {
            _ = try await library.entry(named: "night")
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? DesignMarkdownLibraryProblem, .unknownDesign("night", suggestions: ["night-owl", "nightline.app"]))
            XCTAssertEqual(error.localizedDescription, "The library has no design named night. Close matches: night-owl, nightline.app.")
        }
    }

    func testSearchMatchesAnyPartOfTheNameWithoutCase() async throws {
        let entries = try await FakeDesignMarkdownLibrary().entries()
        XCTAssertEqual(entries.matching("NIGHT").map(\.id), ["night-owl", "nightline.app"])
        XCTAssertEqual(entries.matching("  ").count, 3)
    }
}

@MainActor
final class DesignMarkdownToolsTests: XCTestCase {
    private var h: ToolHarness!

    override func setUp() async throws {
        h = try ToolHarness(designMarkdownLibrary: FakeDesignMarkdownLibrary())
    }

    override func tearDown() async throws {
        h.cleanUp()
        h = nil
    }

    private func onDisk() throws -> DesignSystemModel {
        try XCTUnwrap(h.store.persistence.loadDesignSystems().first { $0.id == "ferro-core" })
    }

    func testTheLibraryToolListsNamesThatMatch() async {
        let all = await h.call(.designMdLibrary)
        XCTAssertFalse(all.isError)
        XCTAssertEqual(all.body["count"], 3)
        XCTAssertEqual(all.body["designs"], ["harbor", "night-owl", "nightline.app"])
        let some = await h.call(.designMdLibrary, ["query": "harb"])
        XCTAssertEqual(some.body["designs"], ["harbor"])
    }

    func testThePlanToolShowsTheChangesAndSavesNothing() async throws {
        let before = try onDisk()
        let res = await h.call(.designMdPlan, ["content": .string(lightFixture)])
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["design"], "Harbor")
        XCTAssertEqual(res.body["mode"], "light")
        XCTAssertEqual(res.body["would_change"], true)
        XCTAssertEqual(res.body["summary"]?.textValue?.hasPrefix("Harbor is a light design. It sets 8 colors"), true)
        let changes = try XCTUnwrap(res.body["changes"]?.arrayValue)
        XCTAssertTrue(changes.contains([
            "token": "color.accent", "mode": "light", "before": "#b91c1c", "after": "#0f766e", "from": "document", "role": "primary"
        ]), "\(changes)")
        XCTAssertEqual(res.body["unused_roles"], ["primary-active", "muted", "hairline-strong", "accent-amber", "error"])
        XCTAssertEqual(try onDisk(), before)
        XCTAssertEqual(h.store.designSystems.first { $0.id == "ferro-core" }, before)
    }

    func testTheApplyToolChangesTheSystemSavesItAndFeedsTheAfterSide() async throws {
        let res = await h.call(.designMdApply, ["content": .string(lightFixture)])
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["changed"], true)
        XCTAssertEqual(res.body["system"], "ferro-core")
        XCTAssertEqual(try onDisk().lightTokenOverrides["color.accent"], "#0f766e")
        XCTAssertEqual(try onDisk().references.first?.title, "Harbor")
        let css = try XCTUnwrap(h.store.designPreviewStylesheet).css(pageIsLight: true)
        XCTAssertTrue(css.contains("--color-accent: #0f766e;"), css)

        let again = await h.call(.designMdApply, ["content": .string(lightFixture)])
        XCTAssertEqual(again.body["changed"], false)
        XCTAssertEqual(again.body["summary"], "Ferro Core already follows Harbor.")
    }

    func testApplyingCanBeUndone() async throws {
        let before = try onDisk()
        await h.call(.designMdApply, ["content": .string(lightFixture)])
        XCTAssertTrue(h.store.canUndo)
        h.store.undo()
        XCTAssertEqual(h.store.designSystems.first { $0.id == "ferro-core" }?.tokens, before.tokens)
    }

    func testAFileIsTakenFromTheLibraryByName() async throws {
        let res = await h.call(.designMdApply, ["name": "nightline", "layers": ["colors"]])
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["design"], "Nightline")
        XCTAssertEqual(res.body["layers"], ["colors"])
        let saved = try onDisk()
        XCTAssertEqual(saved.tokens.first { $0.name == "color.canvas" }?.value, "#010102")
        XCTAssertEqual(saved.tokens.first { $0.name == "radius.md" }?.value, "8px", "the shape layer was not asked for")
        XCTAssertEqual(saved.references.first?.urlOrPath, "https://library.test/design-md/nightline.app/DESIGN.md")
    }

    func testAFileIsReadFromAPath() async throws {
        let file = h.root.appendingPathComponent("DESIGN.md")
        try lightFixture.write(to: file, atomically: true, encoding: .utf8)
        let res = await h.call(.designMdPlan, ["path": .string(file.path)])
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["design"], "Harbor")
        XCTAssertEqual(res.body["source"], .string(file.path))
    }

    func testExactlyOneSourceIsNeeded() async {
        let none = await h.call(.designMdPlan)
        XCTAssertEqual(none.body["error"], "give exactly one of name, path or content")
        let two = await h.call(.designMdPlan, ["name": "harbor", "content": .string(lightFixture)])
        XCTAssertEqual(two.body["error"], "give exactly one of name, path or content")
    }

    func testAnUnknownLayerNamesTheValidOnes() async {
        let res = await h.call(.designMdApply, ["content": .string(lightFixture), "layers": ["sound"]])
        XCTAssertTrue(res.isError)
        XCTAssertEqual(res.body["error"], "invalid layers: 'sound' is not one of colors, typography, shape, guidance")
    }

    func testAFileThatCannotBeReadSaysWhy() async {
        let res = await h.call(.designMdPlan, ["content": "# Just notes"])
        XCTAssertTrue(res.isError)
        XCTAssertEqual(res.body["error"], "This file has no front matter. A DESIGN.md file starts with its tokens between two --- lines.")
    }

    func testACommandLineCallerNeedsTheNetworkSwitchForTheLibrary() async throws {
        let listed = await h.call(.designMdLibrary, origin: .cli)
        XCTAssertTrue(listed.isError)
        let byName = await h.call(.designMdApply, ["name": "harbor"], origin: .cli)
        XCTAssertTrue(byName.isError)
        XCTAssertEqual(byName.body["error"], "connector_network is off; turn it on in Settings > CLI/MCP or pass its --allow flag")
        let pasted = await h.call(.designMdApply, ["content": .string(lightFixture)], origin: .cli)
        XCTAssertFalse(pasted.isError, "a pasted file needs no network: \(pasted.body)")
    }

    func testEveryToolIsRegisteredWithACommand() {
        let ids: [StudioCapabilityID] = [.designMdLibrary, .designMdPlan, .designMdApply]
        for id in ids {
            let descriptor = StudioToolRegistry.tool(for: id)?.descriptor
            XCTAssertEqual(descriptor?.cliVerb, "design-md", id.rawValue)
        }
        XCTAssertEqual(StudioToolRegistry.tool(for: .designMdPlan)?.descriptor.mutatesDisk, false)
        XCTAssertEqual(StudioToolRegistry.tool(for: .designMdApply)?.descriptor.mutatesDisk, true)
    }
}
