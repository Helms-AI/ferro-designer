import AppKit
import Metal
import SceneKit
import XCTest
@testable import FerroDesignerKit

/// A picture of a scene, drawn off screen. Nothing is shown.
struct ScenePicture {
    struct Pixel { let r: Int, g: Int, b: Int }

    /// The width of the picture in pixels.
    let side: Int
    let pixels: [Pixel]
    let backdrop: PaletteRGB

    /// Draws the rig's scene from its camera. Skips the test on a machine with no graphics device.
    @MainActor
    init(of rig: ForgeSceneRig, side: Int = 192) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("This machine has no graphics device to draw with") }
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = rig.scene
        renderer.pointOfView = rig.cameraNode
        let image = renderer.snapshot(atTime: 0, with: CGSize(width: side, height: side), antialiasingMode: .none)
        var rect = CGRect(x: 0, y: 0, width: side, height: side)
        try self.init(image: try XCTUnwrap(image.cgImage(forProposedRect: &rect, context: nil, hints: nil)), backdrop: rig.ink.backdrop)
    }

    /// Reads a picture that is drawn already. `backdrop` is the colour behind the asset.
    init(image: CGImage, backdrop: PaletteRGB) throws {
        let (width, height) = (image.width, image.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        self.side = width
        self.backdrop = backdrop
        self.pixels = stride(from: 0, to: bytes.count, by: 4).map {
            Pixel(r: Int(bytes[$0]), g: Int(bytes[$0 + 1]), b: Int(bytes[$0 + 2]))
        }
    }

    private func isAsset(_ p: Pixel) -> Bool {
        abs(p.r - Int(backdrop.r)) + abs(p.g - Int(backdrop.g)) + abs(p.b - Int(backdrop.b)) > 36
    }

    /// The pixels the asset covers: everything that is not the backdrop.
    var asset: [Pixel] { pixels.filter(isAsset) }

    /// Width and height of the box around the asset's pixels.
    var extent: (width: Int, height: Int) {
        let covered = pixels.indices.filter { isAsset(pixels[$0]) }
        guard let first = covered.first, let last = covered.last else { return (0, 0) }
        let columns = covered.map { $0 % side }
        return ((columns.max() ?? 0) - (columns.min() ?? 0) + 1, last / side - first / side + 1)
    }

    /// How far apart two pictures are where either shows the asset: the mean difference of a colour channel, 0 to 255.
    func distance(to other: ScenePicture) -> Double {
        let pairs = zip(pixels, other.pixels).filter { isAsset($0.0) || other.isAsset($0.1) }
        let total = pairs.reduce(0) { $0 + abs($1.0.r - $1.1.r) + abs($1.0.g - $1.1.g) + abs($1.0.b - $1.1.b) }
        return Double(total) / Double(max(1, pairs.count * 3))
    }
}

/// The scene the viewport and the exports share: one node per part, shaded for the view mode.
@MainActor
final class ForgeSceneRigTests: XCTestCase {
    private let ink = ForgeSceneInk(
        backdrop: PaletteRGB(hex: "#101014"), rim: PaletteRGB(hex: "#4f8cff"), line: PaletteRGB(hex: "#f2f2f5"), isDark: true
    )
    private let redSlab = ForgeSceneSpec(autoRotate: false, parts: [
        ForgeScenePart(
            name: "slab", shape: .box, width: 2.0, height: 0.5, length: 1.0, colorHex: "#d01010",
            metalness: 0.0, roughness: 0.6, chamfer: 0
        )
    ])
    private let lamp = ForgeSceneSpec(autoRotate: false, parts: [
        ForgeScenePart(name: "base", shape: .cylinder, height: 0.2, radius: 0.8, position: [0, -0.6, 0], colorHex: "#2040c0"),
        ForgeScenePart(
            name: "bulb", shape: .sphere, radius: 0.5, position: [0, 0.4, 0], rotationDeg: [0, 90, 0], colorHex: "#ffe080",
            emissiveHex: "#ffd040", emissiveIntensity: 0.8, opacity: 0.5
        )
    ])

    private func rig(_ spec: ForgeSceneSpec, _ mode: ForgeViewMode, camera: ForgeCameraPreset? = nil) -> ForgeSceneRig {
        let rig = ForgeSceneRig(ink: ink)
        rig.show(spec, viewMode: mode)
        rig.place(spec.cameraPlacement(camera))
        return rig
    }

