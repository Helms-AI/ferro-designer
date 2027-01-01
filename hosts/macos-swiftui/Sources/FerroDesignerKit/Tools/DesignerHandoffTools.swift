import Foundation

public enum DesignerHandoffTools: StudioToolModule {
    private enum Action: String, CaseIterable { case catalog, draft, verify }

    public static let tools: [StudioTool] = [
        StudioTool(StudioCapabilityDescriptor(
            id: .designerHandoff, cliVerb: "designer", cliSubverb: "handoff", category: "projects",
            summary: "Inspect component sources, propose an immutable local page diff from a reviewed revision or verify an earlier draft. Never writes to the checkout.",
            mutatesDisk: true, inputProperties: [
                "action": ToolInput.text("catalog, draft or verify"),
                "project": ToolInput.text("Project ID"), "repo": ToolInput.repo,
                "system": ToolInput.text("Assert the project's design system"),
                "sources": ToolInput.list("Catalog named TSX and SwiftUI sources relative to the linked root"),
                "thread_id": ToolInput.text("Conversation containing the reviewed artifact"),
                "artifact_id": ToolInput.text("Artifact with pinned feedback"),
                "revision": ToolInput.text("Reviewed artifact revision"),
                "review_id": ToolInput.text("Optional completed visual review for this revision"),
                "board_id": ToolInput.text("Optional selected direction board for this brief"),
                "page": ToolInput.text("Target page in the checkout. Insert at {/* Designer */} or // Designer."),
                "placements": ToolInput.list("Ordered {source, bindings} records. Map input names to existing page identifiers.", items: "object"),
                "acceptance": ToolInput.list("Additional acceptance criteria"),
                "parent_id": ToolInput.text("Previous draft to revise without replacing it"),
                "draft_id": ToolInput.text("Saved draft to verify against the checkout and brief")
            ], requiredInputs: ["action", "project", "repo"]
        )) { context in
            let args = context.arguments
            let project = try args.requiredText("project")
            let repo = try args.requiredText("repo")
            _ = try context.boundSystem(for: context.project())
            guard let action = try args.choice("action", Action.self) else { throw StudioToolError.missingArgument("action") }
            let draft: DesignerHandoff
            switch action {
            case .catalog:
                let items = try context.store.designerHandoffCatalog(projectID: project, repo: repo,
                                                                   sources: args.textList("sources") ?? [])
                return ["components": try ToolValue(encoding: items)]
            case .draft:
                let request = try DesignerHandoffRequest(
                    projectID: project, repo: repo, threadID: args.requiredText("thread_id"),
                    artifactID: args.requiredText("artifact_id"), revision: args.requiredText("revision"),
                    page: args.requiredText("page"),
                    placements: args.decode("placements", as: [HandoffPlacement].self) ?? [],
                    acceptance: args.textList("acceptance") ?? [], parentID: args.text("parent_id"),
                    reviewID: args.text("review_id"), boardID: args.text("board_id")
                )
                draft = try await context.store.draftDesignerHandoff(request)
            case .verify:
                draft = try await context.store.verifyDesignerHandoff(projectID: project, repo: repo, draftID: args.requiredText("draft_id"))
            }
            guard case .object(var values) = try ToolValue(encoding: draft) else {
                throw StudioToolError.failed("Could not encode handoff.")
            }
            values["acceptance_status"] = "not_run"
            values["verified"] = .bool(action == .verify)
            return StudioToolOutput(values)
        }
    ]
}
