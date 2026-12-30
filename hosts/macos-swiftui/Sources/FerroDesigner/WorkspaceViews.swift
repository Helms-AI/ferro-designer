import SwiftUI
import WebKit
import AppKit
import UniformTypeIdentifiers
import FerroDesignerKit

// MARK: - Projects & GitHub Multi-Repo Sync

struct ProjectsView: View {
    @Bindable var store: StudioStore
    @State private var diffSheetRepo: LinkedRepo? = nil
    @State private var editingRepo: LinkedRepo? = nil
    @State private var repoActionError: String? = nil

    var body: some View {
        let p = store.activePalette
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.activeProject?.name ?? "Projects")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text(subtitleText)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    Spacer()
                    FerroSecondaryButton(
                        title: store.isRefreshingGitHub ? "Refreshing…" : "Refresh GitHub",
                        palette: p,
                        isDisabled: store.isRefreshingGitHub
                    ) {
                        Task { await store.refreshGitHub() }
                    }
                    if store.activeProject == nil {
                        FerroPrimaryButton(title: "New Project", palette: p) {
                            store.showNewProjectSheet = true
                        }
                    } else {
                        FerroSecondaryButton(title: "Link Repo…", palette: p) {
                            store.showLinkRepoSheet = true
                        }
                        FerroPrimaryButton(
                            title: "Sync Design to Repos",
                            palette: p,
                            isDisabled: (store.activeProject?.repos.isEmpty ?? true) || store.activeDesignSystem == nil
                        ) {
                            Task { await store.syncActiveProjectToRepos() }
                        }
                        Menu {
                            Button("New Project…") { store.showNewProjectSheet = true }
                            Divider()
                            Button("Delete Project", role: .destructive) {
                                if let id = store.activeProject?.id {
                                    store.deleteProject(id: id)
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .frame(width: 28, height: 28)
                                .background(Color(rgb: p.bgElevated))
                                .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                    }
                }

                // Bound design system selector for active project
                if let project = store.activeProject, !store.designSystems.isEmpty {
                    HStack(spacing: 10) {
                        Text("Design System")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        StudioMenuPicker(
                            selection: Binding(
                                get: { project.designSystemId.isEmpty ? store.activeDesignSystemID : project.designSystemId },
                                set: { store.bindDesignSystem($0, toProject: project.id) }
                            ),
                            options: store.designSystems.map(\.id),
                            label: { id in store.designSystems.first(where: { $0.id == id })?.name ?? id },
                            palette: p
                        )
                        .frame(maxWidth: 280)
                        Spacer()
                        if store.githubUser.isEmpty && !store.isRefreshingGitHub {
                            Text("Sign in via gh auth login to browse remote repositories.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color(rgb: p.textMuted))
                        } else if !store.availableRepos.isEmpty {
                            Text("\(store.availableRepos.count) repositories available")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color(rgb: p.textMuted))
                        }
                    }
                }

                if let ghError = store.githubError {
                    noticeRow(ghError, tone: Color(rgb: p.warning), palette: p)
                }

                if let repoActionError {
                    noticeRow(repoActionError, tone: Color(rgb: p.danger), palette: p)
                }

                if !store.lastSyncMessage.isEmpty {
                    Text(store.lastSyncMessage)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }

                // Linked Repositories (orgs are intentionally excluded from app surfaces and used strictly as picker filters)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("LINKED REPOSITORIES")
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(Color(rgb: p.textMuted))
                        Spacer()
                        if let proj = store.activeProject, !proj.repos.isEmpty {
                            Text("\(proj.repos.count) linked")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                        }
                    }

                    if store.activeProject == nil {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Create a project to link repositories and synchronize design tokens across them.")
                                .font(.system(size: 13))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                            if store.githubUser.isEmpty && !store.isRefreshingGitHub {
                                Text("Run `gh auth login` in Terminal or switch account from the top bar to browse your repositories.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color(rgb: p.textMuted))
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(rgb: p.bgSurface))
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
                    } else if (store.activeProject?.repos ?? []).isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("No repositories linked yet.")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                            Text("Click Link Repo… to filter by owner or organization, clone locally, or create a new repository.")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(rgb: p.bgSurface))
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
                    } else {
                        ForEach(store.activeProject?.repos ?? []) { repo in
                            linkedRepoRow(repo, palette: p)
                        }
                    }
                }
            }
            .padding(24)
        }
        .background(Color(rgb: p.bgCanvas))
        .sheet(item: $diffSheetRepo) { repo in
            RepoDiffPreviewSheet(store: store, repo: repo)
        }
        .sheet(item: $editingRepo) { repo in
            EditLinkedRepoSheet(store: store, repo: repo)
        }
    }

    private func linkedRepoRow(_ repo: LinkedRepo, palette p: ThemePalette) -> some View {
        let isCloned = repo.localPath.map { !$0.isEmpty } ?? false
        let isDetected = !repo.platformTarget.isEmpty && repo.platformTarget != "undetected" && !repo.syncPath.isEmpty
        let statusTone: Color = {
            if repo.syncStatus == "In Sync" { return Color(rgb: p.success) }
            if repo.syncStatus.hasPrefix("PR #") { return Color(rgb: p.accent) }
            if repo.syncStatus.lowercased().contains("blocked") || repo.syncStatus.lowercased().contains("invalid") {
                return Color(rgb: p.danger)
            }
            return Color(rgb: p.warning)
        }()

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(repo.fullName)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(isCloned ? (repo.localPath ?? "") : "Not cloned locally")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if isDetected {
                        Text("· \(repo.syncPath)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .lineLimit(1)
                    }
                    if let branch = repo.defaultBranch, !branch.isEmpty {
                        Text("· \(branch)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textMuted))
                    }
                }
            }
            Spacer(minLength: 8)
            // Strict badge cap: <= 2 tags per row
            if isDetected {
                StatusTag(GitHubPlatformLabel.display(repo.platformTarget), tone: Color(rgb: p.textSecondary), isStatus: false, cornerRadius: p.radiusSm)
            }
            StatusTag(repo.syncStatus, tone: statusTone, cornerRadius: p.radiusSm)

            if isCloned {
                FerroSecondaryButton(title: "Diff", palette: p, isDisabled: store.activeDesignSystem == nil || !isDetected) {
                    diffSheetRepo = repo
                }
            } else {
                FerroSecondaryButton(title: "Clone…", palette: p) {
                    let panel = NSOpenPanel()
                    panel.prompt = "Clone Into"
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.canCreateDirectories = true
                    if panel.runModal() == .OK, let parent = panel.url {
                        Task {
                            repoActionError = nil
                            let res = await store.attachOrCloneExistingLinkedRepo(fullName: repo.fullName, folder: parent, shouldClone: true)
                            if case .failure(let err) = res {
                                repoActionError = err.errorDescription
                            }
                        }
                    }
                }
            }

            if let prURLStr = repo.openPrUrl, let prURL = URL(string: prURLStr), let num = repo.openPrNumber {
                FerroSecondaryButton(title: "PR #\(num)", palette: p) {
                    _ = store.urlOpener.open(prURL)
                }
            } else {
                FerroSecondaryButton(title: "Sync PR", palette: p, isDisabled: store.activeDesignSystem == nil || !isCloned || !isDetected) {
                    Task { await store.syncRepo(repo.fullName) }
                }
            }

            Menu {
                if let url = URL(string: "https://github.com/\(repo.fullName)") {
                    Button("Open on GitHub") { _ = store.urlOpener.open(url) }
                }
                if let local = repo.localPath, !local.isEmpty {
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: local)])
                    }
                    Button("Re-detect Runtime") {
                        store.redetectLinkedRepoStack(fullName: repo.fullName)
                    }
                } else {
                    Button("Locate Existing Clone…") {
                        let panel = NSOpenPanel()
                        panel.prompt = "Attach Folder"
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        if panel.runModal() == .OK, let folder = panel.url {
                            Task {
                                _ = await store.attachOrCloneExistingLinkedRepo(fullName: repo.fullName, folder: folder, shouldClone: false)
                            }
                        }
                    }
                }
                Button("Edit Local Path & Sync File…") { editingRepo = repo }
                Divider()
                Button("Unlink Repository", role: .destructive) {
                    store.unlinkGitHubRepo(fullName: repo.fullName)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .frame(width: 26, height: 26)
                    .background(Color(rgb: p.bgElevated))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(12)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
    }

    private func noticeRow(_ text: String, tone: Color, palette p: ThemePalette) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle")
                .foregroundStyle(tone)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(Color(rgb: p.textPrimary))
            Spacer()
        }
        .padding(12)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
    }

    private var subtitleText: String {
        let count = store.activeProject?.repos.count ?? 0
        let repoPart = store.activeProject == nil ? "Multi-repo design synchronization" : "\(count) linked repositor\(count == 1 ? "y" : "ies")"
        let ghPart = store.githubUser.isEmpty ? "GitHub signed out" : "@\(store.githubUser)"
        return "\(repoPart) · \(ghPart)"
    }
}

