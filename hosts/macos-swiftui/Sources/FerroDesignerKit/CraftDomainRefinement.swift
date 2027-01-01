import Foundation

/// A part of a design system that Refine changes on its own.
public enum CraftDomain: String, CaseIterable, Codable, Equatable, Sendable, Identifiable {
    case colors
    case typography
    case motion
    case iconography
    case dataviz
    case microcopy

    public var id: String { rawValue }

    /// The domain's name as a person reads it.
    public var label: String {
        switch self {
        case .colors: "Colors"
        case .typography: "Typography"
        case .motion: "Motion"
        case .iconography: "Iconography"
        case .dataviz: "Data Viz"
        case .microcopy: "Microcopy"
        }
    }

    /// Reads a domain tag, whatever its case. Nil for a tag that names no domain.
    public init?(tag: String?) {
        guard let tag else { return nil }
        self.init(rawValue: tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    /// The domain a section of the Design System tab shows. Nil for a section with nothing to refine.
    public init?(sectionID: Int) {
        switch DesignSystemSection(navigationID: sectionID) {
        case .colors: self = .colors
        case .typography: self = .typography
        case .motion: self = .motion
        case .iconography: self = .iconography
        case .dataViz: self = .dataviz
        case .microcopy: self = .microcopy
        default: return nil
        }
    }

    /// How Refine changes this domain.
    public var refinement: any CraftDomainRefinement {
        switch self {
        case .colors: ColorsRefinement()
        case .typography: TypographyRefinement()
        case .motion: MotionRefinement()
        case .iconography: IconographyRefinement()
        case .dataviz: DataVizRefinement()
        case .microcopy: MicrocopyRefinement()
        }
    }
}

// MARK: - Contract

/// How Refine changes one craft domain: the directions it offers, the controls it shows and the part
/// of a design system it owns.
public protocol CraftDomainRefinement: Sendable {
    var domain: CraftDomain { get }
    /// What the first step asks.
    var question: String { get }
    /// The preview a refinement of this domain shows.
    var specimen: WizardSpecimenKind { get }
    /// Three directions to start from. Each is a set of control values for `system`.
    func directions(for system: DesignSystemModel) -> [WizardVisualOption]
    /// The controls of this domain, showing the values `system` holds.
    func controls(for system: DesignSystemModel) -> [WizardControlSpec]
    /// Sets one control. False for a key of another domain, or a value the control cannot take.
    @discardableResult
    func set(_ key: String, to value: String, in system: inout DesignSystemModel) -> Bool
    /// Copies the part this domain owns from `draft` into `system`. Everything else in `system` stays.
    func carry(from draft: DesignSystemModel, into system: inout DesignSystemModel)
}

public extension CraftDomainRefinement {
    /// A system with control values set, in the order of their keys.
    func applying(_ values: [String: String], to system: DesignSystemModel) -> DesignSystemModel {
        var result = system
        for key in values.keys.sorted() {
            if let value = values[key] { set(key, to: value, in: &result) }
        }
        return result
    }
}

extension CraftDomainRefinement {
    /// A direction card. One that changes nothing says so in place of its metrics.
    func direction(
        _ slug: String,
        _ title: String,
        _ subtitle: String,
        values: [String: String],
        on system: DesignSystemModel,
        swatches: [String] = [],
        previewText: String? = nil,
        emblemSVG: String? = nil,
        metrics: [String] = []
    ) -> WizardVisualOption {
        WizardVisualOption(
            id: "\(domain.rawValue)-\(slug)",
            title: title,
            subtitle: subtitle,
            swatches: swatches,
            previewText: previewText,
            emblemSVG: emblemSVG,
            metrics: applying(values, to: system) == system ? ["Current setting"] : metrics,
            stateDelta: WizardStateDelta(summaryTag: title, domainValues: values)
        )
    }
}

/// A number as a control value: whole when it is whole, else with up to two decimals.
private func controlNumber(_ value: Double) -> String {
    if value.rounded() == value { return String(Int(value)) }
    var text = String(format: "%.2f", value)
    while text.hasSuffix("0") { text.removeLast() }
    return text
}

private func controlFlag(_ value: String) -> Bool? {
    switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
    case "true", "1": true
    case "false", "0": false
    default: nil
    }
}

// MARK: - Colours

extension DesignSystemModel {
    /// Whether a token holds a colour, by its name or its type.
    func holdsColor(tokenNamed name: String) -> Bool {
        name.hasPrefix("color.") || name.hasPrefix("palette.") || tokens.contains { $0.name == name && $0.dtcgType == "color" }
    }

