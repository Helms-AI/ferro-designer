import Foundation

/// One part of a DESIGN.md file that can be applied on its own.
public enum DesignMarkdownLayer: String, CaseIterable, Codable, Sendable, Identifiable {
    case colors
    case typography
    case shape
    case guidance

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .colors: return "Colors"
        case .typography: return "Type"
        case .shape: return "Shape and spacing"
        case .guidance: return "Rules"
        }
    }

    /// What applies unless the caller chooses: everything that changes how a page looks.
    public static let standard: Set<DesignMarkdownLayer> = [.colors, .typography, .shape]
}

/// Where a new value comes from.
public enum DesignMarkdownOrigin: String, Codable, Equatable, Sendable {
    /// Taken from the file as written.
    case document
    /// Worked out from the file's colours, for a value the file does not give.
    case derived
    /// A component token that had the value of a changed token and now points at it.
    case matched
}

public struct DesignMarkdownChange: Equatable, Sendable {
    public let token: String
    /// The colour mode the change is for, or nil when the value is the same in both.
    public let light: Bool?
    public let before: String
    public let after: String
    public let origin: DesignMarkdownOrigin
    /// The role of the file the value was taken from.
    public let role: String?

    public init(token: String, light: Bool?, before: String, after: String, origin: DesignMarkdownOrigin, role: String?) {
        self.token = token
        self.light = light
        self.before = before
        self.after = after
        self.origin = origin
        self.role = role
    }
}

/// What applying a DESIGN.md file does to one design system. Nothing is saved until the plan is applied.
public struct DesignMarkdownPlan: Equatable, Sendable {
    public let documentName: String
    public let documentIsLight: Bool
    public let systemName: String
    public let layers: Set<DesignMarkdownLayer>
    public let changes: [DesignMarkdownChange]
    public let rulesAdded: [String]
    public let replacesTypeScale: Bool
    /// Colour roles of the file that no token of the system takes.
    public let unusedColorRoles: [String]
    public let notes: [String]
    public let result: DesignSystemModel

    public var changesTheSystem: Bool {
        !changes.isEmpty || !rulesAdded.isEmpty || replacesTypeScale
    }

    public var summary: String {
        guard changesTheSystem else { return "\(systemName) already follows \(documentName)." }
        let ownSide = changes.filter { $0.origin != .matched && $0.light == documentIsLight }
        let otherSide = changes.contains { $0.origin != .matched && $0.light == !documentIsLight }
        func count(_ prefix: String) -> Int {
            Set(changes.filter { $0.origin != .matched && $0.token.hasPrefix(prefix) }.map(\.token)).count
        }
        func counted(_ number: Int, _ noun: String) -> String? {
            number == 0 ? nil : "\(number) \(noun)\(number == 1 ? "" : "s")"
        }
        let parts = [
            counted(Set(ownSide.map(\.token)).count, "color"),
            counted(count("font."), "font"),
            counted(count("radius."), "radius step"),
            counted(count("space."), "spacing step"),
            counted(rulesAdded.count, "rule")
        ].compactMap { $0 }
        var sentences = ["\(documentName) is a \(documentIsLight ? "light" : "dark") design."]
        if !parts.isEmpty {
            let list = parts.count == 1 ? parts[0] : parts.dropLast().joined(separator: ", ") + " and " + parts[parts.count - 1]
            sentences.append("It sets \(list) in \(systemName).")
        }
        if otherSide {
            sentences.append("The \(documentIsLight ? "dark" : "light") side is worked out from the file's colors.")
        }
        return sentences.joined(separator: " ")
    }
}

/// Maps a DESIGN.md file onto a design system: the file's roles become the system's token values.
public struct DesignMarkdownApplication: Sendable {
    public let document: DesignMarkdownDocument
    /// Where the file came from: a web address or a path. Recorded with the system.
    public let source: String

    public init(document: DesignMarkdownDocument, source: String = "") {
        self.document = document
        self.source = source
    }

