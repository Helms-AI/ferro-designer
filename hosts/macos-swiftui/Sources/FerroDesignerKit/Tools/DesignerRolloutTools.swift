import Foundation

extension DesignerJobTools {
    static let rollout = StudioTool(StudioCapabilityDescriptor(
        id: .designerRollout, cliVerb: "designer", cliSubverb: "rollout", category: "assistant",
        summary: "Check whether the project accepts Designer jobs and read local counts without prompts.",
        mutatesDisk: false, inputProperties: ["project": ToolInput.text("Project ID")],
        requiredInputs: ["project"]
    )) { context in
        try validate(context.arguments, for: .designerRollout)
        return try context.store.designerRollout(project: context.arguments.requiredText("project"))
    }

    static let rolloutSet = StudioTool(StudioCapabilityDescriptor(
        id: .designerRolloutSet, cliVerb: "designer", cliSubverb: "rollout-set", category: "assistant",
        summary: "Open this project's Designer queue, drain accepted jobs or stop and discard unfinished drafts.",
        mutatesDisk: true,
        inputProperties: [
            "project": ToolInput.text("Project ID"),
            "mode": ToolInput.text("open, drain or stop"),
            "request_id": ToolInput.text("Unique ID for this decision. Reuse only for an identical retry.")
        ],
        requiredInputs: ["project", "mode", "request_id"], requiresConfirmation: true
    )) { context in
        guard context.origin.isExternal else { throw StudioToolError.failed("The assistant cannot change job intake.") }
        let args = context.arguments
        try validate(args, for: .designerRolloutSet)
        guard let mode = try args.choice("mode", DesignerRolloutMode.self) else {
            throw StudioToolError.missingArgument("mode")
        }
        return try context.store.designerRollout(
            project: args.requiredText("project"),
            change: DesignerRolloutChange(caller: caller(context), requestID: requestID(args), action: .mode(mode)))
    }

    static let rolloutRecord = StudioTool(StudioCapabilityDescriptor(
        id: .designerRolloutRecord, cliVerb: "designer", cliSubverb: "rollout-record", category: "assistant",
        summary: "Record one confirmed local pilot observation. Omit unmeasured fields.",
        mutatesDisk: true, inputProperties: [
            "project": ToolInput.text("Project ID"),
            "request_id": ToolInput.text("Unique pilot sample ID. Reuse only for an identical retry."),
            "duplicate_effects": ToolInput.integer("Duplicate effects observed on replay"),
            "wrong_project_writes": ToolInput.integer("Verified writes in another project"),
            "false_visual_alarms": ToolInput.integer("Visual findings dismissed after inspection"),
            "interrupted_jobs_recovered": ToolInput.integer("Interrupted jobs confirmed recovered"),
            "seconds_to_first_useful_recommendation": ToolInput.number("Seconds until a reviewer found a useful recommendation"),
            "cost_usd": ToolInput.number("Observed total cost, paired with accepted_revisions"),
            "accepted_revisions": ToolInput.integer("Revisions accepted for this cost, including zero")
        ],
        requiredInputs: ["project", "request_id"], requiresConfirmation: true
    )) { context in
        guard context.origin.isExternal else { throw StudioToolError.failed("Only an external reviewer can report outcomes.") }
        let args = context.arguments
        try validate(args, for: .designerRolloutRecord)
        let counts = 0...1_000_000
        let sample = try DesignerPilotSample(
            duplicateEffects: args.int("duplicate_effects", in: counts),
            wrongProjectWrites: args.int("wrong_project_writes", in: counts),
            falseVisualAlarms: args.int("false_visual_alarms", in: counts),
            interruptedJobsRecovered: args.int("interrupted_jobs_recovered", in: counts),
            secondsToFirstUsefulRecommendation: args.double("seconds_to_first_useful_recommendation", in: 0...31_536_000),
            costUSD: args.double("cost_usd", in: 0...1_000_000),
            acceptedRevisions: args.int("accepted_revisions", in: counts))
        guard (sample.costUSD == nil) == (sample.acceptedRevisions == nil) else {
            throw StudioToolError.failed("Provide cost_usd and accepted_revisions together.")
        }
        guard sample.costUSD != nil || sample.secondsToFirstUsefulRecommendation != nil ||
            sample.duplicateEffects != nil || sample.wrongProjectWrites != nil ||
            sample.falseVisualAlarms != nil || sample.interruptedJobsRecovered != nil else {
            throw StudioToolError.failed("Provide at least one measured pilot outcome.")
        }
        return try context.store.designerRollout(
            project: args.requiredText("project"),
            change: DesignerRolloutChange(caller: caller(context), requestID: requestID(args), action: .pilot(sample)))
    }
}
