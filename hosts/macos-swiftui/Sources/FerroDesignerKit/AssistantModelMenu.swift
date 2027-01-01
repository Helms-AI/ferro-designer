import Foundation

/// One entry of the Assistant's model menu.
public struct AssistantModelMenuEntry: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    /// A short note shown after the label, such as "Default". Empty when there is none.
    public let detail: String
    /// The provider the entry is listed under. Empty for an entry that belongs to no provider.
    public let provider: String
    public let isChosen: Bool

    public init(id: String, label: String, detail: String = "", provider: String = "", isChosen: Bool = false) {
        self.id = id
        self.label = label
        self.detail = detail
        self.provider = provider
        self.isChosen = isChosen
    }
}

/// The Assistant's model menu: Auto first, then each provider's models.
public enum AssistantModelMenu {
    /// The entry that lets the Router pick a model for each prompt. `model_select` takes the same name.
    public static let autoID = "auto"
    public static let autoLabel = "Auto"
    public static let autoDetail = "Router picks"

    /// `chosenModelID` is a model's id or short name. It is empty while the Router picks.
    /// Without a model nothing can answer, so there is no menu.
    public static func entries(groups: [DetectedProviderGroup], chosenModelID: String) -> [AssistantModelMenuEntry] {
        guard groups.contains(where: { !$0.models.isEmpty }) else { return [] }
        let chosen = groups.model(named: chosenModelID)
        let auto = AssistantModelMenuEntry(id: autoID, label: autoLabel, detail: autoDetail, isChosen: chosenModelID.isEmpty)
        return [auto] + groups.flatMap { group in
            group.models.map { model in
                AssistantModelMenuEntry(
                    id: model.id, label: model.label, detail: model.tag, provider: group.provider,
                    isChosen: model.id == chosen?.id
                )
            }
        }
    }
}

public extension StudioStore {
    /// True while no model is chosen: the Router picks the model for each prompt.
    var routerPicksModel: Bool { selectedModelID.isEmpty }

    var assistantModelMenu: [AssistantModelMenuEntry] {
        AssistantModelMenu.entries(groups: providerGroups, chosenModelID: selectedModelID)
    }

    /// What the Router screen says while a chosen model answers in place of its routes. Nil while the Router picks.
    var chosenModelRoutingNote: String? {
        selectedModel.map {
            "\($0.label) is chosen in the Assistant and answers every prompt. These routes still apply to other work, such as Asset Forge and Visual Critique."
        }
    }

    /// Chooses Auto: no model is preferred and the Router picks for each prompt.
    func letRouterPickModel() {
        selectedModelID = ""
        aiEffort = ""
        persistSettings()
    }

    /// Chooses the menu entry with this id. An id the menu does not list changes nothing.
    func chooseModelMenuEntry(id: String) {
        if id == AssistantModelMenu.autoID {
            letRouterPickModel()
        } else if let model = providerGroups.flatMap(\.models).first(where: { $0.id == id }) {
            selectModel(model)
        }
    }

    /// The models that answer a prompt of these kinds of work.
    /// A chosen model answers alone, whatever the kind of work. While the Router picks, each kind goes to its route.
    func assistantTargets(for specialties: [CapabilitySpecialty]) -> [ResolvedDispatchTarget] {
        guard let chosen = selectedModel else { return specialties.map { resolvedDispatchTarget(for: $0) } }
        let specialty = specialties.first ?? .uiDesignEye
        return [ResolvedDispatchTarget(
            specialty: specialty,
            route: routes.first { $0.specialty == specialty.rawValue },
            providerId: chosen.harnessId,
            model: chosen,
            modelID: chosen.id,
            modelLabel: chosen.label,
            usedFallback: false
        )]
    }
}
