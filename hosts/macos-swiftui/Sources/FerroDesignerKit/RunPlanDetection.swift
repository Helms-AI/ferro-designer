import Foundation

/// Finds what a checkout can run. It reads file names, `package.json` and `Package.swift`;
/// it never runs anything.
public extension LiveRepoCommandDetector {
    /// The best candidate, or a source-only plan when the checkout has nothing to run.
    static func detect(repoURL: URL, platformTarget: String?) -> RepoRunPlan {
        candidates(repoURL: repoURL, platformTarget: platformTarget).first
            ?? RepoRunPlan(setting: RepoRunSetting(kind: .sourceOnly), checkoutURL: checkout(repoURL), isSaved: false)
    }

    /// Every way to run the checkout, best first. The search covers the root and two folder levels.
    static func candidates(repoURL: URL, platformTarget: String?) -> [RepoRunPlan] {
        let root = checkout(repoURL)
        var ranked: [RankedSetting] = []
        for folder in RunFolderSearch.folders(under: root) {
            ranked += RunFolderReader(root: root, folder: folder).settings()
        }
        let platform = platformTarget ?? ""
        return ranked
            .map { item in (item.setting, item.score + RunRanking.score(item.setting, platform: platform)) }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                if lhs.0.folder != rhs.0.folder { return lhs.0.folder < rhs.0.folder }
                return lhs.0.start < rhs.0.start
            }
            .prefix(12)
            .map { RepoRunPlan(setting: $0.0, checkoutURL: root, isSaved: false) }
    }

    private static func checkout(_ url: URL) -> URL {
        url.resolvingSymlinksInPath().standardizedFileURL
    }
}

/// A candidate with the points its own folder gives it.
private struct RankedSetting {
    let setting: RepoRunSetting
    let score: Int
}

// MARK: - Folders

private enum RunFolderSearch {
    static let maxDepth = 2

    /// Dependencies, build output and sample code. An app in one of these is not the repository's app.
    private static let skipped: Set<String> = [
        "node_modules", "dist", "build", "out", "target", "coverage", "vendor", "Pods", "DerivedData", "Carthage",
        "templates", "template", "examples", "example", "fixtures", "test", "tests", "__tests__", "__snapshots__",
        "tmp", "temp"
    ]
    private static let bundleExtensions: Set<String> = [
        "xcodeproj", "xcworkspace", "app", "framework", "bundle", "xcassets", "lproj", "playground"
    ]

    /// Folder paths relative to the root, the root itself first as "".
    static func folders(under root: URL) -> [String] {
        var found = [""]
        var level = [""]
        for _ in 0..<maxDepth {
            var next: [String] = []
            for parent in level {
                let directory = parent.isEmpty ? root : root.appendingPathComponent(parent, isDirectory: true)
                let names = ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
                for name in names where !name.hasPrefix(".") && !skipped.contains(name) {
                    guard !bundleExtensions.contains((name as NSString).pathExtension.lowercased()) else { continue }
                    var isDirectory: ObjCBool = false
                    let path = directory.appendingPathComponent(name).path
                    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
                    next.append(parent.isEmpty ? name : "\(parent)/\(name)")
                }
            }
            found += next
            level = next
        }
        return found
    }
}

// MARK: - One folder

private struct RunFolderReader {
    let root: URL
    let folder: String

    private var directory: URL {
        folder.isEmpty ? root : root.appendingPathComponent(folder, isDirectory: true)
    }

