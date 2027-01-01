import Foundation

/// Asset Forge generation, history and export.
public enum AssetForgeTools: StudioToolModule {
    public static let tools: [StudioTool] = [
        list, get, select, viewport, tune, refine, refinements, status, cancel, attach, exportRepo, export
    ]

    private static let assetInput = ToolInput.text("Asset ID from forge_asset_list (default: the current asset)")

    private static func describe(_ id: StudioCapabilityID, verb: String, _ summary: String, mutates: Bool = false,
                                 inputs: [String: [String: String]] = [:], required: [String] = [],
                                 live: Bool = false, gate: StudioToolPolicyGate = .none) -> StudioCapabilityDescriptor {
        StudioCapabilityDescriptor(
            id: id, cliVerb: "forge", cliSubverb: verb, category: "asset_forge", summary: summary, mutatesDisk: mutates,
            inputProperties: inputs, requiredInputs: required, requiresRunningApp: live, policyGate: gate
        )
    }

    @MainActor
    private static func asset(_ context: StudioToolContext) throws -> ForgeAsset {
        let store = context.store
        if let id = context.arguments.text("asset") {
            let known = store.forgeHistory + [store.currentForgeAsset].compactMap { $0 }
            guard let found = known.first(where: { $0.id.lowercased() == id.lowercased() }) else {
                throw StudioToolError.notFound(kind: "asset", id: id)
            }
            return found
        }
        guard let current = store.currentForgeAsset else {
            throw StudioToolError.failed("no asset exists yet; create one with forge_object_3d")
        }
        return current
    }

    private static func summary(_ asset: ForgeAsset) -> ToolValue {
        [
            "id": .string(asset.id), "title": .string(asset.title), "summary": .string(asset.summary),
            "kind": .string(asset.kind.rawValue), "prompt": .string(asset.prompt), "provider": .string(asset.providerLabel)
        ]
    }

    private static let list = StudioTool(describe(
        .forgeAssetList, verb: "list", "List generated assets, newest first",
        inputs: ["kind": ToolInput.text("scene3d or visual2d (default: both)"), "limit": ToolInput.integer("Most assets to return, 1 to 100 (default 50)")]
    )) { context in
        let kind = context.arguments.text("kind")
        if let kind, ForgeAssetKind(rawValue: kind) == nil {
            throw StudioToolError.invalidArgument(name: "kind", reason: "'\(kind)' is not one of scene3d, visual2d")
        }
        let limit = try context.arguments.int("limit", in: 1...100) ?? 50
        let matches = context.store.forgeHistory.filter { kind == nil || $0.kind.rawValue == kind }
        return [
            "assets": .array(matches.prefix(limit).map(summary)),
            "total": .int(matches.count),
            "current_asset": .text(context.store.currentForgeAsset?.id)
        ]
    }

    private static let get = StudioTool(describe(
        .forgeAssetGet, verb: "get", "Return one asset with its full SVG or 3D scene", inputs: ["asset": assetInput]
    )) { context in
        let found = try asset(context)
        return ["asset": try ToolValue(encoding: found), "is_current": .bool(found.id == context.store.currentForgeAsset?.id)]
    }

    private static let select = StudioTool(describe(
        .forgeAssetSelect, verb: "select", "Show an asset from history on the Asset Forge screen",
        inputs: ["asset": ToolInput.text("Asset ID from forge_asset_list")], required: ["asset"], live: true
    )) { context in
        _ = try context.arguments.requiredText("asset")
        let found = try asset(context)
        if found.id != context.store.currentForgeAsset?.id { context.store.selectForgeHistoryItem(found) }
        return ["asset": summary(found)]
    }

    private static let viewport = StudioTool(describe(
        .forgeViewportSet, verb: "viewport",
        "Set how the 3D viewport shows the asset on screen: view mode, camera side, turntable and pass. Changes no asset; with no input it reports the viewport",
        inputs: [
            "view_mode": ToolInput.text("pbr, wireframe, clay or normals"),
            "camera": ToolInput.text("iso, front or top"),
            "turntable": ToolInput.flag("True to turn the asset, false to stop it"),
            "pass": ToolInput.text("scaffold, geometry, materials or binding: v1 to v4. binding is the asset itself")
        ], live: true
    )) { context in
        let store = context.store
        guard store.shownForgeScene != nil else {
            throw StudioToolError.failed("the asset on screen is not a 3D asset; show one with forge_asset_select")
        }
        // Read every input before the first change, so a wrong name changes nothing.
        let viewMode = try context.arguments.choice("view_mode", ForgeViewMode.self)
        let camera = try context.arguments.choice("camera", ForgeCameraPreset.self)
        let turntable = try context.arguments.bool("turntable")
        let pass = try context.arguments.choice("pass", ForgePass.self)
        if let viewMode { store.forgeViewport.viewMode = viewMode }
        if let camera { store.chooseForgeCamera(camera) }
        if let turntable { store.forgeViewport.turntable = turntable }
        if let pass { store.forgeViewport.pass = pass }
        return [
            "view_mode": .string(store.forgeViewport.viewMode.rawValue),
            "camera": .text(store.forgeViewport.camera?.rawValue),
            "turntable": .bool(store.forgeViewport.turntable),
            "pass": .string(store.forgeViewport.pass.rawValue)
        ]
    }

