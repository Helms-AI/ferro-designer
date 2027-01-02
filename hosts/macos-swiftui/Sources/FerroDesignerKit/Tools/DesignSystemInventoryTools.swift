import Foundation

/// Components, page patterns, assets and references.
extension DesignSystemTools {
    private enum ReferenceSource: String, CaseIterable { case mobbin, figma, getdesign, web, local }

    private static let assetExtensions = ["svg", "png", "webp", "gif", "jpg", "jpeg"]

    static let inventoryTools: [StudioTool] = [
        StudioTool(descriptor(
            .dsStorybook, "storybook",
            "Build the storybook of a design system: one HTML page, with its styles inside and no script, that shows every component that has markup, by tier of atomic design. Writes nothing",
            writes: false,
            inputs: [
                "light": ToolInput.flag("True to open the page in its light appearance. The page has both and a switch. Default false"),
                "html": ToolInput.flag("False to get only the chapters and leave the page out. Default true")
            ])) { context in
            let system = try context.designSystem()
            let book = ComponentStorybook(designSystem: system, lightMode: try context.arguments.bool("light") ?? false)
            var output: StudioToolOutput = [
                "design_system": .string(system.name), "components": .int(book.storyCount), "summary": .string(book.summary),
                "chapters": .array(book.chapters.map { ["title": .string($0.title), "components": .strings($0.stories.map(\.name))] }),
                // The name a repository has for the page. project_sync_components writes it there.
                "file_name": .string(ComponentStorybook.fileName)
            ]
            if try context.arguments.bool("html") ?? true { output.fields["html"] = .string(book.html) }
            return output
        },
        StudioTool(descriptor(.dsComponentDelete, "delete-component", "Delete a component contract", inputs: [
            "component": ToolInput.text("Exact component name")
        ], required: ["component"], confirm: true)) { context in
            let name = try context.arguments.requiredText("component")
            return try context.editDesignSystem { ds in
                guard ds.components.contains(where: { $0.name == name }) else {
                    throw StudioToolError.notFound(kind: "component", id: name)
                }
                context.store.deleteComponent(named: name, in: ds.id)
                return ["deleted": .string(name)]
            }
        },
        StudioTool(descriptor(.componentScaffold, verb: "component", "scaffold", category: "repos", "Preview the source file for a component in a linked repo, or write it with write=true", inputs: [
            "component": ToolInput.text("Component name"),
            "repo": ToolInput.repo,
            "project": ToolInput.project,
            "write": ToolInput.flag("Write the file (default: false, preview only)"),
            "overwrite": ToolInput.flag("Replace the file if it exists")
        ], required: ["component", "repo"])) { context in
            let ds = try context.designSystem()
            let project = try context.project()
            let repo = try context.linkedRepo()
            let name = try context.arguments.requiredText("component")
            guard let spec = ds.components.first(where: { $0.name.lowercased() == name.lowercased() }) else {
                throw StudioToolError.notFound(kind: "component", id: name)
            }
            guard let preview = context.store.previewComponentScaffold(spec: spec, repoFullName: repo.fullName, in: ds.id, projectID: project.id) else {
                throw StudioToolError.failed("could not build the scaffold for \(name)")
            }
            let write = try context.arguments.bool("write") ?? false
            if write {
                if preview.fileAlreadyExists, try context.arguments.bool("overwrite") != true {
                    throw StudioToolError.failed("\(preview.relativePath) already exists; pass overwrite=true to replace it")
                }
                _ = try context.store.writeComponentScaffold(preview, projectID: project.id).get()
            }
            return [
                "system": .string(ds.id), "repo": .string(repo.fullName), "path": .string(preview.relativePath),
                "language": .string(preview.language), "content": .string(preview.content),
                "file_exists": .bool(preview.fileAlreadyExists || write), "written": .bool(write)
            ]
        },
        StudioTool(descriptor(.patternList, verb: "pattern", "list", "List the built-in page patterns", writes: false, hasSystem: false)) { _ in
            ["patterns": try ToolValue(encoding: PagePatternSpec.builtIns)]
        },
        StudioTool(descriptor(.patternWrite, verb: "pattern", "write", category: "repos", "Preview a page pattern for a linked repo, or write it with write=true", inputs: [
            "pattern": ToolInput.text("Pattern ID from pattern_list"),
            "repo": ToolInput.repo,
            "project": ToolInput.project,
            "write": ToolInput.flag("Write the file (default: false, preview only)"),
            "overwrite": ToolInput.flag("Replace the file if it exists")
        ], required: ["pattern", "repo"])) { context in
            let ds = try context.designSystem()
            let repo = try context.linkedRepo()
            let id = try context.arguments.requiredText("pattern")
            guard PagePatternSpec.builtIns.contains(where: { $0.id == id }) else {
                let valid = PagePatternSpec.builtIns.map(\.id).joined(separator: ", ")
                throw StudioToolError.invalidArgument(name: "pattern", reason: "'\(id)' is not one of \(valid)")
            }
            let preview = try context.store.previewPagePatternScaffold(patternId: id, repoFullName: repo.fullName, in: ds.id).get()
            let write = try context.arguments.bool("write") ?? false
            let existed = FileManager.default.fileExists(atPath: preview.targetURL.path)
            if write {
                let overwrite = try context.arguments.bool("overwrite") ?? false
                if existed, !overwrite {
                    throw StudioToolError.failed("\(preview.relativePath) already exists; pass overwrite=true to replace it")
                }
                _ = try context.store.writePagePatternScaffold(preview, overwrite: overwrite).get()
            }
            return [
                "system": .string(ds.id), "repo": .string(repo.fullName), "path": .string(preview.relativePath),
                "stack": .string(preview.stackLabel), "content": .string(preview.content),
                "file_exists": .bool(existed || write), "written": .bool(write)
            ]
        },
        StudioTool(descriptor(.dsAssetAdd, "add-asset", "Copy a local image into the design system (15 MB limit)", inputs: [
            "path": ToolInput.text("Absolute path to an svg, png, webp, gif or jpg file"),
            "category": ToolInput.text("Asset category (default: asset)"),
            "replace": ToolInput.flag("Replace an asset with the same file name")
        ], required: ["path"])) { context in
            let url = try context.localPath("path")
            guard assetExtensions.contains(url.pathExtension.lowercased()) else {
                throw StudioToolError.invalidArgument(name: "path", reason: "expected one of \(assetExtensions.joined(separator: ", "))")
            }
            return try context.editDesignSystem { ds in
                if ds.assets.contains(where: { $0.relativePath == "assets/\(url.lastPathComponent)" }),
                   try context.arguments.bool("replace") != true {
                    throw StudioToolError.failed("\(url.lastPathComponent) is already an asset; pass replace=true to replace it")
                }
                let entry = try context.store.addAsset(from: url, category: context.arguments.text("category") ?? "asset", to: ds.id)
                return ["asset": try ToolValue(encoding: entry)]
            }
        },
        StudioTool(descriptor(.dsReferenceAttach, "attach-reference", "Attach a design reference that the assistant sees as context", inputs: [
            "source": ToolInput.text("mobbin, figma, getdesign, web (any other page) or local"),
            "title": ToolInput.text("Reference title"),
            "url": ToolInput.text("https link, or an absolute path for a local file"),
            "notes": ToolInput.text("What to take from it"),
            "scope": ToolInput.text("system (default), component:<name>, repo:<owner/name> or screen:<name>")
        ], required: ["source", "title", "url"])) { context in
            let args = context.arguments
            _ = try args.requiredText("source")
            let source = try args.choice("source", ReferenceSource.self) ?? .local
            let title = try args.requiredText("title")
            let given = try args.requiredText("url")
            let link: String
            if source == .local {
                _ = try context.localPath("url")
                link = given
            } else {
                guard let url = URL(string: given), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else {
                    throw StudioToolError.invalidArgument(name: "url", reason: "expected a web link, got '\(given)'")
                }
                link = DesignReferenceLink.withoutCampaignTags(url)
            }
            return try context.editDesignSystem { ds in
                let scope = args.text("scope") ?? "system"
                let parts = scope.split(separator: ":", maxSplits: 1).map(String.init)
                guard scope == "system" || (parts.count == 2 && ["component", "repo", "screen"].contains(parts[0])) else {
                    throw StudioToolError.invalidArgument(name: "scope", reason: "expected system, component:<name>, repo:<owner/name> or screen:<name>")
                }
                if parts.count == 2, parts[0] == "component", !ds.components.contains(where: { $0.name == parts[1] }) {
                    throw StudioToolError.notFound(kind: "component", id: parts[1])
                }
                let reference = DesignReferenceAttachment(source: source.rawValue, title: title, urlOrPath: link, notes: args.text("notes") ?? "", targetScope: scope)
                context.store.attachReference(reference, in: ds.id)
                return ["reference": try ToolValue(encoding: reference)]
            }
        },
        StudioTool(descriptor(.dsReferenceRemove, "remove-reference", "Remove an attached design reference", inputs: [
            "reference": ToolInput.text("Reference ID")
        ], required: ["reference"])) { context in
            let id = try context.arguments.requiredText("reference")
            return try context.editDesignSystem { ds in
                guard ds.references.contains(where: { $0.id == id }) else {
                    throw StudioToolError.notFound(kind: "reference", id: id)
                }
                context.store.removeReference(id: id, in: ds.id)
                return ["removed": .string(id)]
            }
        }
    ]
}
