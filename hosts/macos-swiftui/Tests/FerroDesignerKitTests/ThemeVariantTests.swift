import CryptoKit
import XCTest
@testable import FerroDesignerKit

/// A design system keeps a high-contrast set of colours next to its dark and light sets. The set is stored,
/// resolved, checked and exported like the other two.
final class ThemeVariantTests: XCTestCase {
    private let brand = "#4f8cff"
    private var twins: DerivedThemeTwins { ColorScience.deriveThemeTwins(brandHex: brand) }

    /// A system whose only colours are the ones derived from the brand colour.
    private func derivedSystem() -> DesignSystemModel {
        var ds = DesignSystemModel.blank(id: "variants", name: "Variants")
        ds.adoptDerivedColors(twins, .replacingColors)
        return ds
    }

    /// A dark and light system with no high-contrast values.
    private func twoModeSystem() -> DesignSystemModel {
        var ds = DesignSystemModel.blank(id: "two", name: "Two", paletteID: .ferro)
        ds.tokens = [
            DesignToken(tier: .primitive, name: "palette.red", dtcgType: "color", value: "#dc2626"),
            DesignToken(tier: .semantic, name: "color.canvas", dtcgType: "color", value: "#0b0d12"),
            DesignToken(tier: .semantic, name: "color.accent", dtcgType: "color", value: "{palette.red}"),
            DesignToken(tier: .primitive, name: "radius.sm", dtcgType: "radius", value: "4px")
        ]
        ds.lightTokenOverrides = ["color.canvas": "#ffffff", "color.accent": "#b91c1c"]
        ds.darkTokenOverrides = [:]
        return ds
    }

    private func merge(_ ds: DesignSystemModel, into current: String) -> TokenFileSync {
        let path = "src/theme/tokens.css"
        return TokenFileMerge.merge(
            ds, into: current, path: path, canonical: ds.expectedTokenFileContent(platformTarget: "web-react", syncPath: path)
        )
    }

    // MARK: - Storing the set

    func testDerivedColoursKeepAllThreeSets() {
        let ds = derivedSystem()

        XCTAssertEqual(ds.highContrastTokenOverrides, twins.highContrast, "the high-contrast set is stored, not dropped")
        XCTAssertEqual(ds.lightTokenOverrides, twins.light)
        XCTAssertEqual(ds.darkTokenOverrides, twins.dark)
        XCTAssertEqual(
            ds.tokens.prefix(5).map(\.name),
            ["color.canvas", "color.surface", "color.elevated", "color.accent", "color.text.primary"]
        )
        XCTAssertEqual(ds.tokens.filter { $0.dtcgType == "color" }.count, twins.dark.count, "no earlier colour stays")
        XCTAssertTrue(ds.hasHighContrastColors)
        XCTAssertEqual(ds.themeVariants, [.dark, .light, .highContrast])
    }

    func testDerivedColoursCanKeepTheOtherColoursOfTheSystem() {
        var ds = twoModeSystem()
        ds.adoptDerivedColors(twins, .keepingOtherColors, usage: "Derived")

        XCTAssertEqual(ds.tokens.first { $0.name == "palette.red" }?.value, "#dc2626", "a colour with another name stays")
        XCTAssertEqual(ds.tokens.first { $0.name == "radius.sm" }?.value, "4px")
        XCTAssertEqual(ds.tokens.filter { $0.name == "color.canvas" }.count, 1, "a token of the same name is replaced")
        XCTAssertEqual(ds.tokens.first { $0.name == "color.canvas" }?.value, twins.dark["color.canvas"])
        XCTAssertEqual(ds.tokens.first { $0.name == "color.canvas" }?.usage, "Derived")
        XCTAssertEqual(ds.lightTokenOverrides["color.accent"], twins.light["color.accent"])
        XCTAssertEqual(ds.highContrastTokenOverrides, twins.highContrast)
    }

    func testASystemWithoutHighContrastValuesHasTwoVariants() {
        let ds = twoModeSystem()
        XCTAssertFalse(ds.hasHighContrastColors)
        XCTAssertEqual(ds.themeVariants, [.dark, .light])
        XCTAssertEqual(ThemeVariant.highContrast.label, "High contrast")
        XCTAssertEqual(ThemeVariant(lightMode: true), .light)
        XCTAssertEqual(ThemeVariant(lightMode: false), .dark)
    }

