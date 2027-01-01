import XCTest
@testable import FerroDesignerKit

/// Refine changes one craft domain of a design system. Each domain has its own directions and
/// controls, and Apply writes that domain only.
@MainActor
final class CraftDomainRefinementTests: XCTestCase {
    private var h: ToolHarness!
    private var base: DesignSystemModel!

    override func setUp() async throws {
        h = try ToolHarness()
        base = try XCTUnwrap(h.store.activeDesignSystem)
    }

    override func tearDown() async throws {
        h.cleanUp()
        h = nil
        base = nil
    }

    // MARK: Helpers

    private var system: DesignSystemModel {
        get throws { try XCTUnwrap(h.store.activeDesignSystem) }
    }

    /// Puts the active system back to what the test started with.
    private func restoreBase() throws {
        let index = try XCTUnwrap(h.store.designSystems.firstIndex { $0.id == base.id })
        h.store.designSystems[index] = base
        _ = try h.store.persistence.saveDesignSystem(base)
    }

    private func options(_ session: WizardSession) -> [WizardVisualOption] {
        (session.currentStep?.blocks ?? []).flatMap { block -> [WizardVisualOption] in
            if case .visualOptions(_, _, _, let options) = block { return options }
            return []
        }
    }

    private func controls(_ session: WizardSession) -> [WizardControlSpec] {
        (session.currentStep?.blocks ?? []).flatMap { block -> [WizardControlSpec] in
            if case .adaptiveControls(_, let controls) = block { return controls }
            return []
        }
    }

    private func asksForFreeText(_ session: WizardSession) -> Bool {
        (session.currentStep?.blocks ?? []).contains { block in
            if case .freeformSteer = block { return true }
            return false
        }
    }

    private func start(_ domain: CraftDomain) async -> WizardSession {
        await h.store.startWizard(flow: .refineCraftDomain, goal: "Refine \(domain.label)", domainTag: domain.rawValue, present: false)
    }

    private func saved(_ session: WizardSession) throws -> WizardSession {
        try XCTUnwrap(h.store.wizardSession(id: session.id))
    }

    /// Starts a refinement, takes one direction and applies it. Returns the active system afterwards.
    private func refine(_ domain: CraftDomain, choosing pick: ([WizardVisualOption]) -> WizardVisualOption?) async throws -> DesignSystemModel {
        let session = await start(domain)
        let option = try XCTUnwrap(pick(options(session)), "\(domain) does not offer that direction")
        await h.store.advanceWizard(selection: WizardStepSelection(selectedOptionIds: [option.id]), sessionID: session.id)
        try h.store.applyWizard(try saved(session))
        return try system
    }

    private func refine(_ domain: CraftDomain, titled title: String) async throws -> DesignSystemModel {
        try await refine(domain) { offered in offered.first { $0.title == title } }
    }

    private func json<Value: Encodable>(_ value: Value) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private static func isColor(_ name: String) -> Bool { name.hasPrefix("color.") || name.hasPrefix("palette.") }
    private static func isFont(_ name: String) -> Bool { name.hasPrefix("font.") }

    /// The part of a system that one domain owns, as text two systems can be compared by.
    private func part(_ domain: CraftDomain, of system: DesignSystemModel) throws -> String {
        switch domain {
        case .colors:
            return try json([
                system.tokens.filter { $0.dtcgType == "color" || Self.isColor($0.name) }.map { "\($0.name)=\($0.value)" }.sorted(),
                system.darkTokenOverrides.filter { Self.isColor($0.key) }.map { "\($0.key)=\($0.value)" }.sorted(),
                system.lightTokenOverrides.filter { Self.isColor($0.key) }.map { "\($0.key)=\($0.value)" }.sorted(),
                system.highContrastTokenOverrides.filter { Self.isColor($0.key) }.map { "\($0.key)=\($0.value)" }.sorted()
            ])
        case .typography:
            return try json(system.fontFamilies) + json(system.typeScale)
                + json(system.tokens.filter { Self.isFont($0.name) }.map { "\($0.name)=\($0.value)" }.sorted())
        case .motion: return try json(system.motionStudio)
        case .iconography: return try json(system.iconography)
        case .dataviz: return try json(system.dataViz)
        case .microcopy: return try json(system.microcopyRules)
        }
    }

