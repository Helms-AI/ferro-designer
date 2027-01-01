import Metal
import SceneKit
import XCTest
@testable import FerroDesignerKit

/// Asset Forge while the answer for a 3D asset arrives: the asset is built on the stage, stage by stage.
/// The test feeds the answer itself. No model runs.
@MainActor
final class ForgeDraftInterfaceTests: XCTestCase {
    private var forge = FedForge()
    private var h: ToolHarness!
    private var studio: HostedStudio!
    private var screen: ScreenSurface { studio.screen }

    // The answer for a desk lamp, in the pieces it arrives in. The lamp has something for each of the four controls.
    private let upToScaffold = #"{"kind":"scene3d","title":"Desk Lamp","summary":"A lamp.","cameraPosition":[3,2,5],"autoRotate":false,"scaffold":["#
    private let base = #"{"name":"base","shape":"box","width":1.6,"height":0.4,"length":1.0,"position":[0,0.2,0]}"#
    private let shade = #",{"name":"shade","shape":"cone","height":0.6,"radius":0.5,"position":[0.4,2.3,0]}]"#
    private let geometry = #","geometry":[{"name":"base","rotationDeg":[0,0,0],"chamfer":0.05},{"name":"shade","rotationDeg":[0,0,-30],"chamfer":0}]"#
    private let baseSurface = ##","materials":[{"name":"base","colorHex":"#d01010","metalness":0.2,"roughness":0.6,"opacity":1}"##
    private let shadeSurface = ##",{"name":"shade","colorHex":"#f2a33a","metalness":0.1,"roughness":0.6,"emissiveHex":"#ff8800","emissiveIntensity":0.5,"opacity":1}]}"##

    private let slab = ForgeAsset(
        id: "slab", prompt: "a slab", title: "Slab", summary: "3D", providerLabel: "t", kind: .scene3d,
        scene3d: ForgeSceneSpec(autoRotate: false, parts: [ForgeScenePart(name: "slab", shape: .box, width: 2, height: 0.5, length: 1)])
    )

    private static let passes = ["v1 Spatial Scaffold", "v2 Live Geometry", "v3 PBR Maps", "v4 Parametric Binding"]
    private static let viewportControls = ["PBR", "Wireframe", "Clay", "Normals", "Iso", "Front", "Top", "Turntable"]
    private static let tuningControls = ["Profile Height", "Chamfer", "Seam Glow", "Explode Layers"]
    private static let assetActions = ["History (1)", "Refine…", "Promote to System", "Export to Repo…", "Export…"]
    /// The colour of a part that has no surface of its own yet.
    private static let blankSurface = [140, 145, 153]

    override func setUp() async throws {
        forge = FedForge()
        h = try ToolHarness(assetGenerator: forge)
        h.store.navigate(to: .assetForge)
        studio = HostedStudio(store: h.store)
    }

    override func tearDown() async throws {
        // A generation that still runs must not write into the folder once it is gone.
        h.store.cancelForge()
        forge.end()
        studio.close()
        h.cleanUp()
        studio = nil
        h = nil
    }

    /// Sends the prompt from the Assistant's field, the way a person does.
    private func ask(_ prompt: String = "a desk lamp") async throws {
        try screen.type(prompt, into: "Prompt input")
        try screen.press("Send")
        _ = await screen.wait { self.h.store.isForging }
        XCTAssertTrue(h.store.isForging, "the prompt did not start a generation")
    }

    // MARK: What the viewport and the strip show

    private var viewportView: SCNView? { studio.nativeView(SCNView.self) }

    /// The node of one part in the viewport.
    private func part(_ name: String) -> SCNNode? {
        viewportView?.scene?.rootNode.childNode(withName: "forge.asset", recursively: false)?
            .childNode(withName: name, recursively: false)
    }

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

    private var passesOnScreen: [String] { screen.controls().filter(Self.passes.contains) }

    /// Which of the four passes the strip marks as the chosen one.
    private var chosenPasses: [Bool] { Self.passes.map { (try? screen.isSelected($0)) ?? false } }

    /// The stage: the viewport is as wide as the stage, so its sides are the stage's sides.
    private func stageFrame(file: StaticString = #filePath, line: UInt = #line) throws -> CGRect {
        let viewport = try XCTUnwrap(viewportView, "the 3D viewport is not on the screen", file: file, line: line)
        return viewport.convert(viewport.bounds, to: nil)
    }

    // MARK: - Before the first part

