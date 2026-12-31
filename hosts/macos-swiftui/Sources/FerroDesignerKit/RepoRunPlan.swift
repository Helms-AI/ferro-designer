import Foundation

// MARK: - Run setting

/// The steps of a run, in the order they happen.
public enum RunStage: String, CaseIterable, Codable, Sendable, Identifiable {
    case install
    case build
    case start

    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }
}

/// Where a running app shows itself.
public enum RunSurface: String, Sendable {
    case page
    case window
}

public extension RepoRunKind {
    /// Nil when there is nothing to run.
    var surface: RunSurface? {
        switch self {
        case .webDevServer, .localHTML: return .page
        case .swiftExecutable, .ferroExecutable, .nativeApp: return .window
        case .sourceOnly: return nil
        }
    }
}

/// Why a run setting cannot be saved.
public enum RunSettingProblem: LocalizedError, Equatable, Sendable {
    case folderOutsideCheckout
    case folderMissing(String)
    case startMissing
    case pageNotLocal
    case pageFileMissing(String)

    public var errorDescription: String? {
        switch self {
        case .folderOutsideCheckout:
            return "The folder must be inside the repository."
        case .folderMissing(let name):
            return "The repository has no folder “\(name)”."
        case .startMissing:
            return "Enter the command that starts the app."
        case .pageNotLocal:
            return "The page must be on this Mac, such as http://localhost:3000."
        case .pageFileMissing(let name):
            return name.isEmpty
                ? "Enter the page file to preview, such as index.html."
                : "The folder has no page file “\(name)”."
        }
    }
}

/// How App Designer runs one repository. Detection fills it in; the person can change it,
/// and the changed setting is saved with the linked repository.
public struct RepoRunSetting: Codable, Equatable, Sendable {
    public var kind: RepoRunKind
    /// Relative to the checkout. Empty means the repository root.
    public var folder: String
    public var install: String
    public var build: String
    public var start: String
    /// A local address for a web app, or a file in the folder for a static page.
    /// Empty means the address is read from the app's output.
    public var page: String

    public init(
        kind: RepoRunKind,
        folder: String = "",
        install: String = "",
        build: String = "",
        start: String = "",
        page: String = ""
    ) {
        self.kind = kind
        self.folder = folder
        self.install = install
        self.build = build
        self.start = start
        self.page = page
    }

    public func command(for stage: RunStage) -> String {
        switch stage {
        case .install: return install
        case .build: return build
        case .start: return start
        }
    }

    /// The setting with tidy fields, or the first problem that stops it from running in `checkout`.
    public func validated(in checkout: URL) throws -> RepoRunSetting {
        var tidy = self
        tidy.folder = folder.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        tidy.install = install.trimmingCharacters(in: .whitespacesAndNewlines)
        tidy.build = build.trimmingCharacters(in: .whitespacesAndNewlines)
        tidy.start = start.trimmingCharacters(in: .whitespacesAndNewlines)
        tidy.page = page.trimmingCharacters(in: .whitespacesAndNewlines)

        let root = checkout.resolvingSymlinksInPath().standardizedFileURL
        let directory = tidy.folder.isEmpty
            ? root
            : root.appendingPathComponent(tidy.folder, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL
        guard Self.contains(root, directory) else { throw RunSettingProblem.folderOutsideCheckout }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw RunSettingProblem.folderMissing(tidy.folder)
        }

        switch kind {
        case .localHTML:
            tidy.install = ""
            tidy.build = ""
            tidy.start = ""
            let file = directory.appendingPathComponent(tidy.page).resolvingSymlinksInPath().standardizedFileURL
            var pageIsDirectory: ObjCBool = false
            guard !tidy.page.isEmpty, !tidy.page.split(separator: "/").contains(".."), Self.contains(directory, file),
                  FileManager.default.fileExists(atPath: file.path, isDirectory: &pageIsDirectory), !pageIsDirectory.boolValue else {
                throw RunSettingProblem.pageFileMissing(tidy.page)
            }
        case .webDevServer:
            guard !tidy.start.isEmpty else { throw RunSettingProblem.startMissing }
            if !tidy.page.isEmpty {
                guard let url = URL(string: tidy.page), !url.isFileURL, LocalPreviewURLPolicy.allows(url) else {
                    throw RunSettingProblem.pageNotLocal
                }
            }
        case .swiftExecutable, .ferroExecutable, .nativeApp, .sourceOnly:
            guard !tidy.start.isEmpty else { throw RunSettingProblem.startMissing }
            tidy.page = ""
        }
        return tidy
    }

    private static func contains(_ parent: URL, _ child: URL) -> Bool {
        child.path == parent.path || child.path.hasPrefix(parent.path.hasSuffix("/") ? parent.path : parent.path + "/")
    }
}

// MARK: - Run plan

/// A run setting bound to one checkout on this Mac.
public struct RepoRunPlan: Equatable, Sendable, Identifiable {
    public let setting: RepoRunSetting
    public let checkoutURL: URL
    /// True when the person saved this setting; false when detection chose it.
    public let isSaved: Bool

    public init(setting: RepoRunSetting, checkoutURL: URL, isSaved: Bool) {
        self.setting = setting
        self.checkoutURL = checkoutURL
        self.isSaved = isSaved
    }

    public var id: String { "\(setting.kind.rawValue)|\(setting.folder)|\(setting.start)|\(setting.page)" }
    public var kind: RepoRunKind { setting.kind }

    public var workingDirectory: URL {
        setting.folder.isEmpty ? checkoutURL : checkoutURL.appendingPathComponent(setting.folder, isDirectory: true)
    }

    /// The file a static page opens.
    public var entryFileURL: URL? {
        guard kind == .localHTML, !setting.page.isEmpty else { return nil }
        return workingDirectory.appendingPathComponent(setting.page)
    }

