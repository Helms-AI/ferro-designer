import XCTest
@testable import FerroDesignerKit

/// The Design System tab can show a system in its high-contrast variant.
final class VariantViewTests: XCTestCase {
    private func derivedSystem() -> DesignSystemModel {
        var ds = DesignSystemModel.blank(id: "shown", name: "Shown")
        ds.adoptDerivedColors(ColorScience.deriveThemeTwins(brandHex: "#4f8cff"), .replacingColors)
        ds.tokens.append(DesignToken(tier: .semantic, name: "color.link", dtcgType: "color", value: "{color.accent}"))
        ds.tokens.append(DesignToken(tier: .primitive, name: "radius.sm", dtcgType: "radius", value: "4px"))
        return ds
    }

    func testACopyShownInHighContrastReadsTheVariantInItsDarkMode() {
        let ds = derivedSystem()
        let shown = ds.viewed(as: .highContrast)

        for token in ds.tokens {
            XCTAssertEqual(
                shown.resolvedTokenValue(named: token.name, lightMode: false, fallback: ""),
                ds.resolvedTokenValue(named: token.name, variant: .highContrast, fallback: ""),
                token.name
            )
        }
        XCTAssertEqual(
            ColorScience.auditContrastMatrix(for: shown, lightMode: false),
            ColorScience.auditContrastMatrix(for: ds, variant: .highContrast)
        )
        XCTAssertEqual(shown.surfaceStepColors(lightMode: false), ds.surfaceStepColors(variant: .highContrast))
        XCTAssertEqual(shown.cssTokenValues(lightMode: false), ds.cssTokenValues(variant: .highContrast))
        XCTAssertEqual(shown.tokens, ds.tokens, "the copy changes no token")
        XCTAssertEqual(shown.lightTokenOverrides, ds.lightTokenOverrides)
    }

    func testACopyShownInDarkOrLightIsTheSystemItself() {
        let ds = derivedSystem()
        XCTAssertEqual(ds.viewed(as: .dark), ds)
        XCTAssertEqual(ds.viewed(as: .light), ds)
    }

    func testAColourIsScoredOnItsBackgroundInTheVariant() throws {
        let ds = derivedSystem()

        let text = try XCTUnwrap(ds.contrastOnItsBackground(tokenNamed: "color.text.primary", variant: .highContrast))
        XCTAssertEqual(text, 21, accuracy: 0.001, "white on black")

        let audit = ColorScience.auditContrastMatrix(for: ds, variant: .highContrast)
        let onAccent = try XCTUnwrap(audit.first { $0.foregroundToken == "color.on.accent" })
        XCTAssertEqual(
            try XCTUnwrap(ds.contrastOnItsBackground(tokenNamed: "color.on.accent", variant: .highContrast)),
            onAccent.wcagRatio, accuracy: 0.0001, "the card and the audit give one score"
        )
        XCTAssertEqual(
            ds.contrastOnItsBackground(tokenNamed: "color.accent", variant: .light),
            ds.contrastOnItsBackground(tokenNamed: "color.accent", lightMode: true)
        )
    }

    func testHighContrastSeedsNewColoursFromTheDarkAccent() {
        XCTAssertEqual(ThemeVariant.highContrast.seedVariant, .dark)
        XCTAssertEqual(ThemeVariant.dark.seedVariant, .dark)
        XCTAssertEqual(ThemeVariant.light.seedVariant, .light)

        // Deriving again while high contrast is shown must not move the system away from its brand colour.
        let ds = derivedSystem()
        let seed = ds.resolvedColorHex(named: "color.accent", variant: ThemeVariant.highContrast.seedVariant, fallback: "")
        XCTAssertEqual(
            ColorScience.deriveThemeTwins(brandHex: seed).dark["color.accent"],
            ds.resolvedColorHex(named: "color.accent", variant: .dark, fallback: "")
        )
        let highContrastAccent = ds.resolvedColorHex(named: "color.accent", variant: .highContrast, fallback: "")
        XCTAssertNotEqual(
            ColorScience.deriveThemeTwins(brandHex: highContrastAccent).dark["color.accent"],
            ds.resolvedColorHex(named: "color.accent", variant: .dark, fallback: ""),
            "the high-contrast accent is a derived colour, not a seed"
        )
    }
}

