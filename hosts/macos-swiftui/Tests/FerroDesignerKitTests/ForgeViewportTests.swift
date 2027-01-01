import XCTest
@testable import FerroDesignerKit

/// Answers every prompt with a one-box 3D asset. No model runs.
private final class BoxForge: AssetGenerating, @unchecked Sendable {
    let autoRotate: Bool

    init(autoRotate: Bool) { self.autoRotate = autoRotate }

    func generate(
        prompt: String, modelID: String, providerLabel: String, palette: ThemePalette, currentAsset: ForgeAsset?
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        .success(ForgeAsset(
            prompt: prompt, title: "Box", summary: "A box", providerLabel: providerLabel, kind: .scene3d,
            scene3d: ForgeSceneSpec(autoRotate: autoRotate, parts: [ForgeScenePart()])
        ))
    }
}

/// Where the camera presets stand, and what the viewport state does when assets come and go.
@MainActor
final class ForgeViewportTests: XCTestCase {
    private let slab = ForgeSceneSpec(parts: [ForgeScenePart(shape: .box, width: 2.0, height: 0.5, length: 1.0)])

    // MARK: - Camera presets

    func testFrontLooksAlongTheDepthAxisWithYUp() {
        let front = slab.cameraPlacement(.front)

        XCTAssertEqual(front.position.x, 0, accuracy: 0.001)
        XCTAssertEqual(front.position.y, 0, accuracy: 0.001)
        XCTAssertGreaterThan(front.position.z, 1)
        XCTAssertEqual(front.up, ForgeVector(x: 0, y: 1, z: 0))
    }

    func testTopLooksStraightDownWithTheBackOfTheAssetUp() {
        let top = slab.cameraPlacement(.top)

        XCTAssertEqual(top.position.x, 0, accuracy: 0.001)
        XCTAssertGreaterThan(top.position.y, 1)
        XCTAssertEqual(top.position.z, 0, accuracy: 0.001)
        XCTAssertEqual(top.up, ForgeVector(x: 0, y: 0, z: -1))
    }

    func testIsoLooksFromAboveTheFrontRightCorner() {
        let iso = slab.cameraPlacement(.iso)

        XCTAssertGreaterThan(iso.position.x, 1)
        XCTAssertGreaterThan(iso.position.y, 1)
        XCTAssertGreaterThan(iso.position.z, 1)
        XCTAssertEqual(iso.up, ForgeVector(x: 0, y: 1, z: 0))
    }

    func testNoPresetIsTheAssetsOwnCamera() {
        let spec = ForgeSceneSpec(cameraPosition: [1, 6, -3], parts: slab.parts)

        XCTAssertEqual(spec.cameraPlacement(nil).position, ForgeVector(x: 1, y: 6, z: -3))
    }

    func testACameraTheAssetDoesNotGiveFallsBackToTheUsualOne() {
        let missing = ForgeSceneSpec(cameraPosition: [2], parts: slab.parts)
        let atTheMiddle = ForgeSceneSpec(cameraPosition: [0, 0, 0], parts: slab.parts)

        XCTAssertEqual(missing.cameraPlacement(nil).position, ForgeVector(x: 4.2, y: 2.8, z: 4.8))
        XCTAssertEqual(atTheMiddle.cameraPlacement(nil).position, ForgeVector(x: 4.2, y: 2.8, z: 4.8))
    }

    func testEveryPresetKeepsTheDistanceOfTheAssetsOwnCamera() {
        let own = slab.cameraPlacement(nil).position.length

        for preset in ForgeCameraPreset.allCases {
            XCTAssertEqual(slab.cameraPlacement(preset).position.length, own, accuracy: 0.001, "\(preset)")
        }
    }

    func testAPresetStepsBackUntilALargeAssetFits() {
        let tower = ForgeSceneSpec(cameraPosition: [1, 1, 1], parts: [
            ForgeScenePart(shape: .cylinder, height: 8, radius: 1, position: [3, 0, 0])
        ])

        XCTAssertGreaterThan(tower.boundingRadius, 4)
        for preset in ForgeCameraPreset.allCases {
            XCTAssertGreaterThanOrEqual(
                tower.cameraPlacement(preset).position.length, tower.boundingRadius * 2, "\(preset)"
            )
        }
    }

