import Foundation

/// A component definition made from an element of a page, and what changed on the way.
public struct ElementComponentDraft: Equatable, Sendable {
    public let definition: ComponentDefinition
    /// The interaction states its styles have. The first is "default".
    public let states: [String]
    /// What the draft leaves out or approximates, each as a sentence.
    public let notes: [String]
}

public enum ElementComponentProblem: LocalizedError, Equatable {
    /// `part` is "markup" or "styles".
    case tooLarge(part: String, count: Int, limit: Int)
    case refused([String])

    public var errorDescription: String? {
        switch self {
        case .tooLarge(let part, let count, let limit):
            let verb = part.hasSuffix("s") ? "are" : "is"
            return "This element is too large for one component: its \(part) \(verb) \(count) characters and the limit is \(limit). "
                + "Pick a smaller part of it."
        case .refused(let reasons):
            return "This element cannot be a component. " + reasons.joined(separator: " ")
        }
    }
}

/// Writes a component definition from a captured element: markup with the component's own
/// classes, text as properties, and the site's rules with every colour taken from a token.
public struct ElementComponentBuilder: Sendable {
    /// A colour the design system has, by the custom property that holds it.
    public struct Colour: Equatable, Sendable {
        public let property: String
        /// `#rrggbb` in lower case.
        public let hex: String

        public init(property: String, hex: String) {
            self.property = property
            self.hex = hex.lowercased()
        }
    }

    /// The most texts that become properties. The rest stay as the site wrote them.
    public static let propertyLimit = 12

    public let name: String
    /// The colours to choose from. For two with the same value, the earlier one is used.
    public let colours: [Colour]
    public let customProperties: Set<String>

    public init(name: String, colours: [Colour], customProperties: Set<String>) {
        self.name = name
        self.colours = colours
        self.customProperties = customProperties
    }

    /// Takes the colours of one mode of a design system. A token that points to another one,
    /// such as an accent that points to a blue, comes first: it says what the colour is for.
    public init(name: String, designSystem: DesignSystemModel, lightMode: Bool) {
        let values = designSystem.cssTokenValues(lightMode: lightMode)
        let ordered = values.filter { $0.reference != nil } + values.filter { $0.reference == nil && $0.isToken }
            + values.filter { $0.reference == nil && !$0.isToken }
        let colours = ordered.compactMap { value in Self.hex(value.value).map { Colour(property: value.name, hex: $0) } }
        let check = ComponentDefinitionCheck(rootClass: "", designSystem: designSystem)
        self.init(name: name, colours: colours, customProperties: check.customProperties)
    }

    var rootClass: String { "fd-" + ComponentNaming.kebabCase(name) }

    public func draft(from capture: ElementCapture) throws -> ElementComponentDraft {
        let check = ComponentDefinitionCheck(rootClass: rootClass, customProperties: customProperties)
        var tokens = TokenChoice(colours: colours)
        var leftOut: [String] = []
        var written: [(rule: ElementCapture.Rule, lines: [String])] = []
        for rule in capture.rules {
            var lines: [String] = []
            for declaration in rule.declarations {
                guard let value = tokens.rewrite(declaration.value) else { continue }
                let line = "\(declaration.name): \(value)\(declaration.important ? " !important" : "")"
                if check.allows(declaration: line) {
                    lines.append(line)
                } else {
                    leftOut.append(declaration.name)
                }
            }
            if !lines.isEmpty { written.append((rule, lines)) }
        }

        // A rule for every element, such as a reset, is written for the whole component at once
        // and gives no element a class.
        func coversAll(_ rule: ElementCapture.Rule) -> Bool { capture.count > 1 && Set(rule.elements).count == capture.count }
        var markup = MarkupWriter(
            rootClass: rootClass, styled: Set(written.filter { !coversAll($0.rule) }.flatMap(\.rule.elements)))
        let html = markup.write(capture.root)
        var styles = ""
        for (rule, lines) in written {
            let selectors = coversAll(rule)
                ? [".\(rootClass)\(rule.state)", ".\(rootClass) *\(rule.state)"]
                : rule.elements.compactMap { markup.classes[$0] }.map { ".\($0)\(rule.state)" }
            guard !selectors.isEmpty else { continue }
            styles += rule.context.map { "\($0) {\n" }.joined()
            styles += "\(selectors.joined(separator: ", ")) {\n" + lines.map { "  \($0);\n" }.joined() + "}\n"
            styles += String(repeating: "}\n", count: rule.context.count)
        }

        if html.count > ComponentDefinitionCheck.markupLimit {
            throw ElementComponentProblem.tooLarge(part: "markup", count: html.count, limit: ComponentDefinitionCheck.markupLimit)
        }
        if styles.count > ComponentDefinitionCheck.stylesLimit {
            throw ElementComponentProblem.tooLarge(part: "styles", count: styles.count, limit: ComponentDefinitionCheck.stylesLimit)
        }
        let definition = ComponentDefinition(markup: html, styles: styles, properties: markup.properties)
        let problems = check.problems(in: definition)
        guard problems.isEmpty else { throw ElementComponentProblem.refused(problems.map(\.message)) }

        return ElementComponentDraft(
            definition: definition,
            states: Self.states(in: written.map(\.rule.state)),
            notes: Self.notes(skipped: capture.skipped, tokens: tokens, leftOut: leftOut))
    }

