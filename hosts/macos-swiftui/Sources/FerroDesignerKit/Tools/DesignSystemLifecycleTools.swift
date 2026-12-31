import Foundation

/// Import, art directions, upstream drift and releases.
extension DesignSystemTools {
    private enum RegressionAction: String, CaseIterable {
        case compare
        case saveBaseline = "save_baseline"
    }

    static let lifecycleTools: [StudioTool] = [
        StudioTool(descriptor(.dsImportSources, "import-sources", "List design systems found on this Mac that ds_import can bring in", writes: false, hasSystem: false)) { context in
            context.store.refreshDiscoveredClaudeSystems()
            return ["sources": try ToolValue(encoding: context.store.discoveredClaudeSystems)]
        },
        StudioTool(descriptor(.dsImport, "import", "Import a design system and make it active. Give exactly one of source, path or content", inputs: [
            "source": ToolInput.text("ID from ds_import_sources"),
            "path": ToolInput.text("Absolute path to a bundle folder, zip, or DESIGN.md, CSS, HTML, GPL or JSON file"),
            "content": ToolInput.text("Pasted DESIGN.md, CSS variables, HTML or DTCG JSON; needs name"),
            "name": ToolInput.text("Name for the imported system"),
            "mode": ToolInput.text("fork (default), standalone or linked_base"),
            "replace": ToolInput.flag("Replace an existing system with the same ID")
        ], hasSystem: false)) { context in
            let args = context.arguments
            guard ["source", "path", "content"].filter({ args.text($0) != nil }).count == 1 else {
                throw StudioToolError.failed("give exactly one of source, path or content")
            }
            let store = context.store
            let mode = try args.choice("mode", InheritanceMode.self) ?? .fork
            let name = args.text("name")
            var payload: ImportedBundlePayload
            let label: String
            if let id = args.text("source") {
                store.refreshDiscoveredClaudeSystems()
                guard let item = store.discoveredClaudeSystems.first(where: { $0.id == id }) else {
                    throw StudioToolError.notFound(kind: "import source", id: id)
                }
                payload = try store.claudeDiscovery.importDiscoveredPayload(item, customName: name, mode: mode)
                label = item.sourceLabel
            } else if let content = args.text("content") {
                let model = try await store.claudeDiscovery.extractFromPastedContent(content, name: try args.requiredText("name"), mode: mode).get()
                payload = ImportedBundlePayload(model: model)
                label = "pasted content"
            } else {
                let url = try context.localPath("path")
                payload = try await store.claudeDiscovery.importHandoffPayload(from: url, customName: name, mode: mode)
                label = url.lastPathComponent
            }
            do {
                if let name, let slug = Optional(PathValidator.slugify(name)), !slug.isEmpty {
                    payload.model.name = name
                    payload.model.id = slug
                }
                let id = try PathValidator.validateSlug(payload.model.id)
                if store.designSystems.contains(where: { $0.id == id }), try args.bool("replace") != true {
                    throw StudioToolError.failed("design system \(id) already exists; give another name, or pass replace=true")
                }
            } catch {
                if let folder = payload.temporaryDirectoryToCleanup { try? FileManager.default.removeItem(at: folder) }
                throw error
            }
            let model = payload.model
            store.applyImportedDesignSystem(model, bundledFiles: payload.bundledFiles, temporaryCleanupDir: payload.temporaryDirectoryToCleanup, sourceSummary: label)
            _ = try store.persistence.saveDesignSystem(model)
            let bundle = store.persistence.bundleDirectoryURL(for: model.id)
            let missing = model.assets.filter { !FileManager.default.fileExists(atPath: bundle.appendingPathComponent($0.relativePath).path) }
            return [
                "system": .string(model.id), "name": .string(model.name), "active": true, "tokens": .int(model.tokens.count),
                "components": .int(model.components.count), "assets": .int(model.assets.count),
                "missing_asset_files": .strings(missing.map(\.relativePath))
            ]
        },
        StudioTool(descriptor(.dsDirectionsExplore, "explore-directions", "Generate three art directions from a brief, to review before ds_directions_apply", writes: false, inputs: [
            "brief": ToolInput.text("What the product should feel like")
        ], required: ["brief"], needsApp: true)) { context in
            let brief = try context.arguments.requiredText("brief")
            let ds = try context.designSystem()
            await context.ensureHarnesses()
            guard let result = await context.store.exploreArtDirections(brief: brief, in: ds.id) else {
                throw StudioToolError.failed("no art directions were generated")
            }
            return [
                "system": .string(ds.id), "source": .string(result.sourceLabel),
                "candidates": .array(result.candidates.enumerated().map { offset, item in
                    [
                        "candidate": .string("\(offset + 1)"), "id": .string(item.id), "title": .string(item.title),
                        "rationale": .string(item.rationale), "model": .string(item.modelLabel),
                        "guardrail_score": .int(item.guardrailScore), "min_wcag": .number(item.wcagMinRatio), "min_apca": .number(item.apcaMinLc),
                        "accent": .string(item.designSystem.resolvedColorHex(named: "color.accent", fallback: "")),
                        "canvas": .string(item.designSystem.resolvedColorHex(named: "color.canvas", fallback: "")),
                        "density": .string(item.designSystem.densityProfile.rawValue),
                        "fonts": .object(item.designSystem.fontFamilies.mapValues(ToolValue.string))
                    ]
                }),
                "layers": .strings(ArtDirectionLayer.allCases.map(\.rawValue))
            ]
        },
        StudioTool(descriptor(.dsDirectionsApply, "apply-direction", "Apply chosen layers of an explored art direction", inputs: [
            "candidate": ToolInput.text("Candidate number (1 to 3) or ID from ds_directions_explore"),
            "layers": ToolInput.list("Any of colors, typography, surfaces_and_radius, brand_mark")
        ], required: ["candidate", "layers"], needsApp: true)) { context in
            let wanted = try context.arguments.requiredText("candidate")
            let layers = try (context.arguments.textList("layers") ?? []).map { raw -> ArtDirectionLayer in
                guard let layer = ArtDirectionLayer(rawValue: raw) else {
                    let valid = ArtDirectionLayer.allCases.map(\.rawValue).joined(separator: ", ")
                    throw StudioToolError.invalidArgument(name: "layers", reason: "'\(raw)' is not one of \(valid)")
                }
                return layer
            }
            guard !layers.isEmpty else { throw StudioToolError.missingArgument("layers") }
            return try context.editDesignSystem { ds in
                guard let candidates = context.store.latestArtDirectionResult?.candidates else {
                    throw StudioToolError.failed("no art directions yet; run ds_directions_explore first")
                }
                let match = candidates.first { $0.id == wanted }
                    ?? Int(wanted).flatMap { candidates.indices.contains($0 - 1) ? candidates[$0 - 1] : nil }
                guard let candidate = match else { throw StudioToolError.notFound(kind: "candidate", id: wanted) }
                context.store.applyArtDirection(candidate, layers: Set(layers), in: ds.id)
                if layers.contains(.brandMark) {
                    let emblem = context.store.persistence.bundleDirectoryURL(for: ds.id).appendingPathComponent("assets/art-direction-emblem.svg")
                    guard FileManager.default.fileExists(atPath: emblem.path) else {
                        throw StudioToolError.failed("the layers were applied, but the emblem file could not be written")
                    }
                }
                return ["applied": .string(candidate.title), "layers": .strings(layers.map(\.rawValue))]
            }
        },
        StudioTool(descriptor(.dsUpstreamCheck, "check-upstream", "Compare a design system with an upstream copy and suggest what to take", writes: false, inputs: [
            "source": ToolInput.text("Absolute path to the upstream bundle or tokens JSON")
        ], required: ["source"])) { context in
            let ds = try context.designSystem()
            let report = try context.store.checkUpstreamDrift(upstreamURL: try context.localPath("source"), in: ds.id).get()
            return [
                "system": .string(ds.id), "has_drift": .bool(report.hasDrift),
                "tokens": .array(report.tokenDiffs.map {
                    [
                        "name": .string($0.tokenName), "base": .text($0.baseValue), "local": .text($0.localValue),
                        "upstream": .text($0.upstreamValue), "suggested": .string($0.resolution.rawValue)
                    ]
                }),
                "components": .array(report.componentDiffs.map {
                    ["name": .string($0.componentName), "change": .string($0.changeSummary), "suggested": .string($0.resolution.rawValue)]
                })
            ]
        },
        StudioTool(descriptor(.dsUpstreamApply, "apply-upstream", "Merge upstream changes, using the suggestions from ds_upstream_check unless you override them", inputs: [
            "source": ToolInput.text("Absolute path to the upstream bundle or tokens JSON"),
            "tokens": ToolInput.object("Overrides by token name: keep_local or take_upstream"),
            "components": ToolInput.object("Overrides by component name: keep_local or take_upstream")
        ], required: ["source"])) { context in
            let url = try context.localPath("source")
            let tokenChoices = try context.arguments.decode("tokens", as: [String: DriftResolution].self) ?? [:]
            let componentChoices = try context.arguments.decode("components", as: [String: DriftResolution].self) ?? [:]
            return try context.editDesignSystem { ds in
                let upstream = try UpstreamDriftService.parseUpstream(from: url)
                var report = try context.store.checkUpstreamDrift(upstreamURL: url, in: ds.id).get()
                for (name, choice) in tokenChoices {
                    guard let index = report.tokenDiffs.firstIndex(where: { $0.tokenName == name }) else {
                        throw StudioToolError.notFound(kind: "token difference", id: name)
                    }
                    report.tokenDiffs[index].resolution = choice
                }
                for (name, choice) in componentChoices {
                    guard let index = report.componentDiffs.firstIndex(where: { $0.componentName == name }) else {
                        throw StudioToolError.notFound(kind: "component difference", id: name)
                    }
                    report.componentDiffs[index].resolution = choice
                }
                context.store.applyUpstreamDriftResolutions(report, upstream: upstream, in: ds.id)
                return [
                    "tokens_taken": .strings(report.tokenDiffs.filter { $0.resolution == .takeUpstream }.map(\.tokenName)),
                    "components_taken": .strings(report.componentDiffs.filter { $0.resolution == .takeUpstream }.map(\.componentName))
                ]
            }
        },
        StudioTool(descriptor(.releasePreview, verb: "release", "preview", category: "release", "Show the next version and changelog without releasing", writes: false, inputs: [
            "bump": ToolInput.text("patch (default), minor or major")
        ])) { context in
            let ds = try context.designSystem()
            let bump = try context.arguments.choice("bump", SemVerBump.self) ?? .patch
            guard let release = context.store.previewRelease(bump: bump, in: ds.id) else {
                throw StudioToolError.failed("could not preview a release of \(ds.id)")
            }
            return [
                "system": .string(ds.id), "version": .string(release.version), "previous_version": .string(release.previousVersion),
                "lock_sha256": .string(release.lockSha256), "changelog": .strings(release.changelogLines)
            ]
        },
        StudioTool(descriptor(.releaseHistory, verb: "release", "history", category: "release", "List past releases, newest first", writes: false)) { context in
            let ds = try context.designSystem()
            let releases = ReleaseManagerService.loadReleases(bundleURL: context.store.persistence.bundleDirectoryURL(for: ds.id))
            return ["system": .string(ds.id), "current_version": .string(ds.version), "releases": try ToolValue(encoding: releases)]
        },
        StudioTool(descriptor(.dsVisualRegression, "visual-regression", "Compare the system's rendered specimen with its saved baseline, or save a new baseline", inputs: [
            "action": ToolInput.text("compare (default) or save_baseline"),
            "replace": ToolInput.flag("Replace the baseline already saved for this version")
        ], needsApp: true)) { context in
            let ds = try context.designSystem()
            let action = try context.arguments.choice("action", RegressionAction.self) ?? .compare
            guard let render = context.store.specimenRenderer else {
                throw StudioToolError.failed("the app window is not ready to draw the specimen")
            }
            guard let png = render(ds, context.store.previewsLightMode(ds)) else {
                throw StudioToolError.failed("could not draw the specimen for \(ds.id)")
            }
            switch action {
            case .saveBaseline:
                let bundle = context.store.persistence.bundleDirectoryURL(for: ds.id)
                let existing = bundle.appendingPathComponent("receipts/snapshots/\(ds.version)/specimen.png")
                if FileManager.default.fileExists(atPath: existing.path), try context.arguments.bool("replace") != true {
                    throw StudioToolError.failed("version \(ds.version) already has a baseline; pass replace=true to replace it")
                }
                guard let url = context.store.saveReleaseVisualBaseline(pngData: png, version: ds.version, in: ds.id) else {
                    throw StudioToolError.failed("could not save the baseline for \(ds.id)")
                }
                return ["system": .string(ds.id), "baseline_version": .string(ds.version), "path": .string(url.path)]
            case .compare:
                guard let metric = context.store.evaluateVisualRegression(candidatePNG: png, in: ds.id) else {
                    throw StudioToolError.failed("\(ds.id) has no baseline yet; run this with action=save_baseline first")
                }
                return [
                    "system": .string(ds.id), "baseline_version": .text(context.store.latestVisualRegressionBaselineVersion),
                    "passed": .bool(metric.passedThreshold), "diff_percent": .number(metric.diffPercent),
                    "threshold_percent": .number(metric.thresholdPercent), "changed_pixels": .int(metric.changedPixels)
                ]
            }
        }
    ]
}
