import Foundation

/// The panels that can share the dock at the window's side.
public enum DockPanel: String, CaseIterable, Identifiable, Sendable {
    case assistant
    case inspector

    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }
}

/// The fields of the Inspect tab's live override: a CSS variable to change on the page,
/// and the design token that takes the value on commit.
public struct TokenOverrideDraft: Equatable, Sendable {
    public static let defaultVariable = "--color-accent"
    public static let defaultTokenName = "color.accent"

    public var variable: String { didSet { if variable != oldValue { committedNote = "" } } }
    public var tokenName: String { didSet { if tokenName != oldValue { committedNote = "" } } }
    public var value: String { didSet { if value != oldValue { committedNote = "" } } }
    /// What the last commit did. Cleared after an edit or a new selection.
    public var committedNote: String

    public init(
        variable: String = TokenOverrideDraft.defaultVariable,
        tokenName: String = TokenOverrideDraft.defaultTokenName,
        value: String = "",
        committedNote: String = ""
    ) {
        self.variable = variable
        self.tokenName = tokenName
        self.value = value
        self.committedNote = committedNote
    }

    /// A commit needs a token to change and a value to give it.
    public var canCommit: Bool {
        !tokenName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Points the fields at the element the person picked. An element with no color keeps the value.
    public mutating func fill(from element: InspectedElementSnapshot) {
        variable = element.suggestedCssVar.flatMap { $0.isEmpty ? nil : $0 } ?? Self.defaultVariable
        tokenName = element.suggestedTokenName.flatMap { $0.isEmpty ? nil : $0 }
            ?? element.matchedTokens.keys.sorted().first
            ?? Self.defaultTokenName
        if !element.computedColorHex.isEmpty {
            value = element.computedColorHex
        } else if !element.computedBackgroundHex.isEmpty {
            value = element.computedBackgroundHex
        }
        committedNote = ""
    }
}

/// One CSS hex color for both the inspector's swatch and its before/after comparison.
public struct InspectorColor: Equatable, Sendable {
    public let rgb: PaletteRGB
    public let opacity: Double

    public init?(_ value: String) {
        guard value.hasPrefix("#") else { return nil }
        let digits = value.dropFirst()
        guard [3, 4, 6, 8].contains(digits.count), digits.allSatisfy(\.isHexDigit) else { return nil }
        let hex = digits.count <= 4 ? digits.map { "\($0)\($0)" }.joined() : String(digits)
        rgb = PaletteRGB(hex: String(hex.prefix(6)))
        opacity = hex.count == 8 ? Double(UInt8(hex.suffix(2), radix: 16) ?? 255) / 255 : 1
    }
}

/// The change that Commit will make in the project's system, including mode-specific values.
public struct TokenOverrideReview: Equatable, Sendable {
    public let tokenName: String
    public let proposed: String
    public let original: String?
    public let commitTitle: String
    private let disabledReason: String?

    public var canCommit: Bool { disabledReason == nil }
    public var status: String { disabledReason ?? (original == nil ? "1 new token" : "1 token changed") }

    init(draft: TokenOverrideDraft, system: DesignSystemModel?, lightMode: Bool) {
        tokenName = draft.tokenName.trimmingCharacters(in: .whitespacesAndNewlines)
        proposed = draft.value.trimmingCharacters(in: .whitespacesAndNewlines)
        commitTitle = system.map { "Commit to \($0.name)" } ?? "Commit"
        let current = system?.resolvedTokenValue(named: tokenName, lightMode: lightMode, fallback: "") ?? ""
        original = current.isEmpty ? nil : current

        // Picking a resolved color must not replace a reference with a literal of the same color.
        let effective: String
        if proposed.hasPrefix("{"), proposed.hasSuffix("}"), let system {
            let name = proposed.dropFirst().dropLast().trimmingCharacters(in: .whitespacesAndNewlines)
            effective = system.resolvedTokenValue(named: name, lightMode: lightMode, fallback: proposed)
        } else {
            effective = proposed
        }
        if system == nil {
            disabledReason = "Choose a design system in Projects."
        } else if tokenName.isEmpty {
            disabledReason = "Enter a design token."
        } else if proposed.isEmpty {
            disabledReason = "Enter a proposed value."
        } else if proposed.hasPrefix("#"), InspectorColor(proposed) == nil {
            disabledReason = "Enter a valid hex color."
        } else if effective == current || InspectorColor(current).map({ $0 == InspectorColor(effective) }) == true {
            disabledReason = "No changes"
        } else {
            disabledReason = nil
        }
    }
}

public extension StudioStore {
    var inspectPrompt: String? {
        guard inspectedElement == nil else { return nil }
        if projectDesignSystem == nil { return "Choose a design system in Projects to inspect the preview." }
        if isLiveInspectMode { return "Click an element in the preview." }
        if liveRepoURL == nil { return "Run the app, then choose Inspect to pick an element." }
        return "Choose Inspect in the toolbar to pick an element."
    }

    var overrideReview: TokenOverrideReview {
        TokenOverrideReview(
            draft: appDesigner.overrideDraft, system: projectDesignSystem, lightMode: designSystemPreviewLightMode)
    }

    /// True when App Designer's inspector shows as a tab in the Assistant's dock instead of in
    /// its own pane. Two side panes leave the page too little room, so they share one dock
    /// while the Assistant is open at the window's side. Only a repository has an inspector.
    var inspectorSharesAssistantDock: Bool {
        screen == .appDesigner && appPreviewRepo != nil && aiDrawerOpen && workspaceLayout.assistantDockEdge != .bottom
    }

    /// True when the person can see the inspector: in front in the shared dock, or open in its own pane.
    var isInspectorShown: Bool {
        inspectorSharesAssistantDock ? appDesigner.dockPanel == .inspector : appDesigner.isInspectorOpen
    }

    /// Puts the panel the person chose in front of the shared dock. Choosing the inspector also
    /// opens it, so it stays in view when the dock later closes or moves to the bottom.
    func selectDockPanel(_ panel: DockPanel) {
        switch panel {
        case .assistant: appDesigner.dockPanel = .assistant
        case .inspector: appDesigner.bringInspectorForward()
        }
    }

    /// Takes the value the person typed into the Inspect tab's live override and shows it on the
    /// page. Picking an element fills the same field, and that must not change the page, so the
    /// page changes only here. Returns the task that changes the page, or nil when nothing was sent.
    @discardableResult
    func editOverrideValue(_ value: String) -> Task<Void, Never>? {
        appDesigner.overrideDraft.value = value
        let variable = appDesigner.overrideDraft.variable.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard liveRepoURL != nil, variable.hasPrefix("--"), !shown.isEmpty else { return nil }
        return Task { try? await applyAppPreviewCSSOverride(variable: variable, value: shown) }
    }

    /// Collapses the dock at the window's side. An inspector that was in front goes with it and
    /// does not come back as its own pane; one that was behind the Assistant keeps its state.
    func collapseSideDock() {
        if inspectorSharesAssistantDock, appDesigner.dockPanel == .inspector {
            appDesigner.hideInspector()
        }
        aiDrawerOpen = false
    }
}