    /// Everything in a system that no domain owns.
    private func rest(of system: DesignSystemModel) throws -> String {
        var copy = system
        let owned: (String) -> Bool = { Self.isColor($0) || Self.isFont($0) }
        copy.tokens.removeAll { $0.dtcgType == "color" || owned($0.name) }
        copy.darkTokenOverrides = copy.darkTokenOverrides.filter { !owned($0.key) }
        copy.lightTokenOverrides = copy.lightTokenOverrides.filter { !owned($0.key) }
        copy.highContrastTokenOverrides = copy.highContrastTokenOverrides.filter { !owned($0.key) }
        copy.fontFamilies = [:]
        copy.typeScale = []
        copy.motionStudio = .defaults
        copy.iconography = .defaults
        copy.dataViz = .defaults
        copy.microcopyRules = .defaults
        return try json(copy)
    }

    private func hex(_ name: String, in system: DesignSystemModel, light: Bool = false) -> String {
        system.resolvedColorHex(named: name, lightMode: light, fallback: "")
    }

    // MARK: Each domain does its own job

    func testEveryDomainOffersItsOwnDirectionsAndControls() async throws {
        var titles: [CraftDomain: Set<String>] = [:]
        var keys: [CraftDomain: Set<String>] = [:]
        for domain in CraftDomain.allCases {
            let session = await start(domain)
            XCTAssertEqual(session.title, "Refine \(domain.label)")
            let offered = options(session)
            XCTAssertEqual(offered.count, 3, "\(domain)")
            for option in offered {
                let delta = option.stateDelta
                XCTAssertFalse(delta.domainValues?.isEmpty ?? true, "\(domain): '\(option.title)' must set values of its domain")
                XCTAssertNil(delta.brandHex, "\(domain): '\(option.title)' must not be a palette direction")
                XCTAssertNil(delta.neutralSeedHex)
                XCTAssertNil(delta.radiusPx)
                XCTAssertNil(delta.densityProfile)
                XCTAssertNil(delta.displayFont)
                XCTAssertNil(delta.emblemSVG)
            }
            XCTAssertFalse(asksForFreeText(session), "\(domain): no domain can act on free text")
            XCTAssertEqual(session.currentStep?.modelLabel, "", "\(domain): no model takes part, so none is named")
            titles[domain] = Set(offered.map(\.title))

            await h.store.advanceWizard(selection: WizardStepSelection(selectedOptionIds: [offered[0].id]), sessionID: session.id)
            let next = try saved(session)
            XCTAssertTrue(options(next).isEmpty, "\(domain): no palette follow-ups")
            XCTAssertFalse(asksForFreeText(next))
            XCTAssertEqual(next.currentStep?.canApply, true)
            let stepKeys = Set(controls(next).map(\.key))
            XCTAssertFalse(stepKeys.isEmpty, "\(domain)")
            let directionKeys = Set(offered.flatMap { Array(($0.stateDelta.domainValues ?? [:]).keys) })
            XCTAssertTrue(directionKeys.isSubset(of: stepKeys), "\(domain): a direction sets the controls the next step shows")
            keys[domain] = stepKeys
        }
        for first in CraftDomain.allCases {
            for second in CraftDomain.allCases where first != second {
                XCTAssertTrue(try XCTUnwrap(titles[first]).isDisjoint(with: try XCTUnwrap(titles[second])), "\(first) and \(second) offer the same direction")
                XCTAssertTrue(try XCTUnwrap(keys[first]).isDisjoint(with: try XCTUnwrap(keys[second])), "\(first) and \(second) share a control")
            }
        }
    }

    func testARefinementChangesOnlyItsDomain() async throws {
        for domain in CraftDomain.allCases {
            var results: Set<String> = []
            for index in 0..<3 {
                try restoreBase()
                let after = try await refine(domain) { offered in offered.dropFirst(index).first }
                for other in CraftDomain.allCases where other != domain {
                    XCTAssertEqual(try part(other, of: after), try part(other, of: base), "\(domain) direction \(index) changed \(other)")
                }
                XCTAssertEqual(try rest(of: after), try rest(of: base), "\(domain) direction \(index) changed something no domain owns")
                XCTAssertEqual(after.id, base.id)
                XCTAssertEqual(after.name, base.name)
                results.insert(try part(domain, of: after))
            }
            XCTAssertEqual(results.count, 3, "the three directions of \(domain) must give three different results")
            XCTAssertTrue(results.contains { $0 != (try? part(domain, of: base)) }, "\(domain) changed nothing")
        }
    }

