import Foundation

/// Interpret the field definitions in the pinned release. The two schemas define the editable
/// fields of a theme and of its style, alias families, literal patterns, ranges and available bases.
enum ThemeSchema {
    struct Rule: Sendable {
        let kind: ThemeField
        let aliases: Set<String>
        let range: ClosedRange<Int>?
        let pattern: NSRegularExpression?
        let length: ClosedRange<Int>?
        /// A number is a multiple of this.
        let step: Int
        let choices: [String]
        /// A whole percentage, such as an opacity.
        let isPercent: Bool

        func accepts(_ value: String) -> Bool {
            if kind == .choice { return choices.contains(value) }
            if let length, !length.contains(value.unicodeScalars.count) { return false }
            let bounds = NSRange(value.startIndex..., in: value)
            return pattern?.firstMatch(in: value, range: bounds)?.range == bounds
        }

        var hint: String {
            if let range {
                let unit = isPercent ? "percentage" : "number"
                return "Enter a whole \(unit) from \(range.lowerBound) to \(range.upperBound)\(step > 1 ? ", in steps of \(step)" : "")."
            }
            if kind == .choice { return "Choose \(choices.formatted(.list(type: .or).locale(Locale(identifier: "en_US"))))." }
            if kind == .curve { return "Enter a curve like cubic-bezier(0.2, 0, 0, 1)." }
            if let length { return "Enter a font family of up to \(length.upperBound) characters." }
            return "Enter a six-digit hex color."
        }
    }

    private static let definitions = definitions(in: PackageResources.theme_v1_schema_json)
    private static let styleDefinitions = definitions(in: PackageResources.theme_style_v1_schema_json)

    private static func definitions(in bytes: [UInt8]) -> ToolValue? {
        (try? JSONDecoder().decode(ToolValue.self, from: Data(bytes)))?["$defs"]
    }

    static let bases: [ThemeVariant: [ThemePaletteID]] = {
        var result: [ThemeVariant: [ThemePaletteID]] = [:]
        for alternative in definitions?["variant"]?["oneOf"]?.arrayValue ?? [] {
            guard let properties = alternative["properties"],
                  let mode = properties["mode"]?["const"]?.textValue.flatMap(ThemeVariant.init(rawValue:)),
                  let bases = properties["base"]?["enum"]?.arrayValue else { return [:] }
            result[mode] = bases.compactMap { $0.textValue.flatMap(ThemePaletteID.init(rawValue:)) }
        }
        return result
    }()

    /// The fields of a theme file.
    static let fields = rules(in: definitions)
    /// The fields of a style file. No field is in both.
    static let styleFields = rules(in: styleDefinitions)

    static func rule(_ key: String) -> Rule? { fields[key] ?? styleFields[key] }

    /// The fields of a style file, in the order of the schema.
    static let styleOrder: [String] = {
        let text = String(decoding: PackageResources.theme_style_v1_schema_json, as: UTF8.self)
        func place(_ key: String) -> String.Index { text.range(of: "\"\(key)\":")?.lowerBound ?? text.endIndex }
        return styleFields.keys.map { ($0, place($0)) }.sorted { ($0.1, $0.0) < ($1.1, $1.0) }.map(\.0)
    }()

    private static func rules(in definitions: ToolValue?) -> [String: Rule] {
        guard case let .object(fields) = definitions?["tokens"]?["properties"] else { return [:] }
        var result: [String: Rule] = [:]
        for (key, value) in fields {
            guard let choices = value["oneOf"]?.arrayValue, let literal = choices.first,
                  let family = choices.last?["$ref"]?.textValue?.split(separator: "/").last,
                  let refs = definitions?[String(family)]?["enum"]?.arrayValue else { return [:] }
            let kind: ThemeField
            switch family {
            case "colorAlias": kind = .color
            case "fontAlias": kind = .font
            case "integerAlias": kind = .integer
            case "weightAlias": kind = .weight
            case "curveAlias": kind = .curve
            case "choiceAlias": kind = .choice
            default: return [:]
            }
            func bounds(_ min: String, _ max: String) -> ClosedRange<Int>? {
                guard let lower = literal[min]?.textValue.flatMap(Int.init),
                      let upper = literal[max]?.textValue.flatMap(Int.init), lower <= upper else { return nil }
                return lower...upper
            }
            let pattern = literal["pattern"]?.textValue.flatMap { try? NSRegularExpression(pattern: $0) }
            result[key] = Rule(kind: kind, aliases: Set(refs.compactMap(\.textValue)), range: bounds("minimum", "maximum"),
                               pattern: pattern, length: bounds("minLength", "maxLength"),
                               step: literal["multipleOf"]?.textValue.flatMap(Int.init) ?? 1,
                               choices: literal["enum"]?.arrayValue?.compactMap(\.textValue) ?? [],
                               isPercent: key.hasSuffix("_percent") || key == "shadow_strength")
        }
        return result
    }
}
