import Foundation

/// Only these document fields can cross the portable boundary.
enum ThemeField: Equatable {
    case color, radius, space, duration, font

    static let sources: [String: [String]] = [
        "bg_canvas": ["color.canvas"],
        "bg_rail": ["color.rail"],
        "bg_surface": ["color.surface"],
        "bg_elevated": ["color.elevated"],
        "border_row": ["color.border", "color.border.row"],
        "border_subtle": ["color.border.subtle"],
        "border_strong": ["color.border.strong"],
        "text_primary": ["color.text.primary"],
        "text_secondary": ["color.text.secondary"],
        "text_muted": ["color.text.muted"],
        "accent": ["color.accent"],
        "accent_fg": ["color.on.accent", "color.accent.fg"],
        "accent_soft": ["color.accent.soft"],
        "success": ["color.success"],
        "success_soft": ["color.success.soft"],
        "danger": ["color.danger"],
        "danger_soft": ["color.danger.soft"],
        "info": ["color.info"],
        "info_soft": ["color.info.soft"],
        "warning": ["color.warning"],
        "warning_soft": ["color.warning.soft"],
        "reason": ["color.reason"],
        "reason_soft": ["color.reason.soft"],
        "signal": ["color.signal"],
        "signal_node": ["color.signal.node"],
        "signal_soft": ["color.signal.soft"],
        "focus_ring": ["color.focus.ring"],
        "radius_sm": ["radius.sm"],
        "space_xs": ["space.xs", "space.1"],
        "space_sm": ["space.sm", "space.2"],
        "space_md": ["space.md", "space.3"],
        "space_lg": ["space.lg", "space.4", "scale.space.4"],
        "space_xl": ["space.xl", "space.5"],
        "dur_fast_ms": ["duration.fast", "motion.fast"],
        "dur_med_ms": ["duration.med", "duration.base", "motion.med"],
        "dur_slow_ms": ["duration.slow", "motion.slow"],
        "font_sans": ["font.sans"],
        "font_display": ["font.display"],
        "font_mono": ["font.mono"]
    ]

    static func kind(_ key: String) throws -> ThemeField {
        guard sources[key] != nil else { throw ThemeIssue("Unknown theme field.") }
        if key.hasPrefix("space_") { return .space }
        if key.hasPrefix("dur_") { return .duration }
        if key.hasPrefix("font_") { return .font }
        return key == "radius_sm" ? .radius : .color
    }

    static func parse(_ key: String, _ raw: String) throws -> ThemeScalar {
        let kind = try kind(key)
        if raw.hasPrefix("{"), raw.hasSuffix("}") { return .text(raw) }
        switch kind {
        case .color:
            if raw.wholeMatch(of: /#[a-fA-F0-9]{6}/) != nil { return .text(raw.lowercased()) }
        case .font:
            if raw.wholeMatch(of: /[A-Za-z][A-Za-z0-9 -]{0,63}/) != nil, !raw.hasSuffix(" ") { return .text(raw) }
        case .radius, .space, .duration:
            let suffix = kind == .duration ? "ms" : "px"
            let digits = raw.hasSuffix(suffix) ? String(raw.dropLast(2)) : raw
            let limit = kind == .duration ? 5000 : (kind == .radius ? 24 : 128)
            if let number = Int(digits), String(number) == digits, (0...limit).contains(number) { return .integer(number) }
        }
        throw ThemeIssue("Check the value for \(key).")
    }

    func accepts(_ type: String) -> Bool {
        switch self {
        case .color: type == "color"
        case .font: ["fontFamily", "font", "string"].contains(type)
        case .radius: ["dimension", "number", "radius"].contains(type)
        case .space: ["dimension", "number", "spacing"].contains(type)
        case .duration: ["duration", "number"].contains(type)
        }
    }
}

extension DesignSystemModel {
    func portableValues(for mode: ThemeVariant, replacing edits: [String: String]) throws -> [String: ThemeScalar] {
        let entries = Dictionary(grouping: tokens, by: \.name)
        let tables = variantValueTables(mode)
        func raw(_ name: String) -> String? {
            tables.lazy.compactMap { $0[name]?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? entries[name]?.first?.value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var result: [String: ThemeScalar] = [:]
        for key in PortableTheme.editableKeys where edits[key] == nil {
            let kind = try ThemeField.kind(key)
            let candidates = (ThemeField.sources[key] ?? []) + [key]
            guard var source = candidates.first(where: { raw($0) != nil }) else {
                if kind == .font, let family = fontFamilies[String(key.dropFirst(5))] {
                    result[key] = try ThemeField.parse(key, family)
                }
                continue
            }
            var seen = Set<String>()
            while true {
                guard seen.count < 64, seen.insert(source).inserted, let value = raw(source),
                      entries[source].map({ $0.count == 1 && kind.accepts($0[0].dtcgType) }) ?? true
                else { throw ThemeIssue("Check the \(mode.label) source for \(key).") }
                if value.hasPrefix("{"), value.hasSuffix("}") {
                    source = String(value.dropFirst().dropLast())
                    continue
                }
                result[key] = try ThemeField.parse(key, value)
                break
            }
        }
        return result
    }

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
