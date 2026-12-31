import XCTest
@testable import FerroDesignerKit

/// Returns a new 2D asset per call and records which asset it was asked to refine.
private final class RecordingGenerator: AssetGenerating, @unchecked Sendable {
    private let lock = NSLock()
    private var bases: [String?] = []
    let failure: ForgeGenerationError?
    let waitsForCancel: Bool

    init(failure: ForgeGenerationError? = nil, waitsForCancel: Bool = false) {
        self.failure = failure
        self.waitsForCancel = waitsForCancel
    }

    var baseTitles: [String?] { lock.withLock { bases } }

    func generate(
        prompt: String, modelID: String, providerLabel: String, palette: ThemePalette, currentAsset: ForgeAsset?
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        lock.withLock { bases.append(currentAsset?.title) }
        if waitsForCancel {
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            return .failure(.cancelled)
        }
        if let failure { return .failure(failure) }
        return .success(ForgeAsset(
            prompt: prompt, title: "Refined", summary: "s", providerLabel: providerLabel, kind: .visual2d,
            svgOrHtml: "<svg xmlns=\"http://www.w3.org/2000/svg\"/>"
        ))
    }
}

@MainActor
final class AssetForgeToolsTests: XCTestCase {
    private let glyph = ForgeAsset(
        id: "glyph", prompt: "a glyph", title: "Star Glyph", summary: "2D", providerLabel: "t", kind: .visual2d,
        svgOrHtml: "<svg xmlns=\"http://www.w3.org/2000/svg\"><script>x()</script><path d=\"M0 0\"/></svg>"
    )
    private let teapot = ForgeAsset(
        id: "teapot", prompt: "a teapot", title: "Teapot", summary: "3D", providerLabel: "t", kind: .scene3d,
        scene3d: ForgeSceneSpec(parts: [])
    )

    /// History is [teapot, glyph]; teapot is current.
    private func harness(_ generator: RecordingGenerator = RecordingGenerator()) throws -> ToolHarness {
        let h = try ToolHarness(assetGenerator: generator)
        try h.store.persistence.saveForgeAsset(glyph)
        try h.store.persistence.saveForgeAsset(teapot)
        h.store.loadPersistedState()
        return h
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(condition(), "timed out")
    }

    func testListGetAndSelect() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        let list = await h.call(.forgeAssetList)
        XCTAssertEqual(list.body["assets"]?.arrayValue?.compactMap { $0["id"]?.textValue }, ["teapot", "glyph"])
        XCTAssertEqual(list.body["current_asset"], "teapot")
        let filtered = await h.call(.forgeAssetList, ["kind": "visual2d"])
        XCTAssertEqual(filtered.body["total"], 1)

        let got = await h.call(.forgeAssetGet, ["asset": "GLYPH"])
        XCTAssertEqual(got.body["asset"]?["prompt"], "a glyph")
        XCTAssertNotNil(got.body["asset"]?["svgOrHtml"])
        let missing = await h.call(.forgeAssetGet, ["asset": "nope"])
        XCTAssertTrue(missing.isError)

