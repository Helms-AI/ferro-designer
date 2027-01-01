import CoreGraphics
import Foundation

/// Asset Forge generation, history and export.
public enum AssetForgeTools: StudioToolModule {
    public static let tools: [StudioTool] = [
        list, get, select, viewport, tune, refine, refinements, status, cancel, attach, exportRepo, export,
        compare, generateImage, imageModels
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
            throw StudioToolError.failed("no asset exists yet; create one with forge_image_generate or forge_object_3d")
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
        inputs: ["kind": ToolInput.text("scene3d, visual2d or image (default: all)"), "limit": ToolInput.integer("Most assets to return, 1 to 1000 (default 50)")]
    )) { context in
        let kind = context.arguments.text("kind")
        if let kind, ForgeAssetKind(rawValue: kind) == nil {
            throw StudioToolError.invalidArgument(name: "kind", reason: "'\(kind)' is not one of scene3d, visual2d, image")
        }
        let limit = try context.arguments.int("limit", in: 1...1000) ?? 50
        let matches = context.store.forgeHistory.filter { kind == nil || $0.kind.rawValue == kind }
        return [
            "assets": .array(matches.prefix(limit).map(summary)),
            "total": .int(matches.count),
            "current_asset": .text(context.store.currentForgeAsset?.id)
        ]
    }

    private static let get = StudioTool(describe(
        .forgeAssetGet, verb: "get", "Return one asset with its full SVG, 3D scene or picture", inputs: ["asset": assetInput]
    )) { context in
        let found = try asset(context)
        var output: StudioToolOutput = ["asset": try ToolValue(encoding: found), "is_current": .bool(found.id == context.store.currentForgeAsset?.id)]
        if let preview = context.store.forgePreview(found) { output.fields["images"] = .array([preview]) }
        return output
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
        .forgeAssetRefine, verb: "refine",
        "Generate a changed version of an asset, wait for it and save it to history as a new asset. "
            + "The asset on show is changed from the pass on show (forge_viewport_set), any other asset from its whole",
        mutates: true,
        inputs: ["asset": assetInput, "prompt": ToolInput.text("What to change")], required: ["prompt"], gate: .localAssetGeneration
    )) { context in
        let store = context.store
        let prompt = try context.arguments.requiredText("prompt")
        let base = try asset(context)
        if let picture = base.image, let file = store.forgeImageURL(base) {
            let made = try await store.generateForgeImage(
                ForgeImageRequest(prompt: "Change the reference picture as follows and keep everything else the same: \(prompt)",
                                  model: picture.model, shape: picture.shape, references: [file]),
                title: base.title, sources: [base.id], useBrand: false)
            return imageOutput(made, store: store, extra: ["refined_from": .string(base.id)])
        }
        await context.ensureHarnesses()
        guard !store.isForging else {
            throw StudioToolError.failed("another asset is being generated; wait for it or call forge_cancel")
        }
        let fromPass = store.forgeFollowUpPass(for: base)
        let result = await store.performForgeAssetGeneration(prompt: prompt, recordUndoSnapshot: true, base: base).value
        let generated = try result.get()
        guard store.persistence.loadForgeHistory().contains(where: { $0.id == generated.id }) else {
            throw StudioToolError.failed("generated '\(generated.title)' but could not save it to history")
        }
        return ["asset": summary(generated), "refined_from": .string(base.id), "from_pass": .string(fromPass.rawValue)]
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
        .forgeAssetExport, verb: "export",
        "Export an asset to a file: png, jpg or avif for a picture, svg for 2D, json for 2D or 3D, and usdz or glb for the mesh of a 3D asset",
        mutates: true,
        inputs: [
            "asset": assetInput,
            "format": ToolInput.text("png, jpg, avif, svg, json, usdz or glb (default: png for a picture, svg for 2D, json for 3D)"),
            "width": ToolInput.integer("Make a picture this wide, 16 to 8192; it is never enlarged"),
            "crop": ToolInput.text("Keep one part of a picture: left,top,width,height in its own pixels. Use the same crop on each version of a scene, so that they line up"),
            "cut_out": ToolInput.flag("Remove a flat green (#00ff00) background and trim to the subject, for png or avif (default false)"),
            "unlit": ToolInput.text("Asset ID of the same scene with its lights off. Writes only the light, white on clear, as png or avif: a CSS mask that gives the scene's lamps any colour"),
            "path": ToolInput.text("Absolute file path in Desktop, Documents, Downloads or a linked checkout (default: the app's exports folder)"),
            "overwrite": ToolInput.flag("Replace an existing file (default false)")
        ]
    )) { context in
        let found = try asset(context)
        let unlit = try context.arguments.text("unlit").map { try asset(context, id: $0) }
        let format = try context.arguments.choice("format", ForgeExportFormat.self) ?? (found.kind == .image ? .png : found.kind == .visual2d ? .svg : .json)
        let url = try context.store.exportForgeAsset(
            found, format: format, path: context.arguments.text("path"),
            overwrite: try context.arguments.bool("overwrite") ?? false, width: try context.arguments.int("width", in: 16...8192),
            crop: context.arguments.text("crop"), cutOut: try context.arguments.bool("cut_out") ?? false, unlit: unlit
        )
        return ["format": .string(format.rawValue), "paths": .strings([url.path])]
    }

    /// The asset that an option other than `asset` names.
    @MainActor private static func asset(_ context: StudioToolContext, id: String) throws -> ForgeAsset {
        guard let found = context.store.forgeHistory.first(where: { $0.id.lowercased() == id.lowercased() }) else {
            throw StudioToolError.notFound(kind: "asset", id: id)
        }
        return found
    }

    private static let compare = StudioTool(describe(
        .forgeAssetCompare, verb: "compare",
        "Say where two pictures of one scene differ, as percentages of the picture, to place buttons, labels or a mask on the part that changes",
        inputs: ["asset": assetInput, "with": ToolInput.text("Asset ID of the other version of the scene")], required: ["with"]
    )) { context in
        @MainActor func picture(_ asset: ForgeAsset) throws -> CGImage {
            guard let file = context.store.forgeImageURL(asset) else { throw StudioToolError.failed("'\(asset.title)' is not a picture") }
            return try PictureFile.read(file)
        }
        let second = try asset(context, id: try context.arguments.requiredText("with"))
        let areas = try PictureDifference.areas(try picture(try asset(context)), try picture(second))
        func rounded(_ value: Double) -> ToolValue { .number((value * 100).rounded() / 100) }
        return ["areas": .array(areas.map {
            ["left": rounded($0.left), "top": rounded($0.top), "width": rounded($0.width), "height": rounded($0.height),
             "center": rounded($0.left + $0.width / 2)]
        })]
    }

    @MainActor
    private static func imageOutput(_ asset: ForgeAsset, store: StudioStore, extra: [String: ToolValue] = [:]) -> StudioToolOutput {
        var fields = extra
        fields["asset"] = summary(asset)
        fields["file"] = .text(store.forgeImageURL(asset)?.path)
        if let preview = store.forgePreview(asset) { fields["images"] = .array([preview]) }
        return StudioToolOutput(fields)
    }

    private static let generateImage = StudioTool(describe(
        .forgeImageGenerate, verb: "image", "Make a picture with an image model, save it to history and return it. Takes up to two minutes; calls can run at the same time",
        mutates: true,
        inputs: [
            "prompt": ToolInput.text("The subject, material, light, camera, background and mood"),
            "title": ToolInput.text("Short name, also used for file names"),
            "model": ToolInput.text("astra (crisp edges, marks, cut-outs) or nano-banana (materials, light, photography; default)"),
            "shape": ToolInput.text("square, landscape, portrait, wide or tall (default landscape)"),
            "references": ToolInput.text("Pictures to work from: asset IDs or absolute file paths, as a list"),
            "characters": ToolInput.list("Brand characters in the scene, by ID from brand_get. Their look, pictures and product logo are added"),
            "use_brand": ToolInput.flag("Add the active design system's colours to the description (default true)")
        ], required: ["prompt"], gate: .localAssetGeneration
    )) { context in
        let arguments = context.arguments
        let store = context.store
        var files: [URL] = []
        var temporary: [URL] = []
        defer { temporary.forEach { try? FileManager.default.removeItem(at: $0) } }
        var sources: [String] = []
        var prompt = try arguments.requiredText("prompt")
        var references = arguments.textList("references") ?? []
        if let names = arguments.textList("characters"), !names.isEmpty {
            let brand = store.brand(for: try context.designSystem().id)
            let cast = try names.map { name in
                guard let found = brand.characters.first(where: { $0.id == name.lowercased() }) else { throw StudioToolError.notFound(kind: "character", id: name) }
                return found
            }
            let looks = cast.map { "\($0.name): \($0.look)" }.joined(separator: "\n")
            var logos: [String] = []
            for product in cast.compactMap(\.product) {
                guard let logo = try store.logoReference(of: product, in: brand) else { continue }
                files.append(logo.file)
                temporary.append(logo.file)
                sources.append(logo.markID)
                logos.append("Reference picture \(files.count) is the exact logo of \(product). Keep its silhouette.")
            }
            prompt = (["Keep these characters exactly as in the reference pictures.", brand.characterStyle, looks] + logos + ["", "Scene: \(prompt)"]).joined(separator: "\n")
            for picture in cast.flatMap(\.pictures) where !references.contains(picture) { references.append(picture) }
        }
        for reference in references {
            if let asset = store.forgeHistory.first(where: { $0.id == reference.lowercased() }), let file = store.forgeImageURL(asset) {
                files.append(file)
                sources.append(asset.id)
            } else if reference.hasPrefix("/") {
                let file = URL(fileURLWithPath: reference)
                _ = try PictureFile.read(file)
                files.append(file)
                sources.append(file.lastPathComponent)
            } else { throw StudioToolError.notFound(kind: "picture", id: reference) }
        }
        let made = try await store.generateForgeImage(
            ForgeImageRequest(
                prompt: prompt, model: try arguments.choice("model", ForgeImageModel.self) ?? .nanoBanana,
                shape: try arguments.choice("shape", ForgeImageShape.self) ?? .landscape, references: files),
            title: arguments.text("title"), sources: sources, useBrand: try arguments.bool("use_brand") ?? true)
        return imageOutput(made, store: store)
    }

    private static let imageModels = StudioTool(describe(
        .forgeImageModels, verb: "image-models", "List the image models, what each is good at and whether its harness is installed"
    )) { context in
        ["models": .array(ForgeImageModel.allCases.map { model in
            [
                "id": .string(model.rawValue), "title": .string(model.title), "good_at": .string(model.strengths),
                "harness": .string(model.harnessTitle), "available": .bool(context.store.imageGenerator.isAvailable(model)),
                "detected": .bool(context.store.detectedHarnessIDs.contains(model.harnessID))
            ]
        })]
    }
}
