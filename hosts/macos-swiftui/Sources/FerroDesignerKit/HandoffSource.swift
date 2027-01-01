import CryptoKit
import Foundation

public struct HandoffPlacement: Codable, Equatable, Sendable {
    public let source: String
    public let bindings: [String: String]

    public init(source: String, bindings: [String: String]) {
        self.source = source
        self.bindings = bindings
    }
}

public struct HandoffComponent: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case description, specimen, react, swiftUI, unsupported }
    public let name: String
    public let kind: Kind
    public let source: String?
    public let digest: String?
    public let inputs: [String: String]
    public let callbacks: [String]
    public let slots: [String]
    public let states: [String]
    public let collapsePx: Int?
    public let assets: [String]
    public let issues: [String]

    static func catalog(_ spec: ComponentSpec) -> Self {
        Self(name: spec.name, kind: spec.definition == nil ? .description : .specimen,
             source: nil, digest: nil, inputs: [:], callbacks: [], slots: [], states: spec.states,
             collapsePx: spec.collapsePx, assets: [], issues: [])
    }
}

struct HandoffFile: Codable, Equatable, Sendable {
    let path: String
    let digest: String

    static func hash(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
}

/// Read-only checkout. A source file is never a command or script to run in Designer.
struct HandoffCheckout {
    let root: URL

    init(path: String) throws {
        guard path.hasPrefix("/") else { throw StudioToolError.failed("Link a local checkout first.") }
        root = URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL
    }

    func file(_ path: String) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty, path.utf8.count <= 512,
              parts.allSatisfy({ $0.wholeMatch(of: /[A-Za-z0-9_][A-Za-z0-9_.-]*/) != nil }) else {
            throw StudioToolError.failed("Use a repository-relative source path.")
        }
        let url = root.appendingPathComponent(path)
        let resolved = try PathValidator.ensureContained(child: url, within: root)
        guard resolved.path == url.path else { throw StudioToolError.failed("Select the source file directly.") }
        return url
    }

    static func bytes(at url: URL, limit: Int = 256 * 1024) throws -> Data {
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard info.isRegularFile == true, let size = info.fileSize, size <= limit else {
            throw StudioToolError.failed("File is unavailable or too large for a handoff.")
        }
        return try Data(contentsOf: url)
    }

    func source(_ path: String) throws -> String {
        guard path.hasSuffix(".tsx") || path.hasSuffix(".swift"),
              let text = String(data: try Self.bytes(at: file(path)), encoding: .utf8) else {
            throw StudioToolError.failed("Choose a UTF-8 React TSX or SwiftUI source file.")
        }
        return text
    }

    func sources() throws -> [String] {
        let files = FileManager.default
        var paths: [String] = []
        for name in ["src", "Sources"] {
            let folder = try file(name)
            guard let entries = files.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                                                 options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            var count = 0
            for case let url as URL in entries {
                count += 1
                guard count <= 4096 else { throw StudioToolError.failed("Narrow the catalog with explicit sources.") }
                if entries.level > 8 || ["node_modules", "build", "dist", "vendor"].contains(url.lastPathComponent) {
                    entries.skipDescendants()
                    continue
                }
                guard url.lastPathComponent.wholeMatch(of: /[A-Z]\w*\.(?:tsx|swift)/) != nil,
                      let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                      values.isRegularFile == true, values.isSymbolicLink == false else { continue }
                paths.append(name + "/" + url.pathComponents.suffix(entries.level).joined(separator: "/"))
                guard paths.count <= 48 else { throw StudioToolError.failed("Narrow the catalog with explicit sources.") }
            }
        }
        return paths.sorted()
    }

    func asset(_ path: String) throws -> HandoffFile? {
        for prefix in ["public/", "static/", ""] {
            let url = try file(prefix + path)
            if FileManager.default.fileExists(atPath: url.path) {
                let data = try Self.bytes(at: url, limit: 16 * 1024 * 1024)
                return HandoffFile(path: prefix + path, digest: HandoffFile.hash(data))
            }
        }
        return nil
    }

