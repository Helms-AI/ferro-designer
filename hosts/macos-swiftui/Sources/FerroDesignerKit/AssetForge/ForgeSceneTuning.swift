import Foundation

/// One measure of a generated 3D asset that a person changes without asking a model again.
public enum ForgeTuningControl: String, Codable, CaseIterable, Identifiable, Sendable {
    /// How tall the whole asset stands: 1 is as generated, 2 is twice as tall.
    case profileHeight = "profile_height"
    /// The edges of every box part: -1 is crisp, 0 is as generated, 1 is as round as the part allows.
    case chamfer
    /// The glow of every part that has a glow colour: -1 is dark, 0 is as generated, 1 is the brightest.
    case seamGlow = "seam_glow"
    /// How far the parts stand apart: 0 is as generated, 1 is fully apart.
    case explodeLayers = "explode_layers"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .profileHeight: "Profile Height"
        case .chamfer: "Chamfer"
        case .seamGlow: "Seam Glow"
        case .explodeLayers: "Explode Layers"
        }
    }

    /// The values the control takes.
    public var range: ClosedRange<Double> {
        switch self {
        case .profileHeight: 0.5...2
        case .chamfer, .seamGlow: -1...1
        case .explodeLayers: 0...1
        }
    }

    /// The value that leaves the asset as it was generated.
    public var neutral: Double {
        switch self {
        case .profileHeight: 1
        case .chamfer, .seamGlow, .explodeLayers: 0
        }
    }

    /// Whether the control moves to both sides of "as generated". Its values then read with a sign.
    private var isSigned: Bool { range.lowerBound < 0 }

    /// A value as a person reads it: a percentage, with a sign where the control goes both ways.
    public func valueLabel(_ value: Double) -> String {
        let percent = Int((value * 100).rounded())
        guard isSigned, percent != 0 else { return "\(percent)%" }
        return percent > 0 ? "+\(percent)%" : "\u{2212}\(-percent)%"
    }

    /// A value held to the range. A value that is no number is the neutral value.
    func held(_ value: Double) -> Double {
        guard value.isFinite else { return neutral }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

/// The values of the four controls for one asset.
public struct ForgeSceneTuning: Codable, Equatable, Sendable {
    /// The strongest glow Seam Glow gives a part.
    static let brightestGlow = 2.0
    /// How many times farther from the middle a part stands when Explode Layers is at its full value.
    static let fullSpread = 2.5

    private var profileHeight = ForgeTuningControl.profileHeight.neutral
    private var chamfer = ForgeTuningControl.chamfer.neutral
    private var seamGlow = ForgeTuningControl.seamGlow.neutral
    private var explodeLayers = ForgeTuningControl.explodeLayers.neutral

    /// Every control at the value that leaves the asset as generated.
    public static let neutral = ForgeSceneTuning()

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case profileHeight, chamfer, seamGlow, explodeLayers
    }

    private static func key(_ control: ForgeTuningControl) -> CodingKeys {
        switch control {
        case .profileHeight: .profileHeight
        case .chamfer: .chamfer
        case .seamGlow: .seamGlow
        case .explodeLayers: .explodeLayers
        }
    }

    /// Reads a saved tuning. A missing value is neutral, and a value outside its range stops at the end of it.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        for control in ForgeTuningControl.allCases {
            if let saved = try values.decodeIfPresent(Double.self, forKey: Self.key(control)) { self[control] = saved }
        }
    }

    /// The value of one control. A new value is held to the control's range.
    public subscript(control: ForgeTuningControl) -> Double {
        get {
            switch control {
            case .profileHeight: profileHeight
            case .chamfer: chamfer
            case .seamGlow: seamGlow
            case .explodeLayers: explodeLayers
            }
        }
        set {
            let held = control.held(newValue)
            switch control {
            case .profileHeight: profileHeight = held
            case .chamfer: chamfer = held
            case .seamGlow: seamGlow = held
            case .explodeLayers: explodeLayers = held
            }
        }
    }

    public var isNeutral: Bool { self == .neutral }

    /// The scene as the controls change it. The generated scene stays as it is.
    public func applied(to scene: ForgeSceneSpec) -> ForgeSceneSpec {
        var tuned = scene
        tuned.heightScale = scene.heightScale * profileHeight
        if chamfer != 0 { tuned.parts = tuned.parts.map(chamfered) }
        if seamGlow != 0 { tuned.parts = tuned.parts.map(glowing) }
        if explodeLayers != 0 { tuned.parts = Self.spread(tuned.parts, by: 1 + explodeLayers * (Self.fullSpread - 1)) }
        return tuned
    }

    /// Moves a number towards `low` for a negative amount and towards `high` for a positive one.
    private static func moved(_ own: Double, by amount: Double, low: Double, high: Double) -> Double {
        amount < 0 ? own + amount * (own - low) : own + amount * (max(own, high) - own)
    }

    /// Only a box has edges to round. Another shape keeps its number: for a ring it sets the thickness.
    private func chamfered(_ part: ForgeScenePart) -> ForgeScenePart {
        guard part.shape == .box else { return part }
        let size = ForgePartSize(part)
        var rounded = part
        rounded.chamfer = Self.moved(size.boxChamfer, by: chamfer, low: 0, high: size.roundestBoxChamfer)
        return rounded
    }

    private func glowing(_ part: ForgeScenePart) -> ForgeScenePart {
        guard part.hasGlowColour else { return part }
        var lit = part
        lit.emissiveIntensity = Self.moved(max(0, part.emissiveIntensity), by: seamGlow, low: 0, high: Self.brightestGlow)
        return lit
    }

    /// Moves each part `factor` times as far from the middle of all parts.
    private static func spread(_ parts: [ForgeScenePart], by factor: Double) -> [ForgeScenePart] {
        let places = parts.map { ForgeVector($0.position) ?? .zero }
        guard !places.isEmpty else { return parts }
        let count = Double(places.count)
        let middle = ForgeVector(
            x: places.map(\.x).reduce(0, +) / count, y: places.map(\.y).reduce(0, +) / count, z: places.map(\.z).reduce(0, +) / count
        )
        return zip(parts, places).map { part, place in
            var moved = part
            moved.position = [
                middle.x + (place.x - middle.x) * factor,
                middle.y + (place.y - middle.y) * factor,
                middle.z + (place.z - middle.z) * factor
            ]
            return moved
        }
    }
}

