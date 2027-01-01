import XCTest
@testable import FerroDesignerKit

/// What the four controls do to a generated scene. The generated scene itself never changes.
final class ForgeSceneTuningTests: XCTestCase {
    /// A lamp: a square base, a round stem, a glowing ring and a shade with no glow colour.
    private let lamp = ForgeSceneSpec(parts: [
        ForgeScenePart(name: "base", shape: .box, width: 2.0, height: 0.4, length: 1.0, position: [0, -1, 0], chamfer: 0.05),
        ForgeScenePart(name: "stem", shape: .cylinder, height: 1.6, radius: 0.1, position: [0, 0, 0], chamfer: 0.05),
        ForgeScenePart(
            name: "ring", shape: .torus, radius: 0.4, position: [0, 1, 0],
            emissiveHex: "#ff8800", emissiveIntensity: 0.5, chamfer: 0.05
        ),
        ForgeScenePart(name: "shade", shape: .cone, height: 0.8, radius: 0.6, position: [1, 2, 0], emissiveIntensity: 0.5)
    ])

    private func part(_ name: String, in scene: ForgeSceneSpec) throws -> ForgeScenePart {
        try XCTUnwrap(scene.parts.first { $0.name == name }, "no part named \(name)")
    }

    private func tuned(_ control: ForgeTuningControl, _ value: Double) -> ForgeSceneSpec {
        var tuning = ForgeSceneTuning.neutral
        tuning[control] = value
        return tuning.applied(to: lamp)
    }

    // MARK: - The controls

    func testTheControlsAreTheDocumentedFour() {
        XCTAssertEqual(ForgeTuningControl.allCases.map(\.label), ["Profile Height", "Chamfer", "Seam Glow", "Explode Layers"])
        XCTAssertEqual(
            ForgeTuningControl.allCases.map(\.rawValue), ["profile_height", "chamfer", "seam_glow", "explode_layers"]
        )
    }

    func testEachControlStartsAtItsNeutralValueInsideItsRange() {
        for control in ForgeTuningControl.allCases {
            XCTAssertTrue(control.range.contains(control.neutral), "\(control)")
            XCTAssertEqual(ForgeSceneTuning.neutral[control], control.neutral, "\(control)")
        }
        XCTAssertTrue(ForgeSceneTuning.neutral.isNeutral)
    }

    func testTheNeutralTuningLeavesTheSceneExactlyAsGenerated() {
        XCTAssertEqual(ForgeSceneTuning.neutral.applied(to: lamp), lamp)
    }

    func testAValueOutsideTheRangeStopsAtTheEndOfTheRange() {
        var tuning = ForgeSceneTuning.neutral

        tuning[.profileHeight] = 9
        tuning[.chamfer] = -4
        tuning[.explodeLayers] = -1
        tuning[.seamGlow] = .nan

        XCTAssertEqual(tuning[.profileHeight], 2)
        XCTAssertEqual(tuning[.chamfer], -1)
        XCTAssertEqual(tuning[.explodeLayers], 0)
        XCTAssertEqual(tuning[.seamGlow], 0, "a value that is no number is the neutral value")
        XCTAssertFalse(tuning.isNeutral)
    }

    func testAValueReadsAsAPercentage() {
        XCTAssertEqual(ForgeTuningControl.profileHeight.valueLabel(1), "100%")
        XCTAssertEqual(ForgeTuningControl.profileHeight.valueLabel(1.5), "150%")
        XCTAssertEqual(ForgeTuningControl.explodeLayers.valueLabel(0.35), "35%")
        XCTAssertEqual(ForgeTuningControl.chamfer.valueLabel(0), "0%")
        XCTAssertEqual(ForgeTuningControl.chamfer.valueLabel(0.4), "+40%")
        XCTAssertEqual(ForgeTuningControl.seamGlow.valueLabel(-0.25), "−25%")
    }

    // MARK: - Profile Height

    func testProfileHeightStretchesTheWholeAssetAndKeepsEveryPart() {
        let tall = tuned(.profileHeight, 1.5)

        XCTAssertEqual(tall.heightScale, 1.5)
        XCTAssertEqual(tall.parts, lamp.parts, "the stretch is one number for the whole asset")
    }

    func testProfileHeightMultipliesAStretchTheSceneAlreadyHas() {
        var stretched = lamp
        stretched.heightScale = 2
        var tuning = ForgeSceneTuning.neutral
        tuning[.profileHeight] = 0.5

        XCTAssertEqual(tuning.applied(to: stretched).heightScale, 1)
    }

    func testATallerAssetNeedsALargerBoundingRadius() {
        let tower = ForgeSceneSpec(parts: [ForgeScenePart(shape: .box, width: 1, height: 4, length: 1)])
        var twice = tower
        twice.heightScale = 2

        XCTAssertGreaterThan(twice.boundingRadius, tower.boundingRadius * 1.5)
        XCTAssertGreaterThan(
            twice.cameraPlacement(.front).position.length, tower.cameraPlacement(.front).position.length
        )
    }

