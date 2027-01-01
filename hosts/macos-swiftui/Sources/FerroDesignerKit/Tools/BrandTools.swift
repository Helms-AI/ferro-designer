import Foundation

/// The brand of a design system: its idea, marks, board and files.
public enum BrandTools: StudioToolModule {
    public static let tools: [StudioTool] = [get, update, saveMark, deleteMark, saveCharacter, deleteCharacter, board, export]

    private static func describe(_ id: StudioCapabilityID, verb: String, _ summary: String, mutates: Bool = false,
                                 inputs: [String: [String: String]] = [:], required: [String] = [], confirm: Bool = false) -> StudioCapabilityDescriptor {
        var all = inputs
        all["system"] = ToolInput.system
        return StudioCapabilityDescriptor(id: id, cliVerb: "brand", cliSubverb: verb, category: "brand", summary: summary, mutatesDisk: mutates,
                                          inputProperties: all, requiredInputs: required, requiresConfirmation: confirm)
    }

    private static let get = StudioTool(describe(.brandGet, verb: "get", "Read a design system's brand: idea, voice, rules and marks")) { context in
        ["brand": try ToolValue(encoding: context.store.brand(for: try context.designSystem().id))]
    }

    private static let update = StudioTool(describe(
        .brandUpdate, verb: "update", "Change the brand's name, line, idea, voice, rules or spacing; fields left out keep their value", mutates: true,
        inputs: [
            "name": ToolInput.text("Brand name"), "line": ToolInput.text("One sentence that says what it is"),
            "idea": ToolInput.text("The thought behind the marks"), "voice": ToolInput.list("How it speaks, one trait each"),
            "rules": ToolInput.list("How to use the marks, one rule each"),
            "character_style": ToolInput.text("What all characters share: proportions, material, light, and what never appears"),
            "clear_space": ToolInput.number("Empty space around a mark as a share of its height, 0 to 1"),
            "minimum_size": ToolInput.integer("Smallest symbol height in pixels, 8 to 128")
        ]
    )) { context in
        let arguments = context.arguments
        var brand = context.store.brand(for: try context.designSystem().id)
        brand.name = arguments.text("name") ?? brand.name
        brand.line = arguments.text("line") ?? brand.line
        brand.idea = arguments.text("idea") ?? brand.idea
        brand.voice = try arguments.decode("voice", as: [String].self) ?? brand.voice
        brand.rules = try arguments.decode("rules", as: [String].self) ?? brand.rules
        brand.characterStyle = arguments.text("character_style") ?? brand.characterStyle
        brand.clearSpace = try arguments.double("clear_space", in: 0...1) ?? brand.clearSpace
        brand.minimumSize = try arguments.int("minimum_size", in: 8...128) ?? brand.minimumSize
        try context.store.saveBrand(brand)
        return ["brand": try ToolValue(encoding: brand)]
    }

