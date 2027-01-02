import XCTest
@testable import FerroDesignerKit

/// The optional style file beside a theme: what fills it, who judges it and how it travels.
final class ThemeStyleTests: XCTestCase {
    private func token(_ name: String, _ value: String, _ type: String = "color") -> DesignToken {
        DesignToken(tier: .semantic, name: name, dtcgType: type, value: value)
    }

    private func system(_ tokens: [DesignToken] = []) -> DesignSystemModel {
        var ds = DesignSystemModel.blank(id: "private", name: "Private project")
        ds.tokens = tokens
        ds.lightTokenOverrides = [:]
        ds.darkTokenOverrides = [:]
        ds.fontFamilies = [:]
        return ds
    }

    private func export(_ ds: DesignSystemModel, _ modes: [ThemeVariant] = [.dark],
                        edits: [String: String] = [:]) throws -> ThemeExport {
        var draft = ThemeDraft.fixture
        draft.bases = Dictionary(uniqueKeysWithValues: modes.map { ($0, $0.defaultBase(for: ds)) })
        draft.edits = Dictionary(uniqueKeysWithValues: modes.map { ($0, edits) })
        return try draft.export(from: ds)
    }

    private func style(_ ds: DesignSystemModel, _ mode: ThemeVariant = .dark) throws -> [String: String] {
        let export = try export(ds, [mode])
        XCTAssertNil(export.styleRefusal)
        return export.style?.payload.variants.first?.tokens.mapValues(\.string) ?? [:]
    }