    private func material(_ rig: ForgeSceneRig, _ part: String) throws -> SCNMaterial {
        try XCTUnwrap(rig.pivot.childNode(withName: part, recursively: false)?.geometry?.firstMaterial)
    }

    /// The colour a material slot holds, as 0 to 255. SceneKit hands back a `CGColor` or an `NSColor`.
    private func rgb(_ contents: Any?) throws -> [Int] {
        let object = try XCTUnwrap(contents) as AnyObject
        let color: CGColor = CFGetTypeID(object) == CGColor.typeID
            ? unsafeDowncast(object, to: CGColor.self)
            : try XCTUnwrap(object as? NSColor).cgColor
        let srgb = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let parts = try XCTUnwrap(color.converted(to: srgb, intent: .defaultIntent, options: nil)?.components)
        return parts.prefix(3).map { Int(($0 * 255).rounded()) }
    }

    // MARK: - Parts

    func testEachPartBecomesANamedNodeAtItsPlace() throws {
        let rig = rig(lamp, .pbr)

        XCTAssertEqual(rig.pivot.childNodes.map(\.name), ["base", "bulb"])
        let bulb = try XCTUnwrap(rig.pivot.childNode(withName: "bulb", recursively: false))
        XCTAssertEqual(Double(bulb.position.y), 0.4, accuracy: 0.001)
        XCTAssertEqual(Double(bulb.eulerAngles.y), Double.pi / 2, accuracy: 0.001)
        XCTAssertTrue(bulb.geometry is SCNSphere)
        XCTAssertTrue(rig.pivot.childNode(withName: "base", recursively: false)?.geometry is SCNCylinder)
    }

    func testShowingAnotherAssetReplacesTheParts() {
        let rig = rig(lamp, .pbr)

        rig.show(redSlab, viewMode: .pbr)

        XCTAssertEqual(rig.pivot.childNodes.map(\.name), ["slab"])
    }

    // MARK: - The stretch along the height

    func testAStretchedSceneStandsTallerAndTheNextSceneDoesNot() {
        var tall = redSlab
        tall.heightScale = 1.5
        let rig = rig(tall, .pbr)

        XCTAssertEqual(Double(rig.pivot.scale.y), 1.5, accuracy: 0.0001)
        XCTAssertEqual(Double(rig.pivot.scale.x), 1, accuracy: 0.0001)
        XCTAssertEqual(Double(rig.pivot.scale.z), 1, accuracy: 0.0001)

        rig.show(redSlab, viewMode: .pbr)

        XCTAssertEqual(Double(rig.pivot.scale.y), 1, accuracy: 0.0001, "the stretch belongs to the scene, not to the viewport")
    }

    func testAStretchThatIsNoNumberDrawsTheSceneAsItsPartsSay() {
        var broken = redSlab
        broken.heightScale = .infinity

        XCTAssertEqual(Double(rig(broken, .pbr).pivot.scale.y), 1, accuracy: 0.0001)
    }

    func testTheTurntableTurnsAStretchedAssetUpright() {
        var tall = redSlab
        tall.heightScale = 2
        let rig = rig(tall, .pbr)

        rig.setTurntable(true)
        rig.pivot.eulerAngles.y = 1

        XCTAssertEqual(Double(rig.pivot.scale.y), 2, accuracy: 0.0001)
        XCTAssertEqual(Double(rig.pivot.convertVector(SCNVector3(0, 1, 0), to: nil).x), 0, accuracy: 0.0001)
        XCTAssertEqual(Double(rig.pivot.convertVector(SCNVector3(0, 1, 0), to: nil).y), 2, accuracy: 0.0001)
    }

    func testAStretchedPictureIsTallerAndAsWide() throws {
        var tall = redSlab
        tall.heightScale = 2
        let plain = try ScenePicture(of: rig(redSlab, .clay, camera: .front))
        // The same camera for both pictures, so that only the asset differs.
        let stretchedRig = rig(tall, .clay)
        stretchedRig.place(redSlab.cameraPlacement(.front))
        let stretched = try ScenePicture(of: stretchedRig)

        XCTAssertEqual(Double(stretched.extent.height) / Double(plain.extent.height), 2, accuracy: 0.3)
        XCTAssertEqual(Double(stretched.extent.width), Double(plain.extent.width), accuracy: 3)
    }

    // MARK: - View modes