        let selected = await h.call(.forgeAssetSelect, ["asset": "glyph"])
        XCTAssertFalse(selected.isError)
        XCTAssertEqual(h.store.currentForgeAsset?.id, "glyph")
        let headless = await h.call(.forgeAssetSelect, ["asset": "teapot"], live: false)
        XCTAssertTrue(headless.isError)
        XCTAssertEqual(h.store.currentForgeAsset?.id, "glyph")
    }

    func testRefineWaitsAndReturnsTheSavedAsset() async throws {
        let generator = RecordingGenerator()
        let h = try harness(generator)
        defer { h.cleanUp() }
        let res = await h.call(.forgeAssetRefine, ["asset": "glyph", "prompt": "thicker"], live: false)
        XCTAssertFalse(res.isError, res.body.jsonString)
        XCTAssertEqual(generator.baseTitles, ["Star Glyph"])
        let id = try XCTUnwrap(res.body["asset"]?["id"]?.textValue)
        XCTAssertEqual(res.body["refined_from"], "glyph")
        XCTAssertEqual(h.store.persistence.loadForgeHistory().map(\.id), [id, "teapot", "glyph"])
        XCTAssertEqual(h.store.currentForgeAsset?.id, id, "the ID must stay valid after a reload")
        XCTAssertFalse(h.store.isForging)
    }

    func testRefineReportsFailureAndKeepsTheCurrentAsset() async throws {
        let h = try harness(RecordingGenerator(failure: .timeout))
        defer { h.cleanUp() }
        let res = await h.call(.forgeAssetRefine, ["asset": "glyph", "prompt": "thicker"])
        XCTAssertTrue(res.isError)
        XCTAssertEqual(res.body["error"]?.textValue, ForgeGenerationError.timeout.errorDescription)
        XCTAssertEqual(h.store.currentForgeAsset?.id, "teapot")
        XCTAssertEqual(h.store.forgeHistory.count, 2)
    }

    func testRefineNeedsThePolicyGateForExternalCallers() async throws {
        let generator = RecordingGenerator()
        let h = try harness(generator)
        defer { h.cleanUp() }
        let denied = await h.call(.forgeAssetRefine, ["prompt": "thicker"], origin: .mcp)
        XCTAssertEqual(denied.body["policy_denied"], true)
        XCTAssertEqual(generator.baseTitles.count, 0)
    }

    func testStatusAndCancelStopOnlyTheGeneration() async throws {
        let h = try harness(RecordingGenerator(waitsForCancel: true))
        defer { h.cleanUp() }
        let idle = await h.call(.forgeCancel)
        XCTAssertTrue(idle.isError, "nothing was running")

        h.store.isAssisting = true
        async let refining = h.call(.forgeAssetRefine, ["prompt": "thicker"])
        try await waitUntil { h.store.isForging }
        let status = await h.call(.forgeStatus)
        XCTAssertEqual(status.body["is_generating"], true)
        XCTAssertEqual(status.body["prompt"], "thicker")
        let second = await h.call(.forgeAssetRefine, ["prompt": "other"])
        XCTAssertTrue(second.isError, "a second call must not cancel the first")
        XCTAssertTrue(h.store.isForging)

        let cancelled = await h.call(.forgeCancel)
        XCTAssertFalse(cancelled.isError)
        let refined = await refining
        XCTAssertTrue(refined.isError)
        XCTAssertFalse(h.store.isForging)
        XCTAssertTrue(h.store.isAssisting, "the assistant run must continue")
        XCTAssertEqual(h.store.forgeHistory.count, 2)
    }

    func testRefinementsGiveAReadyPrompt() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        let res = await h.call(.forgeRefinementsList, ["asset": "glyph"])
        let items = try XCTUnwrap(res.body["refinements"]?.arrayValue)
        XCTAssertFalse(items.isEmpty)
        let regenerate = try XCTUnwrap(items.first { $0["tool"] == "forge_asset_refine" })
        XCTAssertTrue(try XCTUnwrap(regenerate["prompt"]?.textValue).hasPrefix("a glyph — "))
        XCTAssertTrue(items.contains { $0["tool"] == "forge_asset_attach" })
    }

    func testAttachAddsTheAssetToTheNamedSystem() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        _ = try h.store.persistence.saveDesignSystem(.blank(id: "other", name: "Other"))
        h.store.loadPersistedState()
        let res = await h.call(.forgeAssetAttach, ["asset": "glyph", "system": "other", "variant": "dark"])
        XCTAssertFalse(res.isError, res.body.jsonString)
        XCTAssertEqual(res.body["entry"]?["id"], "star-glyph-dark")
        let path = try XCTUnwrap(res.body["paths"]?.arrayValue?.first?.textValue)
        XCTAssertFalse(try String(contentsOfFile: path, encoding: .utf8).contains("script"))
        let saved = h.store.persistence.loadDesignSystems()
        XCTAssertEqual(saved.first { $0.id == "other" }?.assets.map(\.id), ["star-glyph-dark"])
        XCTAssertFalse(saved.first { $0.id == "ferro-core" }?.assets.contains { $0.id == "star-glyph-dark" } ?? true)
        XCTAssertEqual(h.store.currentForgeAsset?.id, "teapot")

        let unknown = await h.call(.forgeAssetAttach, ["asset": "glyph", "system": "nope"])
        XCTAssertTrue(unknown.isError)
    }

    func testExportStaysInAllowedFoldersAndNeedsOverwrite() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        let first = await h.call(.forgeAssetExport, ["asset": "glyph"])
        XCTAssertFalse(first.isError, first.body.jsonString)
        let path = try XCTUnwrap(first.body["paths"]?.arrayValue?.first?.textValue)
        XCTAssertTrue(path.hasSuffix("exports/star-glyph.svg"))
        XCTAssertFalse(try String(contentsOfFile: path, encoding: .utf8).contains("script"))

        try Data("mine".utf8).write(to: URL(fileURLWithPath: path))
        let again = await h.call(.forgeAssetExport, ["asset": "glyph"])
        XCTAssertTrue(again.isError)
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), "mine")
        let replaced = await h.call(.forgeAssetExport, ["asset": "glyph", "overwrite": true])
        XCTAssertFalse(replaced.isError)

        let json = await h.call(.forgeAssetExport, ["asset": "glyph", "format": "json"])
        let jsonPath = try XCTUnwrap(json.body["paths"]?.arrayValue?.first?.textValue)
        XCTAssertEqual(try JSONDecoder().decode(ForgeAsset.self, from: Data(contentsOf: URL(fileURLWithPath: jsonPath))).id, "glyph")

        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("forge-\(UUID().uuidString).svg")
        let exports = URL(fileURLWithPath: path).deletingLastPathComponent().path
        for bad in [outside.path, exports + "/../settings.json", "relative.svg", exports + "/x.png"] {
            let res = await h.call(.forgeAssetExport, ["asset": "glyph", "path": .string(bad), "overwrite": true])
            XCTAssertTrue(res.isError, bad)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: outside.path))
        let noSVG = await h.call(.forgeAssetExport, ["asset": "teapot", "format": "svg"])
        XCTAssertTrue(noSVG.isError)
    }

    func testExportIntoALinkedRepo() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        let checkout = h.root.appendingPathComponent("checkout", isDirectory: true)
        try FileManager.default.createDirectory(at: checkout.appendingPathComponent("public/assets"), withIntermediateDirectories: true)
        h.store.projects[0].repos = [
            LinkedRepo(fullName: "o/web", platformTarget: "Web", syncPath: "", localPath: checkout.path),
            LinkedRepo(fullName: "o/remote", platformTarget: "Web", syncPath: "")
        ]
        let res = await h.call(.forgeAssetExportRepo, ["asset": "glyph", "repo": "o/web"])
        XCTAssertFalse(res.isError, res.body.jsonString)
        let path = try XCTUnwrap(res.body["paths"]?.arrayValue?.first?.textValue)
        XCTAssertTrue(path.hasSuffix("checkout/public/assets/star-glyph.svg"))

        try Data("mine".utf8).write(to: URL(fileURLWithPath: path))
        let again = await h.call(.forgeAssetExportRepo, ["asset": "glyph", "repo": "o/web"])
        XCTAssertTrue(again.isError)
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), "mine")
        let replaced = await h.call(.forgeAssetExportRepo, ["asset": "glyph", "repo": "o/web", "overwrite": true])
        XCTAssertFalse(replaced.isError)
        let remote = await h.call(.forgeAssetExportRepo, ["asset": "glyph", "repo": "o/remote"])
        XCTAssertTrue(remote.isError)
    }
}
