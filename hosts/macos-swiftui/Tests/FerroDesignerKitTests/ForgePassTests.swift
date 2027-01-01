import XCTest
@testable import FerroDesignerKit

/// The four passes of a 3D asset: what each pass holds of the generated scene.
final class ForgePassTests: XCTestCase {
    private let wing = ForgeScenePart(
        name: "wing", shape: .box, width: 2.0, height: 0.2, length: 0.8, radius: 0.3, position: [1, 0.5, -0.25],
        rotationDeg: [0, 15, 30], colorHex: "#d01010", metalness: 0.9, roughness: 0.1,
        emissiveHex: "#ff8800", emissiveIntensity: 0.7, chamfer: 0.05, opacity: 0.6
    )
    private var scene: ForgeSceneSpec {
        ForgeSceneSpec(cameraPosition: [1, 2, 3], autoRotate: false, parts: [wing, ForgeScenePart(name: "hub", shape: .sphere)])
    }

    func testThePassesAreNumberedAndNamedInOrder() {
        XCTAssertEqual(ForgePass.allCases, [.scaffold, .geometry, .materials, .binding])
        XCTAssertEqual(ForgePass.allCases.map(\.version), ["v1", "v2", "v3", "v4"])
        XCTAssertEqual(
            ForgePass.allCases.map(\.title), ["Spatial Scaffold", "Live Geometry", "PBR Maps", "Parametric Binding"]
        )
    }

    func testALaterPassIsGreaterThanAnEarlierOne() {
        XCTAssertEqual(ForgePass.allCases.map(\.number), [1, 2, 3, 4])
        XCTAssertEqual(ForgePass.allCases.shuffled().sorted(), [.scaffold, .geometry, .materials, .binding])
        XCTAssertLessThan(ForgePass.scaffold, .geometry)
        XCTAssertEqual(max(ForgePass.materials, .geometry), .materials)
    }

    func testEachPassSaysInOneLineWhatItHolds() {
        XCTAssertEqual(ForgePass.allCases.map(\.summary), [
            "Where each part stands and how large it is.",
            "The turn of each part and its edges.",
            "The surface of each part: colour, metal, roughness, glow and see-through.",
            "The asset itself, as the four controls change it."
        ])
    }

    func testTheScaffoldHoldsWhereEachPartStandsAndHowLargeItIs() throws {
        let part = try XCTUnwrap(scene.at(.scaffold).parts.first)

        XCTAssertEqual(part.name, "wing")
        XCTAssertEqual(part.shape, .box)
        XCTAssertEqual([part.width, part.height, part.length, part.radius], [2.0, 0.2, 0.8, 0.3])
        XCTAssertEqual(part.position, [1, 0.5, -0.25])
    }

    func testTheScaffoldHasNoTurnNoRoundedEdgeAndNoSurfaceOfItsOwn() throws {
        let part = try XCTUnwrap(scene.at(.scaffold).parts.first)

        XCTAssertEqual(part.rotationDeg, [0, 0, 0])
        XCTAssertEqual(part.chamfer, 0)
        XCTAssertEqual(part.colorHex, ForgePass.blankColorHex)
        XCTAssertEqual([part.metalness, part.roughness, part.emissiveIntensity, part.opacity], [0, 1, 0, 1])
        XCTAssertNil(part.emissiveHex)
    }

    func testTheGeometryPassAddsTheTurnAndTheEdgesAndStillNoSurface() throws {
        let part = try XCTUnwrap(scene.at(.geometry).parts.first)

        XCTAssertEqual(part.rotationDeg, [0, 15, 30])
        XCTAssertEqual(part.chamfer, 0.05)
        XCTAssertEqual(part.position, [1, 0.5, -0.25])
        XCTAssertEqual(part.colorHex, ForgePass.blankColorHex)
        XCTAssertNil(part.emissiveHex)
        XCTAssertEqual(part.opacity, 1)
    }

    func testTheLastTwoPassesHoldTheWholeGeneratedScene() {
        XCTAssertEqual(scene.at(.materials), scene)
        XCTAssertEqual(scene.at(.binding), scene)
    }

    func testEveryPassKeepsThePartsInOrderTheCameraAndTheTurn() {
        for pass in ForgePass.allCases {
            let shown = scene.at(pass)
            XCTAssertEqual(shown.parts.map(\.name), ["wing", "hub"], "\(pass)")
            XCTAssertEqual(shown.cameraPosition, [1, 2, 3], "\(pass)")
            XCTAssertFalse(shown.autoRotate, "\(pass)")
        }
    }

    func testTheLastPassOfAnAssetIsTheAssetAsItsControlsChangeIt() throws {
        var tuning = ForgeSceneTuning.neutral
        tuning[.profileHeight] = 1.5
        var asset = ForgeAsset(prompt: "p", title: "Wing", summary: "s", providerLabel: "t", kind: .scene3d, scene3d: scene)
        asset.tuning = tuning

        XCTAssertEqual(asset.scene(at: .binding), asset.tunedScene)
        XCTAssertEqual(asset.scene(at: .binding)?.heightScale, 1.5)
        XCTAssertEqual(asset.scene(at: .materials), scene, "the passes before the last show the asset as generated")
        XCTAssertEqual(asset.scene(at: .scaffold), scene.at(.scaffold))
    }

    func testA2DAssetHasNoPassScene() {
        let drawing = ForgeAsset(
            prompt: "p", title: "Glyph", summary: "s", providerLabel: "t", kind: .visual2d, svgOrHtml: "<svg/>"
        )
        XCTAssertNil(drawing.scene(at: .scaffold))
    }
}
