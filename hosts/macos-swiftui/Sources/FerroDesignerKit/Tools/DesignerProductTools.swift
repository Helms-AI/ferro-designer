import Foundation

public enum DesignerProductTools: StudioToolModule {
    private enum Action: String, CaseIterable { case stage, verify, adopt, deferAdoption = "defer" }

    public static let tools: [StudioTool] = [
        StudioTool(StudioCapabilityDescriptor(
            id: .designerProduct, cliVerb: "designer", cliSubverb: "product", category: "projects",
            summary: "Stage a website, SwiftUI welcome view and icons from the chosen project mark. Verify or record a local decision for a single destination. No checkout writes.",
            mutatesDisk: true, inputProperties: [
                "action": ToolInput.text("stage, verify, adopt or defer"),
                "project": ToolInput.text("Project ID"),
                "system": ToolInput.text("Optional assertion of the linked design system"),
                "product": ToolInput.text("Chosen product mark in the brand. Omit for the overall brand."),
                "board_id": ToolInput.text("Selected design direction board for both previews"),
                "board_revision": ToolInput.integer("Board revision approved for this stage"),
                "previous_id": ToolInput.text("Prior stage of the same product to compare"),
                "web_repo": ToolInput.text("Linked website repo for web_handoff_id"),
                "web_handoff_id": ToolInput.text("Optional reviewed website proposal"),
                "native_repo": ToolInput.text("Linked native repo for native_handoff_id"),
                "native_handoff_id": ToolInput.text("Optional reviewed SwiftUI proposal"),
                "stage_id": ToolInput.text("Immutable local stage for verify, adopt and defer"),
                "asset_audit": ToolInput.flag("On verify, report derivative sizes, missing files and duplicates with optional FerroDisk checks"),
                "destination": ToolInput.text("web, native or icons for a local decision")
            ], requiredInputs: ["action", "project"]
        )) { context in try await execute(context) }
    ]

    @MainActor
    private static func execute(_ context: StudioToolContext) async throws -> StudioToolOutput {
        let args = context.arguments
        guard let action = try args.choice("action", Action.self) else { throw StudioToolError.missingArgument("action") }
        let audit = try args.bool("asset_audit") ?? false
        guard !audit || action == .verify else {
            throw StudioToolError.invalidArgument(name: "asset_audit", reason: "available only for verify")
        }
        _ = try args.requiredText("project")
        let project = try context.project()
        let system = try context.boundSystem(for: project)
        let store = context.store
        let archive = try ProductArchive(folder: store.persistence.rootURL, project: project)
        let id: String
        if action == .stage {
            let product = args.text("product")
            let identity = try ProductIdentity(store: store, system: system, product: product)
            var links: [ProductHandoff] = []
            for target in [ProductDestination.web, .native] {
                let repo = target.rawValue + "_repo"
                let handoff = target.rawValue + "_handoff_id"
                if args[repo] != nil || args[handoff] != nil {
                    links.append(try ProductHandoff(repo: args.requiredText(repo), id: args.requiredText(handoff), destination: target))
                }
            }
            let previous = args.text("previous_id")
            if let previous {
                let prior = try archive.read(previous)
                guard prior.brand.system == system.id, prior.brand.product == product else {
                    throw StudioToolError.failed("Choose the previous stage of this product and design system.")
                }
            }
            let board: ProductBoard?
            if args["board_id"] != nil || args["board_revision"] != nil {
                guard let revision = try args.int("board_revision", in: 1...Int.max) else {
                    throw StudioToolError.missingArgument("board_revision")
                }
                board = try ProductBoard(store: store, project: project.id, brand: identity.revision,
                                         id: args.requiredText("board_id"), revision: revision)
            } else { board = nil }
            let exports = try ProductExport(identity: identity, board: board).files()
            let manifest = ProductManifest(version: 1, project: project.id, brand: identity.revision, board: board, handoffs: links,
                                           previous: previous, files: exports.map(\.asset))
            guard try await manifest.validateHandoffs(in: store).isEmpty else {
                throw StudioToolError.failed("Refresh the handoffs and check that each targets the correct platform and design revision.")
            }
            id = try archive.save(manifest, files: exports)
        } else {
            id = try args.requiredText("stage_id")
        }
        let manifest = try archive.read(id)
        var drifts = try archive.drifts(manifest)
        let pin = try manifest.brand.digest()
        let current = try? ProductIdentity(store: store, system: system, product: manifest.brand.product)
        if try current?.revision.digest() != pin { drifts.append("brand_revision") }
        if let board = manifest.board {
            let latest = try? ProductBoard(store: store, project: project.id, brand: manifest.brand,
                                           id: board.id, revision: board.revision)
            if latest != board { drifts.append("board_revision") }
        }
        drifts += try await manifest.validateHandoffs(in: store)
        if action == .adopt || action == .deferAdoption {
            guard let target = try args.choice("destination", ProductDestination.self) else {
                throw StudioToolError.missingArgument("destination")
            }
            guard action != .adopt || drifts.isEmpty else {
                throw StudioToolError.failed("Resolve changed files and references before adopting this stage.")
            }
            _ = try archive.decision(id, target, update: action == .adopt ? .adopted : .deferred)
        }
        let previous = try manifest.previous.map(archive.read)
        var changed = Set(manifest.files.map(\.path))
        for file in previous?.files ?? [] {
            if manifest.files.contains(where: { $0.path == file.path && $0.digest == file.digest }) {
                changed.remove(file.path)
            } else { changed.insert(file.path) }
        }
        let statuses = try ProductDestination.allCases.map { target -> ToolValue in
            let decision = try archive.decision(id, target)
            return ["destination": .string(target.rawValue), "status": .string(decision.rawValue),
                    "affected": .bool(changed.contains { $0.hasPrefix(target.rawValue + "/") }),
                    "handoff_id": .text(manifest.handoffs.first { $0.destination == target }?.id)]
        }
        var result: StudioToolOutput = [
            "project": .string(project.id), "stage_id": .string(id), "brand_revision": .string(pin),
            "board_id": .text(manifest.board?.id), "board_revision": manifest.board.map { .int($0.revision) } ?? .null,
            "mark_evidence": ["light": try ToolValue(encoding: manifest.brand.light.evidence),
                              "dark": try ToolValue(encoding: manifest.brand.dark.evidence)],
            "folder": .string(try archive.folder(id).path), "files": try ToolValue(encoding: manifest.files),
            "changed": .array(changed.sorted().map(ToolValue.string)), "drifts": .array(drifts.map(ToolValue.string)),
            "verified": .bool(drifts.isEmpty), "destinations": .array(statuses), "checkout_written": false
        ]
        if audit {
            let assets = try ProductAssetAudit(folder: archive.folder(id), manifest: manifest)
            result.fields["asset_audit"] = try await assets.report(drifts: drifts, runner: store.processRunner)
            // An external measurement suspends this task. Never certify a stage changed in the meantime.
            if let current = try? archive.read(id) {
                drifts += try archive.drifts(current).filter { !drifts.contains($0) }
            } else {
                drifts.append("manifest.json")
            }
            result.fields["verified"] = .bool(drifts.isEmpty)
            result.fields["drifts"] = .strings(drifts)
        }
        result.fields["rights_recorded"] = .bool(drifts.isEmpty && manifest.brand.light.evidence?.recorded == true &&
                                                 manifest.brand.dark.evidence?.recorded == true)
        return result
    }
}
