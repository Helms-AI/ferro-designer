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

    public var variable: String
    public var tokenName: String
    public var value: String
    /// What the last commit did. Empty until a commit, and again after the next element.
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
        !tokenName.trimmingCharacters(in: .whitespaces).isEmpty && !value.trimmingCharacters(in: .whitespaces).isEmpty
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

public extension StudioStore {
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
