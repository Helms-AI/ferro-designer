import Foundation
import CryptoKit

// MARK: - Adaptive Iterative Wizard Contracts

public enum WizardFlowKind: String, CaseIterable, Codable, Equatable, Sendable, Identifiable {
    case creativeDirection
    case newDesignSystem
    case evolveDesignSystem
    case extractRepoSystem
    case adaptReferenceDNA
    case newProjectOnboarding
    case healAppDrift
    case refineCraftDomain
    case cutReleaseRollout
    case refineAssetForge

    public var id: String { rawValue }

    /// The flows a person or a tool can start. Healing drift has no wizard: it stages a repository's
    /// fixes for review. `healAppDrift` stays a case so a session saved before that still decodes.
    public static var startable: [WizardFlowKind] { allCases.filter { $0 != .healAppDrift } }

    public var title: String {
        switch self {
        case .creativeDirection: return "Creative Direction"
        case .newDesignSystem: return "New Design System"
        case .evolveDesignSystem: return "Evolve Design System"
        case .extractRepoSystem: return "Extract from Repo"
        case .adaptReferenceDNA: return "Adapt Reference DNA"
        case .newProjectOnboarding: return "New Project"
        case .healAppDrift: return "Heal App Drift"
        case .refineCraftDomain: return "Refine Craft Domain"
        case .cutReleaseRollout: return "Release Rollout"
        case .refineAssetForge: return "Refine Asset"
        }
    }

    /// What a session of this flow is called. A refinement is named after the domain it changes.
    public func sessionTitle(domainTag: String?) -> String {
        if self == .refineCraftDomain, let domain = CraftDomain(tag: domainTag) {
            return "Refine \(domain.label)"
        }
        return title
    }
}

public enum WizardControlKind: String, Codable, Equatable, Sendable {
    case slider
    case segmented
    case toggle
    case colorSeed
}

public struct WizardControlSpec: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let key: String
    public let label: String
    public let kind: WizardControlKind
    public var value: String
    public let options: [String]
    public let minValue: Double?
    public let maxValue: Double?
    public let step: Double?
    public let unit: String
    /// What each option shows, in the order of `options`. Nil in a session saved before labels existed.
    public let optionLabels: [String]?

    public init(
        id: String? = nil,
        key: String,
        label: String,
        kind: WizardControlKind,
        value: String,
        options: [String] = [],
        optionLabels: [String]? = nil,
        minValue: Double? = nil,
        maxValue: Double? = nil,
        step: Double? = nil,
        unit: String = ""
    ) {
        self.id = id ?? key
        self.key = key
        self.label = label
        self.kind = kind
        self.value = value
        self.options = options
        self.optionLabels = optionLabels
        self.minValue = minValue
        self.maxValue = maxValue
        self.step = step
        self.unit = unit
    }

    /// The most options a choice shows side by side as segments. A longer list becomes a menu.
    public static let mostSegments = 4

    /// The most steps a slider marks one by one. A longer scale would draw a wall of ticks.
    public static let mostMarkedSteps = 12

    /// True when a slider's scale is short enough to mark each step.
    public var marksEachStep: Bool {
        guard let low = minValue, let high = maxValue, let step, step > 0, high > low else { return false }
        return ((high - low) / step).rounded() <= Double(Self.mostMarkedSteps)
    }

    /// A slider position as the value the control stores: on its nearest step and inside its scale.
    public func snapped(_ position: Double) -> String {
        let low = minValue ?? 0
        let high = maxValue ?? 100
        let step = step ?? 1
        let onStep = step > 0 ? low + ((position - low) / step).rounded() * step : position
        return String(format: step < 1 ? "%.2f" : "%.0f", min(high, max(low, onStep)))
    }

    /// What an option shows: its label, or the option with capitals when the control has no labels.
    public func label(forOption option: String) -> String {
        if let labels = optionLabels, let index = options.firstIndex(of: option), labels.indices.contains(index) {
            return labels[index]
        }
        return option.capitalized
    }
}

public extension Array where Element == WizardControlSpec {
    /// True when the choices of one step show as menus: one of them has more options than fit as
    /// segments. Every choice in the step then uses the same control, so a form keeps one grammar.
    var showsChoicesAsMenus: Bool {
        contains { $0.kind == .segmented && $0.options.count > WizardControlSpec.mostSegments }
    }
}

public enum WizardSpecimenKind: String, Codable, Equatable, Sendable {
    case designSystemTwin
    case componentMatrix
    case oklchClusters
    case migrationDiff
    case chartColorblind
    case motionSpring
    case svgEmblem
    case repoList
    case releaseSummary
    case typeSpecimen
    case iconStroke
    case microcopyCheck
}

public struct WizardStateDelta: Codable, Equatable, Sendable {
    public var brandHex: String?
    public var neutralSeedHex: String?
    public var radiusPx: Int?
    public var densityProfile: DensityProfile?
    public var displayFont: String?
    public var sansFont: String?
    public var monoFont: String?
    public var emblemSVG: String?
    public var repoFullNames: [String]?
    public var releaseBump: SemVerBump?
    public var strokeWidthPx: Double?
    public var reducedMotionStrategy: String?
    public var guardrailMaxBadges: Int?
    public var summaryTag: String?
    /// Control values of one craft domain, by control key. Only a refinement of that domain reads them.
    public var domainValues: [String: String]?

    public init(
        brandHex: String? = nil,
        neutralSeedHex: String? = nil,
        radiusPx: Int? = nil,
        densityProfile: DensityProfile? = nil,
        displayFont: String? = nil,
        sansFont: String? = nil,
        monoFont: String? = nil,
        emblemSVG: String? = nil,
        repoFullNames: [String]? = nil,
        releaseBump: SemVerBump? = nil,
        strokeWidthPx: Double? = nil,
        reducedMotionStrategy: String? = nil,
        guardrailMaxBadges: Int? = nil,
        summaryTag: String? = nil,
        domainValues: [String: String]? = nil
    ) {
        self.domainValues = domainValues
        self.brandHex = brandHex
        self.neutralSeedHex = neutralSeedHex
        self.radiusPx = radiusPx
        self.densityProfile = densityProfile
        self.displayFont = displayFont
        self.sansFont = sansFont
        self.monoFont = monoFont
        self.emblemSVG = emblemSVG
        self.repoFullNames = repoFullNames
        self.releaseBump = releaseBump
        self.strokeWidthPx = strokeWidthPx
        self.reducedMotionStrategy = reducedMotionStrategy
        self.guardrailMaxBadges = guardrailMaxBadges
        self.summaryTag = summaryTag
    }
}

