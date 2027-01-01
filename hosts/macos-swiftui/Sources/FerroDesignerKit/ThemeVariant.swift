import Foundation

/// One set of colours that a design system is shown, checked and exported in.
public enum ThemeVariant: String, CaseIterable, Codable, Sendable, Identifiable {
    case dark
    case light
    /// Stronger colours on a black canvas. A system has this variant only when it holds values for it.
    case highContrast = "high-contrast"

    public var id: String { rawValue }

    public init(lightMode: Bool) {
        self = lightMode ? .light : .dark
    }

    /// The name in a picker.
    public var label: String {
        switch self {
        case .dark: "Dark"
        case .light: "Light"
        case .highContrast: "High contrast"
        }
    }
}

/// How derived colours meet the colours a design system already has.
public enum DerivedColorAdoption: Sendable {
    /// The derived colours become the only colours of the system.
    case replacingColors
    /// The derived colours replace the tokens of the same name. Every other colour stays.
    case keepingOtherColors
}

public extension DesignSystemModel {
    /// Whether the system holds values for the high-contrast variant.
    var hasHighContrastColors: Bool { !highContrastTokenOverrides.isEmpty }

    /// The variants this system can be shown in: dark and light, and high contrast when it holds values for it.
    var themeVariants: [ThemeVariant] {
        hasHighContrastColors ? [.dark, .light, .highContrast] : [.dark, .light]
    }

    /// Stores the dark, light and high-contrast colours derived from one brand colour.
    ///
    /// Every place that derives colours stores them here, so no place keeps two sets and drops the third.
    /// - Parameter usage: the note each derived token carries.
    mutating func adoptDerivedColors(_ twins: DerivedThemeTwins, _ adoption: DerivedColorAdoption, usage: String = "") {
        // The colours a preview strip shows come first.
        let leading = ["color.canvas", "color.surface", "color.elevated", "color.accent", "color.text.primary"]
        let names = leading.filter { twins.dark[$0] != nil } + twins.dark.keys.filter { !leading.contains($0) }.sorted()
        let derived = names.compactMap { name in
            twins.dark[name].map { hex in
                DesignToken(
                    tier: .semantic, name: name, dtcgType: "color", value: hex, usage: usage,
                    cssVar: "--\(name.replacingOccurrences(of: ".", with: "-"))", group: "semantic"
                )
            }
        }

        switch adoption {
        case .replacingColors:
            tokens.removeAll { $0.dtcgType == "color" || $0.name.hasPrefix("color.") || $0.name.hasPrefix("palette.") }
            tokens = derived + tokens
            darkTokenOverrides = twins.dark
            lightTokenOverrides = twins.light
            highContrastTokenOverrides = twins.highContrast
        case .keepingOtherColors:
            for token in derived {
                if let existing = tokens.firstIndex(where: { $0.name == token.name }) {
                    tokens[existing] = token
                } else {
                    tokens.append(token)
                }
            }
            darkTokenOverrides.merge(twins.dark) { _, new in new }
            lightTokenOverrides.merge(twins.light) { _, new in new }
            highContrastTokenOverrides.merge(twins.highContrast) { _, new in new }
        }
    }

    /// Removes a token and the value every variant holds for it.
    mutating func removeToken(named name: String) {
        tokens.removeAll { $0.name == name }
        lightTokenOverrides[name] = nil
        darkTokenOverrides[name] = nil
        lightShadowOverrides[name] = nil
        highContrastTokenOverrides[name] = nil
    }
}

extension DesignSystemModel {
    /// The tables a variant reads a token's own value from, first match first. The token list comes after them,
    /// so a token without a high-contrast value keeps its dark value.
    func variantValueTables(_ variant: ThemeVariant) -> [[String: String]] {
        switch variant {
        case .dark: [darkTokenOverrides]
        case .light: [lightTokenOverrides, lightShadowOverrides]
        case .highContrast: [highContrastTokenOverrides, darkTokenOverrides]
        }
    }
}