    public func plan(for system: DesignSystemModel, layers: Set<DesignMarkdownLayer> = DesignMarkdownLayer.standard) -> DesignMarkdownPlan {
        var draft = Draft(original: system, result: system)
        var unusedRoles: [String] = []
        if layers.contains(.colors) { unusedRoles = applyColors(to: &draft) }
        if layers.contains(.shape) { applyShape(to: &draft) }
        if layers.contains(.typography) { applyType(to: &draft) }
        pointMatchingComponentTokens(in: &draft)
        if layers.contains(.guidance) { applyRules(to: &draft) }
        if layers.contains(.colors) { draft.notes.append(contentsOf: contrastNotes(for: draft.result)) }

        let changed = !draft.changes.isEmpty || !draft.rulesAdded.isEmpty || draft.replacesTypeScale
        if changed { recordSource(in: &draft.result, layers: layers, fonts: draft.fileFonts) }
        return DesignMarkdownPlan(
            documentName: documentName,
            documentIsLight: document.isLight,
            systemName: system.name,
            layers: layers,
            changes: draft.changes,
            rulesAdded: draft.rulesAdded,
            replacesTypeScale: draft.replacesTypeScale,
            unusedColorRoles: unusedRoles,
            notes: draft.notes,
            result: draft.result
        )
    }

    private var documentName: String { document.displayName.isEmpty ? "The file" : document.displayName }

    // MARK: Colours

    /// A token of the system and the roles of the file that can fill it, best first.
    private struct ColorRule {
        let token: String
        let roles: [String]
        var pool: RolePool?
        /// Created when the system lacks it. The other tokens are set only where the system has them.
        var basic = false
        /// May take a role that another token already took.
        var shares = false
    }

    private enum RolePool { case surface, text, border }

    private static let colorRules: [ColorRule] = [
        ColorRule(token: "color.canvas", roles: ["canvas", "background", "bg", "page"], basic: true),
        ColorRule(token: "color.text.primary", roles: ["ink", "text", "foreground", "on-canvas"], basic: true),
        ColorRule(token: "color.accent", roles: ["primary", "accent", "brand"], basic: true),
        ColorRule(token: "color.on.accent", roles: ["on-primary", "on-accent"], basic: true),
        ColorRule(token: "color.surface", roles: ["surface", "surface-1", "surface-card", "surface-soft", "canvas-soft"], pool: .surface, basic: true),
        ColorRule(token: "color.elevated", roles: ["surface-elevated", "surface-2", "surface-strong", "surface-soft", "canvas-soft", "surface-card"], pool: .surface, basic: true),
        ColorRule(token: "color.border", roles: ["hairline", "border", "divider"], pool: .border, basic: true),
        ColorRule(token: "color.text.secondary", roles: ["body", "ink-muted", "ink-soft", "ink-secondary", "muted", "mute", "ink-subtle"], pool: .text, basic: true),
        ColorRule(token: "color.text.tertiary", roles: ["muted", "mute", "ink-subtle", "ink-faint", "muted-soft", "ink-tertiary", "ink-soft"], pool: .text),
        ColorRule(token: "color.text.muted", roles: ["muted", "mute", "ink-subtle", "ink-faint", "muted-soft", "ink-tertiary", "ink-soft"], shares: true),
        ColorRule(token: "color.border.subtle", roles: ["hairline-soft", "border-subtle", "hairline"], shares: true),
        ColorRule(token: "color.border.strong", roles: ["hairline-strong", "border-strong"]),
        ColorRule(token: "color.accent.hover", roles: ["primary-hover", "primary-active", "primary-pressed", "primary-deep"]),
        ColorRule(token: "color.accent.text", roles: ["link", "link-blue", "primary-text"]),
        ColorRule(token: "color.success", roles: ["success", "semantic-success"]),
        ColorRule(token: "color.warning", roles: ["warning", "semantic-warning"]),
        ColorRule(token: "color.danger", roles: ["error", "semantic-error", "danger"]),
        ColorRule(token: "color.deep", roles: [])
    ]

