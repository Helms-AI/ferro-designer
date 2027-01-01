import Foundation

/// Where a placed component goes, relative to the element its anchor finds.
public enum ComponentPlacementPosition: String, CaseIterable, Codable, Sendable {
    case before, after, first, last, replace

    /// The position as part of a sentence, such as "after #hero".
    func phrase(anchor: String) -> String {
        switch self {
        case .before: return "before \(anchor)"
        case .after: return "after \(anchor)"
        case .first: return "at the start of \(anchor)"
        case .last: return "at the end of \(anchor)"
        case .replace: return "in place of \(anchor)"
        }
    }

    /// The position as a choice in a menu, where "it" is the element the person picked.
    public var label: String {
        switch self {
        case .before: return "Before it"
        case .after: return "After it"
        case .first: return "Inside, at the start"
        case .last: return "Inside, at the end"
        case .replace: return "In its place"
        }
    }
}

/// A component of the design system put into a page of a repository. The After side of App
/// Designer shows it. The repository itself does not change.
public struct ComponentPlacement: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    /// The component's name in the project's design system.
    public var component: String
    /// A CSS selector. The first element it finds on the site's own page is the anchor;
    /// placed components are not part of that page.
    public var anchor: String
    public var position: ComponentPlacementPosition
    /// Text for the component's properties. A property without one shows its example.
    public var values: [String: String]
    /// The page it belongs to, as the site names it, such as "/pricing". Nil shows it on every
    /// page where its anchor finds an element.
    public var page: String?

    public init(
        id: String, component: String, anchor: String, position: ComponentPlacementPosition, values: [String: String] = [:],
        page: String? = nil
    ) {
        self.id = id
        self.component = component
        self.anchor = anchor
        self.position = position
        self.values = values
        self.page = page
    }
}

public extension LinkedRepo {
    /// The components placed in this repository's pages.
    var placements: [ComponentPlacement] {
        get { componentPlacements ?? [] }
        set { componentPlacements = newValue.isEmpty ? nil : newValue }
    }
}

/// What placing a component did.
public struct ComponentPlacementResult: Equatable, Sendable {
    public let placement: ComponentPlacement
    /// Whether the page shows it, and why not when it does not.
    public let shown: DesignPreviewPlacement
    /// How many elements the anchor finds. The first one is used.
    public let anchorMatches: Int
}

/// The question the app asks a page before it stores a placement.
public enum ComponentPlacementBridge {
    /// Marks the script, so a page double in a test can tell it from other scripts.
    public static let anchorCheckMarker = "__ferro_anchor_check"

    struct AnchorReply: Decodable {
        /// -1 when the text is not a selector.
        let matches: Int
        /// The page the site shows, as `DesignPreviewBridge.pageNameFunction` names it.
        let page: String?
    }

    /// Returns `AnchorReply` as JSON.
    ///
    /// An anchor names an element of the site's own page. While After shows placed components,
    /// the script counts on a copy of the page without them. The copy is a document of its own,
    /// so it loads nothing and runs nothing.
    static func anchorCheckScript(_ anchor: String) -> String {
        """
        (function() {
          \(DesignPreviewBridge.pageNameFunction)
          var \(anchorCheckMarker) = \(LiveInspectBridge.jsString(anchor));
          function sitePage() {
            if (!document.querySelector("[data-ferro-placement]")) return document;
            var copy = document.implementation.createHTMLDocument("");
            copy.replaceChild(copy.importNode(document.documentElement, true), copy.documentElement);
            [].slice.call(copy.querySelectorAll("[data-ferro-placement]")).forEach(function(node) { node.remove(); });
            [].slice.call(copy.querySelectorAll("[data-ferro-replaced]")).forEach(function(node) {
              node.removeAttribute("data-ferro-replaced");
            });
            return copy;
          }
          var page;
          try { page = sitePage(); } catch (e) { page = document; }
          try { return JSON.stringify({matches: page.querySelectorAll(\(anchorCheckMarker)).length, page: pageName()}); }
          catch (e) { return JSON.stringify({matches: -1}); }
        })();
        """
    }
}

public extension StudioStore {
    /// The components placed in the repository App Designer shows.
    var componentPlacements: [ComponentPlacement] { appPreviewRepo?.placements ?? [] }

    /// What After adds to the page besides the tokens: the styles of the project's components,
    /// and each placement that can still be drawn.
    var designPreviewComponents: DesignPreviewComponents {
        guard let system = projectDesignSystem else { return .none }
        let placed = componentPlacements.compactMap { placement -> DesignPreviewComponents.Placed? in
            guard let spec = system.components.first(where: { $0.name == placement.component }),
                  let html = ComponentRendering.html(of: spec, values: placement.values) else { return nil }
            return DesignPreviewComponents.Placed(
                id: placement.id, anchor: placement.anchor, position: placement.position, html: html, page: placement.page)
        }
        return DesignPreviewComponents(styles: ComponentRendering.stylesheet(for: system), placed: placed)
    }