    // MARK: - Notes

    private static func states(in suffixes: [String]) -> [String] {
        let known = [(":hover", "hover"), (":focus", "focus"), (":active", "active"), (":disabled", "disabled"), (":checked", "checked")]
        return ["default"] + known.filter { marker, _ in suffixes.contains { $0.contains(marker) } }.map(\.1)
    }

    private static func notes(skipped: ElementCapture.Skipped, tokens: TokenChoice, leftOut: [String]) -> [String] {
        var notes: [String] = []
        let from = skipped.sheetHosts.isEmpty ? "" : " (\(list(skipped.sheetHosts, limit: 3)))"
        if skipped.sheets == 1 {
            notes.append("1 stylesheet of another site could not be read\(from). Its rules are missing.")
        } else if skipped.sheets > 1 {
            notes.append("\(skipped.sheets) stylesheets of another site could not be read\(from). Their rules are missing.")
        }
        if skipped.ancestorStates == 1 {
            notes.append("1 rule that depends on the state of an element around it is left out.")
        } else if skipped.ancestorStates > 1 {
            notes.append("\(skipped.ancestorStates) rules that depend on the state of an element around them are left out.")
        }
        if !tokens.nearest.isEmpty {
            let pairs = tokens.nearest.map { "\($0.hex) became \($0.property)" }
            let one = pairs.count == 1
            notes.append(
                "\(pairs.count) colour\(one ? " has" : "s have") no token of \(one ? "its" : "their") own. "
                    + "The nearest token\(one ? " stands" : "s stand") in: \(list(pairs, limit: 3)).")
        }
        if tokens.unmatched.count == 1 {
            notes.append("1 colour is left out. The design system has no colour tokens.")
        } else if tokens.unmatched.count > 1 {
            notes.append("\(tokens.unmatched.count) colours are left out. The design system has no colour tokens.")
        }
        if !leftOut.isEmpty {
            var names: [String] = []
            for name in leftOut where !names.contains(name) { names.append(name) }
            let one = leftOut.count == 1
            notes.append(
                "\(leftOut.count) declaration\(one ? " is" : "s are") left out, because a component cannot have \(one ? "it" : "them"): "
                    + "\(list(names, limit: 4)).")
        }
        return notes
    }

    /// "a", "a and b", "a, b and c", or "a, b, c and 2 more".
    private static func list(_ items: [String], limit: Int) -> String {
        var shown = Array(items.prefix(limit))
        if items.count > limit { shown.append("\(items.count - limit) more") }
        guard let last = shown.popLast() else { return "" }
        return shown.isEmpty ? last : "\(shown.joined(separator: ", ")) and \(last)"
    }