    /// Recognize named React exports with a local Props interface, or a SwiftUI View in the same module.
    /// A partial contract must stay visible as guidance instead of generating incomplete arguments.
    func component(_ path: String, system: DesignSystemModel) throws -> HandoffComponent {
        let url = try file(path)
        let name = url.deletingPathExtension().lastPathComponent
        if !["tsx", "swift"].contains(url.pathExtension) {
            return HandoffComponent(name: name, kind: .unsupported, source: path, digest: nil, inputs: [:],
                callbacks: [], slots: [], states: [], collapsePx: nil, assets: [],
                issues: ["Place \(name) and connect its actions manually in this framework."])
        }
        let raw = try source(path)
        let text = raw.replacing(/(?s)\/\*.*?\*\//, with: "").replacing(/(?m)^\s*\/\/[^\n]*/, with: "")
        let swift = path.hasSuffix(".swift")
        var inputs: [String: String] = [:]
        var problems: [String] = []
        var slots: [String] = []
        var assets: [String] = []
        if name.wholeMatch(of: /[A-Z][A-Za-z0-9_]*/) == nil { problems.append("Use a component whose filename matches its type.") }
        if swift {
            let declarations = text.matches(of: /\bstruct\s+(\w+)\s*:\s*(?:SwiftUI\.)?View\s*\{/)
            if !declarations.contains(where: { $0.1 == name }) || text.contains("init(") {
                problems.append("Use a same-module SwiftUI view with its synthesized initializer.")
            }
            let members = text.components(separatedBy: "var body").first ?? text
            for match in members.matches(of: /(?m)^[ \t]*(?:public\s+)?(?:let|var)\s+(\w+)\s*:\s*([^=\n]+)$/) {
                inputs[String(match.1)] = String(match.2).trimmingCharacters(in: .whitespaces)
            }
            if members.contains("@Binding") { problems.append("Wire two-way Swift bindings in the native target.") }
        } else {
            let declarations = text.matches(of: /\bexport\s+function\s+(\w+)\s*\(([^)]*)\)/)
            let props = text.matches(of: /\binterface\s+(\w+)\s*\{([^{}]*)\}/)
            if let signature = declarations.first(where: { $0.1 == name }) {
                if !signature.2.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if let type = signature.2.firstMatch(of: /:\s*(\w+)\s*$/)?.1,
                       let body = props.first(where: { $0.1 == type })?.2 {
                        for field in body.split(whereSeparator: { $0 == ";" || $0.isNewline }) {
                            let line = field.trimmingCharacters(in: .whitespaces)
                            guard !line.isEmpty else { continue }
                            guard let match = line.wholeMatch(of: /(?:readonly\s+)?(\w+)\s*:\s*(.+)/) else {
                                problems.append("Check the input declaration in \(name).")
                                continue
                            }
                            inputs[String(match.1)] = String(match.2)
                            if match.2.contains("ReactNode") { slots.append(String(match.1)) }
                        }
                    } else { problems.append("Provide a named local props interface for \(name).") }
                }
            } else { problems.append("Could not resolve a named function export for \(name).") }
            assets = text.matches(of: /\bsrc=["']\/([^"']+)["']/).map { String($0.1) }
        }
        let spec = system.components.first { $0.name == name }
        return HandoffComponent(name: name, kind: swift ? .swiftUI : .react, source: path,
            digest: HandoffFile.hash(Data(raw.utf8)), inputs: inputs,
            callbacks: inputs.filter { $0.value.contains(swift ? "->" : "=>") }.keys.sorted(),
            slots: slots.sorted(), states: spec?.states ?? [], collapsePx: spec?.collapsePx,
            assets: assets.sorted(), issues: problems)
    }
}

struct HandoffProposal {
    let original: String
    var imports: [String] = []
    var elements: [String] = []
    var issues: [String] = []
    var assets: [HandoffFile] = []
    var changes = ""