    private func has(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path)
    }

    func settings() -> [RankedSetting] {
        var found = webSettings()
        if found.isEmpty, has("index.html") {
            found.append(RankedSetting(setting: RepoRunSetting(kind: .localHTML, folder: folder, page: "index.html"), score: 0))
        }
        found += swiftSettings()
        found += xcodeSettings()
        if has("workspace.ferro") {
            found.append(RankedSetting(setting: RepoRunSetting(kind: .ferroExecutable, folder: folder, start: "ferro run"), score: 0))
        }
        return found
    }

    // MARK: Web

    private func webSettings() -> [RankedSetting] {
        guard let package = PackageManifest(at: directory.appendingPathComponent("package.json")) else { return [] }
        let manager = packageManager(own: package)
        return package.runScripts().map { script in
            let build = script.name == "preview" && package.scripts["build"] != nil ? "\(manager) run build" : ""
            let setting = RepoRunSetting(
                kind: .webDevServer, folder: folder, install: "\(manager) install", build: build, start: "\(manager) run \(script.name)")
            return RankedSetting(setting: setting, score: script.score)
        }
    }

    /// The lockfile nearest to the folder decides; a workspace keeps one lockfile in its root.
    private func packageManager(own: PackageManifest) -> String {
        let lockfiles: [(name: String, manager: String)] = [
            ("pnpm-lock.yaml", "pnpm"), ("yarn.lock", "yarn"), ("bun.lock", "bun"), ("bun.lockb", "bun"), ("package-lock.json", "npm")
        ]
        var current = directory
        while true {
            for lockfile in lockfiles where FileManager.default.fileExists(atPath: current.appendingPathComponent(lockfile.name).path) {
                return lockfile.manager
            }
            guard current.path != root.path, current.path.hasPrefix(root.path) else { break }
            current = current.deletingLastPathComponent()
        }
        let declared = own.packageManager ?? PackageManifest(at: root.appendingPathComponent("package.json"))?.packageManager
        return declared ?? "npm"
    }

    // MARK: Swift

    private func swiftSettings() -> [RankedSetting] {
        guard let manifest = try? String(contentsOf: directory.appendingPathComponent("Package.swift"), encoding: .utf8) else { return [] }
        let products = Self.names(in: manifest, after: #"\.executable\(\s*name:\s*""#)
        let executables = products.isEmpty ? Self.names(in: manifest, after: #"\.executableTarget\(\s*name:\s*""#) : products
        let package = Self.names(in: manifest, after: #"Package\(\s*name:\s*""#).first
        return executables.prefix(4).enumerated().map { index, name in
            let setting = RepoRunSetting(
                kind: .swiftExecutable, folder: folder, build: "swift build --product \(name)", start: "swift run --skip-build \(name)")
            // The executable named after the package is its app. A command-line tool comes after it.
            var score = -index
            if name == package { score += 3 }
            if name.lowercased().hasSuffix("cli") || name.lowercased().hasSuffix("tool") || name.contains("-") { score -= 3 }
            return RankedSetting(setting: setting, score: score)
        }
    }

    private static func names(in manifest: String, after pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern + #"([A-Za-z0-9_.-]+)""#, options: [.dotMatchesLineSeparators]) else { return [] }
        let range = NSRange(manifest.startIndex..<manifest.endIndex, in: manifest)
        var names: [String] = []
        for match in regex.matches(in: manifest, range: range) {
            guard let nameRange = Range(match.range(at: 1), in: manifest) else { continue }
            let name = String(manifest[nameRange])
            if !names.contains(name) { names.append(name) }
        }
        return names
    }

    // MARK: Xcode

    private func xcodeSettings() -> [RankedSetting] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
        let container = names.first { $0.hasSuffix(".xcworkspace") } ?? names.first { $0.hasSuffix(".xcodeproj") }
        guard let container else { return [] }
        let scheme = (container as NSString).deletingPathExtension
        let flag = container.hasSuffix(".xcworkspace") ? "-workspace" : "-project"
        let products = ".build/app-designer"
        let setting = RepoRunSetting(
            kind: .nativeApp,
            folder: folder,
            build: "xcodebuild \(flag) \(ShellWord.quote(container)) -scheme \(ShellWord.quote(scheme)) -configuration Debug -derivedDataPath \(products) build",
            start: ShellWord.quote("\(products)/Build/Products/Debug/\(scheme).app/Contents/MacOS/\(scheme)"))
        return [RankedSetting(setting: setting, score: 0)]
    }
}

// MARK: - package.json

private struct PackageManifest {
    struct RunScript {
        let name: String
        let score: Int
    }

    let scripts: [String: String]
    let packageManager: String?

    private static let verbs: [(name: String, score: Int)] = [("dev", 6), ("start", 4), ("serve", 3), ("preview", 2)]
    private static let appParts: Set<String> = ["web", "site", "app", "client", "frontend", "ui", "docs", "studio"]
    private static let otherParts: Set<String> = [
        "worker", "server", "api", "backend", "check", "test", "lint", "build", "db", "mock", "claude", "codex", "antigravity"
    ]

    init?(at url: URL) {
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        scripts = (object["scripts"] as? [String: String] ?? [:]).filter { name, command in
            !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && Self.isPlainName(name)
        }
        let declared = (object["packageManager"] as? String)?.split(separator: "@").first.map(String.init)
        packageManager = declared.flatMap { ["npm", "pnpm", "yarn", "bun"].contains($0) ? $0 : nil }
    }

    /// The name goes into a shell command, so it may hold only what a script name needs.
    private static func isPlainName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, CharacterSet.alphanumerics.contains(first), first.isASCII else { return false }
        return name.unicodeScalars.allSatisfy { scalar in
            scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || ":_.-".unicodeScalars.contains(scalar))
        }
    }

    /// The script that starts the app. A plain `dev`, `start`, `serve` or `preview` is the one;
    /// without it, scripts named for one part (`dev:web`, `site:dev`) are all offered.
    func runScripts() -> [RunScript] {
        for verb in Self.verbs where scripts[verb.name] != nil {
            return [RunScript(name: verb.name, score: verb.score)]
        }
        var found: [RunScript] = []
        for name in scripts.keys.sorted() {
            let parts = name.split(whereSeparator: { ":_-".contains($0) }).map { $0.lowercased() }
            guard parts.count > 1, let first = parts.first, let last = parts.last else { continue }
            guard let verb = Self.verbs.first(where: { $0.name == first || $0.name == last }) else { continue }
            var score = verb.score - 3
            if parts.contains(where: Self.appParts.contains) { score += 2 }
            if parts.contains(where: Self.otherParts.contains) { score -= 2 }
            found.append(RunScript(name: name, score: score))
        }
        return Array(found.sorted { $0.score != $1.score ? $0.score > $1.score : $0.name < $1.name }.prefix(4))
    }
}