    /// `#rgb` or `#rrggbb` as `#rrggbb` in lower case. Nil for anything else.
    static func hex(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard text.hasPrefix("#") else { return nil }
        let digits = text.dropFirst()
        guard digits.allSatisfy(\.isHexDigit) else { return nil }
        switch digits.count {
        case 3: return "#" + digits.map { "\($0)\($0)" }.joined()
        case 6: return text
        default: return nil
        }
    }
}

// MARK: - Colours to tokens

/// Replaces each `rgba(r, g, b, a)` of a value by the token that holds the colour.
private struct TokenChoice {
    let colours: [ElementComponentBuilder.Colour]
    /// Colours without a token of their own, with the token that stands in, in the order found.
    private(set) var nearest: [(hex: String, property: String)] = []
    /// Colours that were left out because the system has no colours, each once.
    private(set) var unmatched: [String] = []
    private var chosen: [String: String] = [:]

    init(colours: [ElementComponentBuilder.Colour]) {
        self.colours = colours
    }

    private static var colour: Regex<(Substring, Substring, Substring, Substring, Substring)> {
        /rgba\((\d{1,3}), (\d{1,3}), (\d{1,3}), ([0-9.]+)\)/
    }

    /// The value with tokens for colours. Nil when it has a colour and the system has none.
    mutating func rewrite(_ value: String) -> String? {
        var out = ""
        var rest = value[...]
        while let match = rest.firstMatch(of: Self.colour) {
            out += rest[..<match.range.lowerBound]
            rest = rest[match.range.upperBound...]
            let alpha = Double(match.output.4) ?? 1
            if alpha <= 0 {
                out += "transparent"
                continue
            }
            let hex = String(format: "#%02x%02x%02x", min(255, Int(match.output.1) ?? 0), min(255, Int(match.output.2) ?? 0), min(255, Int(match.output.3) ?? 0))
            guard let property = token(for: hex) else { return nil }
            if alpha >= 0.995 {
                out += "var(\(property))"
            } else {
                let percent = (alpha * 1000).rounded() / 10
                let text = percent == percent.rounded() ? String(Int(percent)) : String(percent)
                out += "color-mix(in srgb, var(\(property)) \(text)%, transparent)"
            }
        }
        return out + rest
    }

    private mutating func token(for hex: String) -> String? {
        if let known = chosen[hex] { return known }
        guard !colours.isEmpty else {
            if !unmatched.contains(hex) { unmatched.append(hex) }
            return nil
        }
        let property: String
        if let exact = colours.first(where: { $0.hex == hex }) {
            property = exact.property
        } else {
            let target = OklchColor(hex: hex)
            var best = colours[0]
            var bestDistance = Double.infinity
            for candidate in colours {
                let distance = ColorScience.deltaE(a: target, b: OklchColor(hex: candidate.hex))
                if distance < bestDistance {
                    best = candidate
                    bestDistance = distance
                }
            }
            property = best.property
            nearest.append((hex, property))
        }
        chosen[hex] = property
        return property
    }
}

// MARK: - Markup

