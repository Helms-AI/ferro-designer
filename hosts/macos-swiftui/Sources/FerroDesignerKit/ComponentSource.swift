import Foundation

/// The code a repository's stack writes a component in.
public enum ComponentSourceDialect: String, CaseIterable, Codable, Sendable {
    case reactTypeScript = "react-tsx"
    case reactJavaScript = "react-jsx"
    case html

    /// The stack's name in a sentence or a list.
    public var label: String {
        switch self {
        case .reactTypeScript: return "React with TypeScript"
        case .reactJavaScript: return "React"
        case .html: return "HTML and CSS"
        }
    }

    /// The language of a code block that uses a component.
    var codeFence: String {
        switch self {
        case .reactTypeScript: return "tsx"
        case .reactJavaScript: return "jsx"
        case .html: return "html"
        }
    }
}

/// The design system's components as files of a repository. A component's markup, styles and
/// properties are the source; the files are written from them and never read back.
public enum ComponentSource {
    /// The file of the folder that holds every component's styles.
    public static let stylesheetName = "components.css"

    /// The words that start every file the app writes. A file without them is the site's own.
    static let originMark = "Written by Ferro Designer"

    /// Each file's path in the repository and its content, for every component that has markup.
    /// Empty when no component has. `folder` holds the styles and the list of all components.
    /// With a `layout`, each component's own file goes in the folder of its tier.
    public static func files(
        for system: DesignSystemModel, dialect: ComponentSourceDialect, folder: String, layout: AtomicLayout? = nil
    ) -> [String: String] {
        let components = system.components.filter { $0.definition != nil }
        guard !components.isEmpty else { return [:] }
        let origin = "\(originMark) from the \(commentText(system.name)) design system."
        let one = "\(origin) Change the component there, not here."
        let all = "\(origin) Change the components there, not here."
        func path(_ file: String, in folder: String) -> String { folder.isEmpty ? file : "\(folder)/\(file)" }

        var written = system
        written.components = components
        let stylesheet = path(stylesheetName, in: folder)
        var files = [
            stylesheet: "/* \(all) */\n" + ComponentRendering.stylesheet(for: written),
            // One page that shows every written component, by tier. It opens from the folder as it is.
            path(ComponentStorybook.fileName, in: folder): ComponentStorybook(designSystem: written).html
        ]

        let typed = dialect == .reactTypeScript
        var index = ["// \(all)"]
        for (spec, home) in zip(components, homes(for: components, folder: folder, layout: layout)) {
            guard let definition = spec.definition else { continue }
            let name = home.name
            if dialect == .html {
                files[path("\(ComponentNaming.kebabCase(name)).html", in: home.folder)] = htmlFile(of: spec, definition: definition, header: one)
                continue
            }
            files[path("\(name).\(typed ? "tsx" : "jsx")", in: home.folder)] = reactComponent(
                named: name, definition: definition, header: one, typed: typed, stylesheet: importPath(from: home.folder, to: stylesheet))
            let module = importPath(from: folder, to: path(name, in: home.folder))
            index.append("export { \(name) } from \"\(module)\";")
            if typed, !definition.properties.isEmpty { index.append("export type { \(name)Props } from \"\(module)\";") }
        }
        if dialect != .html { files[path(typed ? "index.ts" : "index.js", in: folder)] = index.joined(separator: "\n") + "\n" }
        return files
    }

    /// Where one component's own file goes.
    struct Home: Equatable {
        /// The name code has for the component.
        let name: String
        let folder: String
        /// Why it is not in the folder of its tier, when the site has tier folders. Nil when it is.
        let reason: String?
    }

    /// The folder of each component that has markup, in their order. Without a `layout` that is
    /// `folder` for all of them. With one it is the folder of the component's tier, unless the
    /// site has a file of its own with that name there: that file must stay.
    static func homes(for components: [ComponentSpec], folder: String, layout: AtomicLayout?) -> [Home] {
        zip(components, codeNames(for: components)).map { spec, name in
            guard let layout else { return Home(name: name, folder: folder, reason: nil) }
            let shared = folder.isEmpty ? "the repository's root" : folder
            guard let tier = spec.tier else {
                return Home(name: name, folder: folder, reason: "\(name) goes in \(shared), because its tier, \(spec.tierLabel), is not a tier of atomic design.")
            }
            if let own = layout.sitesOwn(name, in: tier) {
                return Home(name: name, folder: folder, reason: "\(name) goes in \(shared), because \(own.path) is the site's own file.")
            }
            return Home(name: name, folder: layout.folder(for: tier), reason: nil)
        }
    }

