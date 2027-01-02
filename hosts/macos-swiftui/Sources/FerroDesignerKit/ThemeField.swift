import Foundation

/// Only these document fields can cross the portable boundary.
enum ThemeField: Equatable {
    case color, integer, font
    /// Only a style file has these.
    case weight, curve, choice

    static func kind(_ key: String) throws -> ThemeField {
        guard let rule = ThemeSchema.rule(key) else { throw ThemeIssue("Unknown theme field.") }
        return rule.kind
    }

    static func parse(_ key: String, _ raw: String) throws -> ThemeScalar {
        guard let rule = ThemeSchema.rule(key) else { throw ThemeIssue("Unknown theme field.") }
        if rule.aliases.contains(raw) { return .text(raw) }
        switch rule.kind {
        case .color, .font:
            if rule.accepts(raw) { return .text(rule.kind == .color ? raw.lowercased() : raw) }
        case .curve, .choice:
            if rule.accepts(raw) { return .text(raw) }
        case .weight:
            if let number = Int(raw), String(number) == raw, rule.range?.contains(number) == true, number % rule.step == 0 {
                return .integer(number)
            }
        case .integer:
            let suffix = key.hasPrefix("dur_") ? "ms" : "px"
            let digits = raw.hasSuffix(suffix) ? String(raw.dropLast(2)) : raw
            if let number = Int(digits), String(number) == digits, rule.range?.contains(number) == true {
                return .integer(number)
            }
        }
        throw ThemeIssue("Check \(key). \(rule.hint)")
    }

    func accepts(_ type: String, for key: String) -> Bool {
        // Token types of sizes, opacities and curves vary between tools, so for a style the value itself decides.
        if ThemeSchema.styleFields[key] != nil { return (self == .color) == (type == "color") }
        switch self {
        case .weight, .curve, .choice: return false
        case .color: return type == "color"
        case .font: return ["fontFamily", "font", "string"].contains(type)
        case .integer:
            if type == "number" { return true }
            if key.hasPrefix("dur_") { return type == "duration" }
            return type == "dimension" || type == (key.hasPrefix("space_") ? "spacing" : "radius")
        }
    }
}

extension DesignSystemModel {
    /// Render a copy using one explicit variant without rewriting the persisted bundle.
    func exportSnapshot(for mode: ThemeVariant) -> DesignSystemModel {
        var copy = self
        copy.defaultTheme = mode.defaultBase(for: self).rawValue
        for index in copy.tokens.indices {
            let name = copy.tokens[index].name
            if let override = variantValueTables(mode).lazy.compactMap({ $0[name] }).first(where: { !$0.isEmpty }) {
                copy.tokens[index].value = override
            }
        }
        copy.lightTokenOverrides = [:]
        copy.darkTokenOverrides = [:]
        copy.highContrastTokenOverrides = [:]
        copy.lightShadowOverrides = [:]
        return copy
    }
}
