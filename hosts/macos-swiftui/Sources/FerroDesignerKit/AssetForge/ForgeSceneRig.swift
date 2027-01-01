import SceneKit

/// The colours a scene takes from the theme.
public struct ForgeSceneInk: Equatable, Sendable {
    public var backdrop: PaletteRGB
    /// Colour of the light from behind the asset.
    public var rim: PaletteRGB
    /// Colour of the wireframe lines.
    public var line: PaletteRGB
    public var isDark: Bool

    public init(backdrop: PaletteRGB, rim: PaletteRGB, line: PaletteRGB, isDark: Bool) {
        self.backdrop = backdrop
        self.rim = rim
        self.line = line
        self.isDark = isDark
    }

    public init(palette: ThemePalette) {
        self.init(backdrop: palette.bgCanvas, rim: palette.accent, line: palette.textPrimary, isDark: palette.isDark)
    }
}

/// The scene of one 3D asset: lights, a camera, and a pivot with one node per part.
/// The viewport shows it, and the exports write it.
@MainActor
public final class ForgeSceneRig {
    public static let turntableKey = "forge.turntable"

    /// Seconds for one full turn.
    private static let turnDuration = 14.0

    public let scene = SCNScene()
    /// Holds the parts. The turntable turns it.
    public let pivot = SCNNode()
    public let cameraNode = SCNNode()
    public private(set) var ink: ForgeSceneInk

    private let rimLight = SCNLight()
    private let roomLight = SCNLight()
    private var shown: (spec: ForgeSceneSpec, viewMode: ForgeViewMode)?

    public init(ink: ForgeSceneInk) {
        self.ink = ink
        let camera = SCNCamera()
        camera.zNear = 0.05
        camera.zFar = 200
        cameraNode.camera = camera
        cameraNode.name = "forge.camera"
        scene.rootNode.addChildNode(cameraNode)

        let keyLight = SCNLight()
        keyLight.type = .directional
        keyLight.intensity = 1350
        keyLight.castsShadow = true
        addLight(keyLight, turned: SCNVector3(-0.72, 0.72, 0))

        let fillLight = SCNLight()
        fillLight.type = .directional
        fillLight.intensity = 520
        addLight(fillLight, turned: SCNVector3(-0.2, -1.3, 0))

        rimLight.type = .directional
        rimLight.intensity = 650
        addLight(rimLight, turned: SCNVector3(0.4, -2.2, 0))

        roomLight.type = .ambient
        addLight(roomLight, turned: SCNVector3Zero)

        pivot.name = "forge.asset"
        scene.rootNode.addChildNode(pivot)
        applyInk()
        place(ForgeSceneSpec(parts: []).cameraPlacement(nil))
    }

    private func addLight(_ light: SCNLight, turned angles: SCNVector3) {
        let node = SCNNode()
        node.light = light
        node.eulerAngles = angles
        scene.rootNode.addChildNode(node)
    }

    private func applyInk() {
        scene.background.contents = ink.backdrop.sceneColor
        rimLight.color = ink.rim.sceneColor
        roomLight.intensity = ink.isDark ? 340 : 760
    }

    /// Takes the theme's colours. The parts are shaded again, because wireframe lines use one of them.
    public func apply(ink: ForgeSceneInk) {
        guard ink != self.ink else { return }
        self.ink = ink
        applyInk()
        if let shown { show(shown.spec, viewMode: shown.viewMode) }
    }

    /// Replaces the parts with those of `spec`, shaded for `viewMode`, and stretches the asset as `spec` says.
    public func show(_ spec: ForgeSceneSpec, viewMode: ForgeViewMode) {
        shown = (spec, viewMode)
        let shading = viewMode.shading(ink: ink)
        // The turntable turns the pivot about the height, so the stretch stays upright while it turns.
        pivot.scale = SCNVector3(1, spec.drawnHeightScale, 1)
        pivot.childNodes.forEach { $0.removeFromParentNode() }
        for part in spec.parts {
            let geometry = ForgePartGeometry.make(for: part)
            geometry.materials = [shading.material(for: part)]
            let node = SCNNode(geometry: geometry)
            node.name = part.name
            node.position = Self.vector(ForgeVector(part.position) ?? .zero)
            let turn = ForgeVector(part.rotationDeg) ?? .zero
            node.eulerAngles = SCNVector3(turn.x * .pi / 180, turn.y * .pi / 180, turn.z * .pi / 180)
            pivot.addChildNode(node)
        }
    }

    /// Moves the camera, and squares up an asset the turntable left turned.
    public func place(_ placement: ForgeCameraPlacement) {
        pivot.eulerAngles = SCNVector3Zero
        cameraNode.position = Self.vector(placement.position)
        cameraNode.look(at: SCNVector3Zero, up: Self.vector(placement.up), localFront: SCNVector3(0, 0, -1))
    }

    public var isTurning: Bool { pivot.action(forKey: Self.turntableKey) != nil }

    /// Starts or stops the turn. A stopped asset stays where the turn left it.
    public func setTurntable(_ on: Bool) {
        guard on != isTurning else { return }
        if on {
            let turn = SCNAction.rotateBy(x: 0, y: .pi * 2, z: 0, duration: Self.turnDuration)
            pivot.runAction(.repeatForever(turn), forKey: Self.turntableKey)
        } else {
            pivot.removeAction(forKey: Self.turntableKey)
        }
    }

    private static func vector(_ v: ForgeVector) -> SCNVector3 {
        SCNVector3(v.x, v.y, v.z)
    }
}
