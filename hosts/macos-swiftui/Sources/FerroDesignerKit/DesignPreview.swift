import Foundation

/// Which page App Designer shows: the site as it runs, or the same page with the project's
/// design system on it.
public enum DesignPreviewSide: String, CaseIterable, Identifiable, Codable, Sendable {
    case before
    case after

    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }
}

/// One custom property whose value the design system changes on the page.
public struct DesignPreviewChange: Identifiable, Codable, Equatable, Sendable {
    public let name: String
    /// The site's own value. Empty when the site does not define the property.
    public let before: String
    public let after: String

    public var id: String { name }

    public init(name: String, before: String, after: String) {
        self.name = name
        self.before = before
        self.after = after
    }
}

/// What became of one placed component the last time a side was shown.
public struct DesignPreviewPlacement: Identifiable, Codable, Equatable, Sendable {
    public enum Outcome: String, Codable, Sendable {
        /// On the page on After. On Before: After would place it.
        case placed
        case anchorMissing = "missing"
        case invalidAnchor = "selector"
        case noMarkup = "empty"
        case noComponent = "component"
        /// It belongs to another page of the site.
        case otherPage = "page"
    }

    public let id: String
    public let component: String
    public let anchor: String
    public let position: ComponentPlacementPosition
    public let outcome: Outcome
    /// The page it belongs to. Nil when it is for every page.
    public let page: String?

    public init(
        id: String, component: String, anchor: String, position: ComponentPlacementPosition, outcome: Outcome, page: String? = nil
    ) {
        self.id = id
        self.component = component
        self.anchor = anchor
        self.position = position
        self.outcome = outcome
        self.page = page
    }

    public var isPlaced: Bool { outcome == .placed }

    /// One sentence a person or a model can act on. Before shows the site untouched, so there
    /// a placed component is described as what After shows.
    public func note(on side: DesignPreviewSide) -> String {
        switch outcome {
        case .placed:
            let place = position.phrase(anchor: anchor)
            return side == .after ? "\(component) is on the page, \(place)" : "After shows \(component) \(place)"
        case .anchorMissing, .invalidAnchor: return "\(problem ?? ""), so \(component) is not shown"
        case .noMarkup, .noComponent: return problem ?? ""
        case .otherPage: return "\(component) is placed on \(page ?? "another page"), not on this page"
        }
    }

    /// Why the page does not show it. Nil when it has a place, and when it belongs to another
    /// page, which is no fault of this one.
    public var problem: String? {
        switch outcome {
        case .placed, .otherPage: return nil
        case .anchorMissing: return "Nothing on this page matches \(anchor)"
        case .invalidAnchor: return "\(anchor) is not a CSS selector"
        case .noMarkup: return "\(component) has no markup to show"
        case .noComponent: return "\(component) is no longer a component with markup in the design system"
        }
    }
}

/// The components After adds to a page: their styles, and each one at its anchor.
public struct DesignPreviewComponents: Equatable, Sendable {
    public struct Placed: Equatable, Sendable {
        public let id: String
        public let anchor: String
        public let position: ComponentPlacementPosition
        /// The component's markup with its properties filled in.
        public let html: String
        /// The page it belongs to. Nil when it is for every page.
        public let page: String?

        public init(id: String, anchor: String, position: ComponentPlacementPosition, html: String, page: String? = nil) {
            self.id = id
            self.anchor = anchor
            self.position = position
            self.html = html
            self.page = page
        }
    }

    /// The styles of every component of the system.
    public let styles: String
    public let placed: [Placed]

    public init(styles: String, placed: [Placed]) {
        self.styles = styles
        self.placed = placed
    }

    public static let none = DesignPreviewComponents(styles: "", placed: [])

    /// What follows the token rules in the preview stylesheet. Empty when there are no components.
    /// The first rule hides an element a placed component replaces.
    public var css: String {
        guard !styles.isEmpty || !placed.isEmpty else { return "" }
        return "[data-ferro-replaced] { display: none !important; }\n" + styles
    }
}

/// What the page reported the last time a side was shown.
public struct DesignPreviewReport: Codable, Equatable, Sendable {
    public let side: DesignPreviewSide
    public let systemName: String
    public let systemVersion: String
    public let pageIsLight: Bool
    /// How many custom properties the system defines.
    public let propertyCount: Int
    /// Properties whose value on the page differs from the system's, in the system's order.
    public let changes: [DesignPreviewChange]
    /// Properties left out because their value could not be written safely.
    public let skippedPropertyNames: [String]
    /// The components placed in this repository, each with what the page made of it.
    public let placements: [DesignPreviewPlacement]
    /// The page the site showed, such as "/pricing". Nil when the page did not say.
    public let page: String?

