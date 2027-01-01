import Foundation

/// A component of the site, found on the running page.
public struct SiteComponentSighting: Codable, Equatable, Sendable {
    /// How the page says which component an element belongs to.
    public enum Evidence: String, Codable, Sendable {
        /// The page's framework names the component that drew the element.
        case framework
        /// An id, a class or a data attribute of the element has the component's name.
        case name
    }

    /// The component's name in the site's code, such as `SiteHeader`.
    public let name: String
    /// The path of the first element the component draws on this page.
    public let anchor: String
    /// How many times the page shows the component.
    public let count: Int
    /// How many elements the first of them draws side by side. With more than one, no single
    /// element is the whole component.
    public let elements: Int
    public let evidence: Evidence
    /// True when the After side shows a placed component in the element's place.
    public let isReplaced: Bool

    public init(name: String, anchor: String, count: Int = 1, elements: Int = 1, evidence: Evidence = .framework, isReplaced: Bool = false) {
        self.name = name
        self.anchor = anchor
        self.count = count
        self.elements = elements
        self.evidence = evidence
        self.isReplaced = isReplaced
    }
}

/// The site's components a page shows, in the order the page shows them.
public struct SiteComponentSightings: Codable, Equatable, Sendable {
    /// The page, as `DesignPreviewBridge.pageNameFunction` names it.
    public let page: String?
    /// What draws the page, when the page says: `react` or `vue`.
    public let framework: String?
    public let found: [SiteComponentSighting]

    public init(page: String?, framework: String?, found: [SiteComponentSighting]) {
        self.page = page
        self.framework = framework
        self.found = found
    }

    public func sighting(of name: String) -> SiteComponentSighting? {
        found.first { $0.name == name }
    }
}

/// One of the site's own components, with where the page on show has it.
public struct SitePageComponent: Identifiable, Equatable, Sendable {
    public let component: SiteComponent
    /// Where the page shows it. Nil when this page does not.
    public let sighting: SiteComponentSighting?

    public var id: String { component.path }

    public init(component: SiteComponent, sighting: SiteComponentSighting?) {
        self.component = component
        self.sighting = sighting
    }
}

/// The site's own components by tier, with where one page shows each.
public struct SitePageComponents: Equatable, Sendable {
    public let page: String?
    /// What draws the page, when the page says: `react` or `vue`.
    public let framework: String?
    public let layout: AtomicLayout
    /// By tier from the smallest, then by name. A file the app wrote is not among them.
    public let components: [SitePageComponent]

    public func components(in tier: ComponentTier) -> [SitePageComponent] {
        components.filter { $0.component.tier == tier }
    }
}

public extension StudioStore {
    /// Reads the repository on show for its tier folders, and asks the running page where it
    /// shows each of the site's own components. Nil when the site does not use atomic design;
    /// the page is not asked then. Changes nothing.
    func siteComponentsOnPage() async throws -> SitePageComponents? {
        guard let layout = try siteLayout() else { return nil }
        let own = layout.components.filter { !$0.isFromDesignSystem }
        let surface = try await loadedPreviewSurface()
        let raw = try await surface.evaluate(SiteComponentSightingsBridge.script(names: Array(Set(own.map(\.name))).sorted()))
        guard let seen = try? JSONDecoder().decode(SiteComponentSightings.self, from: Data(raw.utf8)) else {
            throw DesignPreviewProblem.unreadableAnswer
        }
        return SitePageComponents(
            page: seen.page, framework: seen.framework, layout: layout,
            components: own.map { SitePageComponent(component: $0, sighting: seen.sighting(of: $0.name)) })
    }

    /// Reads the site's components for the inspector. It asks only a page that is on show and
    /// loaded, and does not wait for one. A page that cannot be read shows none.
    func refreshSiteComponents() async {
        guard liveRepoURL != nil, appDesigner.surface?.isPageLoaded == true else {
            appDesigner.siteComponents = nil
            return
        }
        appDesigner.siteComponents = try? await siteComponentsOnPage()
    }

    /// Makes a component of the design system from one of the site's own components: from the
    /// element the page draws for it, with the site's name and the tier of its folder.
    ///
    /// `replacingElement` nil shows the component in the element's place when the page has the
    /// site's component once. A page that has it several times keeps them all: replacing one
    /// would leave the page half changed.
    @discardableResult
    func makeComponent(fromSiteComponent name: String, replacingElement: Bool? = nil) async throws -> ElementComponentResult {
        let repository = appPreviewRepo?.fullName ?? "The repository"
        guard let site = try await siteComponentsOnPage() else {
            throw StudioToolError.failed("\(repository) does not use atomic design. Pick an element with Inspect to make a component from it.")
        }
        appDesigner.siteComponents = site
        guard let entry = site.components.first(where: { $0.component.name.lowercased() == name.lowercased() }) else {
            throw StudioToolError.failed("\(repository) has no component named \(name) in its tier folders.")
        }
        let found = entry.component
        guard let sighting = entry.sighting else {
            throw StudioToolError.failed("\(found.name) is not on this page. Open a page of the site that shows it.")
        }
        guard sighting.elements == 1 else {
            throw StudioToolError.failed(
                "\(found.name) draws \(sighting.elements) elements side by side on this page, so no one element is all of it. "
                    + "Pick one of them with Inspect.")
        }
        let result = try await makeComponent(
            fromElement: sighting.anchor, named: found.name, tier: found.tier, replacingElement: replacingElement ?? (sighting.count == 1))
        await refreshSiteComponents()
        return result
    }
}

