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

/// The four controls in the store and in `forge_tuning_set`: what the viewport shows, what is saved, what a file holds.
@MainActor
final class ForgeTuningStoreTests: XCTestCase {
    /// A lamp that every control can act on.
    private let lampScene = ForgeSceneSpec(parts: [
        ForgeScenePart(name: "base", shape: .box, width: 2.0, height: 0.4, length: 1.0, position: [0, -1, 0], chamfer: 0.05),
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
    private let glyph = ForgeAsset(
        id: "glyph", prompt: "a glyph", title: "Glyph", summary: "2D", providerLabel: "t", kind: .visual2d,
        svgOrHtml: "<svg xmlns=\"http://www.w3.org/2000/svg\"/>"
    )

    /// History is [lamp, ball, glyph], newest first; the lamp is on show.
    private func harness() throws -> ToolHarness {
        let h = try ToolHarness(assetGenerator: SlabForge())
        for asset in [glyph, ball, lamp] { try h.store.persistence.saveForgeAsset(asset) }
        h.store.loadPersistedState()
        return h
    }

    private func reopened(_ h: ToolHarness) -> StudioStore {
        let store = StudioStore.isolated(persistence: DiskPersistenceStore(rootURL: h.root))
        store.loadPersistedState()
        return store
    }

    // MARK: - The store

    func testAnAssetStartsWithEveryControlNeutral() throws {
        let h = try harness()
        defer { h.cleanUp() }

        XCTAssertEqual(h.store.currentForgeAsset?.id, "lamp")
        XCTAssertEqual(h.store.forgeTuning, .neutral)
        XCTAssertEqual(h.store.shownForgeScene, lampScene)
    }

    func testTuningChangesTheSceneTheViewportShowsAndKeepsTheGeneratedScene() throws {
        let h = try harness()
        defer { h.cleanUp() }

        h.store.tuneForgeScene(.profileHeight, to: 1.5)
        h.store.tuneForgeScene(.explodeLayers, to: 1)

        var expected = ForgeSceneTuning.neutral
        expected[.profileHeight] = 1.5
        expected[.explodeLayers] = 1
        XCTAssertEqual(h.store.forgeTuning, expected)
        XCTAssertEqual(h.store.shownForgeScene, expected.applied(to: lampScene))
        XCTAssertEqual(h.store.shownForgeScene?.heightScale, 1.5)
        XCTAssertEqual(h.store.currentForgeAsset?.scene3d, lampScene, "the generated parts stay, so that Reset can return to them")
        XCTAssertEqual(h.store.forgeHistory.first?.tuning, expected, "the history holds the same asset as the stage")
    }

    func testADragIsWrittenOnceAtItsEndAndIsThereAfterARestart() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        h.store.forgeTuningRest = .zero

        h.store.beginForgeTuningSlide()
        h.store.tuneForgeScene(.chamfer, to: 0.5)
        h.store.tuneForgeScene(.chamfer, to: 1)
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertNil(reopened(h).currentForgeAsset?.tuning, "a drag writes nothing until it ends")
        h.store.saveForgeTuning()

        let later = reopened(h)
        XCTAssertEqual(later.currentForgeAsset?.id, "lamp")
        XCTAssertEqual(later.forgeTuning[.chamfer], 1)
        XCTAssertEqual(later.shownForgeScene, h.store.shownForgeScene)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<300 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
    }

    /// The arrow keys and VoiceOver change a slider without a drag, so no end of a drag saves the value.
    func testAChangeMadeWithoutADragIsWrittenOnceItRests() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        h.store.forgeTuningRest = .milliseconds(20)

        h.store.tuneForgeScene(.chamfer, to: 0.5)
        h.store.tuneForgeScene(.chamfer, to: 1)
        XCTAssertNil(reopened(h).currentForgeAsset?.tuning, "the value is not written while it still moves")

        try await waitUntil { reopened(h).currentForgeAsset?.tuning != nil }
        XCTAssertEqual(reopened(h).forgeTuning[.chamfer], 1)
    }

