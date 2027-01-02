import Foundation

/// What the assistant may change while it works on how an application looks.
public struct AssistantDesignScope: Equatable, Sendable {
    /// The design system that takes every design change.
    public let systemID: String
    public let systemName: String
    /// The repository on screen. The assistant reads it and does not change it.
    public let repositoryName: String
    public let repositoryPath: String?
    /// The page the running app shows, such as "/pricing". Nil while the app does not run,
    /// and when the page did not say.
    public let page: String?
    /// The width the running page is laid out at, in pixels. Nil while the app does not run.
    public let viewportWidth: Int?

    public init(
        systemID: String, systemName: String, repositoryName: String, repositoryPath: String?,
        page: String? = nil, viewportWidth: Int? = nil
    ) {
        self.systemID = systemID
        self.systemName = systemName
        self.repositoryName = repositoryName
        self.repositoryPath = repositoryPath
        self.page = page
        self.viewportWidth = viewportWidth
    }

    /// The lines that tell the model where design changes go.
    var instruction: String {
        var lines = [
            "Design scope: change how \(repositoryName) looks only through the design system \(systemName) (\(systemID)).",
            "The design-system tools act on \(systemName) unless you name another system. The After side of the page shows each change at once.",
            "To follow a known brand, find its file with design_md_library and apply it with design_md_apply.",
            "To add something to the page, save it as a component with ds_upsert_component (markup, styles, properties), then put it on the page with app_component_place.",
            "A component's root element has the class fd- plus its name in kebab-case (QuoteBand gives fd-quote-band), and every selector in its styles starts with that class.",
            "Text that differs from one use to the next is a property: {{name}} in the markup, listed in properties with an example.",
            "To turn a part of the page into a component, call app_component_from_element with a name and the element's selector. "
                + "It keeps the site's markup and styles and takes each colour from a token. Tell the person what its notes say.",
            "app_site_components lists the site's own components by tier and says where this page shows each. "
                + "To make one a component of the design system, call app_component_from_element with its name, its tier and its anchor.",
            "A placed component shows on the After side only. The repository does not change.",
            "It belongs to the page on show when it is placed. Pass every_page=true to show it on every page of the site.",
            "The repository gets the components through a pull request: project_sync_components writes them as code in its own stack, "
                + "once the person agrees. project_component_source shows what it would write.",
            "Give each component its tier of atomic design: atom, molecule, organism, template or page. "
                + "In a site that has a folder for each tier, the component's code goes in the folder of its tier. "
                + "project_site_components lists what the site already has.",
            "ds_storybook lists every component that has markup, by tier; pass html=false for the list alone. "
                + "The person sees the same page under Storybook in the Components tab."
        ]
        lines.append(pageLine)
        lines += Self.orderOfWork
        if let repositoryPath {
            lines.append("Do not create, edit or delete files in \(repositoryPath). Read them when you need to.")
        }
        return lines.joined(separator: "\n")
    }

    /// Which page the work is about, or that there is none to look at yet.
    private var pageLine: String {
        guard let viewportWidth else {
            return "The app does not run. Start it with app_preview_start before you look at a page."
        }
        guard let page else { return "The app runs, laid out \(viewportWidth) px wide." }
        return "The page on show is \(page), laid out \(viewportWidth) px wide."
    }

    /// The steps of a design run, so that a short request such as "design this page" gives
    /// the same careful work each time: look, say, build, place, check, report.
    private static let orderOfWork = [
        "When the person asks you to design or improve the page, work in this order:",
        "1. Look first: app_snapshot for the picture, app_dom_probe for the elements and their selectors, "
            + "ds_get for the tokens and components you have.",
        "2. Say what the page lacks or where it is weak, in at most three changes, before you build anything.",
        "3. Reuse a component of the design system when one fits. Add one with ds_upsert_component when none does. "
            + "Its styles use the system's tokens as CSS variables (color.accent is var(--color-accent)), never a raw colour.",
        "4. Place each one with app_component_place. Then call app_component_placements: "
            + "fix or remove a placement whose anchor finds nothing.",
        "5. Look again: app_snapshot, and compare with the first picture. Correct what looks wrong.",
        "6. End with what you added, where it is, and what the person should look at. "
            + "Offer project_sync_components to put the components into the repository, and do not call it unasked."
    ]
}

public extension StudioStore {
    /// Set while App Designer shows a repository of the active project. The assistant then changes
    /// the look of that application through the project's design system and leaves the repository alone.
    var assistantDesignScope: AssistantDesignScope? {
        guard screen == .appDesigner, let repo = appPreviewRepo, let system = projectDesignSystem else { return nil }
        let isRunning = liveRepoURL != nil
        return AssistantDesignScope(
            systemID: system.id, systemName: system.name, repositoryName: repo.fullName, repositoryPath: repo.localPath,
            page: isRunning ? appDesigner.previewReport?.page : nil,
            viewportWidth: isRunning ? appDesigner.viewport.widthPx : nil
        )
    }

    /// The design system the assistant works on: the project's inside a design scope, the open one elsewhere.
    var assistantDesignSystem: DesignSystemModel? {
        guard let scope = assistantDesignScope else { return activeDesignSystem }
        return designSystems.first { $0.id == scope.systemID } ?? activeDesignSystem
    }
}

/// How a command-line harness is started: its permission arguments and the folder it runs in.
struct AssistantHarnessLaunch: Equatable, Sendable {
    let arguments: [String]
    let workingDirectory: URL?
}

