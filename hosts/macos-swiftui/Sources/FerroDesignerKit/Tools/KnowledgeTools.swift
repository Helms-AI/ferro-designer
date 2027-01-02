import Foundation

/// The design knowledge base.
public enum KnowledgeTools: StudioToolModule {
    public static let tools: [StudioTool] = [search, save, delete]

    private static let kinds = "technique, good (do this), neutral (it depends) or bad (avoid this)"
    private static let surfaces = DesignSurface.allCases.map(\.rawValue).joined(separator: ", ")

    private static let search = StudioTool(StudioCapabilityDescriptor(
        id: .knowledgeSearch, cliVerb: "knowledge", cliSubverb: "search", category: "knowledge",
        summary: "Find design lessons: techniques with code, what works and what to avoid. Read it before designing", mutatesDisk: false,
        inputProperties: [
            "query": ToolInput.text("A question or some words. Lessons with most of them come first (default: everything)"), "kind": ToolInput.text("Only \(kinds)"),
            "surface": ToolInput.text("Only one of \(surfaces)"), "limit": ToolInput.integer("Most lessons to return, 1 to 100 (default 20)")
        ]
    )) { context in
        let arguments = context.arguments
        let found = context.store.findLessons(query: arguments.text("query") ?? "", kind: try arguments.choice("kind", DesignLessonKind.self),
                                              surface: try arguments.choice("surface", DesignSurface.self))
        let limit = try arguments.int("limit", in: 1...100) ?? 20
        return ["lessons": .array(try found.prefix(limit).map { try ToolValue(encoding: $0) }), "total": .int(found.count)]
    }

    private static let save = StudioTool(StudioCapabilityDescriptor(
        id: .knowledgeSave, cliVerb: "knowledge", cliSubverb: "save", category: "knowledge",
        summary: "Record or change a design lesson. New evidence is added to what is there; other fields left out keep their value", mutatesDisk: true,
        inputProperties: [
            "id": ToolInput.text("Lesson ID to change (default: made from the title)"), "title": ToolInput.text("Short name"),
            "kind": ToolInput.text("\(kinds) (default technique)"), "surfaces": ToolInput.list("Where it applies: \(surfaces)"),
            "lesson": ToolInput.text("What to do or avoid"), "why": ToolInput.text("The reason"), "how": ToolInput.text("Code or steps"),
            "evidence": ToolInput.list("What was seen, and where")
        ]
    )) { context in
        let arguments = context.arguments
        let id = PathValidator.slugify(try arguments.text("id") ?? arguments.requiredText("title"))
        guard !id.isEmpty else { throw StudioToolError.invalidArgument(name: "title", reason: "needs letters or digits") }
        var lesson = context.store.designLessons.first { $0.id == id }
            ?? DesignLesson(id: id, title: arguments.text("title") ?? id, kind: .technique, surfaces: [], lesson: "", why: "", how: "", evidence: [])
        lesson.title = arguments.text("title") ?? lesson.title
        lesson.kind = try arguments.choice("kind", DesignLessonKind.self) ?? lesson.kind
        if let names = arguments.textList("surfaces") {
            lesson.surfaces = try names.map {
                guard let surface = DesignSurface(rawValue: $0.lowercased()) else {
                    throw StudioToolError.invalidArgument(name: "surfaces", reason: "'\($0)' is not one of \(surfaces)")
                }
                return surface
            }
        }
        lesson.lesson = arguments.text("lesson") ?? lesson.lesson
        lesson.why = arguments.text("why") ?? lesson.why
        lesson.how = arguments.text("how") ?? lesson.how
        for item in try arguments.decode("evidence", as: [String].self) ?? [] where !lesson.evidence.contains(item) { lesson.evidence.append(item) }
        if lesson.lesson.isEmpty { throw StudioToolError.missingArgument("lesson") }
        if lesson.why.isEmpty { throw StudioToolError.missingArgument("why") }
        if lesson.surfaces.isEmpty { throw StudioToolError.missingArgument("surfaces") }
        try context.store.saveLessons { all in
            all.removeAll { $0.id == id }
            all.insert(lesson, at: 0)
        }
        return ["lesson": try ToolValue(encoding: lesson)]
    }

    private static let delete = StudioTool(StudioCapabilityDescriptor(
        id: .knowledgeDelete, cliVerb: "knowledge", cliSubverb: "delete", category: "knowledge",
        summary: "Delete a saved lesson; a changed built-in lesson goes back to its original", mutatesDisk: true,
        inputProperties: ["id": ToolInput.text("Lesson ID")], requiredInputs: ["id"], requiresConfirmation: true
    )) { context in
        let id = try context.arguments.requiredText("id")
        guard context.store.savedLessons.contains(where: { $0.id == id }) else { throw StudioToolError.notFound(kind: "saved lesson", id: id) }
        try context.store.saveLessons { $0.removeAll { $0.id == id } }
        return ["deleted": .string(id)]
    }
}
