import SceneKit
import XCTest
@testable import FerroDesignerKit

/// Answers every prompt with a small asset and records the prompts. No model runs.
/// A prompt that says "3D" gets a turning 3D slab, every other prompt a 2D drawing.
private final class RecordingForge: AssetGenerating, @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [String] = []

    var prompts: [String] { lock.withLock { asked } }

    func generate(
        prompt: String, modelID: String, providerLabel: String, palette: ThemePalette, currentAsset: ForgeAsset?
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        lock.withLock { asked.append(prompt) }
        if prompt.contains("3D") {
            return .success(ForgeAsset(
                prompt: prompt, title: "Red Slab", summary: "A slab", providerLabel: providerLabel, kind: .scene3d,
                scene3d: ForgeSceneSpec(autoRotate: true, parts: [
                    ForgeScenePart(name: "slab", shape: .box, width: 2.0, height: 0.5, length: 1.0, colorHex: "#d01010")
                ])
            ))
        }
        return .success(ForgeAsset(
            prompt: prompt, title: "Red Cube", summary: "A cube", providerLabel: providerLabel, kind: .visual2d,
            svgOrHtml: "<svg xmlns=\"http://www.w3.org/2000/svg\"><rect width=\"8\" height=\"8\"/></svg>"
        ))
    }
}

