import Foundation

/// How the viewport shades a 3D asset.
public enum ForgeViewMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case pbr
    case wireframe
    case clay
    case normals

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .pbr: "PBR"
        case .wireframe: "Wireframe"
        case .clay: "Clay"
        case .normals: "Normals"
        }
    }
}

/// A fixed side to look at a 3D asset from.
public enum ForgeCameraPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case iso
    case front
    case top

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .iso: "Iso"
        case .front: "Front"
        case .top: "Top"
        }
    }
}

/// A point or a direction in the asset's space. The asset's middle is at zero.
public struct ForgeVector: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    public var length: Double { (x * x + y * y + z * z).squareRoot() }

    /// The same direction, at `length` from zero.
    func scaled(to length: Double) -> ForgeVector {
        let own = self.length
        guard own > 0 else { return self }
        return ForgeVector(x: x / own * length, y: y / own * length, z: z / own * length)
    }

    /// The first three numbers of a list, or `nil` when the list does not hold three real numbers.
    init?(_ numbers: [Double]) {
        guard numbers.count >= 3, numbers.prefix(3).allSatisfy(\.isFinite) else { return nil }
        self.init(x: numbers[0], y: numbers[1], z: numbers[2])
    }

    static let zero = ForgeVector(x: 0, y: 0, z: 0)
    static let yUp = ForgeVector(x: 0, y: 1, z: 0)
    /// Up for a camera that looks straight down: the back of the asset is at the top of the picture.
    static let backUp = ForgeVector(x: 0, y: 0, z: -1)
}

/// Where the camera stands and which way is up. It always looks at the asset's middle.
public struct ForgeCameraPlacement: Equatable, Sendable {
    public var position: ForgeVector
    public var up: ForgeVector

    public init(position: ForgeVector, up: ForgeVector) {
        self.position = position
        self.up = up
    }
}

/// What the viewport shows of the current 3D asset. None of it changes the asset.
public struct ForgeViewportState: Equatable, Sendable {
    public var viewMode: ForgeViewMode = .pbr
    /// The preset chosen last. `nil` is the asset's own camera.
    public var camera: ForgeCameraPreset?
    /// Goes up with each choice of a preset, so the same preset again moves a camera the person has dragged away.
    public var cameraChoices: Int = 0
    public var turntable: Bool = true
    /// The pass of the asset on show. The last pass is the asset itself; an asset new to the stage starts there.
    public var pass: ForgePass = .binding

    public init() {}
}

/// A part's measures, held to the smallest size that can be drawn.
struct ForgePartSize: Equatable, Sendable {
    static let smallest = 0.02

    let width: Double
    let height: Double
    let length: Double
    let radius: Double
    let chamfer: Double

    init(_ part: ForgeScenePart) {
        width = max(Self.smallest, part.width)
        height = max(Self.smallest, part.height)
        length = max(Self.smallest, part.length)
        radius = max(Self.smallest, part.radius)
        chamfer = max(0, part.chamfer)
    }

    /// The most a box's edges can be rounded: short of half its thinnest side.
    var roundestBoxChamfer: Double { min(width, height, length) * 0.45 }

    /// The rounding of a box's edges, which stops at the most the box allows.
    var boxChamfer: Double { min(chamfer, roundestBoxChamfer) }

    /// Thickness of a torus ring. A torus has no chamfer, so the number sets the ring instead.
    var pipeRadius: Double { max(Self.smallest, min(radius * 0.25, chamfer > 0 ? chamfer : 0.08)) }

    /// A capsule is at least as long as it is thick.
    var capsuleHeight: Double { max(height, radius * 2) }

    /// Distance from the part's own middle to its farthest point.
    func reach(of shape: ForgePrimitiveShape) -> Double {
        switch shape {
        case .box, .pyramid: (width * width + height * height + length * length).squareRoot() / 2
        case .sphere: radius
        case .cylinder, .cone: (radius * radius + height * height / 4).squareRoot()
        case .torus: radius + pipeRadius
        case .capsule: capsuleHeight / 2
        case .plane: (width * width + length * length).squareRoot() / 2
        }
    }
}

extension ForgeSceneSpec {
    /// The camera of an asset that gives none, and the corner the Iso preset looks from.
    static let usualCamera = ForgeVector(x: 4.2, y: 2.8, z: 4.8)
    /// How many radii back the camera stands so that the whole asset is in the picture.
    private static let fittingDistance = 2.2

    /// The stretch along the height as it is drawn: a real number, neither flat nor endless.
    public var drawnHeightScale: Double {
        heightScale.isFinite ? min(max(heightScale, 0.1), 10) : 1
    }

    /// Radius of a ball around the asset's middle that holds every part, also when the asset is stretched.
    public var boundingRadius: Double {
        let stretch = drawnHeightScale
        let reaches = parts.map { part in
            let place = ForgeVector(part.position) ?? .zero
            let stretched = ForgeVector(x: place.x, y: place.y * stretch, z: place.z)
            return stretched.length + ForgePartSize(part).reach(of: part.shape) * max(1, stretch)
        }
        return max(0.5, reaches.max() ?? 0)
    }

    private var ownCamera: ForgeVector {
        guard let given = ForgeVector(cameraPosition), given.length > 0.01 else { return Self.usualCamera }
        return given
    }

    /// Which way is up for a camera at `position`: the height, or the back when it looks straight down.
    private static func up(for position: ForgeVector) -> ForgeVector {
        abs(position.x) < 0.001 && abs(position.z) < 0.001 ? .backUp : .yUp
    }

    /// Where the camera stands so that the asset fills a small picture: on the line of the asset's
    /// own camera, as near as holds the whole asset.
    public var closeUpCamera: ForgeCameraPlacement {
        let position = ownCamera.scaled(to: boundingRadius * Self.fittingDistance)
        return ForgeCameraPlacement(position: position, up: Self.up(for: position))
    }

    /// Where the camera stands for a preset, or for the asset's own camera when there is none.
    public func cameraPlacement(_ preset: ForgeCameraPreset?) -> ForgeCameraPlacement {
        let own = ownCamera
        guard let preset else {
            return ForgeCameraPlacement(position: own, up: Self.up(for: own))
        }
        let distance = max(own.length, boundingRadius * Self.fittingDistance)
        switch preset {
        case .iso:
            return ForgeCameraPlacement(position: Self.usualCamera.scaled(to: distance), up: .yUp)
        case .front:
            return ForgeCameraPlacement(position: ForgeVector(x: 0, y: 0, z: distance), up: .yUp)
        case .top:
            return ForgeCameraPlacement(position: ForgeVector(x: 0, y: distance, z: 0), up: .backUp)
        }
    }
}