    /// The way from one folder of the repository to a file in another, as an import writes it.
    static func importPath(from folder: String, to file: String) -> String {
        let from = folder.split(separator: "/"), to = file.split(separator: "/")
        var shared = 0
        while shared < from.count, shared < to.count - 1, from[shared] == to[shared] { shared += 1 }
        let up = Array(repeating: "..", count: from.count - shared)
        return (up.isEmpty ? "./" : "") + (up + to[shared...].map(String.init)).joined(separator: "/")
    }

    /// A name for each component that code can use. No two components get the same one.
    static func codeNames(for components: [ComponentSpec]) -> [String] {
        var taken = Set<String>()
        return components.map { spec in
            let base = ComponentNaming.codeName(spec.name)
            var name = base
            var number = 2
            while !taken.insert(name).inserted {
                name = "\(base)\(number)"
                number += 1
            }
            return name
        }
    }

    /// How an application writes a component with these values, such as `<Card title="Team" />`.
    /// For HTML it is the component's own markup with the values filled in.
    static func usage(of spec: ComponentSpec, named name: String, values: [String: String], dialect: ComponentSourceDialect) -> String {
        if dialect == .html { return ComponentRendering.html(of: spec, values: values) ?? "" }
        let order = spec.definition?.properties.map(\.name) ?? []
        let attributes = order.compactMap { property in
            values[property].map { " \(property)=\"\(stringAttribute(ComponentRendering.withoutCodeLink($0)))\"" }
        }
        return "<\(name)\(attributes.joined()) />"
    }

    // MARK: - Files

    private static func htmlFile(of spec: ComponentSpec, definition: ComponentDefinition, header: String) -> String {
        let properties = definition.properties.map(\.name)
        let about = properties.isEmpty ? "It has no properties." : "Each {{name}} is a property: \(properties.joined(separator: ", "))."
        let markup = definition.markup.trimmingCharacters(in: .whitespacesAndNewlines)
        return "<!-- \(header)\n     \(commentText(spec.name)). \(about) -->\n\(markup)\n"
    }

    private static func reactComponent(
        named name: String, definition: ComponentDefinition, header: String, typed: Bool, stylesheet: String
    ) -> String {
        let properties = definition.properties
        var lines = ["// \(header)", "import \"\(stylesheet)\";", ""]
        var parameter = ""
        if !properties.isEmpty {
            if typed {
                lines.append("export interface \(name)Props {")
                lines += properties.map { "  \($0.name)?: string;" }
                lines += ["}", ""]
            }
            let fields = properties.map { property -> String in
                let local = localName(property.name)
                let example = jsString(ComponentRendering.withoutCodeLink(property.example))
                return local == property.name ? "\(local) = \(example)" : "\(property.name): \(local) = \(example)"
            }
            parameter = "{ \(fields.joined(separator: ", ")) }" + (typed ? ": \(name)Props" : "")
        }
        lines.append("export function \(name)(\(parameter)) {")
        lines.append("  return (")
        lines += jsx(of: definition.markup, properties: properties.map(\.name))
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.allSatisfy(\.isWhitespace) ? "" : "    \($0)" }
        lines += ["  );", "}"]
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - Markup as JSX

    private enum Part {
        case open(name: String, attributes: String, closesItself: Bool)
        case close(name: String)
        case text(String)
        /// A property, by the name the component's code has for it.
        case value(String)
    }