    /// Sets every colour token the file can fill, in both modes. Returns the roles that found no place.
    private func applyColors(to draft: inout Draft) -> [String] {
        let isLight = document.isLight
        var taken: [String] = []
        var own: [(rule: ColorRule, role: String?, hex: String?)] = []
        func ownHex(_ token: String) -> String? { own.first { $0.rule.token == token }?.hex }
        // A file that describes both sides marks each role: `canvas-light`, `hairline-on-dark`.
        let sideSuffixes = isLight ? ["-light", "-on-light"] : ["-dark", "-on-dark", "-night"]
        for rule in Self.colorRules where rule.basic || draft.original.tokens.contains(where: { $0.name == rule.token }) {
            let names = rule.roles + rule.roles.flatMap { role in sideSuffixes.map { role + $0 } }
            let role = names.first { document.color($0) != nil && (rule.shares || !taken.contains($0)) }
                ?? rule.pool.flatMap { pooledRole($0, excluding: taken, canvasHex: ownHex("color.canvas") ?? (isLight ? "#ffffff" : "#000000")) }
            if let role, !rule.shares { taken.append(role) }
            own.append((rule, role, role.flatMap(document.color)))
        }

        let brand = ownHex("color.accent") ?? draft.original.resolvedTokenValue(named: "color.accent", lightMode: isLight, fallback: "#3b82f6")
        let twins = ColorScience.deriveThemeTwins(brandHex: brand, neutralSeedHex: ownHex("color.canvas"))
        for entry in own {
            let token = entry.rule.token
            let ownValue = entry.hex ?? derived(token, light: isLight, twins: twins, canvas: ownHex("color.canvas"), accent: ownHex("color.accent"))
            let otherValue = derived(token, light: !isLight, twins: twins, canvas: nil, accent: nil)
            draft.setColor(
                token,
                light: isLight ? ownValue : otherValue,
                dark: isLight ? otherValue : ownValue,
                documentIsLight: isLight,
                role: entry.hex == nil ? nil : entry.role
            )
        }
        let usedRoles = Set(own.compactMap { $0.hex == nil ? nil : $0.role })
        return document.colors.map(\.role).filter { !usedRoles.contains($0) }
    }

    /// A role of the same family when the file uses none of the usual names.
    private func pooledRole(_ pool: RolePool, excluding taken: [String], canvasHex: String) -> String? {
        let canvas = PaletteRGB(hex: canvasHex)
        let canvasLightness = canvas.toOklch().l
        let otherSide = document.isLight ? ["dark", "night", "inverse"] : ["light", "inverse"]
        /// Roles of this side that start with one of the prefixes. No prefixes means any name.
        func candidates(_ prefixes: [String]) -> [(role: String, hex: String)] {
            document.colors.compactMap { color in
                guard let hex = color.hex, hex != canvasHex, !taken.contains(color.role),
                      prefixes.isEmpty || prefixes.contains(where: { color.role.hasPrefix($0) }),
                      !otherSide.contains(where: { color.role.contains($0) }), !color.role.hasPrefix("on-") else { return nil }
                return (color.role, hex)
            }
        }
        switch pool {
        case .surface:
            return candidates(["surface", "canvas-", "card", "panel"])
                .map { ($0.role, abs(PaletteRGB(hex: $0.hex).toOklch().l - canvasLightness)) }
                .filter { $0.1 <= 0.25 }
                .min { $0.1 < $1.1 }?.0
        case .text:
            let ink = document.color("ink")
            func mostReadable(_ pool: [(role: String, hex: String)]) -> String? {
                pool.filter { $0.hex != ink }
                    .map { ($0.role, PaletteRGB.wcagContrastRatio(PaletteRGB(hex: $0.hex), canvas)) }
                    .filter { $0.1 >= 3 }
                    .max { $0.1 < $1.1 }?.0
            }
            // Some files name their greys by colour: charcoal, slate, stone.
            return mostReadable(candidates(["ink-", "body", "muted", "mute", "text-"]))
                ?? mostReadable(candidates([]).filter { PaletteRGB(hex: $0.hex).toOklch().c < 0.03 })
        case .border:
            return candidates(["hairline", "border", "divider"]).first?.role
        }
    }

    /// A value the file does not give, worked out from its primary and canvas colours.
    private func derived(_ token: String, light: Bool, twins: DerivedThemeTwins, canvas: String?, accent: String?) -> String? {
        let table = light ? twins.light : twins.dark
        let canvasHex = canvas ?? table["color.canvas"] ?? (light ? "#ffffff" : "#000000")
        let accentHex = accent ?? table["color.accent"] ?? "#3b82f6"
        switch token {
        case "color.text.tertiary":
            return table["color.text.muted"]
        case "color.accent.hover":
            var color = OklchColor(hex: accentHex)
            color = OklchColor(l: min(max(color.l + (light ? -0.06 : 0.06), 0), 1), c: color.c, h: color.h)
            return color.hexString
        case "color.accent.text":
            return ColorScience.suggestFixedHex(
                foreground: PaletteRGB(hex: accentHex), background: PaletteRGB(hex: canvasHex), minWcag: 4.5, minApcaLc: 0
            )
        case "color.deep":
            if light { return "#ffffff" }
            let color = OklchColor(hex: canvasHex)
            return OklchColor(l: color.l * 0.6, c: color.c, h: color.h).hexString
        default:
            return table[token]
        }
    }