    func testAChangeThatRestsIsWrittenToItsOwnAssetAfterAnotherIsChosen() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        h.store.forgeTuningRest = .milliseconds(20)
        let older = try XCTUnwrap(h.store.forgeHistory.first { $0.id == "ball" })

        h.store.tuneForgeScene(.profileHeight, to: 2)
        h.store.selectForgeHistoryItem(older)

        try await waitUntil { reopened(h).forgeHistory.first { $0.id == "lamp" }?.tuning != nil }
        let later = reopened(h)
        XCTAssertEqual(later.forgeHistory.first { $0.id == "lamp" }?.tuning?[.profileHeight], 2)
        XCTAssertNil(later.forgeHistory.first { $0.id == "ball" }?.tuning)
    }

    func testADragOfAnotherAssetDoesNotLoseAChangeThatStillWaits() throws {
        let h = try harness()
        defer { h.cleanUp() }
        h.store.forgeTuningRest = .seconds(60)
        let older = try XCTUnwrap(h.store.forgeHistory.first { $0.id == "ball" })

        h.store.tuneForgeScene(.profileHeight, to: 2)
        h.store.selectForgeHistoryItem(older)
        h.store.beginForgeTuningSlide()

        XCTAssertEqual(reopened(h).forgeHistory.first { $0.id == "lamp" }?.tuning?[.profileHeight], 2)
    }

    func testAChangeWithoutADragAfterADragIsWrittenToo() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        h.store.forgeTuningRest = .milliseconds(20)
        h.store.beginForgeTuningSlide()
        h.store.tuneForgeScene(.chamfer, to: 1)
        h.store.saveForgeTuning()

        h.store.tuneForgeScene(.chamfer, to: -1)

        try await waitUntil { reopened(h).forgeTuning[.chamfer] == -1 }
        XCTAssertEqual(reopened(h).forgeTuning[.chamfer], -1, "the end of a drag ends the hold on saving")
    }

    func testSavingTheTuningOfAnOlderAssetKeepsItsPlaceInTheHistory() throws {
        let h = try harness()
        defer { h.cleanUp() }
        let older = try XCTUnwrap(h.store.forgeHistory.first { $0.id == "ball" })
        h.store.selectForgeHistoryItem(older)

        h.store.tuneForgeScene(.profileHeight, to: 2)
        h.store.saveForgeTuning()

        XCTAssertEqual(h.store.forgeHistory.map(\.id), ["lamp", "ball", "glyph"])
        XCTAssertEqual(reopened(h).forgeHistory.map(\.id), ["lamp", "ball", "glyph"])
        XCTAssertEqual(reopened(h).forgeHistory.first { $0.id == "ball" }?.tuning?[.profileHeight], 2)
    }

    func testResetReturnsToTheGeneratedSceneAndSavesThat() throws {
        let h = try harness()
        defer { h.cleanUp() }
        h.store.tuneForgeScene(.seamGlow, to: 1)
        h.store.saveForgeTuning()

        h.store.resetForgeTuning()

        XCTAssertEqual(h.store.forgeTuning, .neutral)
        XCTAssertNil(h.store.currentForgeAsset?.tuning, "an asset with every control neutral says nothing about tuning")
        XCTAssertEqual(h.store.shownForgeScene, lampScene)
        XCTAssertNil(reopened(h).currentForgeAsset?.tuning)
    }

    func testMovingAControlBackToNeutralLeavesNoTuningOnTheAsset() throws {
        let h = try harness()
        defer { h.cleanUp() }

        h.store.tuneForgeScene(.profileHeight, to: 1.5)
        h.store.tuneForgeScene(.profileHeight, to: 1)

        XCTAssertNil(h.store.currentForgeAsset?.tuning)
    }

    func testEachAssetKeepsItsOwnTuning() throws {
        let h = try harness()
        defer { h.cleanUp() }
        h.store.tuneForgeScene(.profileHeight, to: 2)
        let older = try XCTUnwrap(h.store.forgeHistory.first { $0.id == "ball" })

        h.store.selectForgeHistoryItem(older)
        XCTAssertEqual(h.store.forgeTuning, .neutral)

        let tunedLamp = try XCTUnwrap(h.store.forgeHistory.first { $0.id == "lamp" })
        h.store.selectForgeHistoryItem(tunedLamp)
        XCTAssertEqual(h.store.forgeTuning[.profileHeight], 2)
    }

    func testANewAssetStartsNeutral() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        h.store.tuneForgeScene(.profileHeight, to: 2)

        _ = await h.store.performForgeAssetGeneration(prompt: "a slab", recordUndoSnapshot: false).value

        XCTAssertEqual(h.store.currentForgeAsset?.title, "New Slab")
        XCTAssertEqual(h.store.forgeTuning, .neutral)
    }

    func testTuningDoesNothingWithoutA3DAssetOnShow() throws {
        let h = try harness()
        defer { h.cleanUp() }
        let drawing = try XCTUnwrap(h.store.forgeHistory.first { $0.id == "glyph" })
        h.store.selectForgeHistoryItem(drawing)

        h.store.tuneForgeScene(.profileHeight, to: 2)
        h.store.saveForgeTuning()

        XCTAssertNil(h.store.currentForgeAsset?.tuning)
        XCTAssertEqual(reopened(h).forgeHistory.first { $0.id == "glyph" }, glyph)
    }

    // MARK: - A file of a tuned asset holds what the viewport shows

    private func tunedHarness() throws -> (ToolHarness, ForgeSceneSpec) {
        let h = try harness()
        h.store.tuneForgeScene(.profileHeight, to: 1.5)
        h.store.tuneForgeScene(.chamfer, to: 1)
        h.store.saveForgeTuning()
        let shown = try XCTUnwrap(h.store.shownForgeScene)
        XCTAssertNotEqual(shown, lampScene, "these tests need a scene that the tuning changed")
        return (h, shown)
    }

    func testAnExportedFileHoldsTheSceneAsShown() async throws {
        let (h, shown) = try tunedHarness()
        defer { h.cleanUp() }

        let res = await h.call(.forgeAssetExport, ["format": "json"])

        XCTAssertFalse(res.isError, res.body.jsonString)
        let path = try XCTUnwrap(res.body["paths"]?.arrayValue?.first?.textValue)
        let written = try JSONDecoder().decode(ForgeAsset.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        XCTAssertEqual(written.scene3d, shown)
        XCTAssertNil(written.tuning, "the tuning is worked in; a reader must not apply it again")
    }

    func testAPromotedAssetHoldsTheSceneAsShown() throws {
        let (h, shown) = try tunedHarness()
        defer { h.cleanUp() }
        let system = try XCTUnwrap(h.store.activeDesignSystem)

        let promoted = try h.store.promoteForgeAsset(try XCTUnwrap(h.store.currentForgeAsset), toDesignSystem: system, variant: nil).get()

        let json = try XCTUnwrap(promoted.files.first { $0.pathExtension == "json" })
        let written = try JSONDecoder().decode(ForgeAsset.self, from: Data(contentsOf: json))
        XCTAssertEqual(written.scene3d, shown)
        XCTAssertNil(written.tuning)
    }

    func testTheAssetInTheHistoryKeepsItsGeneratedSceneAfterAnExport() async throws {
        let (h, _) = try tunedHarness()
        defer { h.cleanUp() }

        _ = await h.call(.forgeAssetExport, ["format": "json"])

        XCTAssertEqual(h.store.currentForgeAsset?.scene3d, lampScene)
        XCTAssertEqual(reopened(h).currentForgeAsset?.scene3d, lampScene)
        XCTAssertEqual(reopened(h).forgeTuning[.chamfer], 1)
    }

    // MARK: - forge_tuning_set

    func testTheToolSetsTheControlsItIsGivenSavesThemAndReportsAll() async throws {
        let h = try harness()
        defer { h.cleanUp() }

        let res = await h.call(.forgeTuningSet, ["profile_height": 1.5, "explode_layers": 0.25])

        XCTAssertFalse(res.isError, res.body.jsonString)
        XCTAssertEqual(h.store.forgeTuning[.profileHeight], 1.5)
        XCTAssertEqual(h.store.forgeTuning[.explodeLayers], 0.25)
        XCTAssertEqual(h.store.forgeTuning[.chamfer], 0)
        XCTAssertEqual(res.body["asset"], "lamp")
        XCTAssertEqual(res.body["tuning"]?["profile_height"], 1.5)
        XCTAssertEqual(res.body["tuning"]?["chamfer"], 0)
        XCTAssertEqual(res.body["tuning"]?["seam_glow"], 0)
        XCTAssertEqual(res.body["tuning"]?["explode_layers"], 0.25)
        XCTAssertEqual(reopened(h).forgeTuning[.profileHeight], 1.5, "the tool saves what it sets")
    }

    func testTheToolWithNoInputReportsTheTuningAndWhatCannotBeTuned() async throws {
        let h = try harness()
        defer { h.cleanUp() }

        let res = await h.call(.forgeTuningSet, ["asset": "ball"])

        XCTAssertFalse(res.isError, res.body.jsonString)
        XCTAssertEqual(res.body["asset"], "ball")
        XCTAssertEqual(res.body["tuning"]?["profile_height"], 1)
        XCTAssertEqual(res.body["not_tunable"]?["chamfer"], "No box part to round")
        XCTAssertEqual(res.body["not_tunable"]?["seam_glow"], "No part has a glow colour")
        XCTAssertEqual(res.body["not_tunable"]?["explode_layers"], "Needs parts in two places")
        XCTAssertNil(res.body["not_tunable"]?["profile_height"])
    }

    func testTheToolTunesAnAssetThatIsNotOnShowAndLeavesTheStageAlone() async throws {
        let h = try harness()
        defer { h.cleanUp() }

        let res = await h.call(.forgeTuningSet, ["asset": "ball", "profile_height": 2])

        XCTAssertFalse(res.isError, res.body.jsonString)
        XCTAssertEqual(h.store.currentForgeAsset?.id, "lamp")
        XCTAssertEqual(h.store.forgeTuning, .neutral)
        XCTAssertEqual(h.store.forgeHistory.first { $0.id == "ball" }?.tuning?[.profileHeight], 2)
        XCTAssertEqual(h.store.forgeHistory.map(\.id), ["lamp", "ball", "glyph"])
    }

    func testTheToolRefusesAValueOutsideTheRangeAndChangesNothing() async throws {
        let h = try harness()
        defer { h.cleanUp() }

        let res = await h.call(.forgeTuningSet, ["explode_layers": 0.5, "profile_height": 9])

        XCTAssertTrue(res.isError)
        XCTAssertEqual(h.store.forgeTuning, .neutral)
    }

    func testTheToolRefusesAControlThatHasNothingToActOnAndSaysWhy() async throws {
        let h = try harness()
        defer { h.cleanUp() }

        let res = await h.call(.forgeTuningSet, ["asset": "ball", "profile_height": 2, "seam_glow": 1])

        XCTAssertTrue(res.isError)
        XCTAssertTrue(res.body.jsonString.contains("No part has a glow colour"), res.body.jsonString)
        XCTAssertNil(h.store.forgeHistory.first { $0.id == "ball" }?.tuning, "one refused control changes none")
    }

    func testTheToolRefusesAnAssetThatIsNotA3DScene() async throws {
        let h = try harness()
        defer { h.cleanUp() }

        let res = await h.call(.forgeTuningSet, ["asset": "glyph", "profile_height": 2])

        XCTAssertTrue(res.isError)
        XCTAssertNil(h.store.forgeHistory.first { $0.id == "glyph" }?.tuning)
    }

    func testResetThroughTheToolReturnsToTheGeneratedScene() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        _ = await h.call(.forgeTuningSet, ["profile_height": 1.5, "chamfer": 1])

        let res = await h.call(.forgeTuningSet, ["reset": true, "seam_glow": 0.5])

        XCTAssertFalse(res.isError, res.body.jsonString)
        XCTAssertEqual(h.store.forgeTuning[.profileHeight], 1)
        XCTAssertEqual(h.store.forgeTuning[.chamfer], 0)
        XCTAssertEqual(h.store.forgeTuning[.seamGlow], 0.5, "reset comes first, then the values given with it")
        XCTAssertEqual(reopened(h).forgeTuning[.seamGlow], 0.5)
    }
}