    /// The markup as JSX, with the line breaks and the indentation it was written with.
    /// `properties` are the names `{{name}}` may use.
    static func jsx(of markup: String, properties: [String]) -> String {
        // A comment takes its own line with it, or the space before it.
        let source = markup
            .replacing(/(?m)^[ \t]*<!--[\s\S]*?-->[ \t]*\n/, with: "")
            .replacing(/[ \t]*<!--[\s\S]*?-->/, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let declared = Set(properties)
        var parts: [Part] = []
        var position = source.startIndex
        func addText(_ text: Substring) {
            var start = text.startIndex
            for use in text.matches(of: ComponentRendering.placeholder) where declared.contains(String(use.output.1)) {
                if start < use.range.lowerBound { parts.append(.text(String(text[start..<use.range.lowerBound]))) }
                parts.append(.value(localName(String(use.output.1))))
                start = use.range.upperBound
            }
            if start < text.endIndex { parts.append(.text(String(text[start...]))) }
        }
        for tag in source.matches(of: /<(\/?)([A-Za-z][A-Za-z0-9:\-]*)((?:[^>"']|"[^"]*"|'[^']*')*)>/) {
            addText(source[position..<tag.range.lowerBound])
            position = tag.range.upperBound
            let name = elementName(String(tag.output.2))
            guard tag.output.1.isEmpty else {
                parts.append(.close(name: name))
                continue
            }
            var attributes = String(tag.output.3)
            let trimmed = attributes.trimmingCharacters(in: .whitespacesAndNewlines)
            let closesItself = trimmed.hasSuffix("/") || voidElements.contains(name)
            if trimmed.hasSuffix("/") { attributes = String(trimmed.dropLast()) }
            parts.append(.open(name: name, attributes: jsxAttributes(attributes, element: name, declared: declared), closesItself: closesItself))
        }
        addText(source[position...])

        var out = ""
        for (index, part) in parts.enumerated() {
            switch part {
            case .open(let name, let attributes, let closesItself): out += "<\(name)\(attributes)\(closesItself ? " />" : ">")"
            case .close(let name): out += "</\(name)>"
            case .value(let local): out += "{\(local)}"
            case .text(let raw):
                out += jsxText(raw, after: index > 0 ? parts[index - 1] : nil, before: index + 1 < parts.count ? parts[index + 1] : nil)
            }
        }
        return out
    }

    private static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"
    ]

    /// Elements that stand in a line of text, so a space beside them shows.
    private static let inlineElements: Set<String> = [
        "a", "abbr", "b", "bdi", "bdo", "button", "cite", "code", "data", "dfn", "em", "i", "img", "input", "kbd", "label", "mark",
        "q", "s", "samp", "select", "small", "span", "strong", "sub", "sup", "svg", "time", "u", "var"
    ]

    /// JSX reads a name that starts with a capital as a component, so an element's name never does.
    private static func elementName(_ written: String) -> String {
        if !written.contains(where: \.isLowercase) { return written.lowercased() }
        return written.prefix(1).lowercased() + written.dropFirst()
    }

    /// Text between tags. JSX drops the white space around a line break, and HTML shows it as
    /// one space. Where that space stands between two parts of a line of text, it is written out.
    private static func jsxText(_ raw: String, after: Part?, before: Part?) -> String {
        let space = "{\" \"}"
        let endsLine: Bool = {
            switch after {
            case .value: return true
            case .close(let name): return inlineElements.contains(name)
            case .open(let name, _, let closesItself): return closesItself && inlineElements.contains(name)
            default: return false
            }
        }()
        let startsLine: Bool = {
            switch before {
            case .value: return true
            case .open(let name, _, _): return inlineElements.contains(name)
            default: return false
            }
        }()
        let content = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lead = String(raw.prefix(while: \.isWhitespace))
        guard !content.isEmpty else {
            return (lead.contains(where: \.isNewline) && endsLine && startsLine ? space : "") + raw
        }
        let trail = String(raw.reversed().prefix(while: \.isWhitespace).reversed())
        var out = lead.contains(where: \.isNewline) && endsLine ? space : ""
        out += lead
        for character in content {
            switch character {
            case "{": out += "{\"{\"}"
            case "}": out += "{\"}\"}"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            default: out.append(character)
            }
        }
        if trail.contains(where: \.isNewline) && startsLine { out += space }
        return out + trail
    }

    // MARK: - Attributes

    private static let renamedAttributes: [String: String] = [
        "class": "className", "for": "htmlFor", "tabindex": "tabIndex", "readonly": "readOnly", "maxlength": "maxLength",
        "minlength": "minLength", "colspan": "colSpan", "rowspan": "rowSpan", "autocomplete": "autoComplete", "autofocus": "autoFocus",
        "autoplay": "autoPlay", "crossorigin": "crossOrigin", "srcset": "srcSet", "datetime": "dateTime", "enctype": "encType",
        "novalidate": "noValidate", "contenteditable": "contentEditable", "spellcheck": "spellCheck", "cellpadding": "cellPadding",
        "cellspacing": "cellSpacing", "usemap": "useMap", "frameborder": "frameBorder", "allowfullscreen": "allowFullScreen",
        "inputmode": "inputMode", "enterkeyhint": "enterKeyHint", "playsinline": "playsInline", "referrerpolicy": "referrerPolicy",
        "fetchpriority": "fetchPriority", "accesskey": "accessKey", "formaction": "formAction", "viewbox": "viewBox",
        "preserveaspectratio": "preserveAspectRatio"
    ]

    /// Attributes that are on or off. React takes them without a value.
    private static let switchAttributes: Set<String> = [
        "allowfullscreen", "autofocus", "autoplay", "checked", "controls", "default", "disabled", "hidden", "inert", "loop",
        "multiple", "muted", "novalidate", "open", "playsinline", "readonly", "required", "reversed", "selected"
    ]

    /// Attributes whose value TypeScript expects as a number.
    private static let numberAttributes: Set<String> = [
        "tabIndex", "colSpan", "rowSpan", "maxLength", "minLength", "rows", "cols", "size", "span", "start"
    ]

    private static func jsxAttributes(_ written: String, element: String, declared: Set<String>) -> String {
        var out = ""
        for attribute in written.matches(of: #/([^\s"'=<>\/]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?/#) {
            let lower = attribute.output.1.lowercased()
            var name = attributeName(String(attribute.output.1))
            // A value React sets once, so the person can still change the field.
            if lower == "value", ["input", "textarea"].contains(element) { name = "defaultValue" }
            if lower == "checked", element == "input" { name = "defaultChecked" }
            let value = (attribute.output.2 ?? attribute.output.3 ?? attribute.output.4).map(String.init)
            out += " " + name + (value.map { jsxValue($0, attribute: lower, name: name, declared: declared) } ?? "")
        }
        return out
    }

    private static func attributeName(_ written: String) -> String {
        let lower = written.lowercased()
        if let renamed = renamedAttributes[lower] { return renamed }
        if lower.hasPrefix("aria-") || lower.hasPrefix("data-") { return lower }
        let words = written.split(whereSeparator: { $0 == "-" || $0 == ":" })
        if words.count > 1 {
            return String(words[0]) + words.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
        }
        // `gradientUnits` keeps its capitals; `ID` does not.
        return written.contains(where: \.isLowercase) ? written : lower
    }

    /// What follows an attribute's name: nothing, `="text"` or `={code}`.
    private static func jsxValue(_ value: String, attribute lower: String, name: String, declared: Set<String>) -> String {
        if switchAttributes.contains(lower) {
            if value.isEmpty || value.lowercased() == lower || value.lowercased() == "true" { return "" }
            if value.lowercased() == "false" { return "={false}" }
        }
        let uses = value.matches(of: ComponentRendering.placeholder).filter { declared.contains(String($0.output.1)) }
        if let only = uses.first, uses.count == 1, only.range == value.startIndex..<value.endIndex {
            return "={\(localName(String(only.output.1)))}"
        }
        if !uses.isEmpty {
            var template = ""
            var start = value.startIndex
            for use in uses {
                template += templateText(value[start..<use.range.lowerBound]) + "${\(localName(String(use.output.1)))}"
                start = use.range.upperBound
            }
            return "={`\(template + templateText(value[start...]))`}"
        }
        if numberAttributes.contains(name), let number = Int(value) { return "={\(number)}" }
        return "=\"\(stringAttribute(value))\""
    }

    private static func stringAttribute(_ value: String) -> String {
        value.replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Text inside a template literal. HTML reads `&amp;` as `&`; a template does not.
    private static func templateText(_ text: Substring) -> String {
        withoutEntities(String(text))
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "${", with: "\\${")
    }

    private static let entities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}", "copy": "©", "reg": "®", "trade": "™",
        "hellip": "…", "mdash": "—", "ndash": "–", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "times": "×",
        "middot": "·", "bull": "•", "rarr": "→", "larr": "←", "euro": "€", "pound": "£", "deg": "°"
    ]

    /// The text with its character references read. One it does not know stays as written.
    private static func withoutEntities(_ text: String) -> String {
        text.replacing(/&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[A-Za-z][A-Za-z0-9]*);/) { match -> String in
            let name = String(match.output.1)
            if name.hasPrefix("#") {
                let digits = name.dropFirst()
                let hex = digits.first == "x" || digits.first == "X"
                guard let code = UInt32(hex ? digits.dropFirst() : digits, radix: hex ? 16 : 10), let scalar = Unicode.Scalar(code) else {
                    return String(match.output.0)
                }
                return String(Character(scalar))
            }
            return entities[name] ?? String(match.output.0)
        }
    }