    func testBeforeTheFirstPartTheStageSaysWhichStageArrives() async throws {
        await screen.expect("Ready to generate")

        try await ask()
        forge.send(upToScaffold)
        _ = await screen.wait { self.h.store.forgeDraft?.stage == .scaffold }

        let line = try XCTUnwrap(h.store.forgeProgressLine)
        XCTAssertTrue(line.hasSuffix("v1 Spatial Scaffold"), line)
        await screen.expect(line)
        XCTAssertEqual(screen.words().filter { $0 == line }, [line], "the line is on the screen once")
        XCTAssertEqual(screen.controls().filter { $0 == "Cancel" }, ["Cancel"])
        XCTAssertEqual(passesOnScreen, [], "no part yet: the strip of passes waits")
        XCTAssertNil(viewportView, "no part yet: there is nothing to show in 3D")
    }

    // MARK: - The draft on the stage

    func testTheAssetIsBuiltInTheViewportPartByPartAndStageByStage() async throws {
        try await ask()
        forge.send(upToScaffold + base)
        _ = await screen.wait { self.part("base") != nil }

        XCTAssertNotNil(part("base"), "the first part is in the viewport before the answer ends")
        XCTAssertNil(part("shade"))
        XCTAssertNil(h.store.currentForgeAsset, "the asset itself is not there yet")
        XCTAssertEqual(surface(of: "base"), Self.blankSurface, "the scaffold has no surface of its own")
        XCTAssertEqual(baseChamfer, 0, accuracy: 0.001, "the scaffold has no rounded edge")

        forge.send(shade)
        _ = await screen.wait { self.part("shade") != nil }
        XCTAssertNotNil(part("shade"), "the second part joins the first")

        forge.send(geometry)
        _ = await screen.wait { self.baseChamfer > 0.04 }
        XCTAssertEqual(baseChamfer, 0.05, accuracy: 0.001, "the geometry stage rounds the edge")
        XCTAssertEqual(surface(of: "base"), Self.blankSurface)

        forge.send(baseSurface)
        _ = await screen.wait { self.surface(of: "base") == [208, 16, 16] }
        XCTAssertEqual(surface(of: "base"), [208, 16, 16], "the base has its surface as soon as the answer gives it")
        XCTAssertEqual(surface(of: "shade"), Self.blankSurface, "the shade still waits for its surface")
    }

    func testTheStripMarksTheStageThatArrives() async throws {
        try await ask()
        forge.send(upToScaffold + base + shade)
        _ = await screen.wait { self.passesOnScreen == Self.passes }
        XCTAssertEqual(passesOnScreen, Self.passes, "the four passes, in their order")
        XCTAssertEqual(chosenPasses, [true, false, false, false])

        forge.send(geometry)
        _ = await screen.wait { self.chosenPasses == [false, true, false, false] }
        XCTAssertEqual(chosenPasses, [false, true, false, false])

        forge.send(baseSurface)
        _ = await screen.wait { self.chosenPasses == [false, false, true, false] }
        XCTAssertEqual(chosenPasses, [false, false, true, false])
        for pass in Self.passes {
            XCTAssertFalse(try screen.isEnabled(pass), "\(pass) cannot be chosen while the answer arrives")
        }

        forge.send(shadeSurface)
        forge.end()
        _ = await screen.wait { self.chosenPasses == [false, false, false, true] }
        XCTAssertEqual(chosenPasses, [false, false, false, true], "the finished asset stands at its last pass")
        for pass in Self.passes {
            XCTAssertTrue(try screen.isEnabled(pass), "\(pass) can be chosen once the asset is complete")
        }
    }

    func testTheBarUnderTheViewerSaysHowFarTheAnswerIs() async throws {
        try await ask()
        forge.send(upToScaffold + base + shade + geometry)
        _ = await screen.wait { self.h.store.forgeDraft?.parts.last?.reached == .geometry }

        let line = try XCTUnwrap(h.store.forgeProgressLine)
        XCTAssertTrue(line.hasSuffix("v2 Live Geometry · 2 of 2 parts"), line)
        await screen.expect(line)
        XCTAssertEqual(screen.words().filter { $0 == line }, [line], "the line is on the screen once")
        XCTAssertEqual(screen.controls().filter { $0 == "Cancel" }, ["Cancel"], "Cancel is on the screen once")
        XCTAssertEqual(screen.sliders(), [], "the controls come with the finished asset")
        XCTAssertFalse(screen.controls().contains("Reset"))
        let cancel = try screen.frame(of: "Cancel")
        XCTAssertLessThanOrEqual(cancel.maxY, try stageFrame().minY + 0.5, "Cancel lies over the asset that is being built")
    }

