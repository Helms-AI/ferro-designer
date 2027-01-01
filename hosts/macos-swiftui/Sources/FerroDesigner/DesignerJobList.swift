import SwiftUI
import FerroDesignerKit

struct DesignerJobList: View {
    @Bindable var store: StudioStore
    let brief: DesignerBrief

    private var jobs: [DesignerJob] {
        store.designerJobs.filter { $0.threadID == brief.threadID && $0.projectID == brief.projectID }
    }

    var body: some View {
        let current = jobs.filter { !$0.state.isTerminal }
        let finished = jobs.filter { $0.state.isTerminal }
        if !jobs.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Delegated work").font(.headline)
                ForEach(current) { job in DesignerJobRow(store: store, job: job) }
                if let last = finished.first { DesignerJobRow(store: store, job: last) }
                if finished.count > 1 {
                    DisclosureGroup("Earlier work") {
                        ForEach(finished.dropFirst()) { job in DesignerJobRow(store: store, job: job) }
                    }
                }
            }
            Divider()
        }
    }
}

private struct DesignerJobRow: View {
    @Bindable var store: StudioStore
    let job: DesignerJob
    @State private var errorMessage: String?
    @State private var comparing = false

    private var palette: ThemePalette { store.activePalette }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(job.task).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text(job.state.label).foregroundStyle(Color(rgb: palette.textSecondary)).fixedSize()
            }
            if let approval = job.pendingApproval {
                Text(approval.summary).fixedSize(horizontal: false, vertical: true)
                TimelineView(.periodic(from: .now, by: 1)) { clock in
                    let expired = approval.expiresAt <= clock.date
                    HStack {
                        if expired {
                            Text("Expired. Request a new draft.")
                        } else {
                            Text("Expires at \(approval.expiresAt, style: .time)")
                        }
                        Spacer()
                        FerroSecondaryButton(title: "Decline", palette: palette) { decide(approval, approve: false) }
                        if !expired {
                            FerroSecondaryButton(title: "Approve once", palette: palette) { decide(approval, approve: true) }
                        }
                    }
                }
            } else {
                if !comparing {
                    Text(job.result ?? job.message)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                if job.state == .completed, let comparison = job.comparison { review(comparison) }
            }
            if !job.state.isTerminal {
                HStack(spacing: 10) {
                    if job.state.canPause { control("Pause", .pause) }
                    if job.state.canResume { control("Resume", .resume) }
                    if job.state != .waitingForInput { control("Take over", .takeOver) }
                    if job.pendingApproval == nil { control("Cancel draft", .cancel) }
                }
            }
            if let errorMessage {
                Text(errorMessage).foregroundStyle(Color(rgb: palette.danger))
            }
        }
        .font(.callout)
        .padding(12)
        .background(Color(rgb: palette.bgElevated), in: RoundedRectangle(cornerRadius: palette.radiusSm))
    }

    @ViewBuilder
    private func review(_ report: DesignerComparison) -> some View {
        Text(report.explanation)
            .foregroundStyle(Color(rgb: palette.textSecondary))
            .fixedSize(horizontal: false, vertical: true)
        let chosen = store.activeDesignerEvents.last(where: { $0.kind == .feedback })
        FerroSecondaryButton(title: comparing ? "Hide comparison" : "Compare drafts", palette: palette) {
            comparing.toggle()
        }
        if comparing {
            ForEach(Array(report.rounds.enumerated()), id: \.offset) { index, version in
                let name = "Draft \(index + 1)"
                let selected = chosen?.jobID == job.id && chosen?.revision == name
                Divider()
                VStack(alignment: .leading, spacing: 7) {
                    Text(index == report.best ? "\(name) · Retained" : name).font(.headline)
                    Text(version.draft).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    ForEach(version.critiques, id: \.reviewer) { critique in
                        Text("\(critique.reviewer) · \(critique.score) / 100")
                            .foregroundStyle(Color(rgb: palette.textSecondary))
                        Text(critique.evidence).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                    if selected {
                        Label("Your choice", systemImage: "checkmark")
                    } else {
                        FerroSecondaryButton(title: "Keep draft \(index + 1)", palette: palette) {
                            perform { try store.keepDesignerDraft(jobID: job.id, round: index) }
                        }
                    }
                }
            }
        }
    }

    private func control(_ title: String, _ command: DesignerJobCommand) -> some View {
        FerroSecondaryButton(title: title, palette: palette) {
            perform { try store.controlDesignerJob(id: job.id, command: command) }
        }
    }

    private func decide(_ approval: DesignerJobApproval, approve: Bool) {
        perform { try store.decideDesignerJob(approval, approve: approve) }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
