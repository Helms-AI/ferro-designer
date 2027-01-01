import XCTest
@testable import FerroDesignerKit

/// The draft of a 3D asset: what the model's answer has given so far, stage by stage.
final class ForgeDraftTests: XCTestCase {
    private let answer = """
    {"kind":"scene3d","title":"Desk Lamp","summary":"A lamp with a warm glow.","cameraPosition":[3,2,5],"autoRotate":false,
     "scaffold":[
       {"name":"base","shape":"cylinder","height":0.2,"radius":0.8,"position":[0,0.1,0]},
       {"name":"arm","shape":"box","width":0.2,"height":2.0,"length":0.2,"position":[0,1.2,0]},
       {"name":"shade","shape":"cone","height":0.6,"radius":0.5,"position":[0.4,2.3,0]}],
     "geometry":[
       {"name":"base","rotationDeg":[0,0,0],"chamfer":0.0},
       {"name":"arm","rotationDeg":[0,0,18],"chamfer":0.05},
       {"name":"shade","rotationDeg":[0,0,-30],"chamfer":0.0}],
     "materials":[
       {"name":"base","colorHex":"#20242c","metalness":0.9,"roughness":0.3,"emissiveHex":null,"emissiveIntensity":0,"opacity":1},
       {"name":"arm","colorHex":"#8a8f98","metalness":1.0,"roughness":0.2,"opacity":1},
       {"name":"shade","colorHex":"#f2a33a","metalness":0.1,"roughness":0.6,"emissiveHex":"#ffb347","emissiveIntensity":0.8,"opacity":0.9}]}
    """

    private let base = ForgeScenePart(
        name: "base", shape: .cylinder, height: 0.2, radius: 0.8, position: [0, 0.1, 0], rotationDeg: [0, 0, 0],
        colorHex: "#20242c", metalness: 0.9, roughness: 0.3, emissiveHex: nil, emissiveIntensity: 0, chamfer: 0, opacity: 1
    )
    private let arm = ForgeScenePart(
        name: "arm", shape: .box, width: 0.2, height: 2.0, length: 0.2, position: [0, 1.2, 0], rotationDeg: [0, 0, 18],
        colorHex: "#8a8f98", metalness: 1.0, roughness: 0.2, chamfer: 0.05, opacity: 1
    )
    private let shade = ForgeScenePart(
        name: "shade", shape: .cone, height: 0.6, radius: 0.5, position: [0.4, 2.3, 0], rotationDeg: [0, 0, -30],
        colorHex: "#f2a33a", metalness: 0.1, roughness: 0.6, emissiveHex: "#ffb347", emissiveIntensity: 0.8, chamfer: 0, opacity: 0.9
    )

    /// The draft once the answer has arrived up to and with `text`.
    private func draft(upTo text: String, of answer: String? = nil, file: StaticString = #filePath, line: UInt = #line) throws -> ForgeDraft {
        let answer = answer ?? self.answer
        let end = try XCTUnwrap(answer.range(of: text), "\"\(text)\" is not in the answer", file: file, line: line).upperBound
        var reader = ForgeAnswerReader()
        reader.read(String(answer[..<end]))
        return reader.draft
    }

    private func draft(of answer: String) -> ForgeDraft {
        var reader = ForgeAnswerReader()
        reader.read(answer)
        return reader.draft
    }

    // MARK: Before the first part