    private static let saveMark = StudioTool(describe(
        .brandMarkSave, verb: "mark-save", "Add or change a logo, wordmark, lockup, app icon or pattern; fields left out keep their value", mutates: true,
        inputs: [
            "id": ToolInput.text("Mark ID to change (default: made from the title)"), "title": ToolInput.text("Name of the mark"),
            "role": ToolInput.text("symbol, wordmark, lockup, app-icon or pattern (default symbol)"),
            "ground": ToolInput.text("Background it is drawn for: any, light or dark (default any)"),
            "status": ToolInput.text("candidate, chosen or retired (default candidate); choosing replaces the earlier choice"),
            "svg": ToolInput.text("The drawing as SVG, with lettering as paths"), "asset": ToolInput.text("Or an Asset Forge picture's ID"),
            "product": ToolInput.text("Product of the family it belongs to (default: the brand itself)"),
            "provenance": ToolInput.text("Creator or source for this exact mark. Pair with usage_rights."),
            "usage_rights": ToolInput.text("Recorded permission and permitted uses. Pair with provenance."),
            "material": ToolInput.text("Material or finish to preserve in variants"),
            "parent_mark": ToolInput.text("Original mark for a new variant of the same role and product"),
            "parent_revision": ToolInput.text("Exact parent drawing revision returned by mark-save"),
            "lock_geometry": ToolInput.flag("Preserve the drawing geometry in edits and derived variants"),
            "lock_palette": ToolInput.flag("Preserve the drawing colors in edits and derived variants"),
            "rationale": ToolInput.text("Why it looks this way")
        ]
    )) { context in
        let arguments = context.arguments
        let store = context.store
        let system = try context.designSystem()
        let id = PathValidator.slugify(try arguments.text("id") ?? arguments.requiredText("title"))
        guard !id.isEmpty else { throw StudioToolError.invalidArgument(name: "title", reason: "needs letters or digits") }
        var mark = store.persistence.loadBrands()[system.id]?.marks.first { $0.id == id }
            ?? BrandMark(id: id, title: arguments.text("title") ?? id, role: .symbol, ground: .any, status: .candidate, rationale: "")
        mark.title = arguments.text("title") ?? mark.title
        mark.role = try arguments.choice("role", BrandMarkRole.self) ?? mark.role
        mark.ground = try arguments.choice("ground", BrandGround.self) ?? mark.ground
        mark.status = try arguments.choice("status", BrandMarkStatus.self) ?? mark.status
        mark.product = arguments.text("product") ?? mark.product
        mark.rationale = arguments.text("rationale") ?? mark.rationale
        if let svg = arguments.text("svg") {
            let clean = SVGSanitizer.sanitize(svg)
            guard clean.contains("<svg"), clean.contains("viewBox") else {
                throw StudioToolError.invalidArgument(name: "svg", reason: "needs an <svg> element with a viewBox")
            }
            mark.svg = clean
            mark.assetID = nil
        } else if let asset = arguments.text("asset") {
            guard let found = store.forgeHistory.first(where: { $0.id == asset.lowercased() && $0.kind != .scene3d }) else {
                throw StudioToolError.notFound(kind: "picture", id: asset)
            }
            mark.assetID = found.kind == .image ? found.id : nil
            mark.svg = found.svgOrHtml.map(SVGSanitizer.sanitize)
        }
        guard mark.svg != nil || mark.assetID != nil else { throw StudioToolError.missingArgument("svg or asset") }
        mark = try store.saveBrandMark(mark, systemID: system.id, edit: BrandEvidenceEdit(arguments))
        let revision = DirectionArtwork(store: store, mark: mark, ground: mark.ground)?.mark.revision
        return ["mark": ["id": .string(mark.id), "title": .string(mark.title), "role": .string(mark.role.rawValue),
                         "revision": .text(revision), "evidence": try ToolValue(encoding: mark.evidence),
                         "ground": .string(mark.ground.rawValue), "status": .string(mark.status.rawValue), "product": .text(mark.product)]]
    }

    private static let deleteMark = StudioTool(describe(
        .brandMarkDelete, verb: "mark-delete", "Delete a mark for good; to keep it on record, save it with status=retired", mutates: true,
        inputs: ["id": ToolInput.text("Mark ID from brand_get")], required: ["id"], confirm: true
    )) { context in
        let id = try context.arguments.requiredText("id")
        var brand = context.store.brand(for: try context.designSystem().id)
        guard let index = brand.marks.firstIndex(where: { $0.id == id }) else { throw StudioToolError.notFound(kind: "mark", id: id) }
        brand.marks.remove(at: index)
        try context.store.saveBrand(brand)
        if context.store.brandFocus == id { context.store.brandFocus = nil }
        return ["deleted": .string(id)]
    }