    private func contrastNotes(for system: DesignSystemModel) -> [String] {
        [false, true].compactMap { light -> String? in
            let failing = ColorScience.auditContrastMatrix(for: system, lightMode: light).filter {
                !$0.passesWCAG && ($0.foregroundToken.hasPrefix("color.text.") || $0.foregroundToken == "color.on.accent")
            }
            guard !failing.isEmpty else { return nil }
            let pairs = failing.map { "\($0.foregroundToken) on \($0.backgroundToken) (\(String(format: "%.1f", $0.wcagRatio)):1)" }
            return "Contrast is below the system's floor in \(light ? "light" : "dark") mode: \(pairs.joined(separator: ", "))."
        }
    }

    // MARK: Shape and spacing

    private static let spacingSteps = ["xxs", "xs", "sm", "md", "lg", "xl", "xxl", "section"]

    private func applyShape(to draft: inout Draft) {
        for step in document.rounded {
            draft.setDimension("radius.\(step.role)", to: step.value, role: step.role)
        }
        if !document.rounded.contains(where: { $0.role == "pill" }), let full = document.rounded.first(where: { $0.role == "full" }) {
            draft.setDimension("radius.pill", to: full.value, role: full.role)
        }
        for step in document.spacing {
            guard let index = Self.spacingSteps.firstIndex(of: step.role) else { continue }
            draft.setDimension("space.\(index + 1)", to: step.value, role: step.role)
        }
    }

    // MARK: Type

    private func applyType(to draft: inout Draft) {
        guard !document.typography.isEmpty else { return }
        func category(_ style: DesignMarkdownTypeStyle) -> String {
            let role = style.role.lowercased()
            if role.hasPrefix("code") || role.hasPrefix("mono") || style.fontFamily.lowercased().contains("mono") { return "mono" }
            return ["display", "hero", "heading", "headline"].contains(where: role.hasPrefix) ? "display" : "sans"
        }
        func family(_ wanted: String, preferring prefix: String) -> String? {
            let matching = document.typography.filter { category($0) == wanted && !$0.fontFamily.isEmpty }
            return (matching.first { $0.role.lowercased().hasPrefix(prefix) } ?? matching.first)?.fontFamily
        }
        let fonts = [("display", family("display", preferring: "display")), ("mono", family("mono", preferring: "code")), ("sans", family("sans", preferring: "body"))]
        // Fonts an earlier file brought in leave the stack, so trying several designs does not pile them up.
        let earlier = Set(draft.original.references.filter { $0.source == Self.referenceSource }
            .flatMap { AppliedFileRecord(note: $0.notes).fonts }.map { $0.lowercased() })
        var named: [String] = []
        for (role, family) in fonts {
            guard let family else { continue }
            let stack = FontStack(family)
            for name in stack.families where !draft.fileFonts.contains(name) { draft.fileFonts.append(name) }
            if draft.setFont(role, to: stack, dropping: earlier), let name = stack.families.first, !named.contains(name) {
                named.append(name)
            }
        }
        if !named.isEmpty {
            let list = named.count == 1 ? named[0] : named.dropLast().joined(separator: ", ") + " and " + named[named.count - 1]
            let one = named.count == 1
            draft.notes.append("The file names the font\(one ? "" : "s") \(list). A page shows \(one ? "it" : "them") only if it loads \(one ? "it" : "them"); until then it keeps the font\(one ? "" : "s") it had.")
        }

        let scale = document.typography.map { style in
            TypeScaleEntry(
                role: Self.readable(style.role), family: style.fontFamily.isEmpty ? "System UI" : style.fontFamily,
                sizePx: style.sizePx, weight: style.weight, lineHeightPct: style.lineHeightPct,
                tracking: ["0", "0px", "0em", "normal"].contains(style.letterSpacing.lowercased()) ? "" : style.letterSpacing,
                fontCategory: category(style)
            )
        }
        if scale != draft.result.typeScale {
            draft.result.typeScale = scale
            draft.replacesTypeScale = true
        }
    }

