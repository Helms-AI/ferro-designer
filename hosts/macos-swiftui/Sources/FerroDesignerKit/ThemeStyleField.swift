import Foundation

/// The groups of the style file, as its reference lists them.
public enum ThemeStyleGroup: String, CaseIterable, Identifiable, Sendable {
    case shadow = "Shadow", overlay = "Overlay", scrim = "Scrim", corners = "Corners", borders = "Borders", focus = "Focus"
    case typeSizes = "Type sizes", typeWeights = "Type weights", lineHeight = "Line height", letterSpacing = "Letter spacing"
    case icons = "Icons", disabled = "Disabled", press = "Press", motion = "Motion", interaction = "Interaction"
    case dataRanges = "Data ranges", code = "Code", changes = "Changes", terminal = "Terminal"
    /// A token of a newer schema that no group claims. It must not disappear from the editor.
    case other = "Other"

    public var id: String { rawValue }
    public var title: String { rawValue }
    public var fields: [ThemeStyleField] { ThemeStyleField.all.filter { $0.group == self } }

    init(key: String) {
        // The endings come first: "code_size_px" is a type size, not a code color.
        let endings: [(String, ThemeStyleGroup)] = [
            ("_size_px", .typeSizes), ("_weight", .typeWeights), ("_line_height_percent", .lineHeight), ("_tracking", .letterSpacing)
        ]
        let beginnings: [(String, ThemeStyleGroup)] = [
            ("shadow_", .shadow), ("overlay_", .overlay), ("scrim_", .scrim), ("radius_", .corners), ("border_", .borders),
            ("focus_", .focus), ("icon_", .icons), ("disabled_", .disabled), ("press_", .press), ("motion_", .motion),
            ("hover_", .interaction), ("pressed_", .interaction), ("selected_", .interaction), ("link", .interaction),
            ("chart_", .dataRanges), ("code_", .code), ("diff_", .changes), ("terminal_", .terminal)
        ]
        self = endings.first { key.hasSuffix($0.0) }?.1 ?? beginnings.first { key.hasPrefix($0.0) }?.1 ?? .other
    }
}

/// One token of the style file as an editor shows it. Everything comes from the schema and the token's own name.
public struct ThemeStyleField: Identifiable, Equatable, Sendable {
    public enum Control: Equatable, Sendable {
        case color
        case number(ClosedRange<Int>, step: Int)
        case choice([String])
        case curve
    }

    public let key: String
    public let label: String
    public let unit: String
    public let group: ThemeStyleGroup
    public let control: Control
    public var id: String { key }
    public var hint: String { PortableTheme.hint(for: key) }

    /// In the order of the schema, which goes from small to large. The sizes of text are in alphabetical order there and here.
    public static let all: [ThemeStyleField] = ThemeSchema.styleOrder.compactMap(ThemeStyleField.init)

    private init?(key: String) {
        guard let rule = ThemeSchema.styleFields[key] else { return nil }
        self.key = key
        group = ThemeStyleGroup(key: key)
        switch rule.kind {
        case .integer, .weight:
            guard let range = rule.range else { return nil }
            control = .number(range, step: rule.step)
        case .choice: control = .choice(rule.choices)
        case .curve: control = .curve
        case .color, .font: control = .color
        }
        unit = rule.isPercent ? "%" : rule.kind == .integer ? "px" : ""
        label = Self.label(key, group)
    }

    private static func label(_ key: String, _ group: ThemeStyleGroup) -> String {
        if group == .corners {
            let sizes = ["md": "Medium", "lg": "Large", "xl": "Extra large"]
            return "\(sizes[String(key.dropFirst(7))] ?? String(key.dropFirst(7))) radius"
        }
        let words = ["bg": "background", "fg": "text", "px": "", "percent": "", "ansi": "", "chart": "", "diff": ""]
        let text = key.split(separator: "_").map { words[String($0)] ?? String($0) }.filter { !$0.isEmpty }.joined(separator: " ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// The value of one style token in a draft.
public struct ThemeStyleValue: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        case draft
        /// The token or section of the design system that sets it.
        case system(String)
        /// No value, so the theme's own look.
        case theme
    }

    /// The value as the file holds it. Empty without one.
    public let text: String
    public let source: Source
    /// The value an app would use, with references followed. Nil while the theme or the style is refused.
    public let shown: String?
}

/// The style of one variant while a person edits it.
public struct ThemeStyleReview: Equatable, Sendable {
    /// By token key. Every token is there.
    public let values: [String: ThemeStyleValue]
    /// The engine's reason when it refuses the style of this variant.
    public let refusal: String?
}

public extension ThemeDraft {
    /// Every style token of one variant, for an editor. It works before the draft has a name.
    func styleReview(for mode: ThemeVariant, from system: DesignSystemModel) -> ThemeStyleReview {
        let changes = edits[mode] ?? [:]
        let mapping = isImported ? nil : try? system.themeMapping(for: mode, replacing: Set(changes.keys))
        var sample = self
        sample.id = "draft"
        sample.name = "Draft"
        sample.version = "1.0.0"
        sample.bases = bases.filter { $0.key == mode }
        let export = try? sample.export(from: system)
        let resolved = export.flatMap { try? $0.package.styleSnapshot(mode, style: $0.style?.data ?? Data()) }?.tokens
        let values = Dictionary(uniqueKeysWithValues: ThemeStyleField.all.map { field in
            let source: ThemeStyleValue.Source
            let text: String
            if let change = changes[field.key] {
                (text, source) = (change, .draft)
            } else if let value = mapping?.values[field.key] {
                (text, source) = (value.string, .system(mapping?.origins[field.key] ?? field.key))
            } else {
                (text, source) = ("", .theme)
            }
            // A refused style shows the theme's own look, which is not what this value would give.
            let isLost = export?.style == nil && source != .theme
            return (field.key, ThemeStyleValue(text: text, source: source, shown: isLost ? nil : resolved?[field.key]?.string))
        })
        return ThemeStyleReview(values: values, refusal: export?.styleRefusal)
    }
}
