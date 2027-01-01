import Foundation

struct DesignerDraftPlan {
    let scope: DesignerJobScope
    let prompt: String
    let target: ResolvedDispatchTarget
    let context: AssistantContext
}

extension StudioStore {
    func designerDraftPlan(for request: DesignerJobRequest) throws -> DesignerDraftPlan {
        guard !policy.pauseExternalMcpWrites else { throw StudioToolError.failed("External writes are paused.") }
        guard let project = projects.first(where: { $0.id == request.project }),
              let system = designSystems.first(where: { $0.id == project.designSystemId }) else {
            throw StudioToolError.failed("Select a project with a design system and an existing Designer brief.")
        }
        let brief = try designerJobThreads.brief(store: self, project: request.project, thread: request.thread)
        guard brief.revision == request.revision else { throw StudioToolError.failed("Read the current brief before delegating.") }
        let specialty = request.specialist?.route ?? CapabilityDispatchResolver.classify(prompt: request.task, screen: .designSystem).first ?? .uiDesignEye
        guard let target = assistantTargets(for: [specialty]).first, let run = target.modelRun else {
            throw StudioToolError.failed("Connect a supported model in Designer before delegating.")
        }
        var context = AssistantContext(
            screen: .designSystem, executionMode: executionMode, palette: activePalette, project: project,
            designSystem: system, routes: routes, routedSpecialty: target.specialty, accessMode: .readOnly,
            timeoutSeconds: TimeInterval(request.timeout))
        context.modelRun = run
        try request.review?.validate(lead: run, groups: providerGroups, director: executionMode == .director)
        guard request.maxSpendUSD == nil || run.harness == .claude else {
            throw StudioToolError.failed("Choose Claude for a model request with a dollar limit.")
        }
        context.draftBudget = DesignerDraftBudget(maxSpendUSD: request.maxSpendUSD)
        let remembered = brandDirectionNotes(projectID: request.project, systemID: system.id)
        let digest = try designerDigest([DesignerIdentity.current.instructions, brief.instructions, remembered,
                                         request.specialist?.focus ?? "", run.effort ?? "", activePalette.id.rawValue])
        let scope = DesignerJobScope(
            instructionsDigest: digest,
            systemID: system.id, systemVersion: system.computeLockSha256(), decision: brief.decision,
            model: run.modelID, harness: run.harness.rawValue, directorReview: executionMode == .director)
        let prompt = """
        \(brief.instructions)
        \(remembered)
        \(request.specialist?.focus ?? "")
        Write a single design draft in plain text. Do not invoke tools, apply changes or issue actions.
        Task
        \(request.task)
        Acceptance criteria
        \(request.acceptance.joined(separator: "\n"))
        """
        return DesignerDraftPlan(scope: scope, prompt: prompt, target: target, context: context)
    }

    /// The task belongs to the app, never to the terminal's request or connection.
    func scheduleDesignerJob(_ job: DesignerJob) {
        guard job.state == .queued, designerJobWorkers[job.id] == nil else { return }
        let id = job.id
        designerJobWorkers[id] = Task { @MainActor [weak self] in
            await Task.yield()
            guard let self else { return }
            defer { self.designerJobWorkers[id] = nil }
            do {
                guard let lease = try self.designerJobLedger.lease(for: id) else { return }
                defer { withExtendedLifetime(lease) {} }
                try await self.runDesignerDraft(id)
            } catch {
                self.log("designer", "Unable to save this draft. Reopen Designer to reconcile local work.")
            }
        }
    }

