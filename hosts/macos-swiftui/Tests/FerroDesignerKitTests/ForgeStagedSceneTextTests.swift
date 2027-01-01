import XCTest
@testable import FerroDesignerKit

/// A scene as the text a model reads: in the stages it answers in.
final class ForgeStagedSceneTextTests: XCTestCase {
    private let lamp = ForgeSceneSpec(cameraPosition: [3, 2, 5], autoRotate: false, parts: [
        ForgeScenePart(
            name: "base", shape: .cylinder, width: 1, height: 0.2, length: 1, radius: 0.8, position: [0, 0.1, 0],
            rotationDeg: [0, 0, 0], colorHex: "#20242c", metalness: 0.9, roughness: 0.3, emissiveIntensity: 0, chamfer: 0.05,
            opacity: 1
        ),
        ForgeScenePart(
            name: "shade", shape: .cone, width: 1, height: 0.6, length: 1, radius: 0.5, position: [0.4, 2.3, 0],
            rotationDeg: [0, 0, -30], colorHex: "#f2a33a", metalness: 0.1, roughness: 0.6, emissiveHex: "#ffb347",
            emissiveIntensity: 0.8, chamfer: 0, opacity: 0.9
        )
    ])

    /// The text as a JSON object.
    private func object(_ text: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    private func keys(ofItemsUnder stage: String, in text: String) throws -> [Set<String>] {
        let items = try XCTUnwrap(try object(text)[stage] as? [[String: Any]])
        return items.map { Set($0.keys) }
    }

    func testTheTextReadsBackAsTheSameScene() {
        var reader = ForgeAnswerReader()

        reader.read(lamp.stagedJSON())

        XCTAssertTrue(reader.draft.isComplete)
        XCTAssertEqual(reader.draft.wholeScene, lamp)
    }

    func testTheStagesStandInTheOrderOfAnAnswer() throws {
        let text = lamp.stagedJSON()

        let camera = try XCTUnwrap(text.range(of: #""cameraPosition":"#))
        let scaffold = try XCTUnwrap(text.range(of: #""scaffold":["#))
        let geometry = try XCTUnwrap(text.range(of: #""geometry":["#))
        let materials = try XCTUnwrap(text.range(of: #""materials":["#))
        XCTAssertLessThan(camera.lowerBound, scaffold.lowerBound)
        XCTAssertLessThan(scaffold.lowerBound, geometry.lowerBound)
        XCTAssertLessThan(geometry.lowerBound, materials.lowerBound)
        XCTAssertFalse(text.contains("\n"), "one line: the model reads it as one value")
    }

    func testEachStageGivesEveryPartOnceWithTheFieldsOfThatStage() throws {
        let text = lamp.stagedJSON()

        XCTAssertEqual(try keys(ofItemsUnder: "scaffold", in: text), Array(
            repeating: ["name", "shape", "width", "height", "length", "radius", "position"], count: 2
        ))
        XCTAssertEqual(try keys(ofItemsUnder: "geometry", in: text), Array(repeating: ["name", "rotationDeg", "chamfer"], count: 2))
        let surface: Set<String> = ["name", "colorHex", "metalness", "roughness", "emissiveIntensity", "opacity"]
        XCTAssertEqual(try keys(ofItemsUnder: "materials", in: text), [surface, surface.union(["emissiveHex"])])
        let names = try XCTUnwrap(try object(text)["materials"] as? [[String: Any]]).map { $0["name"] as? String }
        XCTAssertEqual(names, ["base", "shade"])
    }

    func testTheTextUpToTheFirstPassGivesOnlyTheScaffold() throws {
        let stages = Set(try object(lamp.stagedJSON(upTo: .scaffold)).keys)

        XCTAssertEqual(stages, ["cameraPosition", "autoRotate", "scaffold"])
    }

    func testTheTextUpToTheSecondPassGivesScaffoldAndGeometry() throws {
        let stages = Set(try object(lamp.stagedJSON(upTo: .geometry)).keys)

        XCTAssertEqual(stages, ["cameraPosition", "autoRotate", "scaffold", "geometry"])
    }

    func testTheTextUpToTheLastTwoPassesGivesAllThreeStages() {
        XCTAssertEqual(lamp.stagedJSON(upTo: .materials), lamp.stagedJSON())
        XCTAssertEqual(lamp.stagedJSON(upTo: .binding), lamp.stagedJSON())
    }

    func testASceneThatIsStretchedSaysSoBeforeItsStages() throws {
        var tall = lamp
        tall.heightScale = 1.5

        let text = tall.stagedJSON()

        let stretch = try XCTUnwrap(text.range(of: #""heightScale":1.5"#), text)
        let scaffold = try XCTUnwrap(text.range(of: #""scaffold":["#))
        XCTAssertLessThan(stretch.lowerBound, scaffold.lowerBound)
        var reader = ForgeAnswerReader()
        reader.read(text)
        XCTAssertEqual(reader.draft.wholeScene, tall)
    }

    func testAMeasureIsGivenToTheThousandth() {
        var scene = lamp
        scene.parts[0].height = 0.1 + 0.2
        scene.parts[1].position = [1.0 / 3.0, 2, 0]

        let text = scene.stagedJSON()

        XCTAssertFalse(text.contains("0.30000000000000004"))
        XCTAssertTrue(text.contains(#""height":0.3"#), text)
        XCTAssertTrue(text.contains(#""position":[0.333,2,0]"#), text)
    }
}