/// Writes the captured tree as HTML with the component's classes, and turns short texts into properties.
private struct MarkupWriter {
    private static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"
    ]
    private static let verbatim: Set<String> = ["pre", "textarea", "code", "option"]

    let rootClass: String
    /// The elements that have a rule. Only they need a class.
    let styled: Set<Int>
    /// The class of each element that has one.
    private(set) var classes: [Int: String] = [:]
    private(set) var properties: [ComponentProperty] = []
    private var partCounts: [String: Int] = [:]
    private var propertyCounts: [String: Int] = [:]

    init(rootClass: String, styled: Set<Int>) {
        self.rootClass = rootClass
        self.styled = styled
    }

    /// The words a part's name may share with the whole: the site's name for the root, and the component's.
    private var wholeNames: [[Substring]] = []

    mutating func write(_ root: ElementCapture.Element) -> String {
        classes[root.index] = rootClass
        wholeNames = [Self.siteName(root.name), String(rootClass.dropFirst("fd-".count))].compactMap { $0?.split(separator: "-") }
        return write(root, isRoot: true, inDrawing: false)
    }

    /// What the site's styles call a part, without the words it shares with the whole:
    /// `hero-lead` inside `hero-copy` is `lead`. Nil when nothing of its own is left.
    private func ownName(_ element: ElementCapture.Element) -> String? {
        guard let words = Self.siteName(element.name)?.split(separator: "-") else { return nil }
        let shared = wholeNames.map { whole in zip(words, whole).prefix { $0 == $1 }.count }.max() ?? 0
        let own = words.dropFirst(shared)
        return own.isEmpty ? nil : own.joined(separator: "-")
    }

    private mutating func write(_ element: ElementCapture.Element, isRoot: Bool, inDrawing: Bool) -> String {
        let lower = element.tag.lowercased()
        let drawing = inDrawing || lower == "svg"
        let tag = element.tag.wholeMatch(of: /[A-Za-z][A-Za-z0-9:\-]*/) != nil ? element.tag : "div"
        let part = Self.siteName(element.part)
        let named = isRoot ? nil : ownName(element)
        if !isRoot, styled.contains(element.index) {
            let base = part ?? named ?? Self.partName(lower)
            classes[element.index] = "\(rootClass)__\(Self.numbered(base, in: &partCounts, separator: "-"))"
        }

        var html = "<\(tag)"
        if let name = classes[element.index] { html += " class=\"\(name)\"" }
        for attribute in element.attributes {
            html += " \(attribute.name)=\"\(Self.escaped(attribute.value, inAttribute: true))\""
        }
        html += ">"
        guard !Self.voidElements.contains(lower) else { return html }

        if let text = propertyText(of: element, inDrawing: drawing) {
            // A part the site named as `block__part` keeps that name. Else the kind of element
            // names it, and for plain text the name the site's styles give it.
            let base = part.map(Self.camelCase) ?? Self.propertyName(lower) ?? named.map(Self.camelCase) ?? "text"
            let name = Self.numbered(base, in: &propertyCounts, separator: "")
            properties.append(ComponentProperty(name: name, example: text.trimmingCharacters(in: .whitespacesAndNewlines)))
            html += (text.first?.isWhitespace == true ? " " : "") + "{{\(name)}}" + (text.last?.isWhitespace == true ? " " : "")
        } else {
            for child in element.children {
                switch child {
                case .text(let text): html += Self.escaped(text, inAttribute: false)
                case .element(let inner): html += write(inner, isRoot: false, inDrawing: drawing)
                }
            }
        }
        return html + "</\(tag)>"
    }

    /// The element's text, when text is all it holds and a property can stand for it.
    private func propertyText(of element: ElementCapture.Element, inDrawing: Bool) -> String? {
        guard !inDrawing, properties.count < ElementComponentBuilder.propertyLimit,
              !Self.verbatim.contains(element.tag.lowercased()),
              element.children.count == 1, case .text(let text) = element.children[0],
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    /// `name`, then `name-2` or `name2`, and so on.
    private static func numbered(_ base: String, in counts: inout [String: Int], separator: String) -> String {
        let count = (counts[base] ?? 0) + 1
        counts[base] = count
        return count == 1 ? base : "\(base)\(separator)\(count)"
    }

    /// The site's own name for a part, when it can be a class name: lower case, with hyphens
    /// for underscores. Nil for a name with other characters, such as `w-1/2`.
    private static func siteName(_ raw: String?) -> String? {
        guard let raw, raw.count <= 32 else { return nil }
        let part = raw.lowercased().split(separator: "_", omittingEmptySubsequences: true).joined(separator: "-")
        guard part.wholeMatch(of: /[a-z][a-z0-9]*(?:-[a-z0-9]+)*/) != nil else { return nil }
        return part
    }

    private static func partName(_ tag: String) -> String {
        switch tag {
        case "h1", "h2", "h3", "h4", "h5", "h6": return "title"
        case "p": return "text"
        case "a": return "link"
        case "img", "picture": return "image"
        case "ul", "ol": return "list"
        case "li": return "item"
        case "svg": return "icon"
        default:
            let name = tag.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
            return name.first?.isLetter == true ? name : "part"
        }
    }

    /// A property name for an element whose kind says what its text is. Nil for plain text.
    private static func propertyName(_ tag: String) -> String? {
        switch tag {
        case "h1", "h2", "h3", "h4", "h5", "h6": return "title"
        case "a": return "link"
        case "button": return "button"
        case "label": return "label"
        case "li": return "item"
        case "figcaption", "caption": return "caption"
        case "blockquote", "q": return "quote"
        case "time": return "date"
        default: return nil
        }
    }

    /// `card-title` becomes `cardTitle`.
    private static func camelCase(_ part: String) -> String {
        let words = part.split(separator: "-")
        return (words.first.map(String.init) ?? "text") + words.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
    }

    /// Text as HTML. A brace is written as a code, so text of the site is never read as a property.
    private static func escaped(_ text: String, inAttribute: Bool) -> String {
        var out = text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "{", with: "&#123;")
        if inAttribute { out = out.replacingOccurrences(of: "\"", with: "&quot;") }
        return out
    }
}