    func testASceneWithoutAStretchDecodesAndEncodesAsBefore() throws {
        let old = #"{"cameraPosition":[1,2,3],"autoRotate":false,"parts":[{"name":"a","shape":"box"}]}"#

        let scene = try JSONDecoder().decode(ForgeSceneSpec.self, from: Data(old.utf8))
        let written = String(decoding: try JSONEncoder().encode(scene), as: UTF8.self)

        XCTAssertEqual(scene.heightScale, 1)
        XCTAssertFalse(written.contains("heightScale"), "a scene that is not stretched does not say so")
    }

    func testAStretchedSceneKeepsItsStretchThroughJSON() throws {
        var scene = lamp
        scene.heightScale = 1.25

        let back = try JSONDecoder().decode(ForgeSceneSpec.self, from: JSONEncoder().encode(scene))

        XCTAssertEqual(back, scene)
    }

    // MARK: - Chamfer

    func testChamferRoundsABoxUpToWhatItsThinnestSideAllows() throws {
        let limit = 0.4 * 0.45

        XCTAssertEqual(try part("base", in: tuned(.chamfer, 1)).chamfer, limit, accuracy: 0.0001)
        XCTAssertEqual(try part("base", in: tuned(.chamfer, 0.5)).chamfer, 0.05 + (limit - 0.05) / 2, accuracy: 0.0001)
    }

    func testChamferSharpensABoxDownToACrispEdge() throws {
        XCTAssertEqual(try part("base", in: tuned(.chamfer, -1)).chamfer, 0, accuracy: 0.0001)
        XCTAssertEqual(try part("base", in: tuned(.chamfer, -0.5)).chamfer, 0.025, accuracy: 0.0001)
    }

    func testChamferRoundsABoxThatWasGeneratedCrisp() throws {
        let crisp = ForgeSceneSpec(parts: [ForgeScenePart(name: "slab", shape: .box, width: 2, height: 1, length: 1, chamfer: 0)])
        var tuning = ForgeSceneTuning.neutral
        tuning[.chamfer] = 1

        XCTAssertEqual(try part("slab", in: tuning.applied(to: crisp)).chamfer, 0.45, accuracy: 0.0001)
    }

    func testChamferLeavesEveryShapeWithoutEdgesAlone() throws {
        let round = tuned(.chamfer, 1)

        XCTAssertEqual(try part("stem", in: round), try part("stem", in: lamp))
        XCTAssertEqual(try part("ring", in: round), try part("ring", in: lamp), "a ring's number sets its thickness")
        XCTAssertEqual(try part("shade", in: round), try part("shade", in: lamp))
    }

    // MARK: - Seam Glow

    func testSeamGlowRaisesAPartThatHasAGlowColour() throws {
        XCTAssertEqual(try part("ring", in: tuned(.seamGlow, 1)).emissiveIntensity, 2, accuracy: 0.0001)
        XCTAssertEqual(try part("ring", in: tuned(.seamGlow, 0.5)).emissiveIntensity, 1.25, accuracy: 0.0001)
    }

    func testSeamGlowDimsAPartDownToDark() throws {
        XCTAssertEqual(try part("ring", in: tuned(.seamGlow, -1)).emissiveIntensity, 0, accuracy: 0.0001)
        XCTAssertEqual(try part("ring", in: tuned(.seamGlow, -0.5)).emissiveIntensity, 0.25, accuracy: 0.0001)
    }

    func testSeamGlowLeavesAPartWithoutAGlowColourAlone() throws {
        XCTAssertEqual(try part("shade", in: tuned(.seamGlow, 1)), try part("shade", in: lamp))
        XCTAssertEqual(try part("base", in: tuned(.seamGlow, 1)), try part("base", in: lamp))
    }

    func testSeamGlowNeverDimsAPartThatIsBrighterThanTheBrightestItGives() throws {
        let bright = ForgeSceneSpec(parts: [
            ForgeScenePart(name: "sun", shape: .sphere, emissiveHex: "#ffffff", emissiveIntensity: 5)
        ])
        var tuning = ForgeSceneTuning.neutral
        tuning[.seamGlow] = 1

        XCTAssertEqual(try part("sun", in: tuning.applied(to: bright)).emissiveIntensity, 5, accuracy: 0.0001)
    }

    // MARK: - Explode Layers

    func testExplodeLayersMovesEveryPartAwayFromTheMiddleOfTheParts() throws {
        // The middle of the four parts is (0.25, 0.5, 0). At full value a part stands 2.5 times as far from it.
        let apart = tuned(.explodeLayers, 1)

        XCTAssertEqual(try part("base", in: apart).position, [0.25 - 0.25 * 2.5, 0.5 - 1.5 * 2.5, 0])
        XCTAssertEqual(try part("shade", in: apart).position, [0.25 + 0.75 * 2.5, 0.5 + 1.5 * 2.5, 0])
    }

