import XCTest
@testable import FerroDesignerKit

/// The Surfaces section and the stylesheet take the colour of an elevation level from one place.
final class SurfaceStepColorTests: XCTestCase {
    /// A dark system with a light canvas of its own, and the stock elevation levels.
    private func system() -> DesignSystemModel {
        var ds = DesignSystemModel.blank(id: "surfaces", name: "Surfaces")
        ds.tokens = [
            DesignToken(tier: .semantic, name: "color.canvas", dtcgType: "color", value: "#0b0d12"),
            DesignToken(tier: .semantic, name: "color.surface", dtcgType: "color", value: "#131720"),
            DesignToken(tier: .semantic, name: "color.elevated", dtcgType: "color", value: "#1c212e"),
            DesignToken(tier: .semantic, name: "color.text.primary", dtcgType: "color", value: "#f1f5f9")
        ]
        ds.lightTokenOverrides = ["color.canvas": "#f5f6f7", "color.surface": "#ffffff", "color.elevated": "#eceef1"]
        ds.surfaceElevation = SurfaceElevationStep.defaults
        return ds
    }

    func testALevelTakesTheColourOfItsTokenInEachMode() {
        let ds = system()
        XCTAssertEqual(SurfaceElevationStep.defaults[0].lightHex, "#f8fafc", "the stock level has another light canvas")

        let light = ds.surfaceStepColors(lightMode: true)
        XCTAssertEqual(light.map(\.step.level), [0, 1, 2, 3])
        XCTAssertEqual(light[0].value, "#f5f6f7", "the level shows the canvas the files get, not its stock colour")
        XCTAssertEqual(light[0].token, "color.canvas")
        XCTAssertEqual(light[0].drawableHex, "#f5f6f7")
        XCTAssertEqual(light[1].value, "#ffffff")
        XCTAssertEqual(light[1].token, "color.surface")
        XCTAssertEqual(light[2].value, "#eceef1")
        XCTAssertEqual(light[2].token, "color.elevated")

        let dark = ds.surfaceStepColors(lightMode: false)
        XCTAssertEqual(dark.map(\.value), ["#0b0d12", "#131720", "#1c212e", "#242b3c"])
        XCTAssertEqual(dark.map(\.id), SurfaceElevationStep.defaults.map(\.id))
    }

    func testALevelWithoutATokenKeepsItsOwnColour() {
        var ds = system()
        let overlay = ds.surfaceStepColors(lightMode: true)[3]
        XCTAssertNil(overlay.token, "no colour token stands for the overlay level")
        XCTAssertEqual(overlay.value, "#ffffff")
        XCTAssertEqual(ds.surfaceStepColors(lightMode: false)[3].value, "#242b3c")

        ds.tokens.removeAll { $0.name == "color.elevated" }
        ds.lightTokenOverrides["color.elevated"] = nil
        let elevated = ds.surfaceStepColors(lightMode: true)[2]
        XCTAssertNil(elevated.token, "a level follows a token only when the system defines it")
        XCTAssertEqual(elevated.value, "#f1f5f9")
    }

    func testALevelFollowsATokenThatPointsToAnotherToken() {
        var ds = system()
        ds.tokens.append(DesignToken(tier: .primitive, name: "slate.950", dtcgType: "color", value: "#05070b"))
        ds.tokens[0].value = "{slate.950}"
        XCTAssertEqual(ds.surfaceStepColors(lightMode: false)[0].value, "#05070b")
        XCTAssertEqual(ds.surfaceStepColors(lightMode: true)[0].value, "#f5f6f7")
    }

    func testAColourThatIsNotAHexColourIsNotDrawnAsAnotherColour() {
        var ds = system()
        ds.tokens[0].value = "oklch(0.18 0.01 260)"
        let canvas = ds.surfaceStepColors(lightMode: false)[0]
        XCTAssertEqual(canvas.value, "oklch(0.18 0.01 260)")
        XCTAssertEqual(canvas.token, "color.canvas")
        XCTAssertNil(canvas.drawableHex, "the stock colour of the level must not stand in for a colour the app cannot draw")
    }

    func testASystemWithoutLevelsHasNone() {
        var ds = system()
        ds.surfaceElevation = []
        XCTAssertEqual(ds.surfaceStepColors(lightMode: true), [])
    }

    func testTheStylesheetWritesTheSameColours() {
        var ds = system()
        ds.tokens.append(DesignToken(tier: .primitive, name: "slate.950", dtcgType: "color", value: "#05070b"))
        ds.tokens[1].value = "{slate.950}"
        for lightMode in [false, true] {
            let written = Dictionary(uniqueKeysWithValues: ds.cssTokenValues(lightMode: lightMode).map { ($0.name, $0.value) })
            let levels = ds.surfaceStepColors(lightMode: lightMode)
            XCTAssertEqual(levels.count, 4)
            for level in levels {
                XCTAssertEqual(
                    written["--elevation-\(level.step.level)-bg"], level.value,
                    "level \(level.step.level), \(lightMode ? "light" : "dark")"
                )
            }
        }
    }

    func testOnlyOnePlaceReadsTheStockColourOfALevel() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources", isDirectory: true)
        var readers: [String] = []
        for folder in ["FerroDesigner", "FerroDesignerKit", "FerroDesignerKit/Tools"] {
            let files = try FileManager.default.contentsOfDirectory(
                at: sources.appendingPathComponent(folder, isDirectory: true), includingPropertiesForKeys: nil
            ).filter { $0.pathExtension == "swift" }
            XCTAssertFalse(files.isEmpty, folder)
            for file in files {
                let source = try String(contentsOf: file, encoding: .utf8)
                if source.contains("step.lightHex") || source.contains("step.darkHex") {
                    readers.append(file.lastPathComponent)
                }
            }
        }
        XCTAssertEqual(readers, ["SurfaceStepColor.swift"])

        let view = try String(
            contentsOf: sources.appendingPathComponent("FerroDesigner/DesignSystemCraftViews.swift"), encoding: .utf8
        )
        XCTAssertTrue(view.contains("ds.surfaceStepColors(lightMode: lightMode)"))
        XCTAssertFalse(view.contains("SurfaceElevationStep.defaults"), "the section shows the levels the system has")
    }
}