public struct WizardVisualOption: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let swatches: [String]
    public let previewText: String?
    public let emblemSVG: String?
    public let metrics: [String]
    public let stateDelta: WizardStateDelta

    public init(
        id: String,
        title: String,
        subtitle: String,
        swatches: [String] = [],
        previewText: String? = nil,
        emblemSVG: String? = nil,
        metrics: [String] = [],
        stateDelta: WizardStateDelta = WizardStateDelta()
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.swatches = swatches
        self.previewText = previewText
        self.emblemSVG = emblemSVG
        self.metrics = Array(metrics.prefix(2))
        self.stateDelta = stateDelta
    }
}

public enum WizardBlock: Codable, Equatable, Sendable, Identifiable {
    case visualOptions(id: String, promptLabel: String, multiSelect: Bool, options: [WizardVisualOption])
    case adaptiveControls(id: String, controls: [WizardControlSpec])
    case liveSpecimen(id: String, kind: WizardSpecimenKind)
    case freeformSteer(id: String, label: String, placeholder: String)

    public var id: String {
        switch self {
        case .visualOptions(let id, _, _, _): return id
        case .adaptiveControls(let id, _): return id
        case .liveSpecimen(let id, _): return id
        case .freeformSteer(let id, _, _): return id
        }
    }
}

public struct WizardAccumulatedDraft: Codable, Equatable, Sendable {
    public var designSystem: DesignSystemModel?
    public var emblemSVG: String?
    public var projectName: String?
    public var repoFullNames: [String]
    public var migrationPatch: RepoDriftPatch?
    public var releaseVersion: String?
    public var selectedOptionIds: [String]
    public var controlValues: [String: String]
    public var summaryTrail: [String]

    public init(
        designSystem: DesignSystemModel? = nil,
        emblemSVG: String? = nil,
        projectName: String? = nil,
        repoFullNames: [String] = [],
        migrationPatch: RepoDriftPatch? = nil,
        releaseVersion: String? = nil,
        selectedOptionIds: [String] = [],
        controlValues: [String: String] = [:],
        summaryTrail: [String] = []
    ) {
        self.designSystem = designSystem
        self.emblemSVG = emblemSVG
        self.projectName = projectName
        self.repoFullNames = repoFullNames
        self.migrationPatch = migrationPatch
        self.releaseVersion = releaseVersion
        self.selectedOptionIds = selectedOptionIds
        self.controlValues = controlValues
        self.summaryTrail = summaryTrail
    }
}

public struct WizardStepSelection: Codable, Equatable, Sendable {
    public let selectedOptionIds: [String]
    public let controlOverrides: [String: String]
    public let freeformText: String

    public init(
        selectedOptionIds: [String] = [],
        controlOverrides: [String: String] = [:],
        freeformText: String = ""
    ) {
        self.selectedOptionIds = selectedOptionIds
        self.controlOverrides = controlOverrides
        self.freeformText = freeformText
    }
}

public struct WizardStepDecision: Codable, Equatable, Sendable {
    public let stepIndex: Int
    public let selectedOptionIds: [String]
    public let controlOverrides: [String: String]
    public let freeformText: String
    public let summary: String
    public let previousDraft: WizardAccumulatedDraft

    public init(
        stepIndex: Int,
        selectedOptionIds: [String],
        controlOverrides: [String: String],
        freeformText: String,
        summary: String,
        previousDraft: WizardAccumulatedDraft
    ) {
        self.stepIndex = stepIndex
        self.selectedOptionIds = selectedOptionIds
        self.controlOverrides = controlOverrides
        self.freeformText = freeformText
        self.summary = summary
        self.previousDraft = previousDraft
    }
}

public struct WizardStepSpec: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let stepIndex: Int
    public let title: String
    public let question: String
    public let rationale: String
    public let blocks: [WizardBlock]
    public let canAdvance: Bool
    public let canApply: Bool
    public let primaryActionLabel: String
    public let modelLabel: String

    public init(
        id: String,
        stepIndex: Int,
        title: String,
        question: String,
        rationale: String,
        blocks: [WizardBlock],
        canAdvance: Bool,
        canApply: Bool,
        primaryActionLabel: String,
        modelLabel: String
    ) {
        self.id = id
        self.stepIndex = stepIndex
        self.title = title
        self.question = question
        self.rationale = rationale
        self.blocks = blocks
        self.canAdvance = canAdvance
        self.canApply = canApply
        self.primaryActionLabel = primaryActionLabel
        self.modelLabel = modelLabel
    }
}

public struct WizardSession: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let flow: WizardFlowKind
    public let domainTag: String?
    public let initialGoal: String
    public var steps: [WizardStepSpec]
    public var currentStepIndex: Int
    public var decisions: [WizardStepDecision]
    public var accumulatedDraft: WizardAccumulatedDraft
    public var applied: Bool
    public var updatedAt: String
    /// The system a refinement started from. Its draft is this system with the chosen control values,
    /// so a later choice replaces an earlier one. Nil for every other flow.
    public var refinementBaseline: DesignSystemModel?

    public init(
        id: String = "wiz-\(UUID().uuidString.lowercased().prefix(8))",
        flow: WizardFlowKind,
        domainTag: String? = nil,
        initialGoal: String,
        steps: [WizardStepSpec],
        currentStepIndex: Int = 0,
        decisions: [WizardStepDecision] = [],
        accumulatedDraft: WizardAccumulatedDraft,
        applied: Bool = false,
        updatedAt: String = ISO8601DateFormatter().string(from: Date()),
        refinementBaseline: DesignSystemModel? = nil
    ) {
        self.id = id
        self.flow = flow
        self.domainTag = domainTag
        self.initialGoal = initialGoal
        self.steps = steps
        self.currentStepIndex = currentStepIndex
        self.decisions = decisions
        self.accumulatedDraft = accumulatedDraft
        self.applied = applied
        self.updatedAt = updatedAt
        self.refinementBaseline = refinementBaseline
    }

    public var currentStep: WizardStepSpec? {
        guard steps.indices.contains(currentStepIndex) else { return steps.last }
        return steps[currentStepIndex]
    }

    /// The domain this session refines. Nil for every other flow, and for a tag that names no domain.
    public var craftDomain: CraftDomain? {
        flow == .refineCraftDomain ? CraftDomain(tag: domainTag) : nil
    }

    /// What the session is called on screen. A refinement is named after its domain.
    public var title: String {
        flow.sessionTitle(domainTag: domainTag)
    }
}

