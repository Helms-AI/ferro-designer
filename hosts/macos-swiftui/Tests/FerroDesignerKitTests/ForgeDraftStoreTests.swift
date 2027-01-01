import XCTest
@testable import FerroDesignerKit

/// A generator whose answer comes in one piece: it reports no draft. No model runs.
private struct OnePieceForge: AssetGenerating {
    func generate(
        prompt: String, modelID: String, providerLabel: String, palette: ThemePalette, currentAsset: ForgeAsset?
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        .success(ForgeAsset(
            id: "crate", prompt: prompt, title: "Crate", summary: "3D", providerLabel: providerLabel, kind: .scene3d,
            scene3d: ForgeSceneSpec(parts: [ForgeScenePart(name: "crate", shape: .box)])
        ))
    }
}

/// The draft in the store: what the viewport shows while the answer for a 3D asset arrives.
@MainActor
final class ForgeDraftStoreTests: XCTestCase {
    private let upToScaffold = #"{"kind":"scene3d","title":"Desk Lamp","summary":"A lamp.","cameraPosition":[3,2,5],"autoRotate":true,"scaffold":["#
    private let base = #"{"name":"base","shape":"cylinder","height":0.2,"radius":0.8,"position":[0,0.1,0]}"#
    private let shade = #",{"name":"shade","shape":"cone","height":0.6,"radius":0.5,"position":[0.4,2.3,0]}]"#
    private let geometry = #","geometry":[{"name":"base","rotationDeg":[0,0,0],"chamfer":0},{"name":"shade","rotationDeg":[0,0,-30],"chamfer":0}]"#
    private let materials = ##","materials":[{"name":"base","colorHex":"#20242c","metalness":0.9,"roughness":0.3,"opacity":1},{"name":"shade","colorHex":"#f2a33a","metalness":0.1,"roughness":0.6,"opacity":0.9}]}"##

    private let slab = ForgeAsset(
        id: "slab", prompt: "a slab", title: "Slab", summary: "3D", providerLabel: "t", kind: .scene3d,
        scene3d: ForgeSceneSpec(parts: [ForgeScenePart(name: "slab", shape: .box)])
    )

    private var lampScene: ForgeSceneSpec {
        ForgeSceneSpec(cameraPosition: [3, 2, 5], autoRotate: true, parts: [
            ForgeScenePart(
                name: "base", shape: .cylinder, height: 0.2, radius: 0.8, position: [0, 0.1, 0], rotationDeg: [0, 0, 0],
                colorHex: "#20242c", metalness: 0.9, roughness: 0.3, chamfer: 0, opacity: 1
            ),
            ForgeScenePart(
                name: "shade", shape: .cone, height: 0.6, radius: 0.5, position: [0.4, 2.3, 0], rotationDeg: [0, 0, -30],
                colorHex: "#f2a33a", metalness: 0.1, roughness: 0.6, chamfer: 0, opacity: 0.9
            )
        ])
    }

    /// A store that generates with `forge`. With `onStage`, that asset is on show.
    private func harness(_ forge: FedForge, onStage: ForgeAsset? = nil) throws -> ToolHarness {
        let h = try ToolHarness(assetGenerator: forge)
        if let onStage {
            try h.store.persistence.saveForgeAsset(onStage)
            h.store.loadPersistedState()
        }
        return h
    }

