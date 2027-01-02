import Foundation

/// Reads the values of a design system as the values of a style file. A value that has no exact counterpart is nil:
/// nothing is rounded or moved into range.
enum ThemeStyleLiteral {
    static func scalar(_ text: String, for key: String) -> ThemeScalar? {
        guard let rule = ThemeSchema.styleFields[key] else { return nil }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let literal: String?
        switch rule.kind {
        case .integer: literal = (rule.isPercent ? percentage(value, rule, isStroke: key == "icon_stroke_percent") : pixelCount(value))
        case .curve: literal = curve(value)
        case .choice: literal = key == "heading_tracking" ? tracking[value] ?? value : value
        case .color, .font, .weight: literal = value
        }
        return literal.flatMap { try? ThemeField.parse(key, $0) }
    }

    static func pixels(_ value: Double) -> String { "\(plain(value))px" }

    /// 0.42 as "42%".
    static func percent(_ share: Double) -> String { "\(plain(share * 100))%" }

    /// The letter spacings that the three choices stand for in CSS.
    private static let tracking = ["-0.02em": "tight", "0": "normal", "0em": "normal", "0px": "normal", "0.04em": "wide"]

    /// Without the noise of binary fractions, and without ".0".
    private static func plain(_ value: Double) -> String {
        let rounded = (value * 1_000_000).rounded() / 1_000_000
        return rounded == rounded.rounded() && abs(rounded) < 1_000_000 ? String(Int(rounded)) : String(rounded)
    }

    private static func pixelCount(_ value: String) -> String? {
        Double(value.hasSuffix("px") ? String(value.dropLast(2)) : value).map(plain)
    }

    /// "42%", "0.42" or "42". An icon stroke can also be in pixels, where 1 pixel is 100 percent.
    private static func percentage(_ value: String, _ rule: ThemeSchema.Rule, isStroke: Bool) -> String? {
        if value.hasSuffix("%") { return Double(value.dropLast()).map(plain) }
        if isStroke, value.hasSuffix("px") { return Double(value.dropLast(2)).map { plain($0 * 100) } }
        guard let number = Double(value) else { return nil }
        // A whole number in range is already a percentage. Any other one is a share, such as an opacity or a line height.
        let isPercentage = Int(value).map { rule.range?.contains($0) == true } ?? false
        return plain(isPercentage ? number : number * 100)
    }

    /// Design token files write a curve as four numbers in brackets.
    private static func curve(_ value: String) -> String {
        guard value.hasPrefix("["), value.hasSuffix("]") else { return value }
        let numbers = value.dropFirst().dropLast().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        return "cubic-bezier(\(numbers.joined(separator: ", ")))"
    }
}