public enum WizardAssetActionKind: String, Codable, Equatable, Sendable {
    case regenerate
    case promote
    case export
}

public struct WizardAssetRefinement: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let promptDelta: String
    public let actionKind: WizardAssetActionKind

    public init(id: String, label: String, promptDelta: String, actionKind: WizardAssetActionKind) {
        self.id = id
        self.label = label
        self.promptDelta = promptDelta
        self.actionKind = actionKind
    }
}

// MARK: - Self-Building Adaptive Iterative Wizard Engine

public enum AdaptiveWizardEngine {
    public static func startSession(
        flow: WizardFlowKind,
        goal: String,
        domainTag: String? = nil,
        context: AssistantContext,
        initialDraft: WizardAccumulatedDraft? = nil,
        assistantEngine: (any AssistantServing)? = nil,
        routes: [CapabilityRoute] = [],
        providerGroups: [DetectedProviderGroup] = [],
        selectedModelID: String = ""
    ) async -> WizardSession {
        let trimmedGoal = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveGoal = trimmedGoal.isEmpty ? flow.title : trimmedGoal
        var draft = initialDraft ?? WizardAccumulatedDraft()
        if draft.designSystem == nil {
            draft.designSystem = context.designSystem ?? DesignSystemModel.blank(
                id: PathValidator.slugify(effectiveGoal).isEmpty ? "adaptive-system" : PathValidator.slugify(effectiveGoal),
                name: context.project?.name ?? flow.title
            )
        }
        if draft.projectName == nil {
            draft.projectName = context.project?.name
        }

        // A refinement of a known domain builds its own steps. No model takes part.
        if flow == .refineCraftDomain, let domain = CraftDomain(tag: domainTag), let baseline = draft.designSystem {
            return WizardSession(
                flow: flow,
                domainTag: domainTag,
                initialGoal: effectiveGoal,
                steps: [refinementStep(domain, stepIndex: 0, draft: draft, baseline: baseline)],
                accumulatedDraft: draft,
                refinementBaseline: baseline
            )
        }

        let step0 = await synthesizeStep(
            flow: flow,
            stepIndex: 0,
            goal: effectiveGoal,
            domainTag: domainTag,
            draft: draft,
            lastSelection: nil,
            context: context,
            assistantEngine: assistantEngine,
            routes: routes,
            providerGroups: providerGroups,
            selectedModelID: selectedModelID
        )

        return WizardSession(
            flow: flow,
            domainTag: domainTag,
            initialGoal: effectiveGoal,
            steps: [step0],
            currentStepIndex: 0,
            decisions: [],
            accumulatedDraft: draft
        )
    }

    public static func advanceSession(
        _ session: WizardSession,
        selection: WizardStepSelection,
        context: AssistantContext,
        assistantEngine: (any AssistantServing)? = nil,
        routes: [CapabilityRoute] = [],
        providerGroups: [DetectedProviderGroup] = [],
        selectedModelID: String = ""
    ) async -> WizardSession {
        var next = session
        let previousDraft = next.accumulatedDraft
        let stepIndex = next.currentStepIndex
        let currentOptions: [WizardVisualOption] = next.currentStep?.blocks.flatMap { block -> [WizardVisualOption] in
            if case .visualOptions(_, _, _, let opts) = block { return opts }
            return []
        } ?? []

        // A refinement changes its own domain only, and acts on no free text.
        let domain = next.craftDomain

        // Apply selected visual options onto accumulated draft
        var chosenTitles: [String] = []
        for optID in selection.selectedOptionIds {
            if let opt = currentOptions.first(where: { $0.id == optID }) {
                if let domain {
                    chooseDirection(opt.stateDelta.domainValues ?? [:], in: &next, domain: domain)
                } else {
                    applyStateDelta(opt.stateDelta, to: &next.accumulatedDraft)
                }
                chosenTitles.append(opt.title)
                if !next.accumulatedDraft.selectedOptionIds.contains(optID) {
                    next.accumulatedDraft.selectedOptionIds.append(optID)
                }
            }
        }

        // Apply control overrides immediately
        for key in selection.controlOverrides.keys.sorted() {
            if let value = selection.controlOverrides[key] { updateLiveDraft(&next, controlKey: key, value: value) }
        }

        // Apply freeform steer signals onto draft if meaningful
        let steer = domain == nil ? selection.freeformText.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        if !steer.isEmpty {
            applyFreeformSteer(steer, to: &next.accumulatedDraft)
        }

        // Build summary trail entry
        var summaryParts: [String] = []
        if !chosenTitles.isEmpty { summaryParts.append(chosenTitles.joined(separator: " + ")) }
        if !steer.isEmpty { summaryParts.append("\"\(wordBoundaryTrim(steer, maxLength: 42))\"") }
        let decisionSummary = summaryParts.isEmpty ? (domain?.label ?? "current tokens") : summaryParts.joined(separator: " · ")
        next.accumulatedDraft.summaryTrail.append(decisionSummary)

        next.decisions.append(WizardStepDecision(
            stepIndex: stepIndex,
            selectedOptionIds: selection.selectedOptionIds,
            controlOverrides: selection.controlOverrides,
            freeformText: steer,
            summary: decisionSummary,
            previousDraft: previousDraft
        ))

        let nextIndex = stepIndex + 1
        let nextStep: WizardStepSpec
        if let domain {
            let start = baseline(of: &next)
            nextStep = refinementStep(domain, stepIndex: nextIndex, draft: next.accumulatedDraft, baseline: start)
        } else {
            nextStep = await synthesizeStep(
                flow: next.flow,
                stepIndex: nextIndex,
                goal: next.initialGoal,
                domainTag: next.domainTag,
                draft: next.accumulatedDraft,
                lastSelection: selection,
                context: context,
                assistantEngine: assistantEngine,
                routes: routes,
                providerGroups: providerGroups,
                selectedModelID: selectedModelID
            )
        }

        // Trim any stale forward branch before appending adapted step
        if next.steps.count > nextIndex {
            next.steps = Array(next.steps.prefix(nextIndex))
        }
        next.steps.append(nextStep)
        next.currentStepIndex = nextIndex
        next.updatedAt = ISO8601DateFormatter().string(from: Date())
        return next
    }