/// Asset Forge: describe an object, get an asset, look at it, promote it to the design system.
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

    // MARK: - A narrow stage

    /// The size of each named control, rounded to whole points.
    private func sizes(of labels: [String], file: StaticString = #filePath, line: UInt = #line) throws -> [String] {
        try labels.map { label in
            let frame = try screen.frame(of: label, file: file, line: line)
            return "\(label): \(Int(frame.width.rounded())) x \(Int(frame.height.rounded()))"
        }
    }

    func testTheButtonsOverAndUnderTheViewerStayWholeInANarrowStage() async throws {
        try await generate("a 3D slab")
        await screen.expect("History (1)")
        _ = await screen.wait { !self.h.store.assetForgeRefinements.isEmpty }
        let suggestions = h.store.assetForgeRefinements.prefix(3).map(\.label)
        XCTAssertFalse(suggestions.isEmpty, "the test needs the suggestions under the viewer")
        let buttons = ["History (1)", "Refine…", "Promote to System", "Export to Repo…", "Export"] + suggestions
            + Self.viewportControls
        _ = await screen.wait { Set(self.screen.controls()).isSuperset(of: buttons) }
        let wide = try sizes(of: buttons)

        // The narrowest stage there is: a small window with the Assistant docked at its side.
        studio.close()
        h.store.workspaceLayout.assistantDockEdge = .right
        studio = HostedStudio(store: h.store, width: 820, height: 760)
        _ = await screen.wait { Set(self.screen.controls()).isSuperset(of: buttons) }
        let narrow = try sizes(of: buttons)

        XCTAssertEqual(narrow, wide, "a control is squeezed or wraps: each must keep the size it has in a wide window")
        XCTAssertEqual(
            screen.controls().filter(buttons.contains).sorted(), buttons.sorted(),
            "each control is on the screen once, also when the strip folds"
        )
        let frames = try buttons.map { try screen.frame(of: $0) }
        // The viewport is as wide as the stage, so its sides are the stage's sides.
        let viewport = try XCTUnwrap(studio.nativeView(SCNView.self))
        let stage = viewport.convert(viewport.bounds, to: nil)
        for (label, frame) in zip(buttons, frames) {
            XCTAssertGreaterThanOrEqual(frame.minX, stage.minX, "\(label) starts left of the stage")
            XCTAssertLessThanOrEqual(frame.maxX, stage.maxX, "\(label) runs past the stage, under the Assistant")
        }
        for (a, first) in frames.enumerated() {
            for (b, second) in frames.enumerated() where a < b {
                XCTAssertFalse(first.intersects(second), "\(buttons[a]) and \(buttons[b]) overlap")
            }
        }
    }

    // MARK: - The 3D viewport

    private static let viewportControls = ["PBR", "Wireframe", "Clay", "Normals", "Iso", "Front", "Top", "Turntable"]

    private typealias Viewport = (asset: SCNNode, camera: SCNNode)

    /// What the viewport draws now: the node that holds the parts, and the camera it looks through.
    private var viewportNow: Viewport? {
        guard let view = studio.nativeView(SCNView.self), let camera = view.pointOfView,
              let asset = view.scene?.rootNode.childNode(withName: "forge.asset", recursively: false) else { return nil }
        return (asset, camera)
    }

    private func viewport() throws -> Viewport {
        try XCTUnwrap(viewportNow, "the 3D viewport is not on the screen")
    }

    private var slabFill: SCNFillMode? {
        viewportNow?.asset.childNode(withName: "slab", recursively: false)?.geometry?.firstMaterial?.fillMode
    }

    private var isTurning: Bool { viewportNow?.asset.action(forKey: ForgeSceneRig.turntableKey) != nil }

    func testA3DAssetShowsTheViewportControlsAndA2DAssetDoesNot() async throws {
        try await generate("a red cube")
        await screen.expect("History (1)")
        XCTAssertEqual(screen.controls().filter(Self.viewportControls.contains), [])

        try await generate("a 3D slab")
        await screen.expect("History (2)")

        _ = await screen.wait { Set(self.screen.controls()).isSuperset(of: Self.viewportControls) }
        XCTAssertEqual(Set(screen.controls()).intersection(Self.viewportControls), Set(Self.viewportControls))
        XCTAssertTrue(try screen.isOn("PBR"))
    }

    func testAViewModeChoiceShadesTheViewportAgain() async throws {
        try await generate("a 3D slab")
        await screen.expect("Wireframe")
        _ = await screen.wait { self.slabFill == .fill }
        XCTAssertEqual(slabFill, .fill)

        try screen.press("Wireframe")

        _ = await screen.wait { self.slabFill == .lines }
        XCTAssertEqual(slabFill, .lines, "the viewport still draws filled faces")
        XCTAssertEqual(h.store.forgeViewport.viewMode, .wireframe)
        XCTAssertTrue(try screen.isOn("Wireframe"))

        try screen.press("Clay")

        _ = await screen.wait { self.slabFill == .fill }
        XCTAssertEqual(slabFill, .fill)
        XCTAssertEqual(h.store.forgeViewport.viewMode, .clay)
    }

    func testACameraButtonMovesTheViewportsCamera() async throws {
        try await generate("a 3D slab")
        await screen.expect("Front")
        _ = await screen.wait { self.viewportNow?.camera.position.x ?? 0 > 1 }
        XCTAssertGreaterThan(try viewport().camera.position.x, 1, "a new asset is seen from its own camera, off to the right")

        try screen.press("Front")

        _ = await screen.wait { abs(self.viewportNow?.camera.position.x ?? 9) < 0.01 }
        var camera = try viewport().camera.position
        XCTAssertEqual(Double(camera.x), 0, accuracy: 0.01)
        XCTAssertEqual(Double(camera.y), 0, accuracy: 0.01)
        XCTAssertGreaterThan(camera.z, 1)

        try screen.press("Top")

        _ = await screen.wait { abs(self.viewportNow?.camera.position.z ?? 9) < 0.01 }
        camera = try viewport().camera.position
        XCTAssertEqual(Double(camera.z), 0, accuracy: 0.01)
        XCTAssertGreaterThan(camera.y, 1)

        try screen.press("Iso")

        _ = await screen.wait { self.viewportNow?.camera.position.x ?? 0 > 1 }
        XCTAssertGreaterThan(try viewport().camera.position.x, 1)
        XCTAssertEqual(h.store.forgeViewport.camera, .iso)
    }

    func testTheTurntableSwitchStopsAndStartsTheTurn() async throws {
        try await generate("a 3D slab")
        await screen.expect("Turntable")
        _ = await screen.wait { self.isTurning }
        XCTAssertTrue(isTurning, "the asset asks to turn")
        XCTAssertTrue(try screen.isOn("Turntable"))

        try screen.press("Turntable")

        _ = await screen.wait { !self.isTurning }
        XCTAssertFalse(isTurning)
        XCTAssertFalse(h.store.forgeViewport.turntable)

        try screen.press("Turntable")

        _ = await screen.wait { self.isTurning }
        XCTAssertTrue(isTurning)
    }
}
