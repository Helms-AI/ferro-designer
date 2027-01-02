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

    /// How often a picture is drawn before it counts as one that cannot be drawn now.
    static let mostTries = 8

    /// A picture of `scene` that the asset fills, from the side of its own camera: `size` in points,
    /// at `scale` pixels to the point. `nil` when the asset does not appear: an empty picture is never handed out.
    public func picture(of scene: ForgeSceneSpec, size: CGSize, scale: CGFloat) -> CGImage? {
        guard !scene.parts.isEmpty else { return drawing(of: scene, size: size, scale: scale) }
        return Self.firstWithAnAsset { drawing(of: scene, size: size, scale: scale) }
    }

    /// Draws until the picture shows more than its backdrop. On a busy machine the first picture of a
    /// scene can come back empty, before the graphics device is ready to draw the asset.
    static func firstWithAnAsset(pause: TimeInterval = 0.05, draw: () -> CGImage?) -> CGImage? {
        for attempt in 1...mostTries {
            guard let image = draw() else { return nil }
            if showsMoreThanOneColour(image) { return image }
            if attempt < mostTries, pause > 0 { Thread.sleep(forTimeInterval: pause) }
        }
        return nil
    }

    func drawing(of scene: ForgeSceneSpec, size: CGSize, scale: CGFloat) -> CGImage? {
        let pixels = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        guard pixels.width >= 1, pixels.height >= 1 else { return nil }
        rig.show(scene, viewMode: .pbr)
        rig.place(scene.closeUpCamera)
        let image = renderer.snapshot(atTime: 0, with: pixels, antialiasingMode: .multisampling4X)
        var frame = CGRect(origin: .zero, size: pixels)
        return image.cgImage(forProposedRect: &frame, context: nil, hints: nil)
    }

    /// The backdrop is one flat colour, so an empty picture has one colour everywhere.
    private static func showsMoreThanOneColour(_ image: CGImage) -> Bool {
        let (width, height) = (image.width, image.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return true }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return stride(from: 4, to: bytes.count, by: 4).contains { pixel in
            (0..<3).contains { abs(Int(bytes[pixel + $0]) - Int(bytes[$0])) > 12 }
        }
    }
}