    // MARK: - Names and text in code

    private static let reservedWords: Set<String> = [
        "arguments", "async", "await", "break", "case", "catch", "class", "const", "continue", "debugger", "default", "delete", "do",
        "else", "enum", "eval", "export", "extends", "false", "finally", "for", "function", "if", "implements", "import", "in",
        "instanceof", "interface", "let", "new", "null", "package", "private", "protected", "public", "return", "static", "super",
        "switch", "this", "throw", "true", "try", "typeof", "var", "void", "while", "with", "yield"
    ]

    /// The name a component's code has for a property. A word the language keeps gets a `_`.
    private static func localName(_ property: String) -> String {
        reservedWords.contains(property) ? property + "_" : property
    }

    /// The text as a string in code. It cannot end the string, a script element or a line.
    private static func jsString(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{2028}": out += "\\u2028"
            case "\u{2029}": out += "\\u2029"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return (out + "\"").replacingOccurrences(of: "</", with: "<\\/")
    }

    /// A name as part of a comment. It cannot end the comment or start a new line.
    static func commentText(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " .-_&'+()"))
        let kept = name.unicodeScalars.map { allowed.contains($0) ? Character($0) : " " }
        return String(kept).split(separator: " ").joined(separator: " ").replacing(/-{2,}/, with: "-")
    }
}