    /// Rewrites every stored colour: each token's own value and the value each variant holds for it.
    ///
    /// `change` gets the token name, the variant the value belongs to and the colour. It returns the new
    /// colour, or nil to keep the value. A value that is not a six-digit hex colour stays, so a
    /// reference to another token still follows that token.
    mutating func rewriteColors(_ change: (String, ThemeVariant, OklchColor) -> OklchColor?) {
        func rewritten(_ name: String, _ variant: ThemeVariant, _ raw: String) -> String? {
            guard let hex = Self.normalizeHexColor(raw), hex.count == 7,
                  let next = change(name, variant, OklchColor(hex: hex))?.hexString, next != hex else { return nil }
            return next
        }
        for index in tokens.indices where holdsColor(tokenNamed: tokens[index].name) {
            if let next = rewritten(tokens[index].name, .dark, tokens[index].value) { tokens[index].value = next }
        }
        let tables: [(WritableKeyPath<DesignSystemModel, [String: String]>, ThemeVariant)] = [
            (\.darkTokenOverrides, .dark), (\.lightTokenOverrides, .light), (\.highContrastTokenOverrides, .highContrast)
        ]
        for (table, variant) in tables {
            for (name, raw) in self[keyPath: table] where holdsColor(tokenNamed: name) {
                if let next = rewritten(name, variant, raw) { self[keyPath: table][name] = next }
            }
        }
    }

    /// Stores a colour for one variant. A token the system lacks is added with that colour as its own value.
    mutating func setColor(_ hex: String, ofTokenNamed name: String, in variant: ThemeVariant) {
        guard let index = tokens.firstIndex(where: { $0.name == name }) else {
            tokens.append(DesignToken(
                tier: .semantic, name: name, dtcgType: "color", value: hex,
                cssVar: "--\(name.replacingOccurrences(of: ".", with: "-"))", group: "semantic"
            ))
            return
        }
        switch variant {
        case .dark:
            tokens[index].value = hex
            if darkTokenOverrides[name] != nil { darkTokenOverrides[name] = hex }
        case .light: lightTokenOverrides[name] = hex
        case .highContrast: highContrastTokenOverrides[name] = hex
        }
    }
}

/// Refines the accent's chroma and the tint of the neutrals. Lightness and the accent's hue stay, so
/// the contrast between colours stays close to what it was.
struct ColorsRefinement: CraftDomainRefinement {
    let domain = CraftDomain.colors
    let question = "How should the colours change?"
    let specimen = WizardSpecimenKind.designSystemTwin

    private static let vividnessKey = "accentVividness"
    private static let tintKey = "neutralTint"
    private static let accentName = "color.accent"
    private static let onAccentName = "color.on.accent"

    private enum NeutralTint: String, CaseIterable {
        case keep, neutral, subtle, tinted

        var label: String {
            switch self {
            case .keep: "As is"
            case .neutral: "Neutral"
            case .subtle: "Subtle"
            case .tinted: "Tinted"
            }
        }

        /// The most chroma a neutral takes. Nil leaves the neutrals as they are.
        var chroma: Double? {
            switch self {
            case .keep: nil
            case .neutral: 0
            case .subtle: 0.012
            case .tinted: 0.028
            }
        }
    }

    /// Three of four moves. One that would change nothing gives its place to the next: an accent that is
    /// already as vivid as its lightness allows cannot get more vivid, so pure grey neutrals are offered instead.
    func directions(for system: DesignSystemModel) -> [WizardVisualOption] {
        let now = Self.vividness(ofAccentIn: system)
        let calmer = max(10, Int((Double(now) * 0.7).rounded()))
        let vivid = min(100, max(now, Int((Double(now) * 1.3).rounded())))
        let moves = [
            accentDirection("calmer", "Calmer accent", "Less chroma in the accent. Its hue and lightness stay.", from: now, to: calmer, on: system),
            accentDirection("vivid", "More vivid accent", "More chroma in the accent. Its hue and lightness stay.", from: now, to: vivid, on: system),
            neutralDirection("tinted", "Tinted neutrals", "Greys take a little of the accent's hue. The accent stays.", .tinted, on: system),
            neutralDirection("grey", "Pure grey neutrals", "Greys lose their tint. The accent stays.", .neutral, on: system)
        ]
        let changing = moves.filter { changes($0, system) }
        return Array((changing + moves.filter { !changes($0, system) }).prefix(3))
    }

    private func changes(_ move: WizardVisualOption, _ system: DesignSystemModel) -> Bool {
        applying(move.stateDelta.domainValues ?? [:], to: system) != system
    }

    private func accentDirection(_ slug: String, _ title: String, _ subtitle: String, from now: Int, to wanted: Int, on system: DesignSystemModel) -> WizardVisualOption {
        let values = [Self.vividnessKey: String(wanted)]
        return direction(
            slug, title, subtitle, values: values, on: system,
            swatches: Self.swatches(of: applying(values, to: system)), metrics: ["Vividness \(now)% → \(wanted)%"]
        )
    }

    private func neutralDirection(_ slug: String, _ title: String, _ subtitle: String, _ tint: NeutralTint, on system: DesignSystemModel) -> WizardVisualOption {
        let values = [Self.tintKey: tint.rawValue]
        return direction(
            slug, title, subtitle, values: values, on: system,
            swatches: Self.swatches(of: applying(values, to: system)), metrics: ["Accent unchanged"]
        )
    }