    // MARK: - The end of the answer

    func testWhenTheAnswerEndsTheAssetStandsWithItsControlsAndTheCameraStays() async throws {
        try await ask()
        forge.send(upToScaffold + base + shade)
        _ = await screen.wait { self.part("shade") != nil && self.screen.controls().contains("Iso") }
        let view = try XCTUnwrap(viewportView)
        let barBefore = try screen.frame(of: "Iso")
        XCTAssertEqual(Double(try XCTUnwrap(view.pointOfView).position.z), 5, accuracy: 0.01, "the draft is seen from the camera the model gave")
        // A person turns the view while the asset is built.
        view.pointOfView?.position = SCNVector3(7, 6, 5)

        forge.send(geometry + baseSurface + shadeSurface)
        forge.end()
        _ = await screen.wait { self.screen.sliders() == Self.tuningControls }

        XCTAssertEqual(screen.sliders(), Self.tuningControls, "the finished asset has its four controls")
        XCTAssertFalse(screen.controls().contains("Cancel"))
        XCTAssertEqual(h.store.forgeHistory.map(\.title), ["Desk Lamp"])
        XCTAssertEqual(surface(of: "shade"), [242, 163, 58])
        XCTAssertTrue(try XCTUnwrap(viewportView) === view, "the asset takes the place of its draft in the same viewport")
        let camera = try XCTUnwrap(view.pointOfView).position
        XCTAssertEqual(Double(camera.x), 7, accuracy: 0.01, "the finished asset must not move the camera a person has turned")
        XCTAssertEqual(Double(camera.y), 6, accuracy: 0.01)
        XCTAssertEqual(try screen.frame(of: "Iso"), barBefore, "the bars under the viewer must not jump when the asset is complete")
    }

    // MARK: - The asset that was on the stage

    func testTheActionsOfTheAssetBeforeWaitUntilTheNewOneIsComplete() async throws {
        try h.store.persistence.saveForgeAsset(slab)
        h.store.loadPersistedState()
        _ = await screen.wait { Set(self.screen.controls()).isSuperset(of: Self.assetActions) && self.part("slab") != nil }

        try await ask()
        forge.send(upToScaffold)
        _ = await screen.wait { self.h.store.forgeDraft?.stage == .scaffold }
        XCTAssertNotNil(part("slab"), "until a part of the new asset is there, the stage shows the asset it had")

        forge.send(base)
        _ = await screen.wait { self.part("base") != nil }
        XCTAssertNil(part("slab"), "the draft takes the stage")
        for action in Self.assetActions {
            XCTAssertFalse(try screen.isEnabled(action), "\(action) would act on an asset that is not on show")
        }

        try screen.press("Cancel")

        _ = await screen.wait { self.part("slab") != nil }
        XCTAssertNotNil(part("slab"), "the asset that was there is back")
        XCTAssertNil(part("base"))
        for action in Self.assetActions {
            XCTAssertTrue(try screen.isEnabled(action), "\(action) works again")
        }
        XCTAssertEqual(chosenPasses, [false, false, false, true])
    }

    // MARK: - A narrow stage

    func testTheBarsOfADraftStayWholeInANarrowStage() async throws {
        try await ask()
        forge.send(upToScaffold + base + shade + geometry)
        _ = await screen.wait { self.h.store.forgeDraft?.parts.last?.reached == .geometry }

        // The narrowest stage there is: a small window with the Assistant docked at its side.
        studio.close()
        h.store.workspaceLayout.assistantDockEdge = .right
        studio = HostedStudio(store: h.store, width: 820, height: 760)
        let labels = Self.passes + Self.viewportControls + ["Cancel"]
        _ = await screen.wait { Set(self.screen.controls()).isSuperset(of: labels) }

        let line = try XCTUnwrap(h.store.forgeProgressLine)
        XCTAssertEqual(screen.words().filter { $0 == line }, [line], "the line is on the screen once, whole")
        XCTAssertEqual(screen.controls().filter(labels.contains).sorted(), labels.sorted(), "each control is on the screen once")
        let frames = try labels.map { try screen.frame(of: $0) }
        let stage = try stageFrame()
        for (label, frame) in zip(labels, frames) {
            XCTAssertGreaterThanOrEqual(frame.minX, stage.minX, "\(label) starts left of the stage")
            XCTAssertLessThanOrEqual(frame.maxX, stage.maxX, "\(label) runs past the stage, under the Assistant")
            XCTAssertLessThanOrEqual(frame.maxY, stage.minY + 0.5, "\(label) lies over the viewer")
        }
        for (a, first) in frames.enumerated() {
            for (b, second) in frames.enumerated() where a < b {
                XCTAssertFalse(first.intersects(second), "\(labels[a]) and \(labels[b]) overlap")
            }
        }
    }

