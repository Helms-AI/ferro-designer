import SwiftUI
import FerroDesignerKit

/// One thread's current direction. Feedback is sent to the thread without asking a model.
struct DesignerBriefView: View {
    @Bindable var store: StudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var feedback = ""
    @State private var selection: DesignerThreadEvent?
    @State private var errorMessage: String?
    @State private var saved = false
    @State private var showingDirections = false
    @State private var showingEvidence = false

    private var palette: ThemePalette { store.activePalette }
    private var events: [DesignerThreadEvent] { store.activeDesignerEvents }
    private var revisions: [DesignerThreadEvent] {
        var seen: Set<[String]> = []
        return events.reversed().filter { event in
            guard let name = event.artifactID, let revision = event.revision else { return false }
            return seen.insert([name, revision]).inserted
        }
    }
    private var empty: Bool { feedback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        if showingDirections, let brief = store.activeDesignerBrief {
            DesignerDirectionsView(store: store, brief: brief) { showingDirections = false }
        } else if showingEvidence, let brief = store.activeDesignerBrief {
            DesignerEvidenceView(store: store, brief: brief) { showingEvidence = false }
        } else {
            briefContent
        }
    }

    private var briefContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                BezierBrandMark(palette: palette).frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Design brief").font(.title3.weight(.semibold))
                    if let brief = store.activeDesignerBrief {
                        Text("\(store.activeProject?.name ?? "Project") · Revision \(brief.revision)")
                            .foregroundStyle(Color(rgb: palette.textSecondary)).font(.callout)
                    }
                }
                Spacer()
                FerroSecondaryButton(title: "Done", palette: palette) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(20)
            Divider()
            if let brief = store.activeDesignerBrief {
                ScrollView {
                    VStack(alignment: .leading, spacing: 17) {
                        DesignerJobList(store: store, brief: brief)
                        lines("Goals", brief.outcomes)
                        HStack(spacing: 10) {
                            FerroSecondaryButton(title: "Explore directions", palette: palette) { showingDirections = true }
                            FerroSecondaryButton(title: "Review evidence", palette: palette) { showingEvidence = true }
                        }
                        lines("Keep in the design", brief.constraints)
                        lines("References", brief.references)
                        lines("Participants", store.activeDesignerParticipants)
                        if let question = store.activeDesignerQuestion { lines("Open question", [question]) }
                        if let note = events.last(where: { $0.kind == .feedback }) { lines("Latest feedback", [note.message]) }
                        revisionList
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                }
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    Text("Feedback").font(.headline)
                    TextField("What should Designer keep or change?", text: $feedback, axis: .vertical)
                        .lineLimit(2...5)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Feedback")
                        .onChange(of: feedback) { _, _ in if !feedback.isEmpty { saved = false } }
                    HStack(spacing: 12) {
                        Text(errorMessage ?? (saved ? "Shared with this thread." :
                            (empty ? "Add a note to share with this thread." : "This note goes to everyone in this thread.")))
                            .foregroundStyle(Color(rgb: errorMessage == nil ? palette.textSecondary : palette.danger))
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        FerroPrimaryButton(title: "Share feedback", palette: palette, isDisabled: empty) { share() }
                            .fixedSize()
                    }
                }
                .padding(20)
                .background(Color(rgb: palette.bgSurface))
            } else {
                ContentUnavailableView("Brief unavailable", systemImage: "doc.text")
            }
        }
        .frame(width: 540, height: 570)
        .background(Color(rgb: palette.bgCanvas))
        .foregroundStyle(Color(rgb: palette.textPrimary))
        .onChange(of: store.activeAssistantThreadID) { _, _ in dismiss() }
    }

    @ViewBuilder
    private func lines(_ title: String, _ values: [String]) -> some View {
        if !values.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                    Text(value)
                        .textSelection(.enabled)
                        .foregroundStyle(Color(rgb: palette.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder private var revisionList: some View {
        if !revisions.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Pin feedback to a revision").font(.headline)
                ForEach(revisions) { event in
                    let title = "\(event.artifactID ?? "") · \(event.revision ?? "")"
                    let selected = selection?.artifactID == event.artifactID && selection?.revision == event.revision
                    Button { selection = selected ? nil : event } label: {
                        Label(title, systemImage: selected ? "pin.fill" : "pin")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(Color(rgb: palette.bgElevated), in: RoundedRectangle(cornerRadius: palette.radiusSm))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    private func share() {
        do {
            try store.postDesignerFeedback(feedback, artifactID: selection?.artifactID, revision: selection?.revision)
            errorMessage = nil
            feedback = ""
            saved = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