    func controls(for system: DesignSystemModel) -> [WizardControlSpec] {
        [
            WizardControlSpec(
                key: Self.vividnessKey, label: "Accent vividness", kind: .slider,
                value: String(Self.vividness(ofAccentIn: system)), minValue: 10, maxValue: 100, step: 1, unit: "%"
            ),
            WizardControlSpec(
                key: Self.tintKey, label: "Neutral tint", kind: .segmented, value: NeutralTint.keep.rawValue,
                options: NeutralTint.allCases.map(\.rawValue), optionLabels: NeutralTint.allCases.map(\.label)
            )
        ]
    }

    func set(_ key: String, to value: String, in system: inout DesignSystemModel) -> Bool {
        switch key {
        case Self.vividnessKey:
            guard let wanted = Double(value), wanted.isFinite else { return false }
            let percent = Int(min(max(wanted, 10), 100).rounded())
            if percent != Self.vividness(ofAccentIn: system) { Self.setVividness(percent, in: &system) }
            return true
        case Self.tintKey:
            guard let tint = NeutralTint(rawValue: value) else { return false }
            if let chroma = tint.chroma { Self.tintNeutrals(chroma: chroma, in: &system) }
            return true
        default:
            return false
        }
    }

    func carry(from draft: DesignSystemModel, into system: inout DesignSystemModel) {
        for token in draft.tokens where draft.holdsColor(tokenNamed: token.name) {
            if let index = system.tokens.firstIndex(where: { $0.name == token.name }) {
                system.tokens[index] = token
            } else {
                system.tokens.append(token)
            }
        }
        let tables: [WritableKeyPath<DesignSystemModel, [String: String]>] = [
            \.darkTokenOverrides, \.lightTokenOverrides, \.highContrastTokenOverrides
        ]
        for table in tables {
            for (name, value) in draft[keyPath: table] where draft.holdsColor(tokenNamed: name) {
                system[keyPath: table][name] = value
            }
        }
    }

    // MARK: Accent

    private static func accent(in system: DesignSystemModel, _ variant: ThemeVariant) -> OklchColor? {
        let hex = system.resolvedColorHex(named: accentName, variant: variant, fallback: "")
        guard hex.count == 7 else { return nil }
        let color = OklchColor(hex: hex)
        return color.c > 0.004 ? color : nil
    }

    /// The most chroma a screen shows at a colour's lightness and hue.
    private static func chromaCeiling(_ color: OklchColor) -> Double {
        OklchColor(hex: OklchColor(l: color.l, c: 0.5, h: color.h).hexString).c
    }

    /// The dark accent's chroma as a percentage of the most its lightness and hue can show. 0 without an accent.
    static func vividness(ofAccentIn system: DesignSystemModel) -> Int {
        guard let accent = accent(in: system, .dark) else { return 0 }
        let ceiling = chromaCeiling(accent)
        guard ceiling > 0.004 else { return 0 }
        return Int((min(accent.c / ceiling, 1) * 100).rounded())
    }

    /// Sets the dark accent's vividness, and changes the accent of every other variant by the same factor,
    /// up to what that variant's lightness and hue can show. So a calmer accent is calmer in every variant.
    /// A colour of the accent family, or one that copies the accent, changes as its variant's accent does.
    private static func setVividness(_ percent: Int, in system: inout DesignSystemModel) {
        let now = vividness(ofAccentIn: system)
        guard now > 0 else { return }
        let factor = Double(percent) / Double(now)
        var ratios: [ThemeVariant: Double] = [:]
        var before: [ThemeVariant: String] = [:]
        for variant in system.themeVariants {
            guard let accent = accent(in: system, variant) else { continue }
            ratios[variant] = min(accent.c * factor, chromaCeiling(accent)) / accent.c
            before[variant] = accent.hexString
        }
        system.rewriteColors { name, variant, color in
            guard let ratio = ratios[variant], isAccentFamily(name) || color.hexString == before[variant] else { return nil }
            return OklchColor(l: color.l, c: color.c * ratio, h: color.h)
        }
        keepTextOnAccentReadable(in: &system)
    }

    private static func isAccentFamily(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("accent") && !lower.contains("on.accent") && !lower.contains("on-accent")
    }

    /// Gives a variant a colour for text on its accent that reads at 4.5:1, when the one it has does not.
    private static func keepTextOnAccentReadable(in system: inout DesignSystemModel) {
        for variant in system.themeVariants {
            let accentHex = system.resolvedColorHex(named: accentName, variant: variant, fallback: "")
            guard accentHex.count == 7 else { continue }
            let accent = PaletteRGB(hex: accentHex)
            let current = system.resolvedColorHex(named: onAccentName, variant: variant, fallback: "")
            if current.count == 7, PaletteRGB.wcagContrastRatio(PaletteRGB(hex: current), accent) >= 4.5 { continue }
            let readable = ColorScience.preferredOnAccent(background: accent, minWcag: 4.5, minApcaLc: 60)
            system.setColor(readable, ofTokenNamed: onAccentName, in: variant)
        }
    }