    private static let saveCharacter = StudioTool(describe(
        .brandCharacterSave, verb: "character-save", "Add or change a character, to use by ID in forge_image_generate; fields left out keep their value", mutates: true,
        inputs: [
            "id": ToolInput.text("Character ID to change (default: made from the name)"), "name": ToolInput.text("Its name"),
            "look": ToolInput.text("What never changes: shape, material, face and clothes"),
            "job": ToolInput.text("What it does in a scene"), "product": ToolInput.text("Product that it stands for"),
            "pictures": ToolInput.list("Asset Forge picture IDs that show it, best first")
        ]
    )) { context in
        let arguments = context.arguments
        let store = context.store
        let id = PathValidator.slugify(try arguments.text("id") ?? arguments.requiredText("name"))
        guard !id.isEmpty else { throw StudioToolError.invalidArgument(name: "name", reason: "needs letters or digits") }
        var brand = store.brand(for: try context.designSystem().id)
        let index = brand.characters.firstIndex { $0.id == id }
        var character = try index.map { brand.characters[$0] }
            ?? BrandCharacter(id: id, name: arguments.text("name") ?? id, look: arguments.requiredText("look"))
        character.name = arguments.text("name") ?? character.name
        character.look = arguments.text("look") ?? character.look
        character.job = arguments.text("job") ?? character.job
        character.product = arguments.text("product") ?? character.product
        character.pictures = try arguments.textList("pictures")?.map { picture in
            guard let found = store.forgeHistory.first(where: { $0.id == picture.lowercased() && $0.kind == .image }) else {
                throw StudioToolError.notFound(kind: "picture", id: picture)
            }
            return found.id
        } ?? character.pictures
        if let index { brand.characters[index] = character } else { brand.characters.append(character) }
        try store.saveBrand(brand)
        return ["character": try ToolValue(encoding: character)]
    }

    private static let deleteCharacter = StudioTool(describe(
        .brandCharacterDelete, verb: "character-delete", "Delete a character for good; its pictures stay in Asset Forge", mutates: true,
        inputs: ["id": ToolInput.text("Character ID from brand_get")], required: ["id"], confirm: true
    )) { context in
        let id = try context.arguments.requiredText("id")
        var brand = context.store.brand(for: try context.designSystem().id)
        guard let index = brand.characters.firstIndex(where: { $0.id == id }) else { throw StudioToolError.notFound(kind: "character", id: id) }
        brand.characters.remove(at: index)
        try context.store.saveBrand(brand)
        return ["deleted": .string(id)]
    }

    private static let board = StudioTool(describe(
        .brandBoard, verb: "board", "Return a picture of the brand board: marks on light and dark, sizes, space, colour, type and rules",
        inputs: ["mark": ToolInput.text("Show this mark large (default: the chosen marks)")]
    )) { context in
        let system = try context.designSystem()
        let focus = context.arguments.text("mark")
        if let focus, !context.store.brand(for: system.id).marks.contains(where: { $0.id == focus }) { throw StudioToolError.notFound(kind: "mark", id: focus) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-designer-board-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("board.html")
        try Data(context.store.brandBoardHTML(for: system, focus: focus).utf8).write(to: file)
        let stage = WebPageStage()
        defer { stage.close() }
        try await stage.show(file, size: CGSize(width: 1280, height: 900), reload: true)
        let height = Double(try await stage.evaluate("return String(document.documentElement.scrollHeight)")) ?? 900
        try await stage.show(file, size: CGSize(width: 1280, height: min(max(height, 400), 4000)), reload: true)
        let image = try await stage.capture(width: 1280)
        return ["system": .string(system.id), "images": .array([[
            "path": .string(try ToolImages.save(image).path), "width": .int(image.width), "height": .int(image.height)
        ]])]
    }

    private static let export = StudioTool(describe(
        .brandExport, verb: "export", "Write the chosen marks as SVG and PNG, with website icons and a Mac app icon; replaces files of the same name", mutates: true,
        inputs: ["path": ToolInput.text("Absolute folder in Desktop, Documents, Downloads or a linked checkout (default: the app's exports folder)"),
                 "product": ToolInput.text("Export this product's marks (default: the brand's own)")]
    )) { context in
        let files = try context.store.exportBrand(try context.designSystem(), to: context.arguments.text("path"), product: context.arguments.text("product"))
        return ["paths": .strings(files.map(\.path))]
    }
}