    public static func goBack(_ session: WizardSession) -> WizardSession {
        var next = session
        guard let lastDecision = next.decisions.popLast() else {
            return next
        }
        next.accumulatedDraft = lastDecision.previousDraft
        next.currentStepIndex = max(0, lastDecision.stepIndex)
        if next.steps.count > next.currentStepIndex + 1 {
            next.steps = Array(next.steps.prefix(next.currentStepIndex + 1))
        }
        next.updatedAt = ISO8601DateFormatter().string(from: Date())
        return next
    }

    /// Updates a live control value and immediately reflects it in `accumulatedDraft.designSystem`.
    /// A refinement takes the controls of its own domain only.
    public static func updateLiveDraft(_ session: inout WizardSession, controlKey: String, value: String) {
        if let domain = session.craftDomain {
            var probe = baseline(of: &session)
            guard domain.refinement.set(controlKey, to: value, in: &probe) else { return }
            session.accumulatedDraft.controlValues[controlKey] = value
            rebuildRefinement(&session, domain: domain)
            session.updatedAt = ISO8601DateFormatter().string(from: Date())
            return
        }
        session.accumulatedDraft.controlValues[controlKey] = value
        session.updatedAt = ISO8601DateFormatter().string(from: Date())

        var ds = session.accumulatedDraft.designSystem ?? DesignSystemModel.blank(id: "adaptive-draft", name: session.flow.title)
        switch controlKey {
        case "brandHex":
            if isHex6(value) {
                ds.adoptDerivedColors(ColorScience.deriveThemeTwins(brandHex: value), .replacingColors)
            }
        case "radiusPx":
            if let dv = Double(value) {
                let px = Int(dv.rounded())
                applyRadius(px: max(0, min(24, px)), to: &ds)
            }
        case "densityProfile":
            if let profile = DensityProfile(rawValue: value.lowercased()) {
                ds.densityProfile = profile
            }
        case "strokeWidthPx":
            if let sw = Double(value) {
                ds.iconography.strokeWidthPx = max(0.5, min(4.0, sw))
            }
        case "reducedMotionStrategy":
            ds.motionStudio.reducedMotion.strategy = value == "instant" ? "instant" : "opacity-fade"
        case "forbidExclamationMarks":
            ds.microcopyRules.forbidExclamationMarks = (value == "true" || value == "1")
        case "forbidDoubleArrowPickers":
            ds.guardrails.forbidDoubleArrowPickers = (value == "true" || value == "1")
        case "maxBadgesPerRow":
            if let maxB = Int(value) {
                ds.guardrails.maxBadgesPerRow = max(1, min(4, maxB))
            }
        case "releaseBump":
            let bump = SemVerBump(rawValue: value.lowercased()) ?? .patch
            session.accumulatedDraft.releaseVersion = ReleaseManagerService.bumpVersion(ds.version, by: bump)
        default:
            break
        }
        session.accumulatedDraft.designSystem = ds
    }

    public static func buildProposal(from session: WizardSession) -> DesignProposal {
        var actions: [ProposalAction] = []
        if let ds = session.accumulatedDraft.designSystem {
            for key in ["color.canvas", "color.surface", "color.accent", "color.on.accent"] {
                let dark = ds.resolvedColorHex(named: key, lightMode: false, fallback: "")
                let light = ds.resolvedColorHex(named: key, lightMode: true, fallback: "")
                if !dark.isEmpty || !light.isEmpty {
                    actions.append(.updateToken(name: key, darkValue: dark.isEmpty ? nil : dark, lightValue: light.isEmpty ? nil : light))
                }
            }
        }
        if !session.accumulatedDraft.repoFullNames.isEmpty && session.flow == .newProjectOnboarding {
            actions.append(.linkRecommendedRepos(fullNames: session.accumulatedDraft.repoFullNames))
        }
        let trail = session.accumulatedDraft.summaryTrail.joined(separator: " → ")
        return DesignProposal(
            id: "prop-\(session.id)",
            title: "\(session.flow.title): \(wordBoundaryTrim(session.initialGoal, maxLength: 48))",
            detail: trail.isEmpty ? "Adaptive multi-step direction ready to commit." : trail,
            actions: actions,
            capabilityTag: CapabilitySpecialty.tokenArchitecture.rawValue
        )
    }

    /// Generates 2–3 dynamic contextual follow-up refinement chips for Asset Forge.
    public static func assetForgeNextStepSuggestions(
        currentAsset: ForgeAsset?,
        designSystem: DesignSystemModel?,
        assistantEngine: (any AssistantServing)? = nil,
        routes: [CapabilityRoute] = [],
        providerGroups: [DetectedProviderGroup] = [],
        selectedModelID: String = ""
    ) async -> [WizardAssetRefinement] {
        guard let asset = currentAsset else {
            return [
                WizardAssetRefinement(id: "ref-brand-mark", label: "Generate monochrome brand mark", promptDelta: "clean geometric monochrome brand mark icon", actionKind: .regenerate),
                WizardAssetRefinement(id: "ref-empty-state", label: "Create empty-state spot glyph", promptDelta: "minimal line-art empty state illustration", actionKind: .regenerate)
            ]
        }

        var chips: [WizardAssetRefinement] = []
        let stroke = designSystem?.iconography.strokeWidthPx ?? 1.5
        let isSquare = designSystem?.prefersSquareGeometry ?? false

        if asset.kind == .visual2d {
            chips.append(WizardAssetRefinement(
                id: "ref-tighten-stroke",
                label: "Tighten \(formatNum(stroke))px stroke",
                promptDelta: "Refine line weights strictly to \(formatNum(stroke))px stroke-width on a 24x24 optical grid",
                actionKind: .regenerate
            ))
            chips.append(WizardAssetRefinement(
                id: "ref-promote-bundle",
                label: "Promote to DS assets",
                promptDelta: "",
                actionKind: .promote
            ))
        } else {
            chips.append(WizardAssetRefinement(
                id: "ref-geometry-match",
                label: isSquare ? "Sharpen 0° chamfer edges" : "Soften silhouette bevels",
                promptDelta: isSquare ? "Use crisp rectilinear chamfer 0.0 edges matching square geometry" : "Use balanced bevels matching rounded system radii",
                actionKind: .regenerate
            ))
            chips.append(WizardAssetRefinement(
                id: "ref-export-3d",
                label: "Export asset bundle",
                promptDelta: "",
                actionKind: .export
            ))
        }

        let accent = designSystem?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: "") ?? ""
        if isHex6(accent) {
            chips.append(WizardAssetRefinement(
                id: "ref-harmonize-accent",
                label: "Harmonize with \(accent)",
                promptDelta: "Re-balance highlight and accent regions around \(accent) with strong figure-ground contrast",
                actionKind: .regenerate
            ))
        }