    /// Waits until `isTrue`, for the hops from the generator to the store.
    private func eventually(
        _ what: String, file: StaticString = #filePath, line: UInt = #line, _ isTrue: () -> Bool
    ) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while !isTrue() {
            guard ContinuousClock.now < deadline else {
                return XCTFail("\(what) did not happen", file: file, line: line)
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: What the viewport shows

    func testTheViewportShowsEachPartAsSoonAsItArrives() async throws {
        let forge = FedForge()
        let h = try harness(forge)
        defer { h.cleanUp() }

        h.store.generateForgeAsset(prompt: "a desk lamp")
        forge.send(upToScaffold + base)
        await eventually("the first part") { h.store.forgeDraft?.parts.count == 1 }

        XCTAssertTrue(h.store.isForging)
        XCTAssertNil(h.store.currentForgeAsset, "the asset is not there before the answer ends")
        XCTAssertEqual(h.store.shownForgeScene?.parts.map(\.name), ["base"])
        XCTAssertEqual(h.store.shownForgeScene?.parts.first?.colorHex, ForgePass.blankColorHex)

        forge.send(shade)
        await eventually("the second part") { h.store.forgeDraft?.parts.count == 2 }
        XCTAssertEqual(h.store.shownForgeScene?.parts.map(\.name), ["base", "shade"])
        forge.end()
        _ = await h.store.forgeTask?.value
    }

    func testThePassOnShowFollowsTheStageThatArrivesAndEndsAtTheLastPass() async throws {
        let forge = FedForge()
        let h = try harness(forge)
        defer { h.cleanUp() }

        h.store.generateForgeAsset(prompt: "a desk lamp")
        forge.send(upToScaffold + base + shade)
        await eventually("the scaffold") { h.store.forgeDraft?.parts.count == 2 }
        XCTAssertEqual(h.store.forgePassOnShow, .scaffold)

        forge.send(geometry)
        await eventually("the geometry") { h.store.forgeDraft?.parts.last?.reached == .geometry }
        XCTAssertEqual(h.store.forgePassOnShow, .geometry)
        XCTAssertEqual(h.store.shownForgeScene?.parts.last?.rotationDeg, [0, 0, -30])
        XCTAssertEqual(h.store.shownForgeScene?.parts.last?.colorHex, ForgePass.blankColorHex)

        forge.send(String(materials.dropLast(2)))
        await eventually("the materials") { h.store.forgeDraft?.parts.last?.reached == .materials }
        XCTAssertEqual(h.store.forgePassOnShow, .materials)
        XCTAssertEqual(h.store.shownForgeScene?.parts.last?.colorHex, "#f2a33a")

        forge.send("]}")
        forge.end()
        let asset = try await XCTUnwrap(h.store.forgeTask).value.get()

        XCTAssertEqual(asset.scene3d, lampScene)
        XCTAssertNil(h.store.forgeDraft, "once the asset is there, the draft is gone")
        XCTAssertEqual(h.store.forgePassOnShow, .binding)
        XCTAssertEqual(h.store.currentForgeAsset?.scene3d, lampScene)
        XCTAssertEqual(h.store.shownForgeScene, lampScene)
        XCTAssertFalse(h.store.isForging)
    }

    func testBeforeTheFirstPartTheAssetOnTheStageStays() async throws {
        let forge = FedForge()
        let h = try harness(forge, onStage: slab)
        defer { h.cleanUp() }
        h.store.forgeViewport.pass = .geometry

        h.store.generateForgeAsset(prompt: "a desk lamp")
        forge.send(upToScaffold)
        await eventually("the first stage") { h.store.forgeDraft?.stage == .scaffold }

        XCTAssertEqual(h.store.shownForgeScene, slab.scene3d?.at(.geometry))
        XCTAssertEqual(h.store.forgePassOnShow, .geometry, "the strip still tells of the asset on the stage")
        XCTAssertFalse(h.store.isShowingForgeDraft)

        forge.send(base)
        await eventually("the first part") { h.store.isShowingForgeDraft }
        XCTAssertEqual(h.store.shownForgeScene?.parts.map(\.name), ["base"])
        XCTAssertEqual(h.store.forgePassOnShow, .scaffold)
        forge.end()
        _ = await h.store.forgeTask?.value
    }

    func testTheDraftIsShownFromTheCameraAndWithTheTurnTheModelGave() async throws {
        let forge = FedForge()
        let h = try harness(forge, onStage: slab)
        defer { h.cleanUp() }
        h.store.chooseForgeCamera(.front)
        h.store.forgeViewport.turntable = false
        h.store.forgeViewport.viewMode = .clay

        h.store.generateForgeAsset(prompt: "a desk lamp")
        forge.send(upToScaffold)
        await eventually("the first stage") { h.store.forgeDraft?.stage == .scaffold }
        XCTAssertEqual(h.store.forgeViewport.camera, .front, "the asset on the stage keeps its camera until a part is there")

        forge.send(base)
        await eventually("the first part") { h.store.isShowingForgeDraft }

        XCTAssertNil(h.store.forgeViewport.camera)
        XCTAssertTrue(h.store.forgeViewport.turntable)
        XCTAssertEqual(h.store.forgeViewport.viewMode, .clay, "the view mode stays as the person set it")
        XCTAssertEqual(h.store.shownForgeScene?.cameraPosition, [3, 2, 5])
        forge.end()
        _ = await h.store.forgeTask?.value
    }

    func testACameraChosenWhileTheDraftGrowsStays() async throws {
        let forge = FedForge()
        let h = try harness(forge)
        defer { h.cleanUp() }

        h.store.generateForgeAsset(prompt: "a desk lamp")
        forge.send(upToScaffold + base)
        await eventually("the first part") { h.store.isShowingForgeDraft }
        h.store.chooseForgeCamera(.top)
        forge.send(shade)
        await eventually("the second part") { h.store.forgeDraft?.parts.count == 2 }

        XCTAssertEqual(h.store.forgeViewport.camera, .top)

        h.store.forgeViewport.turntable = false
        forge.send(geometry + materials)
        forge.end()
        _ = await h.store.forgeTask?.value

        XCTAssertNotNil(h.store.currentForgeAsset)
        XCTAssertEqual(h.store.forgeViewport.camera, .top, "the asset that follows its draft keeps the camera the person chose")
        XCTAssertFalse(h.store.forgeViewport.turntable, "and the turn the person stopped stays stopped")
    }

    // MARK: The key of what stands on the stage

    func testTheStageKeyStaysFromTheDraftToTheAssetThatFollowsIt() async throws {
        let forge = FedForge()
        let h = try harness(forge, onStage: slab)
        defer { h.cleanUp() }
        XCTAssertEqual(h.store.forgeStageKey, .asset("slab"))

        h.store.generateForgeAsset(prompt: "a desk lamp")
        forge.send(upToScaffold)
        await eventually("the first stage") { h.store.forgeDraft?.stage == .scaffold }
        XCTAssertEqual(h.store.forgeStageKey, .asset("slab"), "until a part is there, the stage holds the asset it had")

        forge.send(base)
        await eventually("the first part") { h.store.isShowingForgeDraft }
        let drafted = h.store.forgeStageKey
        XCTAssertEqual(drafted, .generation(h.store.forgeGeneration))

        forge.send(shade)
        await eventually("the second part") { h.store.forgeDraft?.parts.count == 2 }
        XCTAssertEqual(h.store.forgeStageKey, drafted, "a draft that grows is still the same thing on the stage")

        forge.send(geometry + materials)
        forge.end()
        _ = await h.store.forgeTask?.value

        XCTAssertNotEqual(h.store.currentForgeAsset?.id, "slab")
        XCTAssertEqual(h.store.forgeStageKey, drafted, "the asset takes the place of its draft: the viewport must not place its camera anew")
    }

    func testAnAssetThatComesInOnePieceIsKeyedByItself() async throws {
        let h = try ToolHarness(assetGenerator: OnePieceForge())
        defer { h.cleanUp() }
        XCTAssertEqual(h.store.forgeStageKey, .nothing)

        h.store.generateForgeAsset(prompt: "a crate")
        _ = await h.store.forgeTask?.value

        XCTAssertEqual(h.store.forgeStageKey, .asset("crate"))
    }

    func testAnotherAssetFromTheHistoryHasAKeyOfItsOwn() async throws {
        let forge = FedForge()
        let h = try harness(forge, onStage: slab)
        defer { h.cleanUp() }
        h.store.generateForgeAsset(prompt: "a desk lamp")
        forge.send(upToScaffold + base)
        await eventually("the first part") { h.store.isShowingForgeDraft }
        forge.send(shade + geometry + materials)
        forge.end()
        let lamp = try await XCTUnwrap(h.store.forgeTask).value.get()

        h.store.selectForgeHistoryItem(slab)
        XCTAssertEqual(h.store.forgeStageKey, .asset("slab"))

        h.store.selectForgeHistoryItem(lamp)
        XCTAssertEqual(h.store.forgeStageKey, .asset(lamp.id), "picked from the history, the lamp is an asset like any other")
    }

    func testAfterACancelledDraftTheStageHoldsTheAssetItHad() async throws {
        let forge = FedForge()
        let h = try harness(forge, onStage: slab)
        defer { h.cleanUp() }

        h.store.generateForgeAsset(prompt: "a desk lamp")
        forge.send(upToScaffold + base)
        await eventually("the first part") { h.store.isShowingForgeDraft }
        h.store.cancelForge()

        XCTAssertEqual(h.store.forgeStageKey, .asset("slab"))
        forge.end()
    }

    // MARK: A generation that does not end with an asset

    func testCancellingDropsTheDraftAndShowsTheAssetThatWasThere() async throws {
        let forge = FedForge()
        let h = try harness(forge, onStage: slab)
        defer { h.cleanUp() }

        h.store.generateForgeAsset(prompt: "a desk lamp")
        forge.send(upToScaffold + base)
        await eventually("the first part") { h.store.isShowingForgeDraft }
        h.store.cancelForge()

        XCTAssertNil(h.store.forgeDraft)
        XCTAssertEqual(h.store.shownForgeScene, slab.scene3d)
        XCTAssertEqual(h.store.forgePassOnShow, .binding)
        forge.end()
    }

    func testAnAnswerThatIsNoAssetDropsTheDraftAndSaysWhy() async throws {
        let forge = FedForge()
        let h = try harness(forge, onStage: slab)
        defer { h.cleanUp() }

        h.store.generateForgeAsset(prompt: "a desk lamp")
        forge.send(upToScaffold + base)
        await eventually("the first part") { h.store.isShowingForgeDraft }
        forge.end()
        _ = await h.store.forgeTask?.value

        XCTAssertNil(h.store.forgeDraft)
        XCTAssertEqual(h.store.shownForgeScene, slab.scene3d)
        XCTAssertEqual(h.store.currentForgeAsset?.id, "slab")
        XCTAssertNotNil(h.store.forgeError)
    }

    func testADraftOfAGenerationThatIsOverIsLeftOut() async throws {
        let forge = FedForge()
        let h = try harness(forge, onStage: slab)
        defer { h.cleanUp() }
        var late = ForgeAnswerReader()
        late.read(upToScaffold + base)

        h.store.generateForgeAsset(prompt: "a desk lamp")
        let generation = h.store.forgeGeneration
        h.store.cancelForge()
        h.store.takeForgeDraft(late.draft, number: 1, ofGeneration: generation)

        XCTAssertNil(h.store.forgeDraft)
        XCTAssertEqual(h.store.shownForgeScene, slab.scene3d)
        forge.end()
    }

    func testADraftThatArrivesAfterALaterOneIsLeftOut() async throws {
        let forge = FedForge()
        let h = try harness(forge)
        defer { h.cleanUp() }
        var earlier = ForgeAnswerReader()
        earlier.read(upToScaffold + base)
        var later = earlier
        later.read(shade)

        h.store.generateForgeAsset(prompt: "a desk lamp")
        h.store.takeForgeDraft(later.draft, number: 2, ofGeneration: h.store.forgeGeneration)
        h.store.takeForgeDraft(earlier.draft, number: 1, ofGeneration: h.store.forgeGeneration)

        XCTAssertEqual(h.store.forgeDraft?.parts.count, 2)
        forge.end()
        _ = await h.store.forgeTask?.value
    }

    // MARK: The line that says how far the generation is

    func testTheProgressLineNamesTheModelThenTheStage() async throws {
        let forge = FedForge()
        let h = try harness(forge)
        defer { h.cleanUp() }

        XCTAssertNil(h.store.forgeProgressLine, "no line when nothing is generated")
        h.store.performForgeAssetGeneration(prompt: "a desk lamp", recordUndoSnapshot: false, modelID: "Claude Sonnet")
        XCTAssertEqual(h.store.forgeProgressLine, "Generating with Claude Sonnet…")

        forge.send(upToScaffold + base)
        await eventually("the first part") { h.store.forgeDraft?.parts.count == 1 }
        XCTAssertEqual(h.store.forgeProgressLine, "Claude Sonnet · v1 Spatial Scaffold · 1 part")

        forge.send(shade + geometry)
        await eventually("the geometry") { h.store.forgeDraft?.parts.last?.reached == .geometry }
        XCTAssertEqual(h.store.forgeProgressLine, "Claude Sonnet · v2 Live Geometry · 2 of 2 parts")

        forge.send(materials)
        forge.end()
        _ = await h.store.forgeTask?.value
        XCTAssertNil(h.store.forgeProgressLine)
    }

    // MARK: The status tool

    func testTheStatusToolReportsTheStageAndThePartsWhileTheAnswerArrives() async throws {
        let forge = FedForge()
        let h = try harness(forge)
        defer { h.cleanUp() }

        h.store.generateForgeAsset(prompt: "a desk lamp")
        forge.send(upToScaffold + base + shade + geometry)
        await eventually("the geometry") { h.store.forgeDraft?.parts.last?.reached == .geometry }
        let during = await h.call(.forgeStatus, [:])

        XCTAssertFalse(during.isError, during.body.jsonString)
        XCTAssertEqual(during.body["is_generating"], true)
        XCTAssertEqual(during.body["stage"], "geometry")
        XCTAssertEqual(during.body["parts"], 2)

        forge.send(materials)
        forge.end()
        _ = await h.store.forgeTask?.value
        let after = await h.call(.forgeStatus, [:])

        XCTAssertEqual(after.body["is_generating"], false)
        XCTAssertEqual(after.body["stage"], .null)
        XCTAssertEqual(after.body["parts"], .null)
    }
}
