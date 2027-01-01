import Foundation

/// The five tiers of atomic design, from the smallest part to a whole page.
public enum ComponentTier: String, CaseIterable, Codable, Sendable {
    case atom, molecule, organism, template, page
}

/// A named piece of text an application fills in when it uses a component.
public struct ComponentProperty: Identifiable, Codable, Equatable, Sendable {
    public var id: String { name }
    public var name: String
    /// The text a preview shows for it.
    public var example: String

    public init(name: String, example: String = "") {
        self.name = name
        self.example = example
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        example = (try? c.decodeIfPresent(String.self, forKey: .example)) ?? ""
    }
}

/// What a component is made of, in a form no application stack owns: an HTML fragment and CSS
/// that takes its colours from the design system. An application's own code is written from it.
public struct ComponentDefinition: Codable, Equatable, Sendable {
    /// One root element that has the component's root class. `{{name}}` marks a property.
    public var markup: String
    /// CSS whose selectors all start at the root class.
    public var styles: String
    public var properties: [ComponentProperty]

    public init(markup: String, styles: String = "", properties: [ComponentProperty] = []) {
        self.markup = markup
        self.styles = styles
        self.properties = properties
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        markup = (try? c.decodeIfPresent(String.self, forKey: .markup)) ?? ""
        styles = (try? c.decodeIfPresent(String.self, forKey: .styles)) ?? ""
        properties = (try? c.decodeIfPresent([ComponentProperty].self, forKey: .properties)) ?? []
    }
}

public extension ComponentSpec {
    /// The atomic tier, when the stored label names one.
    var tier: ComponentTier? { ComponentTier(rawValue: tierLabel.lowercased()) }

    /// The class of the component's root element. Every selector of its styles starts with it,
    /// so one component's styles cannot reach another component or the page around it.
    var rootClass: String { "fd-" + ComponentNaming.kebabCase(name) }
}

enum ComponentNaming {
    /// `PricingCard` becomes `pricing-card`, `FAQItem` becomes `faq-item`.
    static func kebabCase(_ name: String) -> String {
        let characters = Array(name)
        var words: [String] = []
        var word = ""
        func close() {
            if !word.isEmpty { words.append(word) }
            word = ""
        }
        for (index, character) in characters.enumerated() {
            guard character.isLetter || character.isNumber else {
                close()
                continue
            }
            if character.isUppercase, let previous = word.last {
                let next = index + 1 < characters.count ? characters[index + 1] : nil
                let endsAcronym = previous.isUppercase && (next?.isLowercase ?? false)
                if previous.isLowercase || previous.isNumber || endsAcronym { close() }
            }
            word.append(character)
        }
        close()
        return words.isEmpty ? "component" : words.joined(separator: "-").lowercased()
    }

    /// A name code can use: `pricing-card` becomes `PricingCard`. A name that is one already stays.
    static func codeName(_ written: String) -> String {
        var name = written
        if name.wholeMatch(of: /[A-Z][A-Za-z0-9]*/) == nil {
            name = kebabCase(name).split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
        }
        return name.first?.isLetter == true ? name : "Component" + name
    }
}

/// A component as HTML and as CSS, ready for a page that has the design system's stylesheet.
public enum ComponentRendering {
    /// `{{name}}` in markup. A regex is not sendable, so each use gets its own.
    static var placeholder: Regex<(Substring, Substring)> { /\{\{\s*([^{}]*?)\s*\}\}/ }

    /// The markup with each property filled in: a given value, or else the property's example.
    /// Values are text. They cannot add markup, attributes or a link that runs code.
    /// Nil when the component has no definition.
    public static func html(of spec: ComponentSpec, values: [String: String] = [:]) -> String? {
        guard let definition = spec.definition else { return nil }
        let examples = Dictionary(definition.properties.map { ($0.name, $0.example) }, uniquingKeysWith: { first, _ in first })
        return definition.markup.replacing(placeholder) { match in
            let name = String(match.output.1)
            return escaped(values[name] ?? examples[name] ?? "")
        }
    }

    /// The styles of every component that has some, in the system's order.
    public static func stylesheet(for system: DesignSystemModel) -> String {
        system.components.compactMap { spec -> String? in
            guard let styles = spec.definition?.styles.trimmingCharacters(in: .whitespacesAndNewlines), !styles.isEmpty else { return nil }
            let name = String(spec.name.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || " .-".unicodeScalars.contains($0) })
            return "/* \(name) */\n\(styles)\n"
        }.joined()
    }

    /// The value, or `#` when it is a link that runs code.
    static func withoutCodeLink(_ value: String) -> String {
        let compact = value.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.controlCharacters.contains($0) }
        let scheme = String(String.UnicodeScalarView(compact)).lowercased()
        return ["javascript:", "vbscript:", "data:text/html"].contains(where: scheme.hasPrefix) ? "#" : value
    }

    private static func escaped(_ value: String) -> String {
        withoutCodeLink(value)
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}
