import Foundation

/// App Designer live preview, critique and inspect.
public enum AppDesignerTools: StudioToolModule {
    private static let startTimeout: TimeInterval = 30

    public static let tools: [StudioTool] = [
        tool(.appSourceSelect, "source", "Choose what App Designer shows: a cloned repo or the design system sandbox. Stops any running preview", inputs: [
            "source": ToolInput.text("Linked repository as owner/name, or 'sandbox'")
        ], required: ["source"]) { ctx in
            let source = try ctx.arguments.requiredText("source")
            try ctx.store.selectAppPreviewSource(source.lowercased() == "sandbox" ? nil : source)
            ctx.store.navigate(to: .appDesigner)
            return status(ctx.store)
        },
        // Runs the repo's own dev command, so it is treated as a change.
        tool(.appPreviewStart, "start", "Run the selected repo's local preview in App Designer and wait for its page", changes: true, inputs: [
            "repo": ToolInput.text("Linked repository to select first (default: the current source)")
        ]) { ctx in
            let store = ctx.store
            if let name = ctx.arguments.text("repo"), name.lowercased() != store.appPreviewRepo?.fullName.lowercased() {
                try store.selectAppPreviewSource(name)
            }
            guard let repo = store.appPreviewRepo, let localPath = repo.localPath else {
                throw StudioToolError.failed("no repository is selected; pass repo or call app_source_select first")
            }
            store.navigate(to: .appDesigner)
            switch store.liveRepoState {
            case .starting, .running: break
            case .idle, .stopped, .failed:
                let command = LiveRepoCommandDetector.detect(
                    repoURL: URL(fileURLWithPath: localPath, isDirectory: true), platformTarget: repo.platformTarget)
                guard command.kind != .sourceOnly else {
                    throw StudioToolError.failed("\(repo.fullName) has no runnable preview; use drift scans on its source instead")
                }
                store.startLiveRepoPreview(fullName: repo.fullName)
            }
            let servesPage = [RepoRunKind.webDevServer, .localHTML].contains(store.activeDetectedRunCommand?.kind)
            let deadline = Date().addingTimeInterval(startTimeout)
            waiting: while Date() < deadline {
                switch store.liveRepoState {
                case .running(let url, _, _) where url != nil || !servesPage: break waiting
                case .failed(let reason):
                    let logs = store.liveRepoLogs.suffix(15).joined(separator: "\n")
                    throw StudioToolError.failed("the preview failed: \(reason)" + (logs.isEmpty ? "" : "\n\(logs)"))
                case .stopped: throw StudioToolError.failed("the preview stopped before it was ready")
                default: try await Task.sleep(nanoseconds: 100_000_000)
                }
            }
            return status(store)
        },
        tool(.appPreviewStop, "stop", "Stop the running App Designer preview") { ctx in
            switch ctx.store.liveRepoState {
            case .starting, .running: ctx.store.stopAppPreview()
            case .idle, .stopped, .failed: throw StudioToolError.failed("no preview is running")
            }
            return status(ctx.store)
        },
        tool(.appPreviewStatus, "status", "Report the App Designer source, preview state, URL, view options, inspector and recent logs", inputs: [
            "log_lines": ToolInput.integer("Recent log lines to return, 0 to 400 (default 40)")
        ]) { ctx in
            status(ctx.store, logLines: try ctx.arguments.int("log_lines", in: 0...400) ?? 40)
        },
        tool(.appViewportSet, "viewport", "Set the live preview width: 1440, 820 or 390 pixels. A narrow window can render less", inputs: [
            "width": ToolInput.integer("1440, 820 or 390")
        ], required: ["width"]) { ctx in
            _ = try ctx.arguments.requiredText("width")
            let width = try ctx.arguments.int("width")
            guard let viewport = CritiqueViewport.allCases.first(where: { $0.widthPx == width }) else {
                throw StudioToolError.invalidArgument(name: "width", reason: "use 1440, 820 or 390")
            }
            ctx.store.appDesigner.viewport = viewport
            if ctx.store.appDesigner.surface != nil { try await Task.sleep(nanoseconds: 200_000_000) }
            return status(ctx.store)
        },
        tool(.appPreviewOptionsSet, "options", "Set the sandbox platform target or the light/dark theme", changes: true, inputs: [
            "target": ToolInput.text("One of: \(AppPreviewTarget.all.joined(separator: ", "))"),
            "light_mode": ToolInput.flag("True for light, false for dark")
        ]) { ctx in
            let lightMode = try ctx.arguments.bool("light_mode")
            var target: String?
            if let requested = ctx.arguments.text("target") {
                target = AppPreviewTarget.all.first { $0.lowercased() == requested.lowercased() }
                guard target != nil else {
                    throw StudioToolError.invalidArgument(name: "target", reason: "use one of \(AppPreviewTarget.all.joined(separator: ", "))")
                }
            }
            guard target != nil || lightMode != nil else { throw StudioToolError.missingArgument("target or light_mode") }
            if let target { ctx.store.activePreviewTarget = target }
            if let lightMode { ctx.store.designSystemPreviewLightMode = lightMode }
            ctx.store.persistSettings()
            return status(ctx.store)
        },
        tool(.appSnapshot, "snapshot", "Save a PNG of the live preview to a temporary file and return its path") { ctx in
            let file = try await ctx.store.saveAppPreviewSnapshot()
            return ["path": .string(file.path), "url": .text(ctx.store.liveRepoURL?.absoluteString), "rendered_size": renderedSize(ctx.store)]
        },
        tool(.appDomProbe, "probe", "List up to 80 visible page elements with size, colors, radius and clipping") { ctx in
            let metrics = try await ctx.store.probeAppPreviewDOM()
            return ["count": .int(metrics.count), "elements": try ToolValue(encoding: metrics), "rendered_size": renderedSize(ctx.store)]
        },
        tool(.appCritiqueRun, "critique", "Check the live page for contrast, clipping, hit-target and geometry problems") { ctx in
            let report = try await ctx.store.runAppPreviewCritique()
            return [
                "repo": .string(report.repoFullName),
                "checked_by": .string(report.aiModelLabel),
                "viewport_px": .int(ctx.store.appDesigner.viewport.widthPx),
                "findings": try ToolValue(encoding: report.annotations),
                "snapshot_path": .text(report.snapshotPaths.first)
            ]
        },
        tool(.appCritiqueFix, "critique-fix", "Stage the critique's automatic fixes as patches for review. Does not edit the repo", changes: true) { ctx in
            let staged = try ctx.store.stageAppPreviewCritiqueFix()
            return ["staged": .int(staged.count), "patches": try ToolValue(encoding: staged)]
        },
        tool(.appInspectElement, "inspect", "Read one element's computed styles, matching tokens and violations", inputs: [
            "selector": ToolInput.text("CSS selector; the first match is used")
        ], required: ["selector"]) { ctx in
            let snapshot = try await ctx.store.inspectAppPreviewElement(selector: ctx.arguments.requiredText("selector"))
            return ["element": try ToolValue(encoding: snapshot)]
        },
        tool(.appCssOverride, "css", "Try a CSS variable value on the live page. Lost on reload; use ds_update_token to keep it", inputs: [
            "variable": ToolInput.text("CSS variable, such as --color-accent"),
            "value": ToolInput.text("CSS value")
        ], required: ["variable", "value"]) { ctx in
            let variable = try ctx.arguments.requiredText("variable")
            let value = try ctx.arguments.requiredText("value")
            try await ctx.store.applyAppPreviewCSSOverride(variable: variable, value: value)
            return ["variable": .string(variable), "value": .string(value)]
        },
        tool(.appInspectorSet, "inspector", "Control the App Designer inspector: tab, visibility, critique pins, selected finding, click-to-inspect", inputs: [
            "tab": ToolInput.text("drift, critique or inspect"),
            "open": ToolInput.flag("Show or hide the inspector"),
            "pins": ToolInput.flag("Show or hide critique pins on the page"),
            "finding": ToolInput.text("Critique finding number or ID to select"),
            "inspect_mode": ToolInput.flag("Let the person click an element to inspect it")
        ]) { ctx in
            let store = ctx.store
            let tab = try ctx.arguments.choice("tab", AppInspectorTab.self)
            let open = try ctx.arguments.bool("open")
            let pins = try ctx.arguments.bool("pins")
            let inspectMode = try ctx.arguments.bool("inspect_mode")
            let finding = ctx.arguments.text("finding")
            guard tab != nil || open != nil || pins != nil || inspectMode != nil || finding != nil else {
                throw StudioToolError.missingArgument("tab, open, pins, finding or inspect_mode")
            }
            guard store.appPreviewRepo != nil else {
                throw StudioToolError.failed("the inspector needs a repository; call app_source_select first")
            }
            var annotationID: String?
            if let finding {
                annotationID = store.appPreviewCritique?.annotations.first { $0.id == finding || String($0.index) == finding }?.id
                guard annotationID != nil else { throw StudioToolError.notFound(kind: "critique finding", id: finding) }
            }
            if inspectMode == true { _ = try await store.loadedPreviewSurface() }
            if let inspectMode { store.setLiveInspectMode(inspectMode) }
            if let annotationID {
                store.appDesigner.selectedAnnotationID = annotationID
                store.appDesigner.showInspector(.critique)
            }
            if let tab { store.appDesigner.showInspector(tab) }
            if let pins { store.appDesigner.showsCritiquePins = pins }
            if let open { store.appDesigner.isInspectorOpen = open }
            return status(store)
        }
    ]