    // MARK: Neutrals

    /// Gives every neutral the accent's hue at a low chroma. Lightness stays, so text keeps its contrast.
    private static func tintNeutrals(chroma: Double, in system: inout DesignSystemModel) {
        let accentHue = accent(in: system, .dark)?.h
        guard chroma == 0 || accentHue != nil else { return }
        system.rewriteColors { name, _, color in
            guard isNeutral(name, color) else { return nil }
            return OklchColor(l: color.l, c: chroma * tintWeight(lightness: color.l), h: accentHue ?? color.h)
        }
    }

    /// A neutral has almost no chroma and is not named as an accent or a status colour. Pure black and white stay.
    private static func isNeutral(_ name: String, _ color: OklchColor) -> Bool {
        let lower = name.lowercased()
        let chromatic = ["accent", "success", "warning", "danger", "error", "info", "signal", "focus", "brand"]
        return color.c < 0.06 && color.l > 0.005 && color.l < 0.995 && !chromatic.contains { lower.contains($0) }
    }

    /// Light colours show a tint more than dark ones, so they take less of it.
    private static func tintWeight(lightness: Double) -> Double {
        min(0.9, max(0.25, 0.9 - 0.65 * (lightness - 0.3) / 0.7))
    }

    private static func swatches(of system: DesignSystemModel) -> [String] {
        ["color.canvas", "color.surface", accentName, "color.text.primary"]
            .map { system.resolvedColorHex(named: $0, lightMode: false, fallback: "") }
            .filter { !$0.isEmpty }
    }
}

// MARK: - Typography

/// The three font roles of a design system.
public enum FontRole: String, CaseIterable, Sendable {
    case display, sans, mono

    /// The key of the refinement control that sets this role's family.
    public var controlKey: String { "\(rawValue)Font" }

    var label: String {
        switch self {
        case .display: "Display font"
        case .sans: "Text font"
        case .mono: "Code font"
        }
    }

    /// The family a system without a font of this role shows.
    var fallback: String { self == .mono ? "IBM Plex Mono" : "System UI" }

    /// Families that ship with macOS, so a preview shows the real face.
    var offered: [String] {
        switch self {
        case .display: ["System UI", "Georgia", "Avenir Next", "Futura", "Didot"]
        case .sans: ["System UI", "Avenir Next", "Helvetica Neue", "Georgia"]
        case .mono: ["SF Mono", "Menlo", "Monaco", "Courier New"]
        }
    }

    /// The family a system uses for this role: its named family, else the one its type scale uses.
    public func family(in system: DesignSystemModel) -> String {
        if let named = Self.firstName(system.fontFamilies[rawValue]) { return named }
        let display = Self.displayFamily(in: system)
        let entry = system.typeScale.first { Self.role(of: $0, displayFamily: display) == self }
        return entry.flatMap { Self.firstName($0.family) } ?? fallback
    }

    /// The role a type scale entry plays. A heading in the display family is a display entry; an entry
    /// that declares nothing else is text.
    static func role(of entry: TypeScaleEntry, displayFamily: String?) -> FontRole {
        if let declared = declaredRole(of: entry) { return declared }
        let name = entry.role.lowercased()
        let isHeading = name.contains("heading") || name.contains("title") || name.range(of: "^h[1-6]\\b", options: .regularExpression) != nil
        if isHeading, let displayFamily, firstName(entry.family)?.caseInsensitiveCompare(displayFamily) == .orderedSame {
            return .display
        }
        return .sans
    }

    static func displayFamily(in system: DesignSystemModel) -> String? {
        firstName(system.fontFamilies[FontRole.display.rawValue])
            ?? system.typeScale.first { declaredRole(of: $0) == .display }.flatMap { firstName($0.family) }
    }

    private static func declaredRole(of entry: TypeScaleEntry) -> FontRole? {
        let category = entry.fontCategory.lowercased()
        let name = entry.role.lowercased()
        if category == "mono" || name.contains("code") || name.contains("mono") { return .mono }
        if category == "display" || name.contains("display") { return .display }
        return nil
    }

    /// The first family of a CSS font list, without quotes.
    private static func firstName(_ stack: String?) -> String? {
        guard let first = stack?.split(separator: ",").first else { return nil }
        let name = first.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
        return name.isEmpty ? nil : name
    }
}

/// Refines the display, text and code font families.
struct TypographyRefinement: CraftDomainRefinement {
    let domain = CraftDomain.typography
    let question = "Which typefaces should the system use?"
    let specimen = WizardSpecimenKind.typeSpecimen

