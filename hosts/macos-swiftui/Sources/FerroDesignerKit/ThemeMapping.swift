import Foundation

/// The token names that set one theme field, in the order Designer looks for them.
///
/// `src/bundle_palette.ferro` has the same names for the contrast audit. `ThemeMappingTests` compares the two.
struct ThemeFieldNames: Equatable, Sendable {
    /// Names that mean exactly this field.
    let own: [String]
    /// Broader names that fill the field only when no name of its own is there.
    let standIns: [String]

    init(_ own: [String], standIns: [String] = []) {
        self.own = own
        self.standIns = standIns
    }

    static let table: [String: ThemeFieldNames] = [
        "bg_canvas": .init(["color.canvas"]),
        "bg_rail": .init(["color.rail"]),
        "bg_surface": .init(["color.surface"]),
        "bg_elevated": .init(["color.elevated"]),
        "border_row": .init(["color.border", "color.border.row"]),
        "border_subtle": .init(["color.border.subtle"], standIns: ["color.border"]),
        "border_strong": .init(["color.border.strong"], standIns: ["color.border"]),
        "text_primary": .init(["color.text.primary"], standIns: ["color.ink"]),
        "text_secondary": .init(["color.text.secondary"], standIns: ["color.ink.muted"]),
        "text_muted": .init(["color.text.muted"], standIns: ["color.ink.muted"]),
        "accent": .init(["color.accent"]),
        "accent_fg": .init(["color.on.accent", "color.accent.fg"]),
        "accent_soft": .init(["color.accent.soft"]),
        "success": .init(["color.success"]),
        "success_soft": .init(["color.success.soft"]),
        "danger": .init(["color.danger"]),
        "danger_soft": .init(["color.danger.soft"]),
        "info": .init(["color.info"]),
        "info_soft": .init(["color.info.soft"]),
        "warning": .init(["color.warning"]),
        "warning_soft": .init(["color.warning.soft"]),
        "reason": .init(["color.reason"]),
        "reason_soft": .init(["color.reason.soft"]),
        "signal": .init(["color.signal"]),
        "signal_node": .init(["color.signal.node"]),
        "signal_soft": .init(["color.signal.soft"]),
        "focus_ring": .init(["color.focus.ring"]),
        "radius_sm": .init(["radius.sm"]),
        "space_xs": .init(["space.xs", "space.1"]),
        "space_sm": .init(["space.sm", "space.2"]),
        "space_md": .init(["space.md", "space.3"]),
        "space_lg": .init(["space.lg", "space.4", "scale.space.4"]),
        "space_xl": .init(["space.xl", "space.5"]),
        "dur_fast_ms": .init(["duration.fast", "motion.fast"]),
        "dur_med_ms": .init(["duration.med", "duration.base", "motion.med"]),
        "dur_slow_ms": .init(["duration.slow", "motion.slow"]),
        "font_sans": .init(["font.sans"]),
        "font_display": .init(["font.display"]),
        "font_mono": .init(["font.mono"])
    ]

    /// Every field also answers to its own key, with or without "color." in front.
    static func names(for key: String) -> ThemeFieldNames {
        let dotted = key.replacingOccurrences(of: "_", with: ".")
        let listed = table[key]
        return ThemeFieldNames((listed?.own ?? []) + [key, dotted, "color." + dotted], standIns: listed?.standIns ?? [])
    }

    /// The same text for "color.on-accent", "color.on_accent" and "color.on.accent".
    static func plain(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "-", with: ".").replacingOccurrences(of: "_", with: ".")
    }
}

/// What a design system says about one variant, in the fields of a Ferro theme.
///
/// It knows nothing about the file it ends up in, so each export target can start from it. A field takes the first
/// of these that exists: a token, a section such as chart colours, and then nothing, which leaves the base theme.
struct ThemeMapping: Equatable, Sendable {
    struct Omission: Hashable, Sendable {
        let name: String
        let reason: ThemeOmission.Reason
    }

    var values: [String: ThemeScalar] = [:]
    /// The token or section behind each value.
    var origins: [String: String] = [:]
    var omissions: [Omission] = []
}

extension DesignSystemModel {
    /// - Parameter edited: fields the caller sets itself. They are left out here.
    func themeMapping(for mode: ThemeVariant, replacing edited: Set<String> = []) throws -> ThemeMapping {
        var builder = ThemeMappingBuilder(system: self, mode: mode, edited: edited)
        return try builder.build()
    }
}

private struct ThemeMappingBuilder {
    private struct Unusable: Error {
        let value: String
        let hint: String
    }