    private static func tool(
        _ id: StudioCapabilityID,
        _ subverb: String,
        _ summary: String,
        changes: Bool = false,
        inputs: [String: [String: String]] = [:],
        required: [String] = [],
        handler: @escaping StudioTool.Handler
    ) -> StudioTool {
        StudioTool(
            StudioCapabilityDescriptor(
                id: id, cliVerb: "app", cliSubverb: subverb, category: "app_designer", summary: summary,
                mutatesDisk: changes, inputProperties: inputs, requiredInputs: required, requiresRunningApp: true),
            handler: handler)
    }

    @MainActor
    private static func renderedSize(_ store: StudioStore) -> ToolValue {
        guard let size = store.appDesigner.surface?.renderedSize else { return .null }
        return ["width": .number(size.width.rounded()), "height": .number(size.height.rounded())]
    }

    @MainActor
    private static func status(_ store: StudioStore, logLines: Int = 0) -> StudioToolOutput {
        let state: String
        var failure: String?
        switch store.liveRepoState {
        case .idle, .stopped: state = "stopped"
        case .starting: state = "starting"
        case .running: state = "running"
        case .failed(let reason): state = "failed"; failure = reason
        }
        let view = store.appDesigner
        return [
            "source": .string(store.appPreviewRepo?.fullName ?? "sandbox"),
            "available_sources": .strings(["sandbox"] + store.appPreviewRepos.map(\.fullName)),
            "state": .string(state),
            "failure": .text(failure),
            "url": .text(store.liveRepoURL?.absoluteString),
            "page_loaded": .bool(view.surface?.isPageLoaded ?? false),
            "command": .text(store.activeDetectedRunCommand?.displayCommand),
            "viewport_px": .int(view.viewport.widthPx),
            "rendered_size": renderedSize(store),
            "target": .string(store.activePreviewTarget),
            "light_mode": .bool(store.designSystemPreviewLightMode),
            "inspector": [
                "open": .bool(view.isInspectorOpen),
                "tab": .string(view.inspectorTab.rawValue),
                "pins": .bool(view.showsCritiquePins),
                "finding": .text(view.selectedAnnotationID),
                "inspect_mode": .bool(store.isLiveInspectMode)
            ],
            "logs": .strings(Array(store.liveRepoLogs.suffix(logLines)))
        ]
    }
}
