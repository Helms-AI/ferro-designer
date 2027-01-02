import SwiftUI
import FerroDesignerKit

/// Shows what a sync changes in each repository of the project. It opens pull requests only
/// for the repositories the person leaves checked, and only when they press the button.
struct SyncReviewSheet: View {
    @Bindable var store: StudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var repos: [ReviewedRepo] = []
    @State private var selected: Set<String> = []
    @State private var focusedName: String? = nil
    @State private var isSyncing: Bool = false
    @State private var outcomes: [String: BatchSyncOutcome] = [:]

    /// One repository's pending change, read once when the sheet opens.
    private struct ReviewedRepo: Identifiable {
        let diff: RepoDiffResult
        let syncPath: String
        let effect: String
        var id: String { diff.fullName }
    }

    private var focused: ReviewedRepo? {
        repos.first { $0.id == focusedName } ?? repos.first
    }

    private var canSyncPR: Bool {
        !store.policy.readOnlyDefault && store.policy.allowStorageSync
    }

    /// The checked repositories that have no pull request from this sheet yet.
    private var targets: [String] {
        repos.map(\.id).filter { selected.contains($0) && outcomes[$0]?.succeeded != true }
    }

    private var linkedCount: Int {
        store.activeProject?.repos.count ?? 0
    }

    /// Linked repositories that have no checkout or no token file to compare.
    private var uncomparedCount: Int {
        (store.activeProject?.repos ?? []).filter { ($0.localPath ?? "").isEmpty || $0.syncPath.isEmpty }.count
    }

    var body: some View {
        let p = store.activePalette
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Review Sync")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                FerroSecondaryButton(title: "Close", palette: p) { dismiss() }
            }

            if !canSyncPR {
                note("Read-only policy is active. Enable Storage Sync in Settings → CLI / MCP & Audit to open pull requests.", icon: "lock.shield", palette: p)
            }

