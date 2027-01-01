import XCTest
@testable import FerroDesignerKit

/// What a generation was asked to start from.
private struct AskedStart: Equatable {
    let assetID: String?
    let pass: ForgePass
}

/// Answers every request with the same one-box asset and keeps what each request started from. No model runs.
private final class StartLog: AssetGenerating, @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [AskedStart] = []

    var starts: [AskedStart] { lock.withLock { kept } }

    func generate(
        prompt: String, modelID: String, providerLabel: String, palette: ThemePalette, currentAsset: ForgeAsset?
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        .failure(.harnessFailed("the store must send the whole request"))
    }

    func generate(
        _ request: ForgeGenerationRequest, onDraft: @escaping @Sendable (ForgeDraft) -> Void
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        lock.withLock { kept.append(AskedStart(assetID: request.currentAsset?.id, pass: request.fromPass)) }
        return .success(ForgeAsset(
            prompt: request.prompt, title: "New Slab", summary: "A slab", providerLabel: request.providerLabel, kind: .scene3d,
            scene3d: ForgeSceneSpec(parts: [ForgeScenePart(name: "slab", shape: .box)])
        ))
    }
}

/// A follow-up starts from the asset on show at the pass on show.
@MainActor
final class ForgeRefinementStoreTests: XCTestCase {
    private let lamp = ForgeAsset(
        id: "lamp", prompt: "a lamp", title: "Lamp", summary: "3D", providerLabel: "t", kind: .scene3d,
        scene3d: ForgeSceneSpec(parts: [
            ForgeScenePart(name: "base", shape: .box, rotationDeg: [0, 30, 0], colorHex: "#d01010"),
            ForgeScenePart(name: "ring", shape: .torus, radius: 0.4, position: [0, 1, 0])
        ])
    )
    private let ball = ForgeAsset(
        id: "ball", prompt: "a ball", title: "Ball", summary: "3D", providerLabel: "t", kind: .scene3d,
        scene3d: ForgeSceneSpec(parts: [ForgeScenePart(name: "ball", shape: .sphere)])
    )

    /// History is [lamp, ball], newest first; the lamp is on show.
    private func harness(_ log: StartLog, assets: [ForgeAsset]? = nil) throws -> ToolHarness {
        let h = try ToolHarness(assetGenerator: log)
        for asset in assets ?? [ball, lamp] { try h.store.persistence.saveForgeAsset(asset) }
        h.store.loadPersistedState()
        return h
    }

    // MARK: - The store

    func testAFirstGenerationStartsFromNoAsset() async throws {
        let log = StartLog()
        let h = try harness(log, assets: [])
        defer { h.cleanUp() }

        _ = await h.store.performForgeAssetGeneration(prompt: "a slab", recordUndoSnapshot: false).value

        XCTAssertEqual(log.starts, [AskedStart(assetID: nil, pass: .binding)])
    }

    func testAFollowUpStartsFromTheWholeAssetWhenItsLastPassIsOnShow() async throws {
        let log = StartLog()
        let h = try harness(log)
        defer { h.cleanUp() }

        _ = await h.store.performForgeAssetGeneration(prompt: "make it taller", recordUndoSnapshot: false).value

        XCTAssertEqual(log.starts, [AskedStart(assetID: "lamp", pass: .binding)])
    }

    func testAFollowUpStartsFromThePassOnShow() async throws {
        for pass in [ForgePass.scaffold, .geometry, .materials] {
            let log = StartLog()
            let h = try harness(log)
            defer { h.cleanUp() }
            h.store.forgeViewport.pass = pass

            _ = await h.store.performForgeAssetGeneration(prompt: "make it taller", recordUndoSnapshot: false).value

            XCTAssertEqual(log.starts, [AskedStart(assetID: "lamp", pass: pass)])
        }
    }

    func testTheNewAssetIsShownAtItsLastPass() async throws {
        let log = StartLog()
        let h = try harness(log)
        defer { h.cleanUp() }
        h.store.forgeViewport.pass = .scaffold

        _ = await h.store.performForgeAssetGeneration(prompt: "make it taller", recordUndoSnapshot: false).value

        XCTAssertEqual(h.store.currentForgeAsset?.title, "New Slab")
        XCTAssertEqual(h.store.forgeViewport.pass, .binding)
        XCTAssertEqual(h.store.forgeHistory.first { $0.id == "lamp" }, lamp, "the asset the follow-up started from stays as it was")
    }

    // MARK: - What the screen says

    func testAtTheLastPassTheScreenSaysNothingOfWhereAFollowUpStarts() throws {
        let h = try harness(StartLog())
        defer { h.cleanUp() }

        XCTAssertNil(h.store.forgeFollowUpLine)
    }

    func testAtAnEarlierPassTheScreenSaysWhatAFollowUpKeeps() throws {
        let h = try harness(StartLog())
        defer { h.cleanUp() }

        h.store.forgeViewport.pass = .scaffold
        XCTAssertEqual(h.store.forgeFollowUpLine, "A follow-up keeps these shapes and builds the edges and surfaces anew.")

        h.store.forgeViewport.pass = .geometry
        XCTAssertEqual(h.store.forgeFollowUpLine, "A follow-up keeps these shapes and edges and builds the surfaces anew.")

        h.store.forgeViewport.pass = .materials
        XCTAssertEqual(h.store.forgeFollowUpLine, "A follow-up starts from the asset as generated, without the changes of the controls.")
    }

    func testWithNoAssetOnShowTheScreenSaysNothingOfAFollowUp() throws {
        let h = try harness(StartLog(), assets: [])
        defer { h.cleanUp() }
        h.store.forgeViewport.pass = .scaffold

        XCTAssertNil(h.store.forgeFollowUpLine)
    }

    // MARK: - forge_asset_refine

    func testTheToolRefinesTheAssetOnShowFromThePassOnShow() async throws {
        let log = StartLog()
        let h = try harness(log)
        defer { h.cleanUp() }
        h.store.forgeViewport.pass = .geometry

        let res = await h.call(.forgeAssetRefine, ["prompt": "make it taller"])

        XCTAssertFalse(res.isError, res.body.jsonString)
        XCTAssertEqual(log.starts, [AskedStart(assetID: "lamp", pass: .geometry)])
        XCTAssertEqual(res.body["refined_from"], "lamp")
        XCTAssertEqual(res.body["from_pass"], "geometry")
    }

    func testTheToolRefinesAnAssetThatIsNotOnShowFromItsWhole() async throws {
        let log = StartLog()
        let h = try harness(log)
        defer { h.cleanUp() }
        h.store.forgeViewport.pass = .scaffold

        let res = await h.call(.forgeAssetRefine, ["asset": "ball", "prompt": "make it larger"])

        XCTAssertFalse(res.isError, res.body.jsonString)
        XCTAssertEqual(log.starts, [AskedStart(assetID: "ball", pass: .binding)])
        XCTAssertEqual(res.body["from_pass"], "binding")
    }
}
