import Foundation

// MARK: - Live Click-to-Inspect Bridge (Localhost WKWebView)

public struct InspectedElementSnapshot: Codable, Equatable, Sendable {
    public let selector: String
    public let tag: String
    public let text: String
    public let computedColorHex: String
    public let computedBackgroundHex: String
    public let computedRadiusPx: Double
    public let computedPadding: String
    public let matchedTokens: [String: String]
    public let violatedProperties: [String]
    public let suggestedTokenName: String?
    public let suggestedCssVar: String?
    /// A CSS selector that finds this element and no other. Empty when the page sent none.
    /// `selector` is short and may match many elements, so a placement uses this one.
    public let path: String

    public init(
        selector: String,
        tag: String,
        text: String,
        computedColorHex: String,
        computedBackgroundHex: String,
        computedRadiusPx: Double,
        computedPadding: String,
        matchedTokens: [String: String] = [:],
        violatedProperties: [String] = [],
        suggestedTokenName: String? = nil,
        suggestedCssVar: String? = nil,
        path: String = ""
    ) {
        self.path = path
        self.selector = selector
        self.tag = tag
        self.text = text
        self.computedColorHex = computedColorHex
        self.computedBackgroundHex = computedBackgroundHex
        self.computedRadiusPx = computedRadiusPx
        self.computedPadding = computedPadding
        self.matchedTokens = matchedTokens
        self.violatedProperties = violatedProperties
        self.suggestedTokenName = suggestedTokenName
        self.suggestedCssVar = suggestedCssVar
    }
}

