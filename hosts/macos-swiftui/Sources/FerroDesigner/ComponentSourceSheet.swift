import SwiftUI
import FerroDesignerKit

/// Shows every file the design system's components become in one repository, and what changes
/// in each. Nothing is written until the person presses the button, and then only on a new branch.
struct ComponentSourceSheet: View {
    @Bindable var store: StudioStore
    let repo: LinkedRepo
    @Environment(\.dismiss) private var dismiss

    @State private var plan: ComponentSourcePlan? = nil
    /// Why there is nothing to review.
    @State private var problem: String? = nil
    @State private var focusedPath: String? = nil
    @State private var isOpening = false
    @State private var opened: GitHubPRSummary? = nil
    @State private var failure: String? = nil

    private var focused: ComponentSourceFile? {
        plan?.files.first { $0.path == focusedPath } ?? plan?.pending.first ?? plan?.files.first
    }

    private var canOpenPR: Bool {
        !store.policy.readOnlyDefault && store.policy.allowStorageSync
    }

    var body: some View {
        let p = store.activePalette
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Write Components to Repository")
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

            if let plan {
                if !canOpenPR {
                    boxed(palette: p) {
                        HStack(spacing: 8) {
                            Image(systemName: "lock.shield")
                                .foregroundStyle(Color(rgb: p.warning))
                            Text("Read-only policy is active. Enable Storage Sync in Settings → CLI / MCP & Audit to open a pull request.")
                                .font(.system(size: 12))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                HStack(alignment: .top, spacing: 12) {
                    fileList(plan, palette: p)
                        .frame(width: 268)
                    filePane(palette: p)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 360)

                if let tierNote = plan.tierNote {
                    Text(tierNote)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(pullRequestNote(plan))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    outcome(plan, palette: p)
                    Spacer()
                    FerroPrimaryButton(
                        title: isOpening ? "Opening…" : "Open PR",
                        palette: p,
                        isDisabled: !canOpenPR || plan.pending.isEmpty || isOpening || opened != nil,
                        isLoading: isOpening
                    ) {
                        open()
                    }
                }
            } else {
                boxed(palette: p) {
                    Text(problem ?? "Reading the repository…")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(8)
                }
            }
        }
        .padding(20)
        .frame(width: 820)
        .background(Color(rgb: p.bgSurface))
        .onAppear(perform: load)
    }

    // MARK: - Actions

    private func load() {
        do {
            let made = try store.componentSourcePlan(for: repo.fullName)
            plan = made
            focusedPath = (made.pending.first ?? made.files.first)?.path
        } catch {
            problem = error.localizedDescription
        }
    }

    private func open() {
        isOpening = true
        failure = nil
        Task {
            switch await store.openComponentSourcePR(for: repo.fullName) {
            case .success(let pr): opened = pr
            case .failure(let error): failure = error.errorDescription ?? "The pull request was not opened."
            }
            isOpening = false
        }
    }

    // MARK: - Text

    private var subtitle: String {
        guard let plan else { return repo.fullName }
        return "\(plan.systemName) → \(plan.repoFullName) · \(plan.target.dialect.label)"
    }

    private func pullRequestNote(_ plan: ComponentSourcePlan) -> String {
        let hasBrief = plan.files.contains { $0.path == ComponentSource.placementsFileName }
        let pages = hasBrief
            ? "No page changes: \(ComponentSource.placementsFileName) says where each placed component goes."
            : "No page changes."
        return "The pull request opens from a new branch, \(plan.branch). The local checkout stays on that branch. \(pages)"
    }

    // MARK: - Parts

    @ViewBuilder
    private func outcome(_ plan: ComponentSourcePlan, palette p: ThemePalette) -> some View {
        if let opened {
            Text(opened.number > 0 ? "PR #\(opened.number) opened · \(opened.url)" : "Pull request opened · \(opened.url)")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color(rgb: p.success))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        } else if let failure {
            // Git answers in several lines. The first one says what failed; the rest is in the tooltip.
            Text(failure.split(whereSeparator: \.isNewline).first.map(String.init) ?? failure)
                .font(.system(size: 11.5))
                .foregroundStyle(Color(rgb: p.danger))
                .lineLimit(2)
                .help(failure)
        } else {
            Text(plan.summary)
                .font(.system(size: 11.5))
                .foregroundStyle(Color(rgb: p.textMuted))
        }
    }

    private func fileList(_ plan: ComponentSourcePlan, palette p: ThemePalette) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(plan.files) { file in
                    fileRow(file, palette: p)
                }
            }
        }
    }

    private func fileRow(_ file: ComponentSourceFile, palette p: ThemePalette) -> some View {
        let isFocused = focused?.path == file.path
        let name = file.path.split(separator: "/").last.map(String.init) ?? file.path
        let folder = String(file.path.dropLast(name.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return Button {
            focusedPath = file.path
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 11.5, weight: isFocused ? .semibold : .medium, design: .monospaced))
                    .foregroundStyle(Color(rgb: file.change == .unchanged ? p.textSecondary : p.textPrimary))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(folder.isEmpty ? file.changeLabel : "\(file.changeLabel) · \(folder)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(isFocused ? Color(rgb: p.bgElevated) : Color(rgb: p.bgCanvas))
        .overlay(
            RoundedRectangle(cornerRadius: p.radiusSm)
                .stroke(isFocused ? Color(rgb: p.accent) : Color(rgb: p.borderSubtle), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
        .help(file.path)
    }

    @ViewBuilder
    private func filePane(palette p: ThemePalette) -> some View {
        if let file = focused {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(file.path)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(file.path)
                    Spacer()
                    Text(file.changeLabel)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textMuted))
                }
                // The brief is prose, so it wraps and no sentence ends outside the pane.
                // Code keeps its lines and scrolls sideways, as in the sync review.
                ScrollView(file.path.hasSuffix(".md") ? .vertical : [.vertical, .horizontal]) {
                    // A changed file shows what changes. A new or an unchanged file shows itself.
                    Text(file.change == .changed ? file.diff : file.content)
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

    private func boxed<Content: View>(palette p: ThemePalette, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(rgb: p.bgCanvas))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
    }
}
