import Foundation

/// The rendered page in App Designer. The app registers its web view; tests register a fake.
@MainActor
public protocol AppPreviewSurface: AnyObject {
    /// True once the current page has finished loading.
    var isPageLoaded: Bool { get }
    var renderedSize: CGSize? { get }
    /// Runs a script that returns a string.
    func evaluate(_ script: String) async throws -> String
    func capturePNG() async -> Data?
}

public enum AppInspectorTab: String, CaseIterable, Identifiable, Sendable {
    case drift
    case critique
    case inspect
    case components

    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }
}

/// App Designer view state, shared by the screen and the tools.
@MainActor
@Observable
public final class AppDesignerState {
    public var viewport: CritiqueViewport = .desktop1440
    public var isInspectorOpen = true
    public var inspectorTab: AppInspectorTab = .drift
    public var showsCritiquePins = true
    public var selectedAnnotationID: String?
    /// The panel in front while the inspector shares the Assistant's dock.
    public var dockPanel: DockPanel = .assistant
    /// Why the last critique the person started did not run.
    public var critiqueError: String?
    public var overrideDraft = TokenOverrideDraft()
    /// The side of the comparison on the page: the site as it runs, or with the project's design system.
    public var previewSide: DesignPreviewSide = .after
    /// What the page reported the last time a side was shown.
    public var previewReport: DesignPreviewReport?
    /// Why the chosen side could not be shown.
    public var previewError: String?
    /// The site's own components and where the page on show has each, as last read. Nil before
    /// the page is read, on another page, and for a site without tier folders.
    public var siteComponents: SitePageComponents?
    @ObservationIgnored public weak var surface: (any AppPreviewSurface)?
    /// The off-screen page that tools look at and use.
    @ObservationIgnored public var stage: any PageStaging = WebPageStage()
    /// Seconds a tool waits for the page to appear and load.
    @ObservationIgnored var surfaceTimeout: TimeInterval = 10

    public init() {}

    /// Selects a tab and opens the inspector's own pane. In a shared dock the Assistant stays
    /// in front, so a result that arrives while the person reads a reply does not hide it.
    public func showInspector(_ tab: AppInspectorTab) {
        inspectorTab = tab
        isInspectorOpen = true
    }

    /// The tab a pick belongs on. On the Components tab a pick chooses where a component goes,
    /// so that tab stays. From any other tab the picked element's styles show.
    public var pickingTab: AppInspectorTab { inspectorTab == .components ? .components : .inspect }

    /// Opens the inspector's own pane on the tab a pick belongs on.
    public func showInspectorForPicking() {
        showInspector(pickingTab)
    }

    /// Shows the inspector because the person, or a tool, asked to see it: in front in a
    /// shared dock, and open in its own pane.
    public func bringInspectorForward(_ tab: AppInspectorTab? = nil) {
        if let tab { inspectorTab = tab }
        isInspectorOpen = true
        dockPanel = .inspector
    }

    /// Hides the inspector's own pane and gives a shared dock back to the Assistant.
    public func hideInspector() {
        isInspectorOpen = false
        dockPanel = .assistant
    }
}

public enum AppPreviewTarget {
    public static let all = [
        "macOS · SwiftUI", "Windows · WinUI 3", "Linux · GTK4",
        "Web · React", "iOS / Android", "Ferro UI", "Chat Inline 360px"
    ]
}

/// The preview only ever shows files or servers on this Mac.
public enum LocalPreviewURLPolicy {
    public static func allows(_ url: URL) -> Bool {
        if url.isFileURL { return true }
        let scheme = (url.scheme ?? "").lowercased()
        guard scheme == "http" || scheme == "https" else { return false }
        return ["127.0.0.1", "localhost", "::1", "[::1]"].contains((url.host ?? "").lowercased())
    }
}

private struct InspectScriptFailure: Decodable { let error: String }

public extension StudioStore {
    /// Linked repos with a local copy; only these can be previewed.
    var appPreviewRepos: [LinkedRepo] {
        (activeProject?.repos ?? []).filter { !($0.localPath ?? "").isEmpty }
    }

    /// The repo shown in App Designer; nil means the design system sandbox. A project opens
    /// on the source the person chose last, and on its first cloned repository before that.
    var appPreviewRepo: LinkedRepo? {
        let cloned = appPreviewRepos
        switch activeProject?.previewSource {
        case GitHubProject.sandboxPreviewSource?: return nil
        case let name?: return cloned.first { $0.fullName == name } ?? cloned.first
        case nil: return cloned.first
        }
    }