    /// The address to open once it answers, when the setting names one.
    public var fixedPageURL: URL? {
        guard kind == .webDevServer, !setting.page.isEmpty else { return nil }
        return URL(string: setting.page)
    }

    /// The stages that have a command, in run order.
    public var stages: [RunStage] {
        guard kind != .localHTML, kind != .sourceOnly else { return [] }
        return RunStage.allCases.filter { !setting.command(for: $0).isEmpty }
    }

    public var displayCommand: String {
        switch kind {
        case .localHTML: return "Preview \(setting.page)"
        case .sourceOnly: return "Source only (no runnable target detected)"
        default: return setting.start
        }
    }

    public var folderLabel: String {
        setting.folder.isEmpty ? "the repository root" : "\(setting.folder)/"
    }

    /// One line that tells this plan apart from the repository's other candidates.
    public var title: String {
        setting.folder.isEmpty ? displayCommand : "\(displayCommand) · \(setting.folder)/"
    }

    /// The folder an install leaves behind. While it exists, the install step is skipped.
    /// Only the common JavaScript package managers leave such a folder.
    public var installMarker: String? {
        let tool = setting.install.split(separator: " ").first.map(String.init) ?? ""
        return ["npm", "pnpm", "yarn", "bun"].contains(tool) ? "node_modules" : nil
    }

    /// The install marker, when it is present in the run folder or a folder above it.
    public func satisfiedInstallMarker(fileManager: FileManager = .default) -> String? {
        guard let marker = installMarker else { return nil }
        let root = checkoutURL.standardizedFileURL.path
        var directory = workingDirectory.standardizedFileURL
        while true {
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: directory.appendingPathComponent(marker).path, isDirectory: &isDirectory), isDirectory.boolValue {
                return marker
            }
            guard directory.path != root, directory.path.hasPrefix(root), directory.path != "/" else { return nil }
            directory = directory.deletingLastPathComponent()
        }
    }

    /// The process for one stage. The command runs in a login shell, so it finds the same
    /// tools as it does in Terminal.
    public func process(for stage: RunStage, environment: [String: String]) -> DetectedRunCommand {
        let command = setting.command(for: stage)
        return DetectedRunCommand(
            kind: kind,
            executable: "/bin/zsh",
            args: ["-lc", command],
            displayCommand: command,
            workingDirectory: workingDirectory,
            environment: environment
        )
    }
}

// MARK: - Process environment and output

/// The environment changes for a run.
public enum RunEnvironment {
    /// An app opened from Finder has a short `PATH`. These folders hold the usual developer tools.
    private static func toolFolders(home: String) -> [String] {
        [
            "/opt/homebrew/bin", "/usr/local/bin",
            "\(home)/.bun/bin", "\(home)/.volta/bin", "\(home)/.local/bin", "\(home)/Library/pnpm"
        ]
    }

    public static func make(
        base: [String: String] = ProcessInfo.processInfo.environment,
        folderExists: (String) -> Bool = { path in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        },
        nodeVersions: (String) -> [String] = { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] }
    ) -> [String: String] {
        let home = base["HOME"] ?? NSHomeDirectory()
        var folders = (base["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin").split(separator: ":").map(String.init)
        var extra = toolFolders(home: home)
        let nvm = "\(home)/.nvm/versions/node"
        if let newest = nodeVersions(nvm).filter({ $0.hasPrefix("v") }).max(by: { $0.compare($1, options: .numeric) == .orderedAscending }) {
            extra.append("\(nvm)/\(newest)/bin")
        }
        for folder in extra where !folders.contains(folder) && folderExists(folder) {
            folders.append(folder)
        }
        return [
            "PATH": folders.joined(separator: ":"),
            // A dev server must not open the person's browser; the page shows in App Designer.
            "BROWSER": "none",
            "NO_COLOR": "1",
            "FORCE_COLOR": "0"
        ]
    }
}

public enum RunLog {
    private static let escapeCodes = try! NSRegularExpression(
        pattern: "\u{1B}(?:\\[[0-9;?]*[ -/]*[@-~]|\\][^\u{07}\u{1B}]*(?:\u{07}|\u{1B}\\\\)|[@-Z\\\\-_])")

    /// A log line without terminal color codes. A line redrawn in place keeps its last state.
    public static func clean(_ line: String) -> String {
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        var text = escapeCodes.stringByReplacingMatches(in: line, range: range, withTemplate: "")
        while text.hasSuffix("\r") { text.removeLast() }
        if let redraw = text.lastIndex(of: "\r") {
            text = String(text[text.index(after: redraw)...])
        }
        return text
    }
}

// MARK: - Viewport

/// How a viewport width fits the pane: the frame to give the page and the zoom that makes
/// the page lay out at the full viewport width inside that frame.
public struct PreviewViewportFit: Equatable, Sendable {
    public let frameWidth: CGFloat
    public let zoom: CGFloat

    public init(frameWidth: CGFloat, zoom: CGFloat) {
        self.frameWidth = frameWidth
        self.zoom = zoom
    }

    /// The width the page lays out at.
    public var pageWidth: CGFloat { frameWidth / zoom }

    public func label(for viewport: CritiqueViewport) -> String {
        zoom >= 0.995 ? viewport.label : "\(viewport.label) at \(Int((zoom * 100).rounded()))%"
    }
}

public extension CritiqueViewport {
    func fit(availableWidth: CGFloat) -> PreviewViewportFit {
        let target = CGFloat(widthPx)
        guard availableWidth < target else { return PreviewViewportFit(frameWidth: target, zoom: 1) }
        let zoom = max(0.1, availableWidth / target)
        return PreviewViewportFit(frameWidth: target * zoom, zoom: zoom)
    }
}