private struct RepoDiffPreviewSheet: View {
    @Bindable var store: StudioStore
    let repo: LinkedRepo
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let p = store.activePalette
        let diff = store.previewDiff(for: repo.fullName)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Token Diff — \(repo.fullName)")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("\(repo.syncPath) · \(diff?.summary ?? "Unavailable")")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                Spacer()
                FerroSecondaryButton(title: "Close", palette: p) { dismiss() }
            }
            ScrollView([.vertical, .horizontal]) {
                Text(diff?.hasChanges == true ? (diff?.diffPreview ?? "") : "Repository file matches the active design system export.")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                    .textSelection(.enabled)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(minHeight: 280, maxHeight: 420)
            .background(Color(rgb: p.bgCanvas))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            HStack {
                Spacer()
                if diff?.hasChanges == true {
                    FerroPrimaryButton(title: "Open Sync PR", palette: p) {
                        Task {
                            await store.syncRepo(repo.fullName)
                            dismiss()
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 660)
        .background(Color(rgb: p.bgSurface))
    }
}

private struct EditLinkedRepoSheet: View {
    @Bindable var store: StudioStore
    let repo: LinkedRepo
    @Environment(\.dismiss) private var dismiss
    @State private var syncPath: String
    @State private var localPath: String
    @State private var detectionStatus: String = ""

    init(store: StudioStore, repo: LinkedRepo) {
        self.store = store
        self.repo = repo
        self._syncPath = State(initialValue: repo.syncPath)
        self._localPath = State(initialValue: repo.localPath ?? "")
    }

    var body: some View {
        let p = store.activePalette
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit \(repo.fullName)")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color(rgb: p.textPrimary))
            VStack(alignment: .leading, spacing: 4) {
                Text("Local Checkout Folder")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                HStack(spacing: 8) {
                    TextField("Not cloned locally", text: $localPath)
                        .textFieldStyle(.roundedBorder)
                    FerroSecondaryButton(title: "Choose…", palette: p) {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        if panel.runModal() == .OK, let url = panel.url {
                            localPath = url.path
                        }
                    }
                    FerroSecondaryButton(title: "Re-detect", palette: p, isDisabled: localPath.trimmingCharacters(in: .whitespaces).isEmpty) {
                        let url = URL(fileURLWithPath: localPath.trimmingCharacters(in: .whitespaces), isDirectory: true)
                        if let stack = store.githubService.detectRepoStack(at: url) {
                            syncPath = stack.syncPath
                            detectionStatus = "Detected: \(stack.displayName) (\(stack.reason))"
                        } else {
                            detectionStatus = "No known runtime detected in that folder."
                        }
                    }
                }
                if !detectionStatus.isEmpty {
                    Text(detectionStatus)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(rgb: p.textMuted))
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Sync File Path")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                TextField("Detected automatically", text: $syncPath)
                    .textFieldStyle(.roundedBorder)
            }
            HStack {
                Spacer()
                FerroSecondaryButton(title: "Cancel", palette: p) { dismiss() }
                FerroPrimaryButton(title: "Save", palette: p) {
                    let trimmedLocal = localPath.trimmingCharacters(in: .whitespacesAndNewlines)
                    let detected = trimmedLocal.isEmpty ? nil : store.githubService.detectRepoStack(at: URL(fileURLWithPath: trimmedLocal, isDirectory: true))
                    store.updateLinkedRepo(
                        fullName: repo.fullName,
                        platformTarget: detected?.platformTarget,
                        syncPath: syncPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : syncPath,
                        localPath: localPath
                    )
                    dismiss()
                }
            }
        }
        .padding(20)
        .frame(width: 480)
        .background(Color(rgb: p.bgSurface))
    }
}

enum GitHubPlatformLabel {
    static func display(_ id: String) -> String {
        switch id {
        case "macos-swiftui": return "SwiftUI"
        case "ferro-ui": return "Ferro"
        case "tailwind-v4": return "Tailwind"
        case "windows-winui3": return "WinUI 3"
        case "linux-gtk4": return "GTK4"
        case "web-react": return "Web"
        case "ios-android": return "Mobile"
        case "undetected": return "Auto-detect"
        default: return id
        }
    }
}

// MARK: - Claude-Parity 11-Section Design System Studio

struct DesignSystemView: View {
    @Bindable var store: StudioStore

    var body: some View {
        DesignSystemStudioView(store: store)
    }
}

// MARK: - App Designer (Live Interactive Token & Control Preview, Zero Static HTML)

struct AppDesignerView: View {
    @Bindable var store: StudioStore
    @State private var lastAction = "Interact with any control to verify live dispatch."
    private let targets = [
        "macOS · SwiftUI", "Windows · WinUI 3", "Linux · GTK4",
        "Web · React", "iOS / Android", "Ferro UI", "Chat Inline 360px"
    ]

    var body: some View {
        let p = store.activePalette
        let isLight = store.designSystemPreviewLightMode
        let ds = store.activeDesignSystem
        let bundleURL = ds.map { store.persistence.bundleDirectoryURL(for: $0.id) }
        let tokens = ds.map { ResolvedDesignTokens(system: $0, fallback: p, lightMode: isLight, bundleURL: bundleURL) }
        let contrastRatio = tokens?.contrastRatio ?? p.textOnCanvasContrast
        let grade = contrastRatio >= 7.0 ? "AAA" : (contrastRatio >= 4.5 ? "AA" : "Fail")
        let targetWidth: CGFloat? = {
            switch store.activePreviewTarget {
            case "Chat Inline 360px": return 360
            case "iOS / Android": return 390
            default: return nil
            }
        }()

        VStack(spacing: 0) {
            // Single clean toolbar (Anti-AI Slop: <= 2 horizontal bars)
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(targets, id: \.self) { target in
                            FerroSecondaryButton(
                                title: target,
                                palette: p,
                                isActive: store.activePreviewTarget == target
                            ) {
                                store.activePreviewTarget = target
                                store.persistSettings()
                            }
                        }
                    }
                }
                Spacer(minLength: 8)
                Picker("Theme", selection: $store.designSystemPreviewLightMode) {
                    Text("Dark").tag(false)
                    Text("Light").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 112)
                StatusTag(
                    String(format: "%.1f:1 %@", contrastRatio, grade),
                    tone: contrastRatio >= 4.5 ? Color(rgb: p.success) : Color(rgb: p.warning),
                    cornerRadius: p.radiusSm
                )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(rgb: p.bgSurface))
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
            }

            if let ds, let tokens {
                ScrollView {
                    VStack(spacing: 0) {
                        liveAppFrame(ds: ds, tokens: tokens, target: store.activePreviewTarget)
                    }
                    .frame(maxWidth: targetWidth ?? 960, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(store.activePreviewTarget == "macOS · SwiftUI" ? 20 : 28)
                }
                .background(tokens.canvasDeep)
            } else {
                VStack(spacing: 10) {
                    Text("No design system loaded")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("Create or import a design system to preview live interactive controls.")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(rgb: p.bgCanvas))
            }
        }
    }

    private func liveAppFrame(ds: DesignSystemModel, tokens t: ResolvedDesignTokens, target: String) -> some View {
        let isCompact = target == "Chat Inline 360px" || target == "iOS / Android"
        let frameRadius: CGFloat = t.prefersSquareGeometry ? 0 : (target == "macOS · SwiftUI" ? 8 : 12)
        let headerSpec = ComponentSpec(name: "SiteHeader", tierLabel: "organism", states: [], collapsePx: 360, roleContract: "navigation", group: "Navigation", ferroUIControlId: "SiteHeader")
        let metricsSpec = ComponentSpec(name: "Metrics", tierLabel: "molecule", states: [], collapsePx: 320, roleContract: "region", group: "Data", ferroUIControlId: "SplitMetricStripFrame")
        let tableSpec = ComponentSpec(name: "DataTable", tierLabel: "organism", states: [], collapsePx: 360, roleContract: "table", group: "Data", ferroUIControlId: "DataTable")
        let buttonSpec = ComponentSpec(name: "Button", tierLabel: "atom", states: [], collapsePx: 260, roleContract: "button", group: "Actions", ferroUIControlId: "UiButton")
        let fieldSpec = ComponentSpec(name: "FormField", tierLabel: "atom", states: [], collapsePx: 260, roleContract: "textbox", group: "Forms", ferroUIControlId: "FormField")
        let composerSpec = ComponentSpec(name: "Composer", tierLabel: "molecule", states: [], collapsePx: 300, roleContract: "form", group: "Forms", ferroUIControlId: "PromptComposer")
        let confirmSpec = ComponentSpec(name: "InlineConfirm", tierLabel: "molecule", states: [], collapsePx: 300, roleContract: "alert", group: "Feedback", ferroUIControlId: "InlineConfirm")
        let cmdSpec = ComponentSpec(name: "InstallCommand", tierLabel: "molecule", states: [], collapsePx: 300, roleContract: "group", group: "Actions", ferroUIControlId: "InstallCommand")
        let statusBarSpec = ComponentSpec(name: "StatusBar", tierLabel: "organism", states: [], collapsePx: 320, roleContract: "status", group: "Navigation", ferroUIControlId: "StatusBar")

        return VStack(alignment: .leading, spacing: 0) {
            // Top app navigation bar
            FerroUIDynamicControl(controlId: "SiteHeader", spec: headerSpec, tokens: t) { evt in
                lastAction = evt
            }

            VStack(alignment: .leading, spacing: 18) {
                // Hero banner inside live app frame
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(target.uppercased()) · \(ds.name.uppercased()) v\(ds.version)")
                        .font(t.monoFont(size: 10.5, weight: .medium))
                        .tracking(1.0)
                        .foregroundStyle(t.accentText)
                    Text(ds.tagline.isEmpty ? ds.name : ds.tagline)
                        .font(t.displayFont(size: isCompact ? 18 : 24, weight: .semibold))
                        .foregroundStyle(t.textPrimary)
                    Text("\(ds.tokens.count) tokens · \(ds.typeScale.count) type styles · \(ds.components.count) components · \(t.prefersSquareGeometry ? "square 0px" : "rounded \(Int(t.radiusControl))px")")
                        .font(t.monoFont(size: 11.5))
                        .foregroundStyle(t.textSecondary)
                }

                // Live metrics strip
                FerroUIDynamicControl(controlId: "SplitMetricStripFrame", spec: metricsSpec, tokens: t) { evt in
                    lastAction = evt
                }

                // Actions + Install command
                FerroUIDynamicControl(controlId: "UiButton", spec: buttonSpec, tokens: t) { evt in
                    lastAction = evt
                }
                FerroUIDynamicControl(controlId: "InstallCommand", spec: cmdSpec, tokens: t) { evt in
                    lastAction = evt
                }

                if isCompact {
                    FerroUIDynamicControl(controlId: "FormField", spec: fieldSpec, tokens: t) { evt in lastAction = evt }
                    FerroUIDynamicControl(controlId: "DataTable", spec: tableSpec, tokens: t) { evt in lastAction = evt }
                    FerroUIDynamicControl(controlId: "InlineConfirm", spec: confirmSpec, tokens: t) { evt in lastAction = evt }
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            FerroUIDynamicControl(controlId: "DataTable", spec: tableSpec, tokens: t) { evt in lastAction = evt }
                            FerroUIDynamicControl(controlId: "InlineConfirm", spec: confirmSpec, tokens: t) { evt in lastAction = evt }
                        }
                        .frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: 14) {
                            FerroUIDynamicControl(controlId: "FormField", spec: fieldSpec, tokens: t) { evt in lastAction = evt }
                            FerroUIDynamicControl(controlId: "PromptComposer", spec: composerSpec, tokens: t) { evt in lastAction = evt }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }

                // Dispatch log strip
                HStack(spacing: 8) {
                    Text("LAST EVENT")
                        .font(t.monoFont(size: 10, weight: .semibold))
                        .foregroundStyle(t.textMuted)
                    Text(lastAction)
                        .font(t.monoFont(size: 11))
                        .foregroundStyle(t.accentText)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.top, 4)
            }
            .padding(isCompact ? 14 : 20)

            // Bottom live status bar
            FerroUIDynamicControl(controlId: "StatusBar", spec: statusBarSpec, tokens: t) { evt in
                lastAction = evt
            }
        }
        .background(t.canvas)
        .overlay(RoundedRectangle(cornerRadius: frameRadius).stroke(t.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: frameRadius))
    }

    public static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}

struct LivePreviewWebView: NSViewRepresentable {
    let html: String

    final class Coordinator {
        var lastHTML: String = ""
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = false
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.setValue(false, forKey: "drawsBackground")
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        guard context.coordinator.lastHTML != html else { return }
        context.coordinator.lastHTML = html
        web.loadHTMLString(html, baseURL: nil)
    }
}