    /// The full name of `appPreviewRepo`. Setting it is remembered with the project; nil chooses the sandbox.
    var selectedPreviewRepoFullName: String? {
        get { appPreviewRepo?.fullName }
        set {
            guard let index = projects.firstIndex(where: { $0.id == activeProjectID }) else { return }
            let source = newValue ?? GitHubProject.sandboxPreviewSource
            guard projects[index].previewSource != source else { return }
            projects[index].previewSource = source
            try? persistence.saveProjects(projects)
        }
    }

    /// Shows a cloned repo, or the sandbox when `fullName` is nil. Stops any running preview.
    func selectAppPreviewSource(_ fullName: String?) throws {
        var selected: LinkedRepo?
        if let fullName {
            guard let linked = activeProject?.repos.first(where: { $0.fullName.lowercased() == fullName.lowercased() }) else {
                throw StudioToolError.notFound(kind: "linked repository", id: fullName)
            }
            guard appPreviewRepos.contains(linked) else {
                throw StudioToolError.failed("\(linked.fullName) is not cloned on this Mac; clone it first")
            }
            selected = linked
        }
        inspectedElement = nil
        appDesigner.siteComponents = nil
        appDesigner.critiqueError = nil
        stopAppPreview()
        selectedPreviewRepoFullName = selected?.fullName
        appDesigner.selectedAnnotationID = nil
        guard let selected else { return }
        runPlanCache[selected.fullName] = nil
        _ = scanRepoAdherence(fullName: selected.fullName)
    }

    func stopAppPreview() {
        isLiveInspectMode = false
        stopLiveRepoPreview()
    }

    /// Turns click-to-inspect on or off; the web view follows `isLiveInspectMode`.
    func setLiveInspectMode(_ enabled: Bool) {
        isLiveInspectMode = enabled
        if enabled { appDesigner.showInspectorForPicking() }
    }

    /// The critique for the repo on screen, if there is one.
    var appPreviewCritique: VisualCritiqueReport? {
        guard let report = latestVisualCritique, report.repoFullName == appPreviewRepo?.fullName else { return nil }
        return report
    }

