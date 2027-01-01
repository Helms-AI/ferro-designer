import Foundation

/// One of the four passes a 3D asset is built in. Each pass adds to the one before it.
public enum ForgePass: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Where each part stands and how large it is.
    case scaffold
    /// The turn of each part and its edges.
    case geometry
    /// The surface of each part: colour, metal, roughness, glow and see-through.
    case materials
    /// The four controls act on the asset.
    case binding

    public var id: String { rawValue }

    /// "v1" to "v4".
    public var version: String {
        switch self {
        case .scaffold: "v1"
        case .geometry: "v2"
        case .materials: "v3"
        case .binding: "v4"
        }
    }

    public var title: String {
        switch self {
        case .scaffold: "Spatial Scaffold"
        case .geometry: "Live Geometry"
        case .materials: "PBR Maps"
        case .binding: "Parametric Binding"
        }
    }

    /// One line on what the pass holds.
    public var summary: String {
        switch self {
        case .scaffold: "Where each part stands and how large it is."
        case .geometry: "The turn of each part and its edges."
        case .materials: "The surface of each part: colour, metal, roughness, glow and see-through."
        case .binding: "The asset itself, as the four controls change it."
        }
    }

    /// The colour of a part that has no surface of its own yet.
    public static let blankColorHex = "#8c9199"
}

extension ForgeScenePart {
    /// The part as it stands at the end of a pass.
    func at(_ pass: ForgePass) -> ForgeScenePart {
        switch pass {
        case .materials, .binding:
            return self
        case .geometry:
            return blank(rotationDeg: rotationDeg, chamfer: chamfer)
        case .scaffold:
            return blank(rotationDeg: [0, 0, 0], chamfer: 0)
        }
    }

    /// The part with its shape, measures and place, and a matte surface in one colour.
    private func blank(rotationDeg: [Double], chamfer: Double) -> ForgeScenePart {
        ForgeScenePart(
            name: name, shape: shape, width: width, height: height, length: length, radius: radius,
            position: position, rotationDeg: rotationDeg, colorHex: ForgePass.blankColorHex,
            metalness: 0, roughness: 1, emissiveHex: nil, emissiveIntensity: 0, chamfer: chamfer, opacity: 1
        )
    }
}

extension ForgeSceneSpec {
    /// The scene as it stands at the end of a pass. The camera and the turn are the same in every pass.
    public func at(_ pass: ForgePass) -> ForgeSceneSpec {
        var scene = self
        scene.parts = parts.map { $0.at(pass) }
        return scene
    }
}

extension ForgeAsset {
    /// The 3D scene of the asset at a pass. The last pass is the asset as its controls change it.
    /// The passes before it show the asset as generated.
    public func scene(at pass: ForgePass) -> ForgeSceneSpec? {
        pass == .binding ? tunedScene : scene3d?.at(pass)
    }
}