    init(checkout: HandoffCheckout, page: String, placements: [HandoffPlacement], components: [HandoffComponent]) throws {
        original = try checkout.source(page)
        let swift = page.hasSuffix(".swift")
        let marker = swift ? "// Designer" : "{/* Designer */}"
        var lines = original.components(separatedBy: "\n")
        let markers = lines.indices.filter { lines[$0].trimmingCharacters(in: .whitespaces) == marker }
        let anchors = lines.indices.filter { lines[$0].trimmingCharacters(in: .whitespaces) == "</main>" }
        let fallback = markers.isEmpty && !swift && anchors.count == 1
        guard let line = fallback ? anchors.first : markers.first, markers.count < 2 else {
            issues.append("Place \(marker) on its own line where the components belong.")
            return
        }
        let scope = lines.prefix(line).joined(separator: "\n")
            .replacing(/(?s)\/\*.*?\*\//, with: "")
            .replacing(/(?m)\/\/[^\n]*/, with: "")
            .replacing(/"[^"\n]*"|'[^'\n]*'/, with: "")
        let declarations = scope.matches(of: /\b(?:var|let|const|func|function)\s+\[?\s*(\w+)/).map { String($0.1) }
        let props = scope.matches(of: /\bfunction\s+\w+\s*\(\s*\{([^}]+)\}/).flatMap {
            $0.1.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        let available = Set(declarations + props)
        let actions = Set(scope.matches(of: /\b(?:func|function)\s+(\w+)\s*\(/).map { String($0.1) }
            + scope.matches(of: /\b(?:const|var|let)\s+(\w+)\s*=\s*(?:async\s*)?\([^)]*\)\s*=>/).map { String($0.1) }
            + scope.matches(of: /\b(\w+)\s*:\s*\([^)]*\)\s*(?:=>|->)/).map { String($0.1) })
        for (item, component) in zip(placements, components) {
            issues += component.issues
            let name = component.name
            guard page != item.source, swift == (component.kind == .swiftUI) else {
                issues.append("Choose \(name) from the target page's framework.")
                continue
            }
            if swift && item.source.split(separator: "/").prefix(2) != page.split(separator: "/").prefix(2) {
                issues.append("Move \(name) and its page into the same Swift module.")
            }
            let order = try checkout.source(item.source)
            let keys = component.inputs.keys.sorted {
                let a = order.range(of: $0 + ":")?.lowerBound ?? order.endIndex
                let b = order.range(of: $1 + ":")?.lowerBound ?? order.endIndex
                return a == b ? $0 < $1 : a < b
            }
            for key in item.bindings.keys.sorted() where component.inputs[key] == nil {
                issues.append("Unknown input \(name).\(key).")
            }
            var attributes: [String] = []
            for key in keys {
                guard let value = item.bindings[key], value.wholeMatch(of: /[A-Za-z_]\w*/) != nil,
                      available.contains(value), !component.callbacks.contains(key) || actions.contains(value) else {
                    issues.append("Bind \(name).\(key) to an existing page declaration.")
                    continue
                }
                attributes.append(swift ? "\(key): \(value)" : "\(key)={\(value)}")
            }
            if swift {
                elements.append("\(name)(\(attributes.joined(separator: ", ")))")
            } else {
                let path = Self.module(from: page, to: item.source)
                let statement = "import { \(name) } from \"\(path)\";"
                if !imports.contains(statement) && !original.contains(statement) {
                    if imports.contains(where: { $0.contains(" \(name) ") }) || scope.contains("import { \(name) }") {
                        issues.append("Resolve the existing import for \(name).")
                    } else { imports.append(statement) }
                }
                elements.append("<\(name) \(attributes.joined(separator: " ")) />")
            }
            for path in component.assets {
                if let file = try checkout.asset(path) {
                    if !assets.contains(file) { assets.append(file) }
                } else { issues.append("Locate the asset /\(path).") }
            }
        }
        guard issues.isEmpty else { return }
        let indent = String(lines[line].prefix(while: { $0.isWhitespace })) + (fallback ? "  " : "")
        lines.replaceSubrange(line..<(fallback ? line : line + 1), with: elements.map { indent + $0 })
        let directive = lines.first?.trimmingCharacters(in: .whitespaces)
        let afterClient = directive == "\"use client\";" || directive == "'use client';"
        lines.insert(contentsOf: imports, at: afterClient ? 1 : 0)
        changes = UnifiedDiff.make(path: page, old: original, new: lines.joined(separator: "\n"))
    }

    private static func module(from page: String, to source: String) -> String {
        var base = page.split(separator: "/").dropLast()
        var destination = source.dropLast(4).split(separator: "/")[...]
        while let first = base.first, first == destination.first { base = base.dropFirst(); destination = destination.dropFirst() }
        return (base.isEmpty ? "./" : String(repeating: "../", count: base.count)) + destination.joined(separator: "/")
    }
}