    /// `display-xl` as `Display xl`.
    private static func readable(_ role: String) -> String {
        let words = role.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    // MARK: Component tokens, rules and source

    /// A component token that had the value of a token this plan changes now points at that token.
    private func pointMatchingComponentTokens(in draft: inout Draft) {
        let changed = Set(draft.changes.map(\.token))
        let targets = draft.original.tokens.filter { $0.tier != .component && changed.contains($0.name) && !$0.value.hasPrefix("{") }
        for index in draft.result.tokens.indices {
            let token = draft.result.tokens[index]
            guard token.tier == .component, !token.value.hasPrefix("{"),
                  let target = targets.first(where: { $0.dtcgType == token.dtcgType && $0.value.lowercased() == token.value.lowercased() }) else { continue }
            let reference = "{\(target.name)}"
            draft.result.tokens[index].value = reference
            draft.changes.append(DesignMarkdownChange(token: token.name, light: nil, before: token.value, after: reference, origin: .matched, role: nil))
        }
    }

    private func applyRules(to draft: inout Draft) {
        guard let section = document.section("Do's and Don'ts") else { return }
        var known = Set(draft.result.principles.map { $0.lowercased() })
        for rule in section.bullets.prefix(12) where known.insert(rule.lowercased()).inserted {
            draft.result.principles.append(rule)
            draft.rulesAdded.append(rule)
        }
    }

    private static let referenceSource = "design-md"

    /// Notes on the system which file was applied, which parts of it, and which fonts it named.
    private func recordSource(in system: inout DesignSystemModel, layers: Set<DesignMarkdownLayer>, fonts: [String]) {
        let id = "\(Self.referenceSource):\(PathValidator.slugify(documentName))"
        let known = system.references.first { $0.id == id }.map { AppliedFileRecord(note: $0.notes) }
        let record = AppliedFileRecord(
            layers: layers.union(known?.layers ?? []),
            fonts: layers.contains(.typography) ? fonts : known?.fonts ?? []
        )
        let reference = DesignReferenceAttachment(id: id, source: Self.referenceSource, title: documentName, urlOrPath: source, notes: record.note)
        if let index = system.references.firstIndex(where: { $0.id == id }) {
            let existing = system.references[index]
            if existing.title != reference.title || existing.urlOrPath != reference.urlOrPath || existing.notes != reference.notes {
                system.references[index] = reference
            }
        } else {
            system.references.append(reference)
        }
    }
}

/// The system while a plan is worked out, with the changes made so far.
private struct Draft {
    let original: DesignSystemModel
    var result: DesignSystemModel
    var changes: [DesignMarkdownChange] = []
    var rulesAdded: [String] = []
    var replacesTypeScale = false
    var notes: [String] = []
    /// The font families the file names, in the order they were read.
    var fileFonts: [String] = []

    /// Sets a colour in both modes. A value from the file belongs to the file's own mode; the other mode is worked out.
    mutating func setColor(_ name: String, light: String?, dark: String?, documentIsLight: Bool, role: String?) {
        guard light != nil || dark != nil else { return }
        if !result.tokens.contains(where: { $0.name == name }) {
            result.tokens.append(DesignToken(tier: .semantic, name: name, dtcgType: "color", value: dark ?? light ?? "", group: "Colors"))
        }
        guard let index = result.tokens.firstIndex(where: { $0.name == name }) else { return }
        for (isLight, value) in [(false, dark), (true, light)] {
            guard let value else { continue }
            let exists = original.tokens.contains { $0.name == name }
            let before = exists ? original.resolvedTokenValue(named: name, lightMode: isLight, fallback: "") : ""
            let ownMode = isLight == documentIsLight
            if isLight {
                result.lightTokenOverrides[name] = value
            } else {
                result.tokens[index].value = value
                if result.darkTokenOverrides[name] != nil { result.darkTokenOverrides[name] = value }
            }
            guard before.lowercased() != value.lowercased() else { continue }
            changes.append(DesignMarkdownChange(
                token: name, light: isLight, before: before, after: value,
                origin: ownMode && role != nil ? .document : .derived, role: ownMode ? role : nil
            ))
        }
    }

