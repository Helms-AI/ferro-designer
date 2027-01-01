import Foundation

enum DesignerRolloutMode: String, CaseIterable, Codable {
    case open, drain, stop
}

struct DesignerRolloutChange: Codable, Equatable {
    enum Action: Codable, Equatable {
        case mode(DesignerRolloutMode)
        case pilot(DesignerPilotSample)
    }

    let caller: String
    let requestID: String
    let action: Action
}

struct DesignerPilotSample: Codable, Equatable {
    let duplicateEffects: Int?
    let wrongProjectWrites: Int?
    let falseVisualAlarms: Int?
    let interruptedJobsRecovered: Int?
    let secondsToFirstUsefulRecommendation: Double?
    let costUSD: Double?
    let acceptedRevisions: Int?
}

/// Persist decisions in the same transaction as job submission and completion.
struct DesignerProjectRollout: Codable, Equatable {
    var changes: [DesignerRolloutChange] = []
    var replayedJobs: Set<String> = []
    var mode: DesignerRolloutMode {
        for change in changes.reversed() {
            if case .mode(let mode) = change.action { return mode }
        }
        return .open
    }

    var samples: [DesignerPilotSample] {
        changes.compactMap { change in
            if case .pilot(let sample) = change.action { return sample }
            return nil
        }
    }

    mutating func apply(_ change: DesignerRolloutChange) throws -> Bool {
        if let previous = changes.first(where: { $0.requestID == change.requestID }) {
            guard previous == change else {
                throw StudioToolError.invalidArgument(name: "request_id", reason: "already used with different inputs")
            }
            return false
        }
        changes.append(change)
        return true
    }
}

extension StudioStore {
    func designerRollout(project: String, change: DesignerRolloutChange? = nil) throws -> StudioToolOutput {
        guard projects.contains(where: { $0.id == project }) else {
            throw StudioToolError.notFound(kind: "project", id: project)
        }
        var replayed = false
        let records: DesignerJobLedger.Records
        if let change {
            records = try designerJobLedger.transact { records in
                var rollout = records.rollout(project)
                guard try rollout.apply(change) else {
                    replayed = true
                    return
                }
                records.save(rollout, for: project)
                guard change.action == .mode(.stop) else { return }
                for index in records.jobs.indices where records.jobs[index].projectID == project {
                    guard records.jobs[index].unfinished else { continue }
                    records.jobs[index].approved = nil
                    records.jobs[index].result = nil
                    records.jobs[index].publicationPending = false
                    records.jobs[index].end(.cancelled, "Designer jobs stopped for this project.")
                }
            }
            designerJobs = records.jobs
            if !replayed, change.action == .mode(.stop) {
                for job in records.jobs where job.projectID == project && job.state == .cancelled {
                    designerJobWorkers[job.id]?.cancel()
                }
            }
        } else {
            records = try designerJobLedger.records()
        }
        let rollout = records.rollout(project)
        let jobs = records.jobs.filter { $0.projectID == project }
        return [
            "project": .string(project), "mode": .string(rollout.mode.rawValue), "replayed": .bool(replayed),
            "accepting_jobs": .bool(rollout.mode == .open),
            "unfinished": .int(jobs.filter(\.unfinished).count),
            "metrics": DesignerJobMetrics(jobs: jobs, replayedJobs: rollout.replayedJobs, samples: rollout.samples).value
        ]
    }
}

private extension DesignerJob {
    var unfinished: Bool { !state.isTerminal || publicationPending }
}

/// Keep ledger measurements separate from explicitly reported pilot outcomes.
private struct DesignerJobMetrics {
    private struct Request: Hashable {
        let thread: String
        let requestID: String
    }

    let jobs: [DesignerJob]
    let replayedJobs: Set<String>
    let samples: [DesignerPilotSample]

    private var medianSecondsToDraft: ToolValue {
        let times = jobs.compactMap { job -> Double? in
            guard job.state == .completed, !job.publicationPending,
                  let start = job.checkpoints.first, let end = job.checkpoints.last else { return nil }
            return max(0, end.timestamp.timeIntervalSince(start.timestamp))
        }
        return median(times)
    }

    private func median(_ values: [Double]) -> ToolValue {
        let times = values.sorted()
        guard !times.isEmpty else { return .null }
        return .number((times[(times.count - 1) / 2] + times[times.count / 2]) / 2)
    }

    private func total(_ key: KeyPath<DesignerPilotSample, Int?>) -> ToolValue {
        let values = samples.compactMap { $0[keyPath: key] }
        return values.isEmpty ? .null : .int(values.reduce(0, +))
    }

    private var costPerAcceptedRevision: ToolValue {
        let accepted = samples.compactMap(\.acceptedRevisions).reduce(0, +)
        guard accepted > 0 else { return .null }
        return .number(samples.compactMap(\.costUSD).reduce(0, +) / Double(accepted))
    }

    var value: ToolValue {
        let dispatched = jobs.filter { $0.startedAt != nil }
        let requests = Set(dispatched.map { Request(thread: $0.threadID, requestID: $0.request.requestID) })
        return [
            "unique_jobs": .int(Set(jobs.map(\.id)).count),
            "replayed_jobs": .int(replayedJobs.intersection(jobs.map(\.id)).count),
            "duplicate_dispatches": .int(dispatched.count - requests.count),
            "publication_pending": .int(jobs.filter(\.publicationPending).count),
            "completed": .int(jobs.filter { $0.state == .completed && !$0.publicationPending }.count),
            "cancelled": .int(jobs.filter { $0.state == .cancelled }.count),
            "interrupted": .int(jobs.filter { $0.state == .interrupted }.count),
            "failed": .int(jobs.filter { $0.state == .failed }.count),
            "median_seconds_to_draft": medianSecondsToDraft,
            "pilot_samples": .int(samples.count),
            "duplicate_effects": total(\.duplicateEffects), "wrong_project_writes": total(\.wrongProjectWrites),
            "false_visual_alarms": total(\.falseVisualAlarms), "interrupted_jobs_recovered": total(\.interruptedJobsRecovered),
            "median_seconds_to_first_useful_recommendation": median(samples.compactMap(\.secondsToFirstUsefulRecommendation)),
            "cost_per_accepted_revision_usd": costPerAcceptedRevision
        ]
    }
}
