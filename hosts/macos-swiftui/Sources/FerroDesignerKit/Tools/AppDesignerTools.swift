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
        // Runs the repo's own install, build and start commands, so it is treated as a change.
        tool(.appPreviewStart, "start", "Install, build and start the selected repo in App Designer. Returns after 30 seconds at the latest; call app_preview_status until the state is running", changes: true, inputs: [
            "repo": ToolInput.text("Linked repository to select first (default: the current source)")
        ]) { ctx in
            let store = ctx.store
            if let name = ctx.arguments.text("repo"), name.lowercased() != store.appPreviewRepo?.fullName.lowercased() {
                try store.selectAppPreviewSource(name)
            }
            guard let repo = store.appPreviewRepo else {
                throw StudioToolError.failed("no repository is selected; pass repo or call app_source_select first")
            }
            store.navigate(to: .appDesigner)
            if !store.isAppPreviewActive {
                guard let plan = store.runPlan(for: repo), plan.kind != .sourceOnly else {
                    throw StudioToolError.failed(
                        "\(repo.fullName) has no runnable preview; set its start command with app_run_setting_set, or use drift scans on its source")
                }
                store.startLiveRepoPreview(fullName: repo.fullName)
            }
            store.liveRepoBelongsToTool = true
            let servesPage = store.activeRunPlan?.kind.surface == .page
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
            guard ctx.store.isAppPreviewActive else { throw StudioToolError.failed("no preview is running") }
            ctx.store.stopAppPreview()
            return status(ctx.store)
        },
        tool(.appRunSettingSet, "run-setting", "Change how App Designer runs the selected repo: folder, install, build and start commands, and page. Only the inputs you pass change; pass an empty text to clear one. Stops a running preview", changes: true, inputs: [
            "repo": ToolInput.text("Linked repository (default: the current source)"),
            "kind": ToolInput.text("web_dev_server for a page served by a command, local_html for a page file, native_app for an app with its own window"),
            "folder": ToolInput.text("Folder inside the repository to run in; empty for the root"),
            "install": ToolInput.text("Install command, such as 'pnpm install'"),
            "build": ToolInput.text("Build command, run before every start"),
            "start": ToolInput.text("Command that starts the app"),
            "page": ToolInput.text("Local address to open, such as http://localhost:3000, or the page file for local_html. Empty reads the address from the output"),
            "reset": ToolInput.flag("True to drop the saved setting and follow detection again")
        ]) { ctx in
            let store = ctx.store
            let name = ctx.arguments.text("repo") ?? store.appPreviewRepo?.fullName
            guard let name, let repo = store.activeProject?.repos.first(where: { $0.fullName.lowercased() == name.lowercased() }) else {
                throw StudioToolError.failed("no repository is selected; pass repo or call app_source_select first")
            }
            let fields = ["kind", "folder", "install", "build", "start", "page"]
            let passed = fields.filter { ctx.arguments[$0]?.textValue != nil }
            if try ctx.arguments.bool("reset") == true {
                guard passed.isEmpty else {
                    throw StudioToolError.invalidArgument(name: "reset", reason: "pass reset alone; it drops every saved field")
                }
                try store.resetRunSetting(for: repo.fullName)
                return status(store)
            }
            guard !passed.isEmpty else { throw StudioToolError.missingArgument(fields.joined(separator: ", ") + " or reset") }
            guard var setting = store.runPlan(for: repo)?.setting else {
                throw StudioToolError.failed("\(repo.fullName) is not cloned on this Mac; clone it first")
            }
            if let kind = try ctx.arguments.choice("kind", RepoRunKind.self) {
                guard kind != .sourceOnly else {
                    throw StudioToolError.invalidArgument(name: "kind", reason: "use web_dev_server, local_html or native_app")
                }
                setting.kind = kind
            }
            if let folder = ctx.arguments["folder"]?.textValue { setting.folder = folder }
            if let install = ctx.arguments["install"]?.textValue { setting.install = install }
            if let build = ctx.arguments["build"]?.textValue { setting.build = build }
            if let start = ctx.arguments["start"]?.textValue { setting.start = start }
            if let page = ctx.arguments["page"]?.textValue { setting.page = page }
            do {
                try store.saveRunSetting(setting, for: repo.fullName)
            } catch let problem as RunSettingProblem {
                throw StudioToolError.failed(problem.errorDescription ?? "the run setting is not valid")
            }
            return status(store)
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
        tool(.appPreviewOptionsSet, "options", "Set the sandbox platform target or the preview theme: dark, light or high contrast", changes: true, inputs: [
            "target": ToolInput.text("One of: \(AppPreviewTarget.all.joined(separator: ", "))"),
            "light_mode": ToolInput.flag("True for light, false for dark"),
            "variant": ToolInput.text("dark, light or high-contrast. High contrast shows in the Design System tab and needs a system that holds such colors. Use this or light_mode, not both")
        ]) { ctx in
            let lightMode = try ctx.arguments.bool("light_mode")
            let variant = try ctx.arguments.choice("variant", ThemeVariant.self)
            var target: String?
            if let requested = ctx.arguments.text("target") {
                target = AppPreviewTarget.all.first { $0.lowercased() == requested.lowercased() }
                guard target != nil else {
                    throw StudioToolError.invalidArgument(name: "target", reason: "use one of \(AppPreviewTarget.all.joined(separator: ", "))")
                }
            }
            guard target != nil || lightMode != nil || variant != nil else {
                throw StudioToolError.missingArgument("target, variant or light_mode")
            }
            guard lightMode == nil || variant == nil else {
                throw StudioToolError.invalidArgument(name: "variant", reason: "give variant or light_mode, not both")
            }
            if variant == .highContrast, ctx.store.activeDesignSystem?.hasHighContrastColors != true {
                throw StudioToolError.invalidArgument(
                    name: "variant", reason: "the active design system has no high-contrast colors; derive them with ds_theme_twins_derive"
                )
            }
            if let target { ctx.store.activePreviewTarget = target }
            if let lightMode { ctx.store.designSystemPreviewVariant = ThemeVariant(lightMode: lightMode) }
            if let variant { ctx.store.designSystemPreviewVariant = variant }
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
        tool(.appInspectorSet, "inspector", "Control the App Designer inspector: tab, visibility, critique pins, selected finding, click-to-inspect. It is a tab in the Assistant's dock while that dock is open at the side", inputs: [
            "tab": ToolInput.text("drift, critique, inspect or components"),
            "open": ToolInput.flag("Show the inspector, in front of the Assistant when they share a dock, or hide it"),
            "pins": ToolInput.flag("Show or hide critique pins on the page"),
            "finding": ToolInput.text("Critique finding number or ID to select"),
            "inspect_mode": ToolInput.flag("Let the person click an element: to inspect it, or on the components tab to choose where a component goes. The status then gives its selector as inspector.picked")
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
                store.appDesigner.bringInspectorForward(.critique)
            }
            if let tab { store.appDesigner.bringInspectorForward(tab) }
            if let pins { store.appDesigner.showsCritiquePins = pins }
            if let open {
                if open { store.appDesigner.bringInspectorForward() } else { store.appDesigner.hideInspector() }
            }
            return status(store)
        },
        tool(.appDesignPreviewSet, "design-preview", "Show the running page as it is (before) or with the project's design system applied (after). Reports each CSS custom property the system changes. The page follows later design system changes by itself", inputs: [
            "side": ToolInput.text("before or after")
        ], required: ["side"]) { ctx in
            guard let side = try ctx.arguments.choice("side", DesignPreviewSide.self) else {
                throw StudioToolError.missingArgument("side")
            }
            try await ctx.store.setDesignPreviewSide(side)
            return status(ctx.store)
        },
        tool(.appComponentPlace, "place-component", "Put a component of the project's design system on the running page, next to the element a CSS selector finds. It belongs to the page on show. The After side shows it; the repository does not change", changes: true, inputs: [
            "component": ToolInput.text("Name of a component that has markup"),
            "anchor": ToolInput.text("CSS selector of an element on the page; the first match is used. app_dom_probe lists selectors"),
            "position": ToolInput.text("before, after (default), first (first child), last (last child) or replace (hides the element and shows the component in its place)"),
            "values": ToolInput.object("Text for the component's properties, such as {\"title\": \"Team\"}. A property left out shows its example"),
            "every_page": ToolInput.flag("True to show it on every page of the site where the anchor finds an element")
        ], required: ["component", "anchor"]) { ctx in
            let position = try ctx.arguments.choice("position", ComponentPlacementPosition.self) ?? .after
            let values = try ctx.arguments.decode("values", as: [String: String].self) ?? [:]
            let result = try await ctx.store.placeComponent(
                named: ctx.arguments.requiredText("component"), anchor: ctx.arguments.requiredText("anchor"), position: position, values: values,
                onEveryPage: try ctx.arguments.bool("every_page") == true)
            return [
                "placement": try ToolValue(encoding: result.placement),
                "page": .text(result.placement.page),
                "placed": .bool(result.shown.isPlaced),
                "note": .string(result.shown.note(on: .after)),
                "anchor_matches": .int(result.anchorMatches),
                "design_preview": designPreview(ctx.store)
            ]
        },
        tool(.appComponentRemove, "remove-component", "Take a placed component off the page, or all of them", changes: true, inputs: [
            "placement": ToolInput.text("Placement ID from app_component_placements"),
            "all": ToolInput.flag("True to remove every placed component of this repository. The person must agree first")
        ], confirmedFlags: ["all"]) { ctx in
            let all = try ctx.arguments.bool("all") == true
            let id = ctx.arguments.text("placement")
            guard all || id != nil else { throw StudioToolError.missingArgument("placement or all") }
            let removed = try await ctx.store.removeComponentPlacements(all ? nil : id.map { [$0] })
            return ["removed": .strings(removed), "design_preview": designPreview(ctx.store)]
        },
        tool(.appComponentPlacements, "placements", "List the components placed on this repository's pages, each with its page, and the components that can be placed") { ctx in
            let store = ctx.store
            let report = store.appDesigner.previewReport
            let shown = report?.placements ?? []
            let placements = try store.componentPlacements.map { placement -> ToolValue in
                guard case .object(var row) = try ToolValue(encoding: placement) else { return .null }
                let state = shown.first { $0.id == placement.id }
                // Null means every page.
                row["page"] = .text(placement.page)
                row["on_this_page"] = state.map { .bool($0.outcome != .otherPage) } ?? .null
                row["placed"] = state.map { .bool($0.isPlaced) } ?? .null
                row["note"] = .text(state?.note(on: report?.side ?? .after))
                return .object(row)
            }
            let components = (store.projectDesignSystem?.components ?? []).compactMap { spec -> ToolValue? in
                guard let definition = spec.definition else { return nil }
                return ["name": .string(spec.name), "tier": .string(spec.tierLabel), "properties": .strings(definition.properties.map(\.name))]
            }
            return ["page": .text(report?.page), "placements": .array(placements), "components": .array(components)]
        },
        tool(.appComponentFromElement, "component-from-element", "Make a component of the project's design system from an element of the running page: its HTML, and the site's CSS for it with every colour taken from a token. The After side then shows the component in the element's place. The repository does not change", changes: true, inputs: [
            "name": ToolInput.text("Name for the new component, such as PricingCard"),
            "anchor": ToolInput.text("CSS selector of the element; the first match is used. Default: the element the person picked with Inspect"),
            "tier": ToolInput.text("atom, molecule, organism, template or page. Default: chosen from the kind of element"),
            "replace": ToolInput.flag("False to leave the element on the page and only save the component. Default true")
        ], required: ["name"]) { ctx in
            let store = ctx.store
            guard let anchor = ctx.arguments.text("anchor") ?? store.pickedElementAnchor else {
                throw StudioToolError.failed("Pass anchor, or let the person pick an element with Inspect first.")
            }
            let result = try await store.makeComponent(
                fromElement: anchor, named: ctx.arguments.requiredText("name"),
                tier: try ctx.arguments.choice("tier", ComponentTier.self),
                replacingElement: try ctx.arguments.bool("replace") ?? true)
            let spec = result.component
            return [
                "component": .string(spec.name),
                "root_class": .string(spec.rootClass),
                "tier": .string(spec.tierLabel),
                "elements": .int(result.elementCount),
                "properties": .strings(spec.definition?.properties.map(\.name) ?? []),
                "states": .strings(spec.states),
                // What the component leaves out or approximates. Tell the person.
                "notes": .strings(result.notes),
                "placement": try result.placement.map { try ToolValue(encoding: $0.placement) } ?? .null,
                "placed": result.placement.map { .bool($0.shown.isPlaced) } ?? .null,
                "note": .text(result.placement?.shown.note(on: .after)),
                "design_preview": designPreview(store)
            ]
        },
        tool(.appSiteComponents, "site-components", "List the site's own components by tier of atomic design, and where the page on show has each. Reads the repository and the page, and changes nothing") { ctx in
            let store = ctx.store
            let repository = store.appPreviewRepo?.fullName ?? ""
            guard let site = try await store.siteComponentsOnPage() else {
                return [
                    "repo": .string(repository), "atomic_design": false, "tiers": .array([]),
                    "note": .string(
                        "\(repository) has no two folders named atoms, molecules or organisms, so it does not use atomic design. "
                            + "Pick an element with Inspect to make a component from it.")
                ]
            }
            store.appDesigner.siteComponents = site
            let made = Set((store.projectDesignSystem?.components ?? []).map { $0.name.lowercased() })
            let tiers = ComponentTier.allCases.map { tier -> ToolValue in
                [
                    "tier": .string(tier.rawValue), "folder": .string(site.layout.folder(for: tier)),
                    "components": .array(site.components(in: tier).map { entry -> ToolValue in
                        var row: [String: ToolValue] = [
                            "name": .string(entry.component.name), "path": .string(entry.component.path),
                            // How many times this page shows it. 0 when it does not.
                            "on_page": .int(entry.sighting?.count ?? 0),
                            "in_design_system": .bool(made.contains(entry.component.name.lowercased()))
                        ]
                        if let sighting = entry.sighting {
                            row["anchor"] = .string(sighting.anchor)
                            row["elements"] = .int(sighting.elements)
                            row["found_by"] = .string(sighting.evidence.rawValue)
                            row["replaced"] = .bool(sighting.isReplaced)
                        }
                        return .object(row)
                    })
                ]
            }
            var note = "To make one a component of the design system, call app_component_from_element with its name, its tier and its anchor. "
                + "One with more than 1 in elements draws several elements side by side, so no one anchor is all of it."
            if site.framework == nil {
                note += " This page does not say which component drew an element, so each was found by an id, a class or data-component."
            }
            return [
                "repo": .string(repository), "page": .text(site.page), "framework": .text(site.framework), "atomic_design": true,
                "tiers": .array(tiers), "note": .string(note)
            ]
        }
    ]

    private static func tool(
        _ id: StudioCapabilityID,
        _ subverb: String,
        _ summary: String,
        changes: Bool = false,
        inputs: [String: [String: String]] = [:],
        required: [String] = [],
        confirmedFlags: [String] = [],
        handler: @escaping StudioTool.Handler
    ) -> StudioTool {
        StudioTool(
            StudioCapabilityDescriptor(
                id: id, cliVerb: "app", cliSubverb: subverb, category: "app_designer", summary: summary,
                mutatesDisk: changes, inputProperties: inputs, requiredInputs: required,
                confirmedFlags: confirmedFlags, requiresRunningApp: true),
            handler: handler)
    }

    private static func run(_ plan: RepoRunPlan) -> ToolValue {
        [
            "kind": .string(plan.kind.rawValue),
            "folder": .string(plan.setting.folder),
            "install": .string(plan.setting.install),
            "build": .string(plan.setting.build),
            "start": .string(plan.setting.start),
            "page": .string(plan.setting.page),
            "saved": .bool(plan.isSaved)
        ]
    }

    @MainActor
    private static func renderedSize(_ store: StudioStore) -> ToolValue {
        guard let size = store.appDesigner.surface?.renderedSize else { return .null }
        return ["width": .number(size.width.rounded()), "height": .number(size.height.rounded())]
    }

    /// The comparison on the page: the side shown, and what After changes.
    @MainActor
    private static func designPreview(_ store: StudioStore) -> ToolValue {
        let view = store.appDesigner
        var body: [String: ToolValue] = ["side": .string(view.previewSide.rawValue), "error": .text(view.previewError)]
        if let report = view.previewReport {
            body["system"] = .string(report.systemName)
            body["version"] = .string(report.systemVersion)
            body["page"] = .text(report.page)
            body["page_mode"] = .string(report.pageIsLight ? "light" : "dark")
            body["properties"] = .int(report.propertyCount)
            body["summary"] = .string(report.summary)
            body["changed"] = .array(report.visibleChanges.map {
                ["name": .string($0.name), "before": .string($0.before), "after": .string($0.after)]
            })
            body["not_defined_by_site"] = .strings(report.addedPropertyNames)
            body["skipped"] = .strings(report.skippedPropertyNames)
            body["components"] = .array(report.placements.map {
                ["id": .string($0.id), "component": .string($0.component), "placed": .bool($0.isPlaced), "note": .string($0.note(on: report.side))]
            })
        }
        return .object(body)
    }

    @MainActor
    private static func status(_ store: StudioStore, logLines: Int = 0) -> StudioToolOutput {
        let state: String
        var failure: String?
        switch store.liveRepoState {
        case .idle, .stopped: state = "stopped"
        case .installing: state = "installing"
        case .building: state = "building"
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
            "command": .text(store.activeRunPlan?.displayCommand),
            "run": store.activeRunPlan.map { run($0) } ?? .null,
            "run_candidates": .array(store.appPreviewRepo.map { store.runCandidates(for: $0).map { run($0) } } ?? []),
            "viewport_px": .int(view.viewport.widthPx),
            "rendered_size": renderedSize(store),
            "target": .string(store.activePreviewTarget),
            "light_mode": .bool(store.designSystemPreviewLightMode),
            "variant": .string(store.designSystemPreviewVariant.rawValue),
            "design_preview": designPreview(store),
            "inspector": [
                "open": .bool(store.isInspectorShown),
                "docked_with_assistant": .bool(store.inspectorSharesAssistantDock),
                "tab": .string(view.inspectorTab.rawValue),
                "pins": .bool(view.showsCritiquePins),
                "finding": .text(view.selectedAnnotationID),
                "inspect_mode": .bool(store.isLiveInspectMode),
                // A selector for the element the person picked; an anchor for app_component_place.
                "picked": .text(store.pickedElementAnchor)
            ],
            "logs": .strings(Array(store.liveRepoLogs.suffix(logLines)))
        ]
    }
}