    func testApplyKeepsALaterChangeToAnotherDomain() async throws {
        let session = await start(.typography)
        // Another domain changes after the wizard took its draft.
        let index = try XCTUnwrap(h.store.designSystems.firstIndex { $0.id == base.id })
        h.store.designSystems[index].iconography.strokeWidthPx = 2.75
        let serif = try XCTUnwrap(options(session).first { $0.stateDelta.domainValues?["displayFont"] == "Georgia" })
        await h.store.advanceWizard(selection: WizardStepSelection(selectedOptionIds: [serif.id]), sessionID: session.id)
        try h.store.applyWizard(try saved(session))

        let after = try system
        XCTAssertEqual(after.iconography.strokeWidthPx, 2.75, "Apply writes the refined domain only")
        XCTAssertEqual(after.fontFamilies["display"], "Georgia")
        let onDisk = try XCTUnwrap(h.store.persistence.loadDesignSystems().first { $0.id == base.id })
        XCTAssertEqual(onDisk.fontFamilies["display"], "Georgia")
        XCTAssertEqual(onDisk.iconography.strokeWidthPx, 2.75)
        XCTAssertTrue(try saved(session).applied)
    }

    func testControlsOfAnotherDomainAreIgnored() async throws {
        let session = await start(.typography)
        let before = try XCTUnwrap(session.accumulatedDraft.designSystem)
        h.store.updateWizardControl(key: "brandHex", value: "#ff0000", sessionID: session.id)
        h.store.updateWizardControl(key: "radiusPx", value: "0", sessionID: session.id)
        h.store.updateWizardControl(key: "strokeWidthPx", value: "3", sessionID: session.id)
        XCTAssertEqual(try saved(session).accumulatedDraft.designSystem, before)

        h.store.updateWizardControl(key: "monoFont", value: "Menlo", sessionID: session.id)
        XCTAssertEqual(try saved(session).accumulatedDraft.designSystem?.fontFamilies["mono"], "Menlo")
    }

    // MARK: A refinement starts from one system

    func testGoingBackGivesTheSystemTheRefinementStartedFrom() async throws {
        let session = await start(.colors)
        let offered = options(session)
        let tinted = try XCTUnwrap(offered.first { $0.title == "Tinted neutrals" })
        let vivid = try XCTUnwrap(offered.first { $0.title == "More vivid accent" })
        await h.store.advanceWizard(selection: WizardStepSelection(selectedOptionIds: [tinted.id]), sessionID: session.id)
        h.store.wizardGoBack(sessionID: session.id)
        XCTAssertEqual(try saved(session).accumulatedDraft.designSystem, base)

        await h.store.advanceWizard(selection: WizardStepSelection(selectedOptionIds: [vivid.id]), sessionID: session.id)
        let draft = try XCTUnwrap(try saved(session).accumulatedDraft.designSystem)
        XCTAssertEqual(hex("color.canvas", in: draft), hex("color.canvas", in: base), "the direction taken first is gone")
        XCTAssertNotEqual(hex("color.accent", in: draft), hex("color.accent", in: base))
    }

    func testAControlChangesTheSystemTheRefinementStartedFrom() async throws {
        let session = await start(.colors)
        await h.store.advanceWizard(selection: WizardStepSelection(), sessionID: session.id)
        h.store.updateWizardControl(key: "neutralTint", value: "tinted", sessionID: session.id)
        let tinted = try XCTUnwrap(try saved(session).accumulatedDraft.designSystem)
        XCTAssertNotEqual(hex("color.canvas", in: tinted), hex("color.canvas", in: base))
        h.store.updateWizardControl(key: "neutralTint", value: "keep", sessionID: session.id)
        XCTAssertEqual(try saved(session).accumulatedDraft.designSystem, base, "“As is” gives the neutrals back")

        // A slider moved twice ends where one move ends.
        h.store.updateWizardControl(key: "accentVividness", value: "40", sessionID: session.id)
        h.store.updateWizardControl(key: "accentVividness", value: "60", sessionID: session.id)
        let twice = try XCTUnwrap(try saved(session).accumulatedDraft.designSystem)
        let other = await start(.colors)
        h.store.updateWizardControl(key: "accentVividness", value: "60", sessionID: other.id)
        XCTAssertEqual(twice, try saved(other).accumulatedDraft.designSystem)
    }

