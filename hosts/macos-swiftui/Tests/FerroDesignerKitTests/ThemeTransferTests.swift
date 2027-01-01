import XCTest
@testable import FerroDesignerKit

final class ThemeTransferTests: XCTestCase {
    func testOnlyThemeFieldsLeaveTheDocument() throws {
        var ds = DesignSystemModel.blank(id: "private", name: "Private project")
        ds.tokens.append(DesignToken(tier: .primitive, name: "palette.private", dtcgType: "color", value: "#1D4ED8"))
        ds.darkTokenOverrides["color.accent"] = "{palette.private}"
        ds.lightTokenOverrides = ["color.accent": "#001122", "color.canvas": "#ffffff",
                                  "color.surface": "#ffffff", "color.text.primary": "#000000"]
        ds.highContrastTokenOverrides = ["color.canvas": "#000000", "color.surface": "#000000",
                                         "color.text.primary": "#ffffff"]
        ds.highContrastTokenOverrides["color.accent"] = "#ffee00"
        ds.fontFamilies["sans"] = "Public Sans"
        var draft = ThemeDraft.fixture
        draft.bases = [.light: .paper, .dark: .ferro, .highContrast: .highContrast]
        draft.edits[.dark] = ["radius_sm": "6", "focus_ring": "{accent}"]
        let package = try draft.package(from: ds)
        XCTAssertEqual(package.data, try draft.package(from: ds).data)
        XCTAssertFalse(package.json.lowercased().contains("private"))
        XCTAssertFalse(package.json.contains("ease.standard"))
        XCTAssertEqual(package.payload.variants.map(\.mode), [.dark, .light, .highContrast])
        XCTAssertEqual(package.payload.variants.map { $0.tokens["accent"] }, [.text("#1d4ed8"), .text("#001122"), .text("#ffee00")])
        let dark = try package.payload.variants[0].resolved()
        XCTAssertEqual(dark["focus_ring"], .text("#1d4ed8"))
        XCTAssertEqual(dark["radius_sm"], .integer(6))
        XCTAssertEqual(dark["space_lg"], .integer(16))
        XCTAssertEqual(dark["dur_fast_ms"], .integer(120))
        XCTAssertEqual(dark["font_sans"], .text("Public Sans"))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent(package.filename)
        try package.write(to: file)
        XCTAssertEqual(try Data(contentsOf: file), package.data)
        XCTAssertEqual(try PortableTheme(file: file), package)
        try package.data.write(to: dir.appendingPathComponent("project.json"))
        XCTAssertThrowsError(try PortableTheme(file: dir.appendingPathComponent("project.json")))
        XCTAssertThrowsError(try package.write(to: dir.appendingPathComponent("project.json")))
    }

    func testRejectsUnsafeValuesAndUnresolvableReferences() throws {
        var draft = ThemeDraft.fixture
        var ds = DesignSystemModel.ferroCoreDefault()
        for (key, bad) in [("script", "alert()"), ("accent", "url(x)"), ("bg_canvas", "#ffffff00"),
                           ("space_md", "129"), ("radius_sm", "25"), ("dur_med_ms", "5001"),
                           ("font_sans", "A; src: url(x)"), ("accent", "{font_sans}"), ("accent", "{accent}"),
                           ("accent", "{signal_node}"), ("font_mono", "https://example.org/font")] {
            draft.edits[.dark] = [key: bad]
            XCTAssertThrowsError(try draft.package(from: ds), key)
        }
        draft.edits = [:]
        ds.darkTokenOverrides["color.accent"] = "{space.1}"
        XCTAssertThrowsError(try draft.package(from: ds))
        ds.darkTokenOverrides["color.accent"] = "{color.accent}"
        XCTAssertThrowsError(try draft.package(from: ds))
        ds.darkTokenOverrides["color.accent"] = "{missing}"
        XCTAssertThrowsError(try draft.package(from: ds))
    }
}

extension ThemeDraft {
    static var fixture: ThemeDraft {
        var draft = ThemeDraft()
        draft.id = "midnight"
        draft.name = "Midnight"
        draft.bases = [.dark: .ferro]
        return draft
    }
}
