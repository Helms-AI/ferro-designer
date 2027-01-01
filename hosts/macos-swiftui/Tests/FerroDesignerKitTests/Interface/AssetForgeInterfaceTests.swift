import XCTest
@testable import FerroDesignerKit

/// Answers every prompt with a small 2D asset and records the prompts. No model runs.
private final class RecordingForge: AssetGenerating, @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [String] = []

    var prompts: [String] { lock.withLock { asked } }

    func generate(
        prompt: String, modelID: String, providerLabel: String, palette: ThemePalette, currentAsset: ForgeAsset?
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        lock.withLock { asked.append(prompt) }
        return .success(ForgeAsset(
            prompt: prompt, title: "Red Cube", summary: "A cube", providerLabel: providerLabel, kind: .visual2d,
            svgOrHtml: "<svg xmlns=\"http://www.w3.org/2000/svg\"><rect width=\"8\" height=\"8\"/></svg>"
        ))
    }
}

/// Asset Forge: describe an object, get an asset, promote it to the design system.
@MainActor
final class AssetForgeInterfaceTests: XCTestCase {
    private var forge = RecordingForge()
    private var h: ToolHarness!
    private var studio: HostedStudio!
    private var screen: ScreenSurface { studio.screen }

    override func setUp() async throws {
        forge = RecordingForge()
        h = try ToolHarness(assetGenerator: forge)
        h.store.navigate(to: .assetForge)
        studio = HostedStudio(store: h.store)
    }

    override func tearDown() async throws {
        studio.close()
        h.cleanUp()
        studio = nil
        h = nil
    }

    private func generate(_ prompt: String) async throws {
        try screen.type(prompt, into: "Prompt input")
        try screen.press("Send")
        _ = await screen.wait { !self.h.store.forgeHistory.isEmpty }
    }

    func testAPromptGeneratesAnAssetAndShowsItsActions() async throws {
        await screen.expect("Ready to generate")
        XCTAssertFalse(screen.controls().contains("Promote to System"))

        try await generate("a red cube")

        XCTAssertEqual(forge.prompts, ["a red cube"])
        XCTAssertEqual(h.store.forgeHistory.map(\.title), ["Red Cube"])
        await screen.expect("History (1)")
        await screen.expectGone("Ready to generate")
        XCTAssertTrue(screen.controls().contains("Promote to System"))
        XCTAssertEqual(h.store.aiInput, "", "the prompt field empties once the prompt is sent")
    }

    func testPromoteToSystemAddsTheAssetToTheDesignSystem() async throws {
        try await generate("a red cube")
        await screen.expect("History (1)")
        let before = h.store.activeDesignSystem?.assets.count ?? 0

        try screen.press("Promote to System")

        await screen.expect("Promoted to")
        XCTAssertEqual(h.store.activeDesignSystem?.assets.count, before + 1)
    }
}
