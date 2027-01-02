import XCTest
@testable import FerroDesignerKit

@MainActor
final class CommunityThemeTests: XCTestCase {
    func testBlankSystemUsesDocumentDefaultsUnlessAnExplicitBaseWasChosen() throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        h.store.setPalette(.obsidian)
        h.store.createBlankDesignSystem(name: "First")
        let expected = DesignSystemModel.blank(id: "first", name: "First")
        XCTAssertEqual(h.store.activeDesignSystem?.defaultTheme, expected.defaultTheme)
        XCTAssertEqual(h.store.activeDesignSystem?.tokens, expected.tokens)
        h.store.createBlankDesignSystem(name: "Second", palette: .paper)
        XCTAssertEqual(h.store.activeDesignSystem?.defaultTheme, ThemePaletteID.paper.rawValue)
        XCTAssertEqual(h.store.paletteID, .obsidian)
    }

    func testAppearanceDoesNotEditTheDocumentOrFollowAnImport() throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let before = try XCTUnwrap(h.store.activeDesignSystem)
        h.store.setPalette(.obsidian)
        XCTAssertEqual(h.store.activeDesignSystem?.defaultTheme, before.defaultTheme)
        XCTAssertEqual(h.store.persistence.loadDesignSystems().first?.defaultTheme, before.defaultTheme)
        h.store.applyImportedDesignSystem(.blank(id: "sun", name: "Sun", paletteID: .paper),
            bundledFiles: [], temporaryCleanupDir: nil, sourceSummary: "fixture")
        XCTAssertEqual(h.store.paletteID, .obsidian)
    }

    func testPortableExportUsesExplicitPublicIdentityAndNamedVariant() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        var ds = DesignSystemModel.ferroCoreDefault()
        ds.lightTokenOverrides["color.accent"] = "#1d4ed8"
        _ = try h.store.persistence.saveDesignSystem(ds)
        let result = await h.call(.exportBundle, [
            "system": .string(ds.id), "target": .string("ferro-theme"), "variant": .string("light"),
            "theme_id": .string("midnight"), "theme_name": .string("Midnight"), "version": .string("1.0.0")
        ])
        XCTAssertFalse(result.isError, result.body.jsonString)
        XCTAssertTrue(result.body.jsonString.contains("#1d4ed8"))
        XCTAssertTrue(result.body.jsonString.contains("@ferro/theme-schema@1"))
        XCTAssertFalse(result.body.jsonString.contains(ds.id))
        let left = try XCTUnwrap(result.body["not_exported"]?.arrayValue)
        XCTAssertTrue(left.contains { $0["names"]?.arrayValue?.contains(.string("chart colors")) == true })
        XCTAssertTrue(left.allSatisfy { $0["reason"]?.textValue?.isEmpty == false && $0["variants"] == .array([.string("light")]) })
    }

    func testAPortableExportAddsTheStyleOnlyWhenTheSystemSetsOne() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        var ds = DesignSystemModel.ferroCoreDefault()
        let args: [String: ToolValue] = [
            "system": .string(ds.id), "target": .string("ferro-theme"), "variant": .string("all"),
            "theme_id": .string("midnight"), "theme_name": .string("Midnight"), "version": .string("1.2.0")
        ]
        _ = try h.store.persistence.saveDesignSystem(ds)
        let styled = await h.call(.exportBundle, args).body
        XCTAssertEqual(styled["style_filename"]?.textValue, "midnight.ferro-style.json")
        let content = try XCTUnwrap(styled["style_content"]?.textValue)
        XCTAssertTrue(content.contains("@ferro/theme-style@1") && content.contains("1.2.0"), content)
        XCTAssertNil(styled["style_refused"])
        ds.tokens.append(DesignToken(tier: .semantic, name: "color.link", dtcgType: "color", value: "#0b0d12"))
        _ = try h.store.persistence.saveDesignSystem(ds)
        let refused = await h.call(.exportBundle, args)
        XCTAssertFalse(refused.isError, "The theme is still exported")
        XCTAssertEqual(refused.body["content"], styled["content"])
        XCTAssertNil(refused.body["style_content"])
        XCTAssertTrue(refused.body["style_refused"]?.textValue?.contains("link") == true)
        ds.tokens.removeAll { $0.tier != .semantic }
        ds.tokens.removeAll { $0.name == "color.link" }
        ds.typeScale = []
        _ = try h.store.persistence.saveDesignSystem(ds)
        let plain = await h.call(.exportBundle, args).body
        XCTAssertNotNil(plain["content"])
        for key in ["style_filename", "style_content", "style_refused"] { XCTAssertNil(plain[key], key) }
    }

    func testRequestedVariantAlsoReachesOrdinaryExports() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        var ds = DesignSystemModel.ferroCoreDefault()
        ds.highContrastTokenOverrides["color.accent"] = "#aabbcc"
        _ = try h.store.persistence.saveDesignSystem(ds)
        for target in ["dtcg-json", "swiftui", "ferro-ui"] {
            let result = await h.call(.exportBundle, [
                "system": .string(ds.id), "target": .string(target), "variant": .string("high-contrast")
            ])
            XCTAssertFalse(result.isError)
            XCTAssertTrue(result.body.jsonString.contains(target == "ferro-ui" ? "170u8" : "#aabbcc"), target)
        }
        let invalid = await h.call(.exportBundle, ["variant": .string("unknown")])
        XCTAssertTrue(invalid.isError)
    }

    func testPortableExportRejectsImplicitIdentityAndInvalidValues() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        var args: [String: ToolValue] = ["target": .string("ferro-theme"), "variant": .string("dark")]
        let implicit = await h.call(.exportBundle, args)
        XCTAssertTrue(implicit.isError)
        args.merge(["system": .string("ferro-core"), "theme_id": .string("midnight"),
                    "theme_name": .string("Midnight"), "version": .string("1.0.0")]) { _, new in new }
        for (key, bad) in [("theme_id","../private"), ("theme_name","<script>"), ("version","0.01.0"),
                           ("variant","high-contrast"), ("base","paper")] {
            var invalid = args
            invalid[key] = .string(bad)
            let response = await h.call(.exportBundle, invalid)
            XCTAssertTrue(response.isError, bad)
        }
    }

    func testNativeExportUsesThePreviewWithoutChangingTheBundle() throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let before = try XCTUnwrap(h.store.activeDesignSystem)
        h.store.designSystemPreviewVariant = .light
        let file = h.root.appendingPathComponent("light.json")
        try h.store.exportActiveDesignSystem(target: "dtcg-json", to: file)
        let json = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(json.contains("#b91c1c"))
        XCTAssertEqual(h.store.activeDesignSystem, before)
    }

    func testPaletteToolLeavesSharedModeAndDoesNotRewriteTheSystem() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let before = h.store.activeDesignSystem
        h.store.sharedPalette = .resolve(.paper)
        XCTAssertEqual(h.store.activePalette.id, .paper)
        let result = await h.call(.studioSetPalette, ["palette": .string("cobalt")], origin: .cli)
        XCTAssertFalse(result.isError)
        XCTAssertEqual(h.store.activePalette.id, .cobalt)
        XCTAssertFalse(h.store.persistence.loadSettings().followsSharedAppearance)
        XCTAssertEqual(h.store.activeDesignSystem, before)
        h.store.followSharedAppearance()
        XCTAssertEqual(h.store.activePalette.id, .paper)
    }
}
