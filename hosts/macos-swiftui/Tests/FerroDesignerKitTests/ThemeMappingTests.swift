import XCTest
@testable import FerroDesignerKit

/// Which values of a design system reach a portable theme.
final class ThemeMappingTests: XCTestCase {
    private func color(_ name: String, _ value: String) -> DesignToken {
        DesignToken(tier: .semantic, name: name, dtcgType: "color", value: value)
    }

    private func system(_ tokens: [DesignToken] = []) -> DesignSystemModel {
        var ds = DesignSystemModel.blank(id: "private", name: "Private project")
        ds.tokens = tokens
        ds.lightTokenOverrides = [:]
        ds.darkTokenOverrides = [:]
        ds.fontFamilies = [:]
        return ds
    }

    private func exported(_ ds: DesignSystemModel, _ mode: ThemeVariant = .dark,
                          edits: [String: String] = [:]) throws -> [String: String] {
        var draft = ThemeDraft.fixture
        draft.bases = [mode: mode.defaultBase(for: ds)]
        draft.edits = [mode: edits]
        return try draft.package(from: ds).payload.variants[0].tokens.mapValues(\.string)
    }

    private let charts = ["#a10000", "#a20000", "#a30000", "#a40000", "#a50000", "#a60000", "#a70000", "#a80000"]

    func testAuthoredChartColorsReachEveryVariant() throws {
        var ds = system()
        ds.dataViz.categoricalHexes = charts
        ds.highContrastTokenOverrides["color.accent"] = "#ffee00"
        for mode in ThemeVariant.allCases {
            let values = try exported(ds, mode)
            XCTAssertEqual((1...8).map { values["chart_series_\($0)"] }, charts, mode.label)
        }
    }

    func testAuthoredFocusRingReachesTheTheme() throws {
        var ds = system()
        ds.interactionStates.focusRingColor = "#AABBCC"
        XCTAssertEqual(try exported(ds)["focus_ring"], "#aabbcc")
        XCTAssertEqual(try exported(ds, .light)["focus_ring"], "#aabbcc")
    }

    func testTokensWinOverSectionsAndEditsWinOverTokens() throws {
        var ds = system([color("color.focus.ring", "#111213"), color("chart_series_2", "#212223")])
        ds.dataViz.categoricalHexes = charts
        ds.interactionStates.focusRingColor = "#aabbcc"
        ds.lightTokenOverrides["color.focus.ring"] = "{chart_series_2}"
        let dark = try exported(ds, edits: ["chart_series_3": "#313233"])
        XCTAssertEqual(dark["focus_ring"], "#111213")
        XCTAssertEqual(dark["chart_series_1"], charts[0])
        XCTAssertEqual(dark["chart_series_2"], "#212223")
        XCTAssertEqual(dark["chart_series_3"], "#313233")
        XCTAssertEqual(try exported(ds, .light)["focus_ring"], "#212223")
    }

    func testStartingValuesOfDesignerAreNotExported() throws {
        let values = try exported(system())
        XCTAssertNil(values["focus_ring"])
        XCTAssertNil(values["chart_series_1"])
        XCTAssertNil(values["bg_elevated"])
    }

    func testAuthoredSurfaceLevelsFillMissingSurfaceTokens() throws {
        var ds = system([color("color.canvas", "#010203")])
        ds.lightTokenOverrides["color.canvas"] = "#ffffff"
        ds.surfaceElevation[0].darkHex = "#0a0a0a"
        ds.surfaceElevation[2].darkHex = "#111111"
        let dark = try exported(ds)
        XCTAssertEqual(dark["bg_canvas"], "#010203")
        XCTAssertEqual(dark["bg_elevated"], "#111111")
        XCTAssertNil(try exported(ds, .light)["bg_elevated"], "The light colour is still the starting value")
    }

    func testOtherSpellingsAreFound() throws {
        let ds = system([
            color("color.accent", "#1d4ed8"), color("color.on-accent", "#ffffff"), color("color.ink", "#fafafa"),
            color("color.ink-muted", "#c0c0c0"), color("color.accent-soft", "{color.soft}"), color("color.soft", "#101820")
        ])
        let values = try exported(ds)
        XCTAssertEqual(values["accent_fg"], "#ffffff")
        XCTAssertEqual(values["text_primary"], "#fafafa")
        XCTAssertEqual(values["text_secondary"], "#c0c0c0")
        XCTAssertEqual(values["text_muted"], "#c0c0c0")
        XCTAssertEqual(values["accent_soft"], "#101820")
    }

