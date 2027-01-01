import Foundation
import ImageIO

/// Something a repository says about itself, and the place it says it.
public struct RepoFact: Codable, Equatable, Sendable {
    public var text: String
    /// Path and line, such as `README.md:12`.
    public var source: String
}

public struct RepoSection: Codable, Equatable, Sendable {
    public var title: String
    public var text: String
    public var source: String
}

public struct RepoDocument: Codable, Equatable, Sendable {
    public var path: String
    public var title: String
    public var opening: String
}

public struct RepoPicture: Codable, Equatable, Sendable {
    public var path: String
    public var kind: String
    public var width: Int?
    public var height: Int?
    public var bytes: Int
}

public struct RepoColor: Codable, Equatable, Sendable {
    public var hex: String
    public var uses: Int
}

/// What a website about a repository can truthfully say, with the source of each statement.
public struct RepoBrief: Codable, Equatable, Sendable {
    public var repo: String
    public var title: String
    public var version: String?
    public var license: String?
    public var summaries: [RepoFact] = []
    public var highlights: [RepoFact] = []
    public var numbers: [RepoFact] = []
    public var commands: [RepoFact] = []
    public var recentChanges: [RepoFact] = []
    public var sections: [RepoSection] = []
    public var documents: [RepoDocument] = []
    public var pictures: [RepoPicture] = []
    public var languages: [String: Int] = [:]
    public var colors: [RepoColor] = []
    public var fonts: [String] = []
}

/// Reads a checkout. It never runs anything and never reads outside the checkout.
public enum RepoBriefService {
    private static let skippedFolders: Set<String> = [
        ".git", "node_modules", ".build", "build", "target", "dist", "DerivedData", "vendor", "Pods", ".next", ".venv", "venv", "__pycache__", "fixtures"
    ]
    private static let languages: [String: String] = [
        "swift": "Swift", "ferro": "Ferro", "ts": "TypeScript", "tsx": "TypeScript", "js": "JavaScript", "jsx": "JavaScript", "py": "Python",
        "go": "Go", "rs": "Rust", "java": "Java", "kt": "Kotlin", "cs": "C#", "c": "C", "cpp": "C++", "rb": "Ruby", "php": "PHP", "css": "CSS", "html": "HTML"
    ]
    private static let maxFiles = 20_000
    private static let maxTextBytes = 512 * 1024

    public static func read(repo: String, at folder: URL) throws -> RepoBrief {
        let root = folder.resolvingSymlinksInPath().standardizedFileURL
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw StudioToolError.failed("the local copy of \(repo) is missing")
        }
        var brief = RepoBrief(repo: repo, title: repo.split(separator: "/").last.map(String.init) ?? repo)
        var markdown: [String] = []
        for (path, file, bytes) in files(in: root) {
            let kind = file.pathExtension.lowercased()
            if let language = languages[kind] { brief.languages[language, default: 0] += 1 }
            if kind == "md" { markdown.append(path) }
            if let picture = picture(path, file, kind, bytes) { brief.pictures.append(picture) }
        }
        brief.pictures.sort { rank($0) != rank($1) ? rank($0) < rank($1) : $0.path < $1.path }
        brief.pictures = Array(brief.pictures.prefix(40))

