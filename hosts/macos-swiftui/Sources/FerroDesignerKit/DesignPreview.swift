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

    public init(
        side: DesignPreviewSide,
        systemName: String,
        systemVersion: String,
        pageIsLight: Bool,
        propertyCount: Int,
        changes: [DesignPreviewChange],
        skippedPropertyNames: [String]
    ) {
        self.side = side
        self.systemName = systemName
        self.systemVersion = systemVersion
        self.pageIsLight = pageIsLight
        self.propertyCount = propertyCount
        self.changes = changes
        self.skippedPropertyNames = skippedPropertyNames
    }

    /// Changes to properties the site defines itself. These are the ones a person can see.
    public var visibleChanges: [DesignPreviewChange] { changes.filter { !$0.before.isEmpty } }

    /// Properties the system defines and the site does not.
    public var addedPropertyNames: [String] { changes.filter(\.before.isEmpty).map(\.name) }

    /// False when the site defines none of the system's properties, so After cannot change it.
    public var siteUsesTheSystem: Bool { propertyCount == 0 || addedPropertyNames.count < propertyCount }

    public var summary: String {
        guard siteUsesTheSystem else {
            return "This site does not use \(systemName)'s properties, so both sides look the same"
        }
        let count = visibleChanges.count
        let effect = "changes \(count) \(count == 1 ? "property" : "properties")"
        switch side {
        case .after:
            return "\(systemName) v\(systemVersion) " + (count == 0 ? "matches the site" : effect)
        case .before:
            return count == 0 ? "The site as it runs now" : "The site as it runs now. After \(effect)"
        }
    }

    /// The same fact for a bar too narrow for `summary`.
    public var shortSummary: String {
        guard siteUsesTheSystem else { return "Not used" }
        let count = visibleChanges.count
        return count == 0 ? "No changes" : "\(count) changed"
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

    /// What the page answers.
    public struct Reply: Codable, Equatable, Sendable {
        /// The colour mode the page showed before the stylesheet was added.
        public let light: Bool
        public let changes: [DesignPreviewChange]
    }

    /// Adds the stylesheet, compares each property with the site's own value, and takes the
    /// stylesheet away again for Before. The page does not paint in between. Returns `Reply` as JSON.
    ///
    /// The first call on a page also starts a watcher. A dev server adds the site's styles after
    /// the page has loaded, and a site can switch themes, so the page posts `styles-changed` to
    /// `messageHandlerName` when its own stylesheets or theme change. The preview's own
    /// stylesheet does not count.
    public static func showScript(_ sheet: DesignPreviewStylesheet, side: DesignPreviewSide) -> String {
        let text = LiveInspectBridge.jsString
        let names = "[" + sheet.propertyNames.map(text).joined(separator: ",") + "]"
        return """
        (function() {
          var id = \(text(styleElementID)), side = \(text(side.rawValue)), names = \(names);
          var handler = \(text(messageHandlerName));
          var css = {dark: \(text(sheet.css(pageIsLight: false))), light: \(text(sheet.css(pageIsLight: true)))};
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
          sheet.textContent = light ? css.light : css.dark;
          document.head.appendChild(sheet);
          var after = read(), changes = [];
          names.forEach(function(name) {
            if (before[name] !== after[name] && changes.length < \(reportedChangeLimit)) {
              changes.push({name: name, before: before[name], after: after[name]});
            }
          });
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
          }
          return JSON.stringify({light: light, changes: changes});
        })();
        """
    }
}