            if repos.isEmpty {
                Text(emptyText)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(rgb: p.bgCanvas))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            } else {
                HStack(alignment: .top, spacing: 12) {
                    repoList(palette: p)
                        .frame(width: 268)
                    changePane(palette: p)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 360)

                Text(pullRequestNote)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Text(selectionCue)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(rgb: p.textMuted))
                    Spacer()
                    FerroPrimaryButton(
                        title: isSyncing ? "Opening…" : (targets.count > 1 ? "Open \(targets.count) Sync PRs" : "Open Sync PR"),
                        palette: p,
                        isDisabled: !canSyncPR || targets.isEmpty || isSyncing,
                        isLoading: isSyncing
                    ) {
                        let names = targets
                        Task {
                            isSyncing = true
                            for outcome in await store.openBatchSyncPRs(repoFullNames: names) {
                                outcomes[outcome.repoFullName] = outcome
                            }
                            isSyncing = false
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 820)
        .background(Color(rgb: p.bgSurface))
        .onAppear(perform: load)
    }

    private func load() {
        let linked = store.activeProject?.repos ?? []
        repos = store.pendingSyncDiffs().map { diff in
            ReviewedRepo(
                diff: diff,
                syncPath: linked.first { $0.fullName == diff.fullName }?.syncPath ?? "",
                effect: store.tokenFileSync(for: diff.fullName)?.effect ?? ""
            )
        }
        selected = Set(repos.map(\.id))
        focusedName = repos.first?.id
    }

    // MARK: - Text

    private var subtitle: String {
        guard let system = store.projectDesignSystem, let project = store.activeProject else {
            return "No project or design system is selected."
        }
        let change = "\(repos.count) of \(linkedCount) linked repositor\(linkedCount == 1 ? "y" : "ies") change\(repos.count == 1 ? "s" : "")"
        return "\(system.name) v\(system.version) → \(project.name) · \(change)"
    }

    private var emptyText: String {
        let name = store.projectDesignSystem?.name ?? "the design system"
        let base = "Every repository that can be compared already holds \(name)'s values."
        return uncomparedCount == 0 ? base : "\(base) \(uncomparedNote)"
    }

    private var uncomparedNote: String {
        uncomparedCount == 1
            ? "1 linked repository is not cloned or has no token file set, so it is not compared."
            : "\(uncomparedCount) linked repositories are not cloned or have no token file set, so they are not compared."
    }

    private var pullRequestNote: String {
        guard let plan = store.projectDesignSystem?.syncPullRequestPlan else { return "" }
        let files = plan.companionFiles.joined(separator: " and ")
        let note = "Each pull request opens from a new branch, \(plan.branch), and also writes \(files). The local checkout stays on that branch."
        return uncomparedCount == 0 ? note : "\(note) \(uncomparedNote)"
    }

    private var selectionCue: String {
        if isSyncing { return "Opening pull requests…" }
        if selected.isEmpty { return "Select a repository to sync." }
        if targets.isEmpty { return "Every selected repository has a pull request." }
        return "\(targets.count) selected"
    }

    // MARK: - Parts

    private func note(_ text: String, icon: String, palette p: ThemePalette) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(Color(rgb: p.warning))
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(Color(rgb: p.textSecondary))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(rgb: p.bgCanvas))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
    }

    private func repoList(palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button("Select All") { selected = Set(repos.map(\.id)) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(rgb: p.accentText))
                Text("·")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: p.textMuted))
                Button("None") { selected.removeAll() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                Spacer()
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(repos) { repo in
                        repoRow(repo, palette: p)
                    }
                }
            }
        }
    }

    private func repoRow(_ repo: ReviewedRepo, palette p: ThemePalette) -> some View {
        let isChecked = selected.contains(repo.id)
        let isFocused = focused?.id == repo.id
        return HStack(alignment: .top, spacing: 8) {
            Button {
                if isChecked { selected.remove(repo.id) } else { selected.insert(repo.id) }
            } label: {
                Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(rgb: isChecked ? p.accent : p.textMuted))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Include \(repo.id)")
            .accessibilityValue(isChecked ? "Selected" : "Not selected")

            Button {
                focusedName = repo.id
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(repo.id)
                        .font(.system(size: 11.5, weight: isFocused ? .semibold : .medium, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    outcomeLine(for: repo, palette: p)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .background(isFocused ? Color(rgb: p.bgElevated) : Color(rgb: p.bgCanvas))
        .overlay(
            RoundedRectangle(cornerRadius: p.radiusSm)
                .stroke(isFocused ? Color(rgb: p.accent) : Color(rgb: p.borderSubtle), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
    }

    @ViewBuilder
    private func outcomeLine(for repo: ReviewedRepo, palette p: ThemePalette) -> some View {
        if let outcome = outcomes[repo.id] {
            if outcome.succeeded {
                Text(outcome.prNumber.map { "PR #\($0) opened" } ?? "Pull request opened")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color(rgb: p.success))
            } else {
                // Git answers in several lines. The first one says what failed; the rest is in the tooltip.
                let message = outcome.error ?? "The pull request was not opened."
                Text(message.split(whereSeparator: \.isNewline).first.map(String.init) ?? message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(rgb: p.danger))
                    .lineLimit(2)
                    .help(message)
            }
        } else {
            Text(repo.diff.summary)
                .font(.system(size: 10.5))
                .foregroundStyle(Color(rgb: p.textMuted))
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func changePane(palette p: ThemePalette) -> some View {
        if let repo = focused {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(repo.syncPath)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Text(repo.diff.summary)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textMuted))
                }
                if !repo.effect.isEmpty {
                    Text(repo.effect)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
                ScrollView([.vertical, .horizontal]) {
                    Text(repo.diff.diffPreview.isEmpty ? "No line diff is available for this file." : repo.diff.diffPreview)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                        .textSelection(.enabled)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(rgb: p.bgCanvas))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            }
        }
    }
}
