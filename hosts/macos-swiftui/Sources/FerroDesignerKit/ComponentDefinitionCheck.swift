import Foundation

/// One thing that stops a component definition from being saved.
public struct ComponentDefinitionProblem: Equatable, Sendable {
    public enum Part: String, Sendable { case markup, properties, styles }

    public let part: Part
    /// A full sentence that names the fault and, where it helps, the fix.
    public let message: String
}

/// Checks that a definition can be put in a running page and follows the design system:
/// the markup is inert and has one root, the styles stay inside the component, and every
/// colour comes from the system.
public struct ComponentDefinitionCheck: Sendable {
    public static let markupLimit = 20_000
    public static let stylesLimit = 40_000
    public static let propertyLimit = 24

    public let rootClass: String
    /// The custom properties the design system defines, such as `--color-accent`.
    public let customProperties: Set<String>

    public init(rootClass: String, customProperties: Set<String>) {
        self.rootClass = rootClass
        self.customProperties = customProperties
    }

    public init(rootClass: String, designSystem: DesignSystemModel) {
        let values = designSystem.cssTokenValues(lightMode: false) + designSystem.cssTokenValues(lightMode: true)
        self.init(rootClass: rootClass, customProperties: Set(values.map(\.name)))
    }

    public func problems(in definition: ComponentDefinition) -> [ComponentDefinitionProblem] {
        let markup = Self.withoutComments(definition.markup).trimmingCharacters(in: .whitespacesAndNewlines)
        var found = markupProblems(markup, properties: definition.properties).map { ComponentDefinitionProblem(part: .markup, message: $0) }
        if !markup.isEmpty {
            found += propertyProblems(definition.properties, markup: markup).map { ComponentDefinitionProblem(part: .properties, message: $0) }
        }
        found += styleProblems(definition.styles).map { ComponentDefinitionProblem(part: .styles, message: $0) }
        return found
    }

    /// Whether one declaration, such as `color: var(--color-accent)`, may stand in the component's styles.
    func allows(declaration: String) -> Bool {
        styleProblems(".\(rootClass) { \(declaration) }").isEmpty
    }

    // MARK: Markup