    public init(
        side: DesignPreviewSide,
        systemName: String,
        systemVersion: String,
        pageIsLight: Bool,
        propertyCount: Int,
        changes: [DesignPreviewChange],
        skippedPropertyNames: [String],
        placements: [DesignPreviewPlacement] = [],
        page: String? = nil
    ) {
        self.side = side
        self.systemName = systemName
        self.systemVersion = systemVersion
        self.pageIsLight = pageIsLight
        self.propertyCount = propertyCount
        self.changes = changes
        self.skippedPropertyNames = skippedPropertyNames
        self.placements = placements
        self.page = page
    }

    /// The components that belong on the page on show: the ones placed on it, and the ones
    /// placed on every page.
    public var placementsHere: [DesignPreviewPlacement] { placements.filter { $0.outcome != .otherPage } }

    /// Changes to properties the site defines itself. These are the ones a person can see.
    public var visibleChanges: [DesignPreviewChange] { changes.filter { !$0.before.isEmpty } }

    /// Properties the system defines and the site does not.
    public var addedPropertyNames: [String] { changes.filter(\.before.isEmpty).map(\.name) }

    /// False when the site defines none of the system's properties, so After cannot change it.
    public var siteUsesTheSystem: Bool { propertyCount == 0 || addedPropertyNames.count < propertyCount }

    /// "adds 2 components", or "adds 1 of 2 components" when the page has no place for some.
    private var componentEffect: String? {
        let here = placementsHere
        guard !here.isEmpty else { return nil }
        let shown = here.filter(\.isPlaced).count
        let noun = here.count == 1 ? "component" : "components"
        return shown == here.count ? "adds \(shown) \(noun)" : "adds \(shown) of \(here.count) \(noun)"
    }

    public var summary: String {
        guard siteUsesTheSystem else {
            if let componentEffect { return "\(systemName) \(componentEffect). This site does not use its properties" }
            return "This site does not use \(systemName)'s properties, so both sides look the same"
        }
        let count = visibleChanges.count
        let effect = "changes \(count) \(count == 1 ? "property" : "properties")"
        switch side {
        case .after:
            let tokens = "\(systemName) v\(systemVersion) " + (count == 0 ? "matches the site" : effect)
            return componentEffect.map { "\(tokens) and \($0)" } ?? tokens
        case .before:
            let after = [count == 0 ? nil : effect, componentEffect].compactMap { $0 }.joined(separator: " and ")
            return after.isEmpty ? "The site as it runs now" : "The site as it runs now. After \(after)"
        }
    }

    /// The same fact for a bar too narrow for `summary`.
    public var shortSummary: String {
        let here = placementsHere
        guard siteUsesTheSystem || !here.isEmpty else { return "Not used" }
        let count = siteUsesTheSystem ? visibleChanges.count : 0
        let parts = [
            count == 0 ? nil : "\(count) changed",
            here.isEmpty ? nil : "\(here.filter(\.isPlaced).count) added"
        ].compactMap { $0 }
        return parts.isEmpty ? "No changes" : parts.joined(separator: ", ")
    }
}

/// Why a side could not be shown.
public enum DesignPreviewProblem: LocalizedError, Equatable, Sendable {
    case noDesignSystem
    case unreadableAnswer

    public var errorDescription: String? {
        switch self {
        case .noDesignSystem: return "This project has no design system. Bind one to compare."
        case .unreadableAnswer: return "The page gave no comparison. Reload it and choose a side again."
        }
    }
}

/// The stylesheet that puts a design system on a running page, in both colour modes.
public struct DesignPreviewStylesheet: Equatable, Sendable {
    private struct Declaration: Equatable, Sendable {
        let name: String
        let value: String
    }

    public let systemName: String
    public let systemVersion: String
    /// Properties left out of both modes because a value could end the rule it is written in.
    public let skippedPropertyNames: [String]
    private let dark: [Declaration]
    private let light: [Declaration]

    public init(designSystem: DesignSystemModel) {
        systemName = designSystem.name
        systemVersion = designSystem.version
        let darkValues = designSystem.cssTokenValues(lightMode: false)
        let lightValues = designSystem.cssTokenValues(lightMode: true)
        let unsafe = Set((darkValues + lightValues).filter { !Self.isWritable($0) }.map(\.name))
        var seen = Set<String>()
        skippedPropertyNames = (darkValues + lightValues).map(\.name).filter { unsafe.contains($0) && seen.insert($0).inserted }
        dark = darkValues.filter { !unsafe.contains($0.name) }.map { Declaration(name: $0.name, value: $0.value) }
        light = lightValues.filter { !unsafe.contains($0.name) }.map { Declaration(name: $0.name, value: $0.value) }
    }