extension ForgeScenePart {
    /// Whether the part names a colour to glow in. Without one, no amount of glow shows.
    var hasGlowColour: Bool { !(emissiveHex ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
}

extension ForgeSceneSpec {
    /// Why a control has nothing to act on in this scene. `nil` when it has.
    public func reasonNotTunable(_ control: ForgeTuningControl) -> String? {
        guard !parts.isEmpty else { return "The asset has no parts" }
        switch control {
        case .profileHeight:
            return nil
        case .chamfer:
            return parts.contains { $0.shape == .box } ? nil : "No box part to round"
        case .seamGlow:
            return parts.contains(where: \.hasGlowColour) ? nil : "No part has a glow colour"
        case .explodeLayers:
            let places = Set(parts.map { ForgeVector($0.position) ?? .zero })
            return places.count > 1 ? nil : "Needs parts in two places"
        }
    }
}

extension ForgeAsset {
    /// The 3D scene as the asset's tuning changes it.
    public var tunedScene: ForgeSceneSpec? {
        guard let scene3d, let tuning else { return scene3d }
        return tuning.applied(to: scene3d)
    }

    /// The asset with its tuning worked into the scene: what a file of it holds.
    public var asShown: ForgeAsset {
        guard tuning != nil else { return self }
        var shown = self
        shown.scene3d = tunedScene
        shown.tuning = nil
        return shown
    }
}