    /// Opens App Designer if needed and waits for the running page to load.
    func loadedPreviewSurface() async throws -> any AppPreviewSurface {
        guard appPreviewRepo != nil else {
            throw StudioToolError.failed("no repository is selected in App Designer; call app_source_select first")
        }
        guard let url = liveRepoURL else {
            throw StudioToolError.failed("no page is running; call app_preview_start, then app_preview_status until it has a url")
        }
        guard LocalPreviewURLPolicy.allows(url) else {
            throw StudioToolError.failed("the preview only opens local pages, not \(url.absoluteString)")
        }
        navigate(to: .appDesigner)
        let deadline = Date().addingTimeInterval(appDesigner.surfaceTimeout)
        while true {
            if let surface = appDesigner.surface, surface.isPageLoaded { return surface }
            guard Date() < deadline else { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw StudioToolError.failed("the page at \(url.absoluteString) did not load in App Designer; check app_preview_status")
    }

    func probeAppPreviewDOM() async throws -> [DOMElementMetric] {
        let raw = try await loadedPreviewSurface().evaluate(LiveInspectBridge.DOMProbeScript)
        guard let metrics = try? JSONDecoder().decode([DOMElementMetric].self, from: Data(raw.utf8)) else {
            throw StudioToolError.failed("the page returned an unreadable element list")
        }
        return metrics
    }

    /// Saves what the preview shows now as a PNG in the temporary folder.
    func saveAppPreviewSnapshot() async throws -> URL {
        guard let png = await (try loadedPreviewSurface()).capturePNG() else {
            throw StudioToolError.failed("the preview could not be captured; make sure the App Designer window is visible")
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-preview-\(UUID().uuidString).png")
        try png.write(to: file, options: .atomic)
        return file
    }

    /// Checks the page on screen and shows the findings in the inspector.
    func runAppPreviewCritique() async throws -> VisualCritiqueReport {
        guard !isRunningVisualCritique else { throw StudioToolError.failed("a critique is already running") }
        appDesigner.critiqueError = nil
        guard projectDesignSystem != nil else { throw StudioToolError.failed("select a design system first") }
        if isLiveInspectMode {
            // Hide the hover highlight now, so the probe doesn't report it as page content.
            isLiveInspectMode = false
            _ = try await loadedPreviewSurface().evaluate(LiveInspectBridge.clickInspectToggleScript(enabled: false))
        }
        let metrics = try await probeAppPreviewDOM()
        guard !metrics.isEmpty, let repo = appPreviewRepo else {
            throw StudioToolError.failed("the page has no visible elements to check")
        }
        let snapshot = try? await saveAppPreviewSnapshot()
        guard let report = await runVisualCritique(
            repoFullName: repo.fullName,
            domMetrics: metrics,
            lightMode: designSystemPreviewLightMode,
            snapshotPaths: snapshot.map { [$0.path] } ?? [],
            viewport: appDesigner.viewport
        ) else {
            throw StudioToolError.failed("the critique did not run")
        }
        appDesigner.selectedAnnotationID = report.annotations.first?.id
        appDesigner.showsCritiquePins = true
        appDesigner.showInspector(.critique)
        return report
    }

    /// Stages the critique's automatic fixes, one patch per file. A repeat replaces the earlier ones.
    func stageAppPreviewCritiqueFix() throws -> [StagedRepoPatch] {
        guard let repo = appPreviewRepo, let critique = appPreviewCritique else {
            throw StudioToolError.failed("no critique exists for the selected repository; call app_critique_run first")
        }
        guard !critique.annotations.isEmpty else { throw StudioToolError.failed("the critique found nothing to fix") }
        guard let patch = buildCritiqueFixPatch(for: repo.fullName), !patch.fileReplacements.isEmpty else {
            throw StudioToolError.failed("these findings have no automatic fix; edit the code by hand")
        }
        let proposalID = "visual-critique:\(repo.fullName)"
        let staged = UnifiedDiff.split(patch.diffPreview).map { path, diff in
            StagedRepoPatch(
                proposalID: proposalID, repoFullName: repo.fullName, relativePath: path,
                summary: "Fix visual critique findings in \(path)", patchContent: diff)
        }
        stagedRepoPatches = stagedRepoPatches.filter { $0.proposalID != proposalID } + staged
        log("repo_patch", "Staged \(staged.count) critique patch(es) for \(repo.fullName)")
        return staged
    }

    /// Maps an element reported by the page to design tokens and shows it in the inspector.
    @discardableResult
    func recordInspectedElement(_ rawJSON: String) throws -> InspectedElementSnapshot {
        guard let ds = projectDesignSystem else { throw StudioToolError.failed("select a design system first") }
        guard let snapshot = LiveInspectBridge.resolveSnapshot(
            from: rawJSON, designSystem: ds, lightMode: designSystemPreviewLightMode) else {
            throw StudioToolError.failed("the page returned an unreadable element")
        }
        inspectedElement = snapshot
        appDesigner.overrideDraft.fill(from: snapshot)
        appDesigner.showInspectorForPicking()
        return snapshot
    }

    func inspectAppPreviewElement(selector: String) async throws -> InspectedElementSnapshot {
        let raw = try await loadedPreviewSurface().evaluate(LiveInspectBridge.inspectElementScript(selector: selector))
        if let failure = try? JSONDecoder().decode(InspectScriptFailure.self, from: Data(raw.utf8)) {
            throw StudioToolError.invalidArgument(name: "selector", reason: failure.error)
        }
        return try recordInspectedElement(raw)
    }

    /// Sets a CSS variable on the live page only, and checks that the page took it.
    func applyAppPreviewCSSOverride(variable: String, value: String) async throws {
        guard variable.wholeMatch(of: /--[A-Za-z0-9_\-]+/) != nil else {
            throw StudioToolError.invalidArgument(name: "variable", reason: "use a CSS variable name such as --color-accent")
        }
        let applied = try await loadedPreviewSurface()
            .evaluate(LiveInspectBridge.cssOverrideScript(varName: variable, value: value))
        guard applied.trimmingCharacters(in: .whitespacesAndNewlines) == value.trimmingCharacters(in: .whitespacesAndNewlines) else {
            throw StudioToolError.invalidArgument(name: "value", reason: "the page rejected '\(value)'")
        }
    }
}
