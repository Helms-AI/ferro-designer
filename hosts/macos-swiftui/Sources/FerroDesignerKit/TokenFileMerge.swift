import Foundation

/// One token value a sync changes in a repository's token file.
public struct TokenValueChange: Equatable, Sendable, Identifiable {
    /// The token as the file writes it, for example `--color-accent`.
    public let name: String
    /// The block that holds the declaration, for example `html[data-theme="light"]`.
    public let scope: String
    /// The value in the repository. Nil when the block has no declaration for the token.
    public let current: String?
    /// The design system's value.
    public let expected: String

    public var id: String { "\(scope)\u{0}\(name)" }

    public init(name: String, scope: String, current: String?, expected: String) {
        self.name = name
        self.scope = scope
        self.current = current
        self.expected = expected
    }
}

/// What a sync writes to a repository's token file.
public struct TokenFileSync: Equatable, Sendable {
    /// How the written file relates to the file in the repository.
    public enum Layout: String, Sendable {
        /// The repository's file, with values replaced where they stand.
        case kept
        /// The repository's file, with the system's tokens added at the end.
        case appended
        /// The repository has no file yet.
        case created
        /// The file's format has no named declarations to merge into, so the system's export replaces it.
        case replaced
    }

    public let content: String
    public let layout: Layout
    /// The declarations whose values change, in file order.
    public let changes: [TokenValueChange]
    /// Tokens the repository declares and the design system does not have. A sync keeps them.
    public let repositoryOnly: [String]
    /// Whether the written file differs from the repository's file.
    public let hasChanges: Bool

    public init(content: String, layout: Layout, changes: [TokenValueChange] = [], repositoryOnly: [String] = [], hasChanges: Bool) {
        self.content = content
        self.layout = layout
        self.changes = changes
        self.repositoryOnly = repositoryOnly
        self.hasChanges = hasChanges
    }
}

public extension TokenFileSync {
    /// One or two plain sentences that say what a sync does to the file.
    var effect: String {
        switch layout {
        case .created:
            return "The repository has no file at this path yet. The sync creates it."
        case .appended:
            return "The file has no token block yet. The design system's tokens are added at its end."
        case .replaced:
            return "This format has no named declarations to compare. The design system's export replaces the file."
        case .kept:
            guard hasChanges else { return "The file already holds the design system's values." }
            let changed = changes.filter { $0.current != nil }.count
            let added = changes.count - changed
            var parts: [String] = []
            if changed > 0 { parts.append(changed == 1 ? "1 value changes" : "\(changed) values change") }
            if added > 0 { parts.append(added == 1 ? "1 declaration is added" : "\(added) declarations are added") }
            let kept = repositoryOnly.isEmpty
                ? ""
                : ", including \(repositoryOnly.count) declaration\(repositoryOnly.count == 1 ? "" : "s") that only the repository has"
            return "\(parts.joined(separator: " and ")). The rest of the file stays as it is\(kept)."
        }
    }
}

/// Writes a design system's values into a repository's token file and keeps the file's layout.
public enum TokenFileMerge {
    /// - Parameters:
    ///   - current: The file in the repository; nil when it has none.
    ///   - canonical: The file the system exports for a repository that has none.
    public static func merge(_ designSystem: DesignSystemModel, into current: String?, path: String, canonical: String) -> TokenFileSync {
        guard let current else {
            return TokenFileSync(content: canonical, layout: .created, hasChanges: true)
        }
        switch URL(fileURLWithPath: path).pathExtension.lowercased() {
        case "css", "scss":
            return StylesheetTokenMerge(designSystem: designSystem).merge(into: current, canonical: canonical)
        default:
            let differs = current != canonical
            return TokenFileSync(content: canonical, layout: differs ? .replaced : .kept, hasChanges: differs)
        }
    }
}

public extension DesignSystemModel {
    /// What a sync writes to a repository's token file: its own file with this system's values.
    func tokenFileSync(platformTarget: String, syncPath: String, current: String?) -> TokenFileSync {
        let canonical = syncPath.isEmpty
            ? exportTarget(platformTarget)
            : expectedTokenFileContent(platformTarget: platformTarget, syncPath: syncPath)
        return TokenFileMerge.merge(self, into: current, path: syncPath, canonical: canonical)
    }

    /// What a sync writes to this repository's token file, read from its checkout.
    func tokenFileSync(for repo: LinkedRepo) -> TokenFileSync {
        tokenFileSync(platformTarget: repo.platformTarget, syncPath: repo.syncPath, current: repo.currentTokenFile())
    }
}