    func testTheUsualNameWinsOverAnotherSpelling() throws {
        let ds = system([
            color("color.on-accent", "#eeeeee"), color("color.accent.fg", "#ffffff"), color("color.accent", "#1d4ed8"),
            color("color.ink", "#eeeeee"), color("color.text.primary", "#fafafa"),
            color("color.ink-muted", "#c0c0c0"), color("color.text.muted", "#d0d0d0")
        ])
        let values = try exported(ds)
        XCTAssertEqual(values["accent_fg"], "#ffffff")
        XCTAssertEqual(values["text_primary"], "#fafafa")
        XCTAssertEqual(values["text_secondary"], "#c0c0c0")
        XCTAssertEqual(values["text_muted"], "#d0d0d0")
    }

    func testOneBorderFillsTheBordersThatAreMissing() throws {
        let values = try exported(system([color("color.border", "#445566"), color("color.border-strong", "#778899")]))
        XCTAssertEqual(values["border_row"], "#445566")
        XCTAssertEqual(values["border_subtle"], "#445566")
        XCTAssertEqual(values["border_strong"], "#778899")
    }

    func testShortHexColorsAreWrittenInFull() throws {
        XCTAssertEqual(try exported(system([color("color.focus.ring", "#FA0")]))["focus_ring"], "#ffaa00")
        XCTAssertEqual(try exported(system([color("color.focus.ring", "#ffaa00ff")]))["focus_ring"], "#ffaa00")
        XCTAssertThrowsError(try exported(system([color("color.focus.ring", "#ffaa0080")])))
    }

    // MARK: What is left out

    private func omissions(_ ds: DesignSystemModel, _ modes: [ThemeVariant] = [.dark, .light],
                           edits: [String: String] = [:]) throws -> [ThemeOmission] {
        var draft = ThemeDraft.fixture
        draft.bases = Dictionary(uniqueKeysWithValues: modes.map { ($0, $0.defaultBase(for: ds)) })
        draft.edits = Dictionary(uniqueKeysWithValues: modes.map { ($0, edits) })
        return try draft.export(from: ds).omissions
    }

    func testStartingValuesAreNamedOnce() throws {
        let found = try omissions(system())
        XCTAssertEqual(found.map(\.reason), [.startingValue])
        XCTAssertEqual(found.first?.variants, [.dark, .light])
        XCTAssertEqual(found.first?.names, ["focus ring color", "chart colors", "sequential chart colors", "diverging chart colors",
                                            "surface level Canvas", "surface level Surface", "surface level Elevated",
                                            "border of surface level Overlay",
                                            "surface level Overlay", "focus ring width", "focus ring offset", "press scale",
                                            "disabled opacity", "type style Body", "icon stroke", "icon line cap"])
    }

    func testAValueTheThemeCannotHoldIsNamedWithTheReason() throws {
        var ds = system([color("color.focus.ring", "#111213"), color("color.ink", "rgba(1, 2, 3, 0.5)"),
                         color("color.brand", "#123456"), color("color.brand.copy", "#111213")])
        ds.interactionStates.focusRingColor = "#aabbcc"
        ds.surfaceElevation[2].borderHex = "#010101"
        ds.dataViz.categoricalHexes = charts.dropLast() + ["#a8000080", "#a90000"]
        let found = try omissions(ds, [.dark])
        func reason(_ name: String) -> ThemeOmission.Reason? { found.first { $0.names.contains(name) }?.reason }
        XCTAssertEqual(reason("focus ring color"), .replaced(by: "color.focus.ring", field: "focus_ring"))
        XCTAssertEqual(reason("color.ink"), .unusable(value: "rgba(1, 2, 3, 0.5)", hint: "Enter a six-digit hex color."))
        XCTAssertEqual(reason("chart color 8"), .unusable(value: "#a8000080", hint: "Enter a six-digit hex color."))
        XCTAssertEqual(reason("chart color 9"), .tooManyChartColors)
        XCTAssertEqual(reason("color.brand"), .noField)
        XCTAssertEqual(reason("border of surface level Elevated"), .noField)
        XCTAssertNil(reason("color.brand.copy"), "The theme already holds this colour")
        XCTAssertTrue(found.contains { $0.text == "focus ring color (Dark): color.focus.ring sets focus_ring instead." })
    }

    func testAnotherSpellingNeverStopsTheExport() throws {
        var ring = color("focus-ring", "0 0 0 3px #aabbcc")
        ring.dtcgType = "shadow"
        var stack = color("font-sans", "Inter, sans-serif")
        stack.dtcgType = "fontFamily"
        let found = try omissions(system([ring, stack]), [.dark])
        XCTAssertTrue(found.contains { $0.names == ["focus-ring"] })
        XCTAssertTrue(found.contains { $0.names == ["font-sans"] })
    }

