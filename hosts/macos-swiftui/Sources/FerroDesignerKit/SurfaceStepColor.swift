import Foundation

/// One elevation level with the colour it has in one colour mode.
public struct SurfaceStepColor: Identifiable, Equatable, Sendable {
    public let step: SurfaceElevationStep
    /// The colour of the level, as a stylesheet gets it.
    public let value: String
    /// The colour token the level takes its colour from. Nil when the level shows its own stored colour.
    public let token: String?
    /// `value` when it is a hex colour, which is the only kind the app can draw.
    public let drawableHex: String?

    public var id: String { step.id }
}

public extension SurfaceElevationStep {
    /// The colour token that stands for a level. The levels above "Elevated" have none.
    var colorTokenName: String? {
        switch level {
        case 0: "color.canvas"
        case 1: "color.surface"
        case 2: "color.elevated"
        default: nil
        }
    }

    /// The level as Designer gives it to a new system. Nil for a level the author added.
    internal var startingStep: SurfaceElevationStep? { Self.defaults.first { $0.level == level } }
}

extension ThemeVariant {
    /// The colour stored on a level itself. A level stores a light and a dark one only.
    func ownHex(of step: SurfaceElevationStep) -> String {
        self == .light ? step.lightHex : step.darkHex
    }
}

public extension DesignSystemModel {
    /// The elevation levels with the colour each has in one colour mode.
    ///
    /// A level follows the canvas, surface or elevated colour token when the system defines it, so a level never
    /// shows another colour than the token. The Surfaces section and every stylesheet read the levels from here.
    func surfaceStepColors(lightMode: Bool) -> [SurfaceStepColor] {
        surfaceStepColors(variant: ThemeVariant(lightMode: lightMode))
    }

    /// The elevation levels with the colour each has in one variant. A level without a colour token stores a
    /// light and a dark colour only, so it keeps its dark colour in the high-contrast variant.
    func surfaceStepColors(variant: ThemeVariant) -> [SurfaceStepColor] {
        surfaceElevation.map { step in
            if let name = step.colorTokenName, tokens.contains(where: { $0.name == name }) {
                let resolved = resolvedTokenValue(named: name, variant: variant, fallback: "")
                    .replacingOccurrences(of: "{", with: "")
                    .replacingOccurrences(of: "}", with: "")
                if !resolved.isEmpty {
                    return SurfaceStepColor(
                        step: step, value: resolved, token: name, drawableHex: Self.normalizeHexColor(resolved)
                    )
                }
            }
            let own = variant.ownHex(of: step)
            return SurfaceStepColor(step: step, value: own, token: nil, drawableHex: Self.normalizeHexColor(own))
        }
    }
}