    func directions(for system: DesignSystemModel) -> [WizardVisualOption] {
        [
            fontDirection("system", "System sans", display: "System UI", sans: "System UI", mono: "SF Mono", on: system),
            fontDirection("editorial", "Editorial serif", display: "Georgia", sans: "System UI", mono: "SF Mono", on: system),
            fontDirection("geometric", "Geometric sans", display: "Avenir Next", sans: "Avenir Next", mono: "Menlo", on: system)
        ]
    }

    private func fontDirection(_ slug: String, _ title: String, display: String, sans: String, mono: String, on system: DesignSystemModel) -> WizardVisualOption {
        direction(
            slug, title, "\(display) headings, \(sans) text, \(mono) code.",
            values: [FontRole.display.controlKey: display, FontRole.sans.controlKey: sans, FontRole.mono.controlKey: mono],
            on: system, previewText: "Aa Bb Cc 0123"
        )
    }

    func controls(for system: DesignSystemModel) -> [WizardControlSpec] {
        FontRole.allCases.map { role in
            let current = role.family(in: system)
            let listed = role.offered.first { $0.caseInsensitiveCompare(current) == .orderedSame }
            let families = listed == nil ? [current] + role.offered : role.offered
            return WizardControlSpec(
                key: role.controlKey, label: role.label, kind: .segmented, value: listed ?? current,
                options: families, optionLabels: families
            )
        }
    }

    func set(_ key: String, to value: String, in system: inout DesignSystemModel) -> Bool {
        guard let role = FontRole.allCases.first(where: { $0.controlKey == key }) else { return false }
        let family = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isFamilyName(family) else { return false }

        // Read every entry's role before a family changes: a heading is a display entry by its family.
        let display = FontRole.displayFamily(in: system)
        let roles = system.typeScale.map { FontRole.role(of: $0, displayFamily: display) }
        for index in system.typeScale.indices where roles[index] == role {
            system.typeScale[index].family = family
        }
        system.fontFamilies[role.rawValue] = family

        let token = "font.\(role.rawValue)"
        if let index = system.tokens.firstIndex(where: { $0.name == token }) {
            system.tokens[index].value = family
            for table in Self.variantTables where system[keyPath: table][token] != nil {
                system[keyPath: table][token] = family
            }
        }
        return true
    }

    func carry(from draft: DesignSystemModel, into system: inout DesignSystemModel) {
        system.fontFamilies = draft.fontFamilies
        system.typeScale = draft.typeScale
        for token in draft.tokens where token.name.hasPrefix("font.") {
            if let index = system.tokens.firstIndex(where: { $0.name == token.name }) { system.tokens[index] = token }
        }
        for table in Self.variantTables {
            for (name, value) in draft[keyPath: table] where name.hasPrefix("font.") {
                system[keyPath: table][name] = value
            }
        }
    }

    private static var variantTables: [WritableKeyPath<DesignSystemModel, [String: String]>] {
        [\.darkTokenOverrides, \.lightTokenOverrides, \.highContrastTokenOverrides]
    }

    private static func isFamilyName(_ name: String) -> Bool {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_.'"))
        return !name.isEmpty && name.count <= 64 && name.unicodeScalars.allSatisfy(allowed.contains)
    }
}

// MARK: - Motion

/// Refines the primary spring and what reduced motion does.
struct MotionRefinement: CraftDomainRefinement {
    let domain = CraftDomain.motion
    let question = "How should movement feel?"
    let specimen = WizardSpecimenKind.motionSpring

    private static let stiffnessKey = "springStiffness"
    private static let dampingKey = "springDamping"
    private static let reducedKey = "reducedMotionStrategy"
    private static let strategies = ["opacity-fade", "instant"]

    func directions(for system: DesignSystemModel) -> [WizardVisualOption] {
        [
            springDirection("crisp", "Crisp", "Quick and firm, with no bounce.", stiffness: 420, damping: 38, on: system),
            springDirection("smooth", "Smooth", "Slower and even, with no bounce.", stiffness: 260, damping: 28, on: system),
            springDirection("lively", "Lively", "Quick, with a bounce you can see.", stiffness: 380, damping: 20, on: system)
        ]
    }

    private func springDirection(_ slug: String, _ title: String, _ subtitle: String, stiffness: Double, damping: Double, on system: DesignSystemModel) -> WizardVisualOption {
        let mass = system.motionStudio.springs.first?.mass ?? 1
        return direction(
            slug, title, subtitle,
            values: [Self.stiffnessKey: controlNumber(stiffness), Self.dampingKey: controlNumber(damping)],
            on: system,
            metrics: [
                "Stiffness \(controlNumber(stiffness)) · damping \(controlNumber(damping))",
                "Overshoot \(Self.overshootPercent(stiffness: stiffness, damping: damping, mass: mass))%"
            ]
        )
    }