public enum LiveInspectBridge {
    /// Localhost-only JS probe returning a JSON array of computed DOM metrics.
    public static let DOMProbeScript: String = #"""
    (function() {
      function toHex(c) {
        if (!c) return "";
        if (c.startsWith("#")) return c.toLowerCase();
        var m = c.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([0-9.]+))?\)/i);
        if (!m) return "";
        if (m[4] !== undefined && parseFloat(m[4]) === 0) return "";
        return "#" + [m[1], m[2], m[3]].map(function(v) {
          return parseInt(v, 10).toString(16).padStart(2, "0");
        }).join("");
      }
      function selectorFor(el) {
        if (el.id) return "#" + el.id;
        var cls = (typeof el.className === "string" && el.className.trim())
          ? "." + el.className.trim().split(/\s+/).slice(0, 2).join(".")
          : "";
        return el.tagName.toLowerCase() + cls;
      }
      var vw = Math.max(window.innerWidth || 1, 1);
      var vh = Math.max(window.innerHeight || 1, 1);
      var nodes = Array.from(document.querySelectorAll("h1,h2,h3,h4,p,a,button,input,select,textarea,label,span,div,section,header,nav,article,footer"));
      var out = [];
      for (var i = 0; i < nodes.length && out.length < 80; i++) {
        var el = nodes[i];
        var rect = el.getBoundingClientRect();
        if (rect.width < 2 || rect.height < 2) continue;
        if (rect.bottom < 0 || rect.top > vh) continue;
        var cs = window.getComputedStyle(el);
        if (cs.display === "none" || cs.visibility === "hidden" || parseFloat(cs.opacity) === 0) continue;
        var tag = el.tagName.toLowerCase();
        var text = (el.innerText || el.value || "").trim().slice(0, 80);
        var bg = toHex(cs.backgroundColor);
        var isInteractive = tag === "button" || tag === "a" || tag === "input" || tag === "select";
        if (!text && !bg && !isInteractive) continue;
        var clipped = (el.scrollWidth > el.clientWidth + 1) || (el.scrollHeight > el.clientHeight + 2 && (cs.overflow === "hidden" || cs.overflowX === "hidden" || cs.overflowY === "hidden"));
        var role = el.getAttribute("role") || "";
        if (!role && isInteractive && (el.className || "").toString().toLowerCase().includes("primary")) role = "primary button";
        out.push({
          selector: selectorFor(el),
          tag: tag,
          text: text,
          xPct: Math.max(0, Math.min(100, ((rect.left + rect.width / 2) / vw) * 100)),
          yPct: Math.max(0, Math.min(100, ((rect.top + rect.height / 2) / vh) * 100)),
          widthPx: Math.round(rect.width * 10) / 10,
          heightPx: Math.round(rect.height * 10) / 10,
          colorHex: toHex(cs.color),
          bgHex: bg,
          fontSizePx: parseFloat(cs.fontSize) || 14,
          borderRadiusPx: parseFloat(cs.borderRadius) || 0,
          isClipped: clipped,
          role: role
        });
      }
      return JSON.stringify(out);
    })();
    """#

    /// JavaScript source of `elementPath(el)`: a CSS selector that finds `el` and no other.
    ///
    /// It walks up from the element and stops at the nearest ancestor with an id that only one
    /// element has, at `body`, or at `html`. Each step below that names the tag and its number
    /// among siblings of the same tag. An id that is not a plain name is matched as an attribute.
    ///
    /// The path names an element of the site's own page. A component the preview placed is not
    /// part of that page: it is not counted among siblings, and it and everything in it get an
    /// empty path.
    public static let elementPathFunction: String = #"""
    function elementPath(el) {
      var hasDocument = typeof document !== "undefined" && !!document.querySelectorAll;
      function isPlaced(node) { return !!node.hasAttribute && node.hasAttribute("data-ferro-placement"); }
      for (var up = el; up && up.nodeType === 1; up = up.parentElement) {
        if (isPlaced(up)) return "";
      }
      function idSelector(id) {
        if (/^[A-Za-z_][A-Za-z0-9_-]*$/.test(id)) return "#" + id;
        return '[id="' + id.replace(/\\/g, "\\\\").replace(/"/g, '\\"') + '"]';
      }
      function isOnlyMatch(selector) {
        if (!hasDocument) return true;
        try { return document.querySelectorAll(selector).length === 1; } catch (e) { return false; }
      }
      var steps = [];
      for (var cur = el; cur && cur.nodeType === 1; cur = cur.parentElement) {
        var tag = cur.tagName.toLowerCase();
        if (tag === "html" || tag === "body") { steps.unshift(tag); break; }
        if (cur.id) {
          var byId = idSelector(cur.id);
          if (isOnlyMatch(byId)) { steps.unshift(byId); break; }
        }
        var number = 1;
        for (var before = cur.previousElementSibling; before; before = before.previousElementSibling) {
          if (before.tagName === cur.tagName && !isPlaced(before)) number++;
        }
        steps.unshift(tag + ":nth-of-type(" + number + ")");
      }
      return steps.join(" > ");
    }
    """#

    /// Localhost-only interactive click-to-inspect overlay script posting snapshots to `ferroInspect`.
    public static let ClickInspectScript: String = #"""
    (function() {
      if (window.__ferroInspectInstalled) return "already-installed";
      window.__ferroInspectInstalled = true;
      window.__ferroInspectActive = false;

      // Keep the page's styles, component paths and critique targets untouched.
      // Each outline lives outside the body, only while it has a target.
      function outline(border) {
        var box = document.createElement("ferro-inspect-outline");
        box.setAttribute("aria-hidden", "true");
        box.style.cssText = "all:initial;position:fixed;pointer-events:none;box-sizing:border-box;" +
          "z-index:2147483647;border:" + border + " #38bdf8;";
        var target = null;
        var resize = new ResizeObserver(draw);
        function draw() {
          if (!target) return;
          if (!target.isConnected) return show(null);
          var r = target.getBoundingClientRect();
          box.style.display = r.width && r.height ? "block" : "none";
          box.style.left = r.left + "px";
          box.style.top = r.top + "px";
          box.style.width = r.width + "px";
          box.style.height = r.height + "px";
        }
        function show(element) {
          if (target === element) return;
          resize.disconnect();
          target = element;
          if (!target) { box.remove(); return; }
          draw();
          document.documentElement.appendChild(box);
          resize.observe(target);
        }
        return { show, draw, get target() { return target; } };
      }
      var hover = outline("1px dashed");
      var selection = outline("2px solid");
      function clearHover() { hover.show(null); }
      function redraw() { selection.draw(); hover.draw(); }
      window.__ferroInspectClear = function() { clearHover(); selection.show(null); };
      window.addEventListener("scroll", redraw, true);
      window.addEventListener("resize", redraw);
      window.addEventListener("blur", clearHover);
      document.addEventListener("mouseleave", clearHover);
      document.addEventListener("mouseout", function(e) {
        if (!e.relatedTarget) clearHover();
      }, true);

      function toHex(c) {
        if (!c) return "";
        if (c.startsWith("#")) return c.toLowerCase();
        var m = c.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([0-9.]+))?\)/i);
        if (!m) return "";
        if (m[4] !== undefined && parseFloat(m[4]) === 0) return "";
        return "#" + [m[1], m[2], m[3]].map(function(v) {
          return parseInt(v, 10).toString(16).padStart(2, "0");
        }).join("");
      }
      function selectorFor(el) {
        if (el.id) return "#" + el.id;
        var cls = (typeof el.className === "string" && el.className.trim())
          ? "." + el.className.trim().split(/\s+/).slice(0, 2).join(".")
          : "";
        return el.tagName.toLowerCase() + cls;
      }
      function resolveBg(el) {
        var cur = el;
        while (cur && cur.nodeType === 1) {
          var bg = toHex(window.getComputedStyle(cur).backgroundColor);
          if (bg) return bg;
          cur = cur.parentElement;
        }
        return "";
      }
      \#(elementPathFunction)

      document.addEventListener("mousemove", function(e) {
        if (!window.__ferroInspectActive || !(e.target instanceof Element)) return;
        hover.show(e.target === selection.target ? null : e.target);
      }, true);

      document.addEventListener("click", function(e) {
        if (!window.__ferroInspectActive) return;
        e.preventDefault();
        e.stopPropagation();
        var target = e.target;
        if (!(target instanceof Element)) return;
        clearHover();
        selection.show(target);
        var cs = window.getComputedStyle(target);
        var payload = {
          selector: selectorFor(target),
          tag: target.tagName.toLowerCase(),
          text: (target.innerText || target.value || "").trim().slice(0, 80),
          computedColorHex: toHex(cs.color),
          computedBackgroundHex: resolveBg(target),
          computedRadiusPx: parseFloat(cs.borderRadius) || 0,
          computedPadding: cs.padding || "0px",
          path: elementPath(target)
        };
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.ferroInspect) {
          window.webkit.messageHandlers.ferroInspect.postMessage(JSON.stringify(payload));
        }
      }, true);

      return "installed";
    })();
    """#

    /// Toggles the installed click-to-inspect mode on or off.
    public static func clickInspectToggleScript(enabled: Bool) -> String {
        "window.__ferroInspectActive = \(enabled ? "true" : "false"); if (!window.__ferroInspectActive) window.__ferroInspectClear?.();"
    }

    /// Takes the outline off the picked element. Inspect stays as it is.
    public static let clearSelectionScript = #"window.__ferroInspectClear?.(); "cleared";"#

    /// Sets a CSS custom property on `:root` and returns the value the page now holds.
    public static func cssOverrideScript(varName: String, value: String) -> String {
        let name = jsString(sanitizeCSSIdentifier(varName))
        return "document.documentElement.style.setProperty(\(name), \(jsString(value))); document.documentElement.style.getPropertyValue(\(name));"
    }

    /// Returns the first match's computed styles as JSON, or `{"error": …}`.
    public static func inspectElementScript(selector: String) -> String {
        """
        (function() {
          function toHex(c) {
            var m = (c || "").match(/rgba?\\((\\d+),\\s*(\\d+),\\s*(\\d+)(?:,\\s*([0-9.]+))?\\)/i);
            if (!m || (m[4] !== undefined && parseFloat(m[4]) === 0)) return "";
            return "#" + [m[1], m[2], m[3]].map(function(v) { return parseInt(v, 10).toString(16).padStart(2, "0"); }).join("");
          }
          \(elementPathFunction)
          var selector = \(jsString(selector)), el;
          try { el = document.querySelector(selector); } catch (e) { return JSON.stringify({error: "not a valid CSS selector"}); }
          if (!el) return JSON.stringify({error: "no element matches this selector"});
          var bg = "";
          for (var cur = el; cur && !bg; cur = cur.parentElement) bg = toHex(window.getComputedStyle(cur).backgroundColor);
          var cs = window.getComputedStyle(el);
          return JSON.stringify({
            selector: selector,
            tag: el.tagName.toLowerCase(),
            text: (el.innerText || el.value || "").trim().slice(0, 80),
            computedColorHex: toHex(cs.color),
            computedBackgroundHex: bg,
            computedRadiusPx: parseFloat(cs.borderRadius) || 0,
            computedPadding: cs.padding || "0px",
            path: elementPath(el)
          });
        })();
        """
    }

    /// Parses an element snapshot payload and maps computed styles against the active Design System.
    public static func resolveSnapshot(
        from jsonString: String,
        designSystem: DesignSystemModel,
        lightMode: Bool
    ) -> InspectedElementSnapshot? {
        guard let data = jsonString.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let selector = (dict["selector"] as? String) ?? ""
        let tag = (dict["tag"] as? String) ?? ""
        guard !selector.isEmpty || !tag.isEmpty else { return nil }
        let text = (dict["text"] as? String) ?? ""
        let colorHex = normalizeHex((dict["computedColorHex"] as? String) ?? (dict["colorHex"] as? String) ?? "")
        let bgHex = normalizeHex((dict["computedBackgroundHex"] as? String) ?? (dict["bgHex"] as? String) ?? "")
        let radiusPx = (dict["computedRadiusPx"] as? Double)
            ?? Double(dict["computedRadiusPx"] as? Int ?? 0)
        let padding = (dict["computedPadding"] as? String) ?? (dict["padding"] as? String) ?? "0px"
        let path = ((dict["path"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        var colorEntries: [(name: String, cssVar: String, hex: String)] = []
        for tok in designSystem.tokens {
            let resolved = normalizeHex(designSystem.resolvedColorHex(named: tok.name, lightMode: lightMode, fallback: ""))
            guard isHex6(resolved) else { continue }
            let cssVar = tok.cssVar.isEmpty ? "--\(tok.name.replacingOccurrences(of: ".", with: "-"))" : tok.cssVar
            colorEntries.append((name: tok.name, cssVar: cssVar, hex: resolved))
        }

        var matchedTokens: [String: String] = [:]
        var violatedProperties: [String] = []
        var suggestedTokenName: String? = nil
        var suggestedCssVar: String? = nil

        if isHex6(colorHex) {
            if let exact = colorEntries.first(where: { $0.hex == colorHex }) {
                matchedTokens["color"] = exact.name
                suggestedTokenName = suggestedTokenName ?? exact.name
                suggestedCssVar = suggestedCssVar ?? exact.cssVar
            } else {
                violatedProperties.append("color")
                if let nearest = nearestToken(to: colorHex, in: colorEntries) {
                    suggestedTokenName = nearest.name
                    suggestedCssVar = nearest.cssVar
                }
            }
        }

        if isHex6(bgHex) {
            if let exact = colorEntries.first(where: { $0.hex == bgHex }) {
                matchedTokens["background-color"] = exact.name
                if suggestedTokenName == nil {
                    suggestedTokenName = exact.name
                    suggestedCssVar = exact.cssVar
                }
            } else {
                violatedProperties.append("background-color")
                if suggestedTokenName == nil, let nearest = nearestToken(to: bgHex, in: colorEntries) {
                    suggestedTokenName = nearest.name
                    suggestedCssVar = nearest.cssVar
                }
            }
        }

        if isHex6(colorHex), isHex6(bgHex) {
            let fg = PaletteRGB(hex: colorHex)
            let bg = PaletteRGB(hex: bgHex)
            let wcag = PaletteRGB.wcagContrastRatio(fg, bg)
            let apca = abs(ColorScience.apcaContrast(text: fg, background: bg))
            if wcag < designSystem.guardrails.minWcagContrast || apca < designSystem.guardrails.minApcaBodyLc {
                violatedProperties.append("contrast")
            }
        }

        if radiusPx > 0 {
            if designSystem.prefersSquareGeometry {
                violatedProperties.append("border-radius")
            } else {
                let radiusScale = extractRadiusPx(from: designSystem)
                if !radiusScale.isEmpty && radiusPx < 999 && !radiusScale.contains(where: { abs($0 - radiusPx) < 0.5 }) {
                    violatedProperties.append("border-radius")
                }
            }
        }

        return InspectedElementSnapshot(
            selector: selector,
            tag: tag,
            text: text,
            computedColorHex: colorHex,
            computedBackgroundHex: bgHex,
            computedRadiusPx: radiusPx,
            computedPadding: padding,
            matchedTokens: matchedTokens,
            violatedProperties: violatedProperties,
            suggestedTokenName: suggestedTokenName,
            suggestedCssVar: suggestedCssVar,
            path: path
        )
    }

    // MARK: - Helpers

    private static func sanitizeCSSIdentifier(_ raw: String) -> String {
        let filtered = raw.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return filtered.hasPrefix("--") ? filtered : "--\(filtered)"
    }

    /// Quotes text as a JavaScript string literal. Everything except plain characters is \\u-escaped.
    static func jsString(_ raw: String) -> String {
        let body = raw.utf16.map { unit -> String in
            let isPlain = (0x20...0x7E).contains(unit) && ![0x22, 0x27, 0x3C, 0x5C].contains(unit)
            return isPlain ? String(UnicodeScalar(UInt8(unit))) : String(format: "\\u%04x", Int(unit))
        }
        return "\"\(body.joined())\""
    }

    private static func normalizeHex(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard lower.hasPrefix("#") else { return "" }
        let body = String(lower.dropFirst())
        if body.count == 3 {
            return "#" + body.map { "\($0)\($0)" }.joined()
        }
        return body.count == 6 ? "#\(body)" : ""
    }

    private static func isHex6(_ hex: String) -> Bool {
        hex.count == 7 && hex.hasPrefix("#") && hex.dropFirst().allSatisfy { $0.isHexDigit }
    }

    private static func nearestToken(to hex: String, in entries: [(name: String, cssVar: String, hex: String)]) -> (name: String, cssVar: String, hex: String)? {
        let target = OklchColor(hex: hex)
        return entries.min {
            ColorScience.deltaE(a: target, b: OklchColor(hex: $0.hex)) < ColorScience.deltaE(a: target, b: OklchColor(hex: $1.hex))
        }
    }

    private static func extractRadiusPx(from ds: DesignSystemModel) -> [Double] {
        var out: [Double] = []
        for tok in ds.tokens where tok.dtcgType == "radius" || tok.name.lowercased().contains("radius") {
            let raw = ds.resolvedTokenValue(named: tok.name, lightMode: false, fallback: tok.value)
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if raw == "0" || raw == "0px" || raw == "none" { out.append(0) }
            else if raw.hasSuffix("px"), let n = Double(raw.dropLast(2).trimmingCharacters(in: .whitespaces)) { out.append(n) }
            else if raw.hasSuffix("rem"), let n = Double(raw.dropLast(3).trimmingCharacters(in: .whitespaces)) { out.append(n * 16.0) }
        }
        return out
    }
}