/// The script that finds the site's own components on the running page. It reads the page and
/// changes nothing.
public enum SiteComponentSightingsBridge {
    /// Names the script in a page double, so a test can answer it.
    public static let marker = "__ferro_site_components"

    /// `names` are the components to look for, as the site's code names them. A development
    /// build of React or Vue says which component drew each element. For a name neither of them
    /// knows, an element counts when its id, a class or `data-component` has the name.
    public static func script(names: [String]) -> String {
        let wanted = names.map(LiveInspectBridge.jsString).joined(separator: ", ")
        return #"""
        (function() {
          var \#(marker) = [\#(wanted)];
          \#(DesignPreviewBridge.pageNameFunction)
          \#(LiveInspectBridge.elementPathFunction)

          // One spelling for `SiteHeader`, `site-header` and `site_header`.
          function plain(name) { return String(name).replace(/[-_\s]/g, "").toLowerCase(); }
          var wanted = {};
          \#(marker).forEach(function(name) { wanted[plain(name)] = name; });

          var found = {}, order = [], framework = null;
          // React keeps two copies of each component on the page. Both are one component.
          var copies = new WeakMap();
          function one(instance) {
            if (typeof instance !== "object" || instance === null) return instance;
            if (copies.has(instance)) return copies.get(instance);
            var other = instance.alternate;
            var kept = other && copies.has(other) ? copies.get(other) : instance;
            copies.set(instance, kept);
            return kept;
          }
          function record(name, instance, el, evidence) {
            var entry = found[name];
            if (!entry) {
              entry = found[name] = {
                name: name, anchor: elementPath(el), first: instance, instances: new Set(), elements: 0,
                evidence: evidence, isReplaced: el.hasAttribute("data-ferro-replaced")
              };
              order.push(name);
            }
            entry.instances.add(instance);
            if (instance === entry.first) entry.elements++;
          }

          function reactFiber(el) {
            var keys = Object.keys(el);
            for (var i = 0; i < keys.length; i++) {
              if (keys[i].indexOf("__reactFiber$") === 0 || keys[i].indexOf("__reactInternalInstance$") === 0) return el[keys[i]];
            }
            return null;
          }
          // A component wrapped in memo or forwardRef keeps its name one or two levels down.
          function typeName(type, depth) {
            if (!type || depth > 3) return null;
            if (typeof type === "function") return type.displayName || type.name || null;
            if (typeof type === "object") return type.displayName || typeName(type.type, depth + 1) || typeName(type.render, depth + 1);
            return null;
          }
          function drawsAnElement(fiber) { return typeof fiber.type === "string" || fiber.tag === 3 || fiber.tag === 4; }

          var all = [].slice.call(document.body ? document.body.querySelectorAll("*") : []).filter(function(el) {
            return !el.closest("[data-ferro-placement]");
          });
          all.forEach(function(el) {
            var fiber = reactFiber(el);
            if (fiber) {
              framework = "react";
              // Every component between this element and the next element above it starts here.
              for (var up = fiber.return, steps = 0; up && !drawsAnElement(up) && steps < 80; up = up.return, steps++) {
                var name = wanted[plain(typeName(up.type, 0) || "")];
                if (name) record(name, one(up), el, "framework");
              }
              return;
            }
            var instance = el.__vueParentComponent;
            if (instance) {
              framework = framework || "vue";
              for (var owner = instance, levels = 0; owner && levels < 80; owner = owner.parent, levels++) {
                if (!owner.subTree || owner.subTree.el !== el) break;
                var type = owner.type || {};
                var written = type.__name || type.name || String(type.__file || "").split("/").pop().replace(/\.vue$/, "");
                var vueName = wanted[plain(written)];
                if (vueName) record(vueName, owner, el, "framework");
              }
            }
          });

          // A name no framework knows: an element that carries it.
          var carriers = {};
          function carry(token, el) {
            var key = plain(token);
            if (!key || !wanted[key] || found[wanted[key]]) return;
            var list = carriers[key] || (carriers[key] = []);
            if (list.indexOf(el) < 0) list.push(el);
          }
          all.forEach(function(el) {
            if (el.id) carry(el.id, el);
            ["data-component", "data-testid"].forEach(function(attribute) {
              var value = el.getAttribute(attribute);
              if (value) carry(value, el);
            });
            for (var i = 0; i < el.classList.length; i++) carry(el.classList[i], el);
          });
          \#(marker).forEach(function(name) {
            var outer = [];
            (carriers[plain(name)] || []).forEach(function(el) {
              if (!outer.some(function(other) { return other.contains(el); })) outer.push(el);
            });
            outer.forEach(function(el) { record(name, el, el, "name"); });
          });

          return JSON.stringify({
            page: pageName(), framework: framework,
            found: order.map(function(name) {
              var entry = found[name];
              return {
                name: entry.name, anchor: entry.anchor, count: entry.instances.size, elements: entry.elements,
                evidence: entry.evidence, isReplaced: entry.isReplaced
              };
            })
          });
        })();
        """#
    }
}
