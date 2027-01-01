import Foundation

/// What a page reports about one of its elements: the elements inside it, and the site's
/// rules that apply to each of them. A component is made from it.
public struct ElementCapture: Codable, Equatable, Sendable {
    public struct Attribute: Codable, Equatable, Sendable {
        public var name: String
        public var value: String

        public init(name: String, value: String) {
            self.name = name
            self.value = value
        }
    }

    public struct Element: Codable, Equatable, Sendable {
        public var tag: String
        /// Its number among the captured elements, in the order of the page. The root is 0.
        public var index: Int
        public var attributes: [Attribute]
        /// What the site calls this part, when it names parts as `block__part`.
        public var part: String?
        /// The class that styles this element most on the site, when one gives it three or
        /// more declarations. A class that sets one or two things is a utility, not a name.
        public var name: String?
        public var children: [Node]

        public init(
            tag: String, index: Int, attributes: [Attribute] = [], part: String? = nil, name: String? = nil, children: [Node] = []
        ) {
            self.tag = tag
            self.index = index
            self.attributes = attributes
            self.part = part
            self.name = name
            self.children = children
        }
    }

    /// Text, or an element.
    public indirect enum Node: Codable, Equatable, Sendable {
        case text(String)
        case element(Element)

        private enum CodingKeys: String, CodingKey { case text }

        public init(from decoder: Decoder) throws {
            let keyed = try decoder.container(keyedBy: CodingKeys.self)
            if let text = try keyed.decodeIfPresent(String.self, forKey: .text) {
                self = .text(text)
            } else {
                self = .element(try Element(from: decoder))
            }
        }

        public func encode(to encoder: Encoder) throws {
            switch self {
            case .text(let text):
                var keyed = encoder.container(keyedBy: CodingKeys.self)
                try keyed.encode(text, forKey: .text)
            case .element(let element):
                try element.encode(to: encoder)
            }
        }
    }

    public struct Declaration: Codable, Equatable, Sendable {
        public var name: String
        /// The value with the site's own variables resolved. Each colour is `rgba(r, g, b, a)`.
        public var value: String
        public var important: Bool

        public init(name: String, value: String, important: Bool = false) {
            self.name = name
            self.value = value
            self.important = important
        }
    }

    /// Declarations for some of the captured elements. Rules come weakest first, so a later
    /// rule wins over an earlier one, as it did on the site.
    public struct Rule: Codable, Equatable, Sendable {
        public var elements: [Int]
        /// A state or a part of the element, as the site wrote it: `:hover`, `::before`. Empty for none.
        public var state: String
        /// The conditions around the rule, outermost first, such as `@media (max-width: 600px)`.
        public var context: [String]
        public var declarations: [Declaration]

        public init(elements: [Int], state: String = "", context: [String] = [], declarations: [Declaration]) {
            self.elements = elements
            self.state = state
            self.context = context
            self.declarations = declarations
        }
    }

    /// What the page could not give.
    public struct Skipped: Codable, Equatable, Sendable {
        /// Stylesheets of another site, which a page may not read.
        public var sheets: Int
        /// Rules that apply only while an element around this one is in a state, such as `.card:hover .title`.
        public var ancestorStates: Int
        /// The sites those stylesheets come from, such as `fonts.googleapis.com`, each once.
        public var sheetHosts: [String]

        public init(sheets: Int = 0, ancestorStates: Int = 0, sheetHosts: [String] = []) {
            self.sheets = sheets
            self.ancestorStates = ancestorStates
            self.sheetHosts = sheetHosts
        }

        public init(from decoder: Decoder) throws {
            let keyed = try decoder.container(keyedBy: CodingKeys.self)
            sheets = try keyed.decodeIfPresent(Int.self, forKey: .sheets) ?? 0
            ancestorStates = try keyed.decodeIfPresent(Int.self, forKey: .ancestorStates) ?? 0
            sheetHosts = try keyed.decodeIfPresent([String].self, forKey: .sheetHosts) ?? []
        }
    }

    /// The page the element is on, as `DesignPreviewBridge.pageNameFunction` names it.
    public var page: String?
    public var root: Element
    /// How many elements were captured.
    public var count: Int
    public var rules: [Rule]
    public var skipped: Skipped

    public init(page: String?, root: Element, count: Int, rules: [Rule], skipped: Skipped = Skipped()) {
        self.page = page
        self.root = root
        self.count = count
        self.rules = rules
        self.skipped = skipped
    }
}