public extension LinkedRepo {
    /// The token file in the checkout. Nil when the repository is not cloned or has no such file.
    func currentTokenFile() -> String? {
        guard let localPath, !localPath.isEmpty, !syncPath.isEmpty else { return nil }
        let root = URL(fileURLWithPath: localPath, isDirectory: true)
        let file = root.appendingPathComponent(syncPath)
        guard PathValidator.isContained(child: file, within: root) else { return nil }
        return try? String(contentsOf: file, encoding: .utf8)
    }
}

// MARK: - Stylesheets

/// One custom property a design system defines for a stylesheet.
public struct StylesheetTokenValue: Equatable, Sendable {
    public let name: String
    /// The value in one colour mode, with references to other tokens resolved.
    public let value: String
    /// Other ways to write the same value that a file may keep.
    public let alternates: [String]
    /// The custom property this token points to, when the system defines it as a reference.
    public let reference: String?
    /// False for values a stylesheet derives from the system, such as font stacks and elevation
    /// backgrounds. A file that has them is kept in step. A file without them is complete.
    public let isToken: Bool

    public init(name: String, value: String, alternates: [String] = [], reference: String? = nil, isToken: Bool = true) {
        self.name = name
        self.value = value
        self.alternates = alternates
        self.reference = reference
        self.isToken = isToken
    }

    /// Whether a file's value is this one. Spacing does not count, nor the letter case of a hex colour.
    func accepts(_ candidate: String) -> Bool {
        ([value] + alternates).contains { Self.normalized($0) == Self.normalized(candidate) }
    }

    static func normalized(_ value: String) -> String {
        let collapsed = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let isHex = collapsed.hasPrefix("#") && collapsed.dropFirst().allSatisfy(\.isHexDigit)
        return isHex ? collapsed.lowercased() : collapsed
    }
}

public extension DesignSystemModel {
    /// The custom properties this system defines for a stylesheet, in one colour mode.
    /// Every stylesheet the app writes or checks takes its values from here.
    func cssTokenValues(lightMode: Bool) -> [StylesheetTokenValue] {
        cssTokenValues(variant: ThemeVariant(lightMode: lightMode))
    }

