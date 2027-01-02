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

    /// More names for the fields of a style file. The contrast audit in the core does not read these.
    static let styleTable: [String: ThemeFieldNames] = [
        "shadow_color": .init(["color.shadow"]),
        "shadow_strength": .init(["shadow.strength", "shadow.opacity"]),
        "overlay_bg": .init(["color.overlay"]),
        "overlay_border": .init(["color.overlay.border", "color.border.overlay"]),
        "scrim_color": .init(["color.scrim", "color.backdrop"]),
        "scrim_opacity_percent": .init(["scrim.opacity", "opacity.scrim"]),
        "border_width_px": .init(["border.width"]),
        "focus_ring_width_px": .init(["focus.ring.width"]),
        "focus_ring_offset_px": .init(["focus.ring.offset"]),
        "body_size_px": .init(["font.size.body", "body.size"]),
        "caption_size_px": .init(["font.size.caption", "caption.size"]),
        "code_size_px": .init(["font.size.code", "code.size"]),
        "heading_size_px": .init(["font.size.heading", "heading.size"]),
        "heading_weight": .init(["font.weight.heading"]),
        "label_weight": .init(["font.weight.label"]),
        "body_line_height_percent": .init(["line.height.body", "body.line.height"]),
        "heading_line_height_percent": .init(["line.height.heading", "heading.line.height"]),
        "heading_tracking": .init(["letter.spacing.heading"]),
        "icon_stroke_percent": .init(["icon.stroke", "icon.stroke.width"]),
        "icon_caps": .init(["icon.cap", "icon.line.cap"]),
        "disabled_opacity_percent": .init(["opacity.disabled", "disabled.opacity"]),
        "press_scale_percent": .init(["press.scale", "scale.press", "scale.active"]),
        "motion_easing": .init(["ease.standard", "easing.standard"], standIns: ["ease.default", "easing.default", "ease"]),
        "hover_bg": .init(["color.hover"]),
        "pressed_bg": .init(["color.pressed"]),
        "selected_bg": .init(["color.selected", "color.selection"]),
        "selected_fg": .init(["color.on.selected"]),
        "code_keyword": .init(["color.syntax.keyword"]),
        "code_string": .init(["color.syntax.string"]),
        "code_comment": .init(["color.syntax.comment"]),
        "code_type": .init(["color.syntax.type"]),
        "code_function": .init(["color.syntax.function"]),
        "code_number": .init(["color.syntax.number"])
    ]

    /// Every field also answers to its own key, with or without "color." in front.
    static func names(for key: String) -> ThemeFieldNames {
        let dotted = key.replacingOccurrences(of: "_", with: ".")
        let listed = table[key] ?? styleTable[key]
        return ThemeFieldNames((listed?.own ?? []) + [key, dotted, "color." + dotted], standIns: listed?.standIns ?? [])
    }

    /// The same text for "color.on-accent", "color.on_accent" and "color.on.accent".
    static func plain(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "-", with: ".").replacingOccurrences(of: "_", with: ".")
    }
}

