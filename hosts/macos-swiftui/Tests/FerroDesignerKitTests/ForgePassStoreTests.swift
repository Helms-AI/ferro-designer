import XCTest
@testable import FerroDesignerKit

/// Answers every prompt with the same one-box asset. No model runs.
private final class SlabForge: AssetGenerating, @unchecked Sendable {
    func generate(
        prompt: String, modelID: String, providerLabel: String, palette: ThemePalette, currentAsset: ForgeAsset?
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        .success(ForgeAsset(
            prompt: prompt, title: "New Slab", summary: "A slab", providerLabel: providerLabel, kind: .scene3d,
            scene3d: ForgeSceneSpec(parts: [ForgeScenePart(name: "slab", shape: .box)])
        ))
    }
}

/// The pass on show: what the viewport draws at each pass, and when the viewport returns to the last pass.
@MainActor
final class ForgePassStoreTests: XCTestCase {
    private let lampScene = ForgeSceneSpec(parts: [
        ForgeScenePart(
            name: "base", shape: .box, width: 2.0, height: 0.4, length: 1.0, position: [0, -1, 0], rotationDeg: [0, 30, 0],
            colorHex: "#d01010", chamfer: 0.05
        ),
        ForgeScenePart(
            name: "ring", shape: .torus, radius: 0.4, position: [0, 1, 0], emissiveHex: "#ff8800", emissiveIntensity: 0.5
        )
    ])
    private var lamp: ForgeAsset {
        ForgeAsset(id: "lamp", prompt: "a lamp", title: "Lamp", summary: "3D", providerLabel: "t", kind: .scene3d, scene3d: lampScene)
    }
    private let ball = ForgeAsset(
        id: "ball", prompt: "a ball", title: "Ball", summary: "3D", providerLabel: "t", kind: .scene3d,
        scene3d: ForgeSceneSpec(parts: [ForgeScenePart(name: "ball", shape: .sphere)])
    )

    /// History is [lamp, ball], newest first; the lamp is on show.
    private func harness() throws -> ToolHarness {
        let h = try ToolHarness(assetGenerator: SlabForge())
        for asset in [ball, lamp] { try h.store.persistence.saveForgeAsset(asset) }
        h.store.loadPersistedState()
        return h
    }

    // MARK: - The store

    func testAnAssetIsShownAtItsLastPass() throws {
        let h = try harness()
        defer { h.cleanUp() }

        XCTAssertEqual(h.store.forgeViewport.pass, .binding)
        XCTAssertEqual(h.store.shownForgeScene, lampScene)
    }

    func testChoosingAPassShowsTheAssetAsItStoodAtThatPass() throws {
        let h = try harness()
        defer { h.cleanUp() }

        h.store.forgeViewport.pass = .scaffold
        XCTAssertEqual(h.store.shownForgeScene, lampScene.at(.scaffold))
        XCTAssertEqual(h.store.shownForgeScene?.parts.first?.rotationDeg, [0, 0, 0])

        h.store.forgeViewport.pass = .geometry
        XCTAssertEqual(h.store.shownForgeScene, lampScene.at(.geometry))
        XCTAssertEqual(h.store.shownForgeScene?.parts.first?.rotationDeg, [0, 30, 0])

        h.store.forgeViewport.pass = .materials
        XCTAssertEqual(h.store.shownForgeScene, lampScene)
        XCTAssertEqual(h.store.currentForgeAsset?.scene3d, lampScene, "a pass is a way to look at the asset: it changes none")
    }

    func testThePassesBeforeTheLastShowTheAssetAsGenerated() throws {
        let h = try harness()
        defer { h.cleanUp() }
        h.store.tuneForgeScene(.profileHeight, to: 1.5)
        h.store.saveForgeTuning()

        h.store.forgeViewport.pass = .materials
        XCTAssertEqual(h.store.shownForgeScene, lampScene)

        h.store.forgeViewport.pass = .binding
        XCTAssertEqual(h.store.shownForgeScene?.heightScale, 1.5)
    }

    func testAnotherAssetIsShownAtItsLastPass() throws {
        let h = try harness()
        defer { h.cleanUp() }
        h.store.forgeViewport.pass = .scaffold
        let older = try XCTUnwrap(h.store.forgeHistory.first { $0.id == "ball" })

        h.store.selectForgeHistoryItem(older)

        XCTAssertEqual(h.store.forgeViewport.pass, .binding)
        XCTAssertEqual(h.store.shownForgeScene, ball.scene3d)
    }

    func testANewAssetIsShownAtItsLastPass() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        h.store.forgeViewport.pass = .geometry

        _ = await h.store.performForgeAssetGeneration(prompt: "a slab", recordUndoSnapshot: false).value

        XCTAssertEqual(h.store.currentForgeAsset?.title, "New Slab")
        XCTAssertEqual(h.store.forgeViewport.pass, .binding)
    }

    func testAChangeOfTheAssetOnShowKeepsThePass() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        h.store.forgeViewport.pass = .geometry

        let res = await h.call(.forgeTuningSet, ["profile_height": 1.5])

        XCTAssertFalse(res.isError, res.body.jsonString)
        XCTAssertEqual(h.store.forgeTuning[.profileHeight], 1.5)
        XCTAssertEqual(h.store.forgeViewport.pass, .geometry)
    }

    func testAnExportedFileHoldsTheWholeAssetWhateverPassIsOnShow() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        h.store.forgeViewport.pass = .scaffold

        let res = await h.call(.forgeAssetExport, ["format": "json"])

        XCTAssertFalse(res.isError, res.body.jsonString)
        let path = try XCTUnwrap(res.body["paths"]?.arrayValue?.first?.textValue)
        let written = try JSONDecoder().decode(ForgeAsset.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        XCTAssertEqual(written.scene3d, lampScene)
    }

    // MARK: - forge_viewport_set

    func testTheToolReportsThePassOnShow() async throws {
        let h = try harness()
        defer { h.cleanUp() }

        let res = await h.call(.forgeViewportSet, [:])

        XCTAssertFalse(res.isError, res.body.jsonString)
        XCTAssertEqual(res.body["pass"], "binding")
    }

    func testTheToolChoosesAPass() async throws {
        let h = try harness()
        defer { h.cleanUp() }

        let res = await h.call(.forgeViewportSet, ["pass": "scaffold"])

        XCTAssertFalse(res.isError, res.body.jsonString)
        XCTAssertEqual(h.store.forgeViewport.pass, .scaffold)
        XCTAssertEqual(res.body["pass"], "scaffold")
        XCTAssertEqual(h.store.forgeViewport.viewMode, .pbr, "the tool changes only what it is given")
    }

    func testTheToolRefusesAPassItDoesNotKnowAndChangesNothing() async throws {
        let h = try harness()
        defer { h.cleanUp() }

        let res = await h.call(.forgeViewportSet, ["view_mode": "clay", "pass": "v9"])

        XCTAssertTrue(res.isError)
        XCTAssertEqual(h.store.forgeViewport, ForgeViewportState())
    }
}
