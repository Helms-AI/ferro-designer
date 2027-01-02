import Foundation

public struct ThemeIssue: LocalizedError, Sendable {
    let message: String
    public var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

public extension ThemeVariant {
    var themeBases: [ThemePaletteID] {
        ThemeSchema.bases[self] ?? []
    }

    func defaultBase(for system: DesignSystemModel) -> ThemePaletteID {
        if let base = ThemePaletteID(rawValue: system.defaultTheme), themeBases.contains(base) { return base }
        return themeBases.first ?? .ferro
    }
}

/// Public identity is entered separately. A draft never serializes a design system.
public struct ThemeDraft: Equatable, Sendable {
    public var id = ""
    public var name = ""
    public var version = "1.0.0"
    public var bases: [ThemeVariant: ThemePaletteID] = [:]
    public var edits: [ThemeVariant: [String: String]] = [:]

    public private(set) var isImported = false

    public init() {}

    /// Imported overrides are self-contained. Never fill absent fields from an open project.
    public init(importing package: PortableTheme, style: PortableStyle? = nil) {
        isImported = true
        id = package.payload.id
        name = package.payload.name
        version = package.payload.version
        for variant in package.payload.variants {
            bases[variant.mode] = variant.base
            edits[variant.mode] = variant.tokens.mapValues(\.string)
        }
        for variant in style?.payload.variants ?? [] {
            edits[variant.mode, default: [:]].merge(variant.tokens.mapValues(\.string)) { _, new in new }
        }
    }

    public func availableModes(for system: DesignSystemModel) -> [ThemeVariant] {
        isImported ? ThemeVariant.allCases : system.themeVariants
    }

    public func package(from system: DesignSystemModel) throws -> PortableTheme {
        try export(from: system).package
    }

    /// The theme file, its style file when there is one, and the stored values that are in neither.
    public func export(from system: DesignSystemModel) throws -> ThemeExport {
        guard !bases.isEmpty else { throw ThemeIssue("Select at least one variant.") }
        var mappings: [ThemeVariant: ThemeMapping] = [:]
        var styles: [PortableStyleVariant] = []
        let variants = try ThemeVariant.allCases.compactMap { mode -> PortableVariant? in
            guard let base = bases[mode] else { return nil }
            guard availableModes(for: system).contains(mode) else { throw ThemeIssue("This system has no \(mode.label) variant.") }
            let changes = edits[mode] ?? [:]
            let mapping = isImported ? ThemeMapping() : try system.themeMapping(for: mode, replacing: Set(changes.keys))
            mappings[mode] = mapping
            var values = mapping.values.filter { ThemeSchema.fields[$0.key] != nil }
            for (key, raw) in changes where ThemeSchema.styleFields[key] == nil {
                values[key] = try ThemeField.parse(key, raw)
            }
            let style = Self.styleTokens(mapping, changes)
            if !style.isEmpty { styles.append(PortableStyleVariant(mode: mode, tokens: style)) }
            return PortableVariant(mode: mode, base: base, tokens: values)
        }
        let payload = ThemePayload(schema_version: 1, contract_id: "@ferro/theme-schema@1",
                                   id: id, name: name, version: version, variants: variants)
        let package: PortableTheme
        do {
            package = try PortableTheme(payload: payload)
        } catch {
            // The engine only answers yes or no. Name the colours that are too close, when that is the cause.
            let failures = variants.flatMap { variant in
                ThemeContrast.failures(in: variant, origins: mappings[variant.mode]?.origins ?? [:])
            }
            throw failures.isEmpty ? error : ThemeIssue(ThemeContrast.message(for: failures))
        }
        var omissions = mappings.mapValues(\.omissions)
        var style: PortableStyle?
        var refusal: String?
        if !styles.isEmpty {
            do { style = try PortableStyle(variants: styles, for: package) } catch {
                let reason = error.localizedDescription
                refusal = reason
                for variant in styles {
                    let origins = variant.tokens.keys.sorted().compactMap { mappings[variant.mode]?.origins[$0] }
                    for name in origins {
                        let item = ThemeMapping.Omission(name: name, reason: .styleRefused(reason))
                        if omissions[variant.mode]?.contains(item) == false { omissions[variant.mode]?.append(item) }
                    }
                }
            }
        }
        return ThemeExport(package: package, style: style, styleRefusal: refusal, omissions: ThemeOmission.merging(omissions))
    }