    func testTheSecondStepShowsWhatWasChosen() async throws {
        let session = await start(.typography)
        let untouched = try await steppedPastDirections(.typography)
        let before = try XCTUnwrap(controls(untouched).first { $0.key == "displayFont" })
        let serif = try XCTUnwrap(options(session).first { $0.title == "Editorial serif" })
        await h.store.advanceWizard(selection: WizardStepSelection(selectedOptionIds: [serif.id]), sessionID: session.id)
        let display = try XCTUnwrap(controls(try saved(session)).first { $0.key == "displayFont" })
        XCTAssertEqual(display.value, "Georgia")
        XCTAssertTrue(display.options.contains(before.value), "the family the system had stays on offer: \(display.options)")
        XCTAssertEqual(display.label(forOption: "System UI"), "System UI", "a family shows its own name")
    }

    private func steppedPastDirections(_ domain: CraftDomain) async throws -> WizardSession {
        let session = await start(domain)
        await h.store.advanceWizard(selection: WizardStepSelection(), sessionID: session.id)
        return try saved(session)
    }

    func testASessionSavedBeforeBaselinesStartsFromItsDraft() async throws {
        var session = await start(.iconography)
        session.refinementBaseline = nil
        AdaptiveWizardEngine.updateLiveDraft(&session, controlKey: "strokeWidthPx", value: "2.5")
        XCTAssertEqual(session.accumulatedDraft.designSystem?.iconography.strokeWidthPx, 2.5)
        XCTAssertEqual(session.refinementBaseline, base)
    }

    // MARK: What each domain changes

    func testColorsOfferOnlyMovesThatChangeSomething() async throws {
        // Pure red is the most vivid colour its lightness and hue allow, so it cannot get more vivid.
        let index = try XCTUnwrap(h.store.designSystems.firstIndex { $0.id == base.id })
        let token = try XCTUnwrap(base.tokens.firstIndex { $0.name == "color.accent" })
        h.store.designSystems[index].tokens[token].value = "#ff0000"
        let edge = try system

        let offered = options(await start(.colors))
        XCTAssertEqual(offered.map(\.title), ["Calmer accent", "Tinted neutrals", "Pure grey neutrals"])
        for option in offered {
            XCTAssertNotEqual(ColorsRefinement().applying(option.stateDelta.domainValues ?? [:], to: edge), edge, option.title)
            XCTAssertNotEqual(option.metrics, ["Current setting"])
        }
    }

    func testAnAccentChangeReachesEveryVariant() async throws {
        let index = try XCTUnwrap(h.store.designSystems.firstIndex { $0.id == base.id })
        h.store.designSystems[index].adoptDerivedColors(ColorScience.deriveThemeTwins(brandHex: "#3b82f6"), .replacingColors)
        let derived = try system
        XCTAssertEqual(derived.themeVariants, [.dark, .light, .highContrast])

        let session = await start(.colors)
        let calmer = try XCTUnwrap(options(session).first { $0.title == "Calmer accent" })
        await h.store.advanceWizard(selection: WizardStepSelection(selectedOptionIds: [calmer.id]), sessionID: session.id)
        try h.store.applyWizard(try saved(session))
        let after = try system
        for variant in derived.themeVariants {
            let was = OklchColor(hex: derived.resolvedColorHex(named: "color.accent", variant: variant, fallback: ""))
            let accent = after.resolvedColorHex(named: "color.accent", variant: variant, fallback: "")
            XCTAssertLessThan(OklchColor(hex: accent).c, was.c, "\(variant) is calmer too")
            XCTAssertEqual(OklchColor(hex: accent).l, was.l, accuracy: 0.02, "\(variant) keeps its lightness")
            XCTAssertEqual(
                after.resolvedColorHex(named: "color.focus.ring", variant: variant, fallback: ""), accent,
                "\(variant): a colour that copies the accent follows it"
            )
            let onAccent = after.resolvedColorHex(named: "color.on.accent", variant: variant, fallback: "")
            XCTAssertGreaterThanOrEqual(PaletteRGB.wcagContrastRatio(PaletteRGB(hex: onAccent), PaletteRGB(hex: accent)), 4.5, "\(variant)")
            for name in ["color.success", "color.warning", "color.danger", "color.canvas", "color.text.primary"] {
                XCTAssertEqual(
                    after.resolvedColorHex(named: name, variant: variant, fallback: ""),
                    derived.resolvedColorHex(named: name, variant: variant, fallback: ""), "\(name) in \(variant)"
                )
            }
        }
    }