    /// The custom properties this system defines for a stylesheet, in one variant.
    func cssTokenValues(variant: ThemeVariant) -> [StylesheetTokenValue] {
        func cssName(_ tokenName: String) -> String { "--" + tokenName.replacingOccurrences(of: ".", with: "-") }
        func fontStack(role: String, family: String) -> String {
            let trimmed = family.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.contains(",") { return trimmed }
            let lower = trimmed.lowercased()
            if lower == "system ui" || lower == "system-ui" || lower == "sf pro" {
                return #"-apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif"#
            }
            let isMono = role.lowercased() == "mono" || lower.contains("mono") || lower.contains("code") || lower.contains("courier")
            let quoted = trimmed.contains(" ") ? "\"\(trimmed)\"" : trimmed
            if isMono { return "\(quoted), ui-monospace, SFMono-Regular, Menlo, monospace" }
            if role.lowercased() == "sans" { return #"\#(quoted), -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif"# }
            return "\(quoted), sans-serif"
        }
        /// The token a value points to in this variant, when it is written as `{token.name}`.
        func reference(of token: DesignToken) -> String? {
            let override = variantValueTables(variant)
                .compactMap { $0[token.name]?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
            let raw = override ?? token.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard raw.hasPrefix("{"), raw.hasSuffix("}") else { return nil }
            let target = String(raw.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            return tokens.contains { $0.name == target } ? cssName(target) : nil
        }

        var values: [StylesheetTokenValue] = []
        var seen = Set<String>()
        func add(_ value: StylesheetTokenValue) {
            if seen.insert(value.name).inserted { values.append(value) }
        }

        for token in tokens {
            let name = cssName(token.name)
            guard !seen.contains(name) else { continue }
            let resolved = resolvedTokenValue(named: token.name, variant: variant, fallback: token.value)
                .replacingOccurrences(of: "{", with: "")
                .replacingOccurrences(of: "}", with: "")
            if token.name.hasPrefix("font.") {
                let stack = fontStack(role: String(token.name.dropFirst("font.".count)), family: resolved)
                add(StylesheetTokenValue(name: name, value: stack, alternates: [resolved], reference: reference(of: token)))
            } else {
                add(StylesheetTokenValue(name: name, value: resolved, reference: reference(of: token)))
            }
        }

        // Font stacks are valid CSS with sensible fallbacks.
        var fonts = fontFamilies
        let fallbacks = ["display": "display", "sans": "body", "mono": "code"]
        for (role, scaleRole) in fallbacks where fonts[role] == nil {
            fonts[role] = typeScale.first { $0.role.lowercased().contains(scaleRole) }?.family
        }
        for (role, family) in fonts.sorted(by: { $0.key < $1.key }) {
            add(StylesheetTokenValue(name: "--font-\(role)", value: fontStack(role: role, family: family), isToken: false))
        }

        // Elevation follows the canvas, surface and elevated colours, so a level never shows another colour than its token.
        for level in surfaceStepColors(variant: variant) {
            add(StylesheetTokenValue(name: "--elevation-\(level.step.level)-bg", value: level.value, isToken: false))
        }
        add(StylesheetTokenValue(name: "--radius-sm", value: "4px", isToken: false))
        add(StylesheetTokenValue(name: "--space-4", value: "16px", isToken: false))
        return values
    }

    /// One rule block that declares every custom property, for example `:root { … }`.
    func cssBlock(selector: String, lightMode: Bool) -> String {
        cssBlock(selector: selector, variant: ThemeVariant(lightMode: lightMode))
    }

    func cssBlock(selector: String, variant: ThemeVariant) -> String {
        (["\(selector) {"] + cssTokenValues(variant: variant).map { "  \($0.name): \($0.value);" } + ["}"])
            .joined(separator: "\n")
    }
}

/// Merges a system's custom properties into the theme blocks of a stylesheet.
struct StylesheetTokenMerge {
    let designSystem: DesignSystemModel

    private struct Edit {
        let offset: Int
        let removed: Int
        let inserted: String
    }

    private typealias Table = [String: StylesheetTokenValue]

    /// A theme block of the file with the variant whose values it holds.
    private typealias Theme = (block: Stylesheet.Block, variant: ThemeVariant)

    func merge(into current: String, canonical: String) -> TokenFileSync {
        let sheet = Stylesheet(current)
        let tables = Dictionary(uniqueKeysWithValues: designSystem.themeVariants.map { ($0, designSystem.cssTokenValues(variant: $0)) })
        let known = Set(tables.values.joined().map(\.name))
        // A theme block the system has no values for stays as the site wrote it.
        let themes: [Theme] = sheet.blocks.compactMap { block in
            guard isTheme(block, known: known), let variant = variant(of: block.scope) else { return nil }
            return (block, variant)
        }
        guard !themes.isEmpty else {
            let separator = current.isEmpty || current.hasSuffix("\n") ? "" : "\n"
            let gap = current.isEmpty ? "" : "\n"
            return TokenFileSync(content: current + separator + gap + canonical, layout: .appended, hasChanges: true)
        }

        let lookups = tables.mapValues { values in Dictionary(values.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first }) }
        let writesLiterals = writesLiterals(themes, lookups: lookups)

        var edits: [Edit] = []
        var changes: [TokenValueChange] = []
        var repositoryOnly: [String] = []
        for (block, variant) in themes {
            let values = tables[variant] ?? []
            let table = lookups[variant] ?? [:]
            for declaration in block.declarations {
                guard let entry = table[declaration.name] else {
                    if !repositoryOnly.contains(declaration.name) { repositoryOnly.append(declaration.name) }
                    continue
                }
                let target = Self.referencedName(in: declaration.value)
                let literal = target.map { literalAfterMerge($0, in: block, table: table, depth: 1) } ?? declaration.value
                if let literal, entry.accepts(literal) { continue }
                // A reference stays a reference when the system has one for this token.
                let written = target != nil ? entry.reference.map { "var(\($0))" } ?? entry.value : entry.value
                edits.append(Edit(offset: declaration.valueRange.lowerBound, removed: declaration.valueRange.count, inserted: written))
                changes.append(TokenValueChange(name: declaration.name, scope: block.scope, current: declaration.value, expected: written))
            }

            let declared = Set(block.declarations.map(\.name))
            let missing = values.filter { $0.isToken && !declared.contains($0.name) }.map { entry in
                StylesheetTokenValue(name: entry.name, value: writesLiterals ? entry.value : entry.reference.map { "var(\($0))" } ?? entry.value)
            }
            guard !missing.isEmpty else { continue }
            edits.append(contentsOf: insertion(of: missing, into: block, in: sheet))
            changes.append(contentsOf: missing.map { TokenValueChange(name: $0.name, scope: block.scope, current: nil, expected: $0.value) })
        }

        var characters = sheet.characters
        for edit in edits.sorted(by: { $0.offset > $1.offset }) {
            characters.replaceSubrange(edit.offset..<(edit.offset + edit.removed), with: Array(edit.inserted))
        }
        let content = String(characters)
        return TokenFileSync(content: content, layout: .kept, changes: changes, repositoryOnly: repositoryOnly, hasChanges: content != current)
    }

    /// A block holds a theme when it sits at the root of the page and declares a token, or when
    /// it declares at least half of the system's tokens. Other blocks are component overrides.
    private func isTheme(_ block: Stylesheet.Block, known: Set<String>) -> Bool {
        let declared = Set(block.declarations.map(\.name)).intersection(known)
        guard !declared.isEmpty else { return false }
        if declared.count * 2 >= known.count { return true }
        let roots = [":root", "html", "body", ":host", "@theme", "[data-theme", "[data-mode", "[data-color-scheme", ".dark", ".light", ".theme"]
        return block.selector.lowercased().split(separator: ",").contains { part in
            let selector = part.trimmingCharacters(in: .whitespaces)
            return roots.contains { selector.hasPrefix($0) }
        }
    }

    /// The variant whose values a block holds, read from its selector and the rules around it.
    ///
    /// A block that names contrast holds the high-contrast variant, which sits on a dark canvas. The answer is
    /// nil when the system has no values for the block: it has no high-contrast set, or the block asks for less
    /// contrast or for a light high-contrast theme. Such a block is not the system's to write.
    private func variant(of scope: String) -> ThemeVariant? {
        let label = scope.lowercased()
        if label.contains("contrast") {
            let compact = label.filter { !$0.isWhitespace && $0 != "\"" && $0 != "'" }
            let asksForLess = [
                "contrast:less", "contrast:no-preference", "contrast=less", "contrast=low",
                "low-contrast", "lowcontrast", "less-contrast", "contrast-low", "contrast-less"
            ].contains { compact.contains($0) }
            guard designSystem.hasHighContrastColors, !asksForLess, !label.contains("light") else { return nil }
            return .highContrast
        }
        if label.contains("light") { return .light }
        if label.contains("dark") { return .dark }
        return ThemeVariant(lightMode: designSystem.isDefaultLight)
    }

    /// Whether the file spells out values where the system has references. A token added to
    /// such a file is spelled out too; elsewhere it is added as a reference.
    private func writesLiterals(_ themes: [Theme], lookups: [ThemeVariant: Table]) -> Bool {
        let references = themes.flatMap { theme in
            let table = lookups[theme.variant] ?? [:]
            return theme.block.declarations.filter { table[$0.name]?.reference != nil }
        }
        return !references.isEmpty && references.allSatisfy { Self.referencedName(in: $0.value) == nil }
    }

    /// The value a custom property holds once the merge is done, following `var()` references.
    /// Nil when the block will not declare it.
    private func literalAfterMerge(_ name: String, in block: Stylesheet.Block, table: Table, depth: Int) -> String? {
        guard depth < 8 else { return nil }
        guard let declaration = block.declarations.last(where: { $0.name == name }) else {
            // The merge adds the tokens a block lacks.
            return table[name].flatMap { $0.isToken ? $0.value : nil }
        }
        if let target = Self.referencedName(in: declaration.value) {
            return literalAfterMerge(target, in: block, table: table, depth: depth + 1)
        }
        return table[name]?.value ?? declaration.value
    }

    private static func referencedName(in value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("var("), trimmed.hasSuffix(")") else { return nil }
        let inner = trimmed.dropFirst(4).dropLast()
        let name = inner.split(separator: ",", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return name.hasPrefix("--") ? name : nil
    }

    /// Adds declarations before the closing brace, in the block's own indentation.
    private func insertion(of values: [StylesheetTokenValue], into block: Stylesheet.Block, in sheet: Stylesheet) -> [Edit] {
        let characters = sheet.characters
        var lineStart = block.closeOffset
        while lineStart > 0, characters[lineStart - 1] == " " || characters[lineStart - 1] == "\t" { lineStart -= 1 }
        let closesOwnLine = lineStart > 0 && characters[lineStart - 1] == "\n"
        let terminator = block.endsOpenStatement ? ";" : ""

        guard closesOwnLine else {
            let text = terminator + values.map { "\($0.name):\($0.value);" }.joined()
            return [Edit(offset: block.lastStatementEnd ?? block.closeOffset, removed: 0, inserted: text)]
        }
        let indent = block.declarations.last?.indent ?? (String(characters[lineStart..<block.closeOffset]) + "  ")
        var edits = [Edit(offset: lineStart, removed: 0, inserted: values.map { "\(indent)\($0.name): \($0.value);\n" }.joined())]
        if !terminator.isEmpty, let end = block.lastStatementEnd {
            edits.append(Edit(offset: end, removed: 0, inserted: terminator))
        }
        return edits
    }
}

/// The rule blocks of a stylesheet and the custom properties each one declares.
struct Stylesheet {
    struct Declaration {
        let name: String
        let value: String
        /// Offsets of the value in `characters`.
        let valueRange: Range<Int>
        /// The whitespace that starts the declaration's line.
        let indent: String
    }

    struct Block {
        /// The block's own selector or at-rule.
        let selector: String
        /// The selector with the at-rules and blocks around it, outermost first.
        let scope: String
        var declarations: [Declaration] = []
        var closeOffset = 0
        /// The offset after the last statement in the block.
        var lastStatementEnd: Int?
        /// Whether the last statement has no closing semicolon.
        var endsOpenStatement = false
    }

    let characters: [Character]
    private(set) var blocks: [Block] = []

    init(_ source: String) {
        characters = Array(source)
        var open: [Block] = []
        var statementStart = 0
        var depth = 0
        var index = 0
        let count = characters.count

        func skipped(from start: Int) -> Int? {
            let character = characters[start]
            if character == "/", start + 1 < count, characters[start + 1] == "*" {
                var end = start + 2
                while end + 1 < count, !(characters[end] == "*" && characters[end + 1] == "/") { end += 1 }
                return min(end + 2, count)
            }
            if character == "\"" || character == "'" {
                var end = start + 1
                while end < count, characters[end] != character {
                    end += characters[end] == "\\" ? 2 : 1
                }
                return min(end + 1, count)
            }
            return nil
        }

        while index < count {
            if let next = skipped(from: index) {
                // A comment before a statement is not part of it.
                if characters[index] == "/", trimmed(statementStart..<index).isEmpty { statementStart = next }
                index = next
                continue
            }
            let character = characters[index]
            if character == "(" { depth += 1 } else if character == ")" { depth = max(0, depth - 1) }
            guard depth == 0 else { index += 1; continue }

            switch character {
            case "{":
                let selector = trimmed(statementStart..<index)
                let scope = (open.map(\.selector) + [selector]).joined(separator: " ")
                open.append(Block(selector: selector, scope: scope))
                statementStart = index + 1
            case ";":
                if !open.isEmpty { record(statementStart..<index, terminated: true, in: &open[open.count - 1]) }
                statementStart = index + 1
            case "}":
                if var block = open.popLast() {
                    record(statementStart..<index, terminated: false, in: &block)
                    block.closeOffset = index
                    blocks.append(block)
                }
                statementStart = index + 1
            default:
                break
            }
            index += 1
        }
        blocks.sort { $0.closeOffset < $1.closeOffset }
    }

    private func trimmed(_ range: Range<Int>) -> String {
        String(characters[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func record(_ range: Range<Int>, terminated: Bool, in block: inout Block) {
        var start = range.lowerBound
        var end = range.upperBound
        while start < end, characters[start].isWhitespace { start += 1 }
        while end > start, characters[end - 1].isWhitespace { end -= 1 }
        guard start < end else { return }
        // After the semicolon when there is one, so text added there starts a new statement.
        block.lastStatementEnd = terminated ? range.upperBound + 1 : end
        block.endsOpenStatement = !terminated

        guard let colon = characters[start..<end].firstIndex(of: ":") else { return }
        let name = String(characters[start..<colon]).trimmingCharacters(in: .whitespaces)
        guard name.hasPrefix("--"), !name.contains(where: \.isWhitespace) else { return }
        var valueStart = colon + 1
        while valueStart < end, characters[valueStart].isWhitespace { valueStart += 1 }

        var lineStart = start
        while lineStart > 0, characters[lineStart - 1] != "\n" { lineStart -= 1 }
        let indent = String(characters[lineStart..<start].prefix { $0 == " " || $0 == "\t" })
        block.declarations.append(Declaration(
            name: name, value: String(characters[valueStart..<end]), valueRange: valueStart..<end, indent: indent
        ))
    }
}