/// The permission arguments of each harness for an access mode and a design scope.
enum AssistantHarnessAccess {
    static func claude(for context: AssistantContext) -> AssistantHarnessLaunch {
        if let budget = context.draftBudget {
            var flags = ["--tools", "", "--strict-mcp-config"]
            if let cap = budget.maxSpendUSD { flags += ["--max-budget-usd", String(cap)] }
            return AssistantHarnessLaunch(arguments: flags, workingDirectory: nil)
        }
        switch context.accessMode {
        case .unrestricted:
            return AssistantHarnessLaunch(arguments: ["--dangerously-skip-permissions"] + claudeEditBan(context), workingDirectory: context.workingDirectory)
        case .workspace:
            // Without this, a harness that cannot ask the person refuses every call to a design source.
            let sources = context.designSources.isEmpty ? [] : ["--allowedTools"] + context.designSources.map { "mcp__\($0.serverName)" }
            return AssistantHarnessLaunch(
                arguments: ["--permission-mode", "acceptEdits"] + sources + claudeEditBan(context), workingDirectory: context.workingDirectory
            )
        case .readOnly:
            // Without the last flag the model sees the person's own MCP servers, calls those, and is refused.
            return AssistantHarnessLaunch(arguments: ["--tools", "", "--strict-mcp-config"], workingDirectory: nil)
        }
    }

    static func codex(for context: AssistantContext) -> AssistantHarnessLaunch {
        if context.draftBudget != nil {
            let tools = ["shell_tool", "apps", "plugins", "computer_use", "image_generation"]
            let flags = ["-s", "read-only", "--ignore-user-config", "--no-subagents", "--web-search", "disabled"]
            return AssistantHarnessLaunch(
                arguments: flags + tools.flatMap { ["--disable", $0] }, workingDirectory: nil)
        }
        // In a design scope the model reads the repository and changes nothing in it.
        if context.designScope?.repositoryPath != nil, context.accessMode != .readOnly {
            return AssistantHarnessLaunch(arguments: ["-s", "read-only"], workingDirectory: context.workingDirectory)
        }
        switch context.accessMode {
        case .unrestricted:
            return AssistantHarnessLaunch(arguments: ["--dangerously-bypass-approvals-and-sandbox"], workingDirectory: context.workingDirectory)
        case .workspace:
            return AssistantHarnessLaunch(arguments: ["-s", "workspace-write"], workingDirectory: context.workingDirectory)
        case .readOnly:
            return AssistantHarnessLaunch(arguments: ["-s", "read-only"], workingDirectory: nil)
        }
    }

    /// A rule that stops the file-editing tools inside the repository of the design scope.
    /// It holds even when all other permission checks are skipped.
    private static func claudeEditBan(_ context: AssistantContext) -> [String] {
        guard let path = context.designScope?.repositoryPath, path.hasPrefix("/") else { return [] }
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        let folders = (resolved == path ? [path] : [path, resolved]).filter { !$0.contains("(") && !$0.contains(")") }
        return folders.isEmpty ? [] : ["--disallowedTools"] + folders.map { "Edit(/\($0)/**)" }
    }
}

/// The uncommitted changes of a checkout at one moment.
struct RepositoryChanges: Equatable, Sendable {
    /// Each changed path with its status and its count of added and deleted lines.
    private let marks: [String: String]

    init(status: String, numstat: String) {
        var marks: [String: String] = [:]
        for line in status.split(separator: "\n") where line.count > 3 {
            marks[Self.path(String(line.dropFirst(3))), default: ""] += String(line.prefix(2))
        }
        for line in numstat.split(separator: "\n") {
            let fields = line.split(separator: "\t", maxSplits: 2).map(String.init)
            guard fields.count == 3 else { continue }
            marks[Self.path(fields[2]), default: ""] += " +\(fields[0]) -\(fields[1])"
        }
        self.marks = marks
    }

    /// Paths that are changed now and were not changed, or were changed differently, before.
    func files(changedSince earlier: RepositoryChanges) -> [String] {
        marks.filter { earlier.marks[$0.key] != $0.value }.keys.sorted()
    }

    /// Reads the changes of a checkout, or nil when the folder is not one or Git is missing.
    static func read(at path: String, runner: any ProcessRunning) async -> RepositoryChanges? {
        guard let git = runner.resolveExecutable("git") else { return nil }
        let status = await runner.run(executable: git, args: ["-C", path, "status", "--porcelain"], stdinData: nil, cwd: nil, timeoutSeconds: 15)
        guard status.exitCode == 0 else { return nil }
        let numstat = await runner.run(executable: git, args: ["-C", path, "diff", "HEAD", "--numstat"], stdinData: nil, cwd: nil, timeoutSeconds: 15)
        return RepositoryChanges(status: status.stdout, numstat: numstat.exitCode == 0 ? numstat.stdout : "")
    }

    /// The new path of a rename, without the quotes Git puts around unusual names.
    private static func path(_ raw: String) -> String {
        let name = raw.components(separatedBy: " -> ").last ?? raw
        return name.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }
}

extension AssistantDesignScope {
    /// What to tell the person when a turn changed files in the repository after all.
    func notice(forChanged files: [String]) -> String {
        let shown = files.prefix(6).joined(separator: ", ")
        let rest = files.count > 6 ? " and \(files.count - 6) more" : ""
        let one = files.count == 1
        return "This turn changed \(files.count) file\(one ? "" : "s") in \(repositoryName): \(shown)\(rest). "
            + "In App Designer the assistant should change only the design system \(systemName). "
            + "Review \(one ? "this file" : "these files") in the repository before you keep \(one ? "it" : "them")."
    }
}