    func testTintedNeutralsKeepTextReadable() async throws {
        let tinted = try await refine(.colors, titled: "Tinted neutrals")
        for light in [false, true] {
            let text = PaletteRGB(hex: hex("color.text.primary", in: tinted, light: light))
            let canvas = PaletteRGB(hex: hex("color.canvas", in: tinted, light: light))
            let was = PaletteRGB.wcagContrastRatio(
                PaletteRGB(hex: hex("color.text.primary", in: base, light: light)), PaletteRGB(hex: hex("color.canvas", in: base, light: light))
            )
            XCTAssertEqual(PaletteRGB.wcagContrastRatio(text, canvas), was, accuracy: was * 0.06, "lightness stays, so contrast stays close")
        }
        XCTAssertEqual(OklchColor(hex: hex("color.canvas", in: tinted)).h, OklchColor(hex: hex("color.accent", in: base)).h, accuracy: 12)
        XCTAssertEqual(hex("color.surface", in: tinted, light: true), "#ffffff", "pure white stays")
    }

    func testTypographyKeepsWhichRowsAreHeadings() async throws {
        let geometric = try await refine(.typography, titled: "Geometric sans")
        let families = Dictionary(uniqueKeysWithValues: geometric.typeScale.map { ($0.role, $0.family) })
        let before = Dictionary(uniqueKeysWithValues: base.typeScale.map { ($0.role, $0.family) })
        XCTAssertEqual(families["Display"], "Avenir Next")
        XCTAssertEqual(families["Heading 1"], "Avenir Next", "a heading in the display family stays a display row")
        XCTAssertEqual(families["Body"], "Avenir Next")
        XCTAssertEqual(families["Code"], "Menlo")
        XCTAssertEqual(before["Code"], "IBM Plex Mono")

        try restoreBase()
        let editorial = try await refine(.typography, titled: "Editorial serif")
        let serif = Dictionary(uniqueKeysWithValues: editorial.typeScale.map { ($0.role, $0.family) })
        XCTAssertEqual(serif["Heading 1"], "Georgia")
        XCTAssertEqual(serif["Heading 2"], "System UI", "a heading in the text family stays a text row")
        XCTAssertEqual(serif["Body"], "System UI")
    }