    func testPBRKeepsEachPartsOwnSurface() throws {
        let bulb = try material(rig(lamp, .pbr), "bulb")

        XCTAssertEqual(bulb.lightingModel, .physicallyBased)
        XCTAssertEqual(bulb.fillMode, .fill)
        XCTAssertEqual(try rgb(bulb.diffuse.contents), [255, 224, 128])
        XCTAssertEqual(try rgb(bulb.emission.contents), [255, 208, 64])
        XCTAssertEqual(Double(bulb.transparency), 0.5, accuracy: 0.001)
    }

    func testWireframeDrawsOnlyTheEdgesInTheLineColour() throws {
        let bulb = try material(rig(lamp, .wireframe), "bulb")

        XCTAssertEqual(bulb.fillMode, .lines)
        XCTAssertEqual(bulb.lightingModel, .constant)
        XCTAssertEqual(try rgb(bulb.diffuse.contents), [242, 242, 245])
        XCTAssertTrue(bulb.isDoubleSided, "the far edges must show through")
    }

    func testClayGivesEveryPartTheSameMatteSurface() throws {
        let rig = rig(lamp, .clay)
        let base = try material(rig, "base")
        let bulb = try material(rig, "bulb")

        XCTAssertEqual(try rgb(base.diffuse.contents), try rgb(bulb.diffuse.contents))
        XCTAssertNotEqual(try rgb(bulb.diffuse.contents), [255, 224, 128])
        XCTAssertEqual(bulb.fillMode, .fill)
        XCTAssertEqual(bulb.metalness.contents as? Double, 0)
        XCTAssertEqual(Double(bulb.transparency), 1, accuracy: 0.001, "clay shows the shape, so nothing is see-through")
        XCTAssertEqual(try rgb(bulb.emission.contents), [0, 0, 0], "clay does not glow")
    }

    func testNormalsColoursASurfaceByTheWayItFaces() throws {
        let bulb = try material(rig(lamp, .normals), "bulb")

        XCTAssertEqual(bulb.lightingModel, .constant)
        XCTAssertEqual(bulb.fillMode, .fill)
        XCTAssertTrue(try XCTUnwrap(bulb.shaderModifiers?[.fragment]).contains("_surface.normal"))
    }

    func testChangingTheViewModeKeepsThePartsAndTheTurn() throws {
        let rig = rig(lamp, .pbr)
        rig.setTurntable(true)

        rig.show(lamp, viewMode: .wireframe)

        XCTAssertEqual(rig.pivot.childNodes.map(\.name), ["base", "bulb"])
        XCTAssertTrue(rig.isTurning)
        XCTAssertEqual(try material(rig, "base").fillMode, .lines)
    }

    // MARK: - Camera and turntable

    func testPlacingTheCameraPutsItThereLookingAtTheMiddle() {
        let rig = rig(redSlab, .pbr)

        rig.place(ForgeCameraPlacement(position: ForgeVector(x: 0, y: 0, z: 5), up: ForgeVector(x: 0, y: 1, z: 0)))

        XCTAssertEqual(Double(rig.cameraNode.position.z), 5, accuracy: 0.001)
        let forward = rig.cameraNode.worldFront
        XCTAssertEqual(Double(forward.x), 0, accuracy: 0.001)
        XCTAssertEqual(Double(forward.y), 0, accuracy: 0.001)
        XCTAssertEqual(Double(forward.z), -1, accuracy: 0.001)
    }

    func testTheTopCameraLooksStraightDown() {
        let rig = rig(redSlab, .pbr, camera: .top)

        XCTAssertEqual(Double(rig.cameraNode.worldFront.y), -1, accuracy: 0.001)
        XCTAssertEqual(Double(rig.cameraNode.worldUp.z), -1, accuracy: 0.001)
    }

    func testPlacingTheCameraSquaresUpAnAssetTheTurntableLeftTurned() {
        let rig = rig(redSlab, .pbr)
        rig.pivot.eulerAngles.y = 1.2

        rig.place(redSlab.cameraPlacement(.front))

        XCTAssertEqual(Double(rig.pivot.eulerAngles.y), 0, accuracy: 0.001, "Front must show the front")
    }

    func testTheTurntableTurnsTheAssetUntilItIsSwitchedOff() {
        let rig = rig(redSlab, .pbr)
        XCTAssertFalse(rig.isTurning)

        rig.setTurntable(true)
        XCTAssertTrue(rig.isTurning)
        XCTAssertNotNil(rig.pivot.action(forKey: ForgeSceneRig.turntableKey))

        rig.setTurntable(false)
        XCTAssertFalse(rig.isTurning)
        XCTAssertNil(rig.pivot.action(forKey: ForgeSceneRig.turntableKey))
    }

