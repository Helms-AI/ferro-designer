import Foundation

public enum DesignerJobTools: StudioToolModule {
    public static let tools: [StudioTool] = [delegate, control, rollout, rolloutSet, rolloutRecord]

    private static let delegate = StudioTool(StudioCapabilityDescriptor(
        id: .designerDelegate, cliVerb: "designer", cliSubverb: "delegate", category: "assistant",
        summary: "Queue one read-only Designer draft. Poll designer_progress with its job_id.",
        mutatesDisk: true,
        inputProperties: [
            "project": ToolInput.text("Project ID"),
            "thread_id": ToolInput.text("Thread with the current brief"),
            "request_id": ToolInput.text("Unique ID for this request. Reuse for identical retries."),
            "brief_revision": ToolInput.integer("Revision from designer_progress"),
            "task": ToolInput.text("Design task to answer in text"),
            "acceptance_tests": ToolInput.list("Criteria to check in the answer"),
            "allowed_effects": ToolInput.list("Only draft is supported"),
            "specialist": ToolInput.text("direction, brand, interface, usability, illustration, motion, accessibility, implementation or review"),
            "review_models": ToolInput.list("One or two distinct local reviewers. Requires approval in Designer."),
            "refinement_passes": ToolInput.integer("Maximum revisions after independent review, 0 to 2"),
            "max_calls": ToolInput.integer("One by default. A local review needs a total call limit up to 9."),
            "max_spend_usd": ToolInput.number("Optional Claude budget in USD. Other models refuse a dollar cap."),
            "max_tool_calls": ToolInput.integer("Zero. Drafts have no access to tools."),
            "timeout_seconds": ToolInput.integer("Maximum model time from 1 to 300 seconds, default 60"),
            "require_approval": ToolInput.flag("Wait for approval in Designer before requesting the draft")
        ],
        requiredInputs: ["project", "thread_id", "request_id", "brief_revision", "task"],
        requiresRunningApp: true
    )) { context in
        guard context.origin.isExternal else { throw StudioToolError.failed("The assistant cannot delegate to itself.") }
        let args = context.arguments
        try validate(args, for: .designerDelegate)
        guard let revision = try args.int("brief_revision", in: 1...Int.max) else {
            throw StudioToolError.missingArgument("brief_revision")
        }
        if args["allowed_effects"] != nil, args.textList("allowed_effects") != ["draft"] {
            throw StudioToolError.invalidArgument(name: "allowed_effects", reason: "only draft is supported")
        }
        let review = try DesignerReviewLimits(args)
        _ = try args.int("max_tool_calls", in: 0...0)
        let task = try args.requiredText("task")
        let acceptance = args.textList("acceptance_tests") ?? []
        guard task.count <= 8_000, acceptance.count <= 20, acceptance.allSatisfy({ $0.count <= 500 }),
              task == SecretRedactor.redact(task), acceptance == acceptance.map(SecretRedactor.redact) else {
            throw StudioToolError.invalidArgument(name: "task", reason: "use a short task and criteria without credentials")
        }
        let request = try DesignerJobRequest(
            project: args.requiredText("project"), thread: args.requiredText("thread_id"), caller: caller(context),
            requestID: requestID(args), task: task, revision: revision, acceptance: acceptance,
            requiresApproval: review != nil || args.bool("require_approval") == true,
            timeout: args.int("timeout_seconds", in: 1...300) ?? 60,
            maxSpendUSD: args.double("max_spend_usd", in: 0.01...100),
            specialist: args.choice("specialist", DesignerSpecialist.self), review: review)
        return try receipt(context.store.delegateDesignerJob(request))
    }