    let system: DesignSystemModel
    let mode: ThemeVariant
    let edited: Set<String>
    private let entries: [String: [DesignToken]]
    private let tables: [[String: String]]
    private let allNames: [String]
    private let spellings: [String: [String]]
    private var mapping = ThemeMapping()

    init(system: DesignSystemModel, mode: ThemeVariant, edited: Set<String>) {
        self.system = system
        self.mode = mode
        self.edited = edited
        entries = Dictionary(grouping: system.tokens, by: \.name)
        tables = system.variantValueTables(mode)
        allNames = Set(tables.flatMap(\.keys)).union(entries.keys).sorted()
        spellings = Dictionary(grouping: allNames, by: ThemeFieldNames.plain)
    }

    mutating func build() throws -> ThemeMapping {
        for key in PortableTheme.editableKeys where !edited.contains(key) {
            if try !takeToken(for: key) { try takeFont(for: key) }
        }
        takeFocusRing()
        takeChartColors()
        takeSurfaceLevels()
        reportUnusedTokens()
        return mapping
    }

    // MARK: Tokens

    private func raw(_ name: String) -> String? {
        func text(_ value: String?) -> String? { value?.trimmingCharacters(in: .whitespacesAndNewlines) }
        return tables.lazy.compactMap { text($0[name]) }.first { !$0.isEmpty } ?? text(entries[name]?.first?.value)
    }

    /// Follows references inside the variant and reads the value at the end.
    private func read(_ name: String, for key: String) throws -> ThemeScalar {
        let kind = try ThemeField.kind(key)
        let hint = PortableTheme.hint(for: key)
        var source = name
        var seen = Set<String>()
        while true {
            guard let value = raw(source) else { throw Unusable(value: "{\(source)}", hint: "There is no token with that name.") }
            guard seen.count < 64, seen.insert(source).inserted else {
                throw Unusable(value: value, hint: "The reference leads back to itself.")
            }
            guard entries[source].map({ $0.count == 1 && kind.accepts($0[0].dtcgType, for: key) }) ?? true else {
                throw Unusable(value: value, hint: "\(source) has another type, or is there twice.")
            }
            if value.hasPrefix("{"), value.hasSuffix("}") {
                source = String(value.dropFirst().dropLast())
                continue
            }
            guard let scalar = Self.scalar(value, for: key, kind: kind) else { throw Unusable(value: value, hint: hint) }
            return scalar
        }
    }

    private static func scalar(_ value: String, for key: String, kind: ThemeField) -> ThemeScalar? {
        var literal = value
        if kind == .color, let hex = DesignSystemModel.normalizeHexColor(value) {
            // An eight-digit colour without transparency is the same as its first six digits.
            literal = hex.count == 9 && hex.hasSuffix("ff") ? String(hex.dropLast(2)) : hex
        }
        return try? ThemeField.parse(key, literal)
    }

    private mutating func takeToken(for key: String) throws -> Bool {
        let names = ThemeFieldNames.names(for: key)
        // A usual name that cannot be read stops the export, as it always did.
        if let name = names.own.first(where: { raw($0) != nil }) {
            do { set(key, try read(name, for: key), from: name) } catch let issue as Unusable {
                throw ThemeIssue("\(mode.label): \(name) cannot set \(key). The value is “\(issue.value)”. \(issue.hint)")
            }
            return true
        }
        // Other names never stop a system that could be exported without them.
        for name in otherNames(for: names) where raw(name) != nil {
            do {
                set(key, try read(name, for: key), from: name)
                return true
            } catch let issue as Unusable {
                omit(name, .unusable(value: issue.value, hint: issue.hint))
            }
        }
        return false
    }

    /// Other spellings of the field's own names, then its stand-ins in every spelling.
    private func otherNames(for names: ThemeFieldNames) -> [String] {
        func spelled(_ name: String) -> [String] { (spellings[ThemeFieldNames.plain(name)] ?? []).filter { $0 != name } }
        var seen = Set(names.own)
        return (names.own.flatMap(spelled) + names.standIns.flatMap { [$0] + spelled($0) }).filter { seen.insert($0).inserted }
    }

    // MARK: Sections

    private mutating func takeFont(for key: String) throws {
        guard try ThemeField.kind(key) == .font, let family = system.fontFamilies[String(key.dropFirst(5))] else { return }
        set(key, try ThemeField.parse(key, family), from: "font family")
    }

    private mutating func takeFocusRing() {
        let name = "focus ring color"
        let hex = system.interactionStates.focusRingColor
        guard !Self.same(hex, InteractionStateSpec.defaults.focusRingColor) else {
            if isFree("focus_ring") { omit(name, .startingValue) }
            return
        }
        takeSection(name, hex, for: "focus_ring")
    }