    /// Sets a radius or spacing token the system already has.
    mutating func setDimension(_ name: String, to value: String, role: String) {
        guard let index = result.tokens.firstIndex(where: { $0.name == name }) else { return }
        let before = original.resolvedTokenValue(named: name, lightMode: false, fallback: "")
        guard before != value else { return }
        result.tokens[index].value = value
        for mode in [\DesignSystemModel.darkTokenOverrides, \DesignSystemModel.lightTokenOverrides] where result[keyPath: mode][name] != nil {
            result[keyPath: mode][name] = value
        }
        changes.append(DesignMarkdownChange(token: name, light: nil, before: before, after: value, origin: .document, role: role))
    }

    /// Sets one of the three font families. The font the system had stays behind the new one, so a page
    /// that does not load the new font keeps its look. Returns false when nothing changes.
    mutating func setFont(_ role: String, to wanted: FontStack, dropping earlier: Set<String>) -> Bool {
        let name = "font.\(role)"
        let tokenIndex = result.tokens.firstIndex { $0.name == name }
        let before = tokenIndex == nil
            ? (original.fontFamilies[role] ?? "")
            : original.resolvedTokenValue(named: name, lightMode: false, fallback: "")
        let lightBefore = tokenIndex == nil ? before : original.resolvedTokenValue(named: name, lightMode: true, fallback: "")
        let family = wanted.followed(by: FontStack(before).without(earlier), genericFallback: role == "mono" ? "monospace" : "sans-serif").css
        guard before != family || lightBefore != family || original.fontFamilies[role] != family else { return false }
        result.fontFamilies[role] = family
        if let tokenIndex {
            result.tokens[tokenIndex].value = family
            for mode in [\DesignSystemModel.darkTokenOverrides, \DesignSystemModel.lightTokenOverrides] where result[keyPath: mode][name] != nil {
                result[keyPath: mode][name] = family
            }
        }
        changes.append(DesignMarkdownChange(token: name, light: nil, before: before, after: family, origin: .document, role: role))
        return true
    }
}

/// A CSS font-family list: named families first, one generic family last.
private struct FontStack {
    private static let generics: Set<String> = [
        "serif", "sans-serif", "monospace", "cursive", "fantasy", "system-ui", "ui-serif", "ui-sans-serif", "ui-monospace", "ui-rounded"
    ]

    let families: [String]
    let generic: String?

    init(_ css: String) {
        let names = css.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"'")) }.filter { !$0.isEmpty }
        families = names.filter { !Self.generics.contains($0.lowercased()) }
            .map { ["system ui", "sf pro"].contains($0.lowercased()) ? "system-ui" : $0 }
        generic = names.last { Self.generics.contains($0.lowercased()) }?.lowercased()
    }

    private init(families: [String], generic: String?) {
        self.families = families
        self.generic = generic
    }

    /// This stack without the named families. Names are compared in lowercase.
    func without(_ names: Set<String>) -> FontStack {
        FontStack(families: families.filter { !names.contains($0.lowercased()) }, generic: generic)
    }

    /// This stack, then the families of another that it does not already name.
    func followed(by other: FontStack, genericFallback: String) -> FontStack {
        var seen = Set(families.map { $0.lowercased() })
        let added = other.families.filter { seen.insert($0.lowercased()).inserted }
        return FontStack(families: families + added, generic: generic ?? other.generic ?? genericFallback)
    }

    var css: String {
        (families + [generic].compactMap { $0 }).joined(separator: ", ")
    }
}

/// What a system's reference says about a file applied to it: which parts, and which fonts the file named.
private struct AppliedFileRecord {
    let layers: Set<DesignMarkdownLayer>
    let fonts: [String]

    init(layers: Set<DesignMarkdownLayer>, fonts: [String]) {
        self.layers = layers
        self.fonts = fonts
    }

    init(note: String) {
        let parts = note.components(separatedBy: ". Fonts: ")
        let labels = parts[0].replacingOccurrences(of: "Applied: ", with: "").components(separatedBy: ", ")
        layers = Set(DesignMarkdownLayer.allCases.filter { labels.contains($0.label) })
        fonts = parts.count > 1 ? parts[1].components(separatedBy: ", ").filter { !$0.isEmpty } : []
    }

    var note: String {
        let applied = DesignMarkdownLayer.allCases.filter(layers.contains).map(\.label).joined(separator: ", ")
        return fonts.isEmpty ? "Applied: \(applied)" : "Applied: \(applied). Fonts: \(fonts.joined(separator: ", "))"
    }
}