/// The store keeps which variant the Design System tab shows, and the preview tool sets it.
@MainActor
final class PreviewVariantStoreTests: XCTestCase {
    private let brand = "#4f8cff"

    func testHighContrastIsShownOnlyForASystemThatHasTheSet() throws {
        let harness = try ToolHarness()
        defer { harness.cleanUp() }
        let store = harness.store
        XCTAssertEqual(store.designSystemPreviewVariant, .dark)

        store.designSystemPreviewVariant = .highContrast
        XCTAssertEqual(store.designSystemPreviewVariant, .dark, "ferro-core has no high-contrast colours to show")

        store.applyDerivedThemeTwins(brandHex: brand, in: "ferro-core")
        store.designSystemPreviewVariant = .highContrast
        XCTAssertEqual(store.designSystemPreviewVariant, .highContrast)
        XCTAssertFalse(store.designSystemPreviewLightMode, "the variant sits on a dark canvas")

        store.undo()
        XCTAssertEqual(store.designSystemPreviewVariant, .dark, "the set is gone, so the preview is dark again")
    }

    func testChoosingLightOrDarkLeavesHighContrast() throws {
        let harness = try ToolHarness()
        defer { harness.cleanUp() }
        let store = harness.store
        store.applyDerivedThemeTwins(brandHex: brand, in: "ferro-core")
        store.designSystemPreviewVariant = .highContrast

        store.designSystemPreviewVariant = .light
        XCTAssertEqual(store.designSystemPreviewVariant, .light)
        XCTAssertTrue(store.designSystemPreviewLightMode)

        store.designSystemPreviewVariant = .highContrast
        XCTAssertEqual(store.designSystemPreviewVariant, .highContrast, "high contrast can be chosen again after light")
        // The App Designer has a dark and light picker that writes the light-mode flag.
        store.designSystemPreviewLightMode = true
        XCTAssertEqual(store.designSystemPreviewVariant, .light)
        store.designSystemPreviewLightMode = false
        XCTAssertEqual(store.designSystemPreviewVariant, .dark, "picking dark after light does not return to high contrast")

        store.designSystemPreviewVariant = .highContrast
        store.designSystemPreviewVariant = .dark
        XCTAssertEqual(store.designSystemPreviewVariant, .dark)
    }

    func testTheVariantIsKeptPerSystem() throws {
        let harness = try ToolHarness()
        defer { harness.cleanUp() }
        let store = harness.store
        store.applyDerivedThemeTwins(brandHex: brand, in: "ferro-core")
        store.designSystemPreviewVariant = .highContrast

        store.createDesignSystemFromTemplate(name: "Second")
        let second = try XCTUnwrap(store.designSystems.first { $0.id != "ferro-core" })
        store.selectDesignSystem(id: second.id)
        XCTAssertNotEqual(store.designSystemPreviewVariant, .highContrast, "the second system was never shown in high contrast")

        store.selectDesignSystem(id: "ferro-core")
        XCTAssertEqual(store.designSystemPreviewVariant, .highContrast)
    }

    func testThePreviewToolSetsAndReportsTheVariant() async throws {
        let harness = try ToolHarness()
        defer { harness.cleanUp() }

        let refused = await harness.call(.appPreviewOptionsSet, ["variant": "high-contrast"])
        XCTAssertTrue(refused.isError, "ferro-core has no high-contrast colours yet")
        XCTAssertTrue(refused.body["error"]?.textValue?.contains("ds_theme_twins_derive") == true, "\(refused.body)")

        await harness.call(.dsThemeTwinsDerive, ["brand": .string(brand)])
        let set = await harness.call(.appPreviewOptionsSet, ["variant": "high-contrast"])
        XCTAssertFalse(set.isError, "\(set.body)")
        XCTAssertEqual(set.body["variant"], "high-contrast")
        XCTAssertEqual(set.body["light_mode"], false)
        XCTAssertEqual(harness.store.designSystemPreviewVariant, .highContrast)

        let light = await harness.call(.appPreviewOptionsSet, ["variant": "light"])
        XCTAssertEqual(light.body["variant"], "light")
        XCTAssertEqual(light.body["light_mode"], true)

        let dark = await harness.call(.appPreviewOptionsSet, ["light_mode": false])
        XCTAssertEqual(dark.body["variant"], "dark", "the older flag still works")

        let both = await harness.call(.appPreviewOptionsSet, ["variant": "dark", "light_mode": true])
        XCTAssertTrue(both.isError, "two answers to one question")
        let unknown = await harness.call(.appPreviewOptionsSet, ["variant": "sepia"])
        XCTAssertTrue(unknown.isError)
    }

