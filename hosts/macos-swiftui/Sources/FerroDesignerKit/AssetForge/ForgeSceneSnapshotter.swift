import Metal
import SceneKit

/// Draws small pictures of a 3D scene off screen: the frames of the pass filmstrip.
/// Each picture is drawn by the rig that the viewport uses, so it shows what the viewport would.
@MainActor
public final class ForgeSceneSnapshotter {
    private let rig: ForgeSceneRig
    private let renderer: SCNRenderer

    /// `nil` on a machine with no graphics device to draw with.
    public init?(ink: ForgeSceneInk) {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        rig = ForgeSceneRig(ink: ink)
        renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = rig.scene
        renderer.pointOfView = rig.cameraNode
    }

    /// Takes the theme's colours for the pictures that follow.
    public func apply(ink: ForgeSceneInk) { rig.apply(ink: ink) }

    /// A picture of `scene` that the asset fills, from the side of its own camera: `size` in points,
    /// at `scale` pixels to the point.
    public func picture(of scene: ForgeSceneSpec, size: CGSize, scale: CGFloat) -> CGImage? {
        let pixels = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        guard pixels.width >= 1, pixels.height >= 1 else { return nil }
        rig.show(scene, viewMode: .pbr)
        rig.place(scene.closeUpCamera)
        let image = renderer.snapshot(atTime: 0, with: pixels, antialiasingMode: .multisampling4X)
        var frame = CGRect(origin: .zero, size: pixels)
        return image.cgImage(forProposedRect: &frame, context: nil, hints: nil)
    }
}