// MARK: - A name and a tier to start from

public enum ElementComponentNaming {
    /// A component name from what the site calls the element: its id, else its first class
    /// that reads as a name, else its tag. `selector` is `#id` or `tag.class.class`. A name
    /// the system has gets a number.
    public static func suggestedName(selector: String, tag: String, taken: [String]) -> String {
        var source = tag
        if selector.hasPrefix("#") {
            source = String(selector.dropFirst())
        } else if let named = selector.split(separator: ".").dropFirst().first(where: {
            $0.wholeMatch(of: /[A-Za-z]+(?:[_\-]+[A-Za-z]+)*/) != nil
        }) {
            source = String(named)
        }
        let words = source.split(whereSeparator: { !($0.isLetter || $0.isNumber) })
        var base = words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
        if base.first?.isLetter != true { base = "Part" }
        let used = Set(taken.map { $0.lowercased() })
        guard used.contains(base.lowercased()) else { return base }
        let number = (2...).first { !used.contains("\(base)\($0)".lowercased()) } ?? 2
        return "\(base)\(number)"
    }

    /// A first guess from the kind of element. The person or the Assistant can choose another.
    public static func suggestedTier(tag: String) -> ComponentTier {
        switch tag.lowercased() {
        case "button", "a", "input", "select", "textarea", "img", "svg", "label", "span", "strong", "em", "small", "p",
             "h1", "h2", "h3", "h4", "h5", "h6":
            return .atom
        case "section", "header", "footer", "nav", "aside", "article", "form", "table":
            return .organism
        case "main":
            return .template
        default:
            return .molecule
        }
    }

    /// Why a name cannot be a component's name. Nil when it can.
    static func problem(withName name: String) -> String? {
        let rule = "A component name starts with a letter and has only letters, digits, spaces and hyphens, such as PricingCard."
        guard let first = name.first, first.isLetter, name.count <= 60,
              name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" }) else { return rule }
        return nil
    }
}

// MARK: - In the app

/// What making a component from an element did.
public struct ElementComponentResult: Equatable, Sendable {
    public let component: ComponentSpec
    /// How many elements of the page it was made from.
    public let elementCount: Int
    /// What the component leaves out or approximates, each as a sentence.
    public let notes: [String]
    /// The placement that shows it in the element's place. Nil when the element stays.
    public let placement: ComponentPlacementResult?
}