        return Array(chips.prefix(3))
    }

    // MARK: - Refining One Craft Domain

    /// A step of a refinement: directions first, then the domain's controls. The directions and controls
    /// come from the domain, so the step names no model.
    private static func refinementStep(
        _ domain: CraftDomain,
        stepIndex: Int,
        draft: WizardAccumulatedDraft,
        baseline: DesignSystemModel
    ) -> WizardStepSpec {
        let refinement = domain.refinement
        let stepID = "\(WizardFlowKind.refineCraftDomain.rawValue)-\(domain.rawValue)-step-\(stepIndex)"
        if stepIndex == 0 {
            return WizardStepSpec(
                id: stepID,
                stepIndex: 0,
                title: "Choose a direction",
                question: refinement.question,
                rationale: "Only \(domain.label) changes. The rest of the design system stays as it is.",
                blocks: [
                    .visualOptions(id: "opts-\(stepID)", promptLabel: "Directions", multiSelect: false, options: refinement.directions(for: baseline)),
                    .liveSpecimen(id: "spec-\(stepID)", kind: refinement.specimen)
                ],
                canAdvance: true,
                canApply: false,
                primaryActionLabel: "Next Step",
                modelLabel: ""
            )
        }
        // The controls describe the system the refinement started from, and show what was chosen since.
        let controls = refinement.controls(for: baseline).map { control -> WizardControlSpec in
            var shown = control
            if let chosen = draft.controlValues[control.key] { shown.value = chosen }
            return shown
        }
        return WizardStepSpec(
            id: stepID,
            stepIndex: stepIndex,
            title: "Fine-tune",
            question: "Fine-tune \(draft.summaryTrail.last ?? domain.label), then apply.",
            rationale: "Apply writes \(domain.label) only.",
            blocks: [
                .adaptiveControls(id: "ctrl-\(stepID)", controls: controls),
                .liveSpecimen(id: "spec-\(stepID)", kind: refinement.specimen)
            ],
            canAdvance: false,
            canApply: true,
            primaryActionLabel: "Apply Changes",
            modelLabel: ""
        )
    }

    /// The system a refinement started from. A session saved before baselines existed starts from its draft.
    private static func baseline(of session: inout WizardSession) -> DesignSystemModel {
        if let baseline = session.refinementBaseline { return baseline }
        let baseline = session.accumulatedDraft.designSystem ?? DesignSystemModel.blank(id: "adaptive-draft", name: session.flow.title)
        session.refinementBaseline = baseline
        return baseline
    }

    /// Takes a direction in place of whatever was chosen for the domain before.
    private static func chooseDirection(_ values: [String: String], in session: inout WizardSession, domain: CraftDomain) {
        let start = baseline(of: &session)
        let refinement = domain.refinement
        let keys = Set(refinement.controls(for: start).map(\.key))
        session.accumulatedDraft.controlValues = session.accumulatedDraft.controlValues.filter { !keys.contains($0.key) }
        for (key, value) in values {
            var probe = start
            if refinement.set(key, to: value, in: &probe) { session.accumulatedDraft.controlValues[key] = value }
        }
        rebuildRefinement(&session, domain: domain)
    }

    /// Builds a refinement's draft again: the system it started from, with the chosen values of its domain.
    private static func rebuildRefinement(_ session: inout WizardSession, domain: CraftDomain) {
        let start = baseline(of: &session)
        let refinement = domain.refinement
        let keys = Set(refinement.controls(for: start).map(\.key))
        let chosen = session.accumulatedDraft.controlValues.filter { keys.contains($0.key) }
        session.accumulatedDraft.designSystem = refinement.applying(chosen, to: start)
    }

    // MARK: - Dynamic Step Synthesis

    private static func synthesizeStep(
        flow: WizardFlowKind,
        stepIndex: Int,
        goal: String,
        domainTag: String?,
        draft: WizardAccumulatedDraft,
        lastSelection: WizardStepSelection?,
        context: AssistantContext,
        assistantEngine: (any AssistantServing)?,
        routes: [CapabilityRoute],
        providerGroups: [DetectedProviderGroup],
        selectedModelID: String
    ) async -> WizardStepSpec {
        let modelLabel = await resolveModelLabel(
            flow: flow,
            assistantEngine: assistantEngine,
            routes: routes,
            providerGroups: providerGroups,
            selectedModelID: selectedModelID
        )
        let ds = draft.designSystem ?? context.designSystem ?? DesignSystemModel.blank(id: "draft", name: "Draft")
        let seedHue = dynamicSeedHue(goal: goal, trail: draft.summaryTrail.joined(separator: " "), extra: lastSelection?.freeformText ?? "")

        // Step 2+: Final review & atomic commit step across flows
        if stepIndex >= 2 {
            let specimen: WizardSpecimenKind
            switch flow {
            case .extractRepoSystem: specimen = .migrationDiff
            case .cutReleaseRollout: specimen = .releaseSummary
            case .newProjectOnboarding: specimen = .repoList
            case .healAppDrift: specimen = .migrationDiff
            default: specimen = .designSystemTwin
            }
            let trailText = draft.summaryTrail.isEmpty ? "Current configuration" : draft.summaryTrail.joined(separator: " → ")
            return WizardStepSpec(
                id: "\(flow.rawValue)-step-\(stepIndex)",
                stepIndex: stepIndex,
                title: "Review & Apply",
                question: "Confirm changes derived from: \(trailText)",
                rationale: "Applies atomically to your active bundle with full ⌘Z undo support.",
                blocks: [
                    .liveSpecimen(id: "review-specimen-\(stepIndex)", kind: specimen),
                    .freeformSteer(id: "review-note-\(stepIndex)", label: "Final adjustment (optional)", placeholder: "Add a final tweak…")
                ],
                canAdvance: false,
                canApply: true,
                primaryActionLabel: flow == .cutReleaseRollout ? "Prepare Release" : "Apply Changes",
                modelLabel: modelLabel
            )
        }

        // Step 0: Initial dynamic branching options
        if stepIndex == 0 {
            let options = buildDynamicStep0Options(flow: flow, goal: goal, seedHue: seedHue, ds: ds, domainTag: domainTag, context: context)
            let specimen = initialSpecimen(for: flow)
            return WizardStepSpec(
                id: "\(flow.rawValue)-step-0",
                stepIndex: 0,
                title: step0Title(for: flow, domainTag: domainTag),
                question: step0Question(for: flow, goal: goal, domainTag: domainTag),
                rationale: "Each choice reshapes the next step's controls and live preview.",
                blocks: [
                    .visualOptions(id: "opts-\(flow.rawValue)-0", promptLabel: "Choose a starting direction", multiSelect: flow == .newProjectOnboarding, options: options),
                    .liveSpecimen(id: "spec-\(flow.rawValue)-0", kind: specimen),
                    .freeformSteer(id: "steer-\(flow.rawValue)-0", label: "Steer in your own words", placeholder: "Describe tone, density, or contrast…")
                ],
                canAdvance: true,
                canApply: false,
                primaryActionLabel: "Next Step",
                modelLabel: modelLabel
            )
        }

        // Step 1: Adapted refinement controls & follow-up choices built directly on Step 0!
        let priorSummary = draft.summaryTrail.last ?? "current tokens"
        let currentAccent = ds.resolvedColorHex(named: "color.accent", lightMode: false, fallback: OklchColor(l: 0.62, c: 0.16, h: seedHue).hexString)
        let steerSuffix = (lastSelection?.freeformText.isEmpty == false) ? " + \"\(wordBoundaryTrim(lastSelection!.freeformText, maxLength: 32))\"" : ""
        let controls = buildAdaptiveStep1Controls(ds: ds, currentAccent: currentAccent)
        let followUps = buildAdaptedFollowUpOptions(baseHue: OklchColor(hex: currentAccent).h, ds: ds, steer: lastSelection?.freeformText ?? "")
        let specimen = initialSpecimen(for: flow)

        return WizardStepSpec(
            id: "\(flow.rawValue)-step-1",
            stepIndex: 1,
            title: "Refine Details",
            question: "Fine-tune \(priorSummary)\(steerSuffix)",
            rationale: "Generated specifically from your Step 1 selection and live design system tokens.",
            blocks: [
                .adaptiveControls(id: "ctrl-\(flow.rawValue)-1", controls: controls),
                .visualOptions(id: "opts-\(flow.rawValue)-1", promptLabel: "Pairing refinement", multiSelect: false, options: followUps),
                .liveSpecimen(id: "spec-\(flow.rawValue)-1", kind: specimen),
                .freeformSteer(id: "steer-\(flow.rawValue)-1", label: "Additional guidance", placeholder: "Refine spacing, hue, or radius…")
            ],
            canAdvance: true,
            canApply: true,
            primaryActionLabel: "Review & Apply",
            modelLabel: modelLabel
        )
    }

    // MARK: - Dynamic Naming & Option Builders (Zero Hardcoded Presets)

    public static func dynamicDirectionTitle(hueDeg: Double, chroma: Double, radiusPx: Int, keyword: String?) -> String {
        let hueName: String
        switch hueDeg.truncatingRemainder(dividingBy: 360.0) {
        case 0..<28, 338..<360: hueName = "Crimson"
        case 28..<58: hueName = "Terracotta"
        case 58..<92: hueName = "Ochre"
        case 92..<138: hueName = "Sage"
        case 138..<178: hueName = "Emerald"
        case 178..<216: hueName = "Teal"
        case 216..<258: hueName = "Cobalt"
        case 258..<298: hueName = "Indigo"
        default: hueName = "Plum"
        }

        let geometryWord = radiusPx <= 2 ? "Grid" : (radiusPx <= 7 ? "Slate" : "Paper")
        if let keyword, !keyword.isEmpty {
            let cap = keyword.prefix(1).uppercased() + keyword.dropFirst()
            return "\(hueName) \(cap)"
        }
        return chroma < 0.09 ? "Muted \(hueName) \(geometryWord)" : "\(hueName) \(geometryWord)"
    }

    private static func buildDynamicStep0Options(
        flow: WizardFlowKind,
        goal: String,
        seedHue: Double,
        ds: DesignSystemModel,
        domainTag: String?,
        context: AssistantContext
    ) -> [WizardVisualOption] {
        let keyword = extractFocusKeyword(from: goal)

        if flow == .cutReleaseRollout {
            let ver = ds.version
            return SemVerBump.allCases.map { bump in
                let nextV = ReleaseManagerService.bumpVersion(ver, by: bump)
                return WizardVisualOption(
                    id: "bump-\(bump.rawValue)",
                    title: "\(bump.label) · v\(nextV)",
                    subtitle: "Updates lock SHA-256, DTCG 2025.10, and llms.txt contracts.",
                    metrics: ["v\(ver) → v\(nextV)"],
                    stateDelta: WizardStateDelta(releaseBump: bump, summaryTag: bump.label)
                )
            }
        }

        let offsets: [(Double, Double, Int, DensityProfile, String, String)] = [
            (0.0, 0.11, 2, .compact, "System UI", "SF Mono"),
            (116.0, 0.15, 6, .default, "System UI", "IBM Plex Mono"),
            (228.0, 0.19, 10, .comfortable, "Georgia", "IBM Plex Mono")
        ]

        return offsets.enumerated().map { idx, spec in
            let h = (seedHue + spec.0).truncatingRemainder(dividingBy: 360.0)
            let brandHex = OklchColor(l: 0.58, c: spec.1, h: h).hexString
            let neutralHex = OklchColor(l: 0.22, c: min(spec.1 * 0.14, 0.026), h: h).hexString
            let twins = ColorScience.deriveThemeTwins(brandHex: brandHex, neutralSeedHex: neutralHex)
            let title = dynamicDirectionTitle(hueDeg: h, chroma: spec.1, radiusPx: spec.2, keyword: idx == 0 ? keyword : nil)
            let svg = synthesizeEmblemSVG(
                accentHex: twins.dark["color.accent"] ?? brandHex,
                surfaceHex: twins.dark["color.surface"] ?? "#131720",
                radiusPx: spec.2,
                variant: idx
            )
            let wcag = PaletteRGB.wcagContrastRatio(
                PaletteRGB(hex: twins.dark["color.text.primary"] ?? "#f1f5f9"),
                PaletteRGB(hex: twins.dark["color.canvas"] ?? "#0b0d12")
            )
            let apca = abs(ColorScience.apcaContrast(
                text: PaletteRGB(hex: twins.dark["color.text.primary"] ?? "#f1f5f9"),
                background: PaletteRGB(hex: twins.dark["color.canvas"] ?? "#0b0d12")
            ))
            return WizardVisualOption(
                id: "dir-\(idx + 1)-\(Int(h.rounded()))",
                title: title,
                subtitle: "\(spec.3.label) rhythm · \(spec.2)px corners · \(spec.4)",
                swatches: [
                    twins.dark["color.canvas"] ?? "#0b0d12",
                    twins.dark["color.surface"] ?? "#131720",
                    twins.dark["color.accent"] ?? brandHex,
                    twins.dark["color.text.primary"] ?? "#f1f5f9"
                ],
                previewText: "\(spec.4) · Aa Bb Cc · 012345",
                emblemSVG: SVGSanitizer.sanitize(svg),
                metrics: [
                    "Text \(ContrastLevel.ratioText(wcag))",
                    ContrastLevel.lcText(apca)
                ],
                stateDelta: WizardStateDelta(
                    brandHex: brandHex,
                    neutralSeedHex: neutralHex,
                    radiusPx: spec.2,
                    densityProfile: spec.3,
                    displayFont: spec.4,
                    sansFont: "System UI",
                    monoFont: spec.5,
                    emblemSVG: SVGSanitizer.sanitize(svg),
                    summaryTag: title
                )
            )
        }
    }

    private static func buildAdaptiveStep1Controls(ds: DesignSystemModel, currentAccent: String) -> [WizardControlSpec] {
        let curRadius = ds.prefersSquareGeometry ? 0 : 6
        return [
            WizardControlSpec(key: "brandHex", label: "Accent seed", kind: .colorSeed, value: currentAccent),
            WizardControlSpec(key: "radiusPx", label: "Corner radius", kind: .slider, value: "\(curRadius)", minValue: 0, maxValue: 16, step: 1, unit: "px"),
            WizardControlSpec(key: "densityProfile", label: "Density", kind: .segmented, value: ds.densityProfile.rawValue, options: DensityProfile.allCases.map(\.rawValue))
        ]
    }

    private static func buildAdaptedFollowUpOptions(baseHue: Double, ds: DesignSystemModel, steer: String) -> [WizardVisualOption] {
        let tight = steer.lowercased().contains("sharp") || steer.lowercased().contains("dense") || steer.lowercased().contains("tight")
        let radiusA = tight ? 0 : 4
        let radiusB = tight ? 4 : 10
        let accentA = OklchColor(l: 0.62, c: 0.14, h: baseHue).hexString
        let accentB = OklchColor(l: 0.56, c: 0.19, h: (baseHue + 18.0).truncatingRemainder(dividingBy: 360.0)).hexString
        return [
            WizardVisualOption(
                id: "refine-precision-\(radiusA)",
                title: "Restrained Contrast · \(radiusA)px",
                subtitle: "Lower chroma surfaces tuned for prolonged editing.",
                swatches: [ds.resolvedColorHex(named: "color.canvas", fallback: "#0b0d12"), accentA],
                metrics: ["\(radiusA)px radius"],
                stateDelta: WizardStateDelta(brandHex: accentA, radiusPx: radiusA, densityProfile: .compact)
            ),
            WizardVisualOption(
                id: "refine-expressive-\(radiusB)",
                title: "Vivid Focus · \(radiusB)px",
                subtitle: "Stronger accent separation on active routes and primary CTAs.",
                swatches: [ds.resolvedColorHex(named: "color.canvas", fallback: "#0b0d12"), accentB],
                metrics: ["\(radiusB)px radius"],
                stateDelta: WizardStateDelta(brandHex: accentB, radiusPx: radiusB, densityProfile: .comfortable)
            )
        ]
    }

    private static func applyStateDelta(_ delta: WizardStateDelta, to draft: inout WizardAccumulatedDraft) {
        var ds = draft.designSystem ?? DesignSystemModel.blank(id: "adaptive-draft", name: "Adaptive System")
        if let brand = delta.brandHex, isHex6(brand) {
            let twins = ColorScience.deriveThemeTwins(brandHex: brand, neutralSeedHex: delta.neutralSeedHex)
            ds.adoptDerivedColors(twins, .replacingColors)
            draft.controlValues["brandHex"] = brand
        }
        if let r = delta.radiusPx {
            applyRadius(px: r, to: &ds)
            draft.controlValues["radiusPx"] = "\(r)"
        }
        if let density = delta.densityProfile {
            ds.densityProfile = density
            draft.controlValues["densityProfile"] = density.rawValue
        }
        if let display = delta.displayFont { ds.fontFamilies["display"] = display }
        if let sans = delta.sansFont { ds.fontFamilies["sans"] = sans }
        if let mono = delta.monoFont { ds.fontFamilies["mono"] = mono }
        if let svg = delta.emblemSVG { draft.emblemSVG = SVGSanitizer.sanitize(svg) }
        if let repos = delta.repoFullNames { draft.repoFullNames = repos }
        if let bump = delta.releaseBump {
            draft.releaseVersion = ReleaseManagerService.bumpVersion(ds.version, by: bump)
            draft.controlValues["releaseBump"] = bump.rawValue
        }
        if let sw = delta.strokeWidthPx { ds.iconography.strokeWidthPx = sw }
        if let strat = delta.reducedMotionStrategy { ds.motionStudio.reducedMotion.strategy = strat }
        if let maxB = delta.guardrailMaxBadges { ds.guardrails.maxBadgesPerRow = maxB }
        draft.designSystem = ds
    }

    private static func applyFreeformSteer(_ steer: String, to draft: inout WizardAccumulatedDraft) {
        let lower = steer.lowercased()
        var ds = draft.designSystem ?? DesignSystemModel.blank(id: "adaptive-draft", name: "Adaptive System")
        if lower.contains("square") || lower.contains("sharp") || lower.contains("0px") || lower.contains("precision corner") {
            applyRadius(px: 0, to: &ds)
            draft.controlValues["radiusPx"] = "0"
        } else if lower.contains("round") || lower.contains("pill") || lower.contains("soft") {
            applyRadius(px: 10, to: &ds)
            draft.controlValues["radiusPx"] = "10"
        }
        if lower.contains("compact") || lower.contains("dense") {
            ds.densityProfile = .compact
        } else if lower.contains("airy") || lower.contains("comfortable") || lower.contains("spacious") {
            ds.densityProfile = .comfortable
        }
        draft.designSystem = ds
    }

    private static func applyRadius(px: Int, to ds: inout DesignSystemModel) {
        let updates: [(String, Int)] = [
            ("radius.sm", px == 0 ? 0 : max(2, px / 2)),
            ("radius.md", px),
            ("radius.lg", px == 0 ? 0 : px + 4),
            ("radius.control", px),
            ("card.radius", px)
        ]
        for (name, val) in updates {
            let tok = DesignToken(tier: name.hasPrefix("card.") ? .component : .primitive, name: name, dtcgType: "radius", value: "\(val)px", cssVar: "--\(name.replacingOccurrences(of: ".", with: "-"))", group: "radius")
            if let idx = ds.tokens.firstIndex(where: { $0.name == name }) {
                ds.tokens[idx] = tok
            } else {
                ds.tokens.append(tok)
            }
        }
    }

    private static func initialSpecimen(for flow: WizardFlowKind) -> WizardSpecimenKind {
        switch flow {
        case .extractRepoSystem: return .oklchClusters
        case .healAppDrift: return .migrationDiff
        case .cutReleaseRollout: return .releaseSummary
        case .newProjectOnboarding: return .repoList
        case .refineAssetForge: return .svgEmblem
        default:
            return .designSystemTwin
        }
    }

    private static func step0Title(for flow: WizardFlowKind, domainTag: String?) -> String {
        if let domainTag, !domainTag.isEmpty, flow == .refineCraftDomain {
            return "Refine \(domainTag.capitalized)"
        }
        return flow.title
    }

    private static func step0Question(for flow: WizardFlowKind, goal: String, domainTag: String?) -> String {
        let fullGoal = wordBoundaryTrim(goal, maxLength: 96)
        switch flow {
        case .creativeDirection: return "Pick a starting axis for \"\(fullGoal)\""
        case .cutReleaseRollout: return "Select the version bump for this release"
        case .extractRepoSystem: return "Choose how to normalize mined repository tokens"
        case .adaptReferenceDNA: return "Select how strongly to adapt sampled palette roles"
        case .healAppDrift: return "Prioritize which visual drift category to heal first"
        case .refineCraftDomain: return "Choose a refinement direction for \(domainTag ?? "this domain")"
        default: return "Choose a starting direction for \"\(fullGoal)\""
        }
    }

    private static func wordBoundaryTrim(_ text: String, maxLength: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxLength else { return trimmed }
        let idx = trimmed.index(trimmed.startIndex, offsetBy: maxLength)
        let prefix = trimmed[..<idx]
        if let lastSpace = prefix.lastIndex(of: " ") {
            return String(prefix[..<lastSpace]) + "…"
        }
        return String(prefix) + "…"
    }

    private static func resolveModelLabel(
        flow: WizardFlowKind,
        assistantEngine: (any AssistantServing)?,
        routes: [CapabilityRoute],
        providerGroups: [DetectedProviderGroup],
        selectedModelID: String
    ) async -> String {
        guard assistantEngine != nil else { return "Adaptive OKLCH" }
        let target = CapabilityDispatchResolver.resolveTarget(
            for: flow == .creativeDirection ? .uiDesignEye : .tokenArchitecture,
            routes: routes,
            providerGroups: providerGroups,
            selectedModelID: selectedModelID
        )
        return target.modelLabel.isEmpty ? "Adaptive OKLCH" : target.modelLabel
    }

    private static func dynamicSeedHue(goal: String, trail: String, extra: String) -> Double {
        let lower = "\(goal) \(trail) \(extra)".lowercased()
        if lower.contains("ocean") || lower.contains("cobalt") || lower.contains("blue") || lower.contains("marine") { return 238.0 }
        if lower.contains("forest") || lower.contains("emerald") || lower.contains("sage") || lower.contains("green") { return 154.0 }
        if lower.contains("amber") || lower.contains("warm") || lower.contains("sunset") || lower.contains("coral") { return 48.0 }
        if lower.contains("plum") || lower.contains("violet") || lower.contains("indigo") { return 286.0 }
        if lower.contains("crimson") || lower.contains("red") || lower.contains("signal") { return 24.0 }
        let digest = SHA256.hash(data: Data(lower.utf8))
        return (Double(Array(digest)[0]) / 255.0) * 360.0
    }

    private static func extractFocusKeyword(from goal: String) -> String? {
        let stop: Set<String> = ["with", "from", "that", "this", "your", "high", "calm", "clean", "design", "system", "make", "more", "into", "over", "goal", "direction"]
        return goal
            .lowercased()
            .split(whereSeparator: { !$0.isLetter })
            .map(String.init)
            .first { $0.count >= 5 && !stop.contains($0) }
    }

    private static func synthesizeEmblemSVG(accentHex: String, surfaceHex: String, radiusPx: Int, variant: Int) -> String {
        switch variant % 3 {
        case 0:
            return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 64 64\" width=\"64\" height=\"64\"><rect x=\"4\" y=\"4\" width=\"56\" height=\"56\" rx=\"\(radiusPx)\" fill=\"\(surfaceHex)\" stroke=\"\(accentHex)\" stroke-width=\"2\"/><path d=\"M18 44L32 18L46 44\" fill=\"none\" stroke=\"\(accentHex)\" stroke-width=\"3\"/></svg>"
        case 1:
            return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 64 64\" width=\"64\" height=\"64\"><circle cx=\"32\" cy=\"32\" r=\"26\" fill=\"\(surfaceHex)\" stroke=\"\(accentHex)\" stroke-width=\"2\"/><circle cx=\"32\" cy=\"32\" r=\"10\" fill=\"\(accentHex)\"/></svg>"
        default:
            return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 64 64\" width=\"64\" height=\"64\"><rect x=\"6\" y=\"6\" width=\"52\" height=\"52\" rx=\"\(radiusPx)\" fill=\"\(surfaceHex)\" stroke=\"\(accentHex)\" stroke-width=\"2\"/><polygon points=\"32,14 48,32 32,50 16,32\" fill=\"none\" stroke=\"\(accentHex)\" stroke-width=\"3\"/></svg>"
        }
    }

    private static func isHex6(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.count == 7 && lower.hasPrefix("#") && lower.dropFirst().allSatisfy { $0.isHexDigit }
    }

    private static func formatNum(_ v: Double) -> String {
        v.rounded() == v ? String(Int(v)) : String(format: "%.2f", v)
    }
}