    func testTheSetSurvivesASaveAndALoad() throws {
        let ds = derivedSystem()
        let loaded = try JSONDecoder().decode(DesignSystemModel.self, from: JSONEncoder().encode(ds))
        XCTAssertEqual(loaded.highContrastTokenOverrides, twins.highContrast)

        // A file saved before the variant existed.
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(ds)) as? [String: Any])
        object["highContrastTokenOverrides"] = nil
        let older = try JSONDecoder().decode(DesignSystemModel.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(older.highContrastTokenOverrides, [:])
        XCTAssertEqual(older.themeVariants, [.dark, .light])
    }

    func testTheLockCoversTheSetAndDoesNotChangeForASystemWithoutIt() {
        func sha(_ text: String) -> String {
            SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        }
        var ds = DesignSystemModel(
            id: "lock", name: "Lock", version: "0.1.0", defaultTheme: "ferro", principles: [], tokens: [],
            darkTokenOverrides: ["color.canvas": "#0b0d12"], typeScale: [], components: []
        )
        let before = "ferro-ds-lock-v1|lock|0.1.0|ferro|dark:color.canvas=#0b0d12"
        XCTAssertEqual(ds.computeLockSha256(), sha(before), "a system without the set keeps the lock it had")

        ds.highContrastTokenOverrides = ["color.text.primary": "#ffffff", "color.canvas": "#000000"]
        XCTAssertEqual(
            ds.computeLockSha256(),
            sha(before + "|high-contrast:color.canvas=#000000|high-contrast:color.text.primary=#ffffff"),
            "a change to a high-contrast value changes the lock"
        )
    }

    func testRemovingATokenRemovesItsValueInEveryVariant() {
        var ds = derivedSystem()
        ds.removeToken(named: "color.accent")

        XCTAssertNil(ds.tokens.first { $0.name == "color.accent" })
        XCTAssertNil(ds.darkTokenOverrides["color.accent"])
        XCTAssertNil(ds.lightTokenOverrides["color.accent"])
        XCTAssertNil(ds.highContrastTokenOverrides["color.accent"], "no value stays behind for a token that is gone")
        XCTAssertEqual(ds.highContrastTokenOverrides["color.canvas"], "#000000")
    }

    // MARK: - Reading a value

    func testAValueIsReadFromItsVariant() {
        let ds = derivedSystem()

        XCTAssertEqual(ds.resolvedTokenValue(named: "color.canvas", variant: .highContrast, fallback: ""), "#000000")
        XCTAssertEqual(ds.resolvedColorHex(named: "color.text.primary", variant: .highContrast, fallback: ""), "#ffffff")
        for name in ["color.canvas", "color.accent", "color.text.muted"] {
            XCTAssertEqual(
                ds.resolvedTokenValue(named: name, variant: .dark, fallback: ""),
                ds.resolvedTokenValue(named: name, lightMode: false, fallback: "")
            )
            XCTAssertEqual(
                ds.resolvedTokenValue(named: name, variant: .light, fallback: ""),
                ds.resolvedTokenValue(named: name, lightMode: true, fallback: "")
            )
        }
        XCTAssertNotEqual(
            ds.resolvedTokenValue(named: "color.canvas", variant: .dark, fallback: ""), "#000000",
            "the dark variant keeps its own canvas"
        )
    }

    func testATokenWithoutAHighContrastValueKeepsItsDarkValue() {
        var ds = derivedSystem()
        ds.tokens.append(DesignToken(tier: .primitive, name: "radius.sm", dtcgType: "radius", value: "4px"))
        ds.tokens.append(DesignToken(tier: .semantic, name: "color.link", dtcgType: "color", value: "{color.accent}"))
        ds.lightTokenOverrides["radius.sm"] = "6px"

        XCTAssertEqual(ds.resolvedTokenValue(named: "radius.sm", variant: .highContrast, fallback: ""), "4px")
        XCTAssertEqual(
            ds.resolvedTokenValue(named: "color.link", variant: .highContrast, fallback: ""),
            twins.highContrast["color.accent"],
            "a reference is followed inside the variant"
        )
        XCTAssertEqual(ds.resolvedTokenValue(named: "nothing", variant: .highContrast, fallback: "none"), "none")
    }

    func testAHighContrastValueCanPointToAnotherToken() {
        var ds = derivedSystem()
        ds.tokens.append(DesignToken(tier: .primitive, name: "palette.signal", dtcgType: "color", value: "#ffee00"))
        ds.highContrastTokenOverrides["color.accent"] = "{palette.signal}"

        XCTAssertEqual(ds.resolvedColorHex(named: "color.accent", variant: .highContrast, fallback: ""), "#ffee00")
    }

    // MARK: - Checking contrast

    func testTheAuditReadsTheColoursOfTheVariant() throws {
        let ds = derivedSystem()

        let audit = ColorScience.auditContrastMatrix(for: ds, variant: .highContrast)
        let text = try XCTUnwrap(audit.first { $0.foregroundToken == "color.text.primary" && $0.backgroundToken == "color.canvas" })
        XCTAssertEqual(text.foregroundHex, "#ffffff")
        XCTAssertEqual(text.backgroundHex, "#000000")
        XCTAssertEqual(text.wcagRatio, 21, accuracy: 0.001)

        XCTAssertEqual(
            ColorScience.auditContrastMatrix(for: ds, variant: .dark),
            ColorScience.auditContrastMatrix(for: ds, lightMode: false)
        )
        XCTAssertEqual(
            ColorScience.auditContrastMatrix(for: ds, variant: .light),
            ColorScience.auditContrastMatrix(for: ds, lightMode: true)
        )
    }

    func testTheDerivedHighContrastSetReachesAAAOnEveryPair() {
        let standing = ContrastStanding(designSystem: derivedSystem(), variant: .highContrast)

        XCTAssertEqual(standing.grade, .passing(.aaa), standing.detail)
        XCTAssertEqual(standing.label, "WCAG AAA")
        XCTAssertEqual(
            ContrastStanding(designSystem: derivedSystem(), variant: .light),
            ContrastStanding(designSystem: derivedSystem(), lightMode: true)
        )
    }

    // MARK: - Surfaces and stylesheets

    func testSurfaceLevelsFollowTheVariant() {
        let levels = derivedSystem().surfaceStepColors(variant: .highContrast)

        XCTAssertEqual(levels.prefix(3).map(\.value), ["#000000", "#0a0a0a", "#161616"])
        XCTAssertEqual(levels.prefix(3).map(\.token), ["color.canvas", "color.surface", "color.elevated"])
        XCTAssertEqual(
            levels.last?.value, derivedSystem().surfaceStepColors(lightMode: false).last?.value,
            "a level without a token keeps its dark colour"
        )
    }

    func testTheStylesheetValuesFollowTheVariant() {
        let values = derivedSystem().cssTokenValues(variant: .highContrast)
        func value(_ name: String) -> String? { values.first { $0.name == name }?.value }

        XCTAssertEqual(value("--color-canvas"), "#000000")
        XCTAssertEqual(value("--color-text-primary"), "#ffffff")
        XCTAssertEqual(value("--elevation-0-bg"), "#000000")
        XCTAssertEqual(
            derivedSystem().cssTokenValues(variant: .light).map(\.value),
            derivedSystem().cssTokenValues(lightMode: true).map(\.value)
        )
    }

    func testTheWebStylesheetGetsAHighContrastBlockOnlyWhenTheSystemHasTheSet() {
        let with = StudioCommandExecutor.generateWebCSS(for: derivedSystem())
        XCTAssertTrue(with.contains("html[data-theme=\"high-contrast\"] {\n  --color-canvas: #000000;"), with)
        XCTAssertEqual(with.components(separatedBy: "html[data-theme=").count - 1, 3)
        XCTAssertEqual(merge(derivedSystem(), into: with).changes, [], "the export is in step with itself")

        let without = StudioCommandExecutor.generateWebCSS(for: twoModeSystem())
        XCTAssertFalse(without.contains("high-contrast"))
        XCTAssertEqual(without.components(separatedBy: "html[data-theme=").count - 1, 2)
    }

    @MainActor
    func testWebCSSExportOnlyIncludesTheRequestedVariant() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let ds = derivedSystem()
        _ = try h.store.persistence.saveDesignSystem(ds)
        let args: [String: ToolValue] = ["system": .string(ds.id), "target": .string("web-css")]
        let all = await h.call(.exportBundle, args)
        XCTAssertEqual(all.body["content"]?.textValue, StudioCommandExecutor.generateWebCSS(for: ds))
        for mode in ds.themeVariants {
            var selected = args
            selected["variant"] = .string(mode.rawValue)
            let result = await h.call(.exportBundle, selected)
            let css = try XCTUnwrap(result.body["content"]?.textValue)
            XCTAssertEqual(css.components(separatedBy: "html[data-theme=").count - 1, 1, mode.rawValue)
            XCTAssertTrue(css.contains(ds.cssBlock(selector: "html[data-theme=\"\(mode.rawValue)\"]", variant: mode)))
        }
    }

    @MainActor
    func testNativeWebCSSExportUsesThePreviewSelector() throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        h.store.designSystemPreviewVariant = .light
        let file = h.root.appendingPathComponent("light.css")
        try h.store.exportActiveDesignSystem(target: "web-css", to: file)
        let css = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(css.contains(#"html[data-theme="light"]"#))
        XCTAssertFalse(css.contains(#"html[data-theme="dark"]"#))
    }

    // MARK: - A site's own high-contrast block

    func testASyncWritesHighContrastValuesIntoAHighContrastBlock() {
        let ds = derivedSystem()
        let dark = ds.cssTokenValues(variant: .dark).map { "  \($0.name): \($0.value);" }
        let file = ([":root {"] + dark + [
            "}",
            "[data-theme=\"high-contrast\"] { --color-canvas: #111111; --color-text-primary: #ffffff; }",
            "@media (prefers-contrast: more) {",
            "  :root { --color-canvas: #222222; }",
            "}",
            ""
        ]).joined(separator: "\n")

        let sync = merge(ds, into: file)

        let canvas = sync.changes.filter { $0.name == "--color-canvas" }
        XCTAssertEqual(canvas, [
            TokenValueChange(name: "--color-canvas", scope: "[data-theme=\"high-contrast\"]", current: "#111111", expected: "#000000"),
            TokenValueChange(name: "--color-canvas", scope: "@media (prefers-contrast: more) :root", current: "#222222", expected: "#000000")
        ])
        XCTAssertFalse(sync.changes.contains { $0.name == "--color-text-primary" && $0.current != nil }, "white stays white")
    }

    func testASyncLeavesAHighContrastBlockAloneWhenTheSystemHasNoSuchValues() {
        let ds = twoModeSystem()
        let dark = ds.cssTokenValues(variant: .dark).filter(\.isToken).map { "  \($0.name): \($0.value);" }
        let file = ([":root {"] + dark + [
            "}",
            "[data-theme=\"high-contrast\"] {",
            "  --color-canvas: #000000;",
            "  --color-accent: #ffee00;",
            "}",
            ""
        ]).joined(separator: "\n")

        let sync = merge(ds, into: file)

        XCTAssertEqual(sync.content, file, "dark values are not written over a site's own high-contrast colours")
        XCTAssertEqual(sync.changes, [])
        XCTAssertFalse(sync.hasChanges)
    }

    func testASyncLeavesBlocksAloneThatAreNotTheDarkHighContrastVariant() {
        let ds = derivedSystem()
        let dark = ds.cssTokenValues(variant: .dark).filter(\.isToken).map { "  \($0.name): \($0.value);" }
        let file = ([":root {"] + dark + [
            "}",
            "@media (prefers-contrast: less) {",
            "  :root { --color-canvas: #2a2a2a; }",
            "}",
            "[data-theme=\"light-high-contrast\"] { --color-canvas: #ffffff; --color-text-primary: #000000; }",
            ""
        ]).joined(separator: "\n")

        let sync = merge(ds, into: file)

        XCTAssertEqual(sync.content, file, "the system has no values for less contrast or for a light high-contrast theme")
        XCTAssertEqual(sync.changes, [])
    }

    // MARK: - The places that derive colours

    func testEveryPlaceThatDerivesColoursStoresThemThroughOneFunction() throws {
        let kit = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FerroDesignerKit", isDirectory: true)
        for file in ["StudioStore.swift", "AdaptiveWizardEngine.swift", "ArtDirectionExplorerService.swift"] {
            let source = try String(contentsOf: kit.appendingPathComponent(file), encoding: .utf8)
            XCTAssertTrue(source.contains("adoptDerivedColors("), "\(file) stores derived colours through the shared function")
            XCTAssertFalse(source.contains("TokenOverrides = twins."), "\(file) stores a derived set by hand")
        }
        let extractor = try String(contentsOf: kit.appendingPathComponent("RepoDesignExtractorService.swift"), encoding: .utf8)
        XCTAssertTrue(extractor.contains("highContrastTokenOverrides: twins.highContrast"))
    }

    func testADirectionCarriesTheSetAndApplyingItsColoursCopiesIt() async throws {
        let explored = await ArtDirectionExplorerService.explore(
            brief: "Dense telemetry console for maritime routing", baseSystem: twoModeSystem(), assistantEngine: nil
        )
        let candidate = try XCTUnwrap(explored.candidates.first)
        XCTAssertEqual(candidate.designSystem.highContrastTokenOverrides["color.canvas"], "#000000")
        XCTAssertEqual(candidate.designSystem.highContrastTokenOverrides["color.text.primary"], "#ffffff")

        var target = twoModeSystem()
        ArtDirectionExplorerService.applyLayers(from: candidate, layers: [.surfacesAndRadius], to: &target)
        XCTAssertEqual(target.highContrastTokenOverrides, [:], "another layer does not bring colours")

        ArtDirectionExplorerService.applyLayers(from: candidate, layers: [.colors], to: &target)
        XCTAssertEqual(target.highContrastTokenOverrides, candidate.designSystem.highContrastTokenOverrides)
    }
}

/// The store and the tools keep, return and check the high-contrast set.
@MainActor
final class ThemeVariantToolTests: XCTestCase {
    private let brand = "#4f8cff"

    func testTheStoreKeepsTheSetWhenItDerivesColoursAndUndoRemovesIt() throws {
        let harness = try ToolHarness()
        defer { harness.cleanUp() }
        let twins = ColorScience.deriveThemeTwins(brandHex: brand)

        harness.store.applyDerivedThemeTwins(brandHex: brand, in: "ferro-core")

        let saved = try XCTUnwrap(harness.store.designSystems.first { $0.id == "ferro-core" })
        XCTAssertEqual(saved.highContrastTokenOverrides, twins.highContrast)
        XCTAssertEqual(saved.lightTokenOverrides["color.canvas"], twins.light["color.canvas"])
        XCTAssertNotNil(saved.tokens.first { $0.name == "palette.forge.600" } ?? saved.tokens.first { $0.tier == .primitive },
                        "the other tokens of the system stay")

        harness.store.undo()
        XCTAssertEqual(harness.store.designSystems.first { $0.id == "ferro-core" }?.highContrastTokenOverrides, [:])
    }

    func testDeletingATokenInTheStoreRemovesItsHighContrastValue() throws {
        let harness = try ToolHarness()
        defer { harness.cleanUp() }
        harness.store.applyDerivedThemeTwins(brandHex: brand, in: "ferro-core")

        harness.store.deleteToken(named: "color.accent", in: "ferro-core")

        let saved = try XCTUnwrap(harness.store.designSystems.first { $0.id == "ferro-core" })
        XCTAssertNil(saved.highContrastTokenOverrides["color.accent"])
        XCTAssertEqual(saved.highContrastTokenOverrides["color.canvas"], "#000000")
    }

    func testTheDeriveToolReturnsAllThreeSets() async throws {
        let harness = try ToolHarness()
        defer { harness.cleanUp() }

        let result = await harness.call(.dsThemeTwinsDerive, ["brand": .string(brand)])

        XCTAssertFalse(result.isError)
        XCTAssertEqual(result.body["high_contrast"]?["color.canvas"], "#000000")
        XCTAssertEqual(result.body["high_contrast"]?["color.text.primary"], "#ffffff")
        XCTAssertNotNil(result.body["dark"]?["color.canvas"])
        XCTAssertNotNil(result.body["light"]?["color.canvas"])
    }

    func testTheContrastToolChecksTheHighContrastVariantWhenAsked() async throws {
        let harness = try ToolHarness()
        defer { harness.cleanUp() }

        let missing = await harness.call(.dsContrastAudit, ["mode": "high-contrast"])
        XCTAssertTrue(missing.isError, "a system without the set has nothing to check")
        XCTAssertTrue(missing.body["error"]?.textValue?.contains("ds_theme_twins_derive") == true, "\(missing.body)")

        await harness.call(.dsThemeTwinsDerive, ["brand": .string(brand)])
        let checked = await harness.call(.dsContrastAudit, ["mode": "high-contrast"])
        XCTAssertFalse(checked.isError)
        let pairs = try XCTUnwrap(checked.body["pairs"]?.arrayValue)
        XCTAssertEqual(pairs.count, 12)
        XCTAssertTrue(pairs.allSatisfy { $0["mode"] == "high-contrast" })
        XCTAssertEqual(pairs.first?["background_hex"], "#000000")
        XCTAssertEqual(checked.body["failing"], 0)

        let both = await harness.call(.dsContrastAudit)
        let modes = Set((both.body["pairs"]?.arrayValue ?? []).compactMap { $0["mode"]?.textValue })
        XCTAssertEqual(modes, ["dark", "light"], "the default still checks dark and light")
    }

    func testReadingASystemReturnsTheSet() async throws {
        let harness = try ToolHarness()
        defer { harness.cleanUp() }
        await harness.call(.dsThemeTwinsDerive, ["brand": .string(brand)])

        let read = await harness.call(.dsGet, ["sections": ["highContrastTokenOverrides"]])

        XCTAssertFalse(read.isError, "\(read.body)")
        XCTAssertEqual(read.body["design_system"]?["highContrastTokenOverrides"]?["color.canvas"], "#000000")
    }
}