        readManifests(root, into: &brief)
        if let readme = markdown.filter({ !$0.contains("/") }).first(where: { $0.lowercased() == "readme.md" }), let text = text(root, readme) {
            readReadme(text, path: readme, into: &brief)
        }
        if let changelog = markdown.first(where: { $0.lowercased() == "changelog.md" }), let text = text(root, changelog) {
            readChangelog(text, path: changelog, into: &brief)
        }
        brief.documents = markdown.sorted { depth($0) != depth($1) ? depth($0) < depth($1) : $0 < $1 }
            .filter { isReading($0) }.prefix(30).compactMap { path in
                guard let text = text(root, path) else { return nil }
                let page = MarkdownOutline(text)
                return RepoDocument(path: path, title: page.title ?? path, opening: clip(page.opening.first?.text ?? "", 240))
            }
        if case .success(let design) = RepoDesignExtractorService.extract(repoRoot: root, repoFullName: repo) {
            brief.colors = design.colorClusters.sorted { $0.occurrences > $1.occurrences }.prefix(12).map { RepoColor(hex: $0.representativeHex, uses: $0.occurrences) }
            brief.fonts = Array(design.fontFamilies.filter { !$0.hasPrefix("var(") && !$0.contains("\\") }.prefix(6))
        }
        return brief
    }

    // MARK: - Files

    private static func files(in root: URL) -> [(path: String, file: URL, bytes: Int)] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return [] }
        var found: [(String, URL, Int)] = []
        for case let file as URL in walker {
            guard let values = try? file.resourceValues(forKeys: keys) else { continue }
            if values.isSymbolicLink == true { walker.skipDescendants(); continue }
            if values.isDirectory == true {
                if skippedFolders.contains(file.lastPathComponent) { walker.skipDescendants() }
                continue
            }
            guard values.isRegularFile == true else { continue }
            let path = file.standardizedFileURL.path
            guard path.hasPrefix(root.path + "/") else { continue }
            found.append((String(path.dropFirst(root.path.count + 1)), file, values.fileSize ?? 0))
            if found.count >= maxFiles { break }
        }
        return found
    }

    private static func text(_ root: URL, _ path: String) -> String? {
        let file = root.appendingPathComponent(path)
        guard PathValidator.isContained(child: file.resolvingSymlinksInPath(), within: root),
              let size = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int, size <= maxTextBytes,
              let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        return SecretRedactor.redact(text)
    }

    private static func depth(_ path: String) -> Int { path.split(separator: "/").count }

    /// Files for contributors and agents say how to work on the code, not what the product is.
    private static func isReading(_ path: String) -> Bool {
        let name = path.lowercased()
        let skipped = ["agents.md", "claude.md", "changelog.md", "contributing.md", "code_of_conduct.md", "security.md", "license.md", "skill.md"]
        return name != "readme.md" && !skipped.contains { name == $0 || name.hasSuffix("/" + $0) }
    }

    private static func picture(_ path: String, _ file: URL, _ kind: String, _ bytes: Int) -> RepoPicture? {
        guard ["png", "jpg", "jpeg", "webp", "avif", "gif", "svg"].contains(kind), bytes > 200 else { return nil }
        let name = path.lowercased()
        let role = ["logo", "wordmark", "icon", "screenshot", "mockup", "hero", "diagram"].first { name.contains($0) } ?? "picture"
        var width: Int?
        var height: Int?
        if kind != "svg", let source = CGImageSourceCreateWithURL(file as CFURL, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            width = properties[kCGImagePropertyPixelWidth] as? Int
            height = properties[kCGImagePropertyPixelHeight] as? Int
        }
        return RepoPicture(path: path, kind: role, width: width, height: height, bytes: bytes)
    }

    private static func rank(_ picture: RepoPicture) -> Int {
        ["logo", "wordmark", "screenshot", "hero", "mockup", "diagram", "icon"].firstIndex(of: picture.kind) ?? 7
    }

    // MARK: - Statements

    private static func readManifests(_ root: URL, into brief: inout RepoBrief) {
        if let version = text(root, "VERSION")?.trimmingCharacters(in: .whitespacesAndNewlines), !version.isEmpty, version.count < 40 { brief.version = version }
        if let text = text(root, "LICENSE") ?? text(root, "LICENSE.md"), let first = text.split(separator: "\n").first { brief.license = clip(first.trimmingCharacters(in: .whitespaces), 80) }
        for path in ["package.json", "plugin/plugin.json"] {
            guard let text = text(root, path), let manifest = ToolValue(json: text) else { continue }
            if brief.version == nil { brief.version = manifest["version"]?.textValue }
            guard let summary = manifest["description"]?.textValue, !summary.isEmpty else { continue }
            let line = (text.components(separatedBy: "\n").firstIndex { $0.contains("\"description\"") } ?? 0) + 1
            brief.summaries.append(RepoFact(text: clip(summary, 400), source: "\(path):\(line)"))
        }
        for path in ["Cargo.toml", "pyproject.toml"] {
            guard let text = text(root, path) else { continue }
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                guard let match = line.wholeMatch(of: /\s*(version|description)\s*=\s*"([^"]+)"\s*/) else { continue }
                if match.1 == "version" { if brief.version == nil { brief.version = String(match.2) } } else {
                    brief.summaries.append(RepoFact(text: clip(String(match.2), 400), source: "\(path):\(index + 1)"))
                }
            }
        }
    }

    private static func readReadme(_ text: String, path: String, into brief: inout RepoBrief) {
        let page = MarkdownOutline(text)
        if let title = page.title { brief.title = title }
        brief.summaries.insert(contentsOf: page.opening.prefix(3).map { RepoFact(text: clip($0.text, 500), source: "\(path):\($0.line)") }, at: 0)
        brief.sections = page.sections.prefix(40).map { section in
            RepoSection(title: section.title, text: clip(section.paragraphs.map(\.text).joined(separator: " "), 500), source: "\(path):\(section.line)")
        }
        let statements = page.sections.flatMap { $0.bullets + $0.paragraphs } + page.opening
        brief.highlights = page.sections.flatMap(\.bullets).filter { $0.text.count > 20 }.prefix(40).map { RepoFact(text: clip($0.text, 900), source: "\(path):\($0.line)") }
        brief.numbers = statements.sorted { $0.line < $1.line }.flatMap { statement in
            sentences(statement.text).filter(hasMeasure).map { RepoFact(text: clip($0, 900), source: "\(path):\(statement.line)") }
        }.prefix(20).map { $0 }
        brief.commands = page.code.flatMap { block in
            block.text.components(separatedBy: "\n").enumerated().compactMap { offset, line in
                let command = line.trimmingCharacters(in: .whitespaces)
                guard command.firstMatch(of: /^(\$ )?(brew|npm|npx|pnpm|yarn|pip|cargo|go|curl|git clone|docker|claude|codex|swift|ferro)\b/) != nil else { return nil }
                return RepoFact(text: clip(command, 200), source: "\(path):\(block.line + offset)")
            }
        }.prefix(12).map { $0 }
    }

    private static func readChangelog(_ text: String, path: String, into brief: inout RepoBrief) {
        let page = MarkdownOutline(text)
        guard let start = page.sections.firstIndex(where: { $0.level == 2 && $0.title.contains(/\d+\.\d+/) }) else { return }
        let end = page.sections[(start + 1)...].firstIndex { $0.level <= 2 } ?? page.sections.endIndex
        brief.recentChanges = page.sections[start..<end].flatMap(\.bullets).prefix(15).map { RepoFact(text: clip($0.text, 900), source: "\(path):\($0.line)") }
    }

    /// A count or a measurement, not a version number, date or port.
    private static func hasMeasure(_ text: String) -> Bool {
        text.firstMatch(of: /(?i)(?:^|[\s(~<>≤≥])\d[\d,.]*\s?(?:%|x\b|×|ms\b|µs\b|ns\b|kb\b|mb\b|gb\b|fps\b|seconds?\b|minutes?\b|(?:[a-z-]+ )?(?:tools|tests|operations|components|themes|platforms|languages|users|stars|lines|packages|plugins|modules|commands|targets|providers|integrations|connectors)\b)/) != nil
    }

    private static func sentences(_ text: String) -> [String] {
        text.replacing(/([.!?])\s+(?=[A-Z*`])/) { "\($0.1)\n" }.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func clip(_ text: String, _ limit: Int) -> String {
        text.count <= limit ? text : text.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }
}

/// The readable parts of a Markdown page with their line numbers.
struct MarkdownOutline {
    struct Block: Equatable { var text: String; var line: Int }
    struct Section { var title: String; var level: Int; var line: Int; var paragraphs: [Block] = []; var bullets: [Block] = [] }

    private(set) var title: String?
    /// Paragraphs before the first section.
    private(set) var opening: [Block] = []
    private(set) var sections: [Section] = []
    private(set) var code: [Block] = []

    init(_ source: String) {
        var paragraph: Block?
        var bullet: Block?
        var fence: (mark: String, block: Block)?
        var isInComment = false

        func add(_ block: Block, isBullet: Bool, to outline: inout MarkdownOutline) {
            let text = Self.plain(block.text)
            guard text.contains(where: \.isLetter) else { return }
            let clean = Block(text: text, line: block.line)
            if outline.sections.isEmpty {
                outline.opening.append(clean)
            } else if isBullet {
                outline.sections[outline.sections.count - 1].bullets.append(clean)
            } else {
                outline.sections[outline.sections.count - 1].paragraphs.append(clean)
            }
        }
        func flush(_ outline: inout MarkdownOutline) {
            if let block = paragraph { add(block, isBullet: false, to: &outline) }
            if let block = bullet { add(block, isBullet: true, to: &outline) }
            paragraph = nil
            bullet = nil
        }

        for (index, raw) in source.components(separatedBy: "\n").enumerated() {
            let number = index + 1
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                if line.hasPrefix(open.mark) { code.append(open.block); fence = nil } else {
                    fence?.block.text += (open.block.text.isEmpty ? "" : "\n") + raw
                }
                continue
            }
            if isInComment { isInComment = !line.contains("-->"); continue }
            if line.hasPrefix("<!--") { isInComment = !line.contains("-->"); continue }
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                flush(&self)
                fence = (String(line.prefix(3)), Block(text: "", line: number + 1))
            } else if let heading = line.wholeMatch(of: /(#{1,6})\s+(.+?)\s*#*/) {
                flush(&self)
                let text = Self.plain(String(heading.2))
                if heading.1.count == 1, title == nil { title = text } else { sections.append(Section(title: text, level: heading.1.count, line: number)) }
            } else if line.isEmpty || line.hasPrefix("|") || line.hasPrefix("---") {
                flush(&self)
            } else if let item = line.wholeMatch(of: /(?:[-*+]|\d+\.)\s+(.+)/) {
                flush(&self)
                // A bullet that is only a link is navigation, not a statement.
                if item.1.wholeMatch(of: /\[[^\]]+\]\([^)]*\)\.?/) == nil { bullet = Block(text: String(item.1), line: number) }
            } else if bullet != nil {
                bullet?.text += " " + line
            } else if paragraph != nil {
                paragraph?.text += " " + line
            } else {
                paragraph = Block(text: line, line: number)
            }
        }
        flush(&self)
    }

    /// The words of a line without images, links, tags and emphasis.
    static func plain(_ text: String) -> String {
        text.replacing(/\[!\[[^\]]*\]\([^)]*\)\]\([^)]*\)/, with: "")
            .replacing(/!\[[^\]]*\]\([^)]*\)/, with: "")
            .replacing(/\[([^\]]+)\]\([^)]*\)/) { String($0.1) }
            .replacing(/<\/?[A-Za-z][^>]*>/, with: "")
            .replacing(/\*\*|__|`/, with: "")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
