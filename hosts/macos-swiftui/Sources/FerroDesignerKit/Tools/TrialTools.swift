import Foundation

/// Combinations of design choices: planned, tried and judged.
public enum TrialTools: StudioToolModule {
    public static let tools: [StudioTool] = [suggest, save, list, delete]

    private static let verdicts = TrialVerdict.allCases.map(\.rawValue).joined(separator: ", ")
    private static let axisInputs = Dictionary(uniqueKeysWithValues: DesignAxis.allCases.map {
        ($0.rawValue, ToolInput.text("Choice for \($0.rawValue), such as \($0.options.prefix(4).joined(separator: ", "))"))
    })

    private static func choices(_ arguments: StudioToolArguments) -> [DesignAxis: String] {
        var found: [DesignAxis: String] = [:]
        for axis in DesignAxis.allCases {
            if let text = arguments.text(axis.rawValue).map(PathValidator.slugify), !text.isEmpty { found[axis] = text }
        }
        return found
    }

    private static let suggest = StudioTool(StudioCapabilityDescriptor(
        id: .trialSuggest, cliVerb: "trial", cliSubverb: "suggest", category: "knowledge",
        summary: "Suggest combinations of layout, medium, motion, type, palette and interaction that were not tried yet. Choices that only failed are left out",
        mutatesDisk: false,
        inputProperties: axisInputs.merging([
            "count": ToolInput.integer("Combinations to return, 1 to 24 (default 6)"),
            "seed": ToolInput.integer("Another number gives other combinations (default 0)")
        ]) { first, _ in first }
    )) { context in
        let found = context.store.suggestTrials(count: try context.arguments.int("count", in: 1...24) ?? 6, fixed: choices(context.arguments),
                                                seed: try context.arguments.int("seed", in: 0...1_000_000) ?? 0)
        return ["suggestions": .array(try found.map { try ToolValue(encoding: $0) })]
    }

    private static let save = StudioTool(StudioCapabilityDescriptor(
        id: .trialSave, cliVerb: "trial", cliSubverb: "save", category: "knowledge",
        summary: "Plan a combination, or record how it turned out. Notes and sources are added to what is there; other fields left out keep their value",
        mutatesDisk: true,
        inputProperties: axisInputs.merging([
            "id": ToolInput.text("Trial ID to change (default: made from the subject)"), "subject": ToolInput.text("Site or screen it is tried on"),
            "verdict": ToolInput.text("\(verdicts) (default planned). A judged trial needs a note"),
            "notes": ToolInput.list("What was seen, and at which size"), "sources": ToolInput.list("Web pages that gave the idea")
        ]) { first, _ in first }
    )) { context in
        let arguments = context.arguments
        let id = PathValidator.slugify(try arguments.text("id") ?? arguments.requiredText("subject"))
        guard !id.isEmpty else { throw StudioToolError.invalidArgument(name: "subject", reason: "needs letters or digits") }
        var trial = context.store.designTrials.first { $0.id == id }
            ?? DesignTrial(id: id, subject: arguments.text("subject") ?? id, choices: [:], verdict: .planned, notes: [], sources: [])
        trial.subject = arguments.text("subject") ?? trial.subject
        for (axis, option) in choices(arguments) { trial.choices[axis.rawValue] = option }
        trial.verdict = try arguments.choice("verdict", TrialVerdict.self) ?? trial.verdict
        for note in try arguments.decode("notes", as: [String].self) ?? [] where !trial.notes.contains(note) { trial.notes.append(note) }
        for source in try arguments.decode("sources", as: [String].self) ?? [] where !trial.sources.contains(source) { trial.sources.append(source) }
        if trial.choices.isEmpty { throw StudioToolError.missingArgument("layout, medium, motion, type, palette or interaction") }
        if trial.verdict != .planned, trial.notes.isEmpty { throw StudioToolError.missingArgument("notes") }
        try context.store.saveTrials { all in
            if let index = all.firstIndex(where: { $0.id == id }) { all[index] = trial } else { all.insert(trial, at: 0) }
        }
        return ["trial": try ToolValue(encoding: trial)]
    }

    private static let list = StudioTool(StudioCapabilityDescriptor(
        id: .trialList, cliVerb: "trial", cliSubverb: "list", category: "knowledge",
        summary: "Show the trials, and how often each choice turned out good, neutral or bad", mutatesDisk: false,
        inputProperties: ["verdict": ToolInput.text("Only \(verdicts)")]
    )) { context in
        let verdict = try context.arguments.choice("verdict", TrialVerdict.self)
        let trials = context.store.designTrials.filter { verdict == nil || $0.verdict == verdict }
        return ["trials": .array(try trials.map { try ToolValue(encoding: $0) }),
                "choices": .array(try context.store.trialTallies.map { try ToolValue(encoding: $0) })]
    }

    private static let delete = StudioTool(StudioCapabilityDescriptor(
        id: .trialDelete, cliVerb: "trial", cliSubverb: "delete", category: "knowledge",
        summary: "Delete a trial", mutatesDisk: true,
        inputProperties: ["id": ToolInput.text("Trial ID")], requiredInputs: ["id"], requiresConfirmation: true
    )) { context in
        let id = try context.arguments.requiredText("id")
        guard context.store.designTrials.contains(where: { $0.id == id }) else { throw StudioToolError.notFound(kind: "trial", id: id) }
        try context.store.saveTrials { $0.removeAll { $0.id == id } }
        return ["deleted": .string(id)]
    }
}
