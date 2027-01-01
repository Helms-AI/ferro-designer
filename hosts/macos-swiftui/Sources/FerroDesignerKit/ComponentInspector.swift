import Foundation

/// What the inspector's Components tab shows: the components placed in this repository, the
/// components that can be placed, and the element a new one goes next to.
public struct ComponentInspectorModel: Equatable, Sendable {
    /// A component of the design system that has markup.
    public struct Placeable: Identifiable, Equatable, Sendable {
        public let name: String
        public let tier: String
        /// How many properties it takes, such as "2 properties".
        public let detail: String

        public var id: String { name }

        public init(name: String, tier: String, detail: String) {
            self.name = name
            self.tier = tier
            self.detail = detail
        }
    }

    /// A component placed in this repository.
    public struct Placed: Identifiable, Equatable, Sendable {
        public let id: String
        public let component: String
        /// Where it goes, such as "after #hero".
        public let place: String
        /// Why this page does not show it. Nil when it does.
        public let problem: String?
        /// True when it is not tied to one page of the site.
        public let isOnEveryPage: Bool

        public init(id: String, component: String, place: String, problem: String?, isOnEveryPage: Bool = false) {
            self.id = id
            self.component = component
            self.place = place
            self.problem = problem
            self.isOnEveryPage = isOnEveryPage
        }
    }

    /// A component placed on another page of the site.
    public struct Elsewhere: Identifiable, Equatable, Sendable {
        public let id: String
        public let component: String
        public let page: String

        public init(id: String, component: String, page: String) {
            self.id = id
            self.component = component
            self.page = page
        }
    }

    /// One line under the tabs.
    public let status: String
    public let placeable: [Placeable]
    /// The components that belong on the page on show.
    public let placed: [Placed]
    /// The components placed on other pages of the site.
    public let elsewhere: [Elsewhere]
    /// What Remove All takes off besides this page's components. Nil when there is nothing else.
    public var removeAllNote: String? {
        guard !elsewhere.isEmpty else { return nil }
        if placed.isEmpty { return elsewhere.count == 1 ? "It is on another page." : "They are on other pages." }
        return elsewhere.count == 1 ? "1 of them is on another page." : "\(elsewhere.count) of them are on other pages."
    }
    /// What the person does before a component can be placed. Nil when a place is picked, and
    /// when there is nothing to place.
    public let placingHint: String?
    /// The path of the picked element. A component goes next to it.
    public let target: String?
    /// A name and a tier to start from, when the picked element can become a component.
    public let draft: Draft?
    /// What the person does before a component can be made from an element. Nil when one is picked.
    public let makingHint: String?

    /// What the form for a new component shows before the person changes it.
    public struct Draft: Equatable, Sendable {
        public let name: String
        public let tier: ComponentTier

        public init(name: String, tier: ComponentTier) {
            self.name = name
            self.tier = tier
        }
    }

    public init(
        status: String, placeable: [Placeable], placed: [Placed], elsewhere: [Elsewhere], placingHint: String?, target: String?,
        draft: Draft? = nil, makingHint: String? = nil
    ) {
        self.status = status
        self.placeable = placeable
        self.placed = placed
        self.elsewhere = elsewhere
        self.placingHint = placingHint
        self.target = target
        self.draft = draft
        self.makingHint = makingHint
    }

    static let pickFirstToMake = "Pick an element with Inspect first. The component is made from it."
    static let pickOnThePageToMake = "Pick an element of the page itself. A placed component is a component already."
    static let pickToMake = "Pick an element with Inspect. A component is made from it."
    static let clickToMake = "Click an element in the page. A component is made from it."
    static let noDesignSystem = "Bind a design system to this project to use components."
    static let nothingToPlace = "No component has markup yet. Ask the Assistant to add one to this page."
    static let runTheApp = "Run the app, then pick an element with Inspect."
    static let pickAnElement = "Pick an element with Inspect. A component goes next to it."
    static let clickAnElement = "Click an element in the page. A component goes next to it."
    static let pickFirst = "Pick an element with Inspect first. The component goes next to it."
    static let pickOnThePage = "Pick an element of the page itself. A component goes next to it."
    static let pickAgain = "The picked element is no longer on this page. Pick it again."
    static let notChecked = "Not checked on this page yet"
}

public extension StudioStore {
    /// The picked element as the anchor of a placement. Nil when nothing is picked, and when
    /// the picked element is a placed component or a part of one.
    var pickedElementAnchor: String? {
        guard let path = inspectedElement?.path, !path.isEmpty else { return nil }
        return path
    }

