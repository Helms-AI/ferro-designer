import CryptoKit
import XCTest
@testable import FerroDesignerKit

final class ReleasedThemeTests: XCTestCase {
    private var fixtures: URL {
        Bundle.module.resourceURL!.appending(component: "OfficialThemes")
    }

    private struct Catalog: Decodable {
        struct Item: Decodable {
            let id: String
            let sha256: String
            let size: Int
        }
        let themes: [Item]
    }

    private func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    func testPinnedAssetsAndEveryFieldInDocumentAndImportedDraft() throws {
        let schema = Data(PackageResources.theme_v1_schema_json)
        XCTAssertEqual(digest(schema), "f846d79eeba9e37124af8ec8f45de8b8ba967b0afd0c002a85983edbeefd653c")
        XCTAssertEqual(digest(Data(PackageResources.theme_wasm)), "77dbd98bf2179e1d0a27f26eb0ed656ecca63c0dbfd046d21b3eaccc4ba4fe87")
        XCTAssertEqual(digest(Data(PackageResources.theme_style_v1_schema_json)),
                       "070e7a50f30aff0b57b7080d4965de940f5aef1d202a8da4eeb0352753ef93fa")
        let root = try JSONDecoder().decode(ToolValue.self, from: schema)
        guard case let .object(fields) = root["$defs"]?["tokens"]?["properties"] else { return XCTFail("Missing schema") }
        XCTAssertEqual(PortableTheme.editableKeys, fields.keys.sorted())
        let prefs = SharedAppearance(theme: "ferro", mode: .dark)
        let snapshot = try ThemeEngine.snapshot(prefs, source: Data(), systemDark: true)
        XCTAssertEqual(Set(snapshot.tokens.keys), Set(fields.keys))
        var system = DesignSystemModel.blank(id: "private", name: "Private project")
        system.tokens = []
        for (name, field) in fields {
            let options = try XCTUnwrap(field["oneOf"]?.arrayValue)
            let literal = try XCTUnwrap(options.first)
            let family = try XCTUnwrap(options.last?["$ref"]?.textValue?.split(separator: "/").last)
            let aliases = try XCTUnwrap(root["$defs"]?[String(family)]?["enum"]?.arrayValue)
            for alias in aliases {
                let reference = try XCTUnwrap(alias.textValue)
                XCTAssertEqual(try ThemeField.parse(name, reference), .text(reference))
            }
            var value = try XCTUnwrap(snapshot.tokens[name])
            let type: String
            if let max = literal["maximum"]?.textValue.flatMap(Int.init) {
                XCTAssertEqual(try ThemeField.parse(name, "0"), .integer(0))
                XCTAssertEqual(try ThemeField.parse(name, String(max)), .integer(max))
                XCTAssertThrowsError(try ThemeField.parse(name, "-1"))
                XCTAssertThrowsError(try ThemeField.parse(name, String(max + 1)))
                type = "number"
            } else if literal["maxLength"] != nil {
                value = .text("3D_Public Sans")
                type = "fontFamily"
                XCTAssertThrowsError(try ThemeField.parse(name, "123_"))
                XCTAssertThrowsError(try ThemeField.parse(name, String(repeating: "a", count: 65)))
            } else {
                type = "color"
                XCTAssertThrowsError(try ThemeField.parse(name, "red"))
            }
            system.tokens.append(DesignToken(tier: .semantic, name: name, dtcgType: type, value: value.string))
        }
        let initial = try ThemeDraft.fixture.package(from: system)
        let tokens = initial.payload.variants[0].tokens
        XCTAssertEqual(Set(tokens.keys), Set(fields.keys))
        let imported = try PortableTheme(reading: initial.data)
        var draft = ThemeDraft(importing: imported)
        XCTAssertEqual(draft.edits[.dark], tokens.mapValues(\.string))
        for (key, value) in tokens {
            // Change every field through the editor. Keep the same resolved colors for contrast gates.
            let target = key == "chart_series_8" ? "chart_grid" : "chart_series_8"
            switch value {
            case .integer: draft.edits[.dark]?[key] = "1"
            case .text(let raw) where raw.hasPrefix("#"):
                draft.edits[.dark]?[target] = raw
                draft.edits[.dark]?[key] = "{\(target)}"
            case .text: draft.edits[.dark]?[key] = "Edited Sans"
            }
            let edited = try draft.package(from: .ferroCoreDefault())
            let again = try PortableTheme(reading: edited.data)
            XCTAssertNotEqual(again.payload.variants[0].tokens[key], value, key)
            XCTAssertEqual(again.payload, edited.payload)
            draft = ThemeDraft(importing: imported)
        }
    }

