import Foundation

/// Stored values that an exported theme does not hold, and why.
public struct ThemeOmission: Equatable, Sendable {
    public enum Reason: Hashable, Sendable {
        /// The value is the one Designer gives every new system, so nobody chose it.
        case startingValue
        case noField
        /// A token with a higher priority sets the same field to another colour.
        case replaced(by: String, field: String)
        case tooManyChartColors
        /// A sequential or diverging range that does not have five colours.
        case wrongChartColorCount
        /// A shadow token, which also holds a size and a place.
        case wholeShadow
        /// The shared engine refused the style file that holds the value.
        case styleRefused(String)
        case unusable(value: String, hint: String)

        public var text: String {
            switch self {
            case .startingValue:
                "still Designer's starting values, so the theme keeps the look of its base. Change them in the design system to export them."
            case .noField:
                "a Ferro theme and its style file have no field for this."
            case let .replaced(name, field):
                "\(name) sets \(field) instead."
            case .tooManyChartColors:
                "a Ferro theme holds eight chart colors."
            case .wrongChartColorCount:
                "a style file holds exactly five colors for each range."
            case .wholeShadow:
                "a style file holds one shadow color and one strength. Add tokens named color.shadow and shadow.strength."
            case let .styleRefused(reason):
                "the theme engine refused the style file, so it is left out. \(reason)"
            case let .unusable(value, hint):
                "the theme cannot hold “\(value)”. \(hint)"
            }
        }
    }

    /// Token names, or the name of a section such as "focus ring color".
    public let names: [String]
    public let reason: Reason
    public let variants: [ThemeVariant]

    public var text: String {
        "\(names.joined(separator: ", ")) (\(variants.map(\.label).joined(separator: ", "))): \(reason.text)"
    }

    /// One entry for each reason. Names with the same reason in the same variants stand together.
    static func merging(_ found: [ThemeVariant: [ThemeMapping.Omission]]) -> [ThemeOmission] {
        var order: [ThemeMapping.Omission] = []
        var modes: [ThemeMapping.Omission: [ThemeVariant]] = [:]
        for mode in ThemeVariant.allCases {
            for item in found[mode] ?? [] {
                if modes[item] == nil { order.append(item) }
                modes[item, default: []].append(mode)
            }
        }
        var result: [ThemeOmission] = []
        for item in order {
            let variants = modes[item] ?? []
            if let index = result.firstIndex(where: { $0.reason == item.reason && $0.variants == variants }) {
                result[index] = ThemeOmission(names: result[index].names + [item.name], reason: item.reason, variants: variants)
            } else {
                result.append(ThemeOmission(names: [item.name], reason: item.reason, variants: variants))
            }
        }
        return result
    }
}