    /// The custom properties the stylesheet sets, in the system's order.
    public var propertyNames: [String] { dark.map(\.name) }

    /// Three rules, so the values reach a site that switches themes with `data-theme`, with a
    /// `dark` or `light` class, or not at all. The first rule gives a site without a switch the
    /// mode it shows. `html:root` outranks a site's own `:root` and `html[data-theme]` rules.
    public func css(pageIsLight: Bool) -> String {
        [
            "/* Ferro Designer preview: \(Self.commentText(systemName)) v\(Self.commentText(systemVersion)) */",
            Self.rule("html:root", pageIsLight ? light : dark),
            Self.rule(#"html:root[data-theme="dark"], html:root.dark"#, dark),
            Self.rule(#"html:root[data-theme="light"], html:root.light"#, light)
        ].joined(separator: "\n") + "\n"
    }

    private static func rule(_ selector: String, _ declarations: [Declaration]) -> String {
        (["\(selector) {"] + declarations.map { "  \($0.name): \($0.value);" } + ["}"]).joined(separator: "\n")
    }

    /// Letters, digits, spaces, dots and dashes: nothing that can end a comment or look like a rule.
    private static func commentText(_ raw: String) -> String {
        String(raw.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || " .-".unicodeScalars.contains($0) })
    }

    /// A value is written only when it cannot end its declaration or its rule: no braces, no
    /// comment start, no line break, no `;` outside brackets, and every bracket and quote closed.
    private static func isWritable(_ item: StylesheetTokenValue) -> Bool {
        guard item.name.wholeMatch(of: /--[A-Za-z0-9_\-]+/) != nil else { return false }
        let value = item.value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.contains("/*") else { return false }
        var depth = 0
        var quote: Character?
        var escaped = false
        for character in value {
            if character.isNewline { return false }
            if escaped { escaped = false; continue }
            if character == "\\" { escaped = true; continue }
            if let open = quote {
                if character == open { quote = nil }
                continue
            }
            switch character {
            case "\"", "'": quote = character
            case "(": depth += 1
            case ")":
                depth -= 1
                if depth < 0 { return false }
            case "{", "}": return false
            case ";": if depth == 0 { return false }
            default: break
            }
        }
        return depth == 0 && quote == nil && !escaped
    }
}

/// The script that shows one side on the page and reports what After changes.
public enum DesignPreviewBridge {
    public static let styleElementID = "__ferro_design_preview"
    /// The page posts here when its own styles change, so the app compares again.
    public static let messageHandlerName = "ferroDesignPreview"
    static let reportedChangeLimit = 400

    /// What the page made of one placed component. `reason` is empty when it has a place.
    public struct Placed: Codable, Equatable, Sendable {
        public let id: String
        public let placed: Bool
        public let reason: String

        public init(id: String, placed: Bool, reason: String) {
            self.id = id
            self.placed = placed
            self.reason = reason
        }
    }

    /// What the page answers.
    public struct Reply: Codable, Equatable, Sendable {
        /// The colour mode the page showed before the stylesheet was added.
        public let light: Bool
        public let changes: [DesignPreviewChange]
        /// One entry per component sent. Before places nothing and reports what After would place.
        public let placements: [Placed]
        /// The page the site shows, as `pageNameFunction` names it.
        public let page: String?

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            light = try c.decode(Bool.self, forKey: .light)
            changes = try c.decode([DesignPreviewChange].self, forKey: .changes)
            placements = (try? c.decodeIfPresent([Placed].self, forKey: .placements)) ?? []
            page = (try? c.decodeIfPresent(String.self, forKey: .page)) ?? nil
        }
    }

    /// `pageName()` gives the page a site shows: its path without `index.html` or a slash at
    /// the end, and the hash when the site keeps its pages there (`#/pricing`). The first page
    /// of such a site has one name, with or without `#/`.
    public static let pageNameFunction = """
    function pageName() {
      var where = window.location || {};
      var path = String(where.pathname || "/").replace(/\\/index\\.html?$/i, "/");
      if (path.length > 1) path = path.replace(/\\/+$/, "") || "/";
      var route = String(where.hash || "").match(/^(#!?)(\\/[^?]*)/);
      if (!route) return path;
      var inside = route[2].replace(/\\/+$/, "");
      return inside ? path + route[1] + inside : path;
    }
    """