    var componentInspector: ComponentInspectorModel {
        guard let system = projectDesignSystem else {
            return ComponentInspectorModel(
                status: ComponentInspectorModel.noDesignSystem, placeable: [], placed: [], elsewhere: [], placingHint: nil, target: nil)
        }
        let placeable = system.components.compactMap { spec -> ComponentInspectorModel.Placeable? in
            guard let definition = spec.definition else { return nil }
            let count = definition.properties.count
            let detail = count == 0 ? "No properties" : "\(count) propert\(count == 1 ? "y" : "ies")"
            return ComponentInspectorModel.Placeable(name: spec.name, tier: spec.tierLabel.capitalized, detail: detail)
        }
        let report = appDesigner.previewReport
        var placed: [ComponentInspectorModel.Placed] = []
        var elsewhere: [ComponentInspectorModel.Elsewhere] = []
        for placement in componentPlacements {
            let shown = report?.placements.first { $0.id == placement.id }
            if let page = placement.page, shown?.outcome == .otherPage {
                elsewhere.append(ComponentInspectorModel.Elsewhere(id: placement.id, component: placement.component, page: page))
            } else {
                placed.append(ComponentInspectorModel.Placed(
                    id: placement.id, component: placement.component,
                    place: placement.position.phrase(anchor: placement.anchor),
                    problem: shown.map(\.problem) ?? ComponentInspectorModel.notChecked,
                    isOnEveryPage: placement.page == nil))
            }
        }

        var parts: [String] = []
        if !placed.isEmpty {
            let shown = placed.filter { $0.problem == nil }.count
            let count = shown == placed.count ? "\(shown)" : "\(shown) of \(placed.count)"
            // Before shows the site untouched, so there the count is what After shows.
            let isBefore = (report?.side ?? appDesigner.previewSide) == .before
            parts.append(isBefore ? "After shows \(count)" : "\(count) on this page")
        }
        if !placeable.isEmpty { parts.append("\(placeable.count) can be placed") }

        let target = pickedElementAnchor
        var hint: String?
        if !placeable.isEmpty, target == nil {
            if liveRepoURL == nil {
                hint = ComponentInspectorModel.runTheApp
            } else if inspectedElement != nil {
                hint = ComponentInspectorModel.pickOnThePage
            } else {
                // With Inspect on, the next step is a click in the page, not the Inspect button.
                hint = isLiveInspectMode ? ComponentInspectorModel.clickAnElement : ComponentInspectorModel.pickAnElement
            }
        }
        var draft: ComponentInspectorModel.Draft?
        var makingHint: String?
        if target != nil, let element = inspectedElement {
            draft = ComponentInspectorModel.Draft(
                name: ElementComponentNaming.suggestedName(
                    selector: element.selector, tag: element.tag, taken: system.components.map(\.name)),
                tier: ElementComponentNaming.suggestedTier(tag: element.tag))
        } else if liveRepoURL == nil {
            makingHint = ComponentInspectorModel.runTheApp
        } else if inspectedElement != nil {
            makingHint = ComponentInspectorModel.pickOnThePageToMake
        } else {
            makingHint = isLiveInspectMode ? ComponentInspectorModel.clickToMake : ComponentInspectorModel.pickToMake
        }
        return ComponentInspectorModel(
            status: parts.isEmpty ? ComponentInspectorModel.nothingToPlace : parts.joined(separator: " · "),
            placeable: placeable, placed: placed, elsewhere: elsewhere, placingHint: hint, target: target, draft: draft,
            makingHint: makingHint)
    }

    /// Places a component next to the element the person picked with Inspect. It belongs to
    /// the page on show, unless `onEveryPage` is set.
    @discardableResult
    func placeComponentAtPickedElement(
        named name: String, position: ComponentPlacementPosition, onEveryPage: Bool = false
    ) async throws -> ComponentPlacementResult {
        guard inspectedElement != nil else { throw StudioToolError.failed(ComponentInspectorModel.pickFirst) }
        guard let anchor = pickedElementAnchor else { throw StudioToolError.failed(ComponentInspectorModel.pickOnThePage) }
        return try await placeComponent(
            named: name, anchor: anchor, position: position, onEveryPage: onEveryPage,
            whenNothingMatches: ComponentInspectorModel.pickAgain)
    }
}
