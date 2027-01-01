import Metal
import SceneKit
import XCTest
@testable import FerroDesignerKit

/// Answers every prompt with a small asset and records the prompts. No model runs.
/// A prompt that says "lamp" gets a 3D lamp of two parts, one of them glowing. Another prompt that
/// says "3D" gets a turning 3D slab, and every other prompt a 2D drawing.
private final class RecordingForge: AssetGenerating, @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [String] = []

    var prompts: [String] { lock.withLock { asked } }

    func generate(
        prompt: String, modelID: String, providerLabel: String, palette: ThemePalette, currentAsset: ForgeAsset?
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        lock.withLock { asked.append(prompt) }
        if prompt.contains("lamp") {
            return .success(ForgeAsset(
                prompt: prompt, title: "Lamp", summary: "A lamp", providerLabel: providerLabel, kind: .scene3d,
                scene3d: ForgeSceneSpec(autoRotate: false, parts: [
                    ForgeScenePart(
                        name: "base", shape: .box, width: 2.0, height: 0.4, length: 1.0, position: [0, -0.5, 0], chamfer: 0.05
                    ),
                    ForgeScenePart(
                        name: "ring", shape: .torus, radius: 0.4, position: [0, 0.5, 0],
                        emissiveHex: "#ff8800", emissiveIntensity: 0.5
                    )
                ])
            ))
        }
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
        // The lamp has something for each of the four controls, so all four sliders are on the screen.
        try await generate("a 3D lamp")
        await screen.expect("History (1)")
        _ = await screen.wait { !self.h.store.assetForgeRefinements.isEmpty }
        let suggestions = h.store.assetForgeRefinements.prefix(3).map(\.label)
        XCTAssertFalse(suggestions.isEmpty, "the test needs the suggestions under the viewer")
        let buttons = ["History (1)", "Refine…", "Promote to System", "Export to Repo…", "Export…"] + suggestions
            + Self.viewportControls + ["Reset"]
        let sliders = Self.tuningControls
        let all = buttons + sliders
        let isComplete = { Set(self.screen.controls()).isSuperset(of: buttons) && self.screen.sliders() == sliders }
        let rows = { (frames: [CGRect]) in Set(frames.map { Int($0.midY.rounded()) }).count }
        _ = await screen.wait(until: isComplete)
        let wide = try sizes(of: buttons)
        let wideSliders = try sliders.map { try screen.frame(of: $0) }
        XCTAssertEqual(rows(wideSliders), 1, "a wide stage shows the four controls in one row")

        // The narrowest stage there is: a small window with the Assistant docked at its side.
        studio.close()
        h.store.workspaceLayout.assistantDockEdge = .right
        studio = HostedStudio(store: h.store, width: 820, height: 760)
        _ = await screen.wait(until: isComplete)
        // The controls are there before the layout has settled, most of all on a busy Mac.
        _ = await screen.wait { (try? self.sizes(of: buttons)) == wide }
        let narrow = try sizes(of: buttons)

        XCTAssertEqual(narrow, wide, "a button is squeezed or wraps: each must keep the size it has in a wide window")
        XCTAssertEqual(
            screen.controls().filter(buttons.contains).sorted(), buttons.sorted(),
            "each control is on the screen once, also when the strip folds"
        )
        XCTAssertEqual(screen.sliders(), sliders, "VoiceOver meets the four controls in their order")
        let narrowSliders = try sliders.map { try screen.frame(of: $0) }
        XCTAssertEqual(rows(narrowSliders), 2, "the narrow stage shows the four controls two to a row, to leave the viewer its height")
        for (label, slider) in zip(sliders, narrowSliders) {
            XCTAssertGreaterThanOrEqual(slider.width, 120, "\(label) is too short to set a value with")
        }
        let frames = try all.map { try screen.frame(of: $0) }
        // The viewport is as wide as the stage, so its sides are the stage's sides.
        let viewport = try XCTUnwrap(studio.nativeView(SCNView.self))
        let stage = viewport.convert(viewport.bounds, to: nil)
        for (label, frame) in zip(all, frames) {
            XCTAssertGreaterThanOrEqual(frame.minX, stage.minX, "\(label) starts left of the stage")
            XCTAssertLessThanOrEqual(frame.maxX, stage.maxX, "\(label) runs past the stage, under the Assistant")
        }
        for (a, first) in frames.enumerated() {
            for (b, second) in frames.enumerated() where a < b {
                XCTAssertFalse(first.intersects(second), "\(all[a]) and \(all[b]) overlap")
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

    // MARK: - The four controls

    private static let tuningControls = ["Profile Height", "Chamfer", "Seam Glow", "Explode Layers"]

    private func part(_ name: String) -> SCNNode? { viewportNow?.asset.childNode(withName: name, recursively: false) }

    /// Generates the lamp and waits until its controls and its parts are on the screen.
    private func showTheLamp() async throws {
        try await generate("a 3D lamp")
        _ = await screen.wait { self.screen.sliders() == Self.tuningControls && self.part("base") != nil }
        XCTAssertEqual(screen.sliders(), Self.tuningControls)
    }

    private func reopenedStore() -> StudioStore {
        let store = StudioStore.isolated(persistence: DiskPersistenceStore(rootURL: h.root))
        store.loadPersistedState()
        return store
    }

    /// Moves the slider of one control on the screen.
    private func slide(_ control: ForgeTuningControl, to value: Double, file: StaticString = #filePath, line: UInt = #line) throws {
        try screen.slide(control.label, to: value, in: control.range, file: file, line: line)
    }

    func testA3DAssetShowsTheFourControlsAndA2DAssetDoesNot() async throws {
        try await generate("a red cube")
        await screen.expect("History (1)")
        XCTAssertEqual(screen.sliders(), [])
        XCTAssertFalse(screen.controls().contains("Reset"))

        try await generate("a 3D lamp")
        await screen.expect("History (2)")

        _ = await screen.wait { self.screen.sliders() == Self.tuningControls }
        XCTAssertEqual(screen.sliders(), Self.tuningControls)
        for control in Self.tuningControls {
            XCTAssertTrue(try screen.isEnabled(control), "\(control) has something to act on in the lamp")
        }
        XCTAssertFalse(try screen.isEnabled("Reset"), "nothing is changed yet")
        XCTAssertEqual(try Self.tuningControls.map { try screen.spokenValue(of: $0) }, ["100%", "0%", "0%", "0%"])
    }

    func testVoiceOverReadsEachControlOnce() async throws {
        try await showTheLamp()
        for control in Self.tuningControls {
            XCTAssertEqual(
                screen.words().filter { $0.contains(control) }, [control],
                "the slider says its name and its value: the name above it must not be read as a line of its own"
            )
        }
        XCTAssertFalse(screen.shows("100%"), "the value beside the name is read as a line of its own")

        // VoiceOver stops at a group before it reads what the group holds. A group with no name says nothing.
        let read = screen.elements()
        for control in Self.tuningControls {
            let place = try XCTUnwrap(read.firstIndex { $0.role == "AXSlider" && $0.label == control })
            let before = read[place - 1]
            XCTAssertFalse(before.role == "AXGroup" && before.words.isEmpty, "\(control) stands in a group with no name")
        }
    }

    func testProfileHeightStretchesTheAssetInTheViewport() async throws {
        try await showTheLamp()
        XCTAssertEqual(Double(try viewport().asset.scale.y), 1, accuracy: 0.001)

        try slide(.profileHeight, to: 1.5)

        _ = await screen.wait { abs(Double(self.viewportNow?.asset.scale.y ?? 0) - 1.5) < 0.001 }
        XCTAssertEqual(Double(try viewport().asset.scale.y), 1.5, accuracy: 0.001, "the viewport does not follow the slider")
        XCTAssertEqual(
            h.store.forgeTuning[.profileHeight], 1.5, accuracy: 0.001,
            "the slide did not reach the app (the slider: \(screen.drawing(of: "Profile Height")))"
        )
        _ = await screen.wait { (try? self.screen.spokenValue(of: "Profile Height")) == "150%" }
        XCTAssertEqual(try screen.spokenValue(of: "Profile Height"), "150%")
    }

    func testChamferRoundsTheBoxInTheViewport() async throws {
        try await showTheLamp()
        let generated = try XCTUnwrap(part("base")?.geometry as? SCNBox).chamferRadius
        XCTAssertEqual(Double(generated), 0.05, accuracy: 0.001)

        try slide(.chamfer, to: 1)

        _ = await screen.wait { ((self.part("base")?.geometry as? SCNBox)?.chamferRadius ?? 0) > 0.17 }
        let round = try XCTUnwrap(part("base")?.geometry as? SCNBox).chamferRadius
        XCTAssertEqual(Double(round), 0.4 * 0.45, accuracy: 0.001, "as round as the 0.4 high box allows")
        _ = await screen.wait { (try? self.screen.spokenValue(of: "Chamfer")) == "+100%" }
        XCTAssertEqual(try screen.spokenValue(of: "Chamfer"), "+100%")
    }

    func testSeamGlowBrightensTheGlowingPartInTheViewport() async throws {
        try await showTheLamp()
        XCTAssertEqual(Double(try XCTUnwrap(part("ring")?.geometry?.firstMaterial).emission.intensity), 0.5, accuracy: 0.001)

        try slide(.seamGlow, to: 1)

        _ = await screen.wait { (self.part("ring")?.geometry?.firstMaterial?.emission.intensity ?? 0) > 1.9 }
        XCTAssertEqual(Double(try XCTUnwrap(part("ring")?.geometry?.firstMaterial).emission.intensity), 2, accuracy: 0.001)
    }

    func testExplodeLayersMovesThePartsApartInTheViewport() async throws {
        try await showTheLamp()
        XCTAssertEqual(Double(try XCTUnwrap(part("base")).position.y), -0.5, accuracy: 0.001)

        try slide(.explodeLayers, to: 1)

        _ = await screen.wait { Double(self.part("base")?.position.y ?? 0) < -1.2 }
        XCTAssertEqual(Double(try XCTUnwrap(part("base")).position.y), -1.25, accuracy: 0.001)
        XCTAssertEqual(Double(try XCTUnwrap(part("ring")).position.y), 1.25, accuracy: 0.001)
    }

    func testAControlWithNothingToActOnGivesItsReasonInPlaceOfASlider() async throws {
        try await generate("a 3D slab")
        let usable = ["Profile Height", "Chamfer"]
        _ = await screen.wait { self.screen.sliders() == usable }

        XCTAssertEqual(screen.sliders(), usable, "the slab has no glow colour and is one part: no slider for those two")
        // VoiceOver reads such a control as one line: its name with its reason.
        XCTAssertEqual(screen.words().filter { $0.contains("Seam Glow") }, ["Seam Glow, No part has a glow colour"])
        XCTAssertEqual(screen.words().filter { $0.contains("Explode Layers") }, ["Explode Layers, Needs parts in two places"])
    }

    func testResetReturnsEveryControlAndTheViewport() async throws {
        try await showTheLamp()
        try slide(.profileHeight, to: 2)
        try slide(.explodeLayers, to: 1)
        _ = await screen.wait { (try? self.screen.isEnabled("Reset")) == true }
        XCTAssertTrue(try screen.isEnabled("Reset"))

        try screen.press("Reset")

        _ = await screen.wait { abs(Double(self.viewportNow?.asset.scale.y ?? 0) - 1) < 0.001 }
        XCTAssertEqual(Double(try viewport().asset.scale.y), 1, accuracy: 0.001)
        XCTAssertEqual(Double(try XCTUnwrap(part("base")).position.y), -0.5, accuracy: 0.001)
        XCTAssertEqual(h.store.forgeTuning, .neutral)
        XCTAssertFalse(try screen.isEnabled("Reset"))
        XCTAssertNil(reopenedStore().currentForgeAsset?.tuning, "the reset is saved")
    }

    func testAChangeOfAControlIsSaved() async throws {
        try await showTheLamp()

        try slide(.profileHeight, to: 1.5)

        _ = await screen.wait(timeout: .seconds(4)) { self.reopenedStore().currentForgeAsset?.tuning != nil }
        XCTAssertEqual(
            reopenedStore().forgeTuning[.profileHeight], 1.5, accuracy: 0.001,
            "the change is not in the asset's file (in the app: \(h.store.forgeTuning[.profileHeight]), "
                + "the slider: \(screen.drawing(of: "Profile Height")))"
        )
    }

    func testChoosingAnotherViewModeKeepsTheTuning() async throws {
        try await showTheLamp()
        try slide(.profileHeight, to: 1.5)
        _ = await screen.wait { abs(Double(self.viewportNow?.asset.scale.y ?? 0) - 1.5) < 0.001 }

        try screen.press("Clay")

        _ = await screen.wait { self.h.store.forgeViewport.viewMode == .clay }
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(Double(try viewport().asset.scale.y), 1.5, accuracy: 0.001)
    }

    // MARK: - The pass filmstrip

    private static let passes = ["v1 Spatial Scaffold", "v2 Live Geometry", "v3 PBR Maps", "v4 Parametric Binding"]
    private static let passReason = "The controls change the asset itself. Choose v4 to use them."
    /// The colour of a part that has no surface of its own yet, and of a part that names no colour.
    private static let blankSurface = [140, 145, 153]
    private static let usualSurface = [42, 49, 64]

    private var passesOnScreen: [String] { screen.controls().filter(Self.passes.contains) }

    /// The colour of a part's surface in the viewport, each part 0 to 255.
    private func surface(of name: String) -> [Int]? {
        guard let contents = part(name)?.geometry?.firstMaterial?.diffuse.contents else { return nil }
        let object = contents as AnyObject
        let colour = CFGetTypeID(object) == CGColor.typeID ? unsafeDowncast(object, to: CGColor.self) : (object as? NSColor)?.cgColor
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let parts = colour?.converted(to: srgb, intent: .defaultIntent, options: nil)?.components else { return nil }
        return parts.prefix(3).map { Int(($0 * 255).rounded()) }
    }

    private var baseChamfer: Double { Double((part("base")?.geometry as? SCNBox)?.chamferRadius ?? -1) }

    func testA3DAssetShowsTheFourPassesAndA2DAssetDoesNot() async throws {
        try await generate("a red cube")
        await screen.expect("History (1)")
        XCTAssertEqual(passesOnScreen, [])

        try await generate("a 3D lamp")
        await screen.expect("History (2)")

        _ = await screen.wait { self.passesOnScreen == Self.passes }
        XCTAssertEqual(passesOnScreen, Self.passes, "the four passes, in their order")
        XCTAssertEqual(try Self.passes.map { try screen.isSelected($0) }, [false, false, false, true], "a new asset is shown whole")
    }

    func testChoosingAPassShowsTheAssetAsItStoodAtThatPass() async throws {
        try await showTheLamp()
        XCTAssertEqual(surface(of: "base"), Self.usualSurface)

        try screen.press("v1 Spatial Scaffold")

        _ = await screen.wait { self.surface(of: "base") == Self.blankSurface }
        XCTAssertEqual(h.store.forgeViewport.pass, .scaffold)
        XCTAssertEqual(surface(of: "base"), Self.blankSurface, "the scaffold has no surface of its own")
        XCTAssertEqual(baseChamfer, 0, accuracy: 0.001, "the scaffold has no rounded edge")
        XCTAssertEqual(try Self.passes.map { try screen.isSelected($0) }, [true, false, false, false])

        try screen.press("v2 Live Geometry")

        _ = await screen.wait { self.baseChamfer > 0.04 }
        XCTAssertEqual(baseChamfer, 0.05, accuracy: 0.001, "the geometry pass rounds the edges")
        XCTAssertEqual(surface(of: "base"), Self.blankSurface)

        try screen.press("v3 PBR Maps")

        _ = await screen.wait { self.surface(of: "base") == Self.usualSurface }
        XCTAssertEqual(surface(of: "base"), Self.usualSurface)
        XCTAssertEqual(try Self.passes.map { try screen.isSelected($0) }, [false, false, true, false])
    }

    func testBeforeTheLastPassTheControlsGiveWayToAReason() async throws {
        try await showTheLamp()
        let barBefore = try screen.frame(of: "Iso")
        XCTAssertFalse(screen.shows(Self.passReason))

        try screen.press("v2 Live Geometry")

        _ = await screen.wait { self.screen.sliders().isEmpty }
        XCTAssertEqual(screen.sliders(), [], "the controls act on the asset itself, which v4 shows")
        XCTAssertFalse(screen.controls().contains("Reset"))
        XCTAssertEqual(screen.words().filter { $0.contains("Choose v4") }, [Self.passReason])
        XCTAssertEqual(try screen.frame(of: "Iso"), barBefore, "the bars under the viewer must not jump when a pass is chosen")

        try screen.press("v4 Parametric Binding")

        _ = await screen.wait { self.screen.sliders() == Self.tuningControls }
        XCTAssertEqual(screen.sliders(), Self.tuningControls)
        XCTAssertFalse(screen.shows(Self.passReason))
    }

    private static let followUpLines = [
        "A follow-up keeps these shapes and builds the edges and surfaces anew.",
        "A follow-up keeps these shapes and edges and builds the surfaces anew.",
        "A follow-up starts from the asset as generated, without the changes of the controls."
    ]

    private var followUpLinesOnScreen: [String] { screen.words().filter { $0.hasPrefix("A follow-up") } }

    func testAtAnEarlierPassTheBarSaysWhatAFollowUpKeeps() async throws {
        try await showTheLamp()
        let barBefore = try screen.frame(of: "Iso")
        XCTAssertEqual(followUpLinesOnScreen, [], "at the last pass a follow-up starts from the whole asset")

        for (pass, line) in zip(Self.passes, Self.followUpLines) {
            try screen.press(pass)

            _ = await screen.wait { self.followUpLinesOnScreen == [line] }
            XCTAssertEqual(followUpLinesOnScreen, [line], "\(pass): one line, read once")
            XCTAssertEqual(try screen.frame(of: "Iso"), barBefore, "\(pass): the bars under the viewer must not jump")
            let reason = try screen.frame(ofLine: Self.passReason)
            let said = try screen.frame(ofLine: line)
            XCTAssertLessThanOrEqual(said.maxY, reason.minY + 0.5, "\(pass): the line stands under the reason, not on it")
            XCTAssertLessThanOrEqual(reason.maxY, try screen.frame(of: "Iso").minY + 0.5, "\(pass): the reason lies over the bar above")
            XCTAssertGreaterThanOrEqual(said.minY, 0, "\(pass): the line runs out of the window")
        }

        try screen.press("v4 Parametric Binding")

        _ = await screen.wait { self.screen.sliders() == Self.tuningControls }
        XCTAssertEqual(followUpLinesOnScreen, [])
    }

    func testTheFollowUpLineStaysInsideTheBarInANarrowStage() async throws {
        try await generate("a 3D lamp")
        _ = await screen.wait { self.passesOnScreen == Self.passes }
        // The narrowest stage there is: a small window with the Assistant docked at its side.
        studio.close()
        h.store.workspaceLayout.assistantDockEdge = .right
        studio = HostedStudio(store: h.store, width: 820, height: 760)
        _ = await screen.wait { self.passesOnScreen == Self.passes && self.screen.sliders() == Self.tuningControls }
        let viewport = try XCTUnwrap(studio.nativeView(SCNView.self))
        let stage = viewport.convert(viewport.bounds, to: nil)

        for (pass, line) in zip(Self.passes, Self.followUpLines) {
            try screen.press(pass)

            _ = await screen.wait { self.followUpLinesOnScreen == [line] }
            let reason = try screen.frame(ofLine: Self.passReason)
            let said = try screen.frame(ofLine: line)
            XCTAssertLessThanOrEqual(said.maxY, reason.minY + 0.5, "\(pass): the line stands under the reason, not on it")
            XCTAssertLessThanOrEqual(reason.maxY, try screen.frame(of: "Iso").minY + 0.5, "\(pass): the reason lies over the bar above")
            XCTAssertGreaterThanOrEqual(said.minY, 0, "\(pass): the line runs out of the window")
            for frame in [reason, said] {
                XCTAssertGreaterThanOrEqual(frame.minX, stage.minX, "\(pass): a line starts left of the stage")
                XCTAssertLessThanOrEqual(frame.maxX, stage.maxX + 0.5, "\(pass): a line runs past the stage, under the Assistant")
            }
        }
    }

    func testThePassesBeforeTheLastShowTheAssetAsGenerated() async throws {
        try await showTheLamp()
        try slide(.profileHeight, to: 1.5)
        _ = await screen.wait { abs(Double(self.viewportNow?.asset.scale.y ?? 0) - 1.5) < 0.001 }

        try screen.press("v3 PBR Maps")

        _ = await screen.wait { abs(Double(self.viewportNow?.asset.scale.y ?? 0) - 1) < 0.001 }
        XCTAssertEqual(Double(try viewport().asset.scale.y), 1, accuracy: 0.001, "v3 is the asset before the controls")

        try screen.press("v4 Parametric Binding")

        _ = await screen.wait { abs(Double(self.viewportNow?.asset.scale.y ?? 0) - 1.5) < 0.001 }
        XCTAssertEqual(Double(try viewport().asset.scale.y), 1.5, accuracy: 0.001)
    }

    func testVoiceOverReadsEachPassOnce() async throws {
        try await showTheLamp()
        for pass in Self.passes {
            XCTAssertEqual(screen.words().filter { $0.contains(pass.dropFirst(3)) }, [pass], "\(pass) is read more than once")
        }
    }

    func testThePassesStayWholeAndInOrderInANarrowStage() async throws {
        try await generate("a 3D lamp")
        _ = await screen.wait { self.passesOnScreen == Self.passes }

        // The narrowest stage there is: a small window with the Assistant docked at its side.
        studio.close()
        h.store.workspaceLayout.assistantDockEdge = .right
        studio = HostedStudio(store: h.store, width: 820, height: 760)
        _ = await screen.wait { self.passesOnScreen == Self.passes && self.screen.sliders() == Self.tuningControls }

        XCTAssertEqual(passesOnScreen, Self.passes, "each pass is on the screen once, in its order")
        let frames = try Self.passes.map { try screen.frame(of: $0) }
        let viewport = try XCTUnwrap(studio.nativeView(SCNView.self))
        let stage = viewport.convert(viewport.bounds, to: nil)
        for (label, frame) in zip(Self.passes, frames) {
            XCTAssertGreaterThanOrEqual(frame.minX, stage.minX, "\(label) starts left of the stage")
            XCTAssertLessThanOrEqual(frame.maxX, stage.maxX, "\(label) runs past the stage, under the Assistant")
            XCTAssertGreaterThanOrEqual(frame.width, 40, "\(label) is too small to press")
            XCTAssertLessThanOrEqual(frame.maxY, stage.minY + 0.5, "\(label) lies over the viewer")
        }
        XCTAssertEqual(Set(frames.map { Int($0.midY.rounded()) }).count, 1, "the four passes stand in one row")
        XCTAssertEqual(frames.map(\.minX), frames.map(\.minX).sorted(), "the passes run from left to right")
        let others = try (Self.viewportControls + Self.tuningControls + ["Reset"]).map { try screen.frame(of: $0) }
        for (label, frame) in zip(Self.passes, frames) {
            for (a, first) in frames.enumerated() where Self.passes[a] != label {
                XCTAssertFalse(first.intersects(frame), "\(Self.passes[a]) and \(label) overlap")
            }
            for other in others { XCTAssertFalse(other.intersects(frame), "\(label) overlaps a control under it") }
        }
    }

    /// How many pixels of the picture at the start of a pass's cell have a colour that `matches`.
    private func pixels(ofPictureIn label: String, where matches: (ScreenColour) -> Bool) throws -> Int {
        var picture = try screen.frame(of: label)
        picture.size.width = min(picture.width, 64)
        return studio.colours(in: picture).filter(matches).count
    }

    func testEachPassHasAPictureOfTheAssetAtThatPass() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("This machine has no graphics device to draw with") }
        let isRed = { (c: ScreenColour) in c.red > c.green + 40 && c.red > c.blue + 40 }
        // The matte grey of a part with no surface of its own, lit or in shade.
        let isGrey = { (c: ScreenColour) in
            abs(c.red - c.green) < 24 && abs(c.green - c.blue) < 24 && (70...235).contains(c.green)
        }
        try await generate("a 3D slab")
        _ = await screen.wait { self.passesOnScreen == Self.passes }

        _ = await screen.wait(timeout: .seconds(5)) { ((try? self.pixels(ofPictureIn: "v3 PBR Maps", where: isRed)) ?? 0) > 60 }
        XCTAssertGreaterThan(try pixels(ofPictureIn: "v3 PBR Maps", where: isRed), 60, "v3 shows the red slab in its colour")
        XCTAssertGreaterThan(try pixels(ofPictureIn: "v4 Parametric Binding", where: isRed), 60)
        XCTAssertEqual(try pixels(ofPictureIn: "v1 Spatial Scaffold", where: isRed), 0, "the scaffold has no colour of its own")
        XCTAssertEqual(try pixels(ofPictureIn: "v2 Live Geometry", where: isRed), 0)
        XCTAssertGreaterThan(try pixels(ofPictureIn: "v1 Spatial Scaffold", where: isGrey), 60, "v1 shows the slab in matte grey")
    }
}
