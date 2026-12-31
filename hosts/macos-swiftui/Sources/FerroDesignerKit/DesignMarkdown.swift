import Foundation

/// One named colour of a DESIGN.md file, such as `primary: "#cc785c"`.
public struct DesignMarkdownColor: Equatable, Sendable {
    public let role: String
    /// The value as the file gives it.
    public let value: String
    /// The value as six lowercase hex digits, when the file gives an opaque hex colour.
    public let hex: String?

    public init(role: String, value: String) {
        self.role = role
        self.value = value
        self.hex = Self.opaqueHex(value)
    }

    private static func opaqueHex(_ value: String) -> String? {
        guard value.hasPrefix("#") else { return nil }
        var digits = value.dropFirst().lowercased()
        guard digits.allSatisfy(\.isHexDigit) else { return nil }
        if digits.count == 3 { digits = digits.map { "\($0)\($0)" }.joined() }
        if digits.count == 8, digits.hasSuffix("ff") { digits = String(digits.dropLast(2)) }
        return digits.count == 6 ? "#\(digits)" : nil
    }
}

/// One text style of a DESIGN.md file, such as `display-xl`.
public struct DesignMarkdownTypeStyle: Equatable, Sendable {
    public let role: String
    public let fontFamily: String
    public let sizePx: Int
    public let weight: Int
    public let lineHeightPct: Int
    public let letterSpacing: String

    public init(role: String, fontFamily: String, sizePx: Int, weight: Int, lineHeightPct: Int, letterSpacing: String) {
        self.role = role
        self.fontFamily = fontFamily
        self.sizePx = sizePx
        self.weight = weight
        self.lineHeightPct = lineHeightPct
        self.letterSpacing = letterSpacing
    }
}

/// One step of the `rounded` or `spacing` scale.
public struct DesignMarkdownDimension: Equatable, Sendable {
    public let role: String
    public let value: String

    public init(role: String, value: String) {
        self.role = role
        self.value = value
    }

    /// The value in pixels, when the file gives a length in `px` or `rem`.
    public var pixels: Double? { DesignMarkdownLength.pixels(value) }
}

/// One property of a component, with any `{scale.role}` reference already read as its value.
public struct DesignMarkdownProperty: Equatable, Sendable {
    public let name: String
    public let value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

public struct DesignMarkdownComponent: Equatable, Sendable {
    public let name: String
    public let properties: [DesignMarkdownProperty]

    public init(name: String, properties: [DesignMarkdownProperty]) {
        self.name = name
        self.properties = properties
    }

    public func value(of property: String) -> String? {
        properties.first { $0.name == property }?.value
    }
}

/// One `## ` section of the prose below the front matter.
public struct DesignMarkdownSection: Equatable, Sendable {
    public let title: String
    public let body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }

    /// Plain paragraphs, without headings, lists, tables or code.
    public var paragraphs: [String] {
        var paragraphs: [String] = []
        var current: [String] = []
        var inCode = false
        func close() {
            if !current.isEmpty { paragraphs.append(current.joined(separator: " ")) }
            current = []
        }
        for raw in body.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                inCode.toggle()
                close()
            } else if inCode {
                continue
            } else if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("|") || Self.bulletText(line) != nil {
                close()
            } else {
                current.append(line)
            }
        }
        close()
        return paragraphs
    }

    /// Every list item, in file order.
    public var bullets: [String] {
        body.components(separatedBy: "\n").compactMap { Self.bulletText($0.trimmingCharacters(in: .whitespaces)) }
    }

    private static func bulletText(_ line: String) -> String? {
        guard line.hasPrefix("- ") || line.hasPrefix("* ") else { return nil }
        let text = line.dropFirst(2).trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }
}

/// A DESIGN.md file: the tokens of its front matter and the prose below it.
public struct DesignMarkdownDocument: Equatable, Sendable {
    public let name: String
    public let summary: String
    public let formatVersion: String
    public let colors: [DesignMarkdownColor]
    public let typography: [DesignMarkdownTypeStyle]
    public let rounded: [DesignMarkdownDimension]
    public let spacing: [DesignMarkdownDimension]
    public let components: [DesignMarkdownComponent]
    public let sections: [DesignMarkdownSection]

    public init(
        name: String,
        summary: String = "",
        formatVersion: String = "",
        colors: [DesignMarkdownColor],
        typography: [DesignMarkdownTypeStyle] = [],
        rounded: [DesignMarkdownDimension] = [],
        spacing: [DesignMarkdownDimension] = [],
        components: [DesignMarkdownComponent] = [],
        sections: [DesignMarkdownSection] = []
    ) {
        self.name = name
        self.summary = summary
        self.formatVersion = formatVersion
        self.colors = colors
        self.typography = typography
        self.rounded = rounded
        self.spacing = spacing
        self.components = components
        self.sections = sections
    }