    func testBeforeTheFirstPartTheDraftHoldsTheNameAndNoScene() throws {
        let draft = try draft(upTo: #""scaffold":["#)

        XCTAssertEqual(draft.kind, .scene3d)
        XCTAssertEqual(draft.title, "Desk Lamp")
        XCTAssertEqual(draft.summary, "A lamp with a warm glow.")
        XCTAssertEqual(draft.stage, .scaffold)
        XCTAssertTrue(draft.parts.isEmpty)
        XCTAssertNil(draft.scene)
    }

    func testBeforeAStageBeginsTheDraftNamesNoStage() throws {
        let draft = try draft(upTo: #""title":"Desk Lamp","#)

        XCTAssertNil(draft.stage)
        XCTAssertNil(draft.progress)
    }

    // MARK: Scaffold

    func testEachPartOfTheScaffoldIsThereOnceItIsComplete() throws {
        let one = try draft(upTo: #""position":[0,0.1,0]}"#)
        let two = try draft(upTo: #""position":[0,1.2,0]}"#)

        XCTAssertEqual(one.parts.map(\.part.name), ["base"])
        XCTAssertEqual(two.parts.map(\.part.name), ["base", "arm"])
        XCTAssertEqual(one.scene?.parts.count, 1)
    }

    func testAPartOfTheScaffoldStandsInItsPlaceWithItsSizeAndNoSurface() throws {
        let shown = try XCTUnwrap(try draft(upTo: #""position":[0,0.1,0]}"#).scene?.parts.first)

        XCTAssertEqual(shown.shape, .cylinder)
        XCTAssertEqual(shown.height, 0.2)
        XCTAssertEqual(shown.radius, 0.8)
        XCTAssertEqual(shown.position, [0, 0.1, 0])
        XCTAssertEqual(shown, base.at(.scaffold))
    }

    func testTheScaffoldShowsNoTurnAndNoSurfaceEvenWhenAPartGivesThemEarly() {
        let early = ##"{"scaffold":[{"name":"slab","shape":"box","rotationDeg":[0,45,0],"chamfer":0.3,"colorHex":"#ff0000"}"##

        let draft = draft(of: early)

        XCTAssertEqual(draft.scene?.parts.first?.rotationDeg, [0, 0, 0])
        XCTAssertEqual(draft.scene?.parts.first?.chamfer, 0)
        XCTAssertEqual(draft.scene?.parts.first?.colorHex, ForgePass.blankColorHex)
        XCTAssertEqual(draft.parts.first?.part.rotationDeg, [0, 45, 0], "the part keeps what the answer gave, for the later stages")
        XCTAssertEqual(draft.parts.first?.part.colorHex, "#ff0000")
    }

    func testTheSceneOfADraftHasTheCameraTheAnswerGave() throws {
        let draft = try draft(upTo: #""position":[0,0.1,0]}"#)

        XCTAssertEqual(draft.scene?.cameraPosition, [3, 2, 5])
        XCTAssertEqual(draft.scene?.autoRotate, false)
    }

    func testADraftWithNoCameraUsesTheUsualOne() {
        let draft = draft(of: #"{"scaffold":[{"name":"slab"}"#)

        XCTAssertEqual(draft.scene?.cameraPosition, ForgeSceneSpec(parts: []).cameraPosition)
    }

    func testAnAnswerThatGivesAStretchGivesTheSceneStretched() {
        let draft = draft(of: #"{"heightScale":1.5,"scaffold":[{"name":"slab"}]}"#)

        XCTAssertEqual(draft.scene?.heightScale, 1.5)
        XCTAssertEqual(draft.wholeScene?.heightScale, 1.5)
    }

    func testAStretchThatIsNoSizeIsLeftOut() {
        for stretch in ["0", "-2", #""tall""#, "null"] {
            let draft = draft(of: #"{"heightScale":\#(stretch),"scaffold":[{"name":"slab"}]}"#)

            XCTAssertEqual(draft.scene?.heightScale, 1, "heightScale \(stretch)")
        }
    }

    // MARK: Geometry

    func testGeometryTurnsThePartItNamesAndLeavesTheOthers() throws {
        let draft = try draft(upTo: #""rotationDeg":[0,0,18],"chamfer":0.05}"#)
        let shown = try XCTUnwrap(draft.scene?.parts)

        XCTAssertEqual(draft.stage, .geometry)
        XCTAssertEqual(shown[1], arm.at(.geometry))
        XCTAssertEqual(shown[1].rotationDeg, [0, 0, 18])
        XCTAssertEqual(shown[1].chamfer, 0.05)
        XCTAssertEqual(shown[1].colorHex, ForgePass.blankColorHex, "a part has no surface before the materials stage")
        XCTAssertEqual(shown[2], shade.at(.scaffold), "the shade is not turned yet")
        XCTAssertEqual(draft.parts.map(\.reached), [.geometry, .geometry, .scaffold])
    }

    // MARK: Materials

    func testMaterialsGiveThePartTheyNameItsSurface() throws {
        let draft = try draft(upTo: #""emissiveHex":null,"emissiveIntensity":0,"opacity":1}"#)
        let shown = try XCTUnwrap(draft.scene?.parts)

        XCTAssertEqual(draft.stage, .materials)
        XCTAssertEqual(shown[0], base)
        XCTAssertEqual(shown[1], arm.at(.geometry), "the arm has no surface yet")
        XCTAssertEqual(draft.parts.map(\.reached), [.materials, .geometry, .geometry])
    }

    func testTheWholeAnswerGivesTheWholeScene() {
        let draft = draft(of: answer)
        let whole = ForgeSceneSpec(cameraPosition: [3, 2, 5], autoRotate: false, parts: [base, arm, shade])

        XCTAssertEqual(draft.wholeScene, whole)
        XCTAssertEqual(draft.scene, whole, "once every stage is there, the draft shows the asset itself")
        XCTAssertTrue(draft.isComplete)
    }

    func testADraftIsNotCompleteBeforeTheAnswerEnds() throws {
        XCTAssertFalse(try draft(upTo: #""emissiveIntensity":0.8,"opacity":0.9}"#).isComplete)
    }

    // MARK: Which part a stage entry belongs to

    func testAStageEntryWithAnotherNameGoesToThePartAtItsPlace() {
        let renamed = """
        {"scaffold":[{"name":"base"},{"name":"arm"}],
         "geometry":[{"name":"Base Plate","chamfer":0.1},{"name":"Arm Beam","chamfer":0.2}]}
        """

        XCTAssertEqual(draft(of: renamed).parts.map(\.part.chamfer), [0.1, 0.2])
    }

    func testAStageEntryWithNoNameGoesToThePartAtItsPlace() {
        let unnamed = ##"{"scaffold":[{"name":"base"},{"name":"arm"}],"materials":[{"colorHex":"#111111"},{"colorHex":"#222222"}]}"##

        XCTAssertEqual(draft(of: unnamed).parts.map(\.part.colorHex), ["#111111", "#222222"])
    }

    func testAStageEntryInAnotherOrderStillGoesToThePartItNames() {
        let swapped = #"{"scaffold":[{"name":"base"},{"name":"arm"}],"geometry":[{"name":"ARM ","chamfer":0.2},{"name":"base","chamfer":0.1}]}"#

        XCTAssertEqual(draft(of: swapped).parts.map(\.part.chamfer), [0.1, 0.2])
    }

    func testTwoPartsWithTheSameNameEachGetTheirOwnEntry() {
        let twins = """
        {"scaffold":[{"name":"leg","position":[-1,0,0]},{"name":"leg","position":[1,0,0]}],
         "geometry":[{"name":"leg","rotationDeg":[0,0,5]},{"name":"leg","rotationDeg":[0,0,-5]}]}
        """

        XCTAssertEqual(draft(of: twins).parts.map(\.part.rotationDeg), [[0, 0, 5], [0, 0, -5]])
    }

    func testAStageEntryForAPartThatIsNotThereIsLeftOut() {
        let extra = #"{"scaffold":[{"name":"base"}],"geometry":[{"name":"base","chamfer":0.1},{"name":"ghost","chamfer":0.9}]}"#

        let draft = draft(of: extra)

        XCTAssertEqual(draft.parts.count, 1)
        XCTAssertEqual(draft.parts.first?.part.chamfer, 0.1)
    }

    func testAPartTheLaterStagesDoNotNameKeepsTheUsualValues() {
        let short = ##"{"scaffold":[{"name":"base"},{"name":"arm","shape":"box"}],"geometry":[],"materials":[{"name":"base","colorHex":"#111111"}]}"##
        let usual = ForgeScenePart(name: "arm", shape: .box)

        let draft = draft(of: short)

        XCTAssertEqual(draft.wholeScene?.parts.last, usual)
        XCTAssertEqual(draft.parts.last?.reached, .scaffold)
    }

    // MARK: Lenient reading

    func testAShapeIsReadInAnyCaseAndAnUnknownShapeIsABox() {
        let shapes = #"{"scaffold":[{"name":"a","shape":"CYLINDER"},{"name":"b","shape":"teapot"},{"name":"c"}]}"#

        XCTAssertEqual(draft(of: shapes).parts.map(\.part.shape), [.cylinder, .box, .box])
    }

    func testAnItemThatIsNotAnObjectIsLeftOut() {
        XCTAssertEqual(draft(of: #"{"scaffold":["base",{"name":"arm"},7]}"#).parts.map(\.part.name), ["arm"])
    }

    func testA2DAnswerHasNoSceneAndNoStage() {
        let draft = draft(of: #"{"kind":"visual2d","title":"Mark","summary":"A mark.","svg":"<svg xmlns='http://www.w3.org/2000/svg'/>"}"#)

        XCTAssertEqual(draft.kind, .visual2d)
        XCTAssertNil(draft.scene)
        XCTAssertNil(draft.stage)
        XCTAssertNil(draft.progress)
    }

    func testASceneThatComesInOnePieceIsNotADraft() {
        let onePiece = #"{"kind":"scene3d","title":"Slab","scene3d":{"parts":[{"name":"slab","shape":"box"}]}}"#

        XCTAssertTrue(draft(of: onePiece).parts.isEmpty)
        XCTAssertNil(draft(of: onePiece).scene)
    }

    // MARK: The progress line

    func testTheProgressLineNamesTheStageAndCountsTheParts() throws {
        XCTAssertEqual(try draft(upTo: #""scaffold":["#).progress, "v1 Spatial Scaffold")
        XCTAssertEqual(try draft(upTo: #""position":[0,0.1,0]}"#).progress, "v1 Spatial Scaffold · 1 part")
        XCTAssertEqual(try draft(upTo: #""position":[0.4,2.3,0]}]"#).progress, "v1 Spatial Scaffold · 3 parts")
        XCTAssertEqual(try draft(upTo: #""geometry":["#).progress, "v2 Live Geometry · 0 of 3 parts")
        XCTAssertEqual(try draft(upTo: #""rotationDeg":[0,0,18],"chamfer":0.05}"#).progress, "v2 Live Geometry · 2 of 3 parts")
        XCTAssertEqual(try draft(upTo: #""emissiveHex":null,"emissiveIntensity":0,"opacity":1}"#).progress, "v3 PBR Maps · 1 of 3 parts")
        XCTAssertEqual(draft(of: answer).progress, "v3 PBR Maps · 3 of 3 parts")
    }

    // MARK: Reading piece by piece

    func testReadingSaysWhetherThePieceChangedTheDraft() {
        var reader = ForgeAnswerReader()

        XCTAssertFalse(reader.read("Here is the asset:\n"))
        XCTAssertTrue(reader.read(#"{"title":"Lamp","#))
        XCTAssertFalse(reader.read(#""scaffold""#))
        XCTAssertTrue(reader.read(":["), "the stage begins")
        XCTAssertFalse(reader.read(#"{"name":"ba"#))
        XCTAssertTrue(reader.read(#"se"}"#))
    }

    func testAnAnswerThatArrivesOneCharacterAtATimeGivesTheSameDraft() {
        var reader = ForgeAnswerReader()
        for character in answer {
            reader.read(String(character))
        }

        XCTAssertEqual(reader.draft, draft(of: answer))
    }

    func testThePartsOnlyGrowWhileTheAnswerArrives() {
        var reader = ForgeAnswerReader()
        var counts: [Int] = []
        var stages: [ForgePass] = []
        for character in answer {
            if reader.read(String(character)) {
                counts.append(reader.draft.parts.count)
                if let stage = reader.draft.stage, stages.last != stage { stages.append(stage) }
            }
        }

        XCTAssertEqual(counts, counts.sorted())
        XCTAssertEqual(stages, [.scaffold, .geometry, .materials])
    }
}
