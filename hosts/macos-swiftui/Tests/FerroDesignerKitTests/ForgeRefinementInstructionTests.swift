import XCTest
@testable import FerroDesignerKit

/// What the model is told about the asset a follow-up starts from.
final class ForgeRefinementInstructionTests: XCTestCase {
    private let scene = ForgeSceneSpec(cameraPosition: [3, 2, 5], autoRotate: false, parts: [
        ForgeScenePart(
            name: "base", shape: .box, width: 2, height: 0.4, length: 1, position: [0, -1, 0], rotationDeg: [0, 30, 0],
            colorHex: "#d01010", chamfer: 0.05
        ),
        ForgeScenePart(name: "ring", shape: .torus, radius: 0.4, position: [0, 1, 0], emissiveHex: "#ff8800", emissiveIntensity: 0.5)
    ])

    private var lamp: ForgeAsset {
        ForgeAsset(id: "lamp", prompt: "a lamp", title: "Desk Lamp", summary: "3D", providerLabel: "t", kind: .scene3d, scene3d: scene)
    }

    /// The lamp with its height control at one and a half.
    private var tallLamp: ForgeAsset {
        var tall = lamp
        var tuning = ForgeSceneTuning()
        tuning[.profileHeight] = 1.5
        tall.tuning = tuning
        return tall
    }

    private func mark(svg: String) -> ForgeAsset {
        ForgeAsset(id: "mark", prompt: "a mark", title: "Mark", summary: "2D", providerLabel: "t", kind: .visual2d, svgOrHtml: svg)
    }

    private func told(about asset: ForgeAsset, from pass: ForgePass = .binding) -> String {
        LiveHarnessAssetGenerator.refinementContext(of: asset, from: pass)
    }

    // MARK: The instruction

    func testAFirstGenerationNamesNoAsset() {
        let instruction = LiveHarnessAssetGenerator.buildInstruction(prompt: "a lamp", palette: .resolve(.ferro), currentAsset: nil)

        XCTAssertFalse(instruction.contains("Current displayed object"))
    }

    func testAFollowUpTellsTheModelWhatItStartsFrom() {
        let instruction = LiveHarnessAssetGenerator.buildInstruction(
            prompt: "make the ring blue", palette: .resolve(.ferro), currentAsset: lamp, fromPass: .geometry
        )

        XCTAssertTrue(instruction.contains(told(about: lamp, from: .geometry)))
        XCTAssertTrue(instruction.contains("User request: make the ring blue"))
    }

    func testAFollowUpWithNoPassStartsFromTheWholeAsset() {
        let instruction = LiveHarnessAssetGenerator.buildInstruction(
            prompt: "make the ring blue", palette: .resolve(.ferro), currentAsset: lamp
        )

        XCTAssertTrue(instruction.contains(told(about: lamp, from: .binding)))
    }

    // MARK: A 3D asset

    func testThe3DAssetIsGivenWithItsNameAndItsSceneInStages() {
        let told = told(about: lamp)

        XCTAssertTrue(told.contains(#"title="Desk Lamp""#), told)
        XCTAssertTrue(told.contains(#"kind="scene3d""#), told)
        XCTAssertTrue(told.contains(scene.stagedJSON()), told)
    }

    func testTheModelIsToldToKeepWhatTheRequestDoesNotName() {
        let told = told(about: lamp)

        XCTAssertTrue(told.contains("keep every part the request does not name as it is"), told)
        XCTAssertTrue(told.contains("When the request asks for another object, replace it"), told)
    }

    func testTheSceneIsGivenAsItsControlsChangedIt() throws {
        let tuned = try XCTUnwrap(tallLamp.tunedScene)
        XCTAssertEqual(tuned.heightScale, 1.5)

        let told = told(about: tallLamp)

        XCTAssertTrue(told.contains(tuned.stagedJSON()), told)
        XCTAssertTrue(told.contains(#""heightScale" is how many times as tall"#), told)
    }

    func testASceneThatIsNotStretchedSaysNothingOfAStretch() {
        XCTAssertFalse(told(about: lamp).contains("heightScale"))
    }

    // MARK: From an earlier pass

    func testFromTheFirstPassTheModelGetsTheScaffoldAndBuildsTheRestAnew() {
        let told = told(about: lamp, from: .scaffold)

        XCTAssertTrue(told.contains(scene.stagedJSON(upTo: .scaffold)), told)
        XCTAssertFalse(told.contains("rotationDeg"), told)
        XCTAssertFalse(told.contains("colorHex"), told)
        XCTAssertTrue(told.contains("pass v1 Spatial Scaffold"), told)
        XCTAssertTrue(told.contains("give the geometry and the materials anew"), told)
    }

    func testFromTheSecondPassTheModelGetsScaffoldAndGeometryAndBuildsTheMaterialsAnew() {
        let told = told(about: lamp, from: .geometry)

        XCTAssertTrue(told.contains(scene.stagedJSON(upTo: .geometry)), told)
        XCTAssertFalse(told.contains("colorHex"), told)
        XCTAssertTrue(told.contains("pass v2 Live Geometry"), told)
        XCTAssertTrue(told.contains("give the materials anew"), told)
        XCTAssertFalse(told.contains("the geometry and the materials anew"), told)
    }

    func testFromTheThirdPassTheModelGetsTheAssetAsGenerated() {
        let told = told(about: tallLamp, from: .materials)

        XCTAssertTrue(told.contains(scene.stagedJSON()), told)
        XCTAssertFalse(told.contains("heightScale"), told)
        XCTAssertFalse(told.contains("anew"), told)
    }

    func testAnEarlierPassGivesThePartsAsGeneratedNotAsTheControlsChangedThem() {
        let told = told(about: tallLamp, from: .scaffold)

        XCTAssertTrue(told.contains(scene.stagedJSON(upTo: .scaffold)), told)
    }

    // MARK: A 2D asset

    func testThe2DAssetIsGivenWithItsSVG() {
        let svg = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 8 8'><circle r='4'/></svg>"

        let told = told(about: mark(svg: svg))

        XCTAssertTrue(told.contains(#"title="Mark""#), told)
        XCTAssertTrue(told.contains(#"kind="visual2d""#), told)
        XCTAssertTrue(told.contains(svg), told)
        XCTAssertTrue(told.contains("keep every part the request does not name as it is"), told)
    }

    func testAPassMeansNothingForA2DAsset() {
        let asset = mark(svg: "<svg xmlns='http://www.w3.org/2000/svg'><circle r='4'/></svg>")

        XCTAssertEqual(told(about: asset, from: .scaffold), told(about: asset))
    }

    func testAnSVGTooLongToGiveIsLeftOutAndTheModelIsToldSo() {
        let long = "<svg xmlns='http://www.w3.org/2000/svg'>" + String(repeating: "<circle r='4'/>", count: 2_000) + "</svg>"
        XCTAssertGreaterThan(long.count, LiveHarnessAssetGenerator.longestSVGInAnInstruction)

        let told = told(about: mark(svg: long))

        XCTAssertFalse(told.contains("<circle"), "none of the SVG is given")
        XCTAssertTrue(told.contains("Its SVG is too long to give here"), told)
    }

    func testAnAssetWithNoSceneAndNoSVGIsGivenByNameOnly() {
        let empty = ForgeAsset(id: "e", prompt: "p", title: "Empty", summary: "s", providerLabel: "t", kind: .scene3d)

        let told = told(about: empty)

        XCTAssertTrue(told.contains(#"title="Empty""#), told)
        XCTAssertFalse(told.contains("scaffold"), told)
    }
}