    func testTheStateToolReportsTheVariant() async throws {
        let harness = try ToolHarness()
        defer { harness.cleanUp() }
        await harness.call(.dsThemeTwinsDerive, ["brand": .string(brand)])
        harness.store.designSystemPreviewVariant = .highContrast

        let state = await harness.call(.studioStateGet)

        XCTAssertFalse(state.isError, "\(state.body)")
        XCTAssertEqual(state.body["preview_variant"], "high-contrast")
        XCTAssertEqual(state.body["preview_light_mode"], false)
    }
}

/// The Design System tab reads the variant from the store and opens the Art Direction sheet.
final class DesignSystemTabVariantSourceTests: XCTestCase {
    private func source(_ file: String) throws -> String {
        let app = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FerroDesigner", isDirectory: true)
        return try String(contentsOf: app.appendingPathComponent(file), encoding: .utf8)
    }

    func testThePreviewPickerOffersTheVariantsOfTheSystem() throws {
        let view = try source("DesignSystemStudioView.swift")
        XCTAssertTrue(view.contains("selection: $store.designSystemPreviewVariant"), "the picker writes the variant")
        XCTAssertTrue(view.contains("ForEach(ds.themeVariants)"), "the picker offers only the variants the system has")
        XCTAssertFalse(view.contains("selection: $store.designSystemPreviewLightMode"))
    }

    func testTheStageReadsItsColoursInTheVariant() throws {
        let view = try source("DesignSystemStudioView.swift")
        XCTAssertTrue(view.contains("ResolvedDesignTokens(system: ds, fallback: p, variant: variant"))
        XCTAssertTrue(view.contains("ContrastStanding(designSystem: ds, variant: variant)"))
        XCTAssertTrue(view.contains("swatchMiniChip(label: \"HC\""), "a colour card shows the high-contrast value beside dark and light")

        let craft = try source("DesignSystemCraftViews.swift")
        XCTAssertTrue(craft.contains("ColorScience.auditContrastMatrix(for: ds, variant: variant)"))
        XCTAssertTrue(craft.contains("ds.surfaceStepColors(variant: variant)"))
        XCTAssertFalse(craft.contains("autoFixContrastMatrix(lightMode: lightMode)"), "the fix never repairs another variant than the one shown")
    }

    func testTheTonalGeneratorStartsFromTheSeedVariant() throws {
        let view = try source("DesignSystemStudioView.swift")
        XCTAssertTrue(
            view.contains("ResolvedDesignTokens(system: ds, fallback: p, variant: variant.seedVariant)"),
            "the generator never seeds a ramp or a derived set from a high-contrast accent"
        )
    }

    func testACopyShownInAVariantIsMadeInOnePlace() throws {
        let app = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FerroDesigner", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: app, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        let users = try files.filter { try String(contentsOf: $0, encoding: .utf8).contains(".viewed(as:") }
            .map(\.lastPathComponent)
        XCTAssertEqual(users, ["FerroUIControlsView.swift"], "only the resolved tokens of a preview read a copy; nothing saves one")
    }

    func testExploreDirectionsOpensTheArtDirectionSheet() throws {
        let view = try source("DesignSystemStudioView.swift")
        XCTAssertTrue(view.contains("showArtDirectionSheet = true"), "the sheet can be reached")
        XCTAssertFalse(view.contains("flow: .creativeDirection"), "Explore Directions no longer starts the shared wizard")
    }
}
