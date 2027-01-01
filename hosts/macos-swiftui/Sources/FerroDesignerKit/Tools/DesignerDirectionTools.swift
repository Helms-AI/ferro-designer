import Foundation

public enum DesignerDirectionTools: StudioToolModule {
    public static let tools: [StudioTool] = [explore, board]

    private static let explore = StudioTool(StudioCapabilityDescriptor(
        id: .designerExplore, cliVerb: "designer", cliSubverb: "explore", category: "brand",
        summary: "Compare two or three local design directions on a shared brief and fixed copy without running a model.",
        mutatesDisk: true,
        inputProperties: [
            "project": ToolInput.text("Existing project ID"),
            "thread_id": ToolInput.text("Project conversation ID"),
            "brief_revision": ToolInput.integer("Positive revision of the supplied brief"),
            "request_id": ToolInput.text("Unique request ID. Reuse for identical retries."),
            "brief": ToolInput.text("Design goals, voice and constraints"),
            "audience": ToolInput.text("Who should use it"),
            "headline": ToolInput.text("Headline shared by all directions"),
            "body": ToolInput.text("Body copy shared by all directions"),
            "action": ToolInput.text("Primary action label"),
            "product": ToolInput.text("Brand product for the chosen mark"),
            "references": ToolInput.list("Local evidence and attribution. Links are never fetched."),
            "exclusions": ToolInput.list("Things to avoid"),
            "lesson_ids": ToolInput.list("Specific design lessons to consider"),
            "trial_ids": ToolInput.list("Existing design trials for comparison"),
            "rights": ToolInput.text("Source of permission for the artwork, for review only"),
            "directions": ToolInput.integer("2 or 3, default 3"),
            "widths": ToolInput.list("One to six distinct preview widths in pixels", items: "integer")
        ],
        requiredInputs: ["project", "thread_id", "request_id", "brief_revision", "brief", "headline", "body", "action"]
    )) { context in
        let args = context.arguments
        guard let revision = try args.int("brief_revision", in: 1...Int.max) else {
            throw StudioToolError.missingArgument("brief_revision")
        }
        let input = try DirectionRequest(
            project: args.requiredText("project"), thread: args.requiredText("thread_id"), revision: revision,
            requestID: args.requiredText("request_id"), brief: args.requiredText("brief"), audience: args.text("audience") ?? "",
            headline: args.requiredText("headline"), body: args.requiredText("body"), action: args.requiredText("action"),
            product: args.text("product"), references: args.decode("references", as: [String].self) ?? [],
            exclusions: args.decode("exclusions", as: [String].self) ?? [],
            lessonIDs: args.decode("lesson_ids", as: [String].self) ?? [],
            trialIDs: args.decode("trial_ids", as: [String].self) ?? [], rights: args.text("rights"),
            count: args.int("directions", in: 2...3) ?? 3, widths: args.decode("widths", as: [Int].self) ?? [390, 820, 1440])
        let board = try await context.store.exploreDirections(input)
        return [
            "request_id": .string(input.requestID), "board_id": .string(board.id),
            "project": .string(board.projectID), "thread_id": .string(board.threadID),
            "brief_revision": .int(board.briefRevision), "state": "completed", "source": "local"
        ]
    }

    private static let board = StudioTool(StudioCapabilityDescriptor(
        id: .designerBoard, cliVerb: "designer", cliSubverb: "board", category: "brand",
        summary: "Read a project comparison board, its decisions and optional local HTML preview.",
        mutatesDisk: false,
        inputProperties: [
            "project": ToolInput.text("Existing project ID"),
            "board_id": ToolInput.text("Board ID returned by designer_explore"),
            "direction_id": ToolInput.text("One original direction. Omit to preview the selected mix."),
            "preview": ToolInput.flag("Include responsive HTML"),
            "width": ToolInput.integer("Target width chosen when creating the board")
        ],
        requiredInputs: ["project", "board_id"]
    )) { context in
        let args = context.arguments
        let board = try context.store.directionBoard(id: args.requiredText("board_id"), projectID: args.requiredText("project"))
        let sources = try DirectionSources(store: context.store, request: board.request)
        let recorded = board.marks.count == 2 && board.marks == sources.artwork.map(\.mark)
            && board.marks.allSatisfy { $0.evidence?.recorded == true }
        var result: StudioToolOutput = [
            "board_id": .string(board.id), "project": .string(board.projectID), "thread_id": .string(board.threadID),
            "brief_revision": .int(board.briefRevision), "revision": .int(board.revision), "system": .string(board.systemID),
            "brand": .string(board.brandName), "voice": .strings(board.voice), "rules": .strings(board.rules),
            "brief": .string(board.brief), "headline": .string(board.headline), "body": .string(board.body),
            "action": .string(board.action), "widths": .array(board.widths.map(ToolValue.int)),
            "directions": try ToolValue(encoding: board.directions), "warnings": .strings(board.warnings),
            "decisions": try ToolValue(encoding: board.decisions),
            "references": .strings(board.sourceBrief.references + board.request.references),
            "lesson_ids": .strings(board.lessons.map(\.id)), "trial_ids": .strings(board.trials.map(\.id)),
            "audience": .string(board.request.audience), "exclusions": .strings(board.request.exclusions),
            "marks": try ToolValue(encoding: board.marks), "rights": .text(board.request.rights),
            "rights_recorded": .bool(recorded)
        ]
        var selection: [String: ToolValue] = [:]
        for region in DesignerDirectionRegion.allCases {
            if let chosen = board.selection(for: region) { selection[region.rawValue] = .string(chosen) }
        }
        result.fields["selection"] = .object(selection)
        if try args.bool("preview") == true {
            let width = try args.int("width")
            if let width, !board.widths.contains(width) {
                throw StudioToolError.invalidArgument(name: "width", reason: "choose a width listed on the board")
            }
            let html = try context.store.directionHTML(boardID: board.id, directionID: args.text("direction_id"), width: width)
            result.fields["html"] = .string(html)
        }
        return result
    }
}