    func controls(for system: DesignSystemModel) -> [WizardControlSpec] {
        let spring = system.motionStudio.springs.first ?? Self.startingSpring
        return [
            WizardControlSpec(key: Self.stiffnessKey, label: "Spring stiffness", kind: .slider, value: controlNumber(spring.stiffness), minValue: 80, maxValue: 600, step: 10),
            WizardControlSpec(key: Self.dampingKey, label: "Spring damping", kind: .slider, value: controlNumber(spring.damping), minValue: 8, maxValue: 60, step: 1),
            WizardControlSpec(
                key: Self.reducedKey, label: "With reduced motion", kind: .segmented,
                value: system.motionStudio.reducedMotion.strategy == "instant" ? "instant" : "opacity-fade",
                options: Self.strategies, optionLabels: ["Fade", "Instant"]
            )
        ]
    }

    func set(_ key: String, to value: String, in system: inout DesignSystemModel) -> Bool {
        switch key {
        case Self.stiffnessKey, Self.dampingKey:
            guard let number = Double(value), number.isFinite else { return false }
            if system.motionStudio.springs.isEmpty { system.motionStudio.springs = [Self.startingSpring] }
            if key == Self.stiffnessKey {
                system.motionStudio.springs[0].stiffness = min(max(number, 80), 600)
            } else {
                system.motionStudio.springs[0].damping = min(max(number, 8), 60)
            }
            return true
        case Self.reducedKey:
            guard Self.strategies.contains(value) else { return false }
            system.motionStudio.reducedMotion.strategy = value
            return true
        default:
            return false
        }
    }

    func carry(from draft: DesignSystemModel, into system: inout DesignSystemModel) {
        system.motionStudio = draft.motionStudio
    }

    private static let startingSpring = SpringRecipe(id: "primary", name: "Primary", stiffness: 260, damping: 28)

    /// How far past its target a spring goes, as a whole percentage. 0 for a spring that does not overshoot.
    private static func overshootPercent(stiffness: Double, damping: Double, mass: Double) -> Int {
        let ratio = damping / (2 * (stiffness * max(mass, 0.001)).squareRoot())
        guard ratio < 1 else { return 0 }
        return Int((exp(-Double.pi * ratio / (1 - ratio * ratio).squareRoot()) * 100).rounded())
    }
}

// MARK: - Iconography

/// Refines how icon strokes are drawn: their width, their ends and their corners.
struct IconographyRefinement: CraftDomainRefinement {
    let domain = CraftDomain.iconography
    let question = "How should icon strokes be drawn?"
    let specimen = WizardSpecimenKind.iconStroke

    private static let strokeKey = "strokeWidthPx"
    private static let capKey = "lineCap"
    private static let joinKey = "lineJoin"
    private static let caps = ["round", "butt", "square"]
    private static let joins = ["round", "miter", "bevel"]

    func directions(for system: DesignSystemModel) -> [WizardVisualOption] {
        [
            strokeDirection("fine", "Fine", "Thin strokes with round ends and corners.", stroke: 1.25, cap: "round", join: "round", on: system),
            strokeDirection("regular", "Regular", "Medium strokes with round ends and corners.", stroke: 1.5, cap: "round", join: "round", on: system),
            strokeDirection("bold", "Bold", "Heavy strokes with square ends and sharp corners.", stroke: 2, cap: "square", join: "miter", on: system)
        ]
    }

    private func strokeDirection(_ slug: String, _ title: String, _ subtitle: String, stroke: Double, cap: String, join: String, on system: DesignSystemModel) -> WizardVisualOption {
        direction(
            slug, title, subtitle,
            values: [Self.strokeKey: controlNumber(stroke), Self.capKey: cap, Self.joinKey: join],
            on: system,
            emblemSVG: SVGSanitizer.sanitize(Self.glyphs(stroke: stroke, cap: cap, join: join)),
            metrics: ["\(controlNumber(stroke))px stroke"]
        )
    }

    func controls(for system: DesignSystemModel) -> [WizardControlSpec] {
        let icons = system.iconography
        return [
            WizardControlSpec(key: Self.strokeKey, label: "Stroke width", kind: .slider, value: controlNumber(icons.strokeWidthPx), minValue: 1, maxValue: 3, step: 0.25, unit: "px"),
            WizardControlSpec(key: Self.capKey, label: "Stroke ends", kind: .segmented, value: icons.lineCap, options: Self.caps, optionLabels: ["Round", "Flat", "Square"]),
            WizardControlSpec(key: Self.joinKey, label: "Corners", kind: .segmented, value: icons.lineJoin, options: Self.joins, optionLabels: ["Round", "Sharp", "Bevel"])
        ]
    }

    func set(_ key: String, to value: String, in system: inout DesignSystemModel) -> Bool {
        switch key {
        case Self.strokeKey:
            guard let width = Double(value), width.isFinite else { return false }
            system.iconography.strokeWidthPx = min(max(width, 0.5), 4)
        case Self.capKey:
            guard Self.caps.contains(value) else { return false }
            system.iconography.lineCap = value
        case Self.joinKey:
            guard Self.joins.contains(value) else { return false }
            system.iconography.lineJoin = value
        default:
            return false
        }
        return true
    }