    /// The name to show people. Some library files end their name with "-design-analysis" or "Analysis".
    public var displayName: String {
        for suffix in ["-design-analysis", " design analysis", " analysis"] where name.lowercased().hasSuffix(suffix) {
            let short = name.dropLast(suffix.count).trimmingCharacters(in: .whitespaces)
            if !short.isEmpty { return short }
        }
        return name
    }

    /// The hex value of a colour role, or nil when the role is missing or not an opaque hex colour.
    public func color(_ role: String) -> String? {
        colors.first { $0.role == role }?.hex
    }

    /// A section by its title. Case and the style of apostrophe do not matter.
    public func section(_ title: String) -> DesignMarkdownSection? {
        func plain(_ text: String) -> String { text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'") }
        return sections.first { plain($0.title) == plain(title) }
    }

    /// True when the file describes a light interface. The canvas decides; without one, the text colour does.
    public var isLight: Bool {
        func lightness(_ role: String) -> Double? { color(role).map { PaletteRGB(hex: $0).toOklch().l } }
        if let canvas = lightness("canvas") ?? lightness("background") { return canvas > 0.6 }
        if let ink = lightness("ink") ?? lightness("text") { return ink < 0.5 }
        return true
    }
}

public enum DesignMarkdownProblem: Error, LocalizedError, Equatable, Sendable {
    case noFrontMatter
    case noColors

    public var errorDescription: String? {
        switch self {
        case .noFrontMatter:
            return "This file has no front matter. A DESIGN.md file starts with its tokens between two --- lines."
        case .noColors:
            return "This file names no colours. A DESIGN.md file lists them under colors: in its front matter."
        }
    }
}

enum DesignMarkdownLength {
    /// Pixels of a `px` or `rem` length, or of a bare number.
    static func pixels(_ value: String) -> Double? {
        let text = value.trimmingCharacters(in: .whitespaces).lowercased()
        if text.hasSuffix("px") { return Double(text.dropLast(2)) }
        if text.hasSuffix("rem") { return Double(text.dropLast(3)).map { $0 * 16 } }
        return Double(text)
    }
}

/// Reads the text of a DESIGN.md file.
public struct DesignMarkdownReader: Sendable {
    public init() {}

    public func document(from text: String) throws -> DesignMarkdownDocument {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var lines = normalized.components(separatedBy: "\n")
        while let first = lines.first, first.trimmingCharacters(in: .whitespaces).isEmpty || first == "\u{FEFF}" { lines.removeFirst() }
        guard let opening = lines.first, Self.isFence(opening),
              let closing = lines.dropFirst().firstIndex(where: Self.isFence) else {
            throw DesignMarkdownProblem.noFrontMatter
        }
        let matter = FrontMatter(lines: Array(lines[1..<closing]))
        let colors = matter.entries(of: "colors").compactMap { entry -> DesignMarkdownColor? in
            entry.value.isEmpty ? nil : DesignMarkdownColor(role: entry.key, value: entry.value.lowercased())
        }
        guard !colors.isEmpty else { throw DesignMarkdownProblem.noColors }
        let rounded = matter.entries(of: "rounded").filter { !$0.value.isEmpty }.map { DesignMarkdownDimension(role: $0.key, value: $0.value) }
        let spacing = matter.entries(of: "spacing").filter { !$0.value.isEmpty }.map { DesignMarkdownDimension(role: $0.key, value: $0.value) }
        let scales: [String: [String: String]] = [
            "colors": Dictionary(colors.map { ($0.role, $0.hex ?? $0.value) }, uniquingKeysWith: { first, _ in first }),
            "rounded": Dictionary(rounded.map { ($0.role, $0.value) }, uniquingKeysWith: { first, _ in first }),
            "spacing": Dictionary(spacing.map { ($0.role, $0.value) }, uniquingKeysWith: { first, _ in first })
        ]
        return DesignMarkdownDocument(
            name: matter.scalar("name"),
            summary: matter.scalar("description"),
            formatVersion: matter.scalar("version"),
            colors: colors,
            typography: matter.entries(of: "typography").filter { !$0.children.isEmpty }.map(Self.typeStyle),
            rounded: rounded,
            spacing: spacing,
            components: matter.entries(of: "components").filter { !$0.children.isEmpty }.map { entry in
                DesignMarkdownComponent(name: entry.key, properties: entry.children.map {
                    DesignMarkdownProperty(name: $0.key, value: Self.resolved($0.value, in: scales))
                })
            },
            sections: Self.sections(of: Array(lines[(closing + 1)...]))
        )
    }

    private static func isFence(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces) == "---"
    }