    private static func tuningInput(_ control: ForgeTuningControl, _ meaning: String) -> [String: String] {
        ToolInput.number("\(control.range.lowerBound) to \(control.range.upperBound): \(meaning)")
    }

    private static let tune = StudioTool(describe(
        .forgeTuningSet, verb: "tune",
        "Set the controls of a 3D asset and save them: height, edge rounding, glow and how far the parts stand apart. The generated parts stay; exports hold the scene as tuned. With no input it reports the controls",
        mutates: true,
        inputs: [
            "asset": assetInput,
            ForgeTuningControl.profileHeight.rawValue: tuningInput(.profileHeight, "how many times as tall the asset stands (1 is as generated)"),
            ForgeTuningControl.chamfer.rawValue: tuningInput(.chamfer, "edges of box parts, from crisp to as round as they allow (0 is as generated)"),
            ForgeTuningControl.seamGlow.rawValue: tuningInput(.seamGlow, "glow of parts with a glow colour, from dark to brightest (0 is as generated)"),
            ForgeTuningControl.explodeLayers.rawValue: tuningInput(.explodeLayers, "how far the parts stand apart (0 is as generated)"),
            "reset": ToolInput.flag("True to return every control to as generated first")
        ]
    )) { context in
        let store = context.store
        let found = try asset(context)
        guard found.kind == .scene3d, let scene = found.scene3d else {
            throw StudioToolError.failed("'\(found.title)' is not a 3D asset; only a 3D asset has controls")
        }
        // Read every input before the first change, so one refused value changes nothing.
        let saved = found.tuning ?? .neutral
        var tuning = try context.arguments.bool("reset") == true ? ForgeSceneTuning.neutral : saved
        for control in ForgeTuningControl.allCases {
            guard let value = try context.arguments.double(control.rawValue, in: control.range) else { continue }
            if let reason = scene.reasonNotTunable(control) {
                throw StudioToolError.invalidArgument(name: control.rawValue, reason: reason)
            }
            tuning[control] = value
        }
        var tuned = found
        if tuning != saved, let changed = store.setForgeTuning(tuning, ofAsset: found.id) {
            store.saveForgeTuning(of: changed)
            tuned = changed
        }
        let values = tuned.tuning ?? .neutral
        var blocked: [String: ToolValue] = [:]
        for control in ForgeTuningControl.allCases {
            if let reason = scene.reasonNotTunable(control) { blocked[control.rawValue] = .string(reason) }
        }
        return [
            "asset": .string(tuned.id),
            "tuning": .object(Dictionary(uniqueKeysWithValues: ForgeTuningControl.allCases.map { ($0.rawValue, ToolValue.number(values[$0])) })),
            "not_tunable": .object(blocked)
        ]
    }

    private static let refine = StudioTool(describe(
        .forgeAssetRefine, verb: "refine", "Generate a changed version of an asset, wait for it and save it to history as a new asset",
        mutates: true,
        inputs: ["asset": assetInput, "prompt": ToolInput.text("What to change")], required: ["prompt"], gate: .localAssetGeneration
    )) { context in
        let store = context.store
        let prompt = try context.arguments.requiredText("prompt")
        let base = try asset(context)
        await context.ensureHarnesses()
        guard !store.isForging else {
            throw StudioToolError.failed("another asset is being generated; wait for it or call forge_cancel")
        }
        let result = await store.performForgeAssetGeneration(prompt: prompt, recordUndoSnapshot: true, base: base).value
        let generated = try result.get()
        guard store.persistence.loadForgeHistory().contains(where: { $0.id == generated.id }) else {
            throw StudioToolError.failed("generated '\(generated.title)' but could not save it to history")
        }
        return ["asset": summary(generated), "refined_from": .string(base.id)]
    }