    private static let inertOnly: Set<String> = [
        "script", "style", "link", "iframe", "frame", "frameset", "object", "embed", "applet", "base", "meta", "noscript", "template"
    ]
    private static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"
    ]

    private static func withoutComments(_ markup: String) -> String {
        markup.replacing(/<!--[\s\S]*?-->/, with: "")
    }

    private func markupProblems(_ markup: String, properties: [ComponentProperty]) -> [String] {
        guard !markup.isEmpty else { return ["The markup is empty."] }
        guard markup.count <= Self.markupLimit else { return ["The markup is longer than \(Self.markupLimit) characters."] }
        var found = Messages()
        let tags = markup.matches(of: /<(\/?)([A-Za-z][A-Za-z0-9:\-]*)((?:[^>"']|"[^"]*"|'[^']*')*)>/)

        for tag in tags where tag.output.1.isEmpty {
            let name = tag.output.2.lowercased()
            let attributes = String(tag.output.3)
            if Self.inertOnly.contains(name) { found.add("The markup has a <\(name)> element. A component is HTML and CSS only.") }
            let names = attributes.replacing(/"[^"]*"|'[^']*'/, with: "\"\"")
            for handler in names.matches(of: /(?:^|[\s"'\/])(on[A-Za-z]+)\s*=/) {
                found.add("The markup sets \(handler.output.1.lowercased()). A component cannot run code.")
            }
            if attributes.contains(/javascript\s*:/.ignoresCase()) {
                found.add("The markup has a javascript: link. A component cannot run code.")
            }
            if names.contains(/(?:^|[\s"'\/])style\s*=/.ignoresCase()) {
                found.add("The markup sets a style attribute. Put styles in the component's styles.")
            }
        }

        if !markup.hasPrefix("<") { found.add("The markup must start with its root element, not with text.") }
        var open: [String] = []
        var roots = 0
        var sawFirst = false
        for tag in tags {
            let name = tag.output.2.lowercased()
            let attributes = String(tag.output.3)
            if !tag.output.1.isEmpty {
                guard let last = open.last else {
                    found.add("The markup closes </\(name)> without opening it.")
                    return found.all
                }
                guard last == name else {
                    found.add("The markup closes </\(name)> while <\(last)> is still open.")
                    return found.all
                }
                open.removeLast()
                continue
            }
            if !sawFirst {
                sawFirst = true
                if !Self.classes(in: attributes).contains(rootClass) { found.add("The first element must have the class \(rootClass).") }
            }
            if open.isEmpty { roots += 1 }
            let closesItself = attributes.trimmingCharacters(in: .whitespaces).hasSuffix("/")
            if !closesItself, !Self.voidElements.contains(name) { open.append(name) }
        }
        if let last = open.last {
            found.add("The markup does not close <\(last)>.")
            return found.all
        }
        if roots > 1 { found.add("The markup must have one root element. It has \(roots).") }

        let declared = Set(properties.map(\.name))
        for use in markup.matches(of: ComponentRendering.placeholder) where !declared.contains(String(use.output.1)) {
            found.add("The markup uses {{\(use.output.1)}}, which is not in the properties.")
        }
        return found.all
    }

    private static func classes(in attributes: String) -> [String] {
        guard let match = attributes.firstMatch(of: /(?:^|\s)class\s*=\s*(?:"([^"]*)"|'([^']*)')/.ignoresCase()) else { return [] }
        return String(match.output.1 ?? match.output.2 ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
    }

    // MARK: Properties

    private func propertyProblems(_ properties: [ComponentProperty], markup: String) -> [String] {
        guard properties.count <= Self.propertyLimit else { return ["A component has at most \(Self.propertyLimit) properties."] }
        var found = Messages()
        let used = Set(markup.matches(of: ComponentRendering.placeholder).map { String($0.output.1) })
        var seen = Set<String>()
        for property in properties {
            guard property.name.wholeMatch(of: /[a-z][A-Za-z0-9]*/) != nil else {
                found.add("The property name '\(property.name)' must start with a lower-case letter and have only letters and digits.")
                continue
            }
            guard seen.insert(property.name).inserted else {
                found.add("The property \(property.name) is listed twice.")
                continue
            }
            if !used.contains(property.name) { found.add("The property \(property.name) is not used in the markup.") }
        }
        return found.all
    }

    // MARK: Styles

    private indirect enum StyleNode {
        case statement(String)
        case block(prelude: String, children: [StyleNode])
    }

    private enum StyleScope { case top, inside }

    private func styleProblems(_ raw: String) -> [String] {
        guard raw.count <= Self.stylesLimit else { return ["The styles are longer than \(Self.stylesLimit) characters."] }
        let styles = raw.replacing(/\/\*[\s\S]*?\*\//, with: " ")
        if styles.contains("<") { return ["The styles contain <, which CSS does not need."] }
        if let unbalanced = Self.braceProblem(in: styles) { return [unbalanced] }
        var found = Messages()
        if styles.lowercased().contains("url(") { found.add("The styles load a file with url(). A component cannot load files.") }
        var index = 0
        check(Self.nodes(Array(styles), from: &index), scope: .top, into: &found)
        return found.all
    }

    private static func braceProblem(in styles: String) -> String? {
        var depth = 0
        var quote: Character?
        var escaped = false
        for character in styles {
            if escaped { escaped = false; continue }
            if character == "\\" { escaped = true; continue }
            if let current = quote {
                if character == current { quote = nil }
                continue
            }
            switch character {
            case "\"", "'": quote = character
            case "{": depth += 1
            case "}":
                depth -= 1
                if depth < 0 { return "The styles close a } that was never opened." }
            default: break
            }
        }
        return depth > 0 ? "The styles open a { that is never closed." : nil
    }

    /// Splits CSS into statements and blocks. Quotes and brackets keep their `;`, `{` and `}`.
    private static func nodes(_ characters: [Character], from index: inout Int) -> [StyleNode] {
        var nodes: [StyleNode] = []
        var text = ""
        var quote: Character?
        var brackets = 0
        func closeStatement() {
            let statement = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !statement.isEmpty { nodes.append(.statement(statement)) }
            text = ""
        }
        while index < characters.count {
            let character = characters[index]
            index += 1
            if let current = quote {
                text.append(character)
                if character == "\\", index < characters.count {
                    text.append(characters[index])
                    index += 1
                } else if character == current {
                    quote = nil
                }
                continue
            }
            switch character {
            case "\"", "'":
                quote = character
                text.append(character)
            case "(", "[":
                brackets += 1
                text.append(character)
            case ")", "]":
                brackets = max(0, brackets - 1)
                text.append(character)
            case ";" where brackets == 0:
                closeStatement()
            case "{" where brackets == 0:
                let prelude = text.trimmingCharacters(in: .whitespacesAndNewlines)
                text = ""
                nodes.append(.block(prelude: prelude, children: Self.nodes(characters, from: &index)))
            case "}" where brackets == 0:
                closeStatement()
                return nodes
            default:
                text.append(character)
            }
        }
        closeStatement()
        return nodes
    }

    private func check(_ nodes: [StyleNode], scope: StyleScope, into found: inout Messages) {
        for node in nodes {
            switch node {
            case .statement(let text):
                if text.hasPrefix("@") {
                    found.add("The styles use \(Self.atKeyword(text)), which a component cannot use.")
                } else if scope == .top {
                    found.add("The styles have '\(text.prefix(40))' outside a rule.")
                } else {
                    checkDeclaration(text, into: &found)
                }
            case .block(let prelude, let children):
                guard prelude.hasPrefix("@") else {
                    if scope == .top {
                        for selector in Self.selectors(in: prelude) where !startsAtRoot(selector) {
                            found.add("The selector \(selector) must start with .\(rootClass).")
                        }
                    }
                    check(children, scope: .inside, into: &found)
                    continue
                }
                let keyword = Self.atKeyword(prelude)
                switch keyword {
                case "@media", "@supports", "@container", "@layer":
                    check(children, scope: scope, into: &found)
                case "@keyframes", "@-webkit-keyframes":
                    let name = prelude.dropFirst(keyword.count).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !name.hasPrefix(rootClass + "-") {
                        found.add("The animation \(name) must have a name that starts with \(rootClass)-.")
                    }
                    for child in children {
                        if case .block(_, let frame) = child { check(frame, scope: .inside, into: &found) }
                    }
                default:
                    found.add("The styles use \(keyword), which a component cannot use.")
                }
            }
        }
    }

    private static func atKeyword(_ text: String) -> String {
        String(text.prefix { $0 == "@" || $0 == "-" || $0.isLetter }).lowercased()
    }

    private static func selectors(in prelude: String) -> [String] {
        var selectors: [String] = []
        var text = ""
        var depth = 0
        var quote: Character?
        for character in prelude {
            if let current = quote {
                text.append(character)
                if character == current { quote = nil }
                continue
            }
            switch character {
            case "\"", "'":
                quote = character
                text.append(character)
            case "(", "[":
                depth += 1
                text.append(character)
            case ")", "]":
                depth = max(0, depth - 1)
                text.append(character)
            case "," where depth == 0:
                selectors.append(text)
                text = ""
            default:
                text.append(character)
            }
        }
        selectors.append(text)
        return selectors.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { !$0.isEmpty }
    }

    /// The root class itself, a state or part of it (`:hover`, `[open]`, `.is-wide`), something
    /// inside it, or one of its own classes written as `root__part` or `root--variant`.
    private func startsAtRoot(_ selector: String) -> Bool {
        let root = "." + rootClass
        guard selector.hasPrefix(root) else { return false }
        let rest = selector.dropFirst(root.count)
        guard let next = rest.first else { return true }
        if next.isLetter || next.isNumber { return false }
        if next == "-" { return rest.hasPrefix("--") }
        if next == "_" { return rest.hasPrefix("__") }
        return true
    }

    private func checkDeclaration(_ text: String, into found: inout Messages) {
        guard let colon = text.firstIndex(of: ":") else { return }
        let written = text[..<colon].trimmingCharacters(in: .whitespacesAndNewlines)
        let property = written.hasPrefix("--") ? written : written.lowercased()
        let value = text[text.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
        let ownPrefix = "--\(rootClass)-"
        if property.hasPrefix("--"), !property.hasPrefix(ownPrefix) {
            found.add("The styles set \(property). A component's own custom properties start with \(ownPrefix).")
        }
        if Self.hasColourLiteral(property: property, value: value) {
            let example = customProperties.contains("--color-accent") ? ", for example var(--color-accent)" : ""
            found.add("The styles set \(property) to \(value). Take colours from the design system\(example).")
        }
        for use in value.matches(of: /var\(\s*(--[A-Za-z0-9_\-]+)/) {
            let name = String(use.output.1)
            if !customProperties.contains(name), !name.hasPrefix(ownPrefix) {
                found.add("The styles use var(\(name)), which the design system does not define. Use a token it has, or add this one with ds_update_token.")
            }
        }
    }

    private static var namedColours: Regex<Substring> { /(?:^|[^A-Za-z0-9_\-])(?:black|white|red|green|blue|yellow|orange|purple|gray|grey|silver|navy|teal|maroon|olive|lime|aqua|fuchsia|pink|brown)(?![A-Za-z0-9_\-(])/ }

    /// A colour written out, not taken from a token: a hex value, a colour function, or a named
    /// colour in a property that takes one.
    private static func hasColourLiteral(property: String, value: String) -> Bool {
        let bare = value.replacing(/--[A-Za-z0-9_\-]+/, with: "")
        if bare.contains(/#[0-9a-fA-F]{3,8}(?![0-9A-Za-z_\-])/) { return true }
        if bare.contains(/(?:^|[^A-Za-z\-])(?:rgba?|hsla?|hwb|lab|lch|oklab|oklch|color)\(/.ignoresCase()) { return true }
        let takesAColour = property.hasPrefix("--") || property == "background" || property.hasPrefix("border")
            || property.hasPrefix("outline") || property.contains("color") || property.contains("shadow")
            || ["fill", "stroke", "text-decoration", "column-rule"].contains(property)
        return takesAColour && bare.contains(namedColours.ignoresCase())
    }
}

/// Messages in the order they were found, each once.
private struct Messages {
    private(set) var all: [String] = []

    mutating func add(_ message: String) {
        if !all.contains(message) { all.append(message) }
    }
}
