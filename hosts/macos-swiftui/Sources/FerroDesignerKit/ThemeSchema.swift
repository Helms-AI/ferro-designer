import Foundation

/// Interpret the field definitions in the pinned release. The schema defines
/// editable fields, alias families, literal patterns, ranges and available bases.
enum ThemeSchema {
    struct Rule: Sendable {
        let kind: ThemeField
        let aliases: Set<String>
        let range: ClosedRange<Int>?
        let pattern: NSRegularExpression?
        let length: ClosedRange<Int>?

        func accepts(_ value: String) -> Bool {
            if let length, !length.contains(value.unicodeScalars.count) { return false }
            let bounds = NSRange(value.startIndex..., in: value)
            return pattern?.firstMatch(in: value, range: bounds)?.range == bounds
        }

        var hint: String {
            if let range { return "Enter a whole number from \(range.lowerBound) to \(range.upperBound)." }
            if let length { return "Enter a font family of up to \(length.upperBound) characters." }
            return "Enter a six-digit hex color."
        }
    }

    private static let definitions: ToolValue? = {
        let bytes = Data(PackageResources.theme_v1_schema_json)
        return (try? JSONDecoder().decode(ToolValue.self, from: bytes))?["$defs"]
    }()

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

    static let fields: [String: Rule] = {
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
            default: return [:]
            }
            func bounds(_ min: String, _ max: String) -> ClosedRange<Int>? {
                guard let lower = literal[min]?.textValue.flatMap(Int.init),
                      let upper = literal[max]?.textValue.flatMap(Int.init), lower <= upper else { return nil }
                return lower...upper
            }
            let pattern = literal["pattern"]?.textValue.flatMap { try? NSRegularExpression(pattern: $0) }
            result[key] = Rule(kind: kind, aliases: Set(refs.compactMap(\.textValue)), range: bounds("minimum", "maximum"),
                               pattern: pattern, length: bounds("minLength", "maxLength"))
        }
        return result
    }()
}