    private static func typeStyle(_ entry: FrontMatter.Entry) -> DesignMarkdownTypeStyle {
        func property(_ name: String) -> String { entry.children.first { $0.key == name }?.value ?? "" }
        let size = DesignMarkdownLength.pixels(property("fontSize")).map { Int($0.rounded()) } ?? 16
        return DesignMarkdownTypeStyle(
            role: entry.key,
            fontFamily: property("fontFamily"),
            sizePx: size,
            weight: weight(property("fontWeight")),
            lineHeightPct: lineHeightPct(property("lineHeight"), sizePx: size),
            letterSpacing: property("letterSpacing")
        )
    }

    private static func weight(_ value: String) -> Int {
        if let number = Int(value) { return number }
        let names = ["thin": 100, "light": 300, "regular": 400, "normal": 400, "medium": 500, "semibold": 600, "bold": 700, "black": 900]
        return names[value.lowercased()] ?? 400
    }

    private static func lineHeightPct(_ value: String, sizePx: Int) -> Int {
        let text = value.trimmingCharacters(in: .whitespaces).lowercased()
        if text.hasSuffix("%"), let percent = Double(text.dropLast()) { return Int(percent.rounded()) }
        if text.hasSuffix("px") || text.hasSuffix("rem"), let pixels = DesignMarkdownLength.pixels(text), sizePx > 0 {
            return Int((pixels / Double(sizePx) * 100).rounded())
        }
        if let multiplier = Double(text) { return Int((multiplier * 100).rounded()) }
        return 120
    }

    /// `{colors.primary}` read as the value of that role; anything else unchanged.
    private static func resolved(_ value: String, in scales: [String: [String: String]]) -> String {
        guard value.hasPrefix("{"), value.hasSuffix("}") else { return value }
        let path = value.dropFirst().dropLast().split(separator: ".", maxSplits: 1).map(String.init)
        guard path.count == 2, let found = scales[path[0]]?[path[1]] else { return value }
        return found
    }

    private static func sections(of lines: [String]) -> [DesignMarkdownSection] {
        var sections: [DesignMarkdownSection] = []
        var title: String?
        var body: [String] = []
        func close() {
            if let title {
                sections.append(DesignMarkdownSection(title: title, body: body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)))
            }
            body = []
        }
        for line in lines {
            if line.hasPrefix("## ") {
                close()
                title = line.dropFirst(3).trimmingCharacters(in: .whitespaces)
            } else {
                body.append(line)
            }
        }
        close()
        return sections
    }
}

/// The part of YAML a DESIGN.md front matter uses: keys, scalars and two levels of nesting.
private struct FrontMatter {
    struct Entry {
        let key: String
        var value: String
        var children: [Entry] = []
    }

    private var top: [Entry] = []

    init(lines: [String]) {
        var path: [(indent: Int, index: Int)] = []
        var block: (indent: Int, folded: Bool, parts: [String])?

        func closeBlock(_ top: inout [Entry]) {
            guard let open = block, !top.isEmpty else { return }
            top[top.count - 1].value = open.parts.joined(separator: open.folded ? " " : "\n")
            block = nil
        }

        for raw in lines {
            let indent = raw.prefix { $0 == " " || $0 == "\t" }.count
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if block != nil {
                if indent > 0 || trimmed.isEmpty {
                    if !trimmed.isEmpty { block?.parts.append(trimmed) }
                    continue
                }
                closeBlock(&top)
            }
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), let colon = trimmed.firstIndex(of: ":") else { continue }
            let key = Self.unquoted(String(trimmed[..<colon]).trimmingCharacters(in: .whitespaces))
            let value = Self.scalar(String(trimmed[trimmed.index(after: colon)...]))
            let entry = Entry(key: key, value: value)

            while let last = path.last, last.indent >= indent { path.removeLast() }
            switch path.count {
            case 0:
                top.append(entry)
                path = [(indent, top.count - 1)]
                if [">", "|", ">-", "|-", ">+", "|+"].contains(value) {
                    block = (indent, value.hasPrefix(">"), [])
                    top[top.count - 1].value = ""
                }
            case 1:
                top[path[0].index].children.append(entry)
                path.append((indent, top[path[0].index].children.count - 1))
            default:
                top[path[0].index].children[path[1].index].children.append(entry)
            }
        }
        closeBlock(&top)
    }

    func scalar(_ key: String) -> String {
        top.first { $0.key == key }?.value ?? ""
    }

    func entries(of section: String) -> [Entry] {
        top.first { $0.key == section }?.children ?? []
    }

    /// A value without its quotes or a trailing comment.
    private static func scalar(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard let first = text.first else { return "" }
        if first == "\"" || first == "'" {
            let rest = text.dropFirst()
            if let end = rest.firstIndex(of: first) { return String(rest[..<end]) }
            return String(rest)
        }
        // A bare `#abc` is a colour here, although YAML would read it as a comment.
        if let comment = text.range(of: " #") { return text[..<comment.lowerBound].trimmingCharacters(in: .whitespaces) }
        return text
    }

    private static func unquoted(_ key: String) -> String {
        key.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }
}