    private func runDesignerDraft(_ id: String) async throws {
        var plan: DesignerDraftPlan?
        let job = try changeDesignerJob(id) { job in
            guard job.state == .queued else { return }
            guard let current = try? designerDraftPlan(for: job.request), current.scope == job.scope else {
                job.end(.interrupted, "This draft no longer matches its brief, design system, permissions or model.")
                return
            }
            if job.draft != nil { return }
            guard job.startedAt == nil else {
                job.end(.interrupted, "Check the earlier model request before starting another.")
                return
            }
            if job.request.requiresApproval || job.scope.directorReview {
                guard let approval = job.approved, approval.expiresAt > Date(), approval.jobID == id,
                      approval.scope == job.scope, approval.request == job.request else {
                    job.end(.interrupted, "The model approval has expired. Review a new request.")
                    return
                }
            }
            plan = current
            job.startedAt = Date()
            job.record(.running, "Drafting with \(current.target.modelLabel).")
        }
        if job.state == .queued, job.draft != nil {
            try completeDesignerDraft(id)
            return
        }
        guard let plan else { return }
        let deadline = Task { @MainActor [weak self] in
            try await Task.sleep(for: .seconds(job.request.timeout))
            try Task.checkCancellation()
            try self?.expireDesignerDraft(id)
        }
        defer { deadline.cancel() }
        let initial = await assistantEngine.respond(
            prompt: plan.prompt, modelID: plan.target.modelID, modelLabel: plan.target.modelLabel, context: plan.context)
        let answer = try await reviewDesignerDraft(job, plan: plan, initial: initial)
        let updated = try changeDesignerJob(id) { job in
            guard !job.state.isTerminal else { return }
            if let started = job.startedAt, Date().timeIntervalSince(started) >= Double(job.request.timeout) {
                job.end(.failed, "The model time limit expired.")
                return
            }
            guard (try? designerDraftPlan(for: job.request).scope) == job.scope else {
                job.end(.interrupted, "This draft was superseded. Review the latest brief and decisions.")
                return
            }
            switch answer {
            case .failure(let error):
                job.end(.failed, SecretRedactor.redact(String(error.localizedDescription.prefix(500))))
            case .success(let reply):
                let text = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty, text.count <= 24_000, reply.toolCalls.isEmpty, reply.proposal == nil else {
                    job.end(.failed, "The model did not return a usable text draft.")
                    return
                }
                job.draft = SecretRedactor.redact(text)
                if job.state.canResume {
                    job.record(job.state, "Draft held. Resume to add it to the conversation.")
                } else {
                    job.record(.queued, "Draft saved. Adding it to the conversation.")
                }
            }
        }
        if updated.state == .queued { try completeDesignerDraft(id) }
    }

    private func expireDesignerDraft(_ id: String) throws {
        let job = try changeDesignerJob(id) { job in
            if !job.state.isTerminal, job.draft == nil { job.end(.failed, "The model time limit expired.") }
        }
        if job.state == .failed { designerJobWorkers[id]?.cancel() }
    }

    /// Save the result before delivery. The conversation store accepts the same
    /// publication key on recovery even if the previous acknowledgement was lost.
    private func completeDesignerDraft(_ id: String) throws {
        let job = try changeDesignerJob(id) { job in
            guard job.state == .queued, let draft = job.draft else { return }
            job.result = draft
            job.publicationPending = true
            job.end(.completed, "Draft ready.")
        }
        try deliverDesignerDraft(job)
    }

    private func deliverDesignerDraft(_ job: DesignerJob) throws {
        guard job.publicationPending else { return }
        // Serialize publication with a stop from another client. A queued snapshot can be stale.
        try changeDesignerJob(job.id) { current in
            guard current.publicationPending else { return }
            guard (try? designerDraftPlan(for: current.request).scope) == current.scope else {
                current.publicationPending = false
                current.result = nil
                current.end(.interrupted, "The conversation changed before delivery.")
                return
            }
            try designerJobThreads.publish(current, in: self)
            current.publicationPending = false
        }
    }

    func reconcileDesignerJobs() throws {
        designerJobs = try designerJobLedger.recoverApprovals()
        for snapshot in designerJobs {
            if snapshot.publicationPending {
                try deliverDesignerDraft(snapshot)
                continue
            }
            guard !snapshot.state.isTerminal, let lease = try designerJobLedger.lease(for: snapshot.id) else { continue }
            defer { withExtendedLifetime(lease) {} }
            let job = try changeDesignerJob(snapshot.id) { job in
                guard !job.state.isTerminal else { return }
                if job.startedAt != nil, job.draft == nil {
                    job.end(.interrupted, "Designer stopped during a model request. Check its outcome before trying again.")
                } else if let approval = job.pendingApproval,
                          approval.expiresAt <= Date() || (try? designerDraftPlan(for: job.request).scope) != job.scope {
                    job.end(.interrupted, "This model approval is no longer valid.")
                }
            }
            scheduleDesignerJob(job)
        }
    }
}