    private static let control = StudioTool(StudioCapabilityDescriptor(
        id: .designerControl, cliVerb: "designer", cliSubverb: "control", category: "assistant",
        summary: "Pause, resume or cancel one Designer job. Review decisions in Designer.",
        mutatesDisk: true,
        inputProperties: [
            "project": ToolInput.text("Project ID"),
            "job_id": ToolInput.text("Designer job ID"),
            "request_id": ToolInput.text("Unique ID for this control request"),
            "action": ToolInput.text("pause, resume or cancel")
        ],
        requiredInputs: ["project", "job_id", "request_id", "action"], requiresRunningApp: true
    )) { context in
        guard context.origin.isExternal else { throw StudioToolError.failed("Only external callers can control jobs here.") }
        let args = context.arguments
        try validate(args, for: .designerControl)
        guard let command = try args.choice("action", DesignerJobCommand.self), command != .takeOver else {
            throw StudioToolError.invalidArgument(name: "action", reason: "expected pause, resume or cancel")
        }
        return try receipt(context.store.controlDesignerJob(
            id: args.requiredText("job_id"), command: command, project: args.requiredText("project"),
            requestID: requestID(args), caller: caller(context)))
    }

    @MainActor
    static func progress(_ context: StudioToolContext) throws -> StudioToolOutput {
        let args = context.arguments
        let project = try args.requiredText("project")
        let id = try args.requiredText("job_id")
        let after = try args.int("cursor", in: 0...Int.max) ?? 0
        let limit = try args.int("limit", in: 1...200) ?? 100
        guard let job = try context.store.designerJobLedger.read().first(where: { $0.id == id && $0.projectID == project }),
              args.text("thread_id").map({ $0 == job.threadID }) ?? true else {
            throw StudioToolError.notFound(kind: "Designer job", id: id)
        }
        guard after <= job.checkpoints.count else {
            throw StudioToolError.invalidArgument(name: "cursor", reason: "past the end of this job")
        }
        let events = job.checkpoints.dropFirst(after).prefix(limit)
        let cursor = events.last?.cursor ?? after
        return [
            "project": .string(project), "thread_id": .string(job.threadID), "job_id": .string(job.id),
            "state": .string(job.state.rawValue), "message": .string(job.message),
            "events": try ToolValue(encoding: Array(events)), "next_cursor": .int(cursor),
            "has_more": .bool(cursor < job.checkpoints.count), "result": .text(job.result),
            "comparison": try ToolValue(encoding: job.comparison),
            "pending_approval": .text(job.pendingApproval?.summary)
        ]
    }

    static func validate(_ args: StudioToolArguments, for id: StudioCapabilityID) throws {
        let properties = StudioCapabilityCatalog.descriptor(for: id)?.inputProperties ?? [:]
        for (key, value) in args.values where !["data_dir", "json"].contains(key) {
            guard let type = properties[key]?["type"] else {
                throw StudioToolError.invalidArgument(name: key, reason: "unsupported job option")
            }
            switch (type, value) {
            case ("array", .array(let strings)) where strings.allSatisfy({ if case .string = $0 { true } else { false } }):
                continue
            case ("integer", .number), ("number", .number), ("boolean", .bool):
                continue
            case (_, .string) where args.text(key) != nil:
                continue
            default:
                throw StudioToolError.invalidArgument(name: key, reason: "expected \(type)")
            }
        }
    }

    @MainActor
    static func caller(_ context: StudioToolContext) -> String {
        context.origin.rawValue + "/" + SecretRedactor.redact(String(context.clientName.prefix(80)))
    }

    static func requestID(_ args: StudioToolArguments) throws -> String {
        let id = try args.requiredText("request_id")
        guard id.count <= 160, id == SecretRedactor.redact(id) else {
            throw StudioToolError.invalidArgument(name: "request_id", reason: "use a short, non-sensitive ID")
        }
        return id
    }

    private static func receipt(_ receipt: DesignerJobReceipt) -> StudioToolOutput {
        [
            "request_id": .string(receipt.requestID), "job_id": .string(receipt.jobID),
            "state": .string(receipt.checkpoint.state.rawValue), "next_cursor": .int(receipt.checkpoint.cursor),
            "message": .string(receipt.checkpoint.message)
        ]
    }
}
