import SwiftUI
import WebKit
import AppKit
import UniformTypeIdentifiers
import FerroDesignerKit
import FerroUIAssistant

// MARK: - Projects & GitHub Multi-Repo Sync

struct ProjectsView: View {
    @Bindable var store: StudioStore
    @State private var diffSheetRepo: LinkedRepo? = nil
    @State private var driftPatchRepo: LinkedRepo? = nil
    @State private var editingRepo: LinkedRepo? = nil
    @State private var extractRepoTarget: LinkedRepo? = nil
    @State private var repoActionError: String? = nil
    @State private var selectedRecommendedRepos: Set<String> = []
    @State private var showSyncReview: Bool = false
    @State private var projectPendingDeletion: GitHubProject? = nil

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
                            title: "Sync Design to Repos…",
                            palette: p,
                            isDisabled: (store.activeProject?.repos.isEmpty ?? true) || store.projectDesignSystem == nil
                        ) {
                            showSyncReview = true
                        }
                        Menu {
                            Button("New Project…") { store.showNewProjectSheet = true }
                            Divider()
                            Button("Delete Project…", role: .destructive) {
                                projectPendingDeletion = store.activeProject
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

                if case .missing = store.projectSystemAlignment {
                    noticeRow(
                        "This project's design system is not in the library. Choose another above to compare and sync its repositories.",
                        tone: Color(rgb: p.warning), palette: p
                    )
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
                            let hasCloned = proj.repos.contains(where: { !($0.localPath ?? "").isEmpty })
                            if hasCloned && store.projectDesignSystem != nil {
                                Button(store.isScanningAdherence ? "Scanning…" : "Scan Adherence") {
                                    _ = store.scanAllProjectReposAdherence()
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Color(rgb: p.accent))
                                .disabled(store.isScanningAdherence)
                                .padding(.trailing, 8)

                                Button("Heal All Drift") {
                                    store.lastSyncMessage = StudioStore.healSummary(for: store.healAllProjectDrift())
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .padding(.trailing, 8)
                            }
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

                // AI-Assisted Recommended Repositories (Quick-Add)
                if let project = store.activeProject, !store.availableRepos.isEmpty {
                    recommendedReposSection(project: project, palette: p)
                }
            }
            .padding(24)
        }
        .background(Color(rgb: p.bgCanvas))
        .onChange(of: store.activeProjectID) { _, _ in
            selectedRecommendedRepos.removeAll()
        }
        .sheet(item: $diffSheetRepo) { repo in
            RepoDiffPreviewSheet(store: store, repo: repo, onOpenDriftPatch: {
                driftPatchRepo = repo
            })
        }
        .sheet(item: $driftPatchRepo) { repo in
            RepoDriftPatchSheet(store: store, repo: repo)
        }
        .sheet(item: $editingRepo) { repo in
            EditLinkedRepoSheet(store: store, repo: repo)
        }
        .sheet(item: $extractRepoTarget) { repo in
            ExtractDesignSystemSheet(store: store, repo: repo)
        }
        .sheet(isPresented: $showSyncReview) {
            SyncReviewSheet(store: store)
        }
        .confirmationDialog(
            "Delete “\(projectPendingDeletion?.name ?? "")”?",
            isPresented: Binding(
                get: { projectPendingDeletion != nil },
                set: { if !$0 { projectPendingDeletion = nil } }
            ),
            titleVisibility: .visible,
            presenting: projectPendingDeletion
        ) { project in
            Button("Delete Project", role: .destructive) {
                store.deleteProject(id: project.id)
            }
            Button("Cancel", role: .cancel) {}
        } message: { project in
            Text(project.deletionNotice)
        }
    }

    private func recommendedReposSection(project: GitHubProject, palette p: ThemePalette) -> some View {
        let recs = store.activeProjectRecommendations
        let recIDSet = Set(recs.map(\.id))
        let activeSelection = recs.filter { selectedRecommendedRepos.contains($0.id) }
        let highMatches = recs.filter { $0.confidence == .high }
        let hasDismissed = !store.dismissedRecommendationsForActiveProject.isEmpty
        let sourceLabel = store.activeProjectRecommendationSourceLabel

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Text("RECOMMENDED REPOSITORIES")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color(rgb: p.textMuted))
                    if store.isLoadingRepoRecommendations {
                        ProgressView()
                            .controlSize(.mini)
                    }
                    if !sourceLabel.isEmpty {
                        Text(sourceLabel)
                            .font(.system(size: 11))
                            .foregroundStyle(Color(rgb: p.textMuted))
                    }
                }
                Spacer(minLength: 8)
                if !activeSelection.isEmpty {
                    FerroSecondaryButton(title: "Add Selected (\(activeSelection.count))", palette: p, isActive: true) {
                        store.quickAddRecommendedRepos(activeSelection.map(\.fullName))
                        selectedRecommendedRepos.subtract(activeSelection.map(\.id))
                    }
                } else if highMatches.count >= 2 {
                    FerroSecondaryButton(title: "Add High Matches (\(highMatches.count))", palette: p) {
                        store.quickAddRecommendedRepos(highMatches.map(\.fullName))
                        selectedRecommendedRepos.subtract(highMatches.map(\.id))
                    }
                }
                if hasDismissed {
                    FerroSecondaryButton(title: "Reset Dismissed", palette: p) {
                        store.clearDismissedRecommendations()
                    }
                }
                FerroSecondaryButton(
                    title: store.isLoadingRepoRecommendations ? "Refreshing…" : "Refresh",
                    palette: p,
                    isDisabled: store.isLoadingRepoRecommendations
                ) {
                    Task { await store.refreshRepoRecommendations(force: true) }
                }
            }

            if let note = store.activeProjectRecommendationNote, !note.isEmpty, !recs.isEmpty, !store.isLoadingRepoRecommendations {
                Text(note)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.textMuted))
            }

            if store.isLoadingRepoRecommendations && recs.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Analyzing \(store.availableRepos.count) repositories for \(project.name)…")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    Spacer()
                }
                .padding(14)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
            } else if recs.isEmpty {
                HStack(spacing: 10) {
                    Text("No additional repository recommendations for this project.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    Spacer()
                    if hasDismissed {
                        FerroSecondaryButton(title: "Reset Dismissed", palette: p) {
                            store.clearDismissedRecommendations()
                        }
                    }
                }
                .padding(14)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
            } else {
                ForEach(recs) { rec in
                    recommendedRepoRow(rec, isChecked: recIDSet.contains(rec.id) && selectedRecommendedRepos.contains(rec.id), palette: p)
                }
            }
        }
    }

    private func recommendedRepoRow(_ rec: RepoRecommendation, isChecked: Bool, palette p: ThemePalette) -> some View {
        let isCloned = rec.localCheckoutPath.map { !$0.isEmpty } ?? false
        let tagText = rec.detectedStack?.displayName ?? rec.confidence.label
        let tagTone: Color = {
            if rec.detectedStack != nil { return Color(rgb: p.textSecondary) }
            switch rec.confidence {
            case .high: return Color(rgb: p.success)
            case .medium: return Color(rgb: p.textSecondary)
            case .suggested: return Color(rgb: p.textMuted)
            }
        }()

        return HStack(spacing: 12) {
            Button {
                if selectedRecommendedRepos.contains(rec.id) {
                    selectedRecommendedRepos.remove(rec.id)
                } else {
                    selectedRecommendedRepos.insert(rec.id)
                }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(isChecked ? Color(rgb: p.accent) : Color(rgb: p.bgCanvas))
                        .frame(width: 15, height: 15)
                        .overlay(
                            RoundedRectangle(cornerRadius: 3)
                                .stroke(isChecked ? Color(rgb: p.accent) : Color(rgb: p.borderStrong), lineWidth: 1)
                        )
                    if isChecked {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Color(rgb: p.accentFg))
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Select \(rec.fullName)")

            VStack(alignment: .leading, spacing: 3) {
                Text(rec.fullName)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(rec.reason)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .lineLimit(2)
                Text(isCloned ? (rec.localCheckoutPath ?? "") : "Not cloned locally")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            // Strict badge cap: <= 2 tags per row (1 subtle tag here)
            StatusTag(tagText, tone: tagTone, isStatus: rec.detectedStack == nil, cornerRadius: p.radiusSm)

            FerroSecondaryButton(title: "+ Add", palette: p) {
                store.quickAddRecommendedRepos([rec.fullName])
                selectedRecommendedRepos.remove(rec.id)
            }

            if !isCloned {
                FerroSecondaryButton(title: "Clone & Add…", palette: p) {
                    let panel = NSOpenPanel()
                    panel.prompt = "Clone Into"
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.canCreateDirectories = true
                    if panel.runModal() == .OK, let parent = panel.url {
                        Task {
                            repoActionError = nil
                            let res = await store.cloneAndLinkRepo(fullName: rec.fullName, cloneParent: parent)
                            switch res {
                            case .success:
                                selectedRecommendedRepos.remove(rec.id)
                            case .failure(let err):
                                repoActionError = err.errorDescription
                            }
                        }
                    }
                }
            }

            Button {
                store.dismissRecommendedRepo(rec.fullName)
                selectedRecommendedRepos.remove(rec.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Dismiss recommendation")
            .accessibilityLabel("Dismiss \(rec.fullName)")
        }
        .padding(12)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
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
                    if isCloned, let report = store.adherenceReportsByRepo[repo.fullName] {
                        Text("· \(adherenceSummaryText(report))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(adherenceSummaryColor(report, palette: p))
                            .lineLimit(1)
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
                FerroSecondaryButton(title: "Review Sync…", palette: p, isDisabled: store.projectDesignSystem == nil || !isDetected) {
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

            if isCloned && store.projectDesignSystem == nil {
                FerroSecondaryButton(title: "Extract DS", palette: p) {
                    extractRepoTarget = repo
                }
            }

            if let prURLStr = repo.openPrUrl, let prURL = URL(string: prURLStr), let num = repo.openPrNumber {
                FerroSecondaryButton(title: "PR #\(num)", palette: p) {
                    _ = store.urlOpener.open(prURL)
                }
            }

            Menu {
                if let url = URL(string: "https://github.com/\(repo.fullName)") {
                    Button("Open on GitHub") { _ = store.urlOpener.open(url) }
                }
                if let local = repo.localPath, !local.isEmpty {
                    Button("Extract Design System…") {
                        extractRepoTarget = repo
                    }
                    Button("Scan Adherence") {
                        _ = store.scanRepoAdherence(fullName: repo.fullName)
                    }
                    .disabled(store.projectDesignSystem == nil)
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

    private func adherenceSummaryText(_ report: RepoAdherenceReport) -> String {
        let count = report.violationCount
        let noun = count == 1 ? "violation" : "violations"
        if report.delta < 0 {
            return "\(count) \(noun) (↓ \(-report.delta))"
        }
        if report.delta > 0 {
            return "\(count) \(noun) (↑ \(report.delta))"
        }
        if report.baselineCount > 0 && count > 0 {
            return "\(count) \(noun) (baseline \(report.baselineCount))"
        }
        return "\(count) \(noun)"
    }

    private func adherenceSummaryColor(_ report: RepoAdherenceReport, palette p: ThemePalette) -> Color {
        if report.violationCount == 0 { return Color(rgb: p.success) }
        if report.delta > 0 { return Color(rgb: p.warning) }
        return Color(rgb: p.textMuted)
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
    var onOpenDriftPatch: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var pane: Pane = .changes
    @State private var isOpeningPR: Bool = false

    private enum Pane: Hashable {
        case changes, fileDiff, adherence
    }

    private var canSyncPR: Bool {
        !store.policy.readOnlyDefault && store.policy.allowStorageSync
    }

    var body: some View {
        let p = store.activePalette
        let diff = store.previewDiff(for: repo.fullName)
        let sync = store.tokenFileSync(for: repo.fullName)
        let report = store.adherenceReportsByRepo[repo.fullName]
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(pane == .adherence ? "Adherence — \(repo.fullName)" : "Review Sync — \(repo.fullName)")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text(pane == .adherence
                         ? (report.map { "\($0.scannedFiles) files scanned · \($0.violationCount) violation\($0.violationCount == 1 ? "" : "s")" } ?? "Not scanned yet")
                         : "\(repo.syncPath) · \(diff?.summary ?? "Unavailable")")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                Spacer()
                FerroSecondaryButton(title: "Close", palette: p) { dismiss() }
            }

            Picker("View", selection: $pane) {
                Text("Changes").tag(Pane.changes)
                Text("File Diff").tag(Pane.fileDiff)
                Text(report.map { "Adherence Violations (\($0.violationCount))" } ?? "Adherence Violations").tag(Pane.adherence)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 440)

            let hasChanges = diff?.hasChanges == true
            switch pane {
            case .changes:
                if let sync, hasChanges || !sync.repositoryOnly.isEmpty {
                    framed(palette: p) {
                        ScrollView {
                            changeList(sync, palette: p)
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    }
                } else {
                    statement(sync?.effect ?? "The project has no design system to compare with.", palette: p)
                }
                if hasChanges { syncFooter(palette: p) }
            case .fileDiff:
                if hasChanges {
                    framed(palette: p) {
                        ScrollView([.vertical, .horizontal]) {
                            Text(diff?.diffPreview ?? "")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                                .textSelection(.enabled)
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    }
                    syncFooter(palette: p)
                } else {
                    statement("No line of the file changes.", palette: p)
                }
            case .adherence:
                framed(palette: p) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            if let report {
                                if report.violations.isEmpty {
                                    Text("No hardcoded colors, off-scale spacing/radii, contrast issues, or token drift found across \(report.scannedFiles) files.")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(Color(rgb: p.textSecondary))
                                        .padding(14)
                                } else {
                                    ForEach(report.violations) { v in
                                        AdherenceViolationRow(violation: v, palette: p)
                                    }
                                }
                            } else {
                                Text("Click Scan Now to audit this repository against the project's design system.")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                                    .padding(14)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                HStack(spacing: 8) {
                    FerroSecondaryButton(title: store.isScanningAdherence ? "Scanning…" : (report == nil ? "Scan Now" : "Rescan"), palette: p, isDisabled: store.projectDesignSystem == nil || store.isScanningAdherence) {
                        _ = store.scanRepoAdherence(fullName: repo.fullName)
                    }
                    Spacer()
                    if let report, report.violationCount > 0, let onOpenDriftPatch {
                        FerroPrimaryButton(title: "Patch Drift…", palette: p) {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                onOpenDriftPatch()
                            }
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 700)
        .background(Color(rgb: p.bgSurface))
    }

    private func framed<Content: View>(palette p: ThemePalette, @ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(minHeight: 280, maxHeight: 420)
            .background(Color(rgb: p.bgCanvas))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
    }

    /// One sentence in place of a list, when there is nothing to list.
    private func statement(_ text: String, palette p: ThemePalette) -> some View {
        Text(text)
            .font(.system(size: 12.5))
            .foregroundStyle(Color(rgb: p.textSecondary))
            .fixedSize(horizontal: false, vertical: true)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(rgb: p.bgCanvas))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
    }

    /// What the sync changes, token by token and block by block.
    private func changeList(_ sync: TokenFileSync, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(sync.effect)
                .font(.system(size: 12.5))
                .foregroundStyle(Color(rgb: p.textPrimary))
                .fixedSize(horizontal: false, vertical: true)

            ForEach(scopes(of: sync.changes), id: \.self) { scope in
                VStack(alignment: .leading, spacing: 6) {
                    Text(scope)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .textSelection(.enabled)
                    ForEach(sync.changes.filter { $0.scope == scope }) { change in
                        changeRow(change, palette: p)
                    }
                }
            }

            if !sync.repositoryOnly.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Only in the repository, kept")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textMuted))
                    Text(sync.repositoryOnly.joined(separator: "  "))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func scopes(of changes: [TokenValueChange]) -> [String] {
        var seen = Set<String>()
        return changes.map(\.scope).filter { seen.insert($0).inserted }
    }

    private func changeRow(_ change: TokenValueChange, palette p: ThemePalette) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(change.name)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(Color(rgb: p.textPrimary))
                .frame(width: 210, alignment: .leading)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(change.name)
            Text(change.current ?? "not declared")
                .font(.system(size: 11.5, design: change.current == nil ? .default : .monospaced))
                .foregroundStyle(Color(rgb: p.textMuted))
                .lineLimit(1)
                .truncationMode(.middle)
            Image(systemName: "arrow.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color(rgb: p.textMuted))
                .accessibilityLabel("changes to")
            Text(change.expected)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(Color(rgb: p.textPrimary))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .textSelection(.enabled)
    }

    /// Says what the pull request does besides the token file, and holds the one button that opens it.
    private func syncFooter(palette p: ThemePalette) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(footerNote)
                .font(.system(size: 11.5))
                .foregroundStyle(Color(rgb: p.textMuted))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            FerroPrimaryButton(
                title: isOpeningPR ? "Opening…" : "Open Sync PR",
                palette: p,
                isDisabled: !canSyncPR || isOpeningPR,
                isLoading: isOpeningPR
            ) {
                isOpeningPR = true
                Task {
                    await store.syncRepo(repo.fullName)
                    isOpeningPR = false
                    dismiss()
                }
            }
            .fixedSize()
        }
    }

    private var footerNote: String {
        guard let plan = store.projectDesignSystem?.syncPullRequestPlan else { return "" }
        guard canSyncPR else {
            return "Read-only policy is active. Enable Storage Sync in Settings → CLI / MCP & Audit to open a pull request."
        }
        return "The pull request opens from a new branch, \(plan.branch), and also writes \(plan.companionFiles.joined(separator: " and ")). The local checkout stays on that branch."
    }
}

private struct RepoDriftPatchSheet: View {
    @Bindable var store: StudioStore
    let repo: LinkedRepo
    var overridePatch: RepoDriftPatch? = nil
    var titlePrefix: String = "Patch Drift"
    @Environment(\.dismiss) private var dismiss
    @State private var selectedFile: String? = nil
    @State private var copied: Bool = false
    @State private var isOpeningPR: Bool = false
    @State private var prError: String? = nil

    private func filteredDiff(fullDiff: String, file: String?) -> String {
        guard let file else { return fullDiff }
        let sections = UnifiedDiff.split(fullDiff).filter { $0.path == file }.map(\.diff)
        return sections.isEmpty ? fullDiff : sections.joined(separator: "\n\n")
    }

    var body: some View {
        let p = store.activePalette
        let patch = overridePatch ?? store.previewDriftPatch(for: repo.fullName)
        let canSyncPR = !store.policy.readOnlyDefault && store.policy.allowStorageSync
        let activeDiffText = patch.map { filteredDiff(fullDiff: $0.diffPreview, file: selectedFile) } ?? ""

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(titlePrefix) — \(repo.fullName)")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    if let patch {
                        Text("\(patch.patchedFiles.count) file\(patch.patchedFiles.count == 1 ? "" : "s") · \(patch.violationCount) violation\(patch.violationCount == 1 ? "" : "s") targeted")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                }
                Spacer()
                FerroSecondaryButton(title: "Close", palette: p) { dismiss() }
            }

            if let patch, !patch.patchedFiles.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if patch.patchedFiles.count > 1 {
                            fileTabButton(label: "All files", isSelected: selectedFile == nil, palette: p) {
                                selectedFile = nil
                                copied = false
                            }
                        }
                        ForEach(patch.patchedFiles, id: \.self) { file in
                            let isSelected = selectedFile == file || (patch.patchedFiles.count == 1 && selectedFile == nil)
                            fileTabButton(label: file, isSelected: isSelected, isMonospace: true, palette: p) {
                                selectedFile = file
                                copied = false
                            }
                        }
                    }
                }
            }

            ScrollView([.vertical, .horizontal]) {
                Text(activeDiffText.isEmpty ? "No targeted drift replacements available for this repository." : activeDiffText)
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

            HStack(spacing: 10) {
                if !canSyncPR {
                    Text("Read-only policy active — enable Storage Sync to open a PR.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(rgb: p.textMuted))
                } else if let prError {
                    Text(prError)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(rgb: p.danger))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                FerroSecondaryButton(title: copied ? "Copied" : "Copy Diff", palette: p, isDisabled: activeDiffText.isEmpty) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(activeDiffText, forType: .string)
                    copied = true
                }
                FerroPrimaryButton(
                    title: isOpeningPR ? "Opening…" : "Open Sync PR",
                    palette: p,
                    isDisabled: !canSyncPR || isOpeningPR || (patch?.fileReplacements.isEmpty ?? true)
                ) {
                    guard let patch else { return }
                    isOpeningPR = true
                    prError = nil
                    Task {
                        let result = await store.openPatchPR(patch)
                        isOpeningPR = false
                        switch result {
                        case .success: dismiss()
                        case .failure(let error): prError = error.errorDescription
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 700)
        .background(Color(rgb: p.bgSurface))
    }

    private func fileTabButton(label: String, isSelected: Bool, isMonospace: Bool = false, palette p: ThemePalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium, design: isMonospace ? .monospaced : .default))
                .foregroundStyle(Color(rgb: isSelected ? p.textPrimary : p.textSecondary))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isSelected ? Color(rgb: p.accent).opacity(0.14) : Color(rgb: p.bgCanvas))
                .overlay(
                    RoundedRectangle(cornerRadius: p.radiusSm)
                        .stroke(isSelected ? Color(rgb: p.accent) : Color(rgb: p.borderSubtle), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
        }
        .buttonStyle(.plain)
    }
}

private struct AdherenceViolationRow: View {
    let violation: AdherenceViolation
    let palette: ThemePalette
    var isCompact: Bool = false

    private var severityTone: Color {
        switch violation.severity {
        case .error: return Color(rgb: palette.danger)
        case .warning: return Color(rgb: palette.warning)
        case .info: return Color(rgb: palette.textSecondary)
        }
    }

    private var categoryLabel: String {
        switch violation.category {
        case .hardcodedColor: return "Hardcoded color"
        case .offScaleSpacing: return "Off-scale spacing"
        case .offScaleRadius: return "Off-scale radius"
        case .contrastFailure: return "Contrast failure"
        case .tokenFileDrift: return "Token file drift"
        case .guardrailViolation: return "Guardrail violation"
        case .microcopyViolation: return "Microcopy violation"
        }
    }

    var body: some View {
        let p = palette
        VStack(alignment: .leading, spacing: 4) {
            if isCompact {
                HStack(spacing: 8) {
                    StatusTag(violation.severity.rawValue.capitalized, tone: severityTone, cornerRadius: p.radiusSm)
                    Text(categoryLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                Text(violation.location)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .lineLimit(1)
                    .truncationMode(.head)
            } else {
                HStack(spacing: 8) {
                    StatusTag(violation.severity.rawValue.capitalized, tone: severityTone, cornerRadius: p.radiusSm)
                    Text(categoryLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .lineLimit(1)
                    Spacer()
                    Text(violation.location)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }
            Text(violation.message)
                .font(.system(size: 11.5))
                .foregroundStyle(Color(rgb: p.textPrimary))
                .fixedSize(horizontal: false, vertical: true)
            if !violation.foundValue.isEmpty || !(violation.suggestedToken ?? "").isEmpty {
                HStack(spacing: 6) {
                    if !violation.foundValue.isEmpty {
                        Text(violation.foundValue)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.warning))
                    }
                    if let token = violation.suggestedToken, !token.isEmpty {
                        Text("→ \(token)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.success))
                        if let val = violation.suggestedValue, !val.isEmpty {
                            Text("(\(val))")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                        }
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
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

// MARK: - Extract Design System From Repo Sheet

private struct ExtractDesignSystemSheet: View {
    @Bindable var store: StudioStore
    let repo: LinkedRepo
    @Environment(\.dismiss) private var dismiss
    @State private var extracted: ExtractedRepoDesignSystem? = nil
    @State private var errorMessage: String? = nil
    @State private var isExtracting: Bool = true
    @State private var bindToActiveProject: Bool = true

    var body: some View {
        let p = store.activePalette

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Extract Design System — \(repo.fullName)")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("Mine OKLCH color clusters, spacing, radii, typography, and components from local source files.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                Spacer()
                FerroSecondaryButton(title: "Close", palette: p) { dismiss() }
            }

            if isExtracting {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Scanning repository files and clustering OKLCH colors…")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: 200, alignment: .center)
            } else if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color(rgb: p.danger))
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(rgb: p.bgCanvas))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.danger).opacity(0.4), lineWidth: 1))
            } else if let ext = extracted {
                // Scrollable middle body so whole cluster cards render cleanly without mid-row slicing
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        // Summary strip
                        HStack(spacing: 12) {
                            extractStat("Files", "\(ext.scannedFiles)", palette: p)
                            extractStat("Color clusters", "\(ext.colorClusters.count)", palette: p)
                            extractStat("Spacing steps", "\(ext.spacingValuesPx.count)", palette: p)
                            extractStat("Radii", "\(ext.radiusValuesPx.count)", palette: p)
                            extractStat("Fonts", "\(ext.fontFamilies.count)", palette: p)
                            extractStat("Components", "\(ext.detectedComponents.count)", palette: p)
                        }

                        // Mined OKLCH color clusters (full unclipped grid)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("OKLCH COLOR CLUSTERS")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                ForEach(ext.colorClusters) { cluster in
                                    HStack(spacing: 8) {
                                        RoundedRectangle(cornerRadius: max(2, p.radiusSm))
                                            .fill(Color(rgb: PaletteRGB(hex: cluster.representativeHex)))
                                            .frame(width: 28, height: 28)
                                            .overlay(RoundedRectangle(cornerRadius: max(2, p.radiusSm)).stroke(Color(rgb: p.borderStrong), lineWidth: 1))
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(cluster.suggestedTokenName)
                                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(Color(rgb: p.textPrimary))
                                                .lineLimit(1)
                                            Text("\(cluster.representativeHex) · \(cluster.occurrences) hit\(cluster.occurrences == 1 ? "" : "s") · \(cluster.memberHexes.count) merged")
                                                .font(.system(size: 10, design: .monospaced))
                                                .foregroundStyle(Color(rgb: p.textSecondary))
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(8)
                                    .background(Color(rgb: p.bgCanvas))
                                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                }
                            }
                        }

                        // Inferred scales & components line
                        VStack(alignment: .leading, spacing: 4) {
                            if !ext.spacingValuesPx.isEmpty {
                                Text("Spacing: \(ext.spacingValuesPx.prefix(10).map { "\($0)px" }.joined(separator: " · "))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                            }
                            if !ext.radiusValuesPx.isEmpty {
                                Text("Radii: \(ext.radiusValuesPx.prefix(8).map { "\($0)px" }.joined(separator: " · "))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                            }
                            if !ext.fontFamilies.isEmpty {
                                Text("Fonts: \(ext.fontFamilies.prefix(5).joined(separator: ", "))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                                    .lineLimit(1)
                            }
                            if !ext.detectedComponents.isEmpty {
                                Text("Components: \(ext.detectedComponents.prefix(8).joined(separator: ", "))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                                    .lineLimit(1)
                            }
                        }

                        // Migration CSS Diff preview
                        VStack(alignment: .leading, spacing: 6) {
                            Text("MIGRATION TOKEN DIFF PREVIEW")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                            ScrollView(.horizontal) {
                                Text(ext.migrationPatch.diffPreview.isEmpty ? "No token diff generated." : ext.migrationPatch.diffPreview)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                    .textSelection(.enabled)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .topLeading)
                            }
                            .background(Color(rgb: p.bgCanvas))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(minHeight: 460, idealHeight: 520, maxHeight: 580)

                HStack {
                    Button {
                        bindToActiveProject.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            StudioSquareCheckbox(
                                isChecked: bindToActiveProject,
                                accent: Color(rgb: p.accent),
                                onAccent: Color(rgb: p.accentFg),
                                border: Color(rgb: p.borderStrong),
                                surface: Color(rgb: p.bgCanvas),
                                radius: p.radiusSm
                            )
                            Text("Bind new design system to active project")
                                .font(.system(size: 12))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                        }
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    FerroSecondaryButton(title: "Guide Adoption…", palette: p) {
                        let draft = WizardAccumulatedDraft(
                            designSystem: ext.designSystem,
                            repoFullNames: [ext.repoFullName],
                            migrationPatch: ext.migrationPatch
                        )
                        dismiss()
                        Task {
                            _ = await store.startWizard(
                                flow: .extractRepoSystem,
                                goal: "Adopt extracted design system from \(ext.repoFullName)",
                                initialDraft: draft
                            )
                        }
                    }
                    FerroPrimaryButton(title: "Create Design System", palette: p) {
                        store.adoptExtractedDesignSystem(ext, bindToActiveProject: bindToActiveProject)
                        dismiss()
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 720)
        .background(Color(rgb: p.bgSurface))
        .onAppear {
            let res = store.extractDesignSystemFromRepo(fullName: repo.fullName)
            isExtracting = false
            switch res {
            case .success(let value):
                extracted = value
            case .failure(let err):
                errorMessage = err.localizedDescription
            }
        }
    }

    private func extractStat(_ label: String, _ value: String, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(Color(rgb: p.textMuted))
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Color(rgb: p.textPrimary))
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(rgb: p.bgCanvas))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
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

private struct CritiquePatchTarget: Identifiable {
    let id = UUID()
    let repo: LinkedRepo
    let patch: RepoDriftPatch
}

/// Gives the store access to the web view on screen.
@MainActor
final class LocalPreviewWebController: AppPreviewSurface {
    weak var webView: WKWebView?
    private var hasFinishedLoading = false

    var isPageLoaded: Bool { webView != nil && hasFinishedLoading }
    /// The size the page lays out at. A zoomed page is wider than the view that shows it.
    var renderedSize: CGSize? {
        guard let webView else { return nil }
        let zoom = max(webView.pageZoom, 0.01)
        return CGSize(width: webView.bounds.width / zoom, height: webView.bounds.height / zoom)
    }

    func pageWillLoad() { hasFinishedLoading = false }
    func pageDidLoad() { hasFinishedLoading = true }

    func evaluate(_ script: String) async throws -> String {
        guard let webView else { throw StudioToolError.failed("the preview page is closed") }
        return try await withCheckedThrowingContinuation { continuation in
            webView.evaluateJavaScript(script) { value, error in
                if let error {
                    continuation.resume(throwing: StudioToolError.failed("page script failed: \(error.localizedDescription)"))
                } else {
                    continuation.resume(returning: value as? String ?? "")
                }
            }
        }
    }

    func capturePNG() async -> Data? {
        guard let webView, webView.bounds.width > 10, webView.bounds.height > 10,
              let image = try? await webView.takeSnapshot(configuration: WKSnapshotConfiguration()),
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return bitmap.representation(using: .png, properties: [:])
    }

    /// The install script does nothing when the page already has it.
    func setInspectMode(enabled: Bool) {
        guard let webView else { return }
        if enabled { webView.evaluateJavaScript(LiveInspectBridge.ClickInspectScript) { _, _ in } }
        webView.evaluateJavaScript(LiveInspectBridge.clickInspectToggleScript(enabled: enabled)) { _, _ in }
    }
}

struct AppDesignerView: View {
    @Bindable var store: StudioStore
    @State private var lastAction = "Interact with any control to verify live dispatch."
    @State private var driftPatchRepo: LinkedRepo? = nil
    @State private var critiquePatchTarget: CritiquePatchTarget? = nil
    @State private var critiqueError: String? = nil
    @State private var webController = LocalPreviewWebController()
    @State private var showReferencesSheet: Bool = false
    @State private var editVarName: String = "--color-accent"
    @State private var editTokenName: String = "color.accent"
    @State private var editTokenValue: String = ""
    @State private var inspectCommitMessage: String = ""
    @State private var runSettingRepo: LinkedRepo? = nil
    @State private var showsRunLog: Bool = false
    @State private var stageWidth: CGFloat = 0

    private var selectedRepo: LinkedRepo? { store.appPreviewRepo }

    private var sourceOptions: [String] {
        ["__sandbox__"] + store.appPreviewRepos.map(\.fullName)
    }

    /// Progress of one run stage, for the list of steps on the stage.
    private enum StageProgress {
        case pending
        case active
        case done
        case failed
    }

    var body: some View {
        let p = store.activePalette
        let isLight = store.designSystemPreviewLightMode
        let ds = store.projectDesignSystem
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
                StudioMenuPicker(
                    selection: Binding(
                        get: { selectedRepo?.fullName ?? "__sandbox__" },
                        set: { try? store.selectAppPreviewSource($0 == "__sandbox__" ? nil : $0) }
                    ),
                    options: sourceOptions,
                    label: { id in id == "__sandbox__" ? "Design System Sandbox" : id },
                    palette: p
                )
                .frame(width: 210)

                if let repo = selectedRepo {
                    let statusInfo = liveStateBadge(store.liveRepoState, palette: p)
                    let runKind = store.runPlan(for: repo)?.kind
                    if store.isAppPreviewActive {
                        FerroSecondaryButton(title: "Stop", palette: p) {
                            store.stopAppPreview()
                        }
                    } else {
                        // The stage says why there is nothing to run and offers Run Setting.
                        FerroSecondaryButton(title: "Run", palette: p, isDisabled: runKind == nil || runKind == .sourceOnly) {
                            store.startLiveRepoPreview(fullName: repo.fullName)
                        }
                    }
                    FerroSecondaryButton(
                        title: store.isScanningAdherence ? "Scanning…" : "Rescan",
                        palette: p,
                        isDisabled: store.projectDesignSystem == nil || store.isScanningAdherence
                    ) {
                        _ = store.scanRepoAdherence(fullName: repo.fullName)
                    }
                    FerroSecondaryButton(
                        title: store.isRunningVisualCritique ? "Critiquing…" : "Visual Critique",
                        palette: p,
                        isDisabled: store.liveRepoURL == nil || store.projectDesignSystem == nil || store.isRunningVisualCritique
                    ) {
                        Task { await runCritique() }
                    }
                    FerroSecondaryButton(
                        title: "Inspect",
                        palette: p,
                        isActive: store.isLiveInspectMode,
                        isDisabled: store.liveRepoURL == nil || store.projectDesignSystem == nil
                    ) {
                        toggleInspectMode()
                    }
                    Spacer(minLength: 6)
                    // A native app sizes its own window, so widths apply to pages only.
                    if runKind?.surface == .page {
                        Picker("Viewport", selection: Bindable(store.appDesigner).viewport) {
                            ForEach(CritiqueViewport.allCases) { vp in
                                Text(String(vp.widthPx)).tag(vp)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 146)
                        .help("The width the page lays out at. A narrower pane scales the page down.")
                    }
                    StatusTag(statusInfo.label, tone: statusInfo.tone, cornerRadius: p.radiusSm)
                    FerroSecondaryButton(
                        title: store.appDesigner.isInspectorOpen ? "Hide Inspector" : "Inspector",
                        palette: p,
                        isActive: store.appDesigner.isInspectorOpen
                    ) {
                        withAnimation(.easeOut(duration: 0.16)) {
                            store.appDesigner.isInspectorOpen.toggle()
                        }
                    }
                } else {
                    StudioMenuPicker(
                        selection: Binding(
                            get: { store.activePreviewTarget },
                            set: { newTarget in
                                store.activePreviewTarget = newTarget
                                store.persistSettings()
                            }
                        ),
                        options: AppPreviewTarget.all,
                        label: { $0 },
                        palette: p
                    )
                    .frame(width: 158)
                    Spacer(minLength: 8)
                    if let ds {
                        Picker("Density", selection: Binding(
                            get: { ds.densityProfile },
                            set: { store.setDensityProfile($0) }
                        )) {
                            ForEach(DensityProfile.allCases) { profile in
                                Text(profile.label).tag(profile)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 244)
                        .help("Live density profile shared with Design System Studio")
                    }
                    Picker("Theme", selection: $store.designSystemPreviewLightMode) {
                        Text("Dark").tag(false)
                        Text("Light").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 108)
                    StatusTag(
                        String(format: "%.1f:1 %@", contrastRatio, grade),
                        tone: contrastRatio >= 4.5 ? Color(rgb: p.success) : Color(rgb: p.warning),
                        cornerRadius: p.radiusSm
                    )
                    FerroSecondaryButton(title: "References", palette: p) {
                        showReferencesSheet = true
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(rgb: p.bgSurface))
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
            }

            if let repo = selectedRepo {
                GeometryReader { geo in
                    let showInspector = store.appDesigner.isInspectorOpen && geo.size.width >= 820
                    HStack(spacing: 0) {
                        liveRepoStage(repo: repo, palette: p)
                            .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
                        if showInspector {
                            FerroSplitter(
                                orientation: .vertical,
                                inverted: true,
                                value: Binding(
                                    get: { store.workspaceLayout.appDesignerInspectorWidth },
                                    set: { store.workspaceLayout.appDesignerInspectorWidth = $0 }
                                ),
                                range: WorkspaceLayoutState.appInspectorWidthRange,
                                defaultValue: 320,
                                tokens: p.ferroThemeTokens,
                                accessibilityLabel: "Resize App Designer inspector width",
                                onCommit: { _ in store.persistSettings() }
                            )
                            driftInspectorPane(repo: repo, palette: p)
                                .frame(width: store.workspaceLayout.appDesignerInspectorWidth)
                                .frame(maxHeight: .infinity)
                        }
                    }
                }
            } else if let ds, let tokens {
                ScrollView {
                    VStack(spacing: 0) {
                        liveAppFrame(ds: ds, tokens: tokens, target: store.activePreviewTarget)
                    }
                    .frame(maxWidth: targetWidth ?? 960, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(store.activePreviewTarget == "macOS · SwiftUI" ? 20 : 28)
                }
                .background(tokens.canvasDeep)
                .environment(\.colorScheme, isLight ? .light : .dark)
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
        .onAppear {
            store.appDesigner.surface = webController
            if let repo = selectedRepo, store.projectDesignSystem != nil, store.adherenceReportsByRepo[repo.fullName] == nil {
                _ = store.scanRepoAdherence(fullName: repo.fullName)
            }
        }
        .onChange(of: store.selectedPreviewRepoFullName) { critiqueError = nil }
        .sheet(item: $runSettingRepo) { repo in
            RunSettingSheet(store: store, repo: repo)
        }
        .onChange(of: store.latestVisualCritique) { critiqueError = nil }
        .sheet(item: $driftPatchRepo) { repo in
            RepoDriftPatchSheet(store: store, repo: repo)
        }
        .sheet(item: $critiquePatchTarget) { target in
            RepoDriftPatchSheet(
                store: store,
                repo: target.repo,
                overridePatch: target.patch,
                titlePrefix: "Auto-Fix Visual Critique"
            )
        }
        .sheet(isPresented: $showReferencesSheet) {
            let scope = selectedRepo.map { "repo:\($0.fullName)" } ?? "screen:\(store.activePreviewTarget)"
            let label = selectedRepo?.fullName ?? store.activePreviewTarget
            DesignReferencesSheet(store: store, targetScope: scope, title: label)
        }
        .onChange(of: store.liveRepoURL) { _, newURL in
            if newURL == nil {
                store.isLiveInspectMode = false
                webController.pageWillLoad()
            }
        }
        .onChange(of: store.inspectedElement) { _, newSnap in
            guard let newSnap else { return }
            syncInspectEditorFields(from: newSnap)
        }
    }

    private func toggleInspectMode() {
        let next = !store.isLiveInspectMode
        store.setLiveInspectMode(next)
        if next { inspectCommitMessage = "" }
    }

    private func syncInspectEditorFields(from snap: InspectedElementSnapshot) {
        if let cssVar = snap.suggestedCssVar, !cssVar.isEmpty {
            editVarName = cssVar
        } else {
            editVarName = "--color-accent"
        }
        if let tokName = snap.suggestedTokenName, !tokName.isEmpty {
            editTokenName = tokName
        } else if let firstMatch = snap.matchedTokens.keys.sorted().first {
            editTokenName = firstMatch
        } else {
            editTokenName = "color.accent"
        }
        if !snap.computedColorHex.isEmpty {
            editTokenValue = snap.computedColorHex
        } else if !snap.computedBackgroundHex.isEmpty {
            editTokenValue = snap.computedBackgroundHex
        }
        inspectCommitMessage = ""
    }

    private func runCritique() async {
        do {
            _ = try await store.runAppPreviewCritique()
            critiqueError = nil
        } catch {
            critiqueError = "Critique failed: \(error.localizedDescription)"
            store.appDesigner.showInspector(.critique)
        }
    }

    private func liveStateBadge(_ state: LiveRepoSessionState, palette p: ThemePalette) -> (label: String, tone: Color) {
        switch state {
        case .idle, .stopped:
            return ("Stopped", Color(rgb: p.textMuted))
        case .installing:
            return ("Installing", Color(rgb: p.warning))
        case .building:
            return ("Building", Color(rgb: p.warning))
        case .starting:
            return ("Starting", Color(rgb: p.warning))
        case .running:
            return ("Running", Color(rgb: p.success))
        case .failed:
            return ("Failed", Color(rgb: p.danger))
        }
    }

    @ViewBuilder
    private func liveRepoStage(repo: LinkedRepo, palette p: ThemePalette) -> some View {
        let plan = store.runPlan(for: repo)
        let activeCritique = store.latestVisualCritique?.repoFullName == repo.fullName ? store.latestVisualCritique : nil
        let viewportAnnotations = (activeCritique?.annotations ?? [])

        VStack(alignment: .leading, spacing: 0) {
            if let url = store.liveRepoURL {
                GeometryReader { geo in
                    // The page always lays out at the viewport width. A narrower pane scales it down.
                    let fit = store.appDesigner.viewport.fit(availableWidth: geo.size.width)
                    ZStack(alignment: .top) {
                        Color(rgb: p.bgCanvas)
                        ZStack(alignment: .topLeading) {
                            LocalPreviewWebView(
                                url: url,
                                controller: webController,
                                pageZoom: fit.zoom,
                                isInspectMode: store.isLiveInspectMode,
                                onInspectMessage: { _ = try? store.recordInspectedElement($0) }
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                            // Clustered numbered defect pins overlay (yields completely during Inspect mode)
                            if store.appDesigner.showsCritiquePins && !store.isLiveInspectMode && !viewportAnnotations.isEmpty {
                                GeometryReader { webGeo in
                                    let clusters = clusterCritiquePins(viewportAnnotations, in: webGeo.size)
                                    ForEach(clusters) { cluster in
                                        let isSelected = cluster.annotations.contains(where: { $0.id == store.appDesigner.selectedAnnotationID })
                                        let displayAnn = cluster.annotations.first(where: { $0.id == store.appDesigner.selectedAnnotationID }) ?? cluster.annotations[0]
                                        let extraCount = cluster.annotations.count - 1
                                        let pinBg: Color = {
                                            if cluster.hasError { return Color(rgb: p.danger) }
                                            if cluster.hasWarning { return Color(rgb: p.warning) }
                                            return Color(rgb: p.accent)
                                        }()
                                        let pinFg: Color = {
                                            let bgRGB: PaletteRGB = cluster.hasError ? p.danger : (cluster.hasWarning ? p.warning : p.accent)
                                            return PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#ffffff"), bgRGB) >= 4.5
                                                ? .white
                                                : Color(rgb: PaletteRGB(hex: "#0b0d12"))
                                        }()
                                        Button {
                                            if let currentIdx = cluster.annotations.firstIndex(where: { $0.id == store.appDesigner.selectedAnnotationID }), cluster.annotations.count > 1 {
                                                let next = cluster.annotations[(currentIdx + 1) % cluster.annotations.count]
                                                store.appDesigner.selectedAnnotationID = next.id
                                            } else {
                                                store.appDesigner.selectedAnnotationID = displayAnn.id
                                            }
                                            store.appDesigner.showInspector(.critique)
                                        } label: {
                                            Group {
                                                if extraCount > 0 {
                                                    Text("\(displayAnn.index)+\(extraCount)")
                                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                                        .monospacedDigit()
                                                        .foregroundStyle(pinFg)
                                                        .padding(.horizontal, 6)
                                                        .frame(height: isSelected ? 24 : 20)
                                                        .background(pinBg)
                                                        .overlay(Capsule().stroke(.white, lineWidth: isSelected ? 2.5 : 1.5))
                                                        .clipShape(Capsule())
                                                } else {
                                                    Text("\(displayAnn.index)")
                                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                                        .monospacedDigit()
                                                        .foregroundStyle(pinFg)
                                                        .frame(width: isSelected ? 24 : 20, height: isSelected ? 24 : 20)
                                                        .background(pinBg)
                                                        .overlay(Circle().stroke(.white, lineWidth: isSelected ? 2.5 : 1.5))
                                                        .clipShape(Circle())
                                                }
                                            }
                                            .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                                        }
                                        .buttonStyle(.plain)
                                        .position(x: cluster.center.x, y: cluster.center.y)
                                        .zIndex(isSelected ? 10 : (extraCount > 0 ? 5 : 1))
                                        .help(extraCount > 0
                                            ? "\(cluster.annotations.count) issues at this element — click to cycle"
                                            : "#\(displayAnn.index): \(displayAnn.title)")
                                    }
                                }
                            }
                        }
                        .frame(width: fit.frameWidth, height: geo.size.height)
                        .overlay(
                            Rectangle()
                                .stroke(fit.frameWidth < geo.size.width - 1 ? Color(rgb: p.borderStrong) : Color.clear, lineWidth: 1)
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onChange(of: geo.size.width, initial: true) { _, width in stageWidth = width }
                }

                if showsRunLog {
                    runLog(palette: p)
                        .frame(height: 168)
                        .overlay(alignment: .top) {
                            Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
                        }
                }

                HStack(spacing: 8) {
                    if store.isLiveInspectMode {
                        StatusTag("Inspect active — click any element", tone: Color(rgb: p.accent), cornerRadius: p.radiusSm)
                    } else {
                        Text(plan?.displayCommand ?? "")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Button(showsRunLog ? "Hide Log" : "Show Log") { showsRunLog.toggle() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(rgb: p.accent))
                    Spacer()
                    Text("\(store.appDesigner.viewport.fit(availableWidth: stageWidth).label(for: store.appDesigner.viewport)) · \(url.absoluteString)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color(rgb: p.bgSurface))
                .overlay(alignment: .top) {
                    Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
                }
            } else {
                let isFailed: Bool = { if case .failed = store.liveRepoState { return true } else { return false } }()
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(repo.fullName)
                                .font(.system(size: 16, weight: .bold, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(runSummary(plan))
                                .font(.system(size: 12))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                        }
                        Spacer(minLength: 8)
                        FerroSecondaryButton(title: "Run Setting…", palette: p) {
                            runSettingRepo = repo
                        }
                    }

                    if let plan, !plan.stages.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(plan.stages) { stage in
                                stageRow(stage, plan: plan, palette: p)
                            }
                        }
                    }

                    Text(stageExplanation(plan: plan, state: store.liveRepoState))
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(rgb: isFailed ? p.danger : p.textMuted))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)

                    if !store.liveRepoLogs.isEmpty {
                        runLog(palette: p)
                            .frame(maxWidth: .infinity, maxHeight: 320)
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                    }

                    Spacer()
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(rgb: p.bgCanvas))
            }
        }
    }

    /// The output of the run. It follows the newest line.
    private func runLog(palette p: ThemePalette) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(store.liveRepoLogs.enumerated()), id: \.offset) { index, line in
                        let isCommand = line.hasPrefix("$ ")
                        Text(line)
                            .font(.system(size: 11, weight: isCommand ? .semibold : .regular, design: .monospaced))
                            .foregroundStyle(Color(rgb: isCommand ? p.textPrimary : p.textSecondary))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(index)
                    }
                }
                .padding(12)
            }
            .onChange(of: store.liveRepoLogs.count, initial: true) { _, count in
                if count > 0 { proxy.scrollTo(count - 1, anchor: .bottom) }
            }
        }
        .background(Color(rgb: p.bgCanvas))
    }

    private func runSummary(_ plan: RepoRunPlan?) -> String {
        guard let plan, plan.kind != .sourceOnly else { return "No app to run was detected." }
        let origin = plan.isSaved ? "your setting" : "detected"
        if plan.kind == .localHTML {
            return "Opens \(plan.setting.page) from \(plan.folderLabel) · \(origin)"
        }
        return "Runs in \(plan.folderLabel) · \(origin)"
    }

    private func progress(of stage: RunStage, in plan: RepoRunPlan) -> StageProgress {
        let order = plan.stages
        func isBefore(_ other: RunStage) -> Bool {
            (order.firstIndex(of: stage) ?? 0) < (order.firstIndex(of: other) ?? 0)
        }
        let current: RunStage
        switch store.liveRepoState {
        case .idle, .stopped: return .pending
        case .running: return .done
        case .failed:
            guard let failed = store.liveRepoFailedStage else { return .pending }
            if stage == failed { return .failed }
            return isBefore(failed) ? .done : .pending
        case .installing: current = .install
        case .building: current = .build
        case .starting: current = .start
        }
        if stage == current { return .active }
        return isBefore(current) ? .done : .pending
    }

    private func stageRow(_ stage: RunStage, plan: RepoRunPlan, palette p: ThemePalette) -> some View {
        let state = progress(of: stage, in: plan)
        return HStack(spacing: 8) {
            Group {
                switch state {
                case .pending:
                    Image(systemName: "circle").foregroundStyle(Color(rgb: p.textMuted))
                case .active:
                    ProgressView().controlSize(.mini)
                case .done:
                    Image(systemName: "checkmark").foregroundStyle(Color(rgb: p.textSecondary))
                case .failed:
                    Image(systemName: "xmark").foregroundStyle(Color(rgb: p.danger))
                }
            }
            .font(.system(size: 10, weight: .semibold))
            .frame(width: 14, height: 14)
            Text(stage.label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color(rgb: p.textMuted))
                .frame(width: 44, alignment: .leading)
            Text(plan.setting.command(for: stage))
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color(rgb: p.textPrimary))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            if stage == .install, state == .pending, let marker = plan.satisfiedInstallMarker() {
                Text("skipped while \(marker) is present")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func stageExplanation(plan: RepoRunPlan?, state: LiveRepoSessionState) -> String {
        let showsWindow = plan?.kind.surface == .window
        switch state {
        case .failed(let reason):
            return reason
        case .installing:
            return "Installing what the app needs. The first time can take a few minutes."
        case .building:
            return "Building the app."
        case .starting:
            if showsWindow { return "Starting the app." }
            if let page = plan?.fixedPageURL { return "Waiting for \(page.absoluteString) to answer." }
            return "Waiting for the app to print its local address. If it prints none, set the page in Run Setting."
        case .running:
            return "The app is running in its own window. Its output is below."
        case .idle, .stopped:
            break
        }
        switch plan?.kind {
        case .webDevServer:
            return "Run starts the app and shows its page here."
        case .localHTML:
            return "Run opens the page here. Scripts run only for pages on this Mac."
        case .swiftExecutable, .ferroExecutable, .nativeApp:
            return "Run starts the app. It opens in its own window, and its output shows here."
        case .sourceOnly, .none:
            return "Add a start command in Run Setting, or use the Drift inspector to review the source."
        }
    }

    private func driftInspectorPane(repo: LinkedRepo, palette p: ThemePalette) -> some View {
        let report = store.adherenceReportsByRepo[repo.fullName]
        let critique = store.latestVisualCritique?.repoFullName == repo.fullName ? store.latestVisualCritique : nil
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Inspector", selection: Bindable(store.appDesigner).inspectorTab) {
                    ForEach(AppInspectorTab.allCases) { tab in
                        Text(tab.label).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                switch store.appDesigner.inspectorTab {
                case .drift:
                    if let report {
                        let deltaPart: String = {
                            if report.delta < 0 { return " · ↓ \(-report.delta)" }
                            if report.delta > 0 { return " · ↑ \(report.delta)" }
                            return report.baselineCount > 0 ? " · baseline \(report.baselineCount)" : ""
                        }()
                        Text("\(report.violationCount) violation\(report.violationCount == 1 ? "" : "s") across \(report.scannedFiles) file\(report.scannedFiles == 1 ? "" : "s")\(deltaPart)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    } else {
                        Text(store.projectDesignSystem == nil ? "Select a design system to scan." : "Click Rescan to audit this repo.")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(rgb: p.textMuted))
                    }
                case .critique:
                    HStack(spacing: 8) {
                        if let critiqueError {
                            Text(critiqueError)
                                .font(.system(size: 11))
                                .foregroundStyle(Color(rgb: p.danger))
                                .fixedSize(horizontal: false, vertical: true)
                        } else if let critique {
                            Text("\(critique.annotations.count) issue\(critique.annotations.count == 1 ? "" : "s") · \(critique.aiModelLabel)")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        } else {
                            Text("Click Visual Critique to inspect DOM & contrast.")
                                .font(.system(size: 11))
                                .foregroundStyle(Color(rgb: p.textMuted))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if critique != nil {
                            Button {
                                store.appDesigner.showsCritiquePins.toggle()
                            } label: {
                                Text(store.appDesigner.showsCritiquePins ? "Pins On" : "Pins Off")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(Color(rgb: store.appDesigner.showsCritiquePins ? p.textPrimary : p.textMuted))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                case .inspect:
                    Text(store.isLiveInspectMode ? "Click any element in the live preview." : "Toggle Inspect to pick an element.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textMuted))
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(rgb: p.bgSurface))
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    switch store.appDesigner.inspectorTab {
                    case .drift:
                        if let report {
                            if report.violations.isEmpty {
                                Text("Zero drift violations detected.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color(rgb: p.success))
                                    .padding(.vertical, 8)
                            } else {
                                ForEach(report.violations) { v in
                                    AdherenceViolationRow(violation: v, palette: p, isCompact: true)
                                }
                            }
                        } else {
                            Text("No adherence report yet for \(repo.fullName).")
                                .font(.system(size: 12))
                                .foregroundStyle(Color(rgb: p.textMuted))
                                .padding(.vertical, 8)
                        }
                    case .critique:
                        if let critique {
                            if critique.annotations.isEmpty {
                                Text("No visual defects detected at \(store.appDesigner.viewport.label).")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color(rgb: p.success))
                                    .padding(.vertical, 8)
                            } else {
                                ForEach(critique.annotations) { ann in
                                    critiqueAnnotationRow(ann, isSelected: store.appDesigner.selectedAnnotationID == ann.id, palette: p)
                                        .onTapGesture {
                                            store.appDesigner.selectedAnnotationID = ann.id
                                        }
                                }
                            }
                        } else {
                            Text("Run Visual Critique while the preview is running to check clipping, contrast, hit targets, and geometry.")
                                .font(.system(size: 12))
                                .foregroundStyle(Color(rgb: p.textMuted))
                                .padding(.vertical, 8)
                        }
                    case .inspect:
                        liveInspectPanel(palette: p)
                    }
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(rgb: p.bgCanvas))

            HStack(spacing: 8) {
                switch store.appDesigner.inspectorTab {
                case .drift:
                    FerroSecondaryButton(
                        title: "Heal Drift…",
                        palette: p,
                        isDisabled: store.projectDesignSystem == nil
                    ) {
                        let count = report?.violationCount ?? 0
                        let summary = "\(count) violation\(count == 1 ? "" : "s") in \(repo.fullName)"
                        Task {
                            _ = await store.startWizard(
                                flow: .healAppDrift,
                                goal: "Heal \(summary)",
                                initialDraft: WizardAccumulatedDraft(
                                    designSystem: store.projectDesignSystem,
                                    repoFullNames: [repo.fullName],
                                    summaryTrail: [summary]
                                )
                            )
                        }
                    }
                    FerroPrimaryButton(
                        title: "Patch Drift",
                        palette: p,
                        isDisabled: store.projectDesignSystem == nil || (report?.violationCount ?? 0) == 0
                    ) {
                        driftPatchRepo = repo
                    }
                case .critique:
                    FerroPrimaryButton(
                        title: "Auto-Fix",
                        palette: p,
                        isDisabled: store.projectDesignSystem == nil || (critique?.annotations.isEmpty ?? true)
                    ) {
                        if let patch = store.buildCritiqueFixPatch(for: repo.fullName) {
                            critiquePatchTarget = CritiquePatchTarget(repo: repo, patch: patch)
                        }
                    }
                case .inspect:
                    FerroPrimaryButton(
                        title: "Commit to Design System",
                        palette: p,
                        isDisabled: store.projectDesignSystem == nil || editTokenName.trimmingCharacters(in: .whitespaces).isEmpty || editTokenValue.trimmingCharacters(in: .whitespaces).isEmpty
                    ) {
                        let name = editTokenName.trimmingCharacters(in: .whitespacesAndNewlines)
                        let val = editTokenValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.commitLiveTokenOverride(tokenName: name, value: val, lightMode: store.designSystemPreviewLightMode)
                        inspectCommitMessage = "Committed \(name) = \(val)"
                    }
                }
                Spacer()
            }
            .padding(12)
            .background(Color(rgb: p.bgSurface))
            .overlay(alignment: .top) {
                Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
            }
        }
    }

    private func critiqueAnnotationRow(_ ann: VisualCritiqueAnnotation, isSelected: Bool, palette p: ThemePalette) -> some View {
        let toneRGB: PaletteRGB = {
            switch ann.severity {
            case .error: return p.danger
            case .warning: return p.warning
            case .info: return p.textSecondary
            }
        }()
        let tone = Color(rgb: toneRGB)
        let pinFg: Color = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#ffffff"), toneRGB) >= 4.5
            ? .white
            : Color(rgb: PaletteRGB(hex: "#0b0d12"))
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("\(ann.index)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(pinFg)
                    .frame(width: 18, height: 18)
                    .background(tone)
                    .clipShape(Circle())
                StatusTag(ann.severity.rawValue.capitalized, tone: tone, cornerRadius: p.radiusSm)
                Spacer(minLength: 4)
                Text(Self.humanCritiqueCategory(ann.category))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .lineLimit(1)
            }
            Text(ann.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(rgb: p.textPrimary))
            Text(ann.detail)
                .font(.system(size: 11))
                .foregroundStyle(Color(rgb: p.textSecondary))
                .fixedSize(horizontal: false, vertical: true)
            if !ann.cssSelector.isEmpty {
                Text(ann.cssSelector)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if !ann.suggestedFix.isEmpty {
                Text("Fix: \(ann.suggestedFix)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(rgb: isSelected ? p.bgElevated : p.bgSurface))
        .overlay(
            RoundedRectangle(cornerRadius: p.radiusSm + 2)
                .stroke(isSelected ? tone : Color(rgb: p.borderSubtle), lineWidth: isSelected ? 1.5 : 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
    }

    @ViewBuilder
    private func liveInspectPanel(palette p: ThemePalette) -> some View {
        if let snap = store.inspectedElement {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("<\(snap.tag)>")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text(snap.selector)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .lineLimit(2)
                        .truncationMode(.middle)
                    if !snap.text.isEmpty {
                        Text("\"\(snap.text)\"")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .lineLimit(2)
                    }
                }

                // Computed style summary
                VStack(alignment: .leading, spacing: 4) {
                    inspectKeyValue("Color", snap.computedColorHex, swatch: snap.computedColorHex, palette: p)
                    inspectKeyValue("Background", snap.computedBackgroundHex, swatch: snap.computedBackgroundHex, palette: p)
                    inspectKeyValue("Radius", "\(Int(snap.computedRadiusPx))px", swatch: nil, palette: p)
                    inspectKeyValue("Padding", snap.computedPadding, swatch: nil, palette: p)
                }
                .padding(8)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))

                if !snap.violatedProperties.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("VIOLATIONS")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.warning))
                        ForEach(snap.violatedProperties, id: \.self) { prop in
                            Text("• \(prop)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                        }
                    }
                }

                if !snap.matchedTokens.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("MATCHED TOKENS")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textMuted))
                        ForEach(snap.matchedTokens.keys.sorted(), id: \.self) { key in
                            inspectKeyValue(key, snap.matchedTokens[key] ?? "", swatch: snap.matchedTokens[key], palette: p)
                        }
                    }
                }

                Divider().overlay(Color(rgb: p.borderSubtle))

                // Live CSS Custom-Property editor
                VStack(alignment: .leading, spacing: 8) {
                    Text("LIVE OVERRIDE")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textMuted))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("CSS variable").font(.system(size: 10.5)).foregroundStyle(Color(rgb: p.textSecondary))
                        TextField("--color-accent", text: $editVarName)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Design token").font(.system(size: 10.5)).foregroundStyle(Color(rgb: p.textSecondary))
                        TextField("color.accent", text: $editTokenName)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Value").font(.system(size: 10.5)).foregroundStyle(Color(rgb: p.textSecondary))
                        HStack(spacing: 6) {
                            if editTokenValue.hasPrefix("#") {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color(rgb: PaletteRGB(hex: editTokenValue)))
                                    .frame(width: 22, height: 22)
                                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(rgb: p.borderStrong), lineWidth: 1))
                            }
                            TextField("#347cff", text: $editTokenValue)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                                .onChange(of: editTokenValue) { _, newVal in
                                    guard store.liveRepoURL != nil else { return }
                                    let v = editVarName.trimmingCharacters(in: .whitespacesAndNewlines)
                                    let val = newVal.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if v.hasPrefix("--"), !val.isEmpty {
                                        Task { try? await store.applyAppPreviewCSSOverride(variable: v, value: val) }
                                    }
                                }
                        }
                    }
                    if !inspectCommitMessage.isEmpty {
                        Text(inspectCommitMessage)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.success))
                    }
                }
            }
        } else {
            Text("Enable Inspect and click any rendered element in the live preview to see computed styles, matched tokens, and live CSS overrides.")
                .font(.system(size: 12))
                .foregroundStyle(Color(rgb: p.textMuted))
                .padding(.vertical, 8)
        }
    }

    private func inspectKeyValue(_ key: String, _ value: String, swatch: String?, palette p: ThemePalette) -> some View {
        HStack(spacing: 6) {
            Text(key)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Color(rgb: p.textMuted))
                .lineLimit(1)
            Spacer(minLength: 4)
            if let swatch, swatch.hasPrefix("#"), swatch.count >= 4 {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(rgb: PaletteRGB(hex: swatch)))
                    .frame(width: 11, height: 11)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(rgb: p.borderStrong), lineWidth: 0.7))
            }
            Text(value.isEmpty ? "—" : value)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Color(rgb: p.textPrimary))
                .lineLimit(1)
        }
    }

    private func liveAppFrame(ds: DesignSystemModel, tokens t: ResolvedDesignTokens, target: String) -> some View {
        let isCompact = target == "Chat Inline 360px" || target == "iOS / Android"
        let mult = CGFloat(t.density.spacingMultiplier)
        let frameRadius: CGFloat = t.prefersSquareGeometry ? 0 : (target == "macOS · SwiftUI" ? 8 : 12)
        let sectionSpacing: CGFloat = round((isCompact ? 12 : 18) * mult)
        let framePadding: CGFloat = round((isCompact ? 14 : 20) * mult)
        let colSpacing: CGFloat = round(16 * mult)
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

            VStack(alignment: .leading, spacing: sectionSpacing) {
                // Hero banner inside live app frame
                VStack(alignment: .leading, spacing: round(6 * mult)) {
                    Text("\(target.uppercased()) · \(ds.name.uppercased()) v\(ds.version) · \(t.density.label.uppercased())")
                        .font(t.monoFont(size: 10.5, weight: .medium))
                        .tracking(1.0)
                        .foregroundStyle(t.accentText)
                    Text(ds.tagline.isEmpty ? ds.name : ds.tagline)
                        .font(t.displayFont(size: isCompact ? 18 : 24, weight: .semibold))
                        .foregroundStyle(t.textPrimary)
                    Text("\(ds.tokens.count) tokens · \(ds.typeScale.count) type styles · \(t.density.label) (\(t.density.rowHeightPx)px rows · \(String(format: "%.2g×", t.density.spacingMultiplier)) spacing) · \(t.prefersSquareGeometry ? "square 0px" : "rounded \(Int(t.radiusControl))px")")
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
                    HStack(alignment: .top, spacing: colSpacing) {
                        VStack(alignment: .leading, spacing: round(14 * mult)) {
                            FerroUIDynamicControl(controlId: "DataTable", spec: tableSpec, tokens: t) { evt in lastAction = evt }
                            FerroUIDynamicControl(controlId: "InlineConfirm", spec: confirmSpec, tokens: t) { evt in lastAction = evt }
                        }
                        .frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: round(14 * mult)) {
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
            .padding(framePadding)

            // Bottom live status bar
            FerroUIDynamicControl(controlId: "StatusBar", spec: statusBarSpec, tokens: t) { evt in
                lastAction = evt
            }
        }
        .background(t.canvas)
        .overlay(RoundedRectangle(cornerRadius: frameRadius).stroke(t.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: frameRadius))
    }

    private struct CritiquePinCluster: Identifiable {
        let id: String
        var center: CGPoint
        var annotations: [VisualCritiqueAnnotation]
        var hasError: Bool { annotations.contains { $0.severity == .error } }
        var hasWarning: Bool { annotations.contains { $0.severity == .warning } }
    }

    private func clusterCritiquePins(_ annotations: [VisualCritiqueAnnotation], in size: CGSize) -> [CritiquePinCluster] {
        let radius: CGFloat = 28
        var clusters: [CritiquePinCluster] = []
        for ann in annotations {
            let px = max(20, min(max(20, size.width - 20), CGFloat(ann.xPct / 100.0) * size.width))
            let py = max(16, min(max(16, size.height - 16), CGFloat(ann.yPct / 100.0) * size.height))
            let pt = CGPoint(x: px, y: py)
            if let idx = clusters.firstIndex(where: { hypot($0.center.x - pt.x, $0.center.y - pt.y) <= radius }) {
                clusters[idx].annotations.append(ann)
                let count = CGFloat(clusters[idx].annotations.count)
                clusters[idx].center = CGPoint(
                    x: (clusters[idx].center.x * (count - 1) + pt.x) / count,
                    y: (clusters[idx].center.y * (count - 1) + pt.y) / count
                )
            } else {
                clusters.append(CritiquePinCluster(id: ann.id, center: pt, annotations: [ann]))
            }
        }
        return clusters
    }

    private static func humanCritiqueCategory(_ raw: String) -> String {
        switch raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
        case "off_system_color", "off-system-color", "color": return "Off-system color"
        case "off_scale_radius", "off-scale-radius", "radius", "square_geometry": return "Off-scale radius"
        case "clipped_text", "clipping", "overflow": return "Clipped text"
        case "contrast", "contrast_failure", "low_contrast": return "Low contrast"
        case "hit_target", "tiny_hit_target": return "Small hit target"
        case "multiple_primary_ctas", "duplicate_cta", "cta": return "Multiple CTAs"
        case "guardrail_violation": return "Guardrail violation"
        default:
            let cleaned = raw.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
            return cleaned.prefix(1).uppercased() + cleaned.dropFirst()
        }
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

struct LocalPreviewWebView: NSViewRepresentable {
    let url: URL
    var controller: LocalPreviewWebController? = nil
    /// Below 1 the page lays out wider than the view and is scaled down to fit it.
    var pageZoom: CGFloat = 1
    var isInspectMode: Bool = false
    var onInspectMessage: ((String) -> Void)? = nil

    final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
        weak var target: Coordinator?
        init(target: Coordinator) { self.target = target }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.handleScriptMessage(message)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastURL: URL? = nil
        var lastInspectMode: Bool = false
        var onInspectMessage: ((String) -> Void)? = nil
        weak var controller: LocalPreviewWebController? = nil

        func handleScriptMessage(_ message: WKScriptMessage) {
            guard message.name == "ferroInspect",
                  let body = message.body as? String else { return }
            Task { @MainActor in
                onInspectMessage?(body)
            }
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            controller?.pageWillLoad()
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            controller?.pageDidLoad()
            if lastInspectMode {
                controller?.setInspectMode(enabled: true)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard let target = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            if LocalPreviewURLPolicy.allows(target) {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = LocalPreviewURLPolicy.allows(url)
        let contentController = WKUserContentController()
        let handler = WeakScriptHandler(target: context.coordinator)
        contentController.add(handler, name: "ferroInspect")
        cfg.userContentController = contentController

        let web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = context.coordinator
        web.setValue(false, forKey: "drawsBackground")
        context.coordinator.controller = controller
        context.coordinator.onInspectMessage = onInspectMessage
        controller?.webView = web
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        context.coordinator.controller = controller
        context.coordinator.onInspectMessage = onInspectMessage
        controller?.webView = web
        if abs(web.pageZoom - pageZoom) > 0.001 {
            web.pageZoom = pageZoom
        }
        if context.coordinator.lastURL != url {
            context.coordinator.lastURL = url
            controller?.pageWillLoad()
            guard LocalPreviewURLPolicy.allows(url) else { return }
            if url.isFileURL {
                web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            } else {
                web.load(URLRequest(url: url))
            }
        }
        if context.coordinator.lastInspectMode != isInspectMode {
            context.coordinator.lastInspectMode = isInspectMode
            controller?.setInspectMode(enabled: isInspectMode)
        }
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