    // MARK: - A screen that opens on a draft

    /// Where each named control stands, in whole points.
    private func places(of labels: [String], file: StaticString = #filePath, line: UInt = #line) throws -> [String] {
        try labels.map { label in
            let frame = try screen.frame(of: label, file: file, line: line)
            return "\(label): \(Int(frame.minX.rounded()))...\(Int(frame.maxX.rounded()))"
        }
    }

    func testAScreenThatOpensOnADraftLaysItsBarsOutLikeOneThatWasOpen() async throws {
        try await ask()
        forge.send(upToScaffold + base + shade + geometry)
        let labels = Self.passes + Self.viewportControls + ["Cancel"]
        _ = await screen.wait { Set(self.screen.controls()).isSuperset(of: labels) }
        let open = try places(of: labels)

        // A person comes back to Asset Forge while the asset is built: the screen is made anew.
        studio.close()
        studio = HostedStudio(store: h.store)
        _ = await screen.wait { Set(self.screen.controls()).isSuperset(of: labels) }
        try? await Task.sleep(for: .milliseconds(300))

        XCTAssertEqual(try places(of: labels), open, "a control stands elsewhere than in a screen that was open all along")
        XCTAssertGreaterThanOrEqual(
            try screen.frame(of: "PBR").minX, try screen.frame(ofLine: "View").maxX,
            "the view-mode choice runs over its label"
        )
    }

    // MARK: - The pictures of the strip

    /// The share of the picture of a pass's cell that is the matte grey of a part with no surface of its own: 0 to 1.
    /// A share, not a count of pixels: a display with one pixel to the point draws the same picture with a quarter of the pixels.
    private func greyShare(ofPictureIn label: String) throws -> Double {
        var picture = try screen.frame(of: label)
        picture.size.width = min(picture.width, 64)
        // Inside the border, which changes its colour with the chosen pass.
        let colours = studio.colours(in: picture.insetBy(dx: 4, dy: 4))
        let grey = colours.filter {
            abs($0.red - $0.green) < 24 && abs($0.green - $0.blue) < 24 && (70...235).contains($0.green)
        }
        return colours.isEmpty ? 0 : Double(grey.count) / Double(colours.count)
    }

    /// A picture of the small lamp covers more of its cell than this. An empty cell covers none.
    private static let leastShareOfAPicture = 0.01

    func testAPassGetsItsPictureOnceItsStageIsComplete() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("This machine has no graphics device to draw with") }
        try await ask()
        forge.send(upToScaffold + base + shade)
        _ = await screen.wait { self.passesOnScreen == Self.passes }
        try? await Task.sleep(for: .milliseconds(300))
        let empty = try Self.passes.map { try greyShare(ofPictureIn: $0) }
        let drawn = Self.leastShareOfAPicture

        forge.send(geometry)

        _ = await screen.wait(timeout: .seconds(5)) { ((try? self.greyShare(ofPictureIn: "v1 Spatial Scaffold")) ?? 0) > empty[0] + drawn }
        XCTAssertGreaterThan(
            try greyShare(ofPictureIn: "v1 Spatial Scaffold"), empty[0] + drawn, "the scaffold is complete: its cell shows it in matte grey"
        )
        XCTAssertEqual(try greyShare(ofPictureIn: "v2 Live Geometry"), empty[1], "the geometry still arrives: no picture of it yet")

        forge.send(baseSurface)

        _ = await screen.wait(timeout: .seconds(5)) { ((try? self.greyShare(ofPictureIn: "v2 Live Geometry")) ?? 0) > empty[1] + drawn }
        XCTAssertGreaterThan(try greyShare(ofPictureIn: "v2 Live Geometry"), empty[1] + drawn, "the geometry is complete")
        XCTAssertEqual(try greyShare(ofPictureIn: "v4 Parametric Binding"), empty[3], "the last pass comes with the finished asset")
    }
}
