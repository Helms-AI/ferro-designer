import Foundation

/// Typed JSON value used at the tool boundary (arguments in, results out).
public enum ToolValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([ToolValue])
    case object([String: ToolValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([ToolValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: ToolValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v):
            if v.rounded() == v, abs(v) < 9_007_199_254_740_992 { try c.encode(Int64(v)) } else { try c.encode(v) }
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    /// Converts any `Encodable` model into a tool value.
    public init<T: Encodable>(encoding value: T) throws {
        self = try JSONDecoder().decode(ToolValue.self, from: JSONEncoder().encode(value))
    }

    public init?(json: String) {
        guard let v = try? JSONDecoder().decode(ToolValue.self, from: Data(json.utf8)) else { return nil }
        self = v
    }

    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        try JSONDecoder().decode(type, from: JSONEncoder().encode(self))
    }

    public var jsonString: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return "null" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Scalar text form; arrays of scalars join with commas, objects become JSON.
    public var textValue: String? {
        switch self {
        case .null: return nil
        case .bool(let v): return v ? "true" : "false"
        case .number(let v): return v.rounded() == v && abs(v) < 9_007_199_254_740_992 ? String(Int64(v)) : String(v)
        case .string(let v): return v
        case .array(let items):
            let isScalar = items.allSatisfy { if case .object = $0 { return false }; if case .array = $0 { return false }; return true }
            return isScalar ? items.compactMap(\.textValue).joined(separator: ",") : jsonString
        case .object: return jsonString
        }
    }

    public subscript(key: String) -> ToolValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    public var arrayValue: [ToolValue]? {
        if case .array(let a) = self { return a }
        return nil
    }
}

extension ToolValue: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByFloatLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
    public init(floatLiteral value: Double) { self = .number(value) }
    public init(arrayLiteral elements: ToolValue...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, ToolValue)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
}

public extension ToolValue {
    static func text(_ value: String?) -> ToolValue { value.map(ToolValue.string) ?? .null }
    static func int(_ value: Int) -> ToolValue { .number(Double(value)) }
    static func strings(_ values: [String]) -> ToolValue { .array(values.map(ToolValue.string)) }
}