    func carry(from draft: DesignSystemModel, into system: inout DesignSystemModel) {
        system.iconography = draft.iconography
    }

    /// Three glyphs on a 24px grid, drawn with one stroke style.
    private static func glyphs(stroke: Double, cap: String, join: String) -> String {
        "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 72 24\" width=\"216\" height=\"72\">"
            + "<g fill=\"none\" stroke=\"#9aa4b2\" stroke-width=\"\(controlNumber(stroke))\" stroke-linecap=\"\(cap)\" stroke-linejoin=\"\(join)\">"
            + "<path d=\"M4 18L9 6L14 18L19 6\"/><path d=\"M29 5h14v14H29z\"/><path d=\"M32 12.5l3 3l5-6\"/>"
            + "<circle cx=\"60\" cy=\"12\" r=\"8\"/><path d=\"M60 8v4l3 2\"/></g></svg>"
    }
}

// MARK: - Data viz

/// Refines the chart palettes, built from one seed colour, and how strong axes and gridlines are.
struct DataVizRefinement: CraftDomainRefinement {
    let domain = CraftDomain.dataviz
    let question = "Which palette should charts use?"
    let specimen = WizardSpecimenKind.chartColorblind

    private static let seedKey = "paletteSeedHex"
    private static let axisKey = "axisOpacityPct"
    private static let gridKey = "gridlineOpacityPct"
    private static let tabularKey = "useTabularNums"

    func directions(for system: DesignSystemModel) -> [WizardVisualOption] {
        let accent = system.resolvedColorHex(named: "color.accent", lightMode: false, fallback: "#38bdf8")
        return [
            paletteDirection("accent", "Accent-led palette", "Eight hues that start at the accent.", seed: accent, on: system),
            paletteDirection("cool", "Cool palette", "Eight hues that start at blue.", seed: OklchColor(l: 0.62, c: 0.15, h: 230).hexString, on: system),
            paletteDirection("warm", "Warm palette", "Eight hues that start at orange.", seed: OklchColor(l: 0.62, c: 0.15, h: 50).hexString, on: system)
        ]
    }

    private func paletteDirection(_ slug: String, _ title: String, _ subtitle: String, seed: String, on system: DesignSystemModel) -> WizardVisualOption {
        let values = [Self.seedKey: seed]
        let palette = applying(values, to: system).dataViz.categoricalHexes
        let closest = DataVizService.minPairwiseDeltaE(hexes: palette, mode: .deuteranopia)
        return direction(
            slug, title, subtitle, values: values, on: system,
            swatches: Array(palette.prefix(6)), metrics: [String(format: "Min ΔE %.2f with deuteranopia", closest)]
        )
    }

    func controls(for system: DesignSystemModel) -> [WizardControlSpec] {
        let charts = system.dataViz
        let seed = charts.categoricalHexes.first ?? system.resolvedColorHex(named: "color.accent", lightMode: false, fallback: "#38bdf8")
        return [
            WizardControlSpec(key: Self.seedKey, label: "Palette seed", kind: .colorSeed, value: seed),
            WizardControlSpec(key: Self.axisKey, label: "Axis strength", kind: .slider, value: Self.percent(charts.axisOpacity), minValue: 20, maxValue: 100, step: 5, unit: "%"),
            WizardControlSpec(key: Self.gridKey, label: "Gridline strength", kind: .slider, value: Self.percent(charts.gridlineOpacity), minValue: 5, maxValue: 60, step: 1, unit: "%"),
            WizardControlSpec(key: Self.tabularKey, label: "Numbers in fixed-width digits", kind: .toggle, value: charts.useTabularNums ? "true" : "false")
        ]
    }

    func set(_ key: String, to value: String, in system: inout DesignSystemModel) -> Bool {
        switch key {
        case Self.seedKey:
            guard let seed = DesignSystemModel.normalizeHexColor(value), seed.count == 7,
                  seed.dropFirst().allSatisfy(\.isHexDigit) else { return false }
            let generated = DataVizService.generatePalettes(brandHex: seed, isDark: true)
            system.dataViz.categoricalHexes = generated.categoricalHexes
            system.dataViz.sequentialHexes = generated.sequentialHexes
            system.dataViz.divergingHexes = generated.divergingHexes
        case Self.axisKey:
            guard let percent = Double(value), percent.isFinite else { return false }
            system.dataViz.axisOpacity = min(max(percent, 20), 100) / 100
        case Self.gridKey:
            guard let percent = Double(value), percent.isFinite else { return false }
            system.dataViz.gridlineOpacity = min(max(percent, 5), 60) / 100
        case Self.tabularKey:
            guard let flag = controlFlag(value) else { return false }
            system.dataViz.useTabularNums = flag
        default:
            return false
        }
        return true
    }

