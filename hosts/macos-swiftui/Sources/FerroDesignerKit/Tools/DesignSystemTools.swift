import Foundation

/// Design System studio.
public enum DesignSystemTools: StudioToolModule {
    public static let tools: [StudioTool] = (foundationTools + behaviorTools + inventoryTools + lifecycleTools + designMarkdownTools)
        .map(checkingSystemFirst)

    /// A wrong `system` is reported before any other argument problem.
    private static func checkingSystemFirst(_ tool: StudioTool) -> StudioTool {
        guard tool.descriptor.inputProperties["system"] != nil else { return tool }
        return StudioTool(tool.descriptor) { context in
            _ = try context.designSystem()
            return try await tool.handler(context)
        }
    }

    static func descriptor(
        _ id: StudioCapabilityID,
        verb: String = "ds",
        _ subverb: String,
        category: String = "design_system",
        _ summary: String,
        writes: Bool = true,
        inputs: [String: [String: String]] = [:],
        required: [String] = [],
        confirm: Bool = false,
        needsApp: Bool = false,
        hasSystem: Bool = true,
        gate: StudioToolPolicyGate = .none
    ) -> StudioCapabilityDescriptor {
        var properties = inputs
        if hasSystem { properties["system"] = ToolInput.system }
        return StudioCapabilityDescriptor(
            id: id, cliVerb: verb, cliSubverb: subverb, category: category, summary: summary, mutatesDisk: writes,
            inputProperties: properties, requiredInputs: required, requiresConfirmation: confirm, requiresRunningApp: needsApp, policyGate: gate
        )
    }
}

/// Light, dark or both previews of a system.
enum ThemeModeSelection: String, CaseIterable {
    case dark, light, both

    var lightModes: [Bool] {
        switch self {
        case .dark: return [false]
        case .light: return [true]
        case .both: return [false, true]
        }
    }
}

/// The variants a contrast check reads. "both" stays dark and light, so a caller that never asks for the
/// high-contrast variant gets the answer it always got.
enum ContrastAuditScope: String, CaseIterable {
    case dark, light, both
    case highContrast = "high-contrast"

    var variants: [ThemeVariant] {
        switch self {
        case .dark: [.dark]
        case .light: [.light]
        case .both: [.dark, .light]
        case .highContrast: [.highContrast]
        }
    }
}

extension StudioToolContext {
    /// Applies an edit, proves that it was saved, and reports whether anything changed.
    func editDesignSystem(_ edit: (DesignSystemModel) throws -> StudioToolOutput) throws -> StudioToolOutput {
        let before = try designSystem()
        var output = try edit(before)
        guard let index = store.designSystems.firstIndex(where: { $0.id == before.id }) else {
            throw StudioToolError.notFound(kind: "design system", id: before.id)
        }
        let after = store.designSystems[index]
        do {
            // The store ignores save errors, so save again here to surface one.
            _ = try store.persistence.saveDesignSystem(after)
        } catch {
            store.designSystems[index] = before
            throw StudioToolError.failed("could not save \(before.id): \(error.localizedDescription)")
        }
        output.fields["system"] = .string(before.id)
        output.fields["changed"] = .bool(after != before)
        return output
    }

    func requireAny(_ names: [String]) throws {
        guard names.contains(where: { arguments[$0] != nil }) else {
            throw StudioToolError.failed("give at least one of: \(names.joined(separator: ", "))")
        }
    }

    /// Six-digit hex color, returned as `#rrggbb`.
    func hexColor(_ name: String) throws -> String? {
        guard let raw = arguments.text(name) else { return nil }
        let digits = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
        guard digits.count == 6, digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            throw StudioToolError.invalidArgument(name: name, reason: "expected a 6-digit hex color such as #0ea5e9, got '\(raw)'")
        }
        return "#\(digits.lowercased())"
    }

    /// Existing local file or folder given as an absolute path, `~` path or file URL.
    func localPath(_ name: String) throws -> URL {
        let raw = try arguments.requiredText(name)
        if let scheme = URL(string: raw)?.scheme?.lowercased(), ["http", "https"].contains(scheme) {
            throw StudioToolError.invalidArgument(name: name, reason: "web links are not supported; download the file and give its path")
        }
        let url = raw.hasPrefix("file://")
            ? URL(string: raw)
            : URL(fileURLWithPath: NSString(string: raw).expandingTildeInPath)
        guard let url, raw.hasPrefix("/") || raw.hasPrefix("~") || raw.hasPrefix("file://") else {
            throw StudioToolError.invalidArgument(name: name, reason: "expected an absolute path, got '\(raw)'")
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw StudioToolError.notFound(kind: "file", id: raw)
        }
        return url
    }

    /// JSON list argument that, unlike `textList`, never splits an item on its commas.
    func phrases(_ name: String) throws -> [String]? {
        guard let value = arguments[name] else { return nil }
        let items: [String]
        if value.arrayValue != nil || (value.textValue ?? "").hasPrefix("[") {
            items = try arguments.decode(name, as: [String].self) ?? []
        } else {
            items = [value.textValue ?? ""]
        }
        return items.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    func inRange<T: Comparable>(_ value: T?, _ range: ClosedRange<T>, _ name: String) throws {
        if let value, !range.contains(value) {
            throw StudioToolError.invalidArgument(name: name, reason: "expected \(range.lowerBound) to \(range.upperBound), got \(value)")
        }
    }
}

func assign<T>(_ value: T?, to target: inout T) {
    if let value { target = value }
}

/// Removes items by key; an unknown key is an error.
func removeItems<T>(_ keys: [String]?, from items: inout [T], argument: String, key: (T) -> String) throws {
    for wanted in keys ?? [] {
        guard let index = items.firstIndex(where: { key($0).lowercased() == wanted.lowercased() }) else {
            throw StudioToolError.invalidArgument(name: argument, reason: "no item named '\(wanted)'")
        }
        items.remove(at: index)
    }
}
