import Foundation

/// The WCAG level that a contrast ratio reaches for body text.
///
/// Every screen that names a level or prints a ratio takes it from here, so a tag cannot say more than its score.
public enum ContrastLevel: Equatable, Sendable {
    /// 7.0:1 or more.
    case aaa
    /// 4.5:1 or more, and less than 7.0:1.
    case aa
    /// Less than 4.5:1.
    case below

    public static let aaRatio = 4.5
    public static let aaaRatio = 7.0

    public init(ratio: Double) {
        if ratio >= Self.aaaRatio {
            self = .aaa
        } else if ratio >= Self.aaRatio {
            self = .aa
        } else {
            self = .below
        }
    }

    /// The short name: "AAA", "AA" or "Below AA".
    public var name: String {
        switch self {
        case .aaa: "AAA"
        case .aa: "AA"
        case .below: "Below AA"
        }
    }

    public var meetsAA: Bool { self != .below }

    /// A ratio as text, for example "6.9:1".
    ///
    /// The number is cut after the last decimal and never rounded up. 6.96 reads "6.9:1", because "7.0:1" would
    /// show a level that the ratio does not reach.
    public static func ratioText(_ ratio: Double, decimals: Int = 1) -> String {
        let places = max(0, decimals)
        guard ratio.isFinite, ratio > 0 else { return String(format: "%.\(places)f:1", 0.0) }
        let scale = pow(10.0, Double(places))
        var cut = (ratio * scale).rounded(.down) / scale
        if cut > ratio { cut -= 1 / scale }
        return String(format: "%.\(places)f:1", cut)
    }

    /// An APCA score as text, for example "Lc 59". The number is cut toward zero for the same reason.
    /// - Parameter signed: keep the sign, which says whether the text is darker or lighter than its background.
    public static func lcText(_ lc: Double, signed: Bool = false) -> String {
        guard lc.isFinite else { return "Lc 0" }
        let cut = Int(lc.rounded(.towardZero))
        if !signed || cut == 0 { return "Lc \(abs(cut))" }
        return cut > 0 ? "Lc +\(cut)" : "Lc \(cut)"
    }
}

/// Where the colour pairs of a design system stand, graded from the pair that scores lowest.
///
/// One strong pair, such as the main text on the canvas, does not grade the whole system.
public struct ContrastStanding: Equatable, Sendable {
    public enum Grade: Equatable, Sendable {
        /// The system has no pair of colours that the audit knows.
        case notAudited
        /// At least one pair misses the contrast floors of the project.
        case failing(passing: Int, total: Int)
        /// Every pair meets the floors. The level is the one that the lowest pair reaches.
        case passing(ContrastLevel)
    }

    public let grade: Grade
    /// The audited pair with the lowest WCAG ratio.
    public let lowest: ContrastPairAudit?
    /// Among the pairs that miss a floor, the one with the lowest WCAG ratio.
    public let weakestFailing: ContrastPairAudit?

    public init(audits: [ContrastPairAudit]) {
        func lowestRatio(_ pairs: [ContrastPairAudit]) -> ContrastPairAudit? {
            pairs.min { $0.wcagRatio < $1.wcagRatio }
        }
        let failing = audits.filter { !$0.passesWCAG || !$0.passesAPCA }
        let lowest = lowestRatio(audits)
        self.lowest = lowest
        weakestFailing = lowestRatio(failing)
        guard let lowest else {
            grade = .notAudited
            return
        }
        grade = failing.isEmpty
            ? .passing(ContrastLevel(ratio: lowest.wcagRatio))
            : .failing(passing: audits.count - failing.count, total: audits.count)
    }

    /// The standing of a design system in one colour mode, from its contrast audit.
    public init(designSystem: DesignSystemModel, lightMode: Bool) {
        self.init(designSystem: designSystem, variant: ThemeVariant(lightMode: lightMode))
    }

    /// The standing of a design system in one variant, from its contrast audit.
    public init(designSystem: DesignSystemModel, variant: ThemeVariant) {
        self.init(audits: ColorScience.auditContrastMatrix(for: designSystem, variant: variant))
    }

    /// The words for a tag.
    public var label: String {
        switch grade {
        case .notAudited: "Contrast not audited"
        case let .failing(passing, total): "\(passing) of \(total) pairs pass"
        case .passing(.below): "Below WCAG AA"
        case let .passing(level): "WCAG \(level.name)"
        }
    }

    /// The pair behind the grade, or what the audit needs. A failing grade names a pair that misses a floor.
    public var detail: String {
        guard let lowest else {
            return "Add colour tokens such as color.text.primary and color.canvas to audit contrast."
        }
        if case let .failing(passing, total) = grade, let weakest = weakestFailing {
            let missing = total - passing
            let count = missing == 1 ? "1 pair misses" : "\(missing) pairs miss"
            let scores = "\(ContrastLevel.ratioText(weakest.wcagRatio)) and \(ContrastLevel.lcText(weakest.apcaLc))"
            return "\(count) a contrast floor of this design system. "
                + "Weakest: \(weakest.foregroundToken) on \(weakest.backgroundToken), \(scores)."
        }
        let ratio = ContrastLevel.ratioText(lowest.wcagRatio)
        return "Lowest pair: \(lowest.foregroundToken) on \(lowest.backgroundToken), \(ratio)."
    }

    public var isAudited: Bool { grade != .notAudited }

    /// Whether every pair meets the floors of the project and the lowest pair reaches WCAG AA.
    public var meetsTarget: Bool {
        if case let .passing(level) = grade { return level.meetsAA }
        return false
    }
}

public extension DesignSystemModel {
    /// The WCAG ratio of a colour token against the background it is read on: the accent for a colour that sits
    /// on the accent, the canvas for every other colour.
    ///
    /// The colours are the ones the contrast audit uses. The answer is nil when either colour is missing or is
    /// not a hex colour.
    func contrastOnItsBackground(tokenNamed name: String, lightMode: Bool) -> Double? {
        contrastOnItsBackground(tokenNamed: name, variant: ThemeVariant(lightMode: lightMode))
    }

    /// The same ratio with the colours of one variant.
    func contrastOnItsBackground(tokenNamed name: String, variant: ThemeVariant) -> Double? {
        let lower = name.lowercased()
        let sitsOnAccent = ["on.accent", "on-accent", "accent.fg", "accent-fg", "primary.fg"].contains { lower.contains($0) }
        let foreground = resolvedColorHex(named: name, variant: variant, fallback: "")
        let background = resolvedColorHex(
            named: sitsOnAccent ? "color.accent" : "color.canvas", variant: variant, fallback: ""
        )
        guard !foreground.isEmpty, !background.isEmpty else { return nil }
        return PaletteRGB.wcagContrastRatio(PaletteRGB(hex: foreground), PaletteRGB(hex: background))
    }
}