/// The question the app asks a page to make a component from one of its elements.
public enum ElementCaptureBridge {
    /// Marks the script, so a page double in a test can tell it from other scripts.
    public static let captureMarker = "__ferro_element_capture"
    /// The most elements one component is made from.
    public static let elementLimit = 150

    /// What the page answers when it cannot capture the element.
    struct Refusal: Decodable { let error: String }

    static let noMatch = "no element matches this selector"
    static let notASelector = "not a valid CSS selector"

    /// Returns `ElementCapture` as JSON, or `{"error": …}`.
    ///
    /// The script reads and changes nothing. It takes the element's own markup without ids,
    /// classes, handlers and scripts, then every rule of the site's stylesheets that applies to
    /// an element in it. A rule keeps the site's own values, so a width in percent stays a
    /// percentage. A variable the design system has stays a variable; any other is replaced by
    /// the value it has on that element. Every colour is rewritten as `rgba(r, g, b, a)`, so the
    /// app can give it a token.
    public static func captureScript(anchor: String, knownProperties: Set<String>) -> String {
        let known = knownProperties.sorted().map { "\(LiveInspectBridge.jsString($0)): true" }.joined(separator: ", ")
        return #"""
        (function() {
          var \#(captureMarker) = \#(LiveInspectBridge.jsString(anchor));
          var known = {\#(known)};
          var LIMIT = \#(elementLimit), previewSheet = \#(LiveInspectBridge.jsString(DesignPreviewBridge.styleElementID));
          \#(DesignPreviewBridge.pageNameFunction)
          function fail(message) { return JSON.stringify({error: message}); }

          var root;
          try { root = document.querySelector(\#(captureMarker)); } catch (e) { return fail("\#(notASelector)"); }
          if (!root) return fail("\#(noMatch)");
          for (var up = root; up && up.nodeType === 1; up = up.parentElement) {
            if (up.hasAttribute("data-ferro-placement")) return fail("this element is a placed component, not a part of the site");
          }
          var rootTag = root.localName.toLowerCase();
          if (rootTag === "html" || rootTag === "head" || rootTag === "body") {
            return fail("pick an element inside the page, not the whole page");
          }

          // The element's own markup.

          function words(text) {
            var out = {};
            text.split(" ").forEach(function(word) { out[word] = true; });
            return out;
          }
          var SKIP = words("script style link iframe frame frameset object embed applet base meta noscript template ferro-inspect-outline");
          var KEEP = words("href src alt title type placeholder role target rel width height colspan rowspan datetime lang dir disabled "
            + "checked open value loading start reversed scope span min max rows cols readonly required selected multiple poster");
          // These name another element by its id, and a component has no ids.
          var REFERS = words("aria-labelledby aria-describedby aria-controls aria-owns aria-activedescendant aria-details "
            + "aria-errormessage aria-flowto");
          var elements = [], nodes = [], tooMany = false;

          function siteAddress(value) {
            if (/^\s*#/.test(value)) return value;
            try {
              var url = new URL(value, document.baseURI);
              if (url.protocol === "javascript:" || url.protocol === "vbscript:") return "#";
              return url.origin === window.location.origin ? url.pathname + url.search + url.hash : url.href;
            } catch (e) { return value; }
          }
          function attributesOf(el, drawing) {
            var out = [];
            for (var i = 0; i < el.attributes.length; i++) {
              var name = el.attributes[i].name, lower = name.toLowerCase(), value = el.attributes[i].value;
              if (!/^[A-Za-z_:][A-Za-z0-9_:.-]*$/.test(name)) continue;
              if (/^on/.test(lower) || lower === "style" || lower === "class") continue;
              if (drawing) { if (/^data-/.test(lower)) continue; }
              else if (!(KEEP[lower] || (/^aria-/.test(lower) && !REFERS[lower]))) continue;
              if (lower === "href" || lower === "src" || lower === "xlink:href" || lower === "poster") value = siteAddress(value);
              if (/javascript\s*:/i.test(value)) continue;
              out.push({name: name, value: value});
            }
            return out;
          }
          function isInline(node) {
            if (node.nodeType === 3) return true;
            return node.nodeType === 1 && /^inline/.test(window.getComputedStyle(node).display);
          }
          function walk(el, drawing, verbatim) {
            var tag = el.localName, isDrawing = drawing || tag.toLowerCase() === "svg";
            var keepSpace = verbatim || tag === "pre" || tag === "textarea";
            var node = {tag: isDrawing ? tag : tag.toLowerCase(), index: elements.length, attributes: attributesOf(el, isDrawing), children: []};
            elements.push(el);
            nodes.push(node);
            var names = (el.getAttribute("class") || "").split(/\s+/);
            for (var n = 0; n < names.length; n++) {
              var at = names[n].indexOf("__");
              if (at > 0 && at + 2 < names[n].length) { node.part = names[n].slice(at + 2).split("--")[0]; break; }
            }
            var kids = el.childNodes;
            for (var i = 0; i < kids.length && !tooMany; i++) {
              var kid = kids[i];
              if (kid.nodeType === 3) {
                var text = keepSpace ? kid.nodeValue : kid.nodeValue.replace(/\s+/g, " ");
                if (text === "") continue;
                if (text === " " && !keepSpace) {
                  var before = kid.previousSibling, after = kid.nextSibling;
                  if (!before || !after || !isInline(before) || !isInline(after)) continue;
                }
                node.children.push({text: text});
              } else if (kid.nodeType === 1) {
                if (SKIP[kid.localName.toLowerCase()] || kid.hasAttribute("data-ferro-placement")) continue;
                if (elements.length >= LIMIT) { tooMany = true; break; }
                node.children.push(walk(kid, isDrawing, keepSpace));
              }
            }
            return node;
          }
          var tree = walk(root, false, false);
          if (tooMany) return fail("this element has more than " + LIMIT + " elements inside it; pick a smaller part");

          // Text helpers that leave quotes and brackets whole.

          function splitTop(text, separator) {
            var parts = [], depth = 0, quote = null, start = 0;
            for (var i = 0; i < text.length; i++) {
              var c = text[i];
              if (quote) { if (c === "\\") i++; else if (c === quote) quote = null; continue; }
              if (c === "\\") { i++; continue; }
              if (c === '"' || c === "'") quote = c;
              else if (c === "(" || c === "[") depth++;
              else if (c === ")" || c === "]") depth = Math.max(0, depth - 1);
              else if (c === separator && depth === 0) { parts.push(text.slice(start, i)); start = i + 1; }
            }
            parts.push(text.slice(start));
            return parts;
          }
          function closing(text, open) {
            var depth = 0, quote = null;
            for (var i = open; i < text.length; i++) {
              var c = text[i];
              if (quote) { if (c === "\\") i++; else if (c === quote) quote = null; continue; }
              if (c === '"' || c === "'") quote = c;
              else if (c === "(") depth++;
              else if (c === ")") { depth--; if (depth === 0) return i; }
            }
            return -1;
          }

          // Variables: one the design system has stays; any other becomes its value on the element.

          function resolveVars(value, el, all) {
            var out = "", i = 0;
            while (i < value.length) {
              var at = value.indexOf("var(", i);
              if (at < 0) { out += value.slice(i); break; }
              if (at > 0 && /[A-Za-z0-9_-]/.test(value[at - 1])) { out += value.slice(i, at + 4); i = at + 4; continue; }
              var close = closing(value, at + 3);
              if (close < 0) return null;
              var parts = splitTop(value.slice(at + 4, close), ","), name = parts[0].trim();
              out += value.slice(i, at);
              if (known[name] && !all) {
                out += "var(" + name + ")";
              } else {
                var now = window.getComputedStyle(el).getPropertyValue(name).trim();
                if (now === "" && parts.length > 1) now = resolveVars(parts.slice(1).join(",").trim(), el, all);
                if (now === null || now === "") return null;
                out += now;
              }
              i = close + 1;
            }
            return out;
          }

          // Colours: each one becomes rgba(r, g, b, a).

          var canvas = document.createElement("canvas");
          canvas.width = 1; canvas.height = 1;
          var pen = canvas.getContext ? canvas.getContext("2d", {willReadFrequently: true}) : null;
          var seen = {};
          var KEYWORDS = words("transparent currentcolor inherit initial unset revert revert-layer none auto");
          var COLOUR_FUNCTIONS = words("rgb rgba hsl hsla hwb lab lch oklab oklch color color-mix light-dark");
          function canonical(r, g, b, a) { return "rgba(" + r + ", " + g + ", " + b + ", " + (Math.round(a * 1000) / 1000) + ")"; }
          function asColour(text) {
            if (Object.prototype.hasOwnProperty.call(seen, text)) return seen[text];
            var out = null;
            try {
              if (pen && window.CSS && CSS.supports("color", text)) {
                pen.fillStyle = "#000000";
                pen.fillStyle = text;
                var written = String(pen.fillStyle), m;
                if ((m = written.match(/^#([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i))) {
                  out = canonical(parseInt(m[1], 16), parseInt(m[2], 16), parseInt(m[3], 16), 1);
                } else if ((m = written.match(/^rgba?\(\s*(\d+),\s*(\d+),\s*(\d+)(?:,\s*([0-9.]+))?\s*\)$/i))) {
                  out = canonical(+m[1], +m[2], +m[3], m[4] === undefined ? 1 : parseFloat(m[4]));
                } else {
                  pen.clearRect(0, 0, 1, 1);
                  pen.fillRect(0, 0, 1, 1);
                  var pixel = pen.getImageData(0, 0, 1, 1).data;
                  out = canonical(pixel[0], pixel[1], pixel[2], pixel[3] / 255);
                }
              }
            } catch (e) { out = null; }
            seen[text] = out;
            return out;
          }
          function takesColour(property) {
            return property === "fill" || property === "stroke" || property === "text-decoration" || property === "column-rule"
              || /^(background|border|outline)/.test(property) || /color|shadow/.test(property);
          }
          function withColours(property, value, el) {
            var out = "", i = 0, named = takesColour(property);
            while (i < value.length) {
              var c = value[i];
              if (c === '"' || c === "'") {
                var end = i + 1;
                while (end < value.length && value[end] !== c) end += value[end] === "\\" ? 2 : 1;
                out += value.slice(i, end + 1);
                i = end + 1;
                continue;
              }
              if (c === "#") {
                var hex = value.slice(i).match(/^#[0-9a-fA-F]{3,8}(?![0-9A-Za-z_-])/);
                var colour = hex && asColour(hex[0]);
                if (colour) { out += colour; i += hex[0].length; continue; }
              }
              var startsWord = /[A-Za-z_-]/.test(c) && (i === 0 || !/[A-Za-z0-9_-]/.test(value[i - 1]));
              var word = startsWord ? value.slice(i).match(/^-?[A-Za-z_][A-Za-z0-9_-]*/) : null;
              if (!word) { out += c; i++; continue; }
              var name = word[0], lower = name.toLowerCase(), next = i + name.length;
              if (value[next] === "(") {
                var close = closing(value, next);
                if (close < 0) { out += value.slice(i); break; }
                var call = value.slice(i, close + 1);
                if (lower === "url" || lower === "var") { out += call; i = close + 1; continue; }
                if (COLOUR_FUNCTIONS[lower]) {
                  var plain = call.indexOf("var(") >= 0 ? resolveVars(call, el, true) : call;
                  out += (plain && plain.indexOf("var(") < 0 && asColour(plain)) || call;
                  i = close + 1;
                  continue;
                }
                out += name + "(";
                i = next + 1;
                continue;
              }
              var byName = named && !KEYWORDS[lower] ? asColour(name) : null;
              out += byName || name;
              i = next;
            }
            return out;
          }

          // Declarations of one rule, as they hold for one element.

          function declarationsOf(style, el) {
            var out = [];
            splitTop(style.cssText || "", ";").forEach(function(part) {
              var colon = part.indexOf(":");
              if (colon < 0) return;
              var name = part.slice(0, colon).trim(), value = part.slice(colon + 1).trim();
              if (!name || !value || name.slice(0, 2) === "--") return;
              var important = /!\s*important\s*$/i.test(value);
              if (important) value = value.replace(/\s*!\s*important\s*$/i, "");
              name = name.toLowerCase();
              if (value.indexOf("var(") >= 0) {
                value = resolveVars(value, el, false);
                if (value === null) return;
              }
              out.push({name: name, value: withColours(name, value, el), important: important});
            });
            return out;
          }

          // Selectors. A state of the element itself is kept. A state of an element around it is not.

          function dynamic() {
            return /(?<!\\)(?::(?:hover|active|focus-visible|focus-within|focus|visited|target|checked|disabled|enabled|invalid|valid|required|optional|placeholder-shown|indeterminate|read-only|read-write|default|user-invalid|user-valid|autofill)(?![A-Za-z0-9_(-])|::?(?:before|after|placeholder|selection|marker|first-line|first-letter|backdrop|file-selector-button)(?![A-Za-z0-9_(-])|::-webkit-[a-z-]+)/gi;
          }
          function subjectStart(selector) {
            var depth = 0, quote = null, last = 0;
            for (var i = 0; i < selector.length; i++) {
              var c = selector[i];
              if (quote) { if (c === "\\") i++; else if (c === quote) quote = null; continue; }
              if (c === "\\") { i++; continue; }
              if (c === '"' || c === "'") quote = c;
              else if (c === "(" || c === "[") depth++;
              else if (c === ")" || c === "]") depth--;
              else if (depth === 0 && (c === " " || c === ">" || c === "+" || c === "~")) last = i + 1;
            }
            return last;
          }
          function specificity(selector) {
            var s = selector.replace(/:where\((?:[^()]|\([^()]*\))*\)/g, "").replace(/"[^"]*"|'[^']*'/g, "");
            var ids = (s.match(/#[A-Za-z0-9_-]+/g) || []).length;
            var attributes = (s.match(/\[[^\]]*\]/g) || []).length;
            s = s.replace(/\[[^\]]*\]/g, "");
            var pseudoElements = (s.match(/::[A-Za-z-]+/g) || []).length;
            s = s.replace(/::[A-Za-z-]+/g, "");
            var classes = (s.match(/\.[A-Za-z0-9_\\-]+/g) || []).length;
            var pseudoClasses = (s.match(/:(?!is\b|not\b|has\b)[A-Za-z-]+/g) || []).length;
            s = s.replace(/#[A-Za-z0-9_-]+|\.[A-Za-z0-9_\\-]+|:[A-Za-z-]+/g, " ");
            var types = (s.match(/(?:^|[\s>+~(,])[A-Za-z][A-Za-z0-9-]*/g) || []).length;
            return [ids, classes + attributes + pseudoClasses, types + pseudoElements];
          }

          var records = [], order = 0, layers = {}, layerCount = 0, unreadable = 0, hosts = {}, ancestorStates = 0;
          // How many declarations each class gives each element. The class that gives most is the site's name for it.
          var weights = [];
          function unread(href) {
            unreadable++;
            if (!href) return;
            try { hosts[new URL(href, document.baseURI).host] = true; } catch (e) {}
          }
          function layerRank(name) {
            if (!name) name = "(unnamed " + layerCount + ")";
            if (!Object.prototype.hasOwnProperty.call(layers, name)) layers[name] = layerCount++;
            return layers[name];
          }
          function anyMatch(selector) {
            for (var i = 0; i < elements.length; i++) {
              try { if (elements[i].matches(selector)) return true; } catch (e) { return false; }
            }
            return false;
          }
          function consider(selectorText, style, context, layer) {
            var text = style.cssText || "";
            if (!text) return;
            // Without a variable the declarations are the same for every element, so they are read once, and only for a rule that applies.
            var sameForAll = text.indexOf("var(") < 0, fixed = null;
            splitTop(selectorText, ",").forEach(function(raw) {
              var selector = raw.trim(), mine = order++;
              if (!selector) return;
              var cut = subjectStart(selector), around = selector.slice(0, cut), subject = selector.slice(cut);
              var plain = subject.replace(dynamic(), "") || "*";
              if (dynamic().test(around)) {
                if (anyMatch(around.replace(dynamic(), "") + plain)) ancestorStates++;
                return;
              }
              var state = (subject.match(dynamic()) || []).join("");
              var oneClass = state === "" ? plain.match(/^\.(-?[_a-zA-Z][_a-zA-Z0-9-]*)$/) : null;
              var groups = {}, keys = [];
              for (var i = 0; i < elements.length; i++) {
                var hit;
                try { hit = elements[i].matches(around + plain); } catch (e) { return; }
                if (!hit) continue;
                var found = sameForAll ? (fixed || (fixed = declarationsOf(style, root))) : declarationsOf(style, elements[i]);
                if (!found.length) continue;
                if (oneClass) {
                  var own = weights[i] || (weights[i] = {});
                  own[oneClass[1]] = (own[oneClass[1]] || 0) + found.length;
                }
                var key = JSON.stringify(found);
                if (!groups[key]) { groups[key] = {elements: [], declarations: found}; keys.push(key); }
                groups[key].elements.push(i);
              }
              keys.forEach(function(key) {
                records.push({elements: groups[key].elements, state: state, context: context, declarations: groups[key].declarations,
                              layer: layer, weight: specificity(selector), order: mine});
              });
            });
          }
          function isA(rule, kind) { return typeof window[kind] === "function" && rule instanceof window[kind]; }
          function walkRules(rules, parent, context, layer) {
            for (var i = 0; i < rules.length; i++) {
              var rule = rules[i];
              if (isA(rule, "CSSStyleRule")) {
                var selector = rule.selectorText;
                if (parent) {
                  selector = splitTop(selector, ",").map(function(one) {
                    one = one.trim();
                    return one.indexOf("&") >= 0 ? one.split("&").join(":is(" + parent + ")") : ":is(" + parent + ") " + one;
                  }).join(", ");
                }
                consider(selector, rule.style, context, layer);
                if (rule.cssRules && rule.cssRules.length) walkRules(rule.cssRules, selector, context, layer);
              } else if (isA(rule, "CSSNestedDeclarations")) {
                if (parent) consider(parent, rule.style, context, layer);
              } else if (isA(rule, "CSSMediaRule")) {
                walkRules(rule.cssRules, parent, context.concat(["@media " + rule.conditionText]), layer);
              } else if (isA(rule, "CSSSupportsRule")) {
                walkRules(rule.cssRules, parent, context.concat(["@supports " + rule.conditionText]), layer);
              } else if (isA(rule, "CSSContainerRule")) {
                walkRules(rule.cssRules, parent, context.concat(["@container " + rule.conditionText]), layer);
              } else if (isA(rule, "CSSLayerBlockRule")) {
                walkRules(rule.cssRules, parent, context, layerRank(rule.name));
              } else if (isA(rule, "CSSLayerStatementRule")) {
                [].slice.call(rule.nameList || []).forEach(layerRank);
              } else if (isA(rule, "CSSImportRule")) {
                var inner = null;
                try { inner = rule.styleSheet && rule.styleSheet.cssRules; } catch (e) { unread(rule.styleSheet ? rule.styleSheet.href : rule.href); }
                if (inner) {
                  var media = rule.media && rule.media.mediaText;
                  walkRules(inner, null, media && media !== "all" ? context.concat(["@media " + media]) : context,
                            rule.layerName != null ? layerRank(rule.layerName) : layer);
                }
              }
            }
          }
          var sheets = [].slice.call(document.styleSheets || []).concat([].slice.call(document.adoptedStyleSheets || []));
          sheets.forEach(function(sheet) {
            if (sheet.disabled || (sheet.ownerNode && sheet.ownerNode.id === previewSheet)) return;
            var rules;
            try { rules = sheet.cssRules; } catch (e) { unread(sheet.href); return; }
            var media = sheet.media && sheet.media.mediaText;
            if (rules) walkRules(rules, null, media && media !== "all" ? ["@media " + media] : [], null);
          });

          // Weakest first: a rule in a layer loses to one outside, then the selector's weight, then the order on the site.
          records.sort(function(a, b) {
            var la = a.layer === null ? Infinity : a.layer, lb = b.layer === null ? Infinity : b.layer;
            if (la !== lb) return la < lb ? -1 : 1;
            for (var i = 0; i < 3; i++) if (a.weight[i] !== b.weight[i]) return a.weight[i] - b.weight[i];
            return a.order - b.order;
          });

          var rules = [];
          var inherited = asColour(window.getComputedStyle(root).color);
          if (inherited) rules.push({elements: [0], state: "", context: [], declarations: [{name: "color", value: inherited, important: false}]});
          records.forEach(function(r) {
            rules.push({elements: r.elements, state: r.state, context: r.context, declarations: r.declarations});
          });
          elements.forEach(function(el, index) {
            if (!el.getAttribute("style") || !el.style) return;
            var own = declarationsOf(el.style, el);
            if (own.length) rules.push({elements: [index], state: "", context: [], declarations: own});
          });
          nodes.forEach(function(node, index) {
            var own = weights[index] || {}, best = null, most = 2;
            Object.keys(own).forEach(function(name) {
              if (own[name] > most) { most = own[name]; best = name; }
            });
            if (best) node.name = best;
          });
          return JSON.stringify({
            page: pageName(), count: elements.length, root: tree, rules: rules,
            skipped: {sheets: unreadable, ancestorStates: ancestorStates, sheetHosts: Object.keys(hosts)}
          });
        })();
        """#
    }
}