    /// Adds the stylesheet, compares each property with the site's own value, and takes the
    /// stylesheet away again for Before. The page does not paint in between. Returns `Reply` as JSON.
    ///
    /// The first call on a page also starts a watcher. A dev server adds the site's styles after
    /// the page has loaded, and a site can switch themes, so the page posts `styles-changed` to
    /// `messageHandlerName` when its own stylesheets or theme change. The preview's own
    /// stylesheet does not count.
    ///
    /// After also adds the components' styles and puts each placed component at its anchor.
    /// Each call takes the earlier ones away first, so Before shows the page untouched, and
    /// finds every anchor on the site's own page before it puts the first component in. A
    /// component with a page goes in only when the site shows that page. A site can draw its
    /// page again and drop a placed component, draw the element an anchor waits for, or show
    /// another page without loading one; a second watcher then posts `components-changed`, at
    /// most 20 times a minute.
    public static func showScript(
        _ sheet: DesignPreviewStylesheet, side: DesignPreviewSide, components: DesignPreviewComponents = .none
    ) -> String {
        let text = LiveInspectBridge.jsString
        let names = "[" + sheet.propertyNames.map(text).joined(separator: ",") + "]"
        let placed = "[" + components.placed.map {
            "{id: \(text($0.id)), anchor: \(text($0.anchor)), position: \(text($0.position.rawValue)), "
                + "html: \(text($0.html)), page: \($0.page.map(text) ?? "null")}"
        }.joined(separator: ",") + "]"
        return """
        (function() {
          \(pageNameFunction)
          var id = \(text(styleElementID)), side = \(text(side.rawValue)), names = \(names), here = pageName();
          var handler = \(text(messageHandlerName));
          var css = {dark: \(text(sheet.css(pageIsLight: false))), light: \(text(sheet.css(pageIsLight: true)))};
          var componentCss = \(text(components.css)), placed = \(placed);
          var root = document.documentElement, probe = document.body || root;
          function plain(value) {
            var v = String(value || "").replace(/\\s+/g, " ").trim();
            var short = v.match(/^#([0-9a-fA-F])([0-9a-fA-F])([0-9a-fA-F])$/);
            if (short) v = "#" + short[1] + short[1] + short[2] + short[2] + short[3] + short[3];
            return /^#[0-9a-fA-F]+$/.test(v) ? v.toLowerCase() : v;
          }
          function read() {
            var style = getComputedStyle(probe), values = {};
            names.forEach(function(name) { values[name] = plain(style.getPropertyValue(name)); });
            return values;
          }
          function isLight() {
            var theme = String(root.getAttribute("data-theme") || "").toLowerCase();
            if (theme === "light" || theme === "dark") return theme === "light";
            if (root.classList.contains("light")) return true;
            if (root.classList.contains("dark")) return false;
            var surfaces = [probe, root];
            for (var i = 0; i < surfaces.length; i++) {
              var m = String(getComputedStyle(surfaces[i]).backgroundColor || "")
                .match(/rgba?\\((\\d+),\\s*(\\d+),\\s*(\\d+)(?:,\\s*([0-9.]+))?/);
              if (m && !(m[4] !== undefined && parseFloat(m[4]) === 0)) {
                return (0.2126 * m[1] + 0.7152 * m[2] + 0.0722 * m[3]) / 255 > 0.5;
              }
            }
            return !!(window.matchMedia && window.matchMedia("(prefers-color-scheme: light)").matches);
          }
          var old = document.getElementById(id);
          if (old) old.remove();
          var light = isLight(), before = read();
          var sheet = document.createElement("style");
          sheet.id = id;
          sheet.textContent = (light ? css.light : css.dark) + componentCss;
          document.head.appendChild(sheet);
          var after = read(), changes = [];
          names.forEach(function(name) {
            if (before[name] !== after[name] && changes.length < \(reportedChangeLimit)) {
              changes.push({name: name, before: before[name], after: after[name]});
            }
          });
          var placements = [];
          if (document.querySelectorAll) {
            [].slice.call(document.querySelectorAll("[data-ferro-placement]")).forEach(function(node) { node.remove(); });
            [].slice.call(document.querySelectorAll("[data-ferro-replaced]")).forEach(function(node) {
              node.removeAttribute("data-ferro-replaced");
            });
            // An anchor names an element of the site's own page, so every anchor is found
            // before the first component goes in. A component of another page is not looked for.
            var targets = placed.map(function(item) {
              if (item.page !== null && item.page !== here) return {elsewhere: true};
              try { return {node: document.querySelector(item.anchor)}; } catch (e) { return {isSelector: false}; }
            });
            placed.forEach(function(item, at) {
              function answer(reason) { placements.push({id: item.id, placed: !reason, reason: reason}); }
              if (targets[at].elsewhere) return answer("page");
              if (targets[at].isSelector === false) return answer("selector");
              var target = targets[at].node;
              var inside = item.position === "first" || item.position === "last";
              if (!target || (!inside && !target.parentNode)) return answer("missing");
              var holder = document.createElement("template");
              holder.innerHTML = item.html;
              var node = holder.content ? holder.content.firstElementChild : null;
              if (!node) return answer("empty");
              answer("");
              if (side !== "after") return;
              node.setAttribute("data-ferro-placement", item.id);
              if (item.position === "first") target.insertBefore(node, target.firstChild);
              else if (item.position === "last") target.appendChild(node);
              else if (item.position === "after") target.parentNode.insertBefore(node, target.nextSibling);
              else {
                target.parentNode.insertBefore(node, target);
                if (item.position === "replace") target.setAttribute("data-ferro-replaced", item.id);
              }
            });
          }
          // What the watcher below compares the page with: which components are on it, and
          // whether the anchor of each other one finds anything now that they are. A component
          // of another page is not waited for.
          window.__ferroPlaced = side === "after" ? placed.map(function(item, at) {
            var shown = !!placements[at] && placements[at].placed, seen = shown;
            if (!shown && placements[at] && placements[at].reason === "page") seen = true;
            else if (!shown) { try { seen = !!document.querySelector(item.anchor); } catch (e) { seen = false; } }
            return {id: item.id, anchor: item.anchor, shown: shown, seen: seen};
          }) : [];
          window.__ferroShownPage = here;
          if (side === "before") sheet.remove();
          if (!window.__ferroDesignPreviewWatch && typeof MutationObserver !== "undefined") {
            window.__ferroDesignPreviewWatch = true;
            var pending = 0;
            var isOwn = function(node) { return !!node && node.id === id; };
            var isSheet = function(node) { return !!node && (node.nodeName === "STYLE" || node.nodeName === "LINK"); };
            var schedule = function() {
              if (pending) clearTimeout(pending);
              pending = setTimeout(function() {
                pending = 0;
                var port = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers[handler];
                if (port) port.postMessage("styles-changed");
              }, 150);
            };
            var changesStyles = function(record) {
              var target = record.target, parent = target && target.parentNode;
              if (isOwn(target) || isOwn(parent)) return false;
              // The root and the body are watched for their theme attributes only.
              if (target === root || target === document.body) return true;
              if (isSheet(target) || isSheet(parent)) return true;
              var nodes = [].slice.call(record.addedNodes || []).concat([].slice.call(record.removedNodes || []));
              var found = false;
              nodes.forEach(function(node) {
                if (!isSheet(node) || isOwn(node)) return;
                found = true;
                // A linked stylesheet counts again once it has loaded.
                if (node.nodeName === "LINK" && node.addEventListener) node.addEventListener("load", schedule);
              });
              return found;
            };
            var watcher = new MutationObserver(function(records) {
              for (var i = 0; i < records.length; i++) {
                if (changesStyles(records[i])) { schedule(); return; }
              }
            });
            var theme = {attributes: true, attributeFilter: ["data-theme", "class", "style"]};
            watcher.observe(root, theme);
            if (document.head) watcher.observe(document.head, {childList: true, subtree: true, characterData: true});
            if (document.body) watcher.observe(document.body, theme);
            // The page asks to be shown again when a placed component is no longer there, when
            // an anchor that found nothing starts to find an element, and when the site shows
            // another page without loading one.
            var asks = [], waiting = 0;
            var look = function() {
              if (waiting) clearTimeout(waiting);
              waiting = setTimeout(function() {
                waiting = 0;
                var gone = (window.__ferroPlaced || []).some(function(item) {
                  try {
                    if (item.shown) return !document.querySelector('[data-ferro-placement="' + item.id + '"]');
                    return !item.seen && !!document.querySelector(item.anchor);
                  } catch (e) { return false; }
                });
                var moved = window.__ferroShownPage !== pageName();
                var now = Date.now();
                asks = asks.filter(function(time) { return now - time < 60000; });
                if (!(gone || moved) || asks.length >= 20) return;
                asks.push(now);
                var port = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers[handler];
                if (port) port.postMessage("components-changed");
              }, 200);
            };
            var placedWatcher = new MutationObserver(look);
            if (document.body) placedWatcher.observe(document.body, {childList: true, subtree: true});
            if (window.addEventListener) {
              window.addEventListener("popstate", look);
              window.addEventListener("hashchange", look);
            }
          }
          return JSON.stringify({light: light, changes: changes, placements: placements, page: here});
        })();
        """
    }
}