    func testSharedEngineResolvesAccessibilityAndFallbacks() throws {
        let source = try Data(contentsOf: fixtures.appending(component: "ferro.midnight.ferro-theme.json"))
        var prefs = SharedAppearance(theme: "ferro.midnight", mode: .system, density: .touch, revision: 4)
        let dark = try ThemeEngine.snapshot(prefs, source: source, systemDark: true, reducedMotion: true, contentRevision: 27)
        XCTAssertEqual(dark.tokens["accent"], .text("#1d4ed8"))
        XCTAssertEqual(dark.tokens["dur_fast_ms"], .integer(0))
        XCTAssertEqual(dark.content_revision, 27)
        XCTAssertEqual(dark.revision, 4)
        XCTAssertEqual(dark.density, .touch)
        XCTAssertEqual(try ThemeEngine.snapshot(prefs, source: source, systemDark: false).mode, .light)
        XCTAssertEqual(try ThemeEngine.snapshot(prefs, source: source, systemDark: false, highContrast: true).mode, .highContrast)
        prefs.theme = "ada.mismatch"
        XCTAssertThrowsError(try ThemeEngine.snapshot(prefs, source: source, systemDark: true))
        prefs.theme = "cobalt"
        XCTAssertEqual(try ThemeEngine.snapshot(prefs, source: Data(), systemDark: false).id, "cobalt-light")
        prefs.theme = "ferro.cobalt"
        let onlyDark = try Data(contentsOf: fixtures.appending(component: "ferro.cobalt.ferro-theme.json"))
        XCTAssertEqual(try ThemeEngine.snapshot(prefs, source: onlyDark, systemDark: false).mode, .light)
    }

    func testAllOfficialPackages() throws {
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: fixtures.appending(component: "catalog.json")))
        XCTAssertEqual(catalog.themes.count, 8)
        for item in catalog.themes {
            let source = try Data(contentsOf: fixtures.appending(component: item.id + ".ferro-theme.json"))
            XCTAssertEqual(digest(source), item.sha256)
            XCTAssertEqual(source.count, item.size)
            let package = try PortableTheme(reading: source)
            XCTAssertEqual("ferro." + package.payload.id, item.id)
            let draft = ThemeDraft(importing: package)
            XCTAssertEqual(try draft.package(from: .ferroCoreDefault()).payload, package.payload)
            XCTAssertEqual(try PortableTheme(reading: package.data).payload, package.payload)
        }
    }

    func testCompleteSchemaAndIntegerAlias() throws {
        XCTAssertEqual(PortableTheme.editableKeys.count, 67)
        var draft = ThemeDraft.fixture
        draft.edits[.dark] = ["atom_input_radius_px": "{space_xs}", "radius_sm": "{dur_fast_ms}",
                              "dur_fast_ms": "20", "font_display": "3D_Sans", "terminal_ansi_green": "#34d399",
                              "chart_series_8": "{accent}"]
        let package = try draft.package(from: .ferroCoreDefault())
        let resolved = try package.payload.variants[0].resolved()
        XCTAssertEqual(resolved["atom_input_radius_px"], .integer(4))
        XCTAssertEqual(resolved["radius_sm"], .integer(20))
        draft.edits[.dark]?["dur_fast_ms"] = "25"
        XCTAssertThrowsError(try draft.package(from: .ferroCoreDefault()))
    }

    func testEngineDeniesFailingInheritedPairsInLaterVariants() throws {
        let source = try Data(contentsOf: fixtures.appending(component: "ferro.midnight.ferro-theme.json"))
        var payload = try PortableTheme(reading: source).payload
        for (mode, field, value) in [(ThemeVariant.light, "text_primary", "#ffffff"),
                                     (.highContrast, "text_primary", "#777777"),
                                     (.highContrast, "terminal_fg", "#000000"),
                                     (.highContrast, "chart_tooltip_fg", "#000000")] {
            let index = try XCTUnwrap(payload.variants.firstIndex { $0.mode == mode })
            let previous = payload.variants[index]
            payload = ThemePayload(schema_version: 1, contract_id: payload.contract_id, id: payload.id, name: payload.name,
                version: payload.version, variants: payload.variants.map {
                    $0.mode == mode ? PortableVariant(mode: mode, base: previous.base, tokens: [field: .text(value)]) : $0
                })
            XCTAssertThrowsError(try PortableTheme(reading: PortableTheme.encode(payload)), field)
            payload = try PortableTheme(reading: source).payload
        }
    }
}
