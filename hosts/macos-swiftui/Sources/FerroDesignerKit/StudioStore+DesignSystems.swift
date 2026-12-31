import Foundation

/// Edits addressed to a named design system. A nil ID means the active one.
public extension StudioStore {
    func designSystem(withID id: String?) -> DesignSystemModel? {
        guard let id else { return activeDesignSystem }
        return designSystems.first { $0.id == id }
    }

    internal func designSystemIndex(_ id: String?) -> Int? {
        guard let target = id ?? activeDesignSystem?.id else { return nil }
        return designSystems.firstIndex { $0.id == target }
    }

    internal func project(withID id: String?) -> GitHubProject? {
        guard let id else { return activeProject }
        return projects.first { $0.id == id }
    }

    /// The light or dark mode the person last previewed this system in.
    func previewsLightMode(_ system: DesignSystemModel) -> Bool {
        if system.id == activeDesignSystem?.id { return designSystemPreviewLightMode }
        return designSystemLightModeByID[system.id] ?? system.isDefaultLight
    }

    func updateDesignSystem(_ id: String?, _ mutate: (inout DesignSystemModel) -> Void) {
        guard let idx = designSystemIndex(id) else { return }
        mutate(&designSystems[idx])
        _ = try? persistence.saveDesignSystem(designSystems[idx])
        scheduleMultiRepoRippleRecompute()
    }

    /// Removes the token and its light and dark overrides.
    func deleteToken(named name: String, in systemID: String? = nil) {
        updateDesignSystem(systemID) { ds in
            ds.tokens.removeAll { $0.name == name }
            ds.lightTokenOverrides[name] = nil
            ds.darkTokenOverrides[name] = nil
            ds.lightShadowOverrides[name] = nil
        }
        log("design_system", "Deleted token \(name)")
    }

    func upsertTypeStyle(_ entry: TypeScaleEntry, in systemID: String? = nil) {
        updateDesignSystem(systemID) { ds in
            if let idx = ds.typeScale.firstIndex(where: { $0.role == entry.role }) {
                ds.typeScale[idx] = entry
            } else {
                ds.typeScale.append(entry)
            }
        }
        log("design_system", "Saved type style \(entry.role)")
    }

    func deleteTypeStyle(role: String, in systemID: String? = nil) {
        updateDesignSystem(systemID) { ds in ds.typeScale.removeAll { $0.role == role } }
        log("design_system", "Deleted type style \(role)")
    }

    func deleteComponent(named name: String, in systemID: String? = nil) {
        updateDesignSystem(systemID) { ds in ds.components.removeAll { $0.name == name } }
        refreshComponentParity()
        log("design_system", "Deleted component \(name)")
    }

    /// Copies an image into the bundle, then registers it.
    func addAsset(from url: URL, category: String, to systemID: String) throws -> DesignAssetEntry {
        let name = url.lastPathComponent
        let relativePath = "assets/\(name)"
        let mimeTypes = ["svg": "image/svg+xml", "png": "image/png", "webp": "image/webp", "gif": "image/gif"]
        let slug = PathValidator.slugify(name)
        let entry = DesignAssetEntry(
            id: slug.isEmpty ? UUID().uuidString : slug,
            name: name,
            relativePath: relativePath,
            mimeType: mimeTypes[url.pathExtension.lowercased()] ?? "image/jpeg",
            category: category
        )
        let size = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard size <= 15 * 1024 * 1024 else {
            throw ValidationError.invalidBundle("\(name) is larger than 15 MB")
        }
        try persistence.copyDirectoryResources(from: [(sourceURL: url, relativeDestPath: relativePath)], intoBundle: systemID)
        let copied = persistence.bundleDirectoryURL(for: systemID).appendingPathComponent(relativePath)
        guard FileManager.default.contentsEqual(atPath: url.path, andPath: copied.path) else {
            throw ValidationError.invalidBundle("could not copy \(name) into the bundle")
        }
        updateDesignSystem(systemID) { model in
            model.assets.removeAll { $0.relativePath == relativePath }
            model.assets.append(entry)
        }
        log("design_system", "Added asset '\(name)' to \(systemID)")
        return entry
    }
}