// MARK: - Ranking

private enum RunRanking {
    private static let appFolders: Set<String> = [
        "site", "web", "app", "apps", "website", "ui", "frontend", "client", "hosts", "mac", "macos", "macos-swiftui", "desktop"
    ]
    private static let sideFolders: Set<String> = [
        "mockups", "mockup", "design", "docs", "doc", "public", "static", "showcase", "demo", "demos", "poc", "sandbox",
        "playground", "tools", "scripts", "editors", "plugins", "packages", "deps"
    ]

    static func score(_ setting: RepoRunSetting, platform: String) -> Int {
        var score: Int
        switch setting.kind {
        case .webDevServer: score = 50
        case .swiftExecutable, .nativeApp: score = 45
        case .ferroExecutable: score = 30
        case .localHTML: score = 20
        case .sourceOnly: score = 0
        }
        let parts = setting.folder.split(separator: "/").map(String.init)
        score -= 8 * parts.count
        if parts.contains(where: appFolders.contains) { score += 4 }
        if parts.contains(where: sideFolders.contains) { score -= 10 }
        return score + affinity(setting.kind, platform: platform)
    }

    /// The repository's platform says which kind of app the person means.
    private static func affinity(_ kind: RepoRunKind, platform: String) -> Int {
        switch (platform, kind) {
        case ("web-react", .webDevServer), ("web-react", .localHTML), ("tailwind-v4", .webDevServer), ("tailwind-v4", .localHTML):
            return 40
        case ("macos-swiftui", .swiftExecutable), ("macos-swiftui", .nativeApp), ("ios-android", .nativeApp), ("ferro-ui", .ferroExecutable):
            return 40
        case ("macos-swiftui", .ferroExecutable), ("ferro-ui", .swiftExecutable), ("ferro-ui", .nativeApp):
            return 20
        default:
            return 0
        }
    }
}

/// Quotes one word for the shell when it holds more than plain path characters.
enum ShellWord {
    static func quote(_ word: String) -> String {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_./-")
        guard word.isEmpty || !word.unicodeScalars.allSatisfy(plain.contains) else { return word }
        return "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