    /// Puts a component of the project's design system on the running page and remembers it
    /// with the repository. Refuses when the component has no markup, a value names no property,
    /// or the anchor finds nothing on the page. The placement belongs to the page on show,
    /// unless `onEveryPage` is set. `whenNothingMatches` replaces the last message for a caller
    /// whose anchor did not come from a tool.
    @discardableResult
    func placeComponent(
        named name: String, anchor: String, position: ComponentPlacementPosition = .after, values: [String: String] = [:],
        onEveryPage: Bool = false, whenNothingMatches: String? = nil
    ) async throws -> ComponentPlacementResult {
        guard let system = projectDesignSystem else { throw DesignPreviewProblem.noDesignSystem }
        guard let spec = system.components.first(where: { $0.name.lowercased() == name.lowercased() }) else {
            let placeable = system.components.filter { $0.definition != nil }.map(\.name)
            let has = placeable.isEmpty ? "It has no components with markup yet" : "It has \(placeable.joined(separator: ", "))"
            throw StudioToolError.failed("\(name) is not a component of \(system.name). \(has).")
        }
        guard let definition = spec.definition else {
            throw StudioToolError.failed("\(spec.name) has no markup yet. Give it markup and styles with ds_upsert_component.")
        }
        let known = definition.properties.map(\.name)
        if let stray = values.keys.sorted().first(where: { !known.contains($0) }) {
            let has = known.isEmpty ? "It has no properties" : "It has \(known.joined(separator: ", "))"
            throw StudioToolError.invalidArgument(name: "values", reason: "\(stray) is not a property of \(spec.name). \(has).")
        }

        let surface = try await loadedPreviewSurface()
        let raw = try await surface.evaluate(ComponentPlacementBridge.anchorCheckScript(anchor))
        guard let reply = try? JSONDecoder().decode(ComponentPlacementBridge.AnchorReply.self, from: Data(raw.utf8)) else {
            throw DesignPreviewProblem.unreadableAnswer
        }
        guard reply.matches >= 0 else {
            throw StudioToolError.invalidArgument(name: "anchor", reason: "'\(anchor)' is not a CSS selector")
        }
        guard reply.matches > 0 else {
            throw StudioToolError.failed(
                whenNothingMatches ?? "No element on the page matches \(anchor). Find a selector with app_dom_probe.")
        }

        let (project, index) = try placementRepositoryIndex()
        let repo = projects[project].repos[index]
        let taken = Set(repo.placements.map(\.id))
        let slug = ComponentNaming.kebabCase(spec.name)
        let number = (1...).first { !taken.contains("\(slug)-\($0)") } ?? taken.count + 1
        let placement = ComponentPlacement(
            id: "\(slug)-\(number)", component: spec.name, anchor: anchor, position: position, values: values,
            page: onEveryPage ? nil : reply.page)
        projects[project].repos[index].placements.append(placement)
        try? persistence.saveProjects(projects)
        let scope = placement.page.map { "on \($0)" } ?? "on every page"
        log("app_designer", "Placed \(spec.name) \(position.phrase(anchor: anchor)) \(scope) in \(repo.fullName)")

        appDesigner.previewSide = .after
        let report = try await showDesignPreview(on: surface)
        let shown = report.placements.first { $0.id == placement.id }
            ?? DesignPreviewPlacement(
                id: placement.id, component: spec.name, anchor: anchor, position: position, outcome: .anchorMissing, page: placement.page)
        return ComponentPlacementResult(placement: placement, shown: shown, anchorMatches: reply.matches)
    }

    /// Takes placements off the page and forgets them. Nil removes all of them. Returns the removed IDs.
    @discardableResult
    func removeComponentPlacements(_ ids: [String]?) async throws -> [String] {
        let (project, index) = try placementRepositoryIndex()
        let repo = projects[project].repos[index]
        let existing = repo.placements
        if let unknown = ids?.first(where: { id in !existing.contains { $0.id == id } }) {
            throw StudioToolError.notFound(kind: "placement", id: unknown)
        }
        let removed = ids ?? existing.map(\.id)
        guard !removed.isEmpty else { return [] }
        projects[project].repos[index].placements = existing.filter { !removed.contains($0.id) }
        try? persistence.saveProjects(projects)
        log("app_designer", "Removed \(removed.count) placed component\(removed.count == 1 ? "" : "s") from \(repo.fullName)")
        await syncDesignPreview()
        return removed
    }

    private func placementRepositoryIndex() throws -> (project: Int, repo: Int) {
        guard let name = appPreviewRepo?.fullName,
              let project = projects.firstIndex(where: { $0.id == activeProjectID }),
              let index = projects[project].repos.firstIndex(where: { $0.fullName == name }) else {
            throw StudioToolError.failed("no repository is selected in App Designer; call app_source_select first")
        }
        return (project, index)
    }
}