    func testTheInkSetsTheBackdrop() throws {
        let rig = rig(redSlab, .pbr)
        XCTAssertEqual(try rgb(rig.scene.background.contents), [16, 16, 20])

        rig.apply(ink: ForgeSceneInk(
            backdrop: PaletteRGB(hex: "#f4f4f6"), rim: ink.rim, line: PaletteRGB(hex: "#101014"), isDark: false
        ))

        XCTAssertEqual(try rgb(rig.scene.background.contents), [244, 244, 246])
        XCTAssertEqual(rig.ink.line, PaletteRGB(hex: "#101014"))
    }

    // MARK: - Pictures

    func testEachViewModeDrawsADifferentPicture() throws {
        let pictures = try ForgeViewMode.allCases.map { try ScenePicture(of: rig(redSlab, $0)) }

        for (a, first) in pictures.enumerated() {
            for (b, second) in pictures.enumerated() where a < b {
                XCTAssertGreaterThan(
                    first.distance(to: second), 15, "\(ForgeViewMode.allCases[a]) and \(ForgeViewMode.allCases[b]) look the same"
                )
            }
        }
    }

    func testThePBRPictureShowsTheRedPartAsRed() throws {
        let asset = try ScenePicture(of: rig(redSlab, .pbr)).asset

        XCTAssertGreaterThan(asset.count, 300)
        let redder = asset.filter { $0.r > $0.g + 30 && $0.r > $0.b + 30 }
        XCTAssertGreaterThan(redder.count * 10, asset.count * 8)
    }

    func testTheClayPictureHasTheSameShapeWithoutThePartsColour() throws {
        let pbr = try ScenePicture(of: rig(redSlab, .pbr)).asset
        let clay = try ScenePicture(of: rig(redSlab, .clay)).asset

        XCTAssertEqual(Double(clay.count), Double(pbr.count), accuracy: Double(pbr.count) * 0.1)
        let redder = clay.filter { $0.r > $0.g + 30 && $0.r > $0.b + 30 }
        XCTAssertLessThan(redder.count * 10, clay.count)
    }

    func testTheWireframePictureShowsLinesAndTheBackdropBetweenThem() throws {
        let pbr = try ScenePicture(of: rig(redSlab, .pbr)).asset
        let wire = try ScenePicture(of: rig(redSlab, .wireframe)).asset

        XCTAssertGreaterThan(wire.count, 40)
        XCTAssertLessThan(wire.count * 2, pbr.count)
        let redder = wire.filter { $0.r > $0.g + 30 && $0.r > $0.b + 30 }
        XCTAssertEqual(redder.count, 0, "lines take the line colour, not the part's")
    }

    func testTheNormalsPictureGivesEachFaceItsOwnColour() throws {
        let asset = try ScenePicture(of: rig(redSlab, .normals)).asset

        // The top faces up, so it is the greenest; the right side faces right, so it is the reddest.
        let greener = asset.filter { $0.g > $0.r + 30 }
        let redder = asset.filter { $0.r > $0.g + 30 }
        XCTAssertGreaterThan(greener.count * 10, asset.count)
        XCTAssertGreaterThan(redder.count * 20, asset.count)
    }

    func testEachCameraPresetShowsTheAssetFromItsOwnSide() throws {
        let front = try ScenePicture(of: rig(redSlab, .clay, camera: .front))
        let top = try ScenePicture(of: rig(redSlab, .clay, camera: .top))
        let iso = try ScenePicture(of: rig(redSlab, .clay, camera: .iso))

        // The slab is 2 wide, 0.5 high and 1 deep: the front is four times as wide as high, the top twice.
        XCTAssertEqual(Double(front.extent.width) / Double(front.extent.height), 4, accuracy: 0.8)
        XCTAssertEqual(Double(top.extent.width) / Double(top.extent.height), 2, accuracy: 0.4)
        // Front and top show one face, a rectangle. From the corner three faces show, and they leave the corners of the box empty.
        XCTAssertGreaterThan(Double(top.asset.count), 0.9 * Double(top.extent.width * top.extent.height))
        XCTAssertLessThan(Double(iso.asset.count), 0.85 * Double(iso.extent.width * iso.extent.height))
        XCTAssertGreaterThan(Double(iso.extent.height), 1.5 * Double(front.extent.height))
    }
}
