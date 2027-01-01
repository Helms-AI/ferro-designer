import Foundation

/// One thing a `JSONMemberScanner` has read to its end.
public enum JSONMemberEvent: Equatable, Sendable {
    /// A member of the outermost object is complete. `json` is the text of its value.
    case value(key: String, json: String)
    /// The value of a member of the outermost object is a list, and the list has begun.
    case listBegan(key: String)
    /// One item of such a list is complete. `json` is the text of the item.
    case item(key: String, json: String)
    /// The outermost object is complete.
    case ended
}

/// Reads one JSON object while its text still arrives.
///
/// It reports each member of the object, and each item of a member that is a list, once its last character
/// is there. Text before the object and after it is left out.
public struct JSONMemberScanner: Sendable {
    /// True once the outermost object is complete. Text that arrives after that is left out.
    public private(set) var hasEnded = false

    private var bytes: [UInt8] = []
    /// The place of the first byte that is not read yet.
    private var next = 0
    /// How many objects and lists are open. 1 is inside the outermost object.
    private var depth = 0
    private var inText = false
    private var afterBackslash = false
    private var textStart = 0
    /// The key of the member that is being read.
    private var key: String?
    /// True once the colon of the member is read: what follows is its value.
    private var hasColon = false
    private var valueStart: Int?
    /// True while the value of the member is a list.
    private var isList = false
    private var itemStart: Int?

    public init() {}

    /// Takes the next piece of the text and returns what that piece completed, in order.
    public mutating func read(_ text: String) -> [JSONMemberEvent] {
        guard !hasEnded else { return [] }
        bytes.append(contentsOf: text.utf8)
        var events: [JSONMemberEvent] = []
        while next < bytes.count, !hasEnded {
            take(bytes[next], at: next, into: &events)
            next += 1
        }
        return events
    }

    private mutating func take(_ byte: UInt8, at index: Int, into events: inout [JSONMemberEvent]) {
        if inText {
            if afterBackslash {
                afterBackslash = false
            } else if byte == Mark.backslash {
                afterBackslash = true
            } else if byte == Mark.quote {
                inText = false
                if depth == 1, !hasColon { key = Self.text(of: bytes[textStart...index]) }
            }
            return
        }

        switch byte {
        case Mark.quote:
            inText = true
            textStart = index
            begin(at: index)
        case Mark.objectOpen, Mark.listOpen:
            guard depth > 0 else {
                if byte == Mark.objectOpen { depth = 1 }
                return
            }
            begin(at: index)
            if depth == 1, byte == Mark.listOpen, valueStart == index, let key {
                isList = true
                events.append(.listBegan(key: key))
            }
            depth += 1
        case Mark.objectClose, Mark.listClose:
            guard depth > 0 else { return }
            // A number or a word that stands last in the list ends with the list.
            if depth == 2, isList, byte == Mark.listClose { endItem(before: index, into: &events) }
            depth -= 1
            switch depth {
            case 0:
                endValue(before: index, into: &events)
                events.append(.ended)
                hasEnded = true
            case 1:
                endValue(before: index + 1, into: &events)
            case 2 where isList:
                endItem(before: index + 1, into: &events)
            default:
                break
            }
        case Mark.comma:
            if depth == 1 {
                endValue(before: index, into: &events)
            } else if depth == 2, isList {
                endItem(before: index, into: &events)
            }
        case Mark.colon:
            if depth == 1 { hasColon = true }
        case Mark.space, Mark.tab, Mark.lineFeed, Mark.carriageReturn:
            break
        default:
            begin(at: index)
        }
    }

    /// Notes the place where the value of the member, or an item of its list, begins.
    private mutating func begin(at index: Int) {
        if depth == 1, hasColon, valueStart == nil {
            valueStart = index
        } else if depth == 2, isList, itemStart == nil {
            itemStart = index
        }
    }

    private mutating func endItem(before end: Int, into events: inout [JSONMemberEvent]) {
        defer { itemStart = nil }
        guard let key, let start = itemStart, let json = Self.trimmed(bytes[start..<end]) else { return }
        events.append(.item(key: key, json: json))
    }

    private mutating func endValue(before end: Int, into events: inout [JSONMemberEvent]) {
        defer {
            key = nil
            hasColon = false
            valueStart = nil
            isList = false
            itemStart = nil
        }
        guard let key, let start = valueStart, let json = Self.trimmed(bytes[start..<end]) else { return }
        events.append(.value(key: key, json: json))
    }

    /// The text a JSON text stands for: without its quotes, with its escapes worked out.
    private static func text(of quoted: ArraySlice<UInt8>) -> String {
        if let text = try? JSONSerialization.jsonObject(with: Data(quoted), options: .fragmentsAllowed) as? String {
            return text
        }
        return String(decoding: quoted.dropFirst().dropLast(), as: UTF8.self)
    }

    /// The bytes as text, without the spaces and line breaks around them. Nil when nothing is left.
    private static func trimmed(_ slice: ArraySlice<UInt8>) -> String? {
        var slice = slice
        while let first = slice.first, Mark.isBlank(first) { slice = slice.dropFirst() }
        while let last = slice.last, Mark.isBlank(last) { slice = slice.dropLast() }
        return slice.isEmpty ? nil : String(decoding: slice, as: UTF8.self)
    }

    /// The bytes that give a JSON text its structure.
    private enum Mark {
        static let quote = UInt8(ascii: "\"")
        static let backslash = UInt8(ascii: "\\")
        static let objectOpen = UInt8(ascii: "{")
        static let objectClose = UInt8(ascii: "}")
        static let listOpen = UInt8(ascii: "[")
        static let listClose = UInt8(ascii: "]")
        static let comma = UInt8(ascii: ",")
        static let colon = UInt8(ascii: ":")
        static let space = UInt8(ascii: " ")
        static let tab = UInt8(ascii: "\t")
        static let lineFeed = UInt8(ascii: "\n")
        static let carriageReturn = UInt8(ascii: "\r")

        static func isBlank(_ byte: UInt8) -> Bool {
            byte == space || byte == tab || byte == lineFeed || byte == carriageReturn
        }
    }
}