    private static let refinements = StudioTool(describe(
        .forgeRefinementsList, verb: "refinements", "Suggest next steps for an asset, with the tool and prompt that carry each one out",
        inputs: ["asset": assetInput]
    )) { context in
        let base = try asset(context)
        await context.ensureHarnesses()
        let items = await context.store.forgeRefinements(for: base).map { item -> ToolValue in
            let tool: StudioCapabilityID
            var prompt: String?
            switch item.actionKind {
            case .regenerate:
                tool = .forgeAssetRefine
                prompt = [base.prompt, item.promptDelta].filter { !$0.isEmpty }.joined(separator: " — ")
            case .promote: tool = .forgeAssetAttach
            case .export: tool = .forgeAssetExport
            }
            return ["id": .string(item.id), "label": .string(item.label), "tool": .string(tool.rawValue), "prompt": .text(prompt)]
        }
        return ["asset": .string(base.id), "refinements": .array(items)]
    }

    private static let status = StudioTool(describe(
        .forgeStatus, verb: "status",
        "Report whether an asset is being generated, the stage and parts of a 3D asset whose answer arrives, the last error and the asset on screen",
        live: true
    )) { context in
        let store = context.store
        return [
            "is_generating": .bool(store.isForging),
            "prompt": .text(store.activeForgePrompt.isEmpty ? nil : store.activeForgePrompt),
            "stage": .text(store.forgeDraft?.stage?.rawValue),
            "parts": (store.forgeDraft?.parts.count).map { .number(Double($0)) } ?? .null,
            "progress": .text(store.forgeProgressLine),
            "error": .text(store.forgeError),
            "current_asset": store.currentForgeAsset.map(summary) ?? .null
        ]
    }

    private static let cancel = StudioTool(describe(
        .forgeCancel, verb: "cancel", "Stop the asset being generated", live: true
    )) { context in
        guard context.store.isForging else { throw StudioToolError.failed("no asset is being generated") }
        context.store.cancelForge()
        return ["cancelled": true]
    }

    private static let attach = StudioTool(describe(
        .forgeAssetAttach, verb: "attach", "Add an asset to a design system's bundle; replaces an entry with the same name and variant",
        mutates: true,
        inputs: ["asset": assetInput, "system": ToolInput.system, "variant": ToolInput.text("Optional variant, such as light or dark")]
    )) { context in
        let system = try context.designSystem()
        let promoted = try context.store.promoteForgeAsset(
            try asset(context), toDesignSystem: system, variant: context.arguments.text("variant")
        ).get()
        return [
            "system": .string(system.id),
            "entry": try ToolValue(encoding: promoted.entry),
            "paths": .strings(promoted.files.map(\.path)),
            "replaced": .bool(promoted.replacedExisting)
        ]
    }

    private static let exportRepo = StudioTool(describe(
        .forgeAssetExportRepo, verb: "export-repo", "Write an asset into the assets folder of a linked repository's local checkout",
        mutates: true,
        inputs: [
            "asset": assetInput, "project": ToolInput.project, "repo": ToolInput.repo,
            "overwrite": ToolInput.flag("Replace an existing file (default false)")
        ], required: ["repo"]
    )) { context in
        let repo = try context.linkedRepo()
        let url = try context.store.exportForgeAsset(
            try asset(context), toLinkedRepo: repo, overwrite: try context.arguments.bool("overwrite") ?? false
        ).get()
        return ["repo": .string(repo.fullName), "paths": .strings([url.path])]
    }

    private static let export = StudioTool(describe(
        .forgeAssetExport, verb: "export", "Export an asset to a file: svg for 2D, json for 2D or 3D",
        mutates: true,
        inputs: [
            "asset": assetInput,
            "format": ToolInput.text("svg or json (default: svg for 2D, json for 3D)"),
            "path": ToolInput.text("Absolute file path in Desktop, Documents, Downloads or a linked checkout (default: the app's exports folder)"),
            "overwrite": ToolInput.flag("Replace an existing file (default false)")
        ]
    )) { context in
        let found = try asset(context)
        let format = try context.arguments.choice("format", ForgeExportFormat.self) ?? (found.kind == .visual2d ? .svg : .json)
        let url = try context.store.exportForgeAsset(
            found, format: format, path: context.arguments.text("path"),
            overwrite: try context.arguments.bool("overwrite") ?? false
        )
        return ["format": .string(format.rawValue), "paths": .strings([url.path])]
    }
}
