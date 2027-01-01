import SwiftUI
import FerroDesignerKit

/// A detail route in the brief sheet. Changing threads closes the old evidence with it.
struct DesignerEvidenceView: View {
    @Bindable var store: StudioStore
    let brief: DesignerBrief
    let back: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var evidence: DesignerEvidence?
    @State private var selection: String?
    @State private var failure: String?

    private var palette: ThemePalette { store.activePalette }
    private var secondary: Color { Color(rgb: palette.textSecondary) }
    private var screen: CGSize { NSScreen.main?.visibleFrame.size ?? CGSize(width: 1360, height: 830) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                BezierBrandMark(palette: palette).frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Review evidence").font(.title3.weight(.semibold))
                    Text("\(store.activeProject?.name ?? "Project") · Saved in this thread")
                        .lineLimit(1).truncationMode(.middle).foregroundStyle(secondary)
                }
                Spacer()
                FerroSecondaryButton(title: "Back to brief", palette: palette, action: back)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20).padding(.vertical, 15)
            Divider()
            if let evidence {
                if evidence.reviews.isEmpty && evidence.drafts.isEmpty {
                    ContentUnavailableView("No evidence in this thread", systemImage: "doc.text.magnifyingglass",
                        description: Text("Reviews and staged drafts saved for this brief will appear here."))
                } else {
                    split(evidence)
                }
            } else if let failure {
                ContentUnavailableView("Evidence unavailable", systemImage: "doc.text", description: Text(failure))
            } else {
                ProgressView("Loading evidence…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: min(1024, screen.width - 72), height: min(676, screen.height - 108))
        .background(Color(rgb: palette.bgCanvas))
        .foregroundStyle(Color(rgb: palette.textPrimary))
        .task(id: brief.threadID) {
            do {
                let records = try await store.designerEvidence(for: brief)
                selection = records.reviews.first?.id ?? records.drafts.first?.id
                evidence = records
            } catch { failure = error.localizedDescription }
        }
        .onChange(of: store.activeDesignerBrief) { _, active in if active != brief { dismiss() } }
    }

    private func split(_ evidence: DesignerEvidence) -> some View {
        HStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if !evidence.reviews.isEmpty {
                        heading("Reviews")
                        ForEach(evidence.reviews) { review in
                            row(review.id, kind: "Review", title: review.title, detail: review.summary,
                                symbol: review.passed == false && review.status == "completed" ? "exclamationmark.triangle" : "photo")
                        }
                    }
                    if !evidence.drafts.isEmpty {
                        heading("Staged changes")
                        ForEach(evidence.drafts) { draft in
                            row(draft.id, kind: "Draft", title: draft.title, detail: draft.request.page, symbol: "doc.text")
                        }
                    }
                }.padding(10)
            }
            .frame(width: max(180, min(230, screen.width - 552)))
            .background(Color(rgb: palette.bgSurface))
            Divider()
            if let review = evidence.reviews.first(where: { $0.id == selection }) {
                DesignerReviewDetail(review: review, reviews: evidence.reviews, palette: palette).id(review.id)
            } else if let draft = evidence.drafts.first(where: { $0.id == selection }) {
                StagedDraftDetail(store: store, draft: draft).id(draft.id)
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.callout.weight(.semibold)).foregroundStyle(secondary)
            .padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 5)
    }

    private func row(_ id: String, kind: String, title: String, detail: String, symbol: String) -> some View {
        let selected = id == selection
        return Button { selection = id } label: {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: symbol).frame(width: 16).foregroundStyle(selected ? Color(rgb: palette.accent) : secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).fontWeight(.medium)
                    Text(detail).font(.callout).foregroundStyle(secondary)
                }
                .lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10).background(selected ? Color(rgb: palette.bgElevated) : Color.clear,
                                  in: RoundedRectangle(cornerRadius: palette.radiusSm))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(kind) \(title)")
        .accessibilityValue(detail)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("\(title) · \(detail)")
    }
}

private extension DesignerHandoff {
    var title: String { "\(request.artifactID) · \(request.revision)" }
}

private struct StagedDraftDetail: View {
    let store: StudioStore
    let draft: DesignerHandoff
    @State private var checking = false
    @State private var checked = false
    @State private var failure: String?

    private var palette: ThemePalette { store.activePalette }
    private var secondary: Color { Color(rgb: palette.textSecondary) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(draft.title).font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    FerroPrimaryButton(title: checking ? "Checking…" : "Recheck draft", palette: palette, isLoading: checking) {
                        Task { await recheck() }
                    }.fixedSize()
                }
                Text("\(draft.request.repo)  /  \(draft.request.page)").font(.system(.callout, design: .monospaced))
                    .foregroundStyle(secondary).textSelection(.enabled)
                if let failure {
                    Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(Color(rgb: palette.warning))
                } else if checked {
                    Label("Source and review match this draft.", systemImage: "checkmark.circle")
                } else {
                    Text("Rechecking reads the project and review. No files will change.").foregroundStyle(secondary)
                }
                Divider()
                if !draft.issues.isEmpty {
                    Text(draft.status == "guidance" ? "Manual steps" : "Needs attention").font(.headline)
                    ForEach(Array(draft.issues.enumerated()), id: \.offset) { _, issue in Text(issue) }
                }
                if !draft.diff.isEmpty {
                    Text("Proposed changes").font(.headline)
                    ScrollView(.horizontal) {
                        Text(diff).font(.system(.callout, design: .monospaced)).lineSpacing(3)
                            .fixedSize().textSelection(.enabled).padding(12)
                    }
                    .background(Color(rgb: palette.bgSurface), in: RoundedRectangle(cornerRadius: palette.radiusSm))
                }
                Text("Checks to run").font(.headline)
                ForEach(Array(draft.acceptance.enumerated()), id: \.offset) { _, check in
                    Text("•  \(check)").foregroundStyle(secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(22)
        }
    }

    private var diff: AttributedString {
        var result = AttributedString()
        for line in draft.diff.split(separator: "\n", omittingEmptySubsequences: false) {
            var text = AttributedString(String(line) + "\n")
            if line.hasPrefix("+++") || line.hasPrefix("---") || line.hasPrefix("@@") { text.foregroundColor = secondary }
            else if line.hasPrefix("+") { text.foregroundColor = Color(rgb: palette.success) }
            else if line.hasPrefix("-") { text.foregroundColor = Color(rgb: palette.danger) }
            result.append(text)
        }
        return result
    }

    private func recheck() async {
        guard !checking else { return }
        checking = true
        checked = false
        failure = nil
        defer { checking = false }
        do {
            _ = try await store.verifyDesignerHandoff(projectID: draft.request.projectID, repo: draft.request.repo, draftID: draft.id)
            checked = true
        } catch { failure = error.localizedDescription }
    }
}