    func testEditedFieldsAreNotReported() throws {
        let edits = Dictionary(uniqueKeysWithValues: (1...8).map { ("chart_series_\($0)", "#123456") })
        let found = try omissions(system(), edits: edits.merging(["focus_ring": "#abcdef"]) { old, _ in old })
        XCTAssertFalse(found.flatMap(\.names).contains("focus ring color"))
        XCTAssertFalse(found.flatMap(\.names).contains("chart colors"))
    }

    func testAnImportedThemeReportsNothing() throws {
        let draft = ThemeDraft(importing: try ThemeDraft.fixture.package(from: .ferroCoreDefault()))
        XCTAssertEqual(try draft.export(from: .ferroCoreDefault()).omissions, [])
    }

    // MARK: Contrast

    func testAContrastFailureNamesTheColorsAndWhereTheyComeFrom() {
        let ds = system([color("color.accent", "#f5f5f5"), color("color.on-accent", "#ffffff")])
        XCTAssertThrowsError(try exported(ds)) { error in
            XCTAssertEqual(error.localizedDescription,
                "Dark: accent_fg #ffffff from color.on-accent on accent #f5f5f5 from color.accent has a contrast of 1.09:1 "
                    + "and needs 4.5:1. Change one color of each pair.")
        }
    }

    func testAContrastFailureOfAFollowingColorNamesItsSource() {
        // The theme sets only the terminal background. The terminal text follows the primary text.
        let ds = system([color("terminal_bg", "#f0f0f0"), color("color.ink", "#fafafa")])
        XCTAssertThrowsError(try exported(ds)) { error in
            XCTAssertTrue(error.localizedDescription.contains(
                "terminal_fg #fafafa from color.ink on terminal_bg #f0f0f0 from terminal_bg"), error.localizedDescription)
        }
    }

    // MARK: The same names everywhere

    func testTheContrastAuditOfTheCoreKnowsEveryColorName() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let source = try String(contentsOf: root.appending(path: "src/bundle_palette.ferro"), encoding: .utf8)
        for (key, names) in ThemeFieldNames.table where try ThemeField.kind(key) == .color {
            let own = (names.own + [key]).map { "\"\($0)\"" }.joined(separator: ", ")
            let line = "take(mut p.\(key), t, [\(own)], \"\(names.standIns.first ?? "")\")"
            XCTAssertTrue(source.contains(line), "src/bundle_palette.ferro needs: \(line)")
            XCTAssertLessThanOrEqual(names.standIns.count, 1)
        }
    }

    // MARK: A real system

    /// The colours of the "ferro" system in the design studio, whose sections still hold starting values.
    func testTheStudioSystemKeepsExportingAndGainsItsOtherSpellings() throws {
        let dark = ["color.canvas": "#05070f", "color.surface": "#0e1422", "color.text.primary": "#f1f5f9",
                    "color.accent": "#dc2626", "color.elevated": "#182135", "color.border": "#64748b",
                    "color.ink": "#f1f5f9", "color.ink-muted": "#a9b4c5", "color.on-accent": "#ffffff"]
        var ds = system(dark.sorted { $0.key < $1.key }.map { color($0.key, $0.value) })
        ds.darkTokenOverrides = dark
        ds.lightTokenOverrides = ["color.canvas": "#f1f5f9", "color.surface": "#ffffff", "color.text.primary": "#0f172a",
                                  "color.accent": "#b91c1c", "color.elevated": "#e2e8f0", "color.border": "#64748b",
                                  "color.ink": "#0f172a", "color.ink-muted": "#3d4a5e", "color.on-accent": "#ffffff"]
        let light = try exported(ds, .light)
        XCTAssertEqual(light["accent_fg"], "#ffffff")
        XCTAssertEqual(light["text_secondary"], "#3d4a5e")
        XCTAssertEqual(light["border_strong"], "#64748b")
        XCTAssertEqual(try exported(ds)["text_muted"], "#a9b4c5")
        let found = try omissions(ds)
        XCTAssertEqual(found.map(\.names), [["focus ring color", "chart colors", "sequential chart colors", "diverging chart colors",
                                            "border of surface level Overlay",
                                            "surface level Overlay", "focus ring width", "focus ring offset", "press scale",
                                            "disabled opacity", "type style Body", "icon stroke", "icon line cap"]])
    }
}