/// What a design system says about one variant, in the fields of a Ferro theme and its style.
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
    private static let keys = PortableTheme.editableKeys + ThemeSchema.styleOrder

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
        for key in Self.keys where !edited.contains(key) {
            if try !takeToken(for: key) { try takeFont(for: key) }
        }
        takeFocusRing()
        takeChartColors()
        takeSurfaceLevels()
        takeInteractionStates()
        takeTypeStyles()
        takeIconStyle()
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
        if ThemeSchema.styleFields[key] != nil, kind != .color { return ThemeStyleLiteral.scalar(value, for: key) }
        var literal = value
        if kind == .color, let hex = DesignSystemModel.normalizeHexColor(value) {
            // An eight-digit colour without transparency is the same as its first six digits.
            literal = hex.count == 9 && hex.hasSuffix("ff") ? String(hex.dropLast(2)) : hex
        }
        return try? ThemeField.parse(key, literal)
    }

    private mutating func takeToken(for key: String) throws -> Bool {
        let names = ThemeFieldNames.names(for: key)
        // A usual name that cannot be read stops the export, as it always did. A style never stops a theme.
        if ThemeSchema.fields[key] != nil, let name = names.own.first(where: { raw($0) != nil }) {
            do { set(key, try read(name, for: key), from: name) } catch let issue as Unusable {
                throw ThemeIssue("\(mode.label): \(name) cannot set \(key). The value is “\(issue.value)”. \(issue.hint)")
            }
            return true
        }
        // Other names never stop a system that could be exported without them.
        for name in names.own + otherNames(for: names) where raw(name) != nil {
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
        takeChartRange("sequential", system.dataViz.sequentialHexes, starting: defaults.sequentialHexes)
        takeChartRange("diverging", system.dataViz.divergingHexes, starting: defaults.divergingHexes)
    }

    /// A range only makes sense as a whole, so all five colours go or none.
    private mutating func takeChartRange(_ range: String, _ hexes: [String], starting: [String]) {
        let name = "\(range) chart colors"
        let keys = (1...5).map { "chart_\(range)_\($0)" }
        guard !Self.same(hexes, starting) else {
            if keys.contains(where: isFree) { omit(name, .startingValue) }
            return
        }
        guard hexes.count == keys.count else { return omit(name, .wrongChartColorCount) }
        if let bad = hexes.first(where: { Self.scalar($0, for: keys[0], kind: .color) == nil }) {
            return omit(name, .unusable(value: bad, hint: PortableTheme.hint(for: keys[0])))
        }
        for (index, hex) in hexes.enumerated() { takeSection("\(range) chart color \(index + 1)", hex, for: keys[index]) }
    }

    /// A surface level follows its token everywhere in Designer, so its own colour counts only without one.
    private mutating func takeSurfaceLevels() {
        let fields = ["color.canvas": "bg_canvas", "color.surface": "bg_surface", "color.elevated": "bg_elevated"]
        for step in system.surfaceElevation {
            let hex = mode.ownHex(of: step)
            let original = step.startingStep
            let untouched = original.map { Self.same(hex, mode.ownHex(of: $0)) } ?? false
            let name = "surface level \(step.name)"
            let border = "border of \(name)"
            if step.level == Self.overlayLevel {
                takeSection(border, step.borderHex, for: "overlay_border",
                            isStarting: original.map { Self.same(step.borderHex, $0.borderHex) } ?? false)
            } else if let original, !Self.same(step.borderHex, original.borderHex) {
                omit(border, .noField)
            }
            if let key = step.level == Self.overlayLevel ? "overlay_bg" : step.colorTokenName.flatMap({ fields[$0] }) {
                guard isFree(key) else { continue }
                if untouched { omit(name, .startingValue) } else { takeSection(name, hex, for: key) }
            } else if !untouched {
                omit(name, .noField)
            }
        }
    }

    /// Sheets, modals and command palettes are on this level.
    private static let overlayLevel = 3

    private mutating func takeInteractionStates() {
        let now = system.interactionStates
        let start = InteractionStateSpec.defaults
        func same(_ value: KeyPath<InteractionStateSpec, Double>) -> Bool { now[keyPath: value] == start[keyPath: value] }
        takeSection("focus ring width", ThemeStyleLiteral.pixels(now.focusRingWidthPx), for: "focus_ring_width_px",
                    isStarting: same(\.focusRingWidthPx))
        takeSection("focus ring offset", ThemeStyleLiteral.pixels(now.focusRingOffsetPx), for: "focus_ring_offset_px",
                    isStarting: same(\.focusRingOffsetPx))
        takeSection("press scale", ThemeStyleLiteral.percent(now.activeScale), for: "press_scale_percent",
                    isStarting: same(\.activeScale))
        takeSection("disabled opacity", ThemeStyleLiteral.percent(now.disabledOpacity), for: "disabled_opacity_percent",
                    isStarting: same(\.disabledOpacity))
        if !same(\.hoverOpacity) { omit("hover opacity", .noField) }
        if now.skeletonShimmerMs != start.skeletonShimmerMs { omit("skeleton timing", .noField) }
    }

    /// One type style of the system is one choice: its size, weight and line height go together.
    private mutating func takeTypeStyles() {
        let starting = DesignSystemModel.blank(id: "", name: "").typeScale
        let roles: [(names: [String], values: (TypeScaleEntry) -> [(key: String, value: String)])] = [
            (["body"], { [("body_size_px", "\($0.sizePx)px"), ("body_line_height_percent", "\($0.lineHeightPct)%")] }),
            (["caption"], { [("caption_size_px", "\($0.sizePx)px")] }),
            (["code"], { [("code_size_px", "\($0.sizePx)px")] }),
            (["heading", "heading 1", "h1", "title"], {
                [("heading_size_px", "\($0.sizePx)px"), ("heading_weight", "\($0.weight)"),
                 ("heading_line_height_percent", "\($0.lineHeightPct)%")]
                    + ($0.tracking.isEmpty ? [] : [("heading_tracking", $0.tracking)])
            }),
            (["label"], { [("label_weight", "\($0.weight)")] })
        ]
        var left = system.typeScale
        for role in roles {
            guard let index = role.names.lazy.compactMap({ name in left.firstIndex { $0.role.lowercased() == name } }).first else { continue }
            let entry = left.remove(at: index)
            let untouched = starting.contains {
                $0.role == entry.role && $0.sizePx == entry.sizePx && $0.weight == entry.weight
                    && $0.lineHeightPct == entry.lineHeightPct && $0.tracking == entry.tracking
            }
            for (key, value) in role.values(entry) { takeSection("type style \(entry.role)", value, for: key, isStarting: untouched) }
        }
        for entry in left { omit("type style \(entry.role)", .noField) }
    }

    private mutating func takeIconStyle() {
        let now = system.iconography
        let start = IconographySpec.defaults
        takeSection("icon stroke", ThemeStyleLiteral.pixels(now.strokeWidthPx), for: "icon_stroke_percent",
                    isStarting: now.strokeWidthPx == start.strokeWidthPx)
        takeSection("icon line cap", now.lineCap, for: "icon_caps", isStarting: now.lineCap == start.lineCap)
    }

    /// A value that Designer filled in counts as nobody's choice.
    private mutating func takeSection(_ name: String, _ text: String, for key: String, isStarting: Bool) {
        if !isStarting { takeSection(name, text, for: key) } else if isFree(key) { omit(name, .startingValue) }
    }

    private mutating func takeSection(_ name: String, _ hex: String, for key: String) {
        guard !edited.contains(key), let kind = ThemeSchema.rule(key)?.kind else { return }
        let value = Self.scalar(hex, for: key, kind: kind)
        if let current = mapping.values[key] {
            if value != current { omit(name, .replaced(by: mapping.origins[key] ?? key, field: key)) }
        } else if let value {
            set(key, value, from: name)
        } else {
            omit(name, .unusable(value: hex, hint: PortableTheme.hint(for: key)))
        }
    }

    // MARK: What is left

    /// Names the colour tokens whose colour is in neither file, and the shadow tokens. Primitive tokens are only there to be referred to.
    private mutating func reportUnusedTokens() {
        let used = Set(mapping.origins.values)
        let reported = Set(mapping.omissions.map(\.name))
        let colors = Set(mapping.values.values)
        // A name can belong to several fields. An edited field comes first, because its tokens need no report.
        var fields: [String: String] = [:]
        for key in Self.keys {
            let names = ThemeFieldNames.names(for: key)
            for name in names.own + otherNames(for: names) where fields[name] == nil || edited.contains(key) { fields[name] = key }
        }
        for name in allNames where !used.contains(name) && !reported.contains(name) {
            if entries[name]?.first?.dtcgType == "shadow" {
                omit(name, .wholeShadow)
                continue
            }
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