    func testColorsKeepTheHueAndLeaveTheOtherColoursAlone() async throws {
        let accent = OklchColor(hex: hex("color.accent", in: base))
        let vivid = try await refine(.colors, titled: "More vivid accent")
        let after = OklchColor(hex: hex("color.accent", in: vivid))
        XCTAssertGreaterThan(after.c, accent.c)
        XCTAssertEqual(after.h, accent.h, accuracy: 8)
        for name in ["color.canvas", "color.surface", "color.text.primary", "color.success", "color.danger"] {
            XCTAssertEqual(hex(name, in: vivid), hex(name, in: base), name)
            XCTAssertEqual(hex(name, in: vivid, light: true), hex(name, in: base, light: true), "\(name) in light")
        }
        let onAccent = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: hex("color.on.accent", in: vivid)), PaletteRGB(hex: hex("color.accent", in: vivid)))
        XCTAssertGreaterThanOrEqual(onAccent, 4.5, "text on the new accent stays readable")

        try restoreBase()
        let calm = try await refine(.colors, titled: "Calmer accent")
        XCTAssertLessThan(OklchColor(hex: hex("color.accent", in: calm)).c, accent.c)

        try restoreBase()
        let tinted = try await refine(.colors, titled: "Tinted neutrals")
        XCTAssertEqual(hex("color.accent", in: tinted), hex("color.accent", in: base), "the accent stays")
        XCTAssertNotEqual(hex("color.canvas", in: tinted), hex("color.canvas", in: base))
        XCTAssertEqual(hex("color.danger", in: tinted), hex("color.danger", in: base))
    }

    func testTypographySetsTheFontFamilies() async throws {
        let editorial = try await refine(.typography, titled: "Editorial serif")
        XCTAssertEqual(editorial.fontFamilies["display"], "Georgia")
        XCTAssertEqual(editorial.fontFamilies["sans"], "System UI")
        if let token = editorial.tokens.first(where: { $0.name == "font.display" }) {
            XCTAssertEqual(token.value, "Georgia", "the font token follows the family")
        }
    }

    func testMotionChangesThePrimarySpringOnly() async throws {
        let lively = try await refine(.motion, titled: "Lively")
        let spring = try XCTUnwrap(lively.motionStudio.springs.first)
        XCTAssertEqual(spring.stiffness, 380)
        XCTAssertEqual(spring.damping, 20)
        XCTAssertEqual(spring.id, base.motionStudio.springs.first?.id)
        XCTAssertEqual(Array(lively.motionStudio.springs.dropFirst()), Array(base.motionStudio.springs.dropFirst()))
        XCTAssertEqual(lively.motionStudio.reducedMotion, base.motionStudio.reducedMotion)
        XCTAssertEqual(lively.motionStudio.choreographies, base.motionStudio.choreographies)
    }

    func testIconographySetsStrokeCapAndJoin() async throws {
        let bold = try await refine(.iconography, titled: "Bold")
        XCTAssertEqual(bold.iconography.strokeWidthPx, 2)
        XCTAssertEqual(bold.iconography.lineCap, "square")
        XCTAssertEqual(bold.iconography.lineJoin, "miter")
        XCTAssertEqual(bold.iconography.gridSizesPx, base.iconography.gridSizesPx)
    }

    func testDataVizBuildsItsPaletteFromASeed() async throws {
        let warm = try await refine(.dataviz, titled: "Warm palette")
        XCTAssertEqual(warm.dataViz.categoricalHexes.count, 8)
        XCTAssertNotEqual(warm.dataViz.categoricalHexes, base.dataViz.categoricalHexes)
        XCTAssertEqual(OklchColor(hex: try XCTUnwrap(warm.dataViz.categoricalHexes.first)).h, 50, accuracy: 12)
        XCTAssertEqual(warm.dataViz.axisOpacity, base.dataViz.axisOpacity)

        let session = await start(.dataviz)
        await h.store.advanceWizard(selection: WizardStepSelection(), sessionID: session.id)
        h.store.updateWizardControl(key: "axisOpacityPct", value: "50", sessionID: session.id)
        h.store.updateWizardControl(key: "gridlineOpacityPct", value: "900", sessionID: session.id)
        h.store.updateWizardControl(key: "useTabularNums", value: "false", sessionID: session.id)
        let draft = try XCTUnwrap(try saved(session).accumulatedDraft.designSystem)
        XCTAssertEqual(draft.dataViz.axisOpacity, 0.5, accuracy: 0.001)
        XCTAssertLessThanOrEqual(draft.dataViz.gridlineOpacity, 0.6, "an opacity out of range is brought into range")
        XCTAssertFalse(draft.dataViz.useTabularNums)
    }

    func testMicrocopyChangesWhatTheLinterFlags() async throws {
        let strict = try await refine(.microcopy, titled: "Strict voice")
        XCTAssertTrue(strict.microcopyRules.forbidExclamationMarks)
        XCTAssertFalse(MicrocopyLinter.lint(text: "Learn more", rules: strict.microcopyRules).isEmpty)
        XCTAssertFalse(MicrocopyLinter.lint(text: "Saved!", rules: strict.microcopyRules).isEmpty)

        try restoreBase()
        let relaxed = try await refine(.microcopy, titled: "Relaxed voice")
        XCTAssertTrue(MicrocopyLinter.lint(text: "Saved!", rules: relaxed.microcopyRules).isEmpty)
        XCTAssertTrue(MicrocopyLinter.lint(text: "Submit", rules: relaxed.microcopyRules).isEmpty)
        XCTAssertFalse(MicrocopyLinter.lint(text: "Click here", rules: relaxed.microcopyRules).isEmpty)
        XCTAssertEqual(relaxed.microcopyRules.examples, base.microcopyRules.examples, "the examples stay")
    }

    // MARK: Entry points

    func testDomainsAreReadFromTagsAndSections() {
        XCTAssertEqual(CraftDomain(tag: "Typography"), .typography)
        XCTAssertEqual(CraftDomain(tag: " dataviz "), .dataviz)
        XCTAssertNil(CraftDomain(tag: "patterns"), "page patterns have nothing to refine")
        XCTAssertNil(CraftDomain(tag: nil))
        XCTAssertEqual(CraftDomain(sectionID: 1), .colors)
        XCTAssertEqual(CraftDomain(sectionID: 2), .typography)
        XCTAssertEqual(CraftDomain(sectionID: 6), .motion)
        XCTAssertEqual(CraftDomain(sectionID: 14), .iconography)
        XCTAssertEqual(CraftDomain(sectionID: 15), .dataviz)
        XCTAssertEqual(CraftDomain(sectionID: 16), .microcopy)
        XCTAssertNil(CraftDomain(sectionID: 17))
        XCTAssertNil(CraftDomain(sectionID: 0))
        XCTAssertEqual(CraftDomain.dataviz.label, "Data Viz")
    }

    func testWizardStartNeedsAKnownDomainForARefinement() async throws {
        var res = await h.call(.wizardStart, ["flow": "refineCraftDomain"])
        XCTAssertTrue(res.isError, "a refinement needs its domain")
        XCTAssertEqual(res.body["error"]?.textValue?.contains("typography"), true, "the error lists the domains")
        res = await h.call(.wizardStart, ["flow": "refineCraftDomain", "domain_tag": "patterns"])
        XCTAssertTrue(res.isError)

        res = await h.call(.wizardStart, ["flow": "refineCraftDomain", "domain_tag": "Typography"])
        XCTAssertFalse(res.isError)
        let titles = res.body["step"]?["options"]?.arrayValue?.compactMap { $0["title"]?.textValue } ?? []
        XCTAssertTrue(titles.contains("Editorial serif"), "\(titles)")

        let described = try XCTUnwrap(StudioCapabilityCatalog.descriptor(for: .wizardStart)?.inputProperties["domain_tag"]?["description"])
        for domain in CraftDomain.allCases {
            XCTAssertTrue(described.contains(domain.rawValue), described)
        }
    }

    func testSessionsSavedBeforeStillDecode() throws {
        let delta = try JSONDecoder().decode(WizardStateDelta.self, from: Data(##"{"brandHex":"#112233"}"##.utf8))
        XCTAssertEqual(delta.brandHex, "#112233")
        XCTAssertNil(delta.domainValues)
        let control = try JSONDecoder().decode(
            WizardControlSpec.self,
            from: Data(#"{"id":"a","key":"a","label":"A","kind":"segmented","value":"x","options":["x","y"],"unit":""}"#.utf8)
        )
        XCTAssertNil(control.optionLabels)
        XCTAssertEqual(control.label(forOption: "opacity-fade"), "Opacity-Fade", "without labels an option shows as before")
    }

    func testSlidersSnapToTheirStepAndMarkOnlyShortScales() throws {
        let vividness = WizardControlSpec(
            key: "accentVividness", label: "Accent vividness", kind: .slider, value: "70",
            minValue: 10, maxValue: 100, step: 1, unit: "%"
        )
        XCTAssertEqual(vividness.snapped(69.6), "70")
        XCTAssertEqual(vividness.snapped(3), "10", "a value below the scale stops at its start")
        XCTAssertEqual(vividness.snapped(250), "100", "a value above the scale stops at its end")
        XCTAssertFalse(vividness.marksEachStep, "ninety marks would be a wall of ticks")

        let stroke = WizardControlSpec(
            key: "strokeWidthPx", label: "Stroke width", kind: .slider, value: "1.5",
            minValue: 1, maxValue: 3, step: 0.25, unit: " px"
        )
        XCTAssertEqual(stroke.snapped(1.6), "1.50")
        XCTAssertEqual(stroke.snapped(1.9), "2.00")
        XCTAssertTrue(stroke.marksEachStep, "eight steps read well as marks")

        let stiffness = WizardControlSpec(
            key: "springStiffness", label: "Stiffness", kind: .slider, value: "260",
            minValue: 80, maxValue: 600, step: 10
        )
        XCTAssertEqual(stiffness.snapped(263), "260")
        XCTAssertEqual(stiffness.snapped(266), "270")
        XCTAssertFalse(stiffness.marksEachStep)

        let sheet = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FerroDesigner/AdaptiveWizardSheet.swift"), encoding: .utf8)
        XCTAssertTrue(sheet.contains("ctrl.snapped("), "the sheet snaps with the control's own rule")
        XCTAssertTrue(sheet.contains("ctrl.marksEachStep"), "the sheet draws marks on short scales only")
    }

    func testTheActivityFeedNamesASessionAsAPersonReadsIt() {
        func started(_ arguments: [String: String]) -> String {
            McpTrafficNarrator.narrate(capabilityID: .wizardStart, arguments: arguments, resultJSON: "{}", outcome: .ok).narration
        }
        XCTAssertEqual(started(["flow": "refineCraftDomain", "domain_tag": "typography"]), "Started Refine Typography.")
        XCTAssertEqual(started(["flow": "refineCraftDomain", "domain_tag": "dataviz"]), "Started Refine Data Viz.")
        XCTAssertEqual(started(["flow": "evolveDesignSystem"]), "Started Evolve Design System.")
        XCTAssertEqual(started([:]), "Started a guided session.")
        XCTAssertEqual(started(["flow": "notAFlow"]), "Started a guided session.", "an unknown flow id is not shown")
    }

    func testChoicesInOneStepUseOneKindOfControl() throws {
        let start = try XCTUnwrap(base)
        let fonts = CraftDomain.typography.refinement.controls(for: start)
        XCTAssertTrue(fonts.contains { $0.options.count > WizardControlSpec.mostSegments })
        XCTAssertTrue(fonts.showsChoicesAsMenus, "one long list makes every font choice a menu")

        for domain in [CraftDomain.colors, .motion, .iconography, .microcopy] {
            XCTAssertFalse(
                domain.refinement.controls(for: start).showsChoicesAsMenus,
                "\(domain.label) has short lists, which fit as segments"
            )
        }

        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FerroDesigner")
        let sheet = try String(contentsOf: sources.appendingPathComponent("AdaptiveWizardSheet.swift"), encoding: .utf8)
        XCTAssertTrue(sheet.contains("controls.showsChoicesAsMenus"), "the step decides, not each control")
        XCTAssertTrue(sheet.contains("StudioMenuPicker("), "a menu uses the app's own picker")
        XCTAssertFalse(sheet.contains(".pickerStyle(.menu)"), "no system pop-up in the sheet")
    }

    func testTheAppShowsRefinementsByDomain() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FerroDesigner")
        let tab = try String(contentsOf: sources.appendingPathComponent("DesignSystemStudioView.swift"), encoding: .utf8)
        XCTAssertTrue(tab.contains("CraftDomain(sectionID: activeSectionID)"))
        XCTAssertTrue(tab.contains("Button(\"Refine \\(domain.label)…\")"), "the menu names the domain as a person reads it")
        XCTAssertFalse(tab.contains("craftDomainTag"), "the tab keeps no second list of domains")

        let sheet = try String(contentsOf: sources.appendingPathComponent("AdaptiveWizardSheet.swift"), encoding: .utf8)
        XCTAssertTrue(sheet.contains("Text(s.title)"), "the sheet is titled by what it refines")
        XCTAssertTrue(sheet.contains("opt.stateDelta.domainValues"), "choosing a direction updates the preview")
        XCTAssertTrue(sheet.contains("ctrl.label(forOption:"), "options show their labels")
        for specimen in ["case .typeSpecimen", "case .iconStroke", "case .microcopyCheck"] {
            XCTAssertTrue(sheet.contains(specimen), "\(specimen) must be drawn")
        }
    }
}
