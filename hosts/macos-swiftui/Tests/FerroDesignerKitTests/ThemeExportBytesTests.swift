import CryptoKit
import XCTest
@testable import FerroDesignerKit

/// The theme files of the release before the style file. A new engine or a new export target must not change a byte.
final class ThemeExportBytesTests: XCTestCase {
    private func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private func bytes(of system: DesignSystemModel) throws -> String {
        var draft = ThemeDraft.fixture
        draft.bases = Dictionary(uniqueKeysWithValues: modes(system).map { ($0, $0.defaultBase(for: system)) })
        return digest(try draft.package(from: system).data)
    }

    /// A new system has no light colours yet, so only its dark variant passes the contrast check.
    private func modes(_ system: DesignSystemModel) -> [ThemeVariant] {
        system.lightTokenOverrides.isEmpty ? [.dark] : system.themeVariants
    }

    private func systems() -> [String: DesignSystemModel] {
        var contrast = DesignSystemModel.ferroCoreDefault()
        contrast.highContrastTokenOverrides = ["color.accent": "#ffee00", "color.on-accent": "#000000"]
        var sections = DesignSystemModel.blank(id: "sections", name: "Sections")
        sections.tokens.removeAll { $0.name == "color.surface" }
        sections.dataViz.categoricalHexes = ["#a10000", "#a20000", "#a30000", "#a40000", "#a50000", "#a60000", "#a70000", "#a80000"]
        sections.dataViz.sequentialHexes = ["#101010", "#303030", "#606060", "#909090", "#c0c0c0"]
        sections.interactionStates.focusRingColor = "#aabbcc"
        sections.surfaceElevation[1].darkHex = "#121212"
        sections.surfaceElevation[3].darkHex = "#222222"
        return ["ferro-core": .ferroCoreDefault(), "blank": .blank(id: "blank", name: "Blank"),
                "high-contrast": contrast, "sections": sections]
    }

    func testSystemsKeepTheirBytes() throws {
        XCTAssertEqual(try systems().mapValues(bytes), [
            "blank": "f9a3f0a0f82d59115f7932d60812eeef0c6e316646db54bbfab58247ce5ee7df",
            "ferro-core": "4dda87ee21d5d6b7cc110b1003759c34d91bbc6d7bd962569ec4b9e9d78dc6c7",
            "high-contrast": "dbe797449272942fddf3a40ea9932b2b1d404dd756092a2c8d6ae99b0097c50f",
            "sections": "1332acdb2484216f9ade915456fccd0199f31f8d046b87bca9cb50c4e5477af4"
        ])
    }

    func testImportedThemesKeepTheirBytes() throws {
        let folder = try XCTUnwrap(Bundle.module.resourceURL).appending(component: "OfficialThemes")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasSuffix(".ferro-theme.json") }
        let found = try files.map { file in
            let draft = ThemeDraft(importing: try PortableTheme(file: file))
            return (file.lastPathComponent, digest(try draft.package(from: .ferroCoreDefault()).data))
        }
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: found), [
            "ferro.cobalt-light.ferro-theme.json": "9fabfd0febb95306c81fdcc1a5e20f4be27866f0164750dddc0c83bbf526bf9b",
            "ferro.cobalt.ferro-theme.json": "7616b20781674e52781f1bd424b176f5ad0e827d51a0b67e6760727616535ae0",
            "ferro.ferro-light.ferro-theme.json": "eeca423af8b83b91f20cf2023e3a9a6328c94515a1ee650f319d1fee738d6045",
            "ferro.ferro.ferro-theme.json": "44e7249c5d540faa8d45a7732498f94db67b30f147de8ee73800315c70ab6271",
            "ferro.high-contrast.ferro-theme.json": "857821f7eee4feeac4e63c7377ab415eb447571f3c25d61d9cd6720f7114bccc",
            "ferro.midnight.ferro-theme.json": "2a484b4dd3fa9f03ab815d9d4132e6a692d59c67fcae128c16876ba97f639e65",
            "ferro.obsidian.ferro-theme.json": "e68e78905f5daed7e609c8fc91f1fb36f14598f23d95f8acf4f879997212f170",
            "ferro.paper.ferro-theme.json": "65baebbe8ec7ce8108cea103cb447f784b707c0904bef32d140d210d2e75aa94"
        ])
    }
}