    private func fixture(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle.module.resourceURL).appending(path: "OfficialThemes/" + name)
    }

    // MARK: The engine

    func testTheEngineResolvesTheReleasedStyle() throws {
        let theme = try Data(contentsOf: fixture("ferro.midnight.ferro-theme.json"))
        let source = try Data(contentsOf: fixture("ferro.midnight.ferro-style.json"))
        let prefs = SharedAppearance(theme: "ferro.midnight", mode: .dark)
        let result = try ThemeEngine.style(prefs, source: theme, style: source, systemDark: true)
        XCTAssertEqual(result.contract_id, "@ferro/theme-style-snapshot@1")
        XCTAssertEqual(result.status, .applied)
        XCTAssertEqual(result.tokens["radius_xl"], .integer(28))
        XCTAssertEqual(result.tokens["scrim_color"], .text("#020617"))
        XCTAssertEqual(Set(result.tokens.keys), Set(ThemeSchema.styleFields.keys))
        XCTAssertEqual(try ThemeEngine.style(prefs, source: theme, style: Data(), systemDark: true).status, .none)
    }

    // MARK: The mapping

    func testASystemWithStartingValuesHasNoStyle() throws {
        let export = try export(system())
        XCTAssertNil(export.style)
        XCTAssertNil(export.styleRefusal)
        let names = export.omissions.first { $0.reason == .startingValue }?.names ?? []
        for name in ["press scale", "disabled opacity", "icon stroke", "type style Body", "sequential chart colors",
                     "surface level Overlay", "border of surface level Overlay"] {
            XCTAssertTrue(names.contains(name), name)
        }
    }

    func testTokensFillTheStyleByName() throws {
        let values = try style(system([
            token("color.link", "#8ab4ff"), token("color.syntax.keyword", "#c4b5fd"), token("color.hover", "#1a1f2b"),
            token("radius.md", "10px", "radius"), token("radius-lg", "{radius.md}", "radius"),
            token("ease.standard", "[0.2, 0, 0, 1]", "cubicBezier"), token("opacity.disabled", "0.5", "number"),
            token("icon.stroke", "2px", "dimension"), token("line.height.body", "1.6", "number"),
            token("letter.spacing.heading", "-0.02em", "dimension"), token("focus.ring.width", "3px", "dimension")
        ]))
        XCTAssertEqual(values, [
            "link": "#8ab4ff", "code_keyword": "#c4b5fd", "hover_bg": "#1a1f2b", "radius_md": "10", "radius_lg": "10",
            "motion_easing": "cubic-bezier(0.2, 0, 0, 1)", "disabled_opacity_percent": "50", "icon_stroke_percent": "200",
            "body_line_height_percent": "160", "heading_tracking": "tight", "focus_ring_width_px": "3"
        ])
    }

    func testEverySectionOfTheTableReachesItsTokens() throws {
        var ds = system()
        ds.surfaceElevation[3].darkHex = "#20242c"
        ds.surfaceElevation[3].borderHex = "#505866"
        ds.interactionStates = InteractionStateSpec(focusRingWidthPx: 3, focusRingOffsetPx: 1, activeScale: 0.97, disabledOpacity: 0.58)
        ds.typeScale = [
            TypeScaleEntry(role: "Display", family: "Syne", sizePx: 40, weight: 700, lineHeightPct: 110),
            TypeScaleEntry(role: "Heading 1", family: "Syne", sizePx: 24, weight: 600, lineHeightPct: 120, tracking: "-0.02em"),
            TypeScaleEntry(role: "Body", family: "Inter", sizePx: 15, weight: 400, lineHeightPct: 150),
            TypeScaleEntry(role: "Caption", family: "Inter", sizePx: 11, weight: 400, lineHeightPct: 140),
            TypeScaleEntry(role: "Label", family: "Inter", sizePx: 12, weight: 600, lineHeightPct: 120),
            TypeScaleEntry(role: "Code", family: "Mono", sizePx: 13, weight: 400, lineHeightPct: 145)
        ]
        ds.iconography.strokeWidthPx = 1.75
        ds.iconography.lineCap = "square"
        ds.dataViz.sequentialHexes = ["#101010", "#303030", "#606060", "#909090", "#c0c0c0"]
        ds.dataViz.divergingHexes = ["#ff8080", "#a05050", "#303030", "#5050a0", "#8080ff"]
        let export = try export(ds)
        XCTAssertNil(export.styleRefusal)
        XCTAssertEqual(export.style?.payload.variants[0].tokens.mapValues(\.string), [
            "overlay_bg": "#20242c", "overlay_border": "#505866",
            "focus_ring_width_px": "3", "focus_ring_offset_px": "1", "press_scale_percent": "97", "disabled_opacity_percent": "58",
            "heading_size_px": "24", "heading_weight": "600", "heading_line_height_percent": "120", "heading_tracking": "tight",
            "body_size_px": "15", "body_line_height_percent": "150", "caption_size_px": "11", "label_weight": "600",
            "code_size_px": "13", "icon_stroke_percent": "175", "icon_caps": "square",
            "chart_sequential_1": "#101010", "chart_sequential_2": "#303030", "chart_sequential_3": "#606060",
            "chart_sequential_4": "#909090", "chart_sequential_5": "#c0c0c0",
            "chart_diverging_1": "#ff8080", "chart_diverging_2": "#a05050", "chart_diverging_3": "#303030",
            "chart_diverging_4": "#5050a0", "chart_diverging_5": "#8080ff"
        ])
        XCTAssertEqual(export.omissions.first { $0.reason == .noField }?.names, ["type style Display"])
    }

    func testTokensWinOverSectionsAndEditsWinOverTokens() throws {
        var ds = system([token("press.scale", "0.96", "number"), token("link", "#8ab4ff")])
        ds.interactionStates.activeScale = 0.97
        let export = try export(ds, edits: ["link": "{text_primary}"])
        let values = export.style?.payload.variants[0].tokens
        XCTAssertEqual(values?["press_scale_percent"], .integer(96))
        XCTAssertEqual(values?["link"], .text("{text_primary}"))
        XCTAssertTrue(export.omissions.contains {
            $0.names == ["press scale"] && $0.reason == .replaced(by: "press.scale", field: "press_scale_percent")
        })
    }

    func testValuesOutOfBoundsAreNamedAndNeverChanged() throws {
        var ds = system([token("radius.lg", "64px", "radius"), token("color.link", "rgba(1, 2, 3, 0.5)"),
                         token("shadow.card", "0 8px 24px rgba(0,0,0,0.36)", "shadow")])
        ds.interactionStates.disabledOpacity = 0.3
        ds.interactionStates.focusRingWidthPx = 2.5
        ds.iconography.lineCap = "butt"
        ds.dataViz.sequentialHexes = ["#101010", "#303030"]
        let export = try export(ds)
        XCTAssertNil(export.style)
        func reason(_ name: String) -> ThemeOmission.Reason? { export.omissions.first { $0.names.contains(name) }?.reason }
        XCTAssertEqual(reason("radius.lg"), .unusable(value: "64px", hint: "Enter a whole number from 0 to 48."))
        XCTAssertEqual(reason("disabled opacity"), .unusable(value: "30%", hint: "Enter a whole percentage from 40 to 80."))
        XCTAssertEqual(reason("focus ring width"), .unusable(value: "2.5px", hint: "Enter a whole number from 2 to 4."))
        XCTAssertEqual(reason("icon line cap"), .unusable(value: "butt", hint: "Choose round or square."))
        XCTAssertEqual(reason("sequential chart colors"), .wrongChartColorCount)
        XCTAssertEqual(reason("shadow.card"), .wholeShadow)
        XCTAssertEqual(reason("color.link"), .unusable(value: "rgba(1, 2, 3, 0.5)", hint: "Enter a six-digit hex color."))
    }

    func testSectionsThatTheStyleCarriesAreNoLongerReported() throws {
        var ds = system()
        ds.dataViz.sequentialHexes = ["#101010", "#303030", "#606060", "#909090", "#c0c0c0"]
        XCTAssertFalse(try export(ds).omissions.flatMap(\.names).contains("sequential chart colors"))
    }

    // MARK: The engine is the judge

    func testARefusedStyleNeverStopsTheTheme() throws {
        let plain = try export(system())
        let refused = try export(system([token("color.link", "#101010")]))
        XCTAssertEqual(refused.package, plain.package)
        XCTAssertNil(refused.style)
        let reason = try XCTUnwrap(refused.styleRefusal)
        XCTAssertTrue(reason.contains("link_on_bg_canvas"), reason)
        XCTAssertTrue(refused.omissions.contains { $0.names == ["color.link"] && $0.reason == .styleRefused(reason) })
    }

    func testEveryVariantIsChecked() throws {
        // Readable on the dark page only.
        let export = try export(system([token("color.link", "#8ab4ff")]), [.dark, .light])
        XCTAssertNil(export.style)
        XCTAssertTrue(export.styleRefusal?.hasPrefix("light failed link") == true, export.styleRefusal ?? "")
    }

    func testAnEditOutOfBoundsIsRefusedByTheEngine() throws {
        for (key, value) in [("radius_lg", "99"), ("radius_lg", "wide"), ("link", "{nothing}"), ("heading_weight", "450"),
                             ("icon_caps", "butt"), ("link", "{link}")] {
            let export = try export(system(), edits: [key: value])
            XCTAssertNil(export.style, "\(key) \(value)")
            XCTAssertNotNil(export.styleRefusal, "\(key) \(value)")
        }
    }

    // MARK: The file

    func testTheStyleHasTheIdentityOfTheTheme() throws {
        let export = try export(system([token("radius.md", "10px", "radius")]), [.dark])
        let style = try XCTUnwrap(export.style)
        XCTAssertEqual(style.filename, "midnight.ferro-style.json")
        XCTAssertEqual(style.payload.id, export.package.payload.id)
        XCTAssertEqual(style.payload.version, export.package.payload.version)
        XCTAssertTrue(style.json.contains("\"radius_md\" : 10"), style.json)
    }

    func testAnImportedStyleKeepsItsAliases() throws {
        let package = try PortableTheme(file: fixture("ferro.midnight.ferro-theme.json"))
        let style = try PortableStyle(file: fixture("ferro.midnight.ferro-style.json"), for: package)
        var draft = ThemeDraft(importing: package, style: style)
        XCTAssertEqual(draft.edits[.dark]?["scrim_color"], "{shadow_color}")
        let export = try draft.export(from: .ferroCoreDefault())
        XCTAssertEqual(export.package.payload, package.payload)
        XCTAssertEqual(export.style?.payload, style.payload)
        draft.version = "2.0.0"
        XCTAssertEqual(try draft.export(from: .ferroCoreDefault()).style?.payload.version, "2.0.0")
    }

    func testAStyleOfAnotherThemeIsNotOpened() throws {
        let other = try PortableTheme(file: fixture("ferro.cobalt.ferro-theme.json"))
        XCTAssertThrowsError(try PortableStyle(file: fixture("ferro.midnight.ferro-style.json"), for: other)) {
            XCTAssertTrue($0.localizedDescription.contains("The style is for midnight 1.0.0"), $0.localizedDescription)
        }
    }

    func testBothFilesAreFoundAndSavedTogether() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let target = folder.appending(component: "ada.midnight.ferro-theme.json")
        let neighbour = folder.appending(component: "ada.midnight.ferro-style.json")
        XCTAssertEqual(PortableStyle.location(beside: target), neighbour)
        let export = try export(system([token("radius.md", "10px", "radius")]))
        try export.write(to: target)
        let opened = try PortableTheme(file: target)
        XCTAssertEqual(opened, export.package)
        XCTAssertEqual(try PortableStyle(file: neighbour, for: opened), export.style)
        XCTAssertThrowsError(try export.write(to: folder.appending(component: "midnight.json")))
    }

    // MARK: The editor

    func testTheEditorListsEveryTokenOfTheSchemaOnce() throws {
        let fields = ThemeStyleField.all
        XCTAssertEqual(fields.count, 62)
        XCTAssertEqual(Set(fields.map(\.key)), Set(ThemeSchema.styleFields.keys))
        XCTAssertEqual(Set(fields.map(\.label)).count, 62, "Two tokens have the same label")
        XCTAssertFalse(fields.contains { $0.group == .other })
        for group in ThemeStyleGroup.allCases where group != .other {
            XCTAssertFalse(group.fields.isEmpty, group.title)
        }
        XCTAssertEqual(ThemeStyleGroup.corners.fields.map(\.key), ["radius_md", "radius_lg", "radius_xl"])
        XCTAssertEqual(ThemeStyleGroup.typeSizes.fields.map(\.key), ["body_size_px", "caption_size_px", "code_size_px", "heading_size_px"])
    }

    func testFieldsHavePlainLabelsUnitsAndRanges() throws {
        func field(_ key: String) throws -> ThemeStyleField { try XCTUnwrap(ThemeStyleField.all.first { $0.key == key }) }
        XCTAssertEqual(try field("focus_ring_width_px").label, "Focus ring width")
        XCTAssertEqual(try field("overlay_bg").label, "Overlay background")
        XCTAssertEqual(try field("radius_xl").label, "Extra large radius")
        XCTAssertEqual(try field("focus_ring_width_px").control, .number(2...4, step: 1))
        XCTAssertEqual(try field("focus_ring_width_px").unit, "px")
        XCTAssertEqual(try field("shadow_strength").unit, "%")
        XCTAssertEqual(try field("heading_weight").control, .number(400...800, step: 100))
        XCTAssertEqual(try field("heading_weight").unit, "")
        XCTAssertEqual(try field("icon_caps").control, .choice(["round", "square"]))
        XCTAssertEqual(try field("motion_easing").control, .curve)
        XCTAssertEqual(try field("link").control, .color)
    }

    func testTheEditorShowsWhereAValueComesFrom() throws {
        let ds = system([token("radius.md", "10px", "radius"), token("color.link", "#8ab4ff")])
        var draft = ThemeDraft.fixture
        draft.id = ""
        draft.edits = [.dark: ["link": "{text_primary}"]]
        let values = draft.styleReview(for: .dark, from: ds).values
        XCTAssertEqual(values["radius_md"], ThemeStyleValue(text: "10", source: .system("radius.md"), shown: "10"))
        XCTAssertEqual(values["link"]?.text, "{text_primary}")
        XCTAssertEqual(values["link"]?.source, .draft)
        XCTAssertEqual(values["link"]?.shown?.hasPrefix("#"), true, "An alias shows the color it stands for")
        XCTAssertEqual(values["radius_xl"]?.text, "")
        XCTAssertEqual(values["radius_xl"]?.source, .theme)
        XCTAssertNotNil(values["radius_xl"]?.shown)
        draft.edits = [:]
        XCTAssertEqual(draft.styleReview(for: .dark, from: ds).values["link"]?.source, .system("color.link"))
        draft.edits = [.dark: ["link": "#101010"]]
        XCTAssertTrue(draft.styleReview(for: .dark, from: ds).refusal?.contains("link_on_bg_canvas") == true)
    }
}
