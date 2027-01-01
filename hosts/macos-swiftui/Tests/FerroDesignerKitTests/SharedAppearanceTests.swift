import XCTest
@testable import FerroDesignerKit

final class SharedAppearanceTests: XCTestCase {
    private let example = ##"{"schema_version":1,"contract_id":"@ferro/theme-schema@1","id":"midnight","name":"Midnight","version":"1.0.0","variants":[{"mode":"dark","base":"ferro","tokens":{"accent":"#1d4ed8","accent_fg":"#ffffff","radius_sm":6}}]}"##

    func testProducerFixtureAndClosedSchema() throws {
        let data = Data(example.utf8)
        let package = try PortableTheme(reading: data)
        XCTAssertEqual(package.filename, "midnight.ferro-theme.json")
        let palette = try XCTUnwrap(package.palettes.first)
        XCTAssertEqual(palette.accent.hexString.lowercased(), "#1d4ed8")
        XCTAssertEqual(palette.radiusSm, 6)
        for (key, bad) in [("radius_sm", "url"), ("dark", "light"), ("ferro\"", "other\""),
                           ("\"accent\":", "\"script\":1,\"accent\":"), ("\"mode\":", "\"extra\":1,\"mode\":"),
                           ("\"variants\":", "\"private\":true,\"variants\":"), ("6}", "\"6\"}")] {
            let invalid = example.replacingOccurrences(of: key, with: bad)
            XCTAssertThrowsError(try PortableTheme(reading: Data(invalid.utf8)), bad)
        }
        XCTAssertThrowsError(try PortableTheme(reading: data + Data(repeating: 32, count: 262_144)))
    }

    func testSharedAppearanceReadsInstalledThemeAndPreservesPreferences() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let home = SharedThemeHome(directory: dir)
        let themes = dir.appendingPathComponent("themes")
        try FileManager.default.createDirectory(at: themes, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = themes.appendingPathComponent("ada.midnight.ferro-theme.json")
        try Data(example.utf8).write(to: file)
        let appearance = dir.appendingPathComponent("appearance.json")
        try Data(#"{"schema_version":1,"theme":"ada.midnight","mode":"system","density":"compact","motion":"reduced","revision":17}"#.utf8).write(to: appearance)
        XCTAssertEqual(try home.palette(systemDark: true)?.accent.hexString.lowercased(), "#1d4ed8")
        try home.use(.paper)
        XCTAssertEqual(try home.palette(systemDark: true)?.id, .paper)
        let saved = try JSONDecoder().decode(SharedAppearance.self, from: Data(contentsOf: appearance))
        XCTAssertEqual(saved.revision, 18)
        XCTAssertEqual(saved.density, .compact)
        XCTAssertEqual(saved.motion, .reduced)
        XCTAssertEqual(saved.mode, .light)
        let invalid = #"{"schema_version":1,"theme":"../midnight","mode":"dark","density":"touch","motion":"full","revision":1}"#
        try Data(invalid.utf8).write(to: appearance)
        XCTAssertThrowsError(try home.palette(systemDark: true))
    }
}