    func testExplodeLayersKeepsTheSizeAndTheTurnOfEachPart() throws {
        let apart = tuned(.explodeLayers, 0.6)

        for (moved, generated) in zip(apart.parts, lamp.parts) {
            var back = moved
            back.position = generated.position
            XCTAssertEqual(back, generated, generated.name)
        }
        XCTAssertGreaterThan(apart.boundingRadius, lamp.boundingRadius)
    }

    func testExplodeLayersHalfWayMovesHalfAsFar() throws {
        XCTAssertEqual(try part("base", in: tuned(.explodeLayers, 0.5)).position[1], 0.5 - 1.5 * 1.75, accuracy: 0.0001)
    }

    // MARK: - A control with nothing to act on

    func testEveryControlHasSomethingToActOnInTheLamp() {
        for control in ForgeTuningControl.allCases {
            XCTAssertNil(lamp.reasonNotTunable(control), "\(control)")
        }
    }

    func testAControlSaysWhyItHasNothingToActOn() {
        let ball = ForgeSceneSpec(parts: [ForgeScenePart(name: "ball", shape: .sphere)])
        let twoBallsInOnePlace = ForgeSceneSpec(parts: [
            ForgeScenePart(name: "a", shape: .sphere), ForgeScenePart(name: "b", shape: .sphere, radius: 0.2)
        ])

        XCTAssertNil(ball.reasonNotTunable(.profileHeight))
        XCTAssertEqual(ball.reasonNotTunable(.chamfer), "No box part to round")
        XCTAssertEqual(ball.reasonNotTunable(.seamGlow), "No part has a glow colour")
        XCTAssertEqual(ball.reasonNotTunable(.explodeLayers), "Needs parts in two places")
        XCTAssertEqual(twoBallsInOnePlace.reasonNotTunable(.explodeLayers), "Needs parts in two places")
        XCTAssertEqual(ForgeSceneSpec(parts: []).reasonNotTunable(.profileHeight), "The asset has no parts")
    }

    // MARK: - The asset

    private func lampAsset(tuning: ForgeSceneTuning? = nil) -> ForgeAsset {
        var asset = ForgeAsset(
            id: "lamp", prompt: "a lamp", title: "Lamp", summary: "3D", providerLabel: "t", kind: .scene3d, scene3d: lamp
        )
        asset.tuning = tuning
        return asset
    }

    func testAnAssetWithoutTuningShowsItsGeneratedScene() {
        XCTAssertEqual(lampAsset().tunedScene, lamp)
        XCTAssertEqual(lampAsset().asShown, lampAsset())
    }

    func testAnAssetShowsItsSceneAsTheTuningChangesIt() {
        var tuning = ForgeSceneTuning.neutral
        tuning[.profileHeight] = 1.5
        tuning[.explodeLayers] = 1

        XCTAssertEqual(lampAsset(tuning: tuning).tunedScene, tuning.applied(to: lamp))
    }

    func testTheAssetAsShownHasTheTuningWorkedIntoItsScene() {
        var tuning = ForgeSceneTuning.neutral
        tuning[.chamfer] = 1

        let shown = lampAsset(tuning: tuning).asShown

        XCTAssertEqual(shown.scene3d, tuning.applied(to: lamp))
        XCTAssertNil(shown.tuning, "worked in once, the tuning must not apply a second time")
        XCTAssertEqual(shown.id, "lamp")
    }

    func testAnAssetSavedBeforeTheControlsExistedStillLoads() throws {
        let old = #"{"id":"a","prompt":"p","title":"T","summary":"s","providerLabel":"t","kind":"scene3d","scene3d":{"parts":[]}}"#

        let asset = try JSONDecoder().decode(ForgeAsset.self, from: Data(old.utf8))

        XCTAssertNil(asset.tuning)
    }

    func testAnUntunedAssetIsSavedWithoutATuningEntry() throws {
        let written = String(decoding: try JSONEncoder().encode(lampAsset()), as: UTF8.self)

        XCTAssertFalse(written.contains("tuning"))
    }

    func testATuningOutsideTheRangesIsHeldToThemWhenItIsRead() throws {
        let edited = #"{"profileHeight":40,"chamfer":-3,"seamGlow":0.5}"#

        let tuning = try JSONDecoder().decode(ForgeSceneTuning.self, from: Data(edited.utf8))

        XCTAssertEqual(tuning[.profileHeight], 2)
        XCTAssertEqual(tuning[.chamfer], -1)
        XCTAssertEqual(tuning[.seamGlow], 0.5)
        XCTAssertEqual(tuning[.explodeLayers], 0, "a value that is missing is the neutral value")
    }
}