    /// The system's style values with the draft's own on top. The engine judges the draft's values, so they stay as typed.
    private static func styleTokens(_ mapping: ThemeMapping, _ edits: [String: String]) -> [String: ThemeScalar] {
        var tokens = mapping.values.filter { ThemeSchema.styleFields[$0.key] != nil }
        for (key, raw) in edits where ThemeSchema.styleFields[key] != nil {
            tokens[key] = (try? ThemeField.parse(key, raw)) ?? Int(raw).map(ThemeScalar.integer) ?? .text(raw)
        }
        return tokens
    }
}

enum ThemeScalar: Codable, Hashable, Sendable {
    case text(String)
    case integer(Int)

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let number = try? value.decode(Int.self) { self = .integer(number) }
        else { self = .text(try value.decode(String.self)) }
    }

    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .integer(let number): try value.encode(number)
        case .text(let text): try value.encode(text)
        }
    }

    var string: String {
        switch self {
        case .integer(let number): String(number)
        case .text(let text): text
        }
    }
}

struct PortableVariant: Codable, Equatable, Sendable {
    let mode: ThemeVariant
    let base: ThemePaletteID
    let tokens: [String: ThemeScalar]

    func resolved() throws -> [String: ThemeScalar] {
        var result: [String: ThemeScalar] = [:]
        for (key, raw) in tokens {
            guard ThemeSchema.fields[key] != nil else { throw ThemeIssue("Unknown theme field.") }
            let field = try ThemeField.kind(key)
            var value = raw
            var seen = Set([key])
            while case .text(let ref) = value, ref.hasPrefix("{"), ref.hasSuffix("}") {
                let next = String(ref.dropFirst().dropLast())
                guard seen.insert(next).inserted, let target = tokens[next], try ThemeField.kind(next) == field
                else { throw ThemeIssue("Check the reference for \(key).") }
                value = target
            }
            let parsed = try ThemeField.parse(key, value.string)
            guard parsed == value || field == .color else { throw ThemeIssue("Invalid value for \(key).") }
            result[key] = value
        }
        return result
    }
}

struct ThemePayload: Codable, Equatable, Sendable {
    let schema_version: Int
    let contract_id: String
    let id: String
    let name: String
    let version: String
    let variants: [PortableVariant]
}

public struct PortableTheme: Equatable, Sendable {
    public static let byteLimit = 262_144
    static let suffix = ".ferro-theme.json"
    public static let editableKeys: [String] = ThemeSchema.fields.keys.sorted()
    public static func hint(for key: String) -> String { ThemeSchema.rule(key)?.hint ?? "" }
    let payload: ThemePayload
    public let data: Data
    public var filename: String { "\(payload.id).ferro-theme.json" }
    public var json: String { String(decoding: data, as: UTF8.self) }

    init(payload: ThemePayload) throws {
        guard payload.schema_version == 1, payload.contract_id == "@ferro/theme-schema@1" else {
            throw ThemeIssue("Unsupported theme format.")
        }
        guard Self.validID(payload.id) else { throw ThemeIssue("Use up to 64 lowercase letters, numbers and hyphens for the ID.") }
        guard Self.plain(payload.name, limit: 80) else { throw ThemeIssue("Enter a plain theme name up to 80 characters.") }
        guard payload.version.utf8.count < Self.byteLimit,
              payload.version.wholeMatch(of: /(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)/) != nil
        else { throw ThemeIssue("Use a version like 1.0.0.") }
        guard (1...3).contains(payload.variants.count),
              Set(payload.variants.map(\.mode)).count == payload.variants.count else {
            throw ThemeIssue("Choose each variant once.")
        }
        for variant in payload.variants {
            guard variant.mode.themeBases.contains(variant.base) else { throw ThemeIssue("Choose a matching base for \(variant.mode.label).") }
            _ = try variant.resolved()
        }
        let encoded = try Self.encode(payload)
        guard encoded.count <= Self.byteLimit else { throw ThemeIssue("The theme exceeds 256 KB.") }
        try ThemeEngine.validate(encoded)
        self.payload = payload
        data = encoded
    }

    static func validID(_ id: String) -> Bool {
        (1...64).contains(id.utf8.count) && id.wholeMatch(of: /[a-z0-9]+(?:-[a-z0-9]+)*/) != nil
    }

    static func plain(_ text: String, limit: Int) -> Bool {
        (1...limit).contains(text.unicodeScalars.count) && text == text.trimmingCharacters(in: .whitespacesAndNewlines)
            && text.rangeOfCharacter(from: .controlCharacters.union(.newlines).union(CharacterSet(charactersIn: "<>{}\\;"))) == nil
            && !text.contains("://") && !text.localizedCaseInsensitiveContains("url(")
    }

    static func encode<Value: Encodable>(_ value: Value) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    public func write(to destination: URL) throws {
        guard destination.isFileURL, destination.lastPathComponent.hasSuffix(Self.suffix) else {
            throw ThemeIssue("Choose a local file ending in .ferro-theme.json.")
        }
        try data.write(to: destination, options: .atomic)
    }
}