    func testTheBoundingRadiusReachesTheFarCornerOfEveryPart() {
        let box = ForgeSceneSpec(parts: [ForgeScenePart(shape: .box, width: 2, height: 2, length: 2)])
        let ballAway = ForgeSceneSpec(parts: [ForgeScenePart(shape: .sphere, radius: 0.5, position: [0, 3, 0])])

        XCTAssertEqual(box.boundingRadius, 3.0.squareRoot(), accuracy: 0.001)
        XCTAssertEqual(ballAway.boundingRadius, 3.5, accuracy: 0.001)
        XCTAssertGreaterThan(ForgeSceneSpec(parts: []).boundingRadius, 0)
    }

    // MARK: - Viewport state

    func testTheViewportStartsInPBRWithTheAssetsOwnCamera() throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }

        XCTAssertEqual(h.store.forgeViewport.viewMode, .pbr)
        XCTAssertNil(h.store.forgeViewport.camera)
    }

    func testChoosingTheSamePresetAgainCountsAsANewChoice() throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }

        h.store.chooseForgeCamera(.front)
        let first = h.store.forgeViewport.cameraChoices
        h.store.chooseForgeCamera(.front)

        XCTAssertEqual(h.store.forgeViewport.camera, .front)
        XCTAssertEqual(h.store.forgeViewport.cameraChoices, first + 1, "the viewport must move a camera the person has dragged away")
    }

    func testANewAssetTurnsOnlyWhenItAsksTo() async throws {
        for asks in [true, false] {
            let h = try ToolHarness(assetGenerator: BoxForge(autoRotate: asks))
            defer { h.cleanUp() }
            h.store.forgeViewport.turntable = !asks

            _ = await h.store.performForgeAssetGeneration(prompt: "a box", recordUndoSnapshot: false).value

            XCTAssertEqual(h.store.forgeViewport.turntable, asks)
        }
    }

    func testTheAssetTheAppOpensOnTurnsOnlyWhenItAsksTo() throws {
        for asks in [true, false] {
            let h = try ToolHarness()
            defer { h.cleanUp() }
            try h.store.persistence.saveForgeAsset(ForgeAsset(
                id: "slab", prompt: "a slab", title: "Slab", summary: "3D", providerLabel: "t", kind: .scene3d,
                scene3d: ForgeSceneSpec(autoRotate: asks, parts: slab.parts)
            ))

            // A running app that finds its first asset on disk, and an app that starts with it there.
            h.store.reloadPersistedStateFromDisk()
            let reopened = StudioStore.isolated(persistence: DiskPersistenceStore(rootURL: h.root))
            reopened.loadPersistedState()

            XCTAssertEqual(h.store.currentForgeAsset?.id, "slab")
            XCTAssertEqual(h.store.forgeViewport.turntable, asks, "found on disk while running")
            XCTAssertEqual(reopened.currentForgeAsset?.id, "slab")
            XCTAssertEqual(reopened.forgeViewport.turntable, asks, "there at the start")
        }
    }

    func testANewAssetIsShownFromItsOwnCameraInTheChosenViewMode() async throws {
        let h = try ToolHarness(assetGenerator: BoxForge(autoRotate: true))
        defer { h.cleanUp() }
        h.store.forgeViewport.viewMode = .clay
        h.store.chooseForgeCamera(.top)

        _ = await h.store.performForgeAssetGeneration(prompt: "a box", recordUndoSnapshot: false).value

        XCTAssertNil(h.store.forgeViewport.camera)
        XCTAssertEqual(h.store.forgeViewport.viewMode, .clay)
    }

    func testChoosingAnAssetFromHistoryKeepsTheViewport() async throws {
        let h = try ToolHarness(assetGenerator: BoxForge(autoRotate: true))
        defer { h.cleanUp() }
        _ = await h.store.performForgeAssetGeneration(prompt: "a box", recordUndoSnapshot: false).value
        let asset = try XCTUnwrap(h.store.currentForgeAsset)
        h.store.forgeViewport.viewMode = .wireframe
        h.store.forgeViewport.turntable = false
        h.store.chooseForgeCamera(.front)
        let before = h.store.forgeViewport

        h.store.selectForgeHistoryItem(asset)

        XCTAssertEqual(h.store.forgeViewport, before)
    }

    func testTheLabelsAreTheDocumentedNames() {
        XCTAssertEqual(ForgeViewMode.allCases.map(\.label), ["PBR", "Wireframe", "Clay", "Normals"])
        XCTAssertEqual(ForgeCameraPreset.allCases.map(\.label), ["Iso", "Front", "Top"])
    }

    // MARK: - forge_viewport_set

    private func harnessShowing(_ asset: ForgeAsset?) throws -> ToolHarness {
        let h = try ToolHarness()
        h.store.currentForgeAsset = asset
        return h
    }

    private var slabAsset: ForgeAsset {
        ForgeAsset(id: "slab", prompt: "a slab", title: "Slab", summary: "3D", providerLabel: "t", kind: .scene3d, scene3d: slab)
    }

    func testTheToolSetsTheViewModeTheCameraAndTheTurntable() async throws {
        let h = try harnessShowing(slabAsset)
        defer { h.cleanUp() }

        let res = await h.call(.forgeViewportSet, ["view_mode": "wireframe", "camera": "top", "turntable": false])

        XCTAssertFalse(res.isError, res.body.jsonString)
        XCTAssertEqual(h.store.forgeViewport.viewMode, .wireframe)
        XCTAssertEqual(h.store.forgeViewport.camera, .top)
        XCTAssertEqual(h.store.forgeViewport.cameraChoices, 1)
        XCTAssertFalse(h.store.forgeViewport.turntable)
        XCTAssertEqual(res.body["view_mode"], "wireframe")
        XCTAssertEqual(res.body["camera"], "top")
        XCTAssertEqual(res.body["turntable"], false)
    }

    func testTheToolChangesOnlyWhatItIsGivenAndReportsTheRest() async throws {
        let h = try harnessShowing(slabAsset)
        defer { h.cleanUp() }

        let res = await h.call(.forgeViewportSet, ["view_mode": "Clay"])

        XCTAssertFalse(res.isError, res.body.jsonString)
        XCTAssertEqual(h.store.forgeViewport.viewMode, .clay)
        XCTAssertNil(h.store.forgeViewport.camera)
        XCTAssertEqual(h.store.forgeViewport.cameraChoices, 0)
        XCTAssertTrue(h.store.forgeViewport.turntable)
        XCTAssertEqual(res.body["camera"], ToolValue.null, "no preset: the asset's own camera")
        XCTAssertEqual(res.body["turntable"], true)
    }

    func testTheToolRefusesANameItDoesNotKnowAndChangesNothing() async throws {
        let h = try harnessShowing(slabAsset)
        defer { h.cleanUp() }

        let res = await h.call(.forgeViewportSet, ["view_mode": "clay", "camera": "behind"])

        XCTAssertTrue(res.isError)
        XCTAssertEqual(h.store.forgeViewport, ForgeViewportState())
    }

    func testTheToolNeedsA3DAssetOnTheScreen() async throws {
        let drawing = ForgeAsset(
            id: "glyph", prompt: "a glyph", title: "Glyph", summary: "2D", providerLabel: "t", kind: .visual2d,
            svgOrHtml: "<svg xmlns=\"http://www.w3.org/2000/svg\"/>"
        )
        for asset in [drawing, nil] {
            let h = try harnessShowing(asset)
            defer { h.cleanUp() }

            let res = await h.call(.forgeViewportSet, ["view_mode": "clay"])

            XCTAssertTrue(res.isError)
            XCTAssertEqual(h.store.forgeViewport.viewMode, .pbr)
        }
    }

    func testTheToolNeedsTheRunningApp() async throws {
        let h = try harnessShowing(slabAsset)
        defer { h.cleanUp() }

        let res = await h.call(.forgeViewportSet, ["view_mode": "clay"], live: false)

        XCTAssertTrue(res.isError, "a viewport exists only in the running app")
        XCTAssertEqual(h.store.forgeViewport.viewMode, .pbr)
    }
}
