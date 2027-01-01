import Foundation

extension StudioStore {
    var designerJobLedger: DesignerJobLedger { DesignerJobLedger(root: persistence.rootURL) }

    /// Every transition reloads inside the journal lock. An old view of a different job
    /// must never replace a cancellation or a decision made in another window.
    @discardableResult
    func changeDesignerJob(_ id: String, _ change: (inout DesignerJob) throws -> Void) throws -> DesignerJob {
        var saved: DesignerJob?
        designerJobs = try designerJobLedger.update { jobs in
            guard let index = jobs.firstIndex(where: { $0.id == id }) else {
                throw StudioToolError.notFound(kind: "Designer job", id: id)
            }
            try change(&jobs[index])
            saved = jobs[index]
        }
        guard let saved else { throw StudioToolError.failed("Could not save this job.") }
        return saved
    }

    func delegateDesignerJob(_ request: DesignerJobRequest) throws -> DesignerJobReceipt {
        var submitted: DesignerJob?
        designerJobs = try designerJobLedger.transact { records in
            var rollout = records.rollout(request.project)
            if let existing = records.jobs.first(where: {
                $0.projectID == request.project && $0.threadID == request.thread && $0.request.requestID == request.requestID
            }) {
                guard existing.request == request else { throw Self.jobConflict }
                rollout.replayedJobs.insert(existing.id)
                records.save(rollout, for: request.project)
                submitted = existing
                return
            }
            guard rollout.mode == .open else {
                throw StudioToolError.failed("This project is in \(rollout.mode.rawValue) mode. New Designer jobs are disabled.")
            }
            let plan = try designerDraftPlan(for: request)
            var job = DesignerJob(id: UUID().uuidString, request: request, scope: plan.scope)
            job.prepare()
            records.jobs.insert(job, at: 0)
            submitted = job
        }.jobs
        guard let job = submitted, let first = job.checkpoints.first else {
            throw StudioToolError.failed("Could not load the job receipt.")
        }
        scheduleDesignerJob(job)
        return DesignerJobReceipt(jobID: job.id, requestID: request.requestID, checkpoint: first)
    }

    private static var jobConflict: StudioToolError {
        .invalidArgument(name: "request_id", reason: "already used with different inputs")
    }

    /// Only the native review can authorize a model call. The exact reviewed inputs
    /// and expiration are compared again when the worker starts.
    public func decideDesignerJob(_ approval: DesignerJobApproval, approve: Bool) throws {
        let job = try changeDesignerJob(approval.jobID) { job in
            guard job.state == .waitingForApproval, job.pendingApproval == approval,
                  job.scope == approval.scope, job.request == approval.request else {
                throw StudioToolError.failed("This decision is no longer pending.")
            }
            guard approve else {
                job.end(.cancelled, "The model request was declined.")
                return
            }
            guard approval.expiresAt > Date(), (try? designerDraftPlan(for: job.request).scope) == job.scope else {
                job.end(.interrupted, "The approval expired or the brief, design system or model changed. Review a new draft.")
                return
            }
            job.approved = approval
            job.pendingApproval = nil
            job.record(.queued, job.request.review == nil ? "Approved for one model request." : "Approved for the displayed local review limits.")
        }
        if job.state == .interrupted { throw StudioToolError.failed(job.message) }
        scheduleDesignerJob(job)
    }

    public func controlDesignerJob(id: String, command: DesignerJobCommand) throws {
        _ = try controlDesignerJob(id: id, command: command, project: nil, requestID: UUID().uuidString, caller: "native")
    }

    func controlDesignerJob(
        id: String, command: DesignerJobCommand, project: String?, requestID: String, caller: String
    ) throws -> DesignerJobReceipt {
        var cursor = 0
        let job = try changeDesignerJob(id) { job in
            if let project {
                guard project == job.projectID else { throw StudioToolError.notFound(kind: "Designer job", id: id) }
                if let prior = job.controls.first(where: { $0.requestID == requestID }) {
                    guard prior.command == command, prior.caller == caller else { throw Self.jobConflict }
                    cursor = prior.cursor
                    return
                }
                guard command != .takeOver, !(command == .resume && job.state == .waitingForInput) else {
                    throw StudioToolError.failed("Continue a takeover in Designer.")
                }
            }
            try job.apply(command)
            cursor = job.checkpoints.count
            if project != nil {
                job.controls.append(DesignerJobControl(requestID: requestID, caller: caller, command: command, cursor: cursor))
            }
        }
        if job.state.isTerminal { designerJobWorkers[id]?.cancel() }
        scheduleDesignerJob(job)
        guard cursor > 0, cursor <= job.checkpoints.count else { throw StudioToolError.failed("Missing job receipt.") }
        return DesignerJobReceipt(jobID: id, requestID: requestID, checkpoint: job.checkpoints[cursor - 1])
    }
}

private extension DesignerJob {
    mutating func apply(_ command: DesignerJobCommand) throws {
        switch command {
        case .cancel where !state.isTerminal:
            end(.cancelled, "Cancelled. Late answers will be discarded.")
        case .pause where state.canPause, .takeOver where !state.isTerminal && state != .waitingForInput:
            pendingApproval = nil
            if startedAt == nil { approved = nil }
            if command == .takeOver {
                record(.waitingForInput, "You have control. Resume in Designer or cancel the draft.")
            } else {
                record(.paused, startedAt == nil ? "Paused before dispatch." : "Paused. Any answer will be held for review.")
            }
        case .resume where state.canResume:
            if startedAt == nil {
                prepare()
            } else if draft != nil {
                record(.queued, "Ready to share the saved draft.")
            } else {
                record(.running, "Waiting for the existing model request.")
            }
        default:
            throw StudioToolError.failed("That action is unavailable while this job is \(state.label.lowercased()).")
        }
    }
}