    func carry(from draft: DesignSystemModel, into system: inout DesignSystemModel) {
        system.dataViz = draft.dataViz
    }

    private static func percent(_ share: Double) -> String {
        String(Int((share * 100).rounded()))
    }
}

// MARK: - Microcopy

public extension MicrocopyLinter {
    /// Labels a preview checks against a set of rules: some pass under every voice, some under none.
    static let specimenLabels = ["Save Bundle", "Submit", "Saved!", "Learn more", "Click here", "Open user__workspace_hash"]
}

/// Refines what the microcopy check flags.
struct MicrocopyRefinement: CraftDomainRefinement {
    let domain = CraftDomain.microcopy
    let question = "How strict should the copy rules be?"
    let specimen = WizardSpecimenKind.microcopyCheck

    private static let exclamationKey = "forbidExclamationMarks"
    private static let machineIDKey = "forbidMachineIdsInUI"
    private static let vagueKey = "vagueLabelList"
    private static let customList = "custom"

    private enum VagueList: String, CaseIterable {
        case relaxed, standard, strict

        var label: String { rawValue.capitalized }

        var labels: [String] {
            switch self {
            case .relaxed: ["Click here"]
            case .standard: MicrocopyRuleSpec.defaults.forbidVagueCtas
            case .strict: MicrocopyRuleSpec.defaults.forbidVagueCtas + ["Learn more", "Read more", "Continue", "Confirm"]
            }
        }

        /// The list a set of rules uses. Nil for a list a person wrote themselves.
        init?(matching rules: MicrocopyRuleSpec) {
            let wanted = Set(rules.forbidVagueCtas.map { $0.lowercased() })
            guard let match = Self.allCases.first(where: { Set($0.labels.map { $0.lowercased() }) == wanted }) else { return nil }
            self = match
        }
    }

    func directions(for system: DesignSystemModel) -> [WizardVisualOption] {
        [
            voiceDirection("relaxed", "Relaxed voice", "Allows exclamation marks. Flags Click here only.", list: .relaxed, forbidExclamation: false, on: system),
            voiceDirection("standard", "Standard voice", "No exclamation marks. Flags Click here, Submit, OK and Done.", list: .standard, forbidExclamation: true, on: system),
            voiceDirection("strict", "Strict voice", "Standard, and also flags Learn more, Read more, Continue and Confirm.", list: .strict, forbidExclamation: true, on: system)
        ]
    }

    private func voiceDirection(_ slug: String, _ title: String, _ subtitle: String, list: VagueList, forbidExclamation: Bool, on system: DesignSystemModel) -> WizardVisualOption {
        let values = [
            Self.vagueKey: list.rawValue,
            Self.exclamationKey: forbidExclamation ? "true" : "false",
            Self.machineIDKey: "true"
        ]
        let rules = applying(values, to: system).microcopyRules
        let flagged = MicrocopyLinter.specimenLabels.filter { !MicrocopyLinter.lint(text: $0, rules: rules).isEmpty }.count
        return direction(
            slug, title, subtitle, values: values, on: system,
            metrics: ["Flags \(flagged) of \(MicrocopyLinter.specimenLabels.count) sample labels"]
        )
    }

    func controls(for system: DesignSystemModel) -> [WizardControlSpec] {
        let rules = system.microcopyRules
        let current = VagueList(matching: rules)
        let lists = VagueList.allCases.map(\.rawValue) + (current == nil ? [Self.customList] : [])
        let labels = VagueList.allCases.map(\.label) + (current == nil ? ["Custom"] : [])
        return [
            WizardControlSpec(key: Self.vagueKey, label: "Vague labels flagged", kind: .segmented, value: current?.rawValue ?? Self.customList, options: lists, optionLabels: labels),
            WizardControlSpec(key: Self.exclamationKey, label: "Flag exclamation marks", kind: .toggle, value: rules.forbidExclamationMarks ? "true" : "false"),
            WizardControlSpec(key: Self.machineIDKey, label: "Flag machine IDs in copy", kind: .toggle, value: rules.forbidMachineIdsInUI ? "true" : "false")
        ]
    }

    func set(_ key: String, to value: String, in system: inout DesignSystemModel) -> Bool {
        switch key {
        case Self.vagueKey:
            if value == Self.customList { return true }
            guard let list = VagueList(rawValue: value) else { return false }
            system.microcopyRules.forbidVagueCtas = list.labels
        case Self.exclamationKey:
            guard let flag = controlFlag(value) else { return false }
            system.microcopyRules.forbidExclamationMarks = flag
        case Self.machineIDKey:
            guard let flag = controlFlag(value) else { return false }
            system.microcopyRules.forbidMachineIdsInUI = flag
        default:
            return false
        }
        return true
    }

    func carry(from draft: DesignSystemModel, into system: inout DesignSystemModel) {
        system.microcopyRules = draft.microcopyRules
    }
}