    /// The palette is one choice. When any of its colours differs from Designer's starting palette, all of it is the author's.
    private mutating func takeChartColors() {
        let hexes = system.dataViz.categoricalHexes
        let defaults = DataVizSpec.defaults
        let keys = (1...8).map { "chart_series_\($0)" }
        if Self.same(hexes, defaults.categoricalHexes) {
            if keys.contains(where: isFree) { omit("chart colors", .startingValue) }
        } else {
            for (index, hex) in hexes.enumerated() {
                let name = "chart color \(index + 1)"
                if index < keys.count { takeSection(name, hex, for: keys[index]) } else { omit(name, .tooManyChartColors) }
            }
        }
        if !Self.same(system.dataViz.sequentialHexes, defaults.sequentialHexes) { omit("sequential chart colors", .noField) }
        if !Self.same(system.dataViz.divergingHexes, defaults.divergingHexes) { omit("diverging chart colors", .noField) }
    }

    /// A surface level follows its token everywhere in Designer, so its own colour counts only without one.
    private mutating func takeSurfaceLevels() {
        let fields = ["color.canvas": "bg_canvas", "color.surface": "bg_surface", "color.elevated": "bg_elevated"]
        for step in system.surfaceElevation {
            let hex = mode.ownHex(of: step)
            let original = step.startingStep
            let untouched = original.map { Self.same(hex, mode.ownHex(of: $0)) } ?? false
            let name = "surface level \(step.name)"
            if let original, !Self.same(step.borderHex, original.borderHex) { omit("border of \(name)", .noField) }
            if let key = step.colorTokenName.flatMap({ fields[$0] }) {
                guard isFree(key) else { continue }
                if untouched { omit(name, .startingValue) } else { takeSection(name, hex, for: key) }
            } else if !untouched {
                omit(name, .noField)
            }
        }
    }

    private mutating func takeSection(_ name: String, _ hex: String, for key: String) {
        guard !edited.contains(key) else { return }
        let value = Self.scalar(hex, for: key, kind: .color)
        if let current = mapping.values[key] {
            if value != current { omit(name, .replaced(by: mapping.origins[key] ?? key, field: key)) }
        } else if let value {
            set(key, value, from: name)
        } else {
            omit(name, .unusable(value: hex, hint: PortableTheme.hint(for: key)))
        }
    }

    // MARK: What is left

    /// Names the colour tokens whose colour is nowhere in the theme. Primitive tokens are only there to be referred to.
    private mutating func reportUnusedTokens() {
        let used = Set(mapping.origins.values)
        let reported = Set(mapping.omissions.map(\.name))
        let colors = Set(mapping.values.values)
        // A name can belong to several fields. An edited field comes first, because its tokens need no report.
        var fields: [String: String] = [:]
        for key in PortableTheme.editableKeys {
            let names = ThemeFieldNames.names(for: key)
            for name in names.own + otherNames(for: names) where fields[name] == nil || edited.contains(key) { fields[name] = key }
        }
        for name in allNames where !used.contains(name) && !reported.contains(name) {
            if let token = entries[name]?.first, token.dtcgType != "color" || token.tier == .primitive { continue }
            guard let value = raw(name), !value.isEmpty, entries[name] != nil || value.hasPrefix("#") else { continue }
            let hex = system.resolvedColorHex(named: name, variant: mode, fallback: "")
            if let color = Self.scalar(hex, for: "accent", kind: .color), colors.contains(color) { continue }
            guard let key = fields[name] else {
                omit(name, .noField)
                continue
            }
            if !edited.contains(key) { omit(name, .replaced(by: mapping.origins[key] ?? key, field: key)) }
        }
    }

    // MARK: Small parts

    private func isFree(_ key: String) -> Bool { !edited.contains(key) && mapping.values[key] == nil }

    private mutating func set(_ key: String, _ value: ThemeScalar, from origin: String) {
        mapping.values[key] = value
        mapping.origins[key] = origin
    }

    private mutating func omit(_ name: String, _ reason: ThemeOmission.Reason) {
        let item = ThemeMapping.Omission(name: name, reason: reason)
        if !mapping.omissions.contains(item) { mapping.omissions.append(item) }
    }

    private static func same(_ lhs: String, _ rhs: String) -> Bool {
        (DesignSystemModel.normalizeHexColor(lhs) ?? lhs) == (DesignSystemModel.normalizeHexColor(rhs) ?? rhs)
    }

    private static func same(_ lhs: [String], _ rhs: [String]) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { same($0, $1) }
    }
}
