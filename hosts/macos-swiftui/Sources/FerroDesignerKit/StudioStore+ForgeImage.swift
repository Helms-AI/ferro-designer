import AppKit

/// Pictures in Asset Forge.
extension StudioStore {
    /// The file of a picture asset.
    public func forgeImageURL(_ asset: ForgeAsset) -> URL? {
        guard asset.kind == .image, let id = try? PathValidator.validateSlug(asset.id) else { return nil }
        return persistence.rootURL.appendingPathComponent("forge-assets", isDirectory: true).appendingPathComponent("\(id).png")
    }

    /// Makes a picture, saves it to history and shows it. Several can run at once.
    func generateForgeImage(_ request: ForgeImageRequest, title: String?, sources: [String], useBrand: Bool) async throws -> ForgeAsset {
        var branded = request
        if useBrand, let system = activeDesignSystem { branded.prompt += "\n\n" + Self.brandNotes(system) }
        forgeImagesInProgress += 1
        defer { forgeImagesInProgress -= 1 }
        log("asset_forge", "Making a picture with \(request.model.title)")
        let image = try await imageGenerator.generate(branded)
        let name = title ?? String(request.prompt.split(separator: " ").prefix(6).joined(separator: " ").prefix(60))
        let asset = ForgeAsset(
            id: UUID().uuidString.lowercased(), prompt: request.prompt, title: name,
            summary: "\(image.width) × \(image.height) picture", providerLabel: request.model.title, kind: .image,
            image: ForgeImage(width: image.width, height: image.height, model: request.model, shape: request.shape, references: sources)
        )
        guard let file = forgeImageURL(asset) else { throw ForgeImageError.cannotEncode("png") }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try PictureFile.write(image, to: file, format: .png)
        try persistence.saveForgeAsset(asset)
        recordSnapshot()
        currentForgeAsset = asset
        forgeHistory.removeAll { $0.id == asset.id }
        forgeHistory.insert(asset, at: 0)
        return asset
    }

    /// Exact colours, so that a picture sits in the same palette as the page around it.
    static func brandNotes(_ system: DesignSystemModel) -> String {
        let roles = ["color.accent", "color.canvas", "color.surface", "color.ink", "color.text.primary", "color.border"]
        func colours(_ light: Bool) -> String {
            roles.compactMap { role in
                let value = system.resolvedTokenValue(named: role, lightMode: light, fallback: "")
                return value.hasPrefix("#") ? "\(role.dropFirst(6)) \(value)" : nil
            }.joined(separator: ", ")
        }
        return """
        Match the brand "\(system.name)". Use its colours where they suit the subject, and keep the accent small and deliberate.
        Dark mode: \(colours(false)). Light mode: \(colours(true)).
        No lettering, logos or watermarks unless the description asks for them.
        """
    }

    /// A copy small enough to return to a tool caller as a picture.
    func forgePreview(_ asset: ForgeAsset) -> ToolValue? {
        guard let file = forgeImageURL(asset), let image = try? PictureFile.read(file) else { return nil }
        let small = image.width > 1100 ? PictureFile.scaled(image, width: 1100) ?? image : image
        guard let saved = try? ToolImages.save(small) else { return nil }
        return ["path": .string(saved.path), "width": .int(small.width), "height": .int(small.height)]
    }
}