public extension StudioStore {
    /// Makes a component of the project's design system from an element of the running page
    /// and saves it. With `replacingElement`, After then shows the component in the element's
    /// place. The repository does not change.
    ///
    /// Refuses a name the system has, an anchor that finds no element of the site, and an
    /// element too large for one component. `whenNothingMatches` replaces the message for a
    /// caller whose anchor did not come from a tool.
    @discardableResult
    func makeComponent(
        fromElement anchor: String, named rawName: String, tier: ComponentTier? = nil, replacingElement: Bool = true,
        whenNothingMatches: String? = nil
    ) async throws -> ElementComponentResult {
        guard var system = projectDesignSystem else { throw DesignPreviewProblem.noDesignSystem }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let problem = ElementComponentNaming.problem(withName: name) {
            throw StudioToolError.invalidArgument(name: "name", reason: problem)
        }
        let builderCheck = ComponentDefinitionCheck(rootClass: "fd-" + ComponentNaming.kebabCase(name), designSystem: system)
        if let existing = system.components.first(where: {
            $0.name.lowercased() == name.lowercased() || $0.rootClass == builderCheck.rootClass
        }) {
            throw StudioToolError.failed("\(existing.name) is already a component of \(system.name). Choose another name.")
        }

        let surface = try await loadedPreviewSurface()
        let raw = try await surface.evaluate(
            ElementCaptureBridge.captureScript(anchor: anchor, knownProperties: builderCheck.customProperties))
        let data = Data(raw.utf8)
        if let refusal = try? JSONDecoder().decode(ElementCaptureBridge.Refusal.self, from: data) {
            switch refusal.error {
            case ElementCaptureBridge.noMatch:
                throw StudioToolError.failed(
                    whenNothingMatches ?? "No element on the page matches \(anchor). Find a selector with app_dom_probe.")
            case ElementCaptureBridge.notASelector:
                throw StudioToolError.invalidArgument(name: "anchor", reason: "'\(anchor)' is not a CSS selector")
            default:
                throw StudioToolError.failed("\(name) was not made: \(refusal.error).")
            }
        }
        guard let capture = try? JSONDecoder().decode(ElementCapture.self, from: data) else {
            throw DesignPreviewProblem.unreadableAnswer
        }

        let lightMode = appDesigner.previewReport?.pageIsLight ?? designSystemPreviewLightMode
        let draft = try ElementComponentBuilder(name: name, designSystem: system, lightMode: lightMode).draft(from: capture)
        let chosenTier = tier ?? ElementComponentNaming.suggestedTier(tag: capture.root.tag)
        let page = capture.page.map { " of \($0)" } ?? ""
        let repository = appPreviewRepo.map { " in \($0.fullName)" } ?? ""
        let spec = ComponentSpec(
            name: name, tierLabel: chosenTier.rawValue, states: draft.states, collapsePx: 320, roleContract: name.lowercased(),
            group: "Site", summary: "Made from a <\(capture.root.tag)>\(page)\(repository).", definition: draft.definition)
        system.components.append(spec)
        _ = try persistence.saveDesignSystem(system)
        if let position = designSystems.firstIndex(where: { $0.id == system.id }) { designSystems[position] = system }
        scheduleMultiRepoRippleRecompute()
        log("design_system", "Made component '\(spec.name)' in \(system.name) from \(anchor)\(page)\(repository)")

        var placement: ComponentPlacementResult?
        if replacingElement {
            do {
                placement = try await placeComponent(named: spec.name, anchor: anchor, position: .replace, whenNothingMatches: whenNothingMatches)
            } catch {
                throw StudioToolError.failed("\(spec.name) is saved, but it could not take the element's place: \(error.localizedDescription)")
            }
            // The element is hidden now. A pick of it would name something the person cannot see.
            if anchor == pickedElementAnchor {
                inspectedElement = nil
                _ = try? await surface.evaluate(LiveInspectBridge.clearSelectionScript)
            }
        } else {
            await syncDesignPreview()
        }
        return ElementComponentResult(component: spec, elementCount: capture.count, notes: draft.notes, placement: placement)
    }

    /// Makes a component from the element the person picked with Inspect.
    @discardableResult
    func makeComponentFromPickedElement(
        named name: String, tier: ComponentTier, replacingElement: Bool
    ) async throws -> ElementComponentResult {
        guard inspectedElement != nil else { throw StudioToolError.failed(ComponentInspectorModel.pickFirstToMake) }
        guard let anchor = pickedElementAnchor else { throw StudioToolError.failed(ComponentInspectorModel.pickOnThePageToMake) }
        return try await makeComponent(
            fromElement: anchor, named: name, tier: tier, replacingElement: replacingElement,
            whenNothingMatches: ComponentInspectorModel.pickAgain)
    }
}
