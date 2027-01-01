import AppKit

public enum DesignerReviewTools: StudioToolModule {
    public static let tools: [StudioTool] = [
        StudioTool(StudioCapabilityDescriptor(
            id: .designerReview, cliVerb: "designer", cliSubverb: "review", category: "app_designer",
            summary: "Review one local page at several sizes or observe one native window. Keep evidence local unless explicitly shared.",
            mutatesDisk: true, inputProperties: [
                "project": ToolInput.text("Active project ID"),
                "revision": ToolInput.text("Revision of the design under review"),
                "artifact_id": ToolInput.text("Optional design reference for this evidence"),
                "thread_id": ToolInput.text("Optional conversation reference for this evidence"),
                "page": ToolInput.text("Local preview route or address"),
                "widths": ToolInput.list("Distinct pixel widths (default 390, 820 and 1440)", items: "integer"),
                "height": ToolInput.integer("Height in pixels (default 900)"),
                "themes": ToolInput.list("Each theme needs name, selector to click and expected CSS selector after reload", items: "object"),
                "steps": ToolInput.list("Each step has action (inspect, click, press), selector, key for press and expected or expect_focus selector", items: "object"),
                "input": ToolInput.text("simulated_page or webkit_keyboard for AppKit events in the isolated review window"),
                "motion": ToolInput.text("full or reduced"),
                "baseline": ToolInput.text("Completed review_id for the same page, sizes, themes and inputs"),
                "max_diff_percent": ToolInput.number("Allowed percentage of changed pixels, 0 to 100 (default 0)"),
                "pid": ToolInput.integer("Native process ID from Ferro Desktop, with window_id"),
                "window_id": ToolInput.integer("One native window ID from Ferro Desktop, with pid"),
                "share_images": ToolInput.flag("Attach a local page screenshot to the MCP result after the person approves")
            ], requiredInputs: ["project", "revision"], confirmedFlags: ["share_images"], requiresRunningApp: true
        )) { context in try await run(context) }
    ]

    @MainActor
    private static func run(_ context: StudioToolContext) async throws -> StudioToolOutput {
        let args = context.arguments
        let project = try args.requiredText("project")
        let revision = try args.requiredText("revision")
        guard try context.project().id == context.store.activeProject?.id else {
            throw StudioToolError.failed("Select the project that owns this preview before reviewing it.")
        }
        let share = try args.bool("share_images") == true
        let folder = try ReviewFolder(root: context.store.persistence.rootURL, project: project, baselineID: args.text("baseline"))
        let providers = ReviewProviders(runner: context.store.processRunner)
        var output: StudioToolOutput
        if args["pid"] != nil || args["window_id"] != nil {
            guard let pid = try args.int("pid", in: 1...Int(Int32.max)),
                  let window = try args.int("window_id", in: 1...Int(UInt32.max)),
                  !share, args["page"] == nil, args["steps"] == nil, args["themes"] == nil else {
                throw StudioToolError.failed("Use one pid and window_id together. Native observations stay local.")
            }
            try folder.prepare()
            output = try await providers.observeWindow(pid: pid, windowID: window, folder: folder)
        } else {
            let url = try context.store.stageURL(page: args.text("page"))
            guard !url.isFileURL, url.user == nil, url.password == nil else {
                throw StudioToolError.failed("Review a local HTTP preview without credentials.")
            }
            let plan = try ReviewPlan(args, url: url)
            let threshold = try args.double("max_diff_percent", in: 0...100) ?? 0
            try folder.prepare(plan)
            let session = DesignerReviewPage(
                plan: plan, page: url, folder: folder, threshold: threshold, providers: providers
            )
            let themes: [ReviewTheme?] = plan.themes.isEmpty ? [nil] : plan.themes.map { $0 }
            var cases: [ReviewCase] = []
            for width in plan.widths {
                // Keep each theme switch on the same temporary website data store across reloads.
                let stage = WebPageStage()
                defer { stage.close() }
                for theme in themes {
                    guard context.store.activeProject?.id == project else {
                        throw StudioToolError.failed("The active project changed during the review.")
                    }
                    try Task.checkCancellation()
                    cases.append(try await session.run(stage: stage, width: width, theme: theme, index: cases.count))
                }
            }
            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            let values = try JSONDecoder().decode(ToolValue.self, from: encoder.encode(cases))
            output = [
                "surface": "web", "status": "completed", "passed": .bool(cases.allSatisfy(\.passed)),
                "analysis": "measurements_only", "cases": values, "baseline": .text(args.text("baseline")),
                "finding_count": .int(cases.reduce(0) { $0 + $1.findings.count })
            ]
            if share, let first = cases.first, let image = NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath: first.imagePath)))?.cgImage {
                let attachment = try ToolImages.save(image)
                output.fields["images"] = [["path": .string(attachment.path), "width": .int(image.width), "height": .int(image.height)]]
            }
        }
        output.fields["project"] = .string(project)
        output.fields["artifact_id"] = .text(args.text("artifact_id").map(SecretRedactor.redact))
        output.fields["thread_id"] = .text(args.text("thread_id").map(SecretRedactor.redact))
        output.fields["revision"] = .string(SecretRedactor.redact(revision))
        return try folder.save(output)
    }
}
