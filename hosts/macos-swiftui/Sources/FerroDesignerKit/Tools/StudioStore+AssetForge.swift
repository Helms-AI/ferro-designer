import CoreGraphics
import Foundation

/// What promoting an asset wrote and listed.
struct PromotedForgeAsset {
    let entry: DesignAssetEntry
    let files: [URL]
    let replacedExisting: Bool
}

public enum ForgeExportFormat: String, CaseIterable, Sendable {
    case svg
    case json
    case png
    case jpg
    case avif
    case usdz
    case glb

    var picture: PictureFormat? { PictureFormat(rawValue: rawValue) }

    /// True for a file of meshes, which only a 3D scene has.
    public var isMesh: Bool { self == .usdz || self == .glb }

    /// The name of the format in a menu.
    public var title: String {
        switch self {
        case .jpg: return "JPEG"
        case .svg, .json, .png, .avif, .usdz, .glb: return rawValue.uppercased()
        }
    }

    /// What the format is for, in a few words, beside its name in a menu.
    public var use: String {
        switch self {
        case .usdz: return "For Quick Look, AR and Apple apps"
        case .glb: return "For the web, Blender and game engines"
        case .json: return "The asset as Ferro Designer reads it"
        case .svg: return "A drawing for the web and for print"
        case .png: return "A picture that can be see-through"
        case .jpg: return "A small picture with no see-through"
        case .avif: return "A smaller picture for current browsers"
        }
    }

    /// The formats an asset can be exported as. The first is the one most people want.
    public static func formats(for asset: ForgeAsset) -> [ForgeExportFormat] {
        switch asset.kind {
        case .scene3d: return [.usdz, .glb, .json]
        case .visual2d: return asset.svgOrHtml == nil ? [.json] : [.svg, .json]
        case .image: return [.png, .jpg, .avif]
        }
    }

    /// The name a file of `asset` first gets in this format: its title in small letters, and the format.
    public func fileName(for asset: ForgeAsset) -> String {
        let name = PathValidator.slugify(asset.title)
        return "\(name.isEmpty ? "forge-asset" : name).\(rawValue)"
    }
}

public enum ForgeExportError: Error, LocalizedError, Equatable, Sendable {
    case fileExists(String)
    case notAllowed(String)
    case invalidPath(String)
    case noSVG(String)
    case notAPicture(String)
    case noTransparency(String)
    case cutOutOrLight
    /// A mesh file was asked of an asset that is no 3D scene. `use` are the formats the asset has.
    case notAScene(String, use: [ForgeExportFormat])

    public var errorDescription: String? {
        switch self {
        case .fileExists(let path): return "file already exists: \(path); pass overwrite=true to replace it"
        case .notAllowed(let path):
            return "cannot write to \(path); use the exports folder, Desktop, Documents, Downloads or a linked repository's checkout"
        case .invalidPath(let reason): return reason
        case .noSVG(let title): return "'\(title)' has no SVG; export a picture as png and a 3D scene as json"
        case .notAPicture(let title): return "'\(title)' is not a picture; export it as svg or json"
        case .noTransparency(let format): return "a cut-out or a light mask needs transparency, which \(format) doesn't have; use png or avif"
        case .cutOutOrLight: return "give cut_out or unlit, not both"
        case .notAScene(let title, let use):
            return "'\(title)' is not a 3D scene, and only a 3D scene has a mesh; export it as \(Self.choice(of: use.map(\.rawValue)))"
        }
    }

    /// "a", "a or b", "a, b or c": the same in every language setting, because tools read it.
    private static func choice(of names: [String]) -> String {
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " or " + last
    }
}

/// A save of one asset's control values that waits for the values to rest.
struct WaitingForgeTuningSave {
    let assetID: String
    let wait: Task<Void, Never>
}

/// Numbers the drafts of one generation in the order the generator reports them.
final class ForgeDraftCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func next() -> Int {
        lock.withLock {
            count += 1
            return count
        }
    }
}

/// Names what stands on the Asset Forge stage. The viewport places its camera anew when the name changes.
public enum ForgeStageKey: Hashable, Sendable {
    case nothing
    /// An asset, by its ID.
    case asset(String)
    /// The draft of a generation, and the asset that takes the draft's place when the answer ends.
    case generation(Int)
}

/// The asset that took the place of its draft on the stage.
struct ForgeDraftedAsset: Equatable, Sendable {
    let assetID: String
    let generation: Int
}

/// The draft of a 3D asset while its answer arrives.
extension StudioStore {
    /// What stands on the stage now. An asset that took the place of its draft keeps the draft's key,
    /// so that the viewport leaves its camera where the person has it.
    public var forgeStageKey: ForgeStageKey {
        if isShowingForgeDraft { return .generation(forgeGeneration) }
        guard let asset = currentForgeAsset else { return .nothing }
        if let drafted = forgeDraftedAsset, drafted.assetID == asset.id { return .generation(drafted.generation) }
        return .asset(asset.id)
    }

    /// True while the viewport shows the draft of the asset that is being generated: from its first part on.
    public var isShowingForgeDraft: Bool { forgeDraft?.scene != nil }

    /// The pass the filmstrip marks: the stage of the draft on show, or else the pass chosen for the asset.
    public var forgePassOnShow: ForgePass {
        isShowingForgeDraft ? forgeDraft?.stage ?? forgeViewport.pass : forgeViewport.pass
    }

    /// The pass a follow-up on an asset starts from: the pass on show for the asset on show,
    /// and the whole of any other asset.
    func forgeFollowUpPass(for asset: ForgeAsset?) -> ForgePass {
        guard let asset, asset.id == currentForgeAsset?.id, asset.scene3d != nil else { return .binding }
        return forgeViewport.pass
    }

    /// One line on what a follow-up keeps of the 3D asset on show, at a pass before the last. Nil at the last pass.
    public var forgeFollowUpLine: String? {
        guard !isShowingForgeDraft, currentForgeAsset?.scene3d != nil else { return nil }
        return forgeViewport.pass.followUpLine
    }

    /// One line on how far the generation is: the model, then the stage once the answer names one.
    /// Nil when nothing is generated.
    public var forgeProgressLine: String? {
        guard isForging else { return nil }
        let model = activeForgeModelLabel
        if let progress = forgeDraft?.progress {
            return model.isEmpty ? progress : "\(model) · \(progress)"
        }
        return model.isEmpty ? "Generating…" : "Generating with \(model)…"
    }

    /// Takes a draft from the generator. A draft of a generation that is over is left out, and so is a draft
    /// that arrives after a later one.
    ///
    /// - Parameters:
    ///   - number: The place of the draft among the drafts of its generation, from 1.
    ///   - generation: The generation the draft belongs to.
    func takeForgeDraft(_ draft: ForgeDraft, number: Int, ofGeneration generation: Int) {
        guard isForging, generation == forgeGeneration, number > lastForgeDraftNumber else { return }
        lastForgeDraftNumber = number
        let comesOnShow = !isShowingForgeDraft
        forgeDraft = draft
        // The first part puts the draft on show. It is seen as the asset will ask to be seen:
        // from its own camera, and turning when it asks to. The view mode stays.
        if comesOnShow, let scene = draft.scene {
            forgeViewport.camera = nil
            forgeViewport.turntable = scene.autoRotate
        }
    }
}

/// The four controls of a 3D asset.
extension StudioStore {
    /// The control values of the asset on show. Neutral when it has none.
    public var forgeTuning: ForgeSceneTuning { currentForgeAsset?.tuning ?? .neutral }

    /// Sets one control of the 3D asset on show. The viewport follows at once.
    ///
    /// The value is written once it rests, not at each step: the app reloads its files when one
    /// changes, and a reload in the middle of a change would fight it. Inside a drag that is the
    /// end of the drag. A change without a drag (the arrow keys, VoiceOver) is written after `forgeTuningRest`.
    public func tuneForgeScene(_ control: ForgeTuningControl, to value: Double) {
        guard shownForgeScene != nil, let asset = currentForgeAsset else { return }
        var tuning = forgeTuning
        tuning[control] = value
        _ = setForgeTuning(tuning, ofAsset: asset.id)
        if !isSlidingForgeTuning { saveForgeTuningOnceItRests(ofAsset: asset.id) }
    }

    /// Marks the start of a slider drag. `saveForgeTuning()` ends it.
    public func beginForgeTuningSlide() {
        isSlidingForgeTuning = true
        settleWaitingForgeTuningSave(before: currentForgeAsset?.id)
    }

    /// Ends a drag and writes the control values of the asset on show to its file.
    public func saveForgeTuning() {
        isSlidingForgeTuning = false
        settleWaitingForgeTuningSave(before: currentForgeAsset?.id)
        guard shownForgeScene != nil, let asset = currentForgeAsset else { return }
        saveForgeTuning(of: asset)
    }

    /// Returns the asset on show to its generated scene and saves that.
    public func resetForgeTuning() {
        settleWaitingForgeTuningSave(before: currentForgeAsset?.id)
        guard shownForgeScene != nil, let asset = currentForgeAsset else { return }
        if let reset = setForgeTuning(.neutral, ofAsset: asset.id) { saveForgeTuning(of: reset) }
    }

    /// Starts the wait for the values of this asset to rest. Each new change starts it again.
    private func saveForgeTuningOnceItRests(ofAsset id: String) {
        settleWaitingForgeTuningSave(before: id)
        let rest = forgeTuningRest
        let wait = Task { [weak self] in
            try? await Task.sleep(for: rest)
            guard !Task.isCancelled, let self else { return }
            self.waitingForgeTuningSave = nil
            self.saveForgeTuning(ofAsset: id)
        }
        waitingForgeTuningSave = WaitingForgeTuningSave(assetID: id, wait: wait)
    }

    /// Ends the waiting save before the asset with `nextID` is changed or written.
    /// A save that waits for another asset is written now, so that it is not lost.
    /// A save that waits for the same asset is dropped: the caller writes that asset, or will.
    private func settleWaitingForgeTuningSave(before nextID: String?) {
        guard let waiting = waitingForgeTuningSave else { return }
        waiting.wait.cancel()
        waitingForgeTuningSave = nil
        if waiting.assetID != nextID { saveForgeTuning(ofAsset: waiting.assetID) }
    }

    /// Writes the asset with this ID as it stands now, on the stage or in the history.
    private func saveForgeTuning(ofAsset id: String) {
        let onStage = currentForgeAsset.flatMap { $0.id == id ? $0 : nil }
        guard let asset = onStage ?? forgeHistory.first(where: { $0.id == id }) else { return }
        saveForgeTuning(of: asset)
    }

    /// Gives the asset with this ID new control values, on the stage and in the history. Writes nothing.
    /// An asset with every control neutral carries no tuning at all.
    @discardableResult
    func setForgeTuning(_ tuning: ForgeSceneTuning, ofAsset id: String) -> ForgeAsset? {
        let held: ForgeSceneTuning? = tuning.isNeutral ? nil : tuning
        var changed: ForgeAsset?
        if let index = forgeHistory.firstIndex(where: { $0.id == id }) {
            forgeHistory[index].tuning = held
            changed = forgeHistory[index]
        }
        if currentForgeAsset?.id == id {
            currentForgeAsset?.tuning = held
            changed = currentForgeAsset
        }
        return changed
    }

    /// Writes a changed asset to its file. Its place in the history stays.
    func saveForgeTuning(of asset: ForgeAsset) {
        do { try persistence.updateForgeAsset(asset) } catch {
            log("asset_forge_error", "Could not save the controls of '\(asset.title)': \(error.localizedDescription)")
        }
    }
}

/// Saving, promoting and exporting Asset Forge results.
extension StudioStore {
    /// Default folder for exports that name no path.
    var forgeExportsDirectory: URL { persistence.rootURL.appendingPathComponent("exports", isDirectory: true) }

    /// Folders that exports may write to.
    var exportRoots: [URL] {
        let personal: [FileManager.SearchPathDirectory] = [.desktopDirectory, .documentDirectory, .downloadsDirectory]
        let checkouts = projects.flatMap(\.repos).compactMap(\.localPath).filter { !$0.isEmpty }
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
        return [forgeExportsDirectory] + personal.flatMap { FileManager.default.urls(for: $0, in: .userDomainMask) } + checkouts
    }

    /// Exports to `path`, or to the exports folder when nil. Only known folders are writable.
    func exportForgeAsset(_ asset: ForgeAsset, format: ForgeExportFormat, path: String?, overwrite: Bool, width: Int? = nil, crop: String? = nil, cutOut: Bool = false,
                          unlit: ForgeAsset? = nil) throws -> URL {
        if format == .svg, asset.kind != .visual2d || asset.svgOrHtml == nil { throw ForgeExportError.noSVG(asset.title) }
        if format.isMesh, asset.kind != .scene3d || asset.scene3d == nil {
            throw ForgeExportError.notAScene(asset.title, use: ForgeExportFormat.formats(for: asset))
        }
        if format.picture != nil, asset.kind != .image { throw ForgeExportError.notAPicture(asset.title) }
        if cutOut, unlit != nil { throw ForgeExportError.cutOutOrLight }
        if cutOut || unlit != nil, format != .png, format != .avif { throw ForgeExportError.noTransparency(format.rawValue) }
        if crop != nil, format.picture == nil { throw ForgeExportError.notAPicture(asset.title) }
        let fm = FileManager.default
        let requested: URL
        if let path {
            let expanded = (path as NSString).expandingTildeInPath
            guard expanded.hasPrefix("/") else { throw ForgeExportError.invalidPath("path must be absolute") }
            requested = URL(fileURLWithPath: expanded).standardizedFileURL
            guard requested.pathExtension.lowercased() == format.rawValue else {
                throw ForgeExportError.invalidPath("path must end in .\(format.rawValue)")
            }
        } else {
            let slug = PathValidator.slugify(asset.title)
            requested = forgeExportsDirectory.appendingPathComponent("\(slug.isEmpty ? "forge-asset" : slug).\(format.rawValue)")
        }
        try fm.createDirectory(at: forgeExportsDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])

        // Resolve links in the folder, which must exist, so neither ".." nor a link can escape.
        var isDirectory: ObjCBool = false
        let requestedFolder = requested.deletingLastPathComponent()
        guard fm.fileExists(atPath: requestedFolder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ForgeExportError.invalidPath("folder does not exist: \(requestedFolder.path)")
        }
        let folder = requestedFolder.resolvingSymlinksInPath().standardizedFileURL
        guard exportRoots.contains(where: {
            $0.resolvingSymlinksInPath().standardizedFileURL.path == folder.path || PathValidator.isContained(child: folder, within: $0)
        }) else { throw ForgeExportError.notAllowed(requested.path) }

        let destination = folder.appendingPathComponent(requested.lastPathComponent)
        guard overwrite || !fm.fileExists(atPath: destination.path) else { throw ForgeExportError.fileExists(destination.path) }
        try writeForgeAsset(asset, to: destination, width: width, crop: crop, cutOut: cutOut, unlit: unlit)
        lastExportStatus = "Exported '\(asset.title)' to \(destination.lastPathComponent)"
        log("asset_forge", lastExportStatus)
        return destination
    }

    /// Next-step suggestions for any asset; the ones for the current asset also refresh the Forge screen.
    func forgeRefinements(for asset: ForgeAsset) async -> [WizardAssetRefinement] {
        if asset.id == currentForgeAsset?.id {
            await refreshAssetForgeRefinements()
            return assetForgeRefinements
        }
        return await AdaptiveWizardEngine.assetForgeNextStepSuggestions(
            currentAsset: asset, designSystem: activeDesignSystem, assistantEngine: assistantEngine,
            routes: routes, providerGroups: providerGroups, selectedModelID: selectedModelID
        )
    }

    public func exportCurrentForgeAsset(to url: URL) throws {
        guard let asset = currentForgeAsset else { return }
        try writeForgeAsset(asset, to: url)
    }

    /// Writes sanitized SVG for a 2D asset at an `.svg` path, and a mesh file for a 3D scene at a `.usdz` or
    /// `.glb` path; otherwise the full asset as JSON.
    /// A mesh file and the JSON hold a 3D scene as the viewport shows it, with the controls worked in.
    func writeForgeAsset(_ asset: ForgeAsset, to url: URL, width: Int? = nil, crop: String? = nil, cutOut: Bool = false, unlit: ForgeAsset? = nil) throws {
        if let mesh = ForgeExportFormat(rawValue: url.pathExtension.lowercased()), mesh.isMesh {
            // A name that ends in a mesh format never gets another kind of file.
            guard asset.kind == .scene3d, let scene = asset.asShown.scene3d else {
                throw ForgeExportError.notAScene(asset.title, use: ForgeExportFormat.formats(for: asset))
            }
            if mesh == .glb {
                try ForgeMeshFile.glb(of: scene, named: asset.title).write(to: url, options: .atomic)
            } else {
                try ForgeMeshFile.writeUSDZ(of: scene, named: asset.title, to: url)
            }
        } else if let format = PictureFormat(fileExtension: url.pathExtension), let file = forgeImageURL(asset) {
            func part(_ file: URL) throws -> CGImage {
                let whole = try PictureFile.read(file)
                return try crop.map { try PictureFile.cropped(whole, to: $0) } ?? whole
            }
            var picture = try part(file)
            if let unlit {
                guard let dark = forgeImageURL(unlit) else { throw ForgeExportError.notAPicture(unlit.title) }
                picture = try PictureDifference.light(of: picture, without: try part(dark))
            }
            try PictureFile.write(cutOut ? try PictureFile.cutOut(picture) : picture, to: url, format: format, width: width)
        } else if asset.kind == .visual2d, url.pathExtension.lowercased() == "svg", let svg = asset.svgOrHtml {
            try Data(SVGSanitizer.sanitize(svg).utf8).write(to: url, options: .atomic)
        } else {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(asset.asShown)
            try data.write(to: url, options: .atomic)
        }
        log("asset_forge", "Exported '\(asset.title)' to \(url.lastPathComponent)")
    }

    public func promoteCurrentForgeAssetToDesignSystem(variant: String? = nil) -> Result<DesignAssetEntry, Error> {
        guard let asset = currentForgeAsset else {
            return .failure(ValidationError.invalidBundle("No generated asset available to promote."))
        }
        guard let ds = activeDesignSystem else {
            return .failure(ValidationError.invalidBundle("No active design system selected."))
        }
        return promoteForgeAsset(asset, toDesignSystem: ds, variant: variant).map(\.entry)
    }

    /// Copies the asset into the system's bundle and lists it in the system's assets.
    /// A 3D asset goes in as the viewport shows it, with the controls worked into its scene.
    func promoteForgeAsset(
        _ generated: ForgeAsset,
        toDesignSystem ds: DesignSystemModel,
        variant: String?
    ) -> Result<PromotedForgeAsset, Error> {
        let asset = generated.asShown

        let baseSlug = PathValidator.slugify(asset.title).isEmpty ? PathValidator.slugify(asset.id) : PathValidator.slugify(asset.title)
        let safeBase = baseSlug.isEmpty ? "forge-asset" : baseSlug
        let variantSlug = variant.map { PathValidator.slugify($0) }.flatMap { $0.isEmpty ? nil : $0 }
        let fullSlug = variantSlug.map { "\(safeBase)-\($0)" } ?? safeBase

        let bundleRoot = persistence.bundleDirectoryURL(for: ds.id)
        let assetsDir = bundleRoot.appendingPathComponent("assets", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let entry: DesignAssetEntry
            var written: [URL] = []
            if asset.kind == .visual2d, let rawSVG = asset.svgOrHtml {
                let sanitized = SVGSanitizer.sanitize(rawSVG)
                let rel = "assets/\(fullSlug).svg"
                let destURL = try PathValidator.ensureContained(child: bundleRoot.appendingPathComponent(rel), within: bundleRoot)
                try Data(sanitized.utf8).write(to: destURL, options: .atomic)
                written = [destURL]
                entry = DesignAssetEntry(
                    id: fullSlug,
                    name: variantSlug.map { "\(asset.title) (\($0.capitalized))" } ?? asset.title,
                    relativePath: rel,
                    mimeType: "image/svg+xml",
                    category: "visual2d"
                )
            } else if let picture = forgeImageURL(asset) {
                let rel = "assets/\(fullSlug).png"
                let destURL = try PathValidator.ensureContained(child: bundleRoot.appendingPathComponent(rel), within: bundleRoot)
                try Data(contentsOf: picture).write(to: destURL, options: .atomic)
                written = [destURL]
                entry = DesignAssetEntry(
                    id: fullSlug, name: variantSlug.map { "\(asset.title) (\($0.capitalized))" } ?? asset.title,
                    relativePath: rel, mimeType: "image/png", category: "image"
                )
            } else {
                let jsonRel = "assets/\(fullSlug).json"
                let jsonURL = try PathValidator.ensureContained(child: bundleRoot.appendingPathComponent(jsonRel), within: bundleRoot)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(asset).write(to: jsonURL, options: .atomic)

                let previewRel = "assets/\(fullSlug)-preview.svg"
                let previewURL = try PathValidator.ensureContained(child: bundleRoot.appendingPathComponent(previewRel), within: bundleRoot)
                let previewSVG = SVGSanitizer.sanitize(Self.renderScene3DPreviewSVG(asset: asset, palette: activePalette))
                try Data(previewSVG.utf8).write(to: previewURL, options: .atomic)
                written = [previewURL, jsonURL]

                entry = DesignAssetEntry(
                    id: fullSlug,
                    name: variantSlug.map { "\(asset.title) (\($0.capitalized))" } ?? asset.title,
                    relativePath: previewRel,
                    mimeType: "image/svg+xml",
                    category: "scene3d"
                )
            }

            var updated = ds
            updated.assets.removeAll { $0.id == entry.id || $0.relativePath == entry.relativePath }
            let replaced = updated.assets.count < ds.assets.count
            updated.assets.append(entry)
            _ = try persistence.saveDesignSystem(updated)
            if let index = designSystems.firstIndex(where: { $0.id == ds.id }) { designSystems[index] = updated }
            if ds.id == activeDesignSystemID { scheduleMultiRepoRippleRecompute() }
            lastExportStatus = "Promoted '\(asset.title)' to \(ds.name) (\(entry.relativePath))"
            log("asset_forge", lastExportStatus)
            return .success(PromotedForgeAsset(entry: entry, files: written, replacedExisting: replaced))
        } catch {
            lastExportStatus = "Promote failed: \(error.localizedDescription)"
            log("asset_forge_error", lastExportStatus)
            return .failure(error)
        }
    }

    public func detectRepoAssetDirectory(for repoURL: URL) -> URL {
        let fm = FileManager.default
        let resolvedRoot = repoURL.resolvingSymlinksInPath().standardizedFileURL
        for rel in ["public/assets", "src/assets", "Resources/Assets"] {
            let candidate = resolvedRoot.appendingPathComponent(rel, isDirectory: true)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: candidate.path, isDirectory: &isDir),
               isDir.boolValue,
               PathValidator.isContained(child: candidate, within: resolvedRoot) {
                return candidate
            }
        }
        return resolvedRoot.appendingPathComponent("assets", isDirectory: true)
    }

    public func exportCurrentForgeAssetToLinkedRepo(fullName: String) -> Result<URL, Error> {
        guard let asset = currentForgeAsset else {
            return .failure(ValidationError.invalidBundle("No generated asset available to export."))
        }
        guard let repo = activeProject?.repos.first(where: { $0.fullName.lowercased() == fullName.lowercased() }) else {
            return .failure(ValidationError.invalidRepoName("Linked repository not found: \(fullName)"))
        }
        return exportForgeAsset(asset, toLinkedRepo: repo, overwrite: true)
    }

    func exportForgeAsset(_ asset: ForgeAsset, toLinkedRepo repo: LinkedRepo, overwrite: Bool) -> Result<URL, Error> {
        guard let localPath = repo.localPath, !localPath.isEmpty else {
            return .failure(ValidationError.invalidBundle("Repository '\(repo.fullName)' is not cloned locally."))
        }
        let repoRoot = URL(fileURLWithPath: localPath, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL
        guard FileManager.default.fileExists(atPath: repoRoot.path) else {
            return .failure(ValidationError.invalidBundle("Local checkout missing at \(localPath)."))
        }

        let slugBase = PathValidator.slugify(asset.title)
        let safeSlug = slugBase.isEmpty ? "forge-asset" : slugBase
        let targetDir = detectRepoAssetDirectory(for: repoRoot)
        do {
            let containedDir = try PathValidator.ensureContained(child: targetDir, within: repoRoot)
            try FileManager.default.createDirectory(at: containedDir, withIntermediateDirectories: true)
            let fileExtension = asset.kind == .visual2d && asset.svgOrHtml != nil ? "svg" : asset.kind == .image ? "png" : "json"
            let destURL = try PathValidator.ensureContained(
                child: containedDir.appendingPathComponent("\(safeSlug).\(fileExtension)"), within: repoRoot
            )
            guard overwrite || !FileManager.default.fileExists(atPath: destURL.path) else {
                throw ForgeExportError.fileExists(destURL.path)
            }
            try writeForgeAsset(asset, to: destURL)
            lastExportStatus = "Exported '\(asset.title)' → \(repo.fullName)/\(destURL.lastPathComponent)"
            log("asset_forge", lastExportStatus)
            return .success(destURL)
        } catch {
            lastExportStatus = "Export failed: \(error.localizedDescription)"
            log("asset_forge_error", lastExportStatus)
            return .failure(error)
        }
    }

    private static func renderScene3DPreviewSVG(asset: ForgeAsset, palette: ThemePalette) -> String {
        let parts = asset.scene3d?.parts ?? []
        let bg = palette.bgSurface.hexString
        var shapes: [String] = []
        let count = max(parts.count, 1)
        for (idx, part) in parts.prefix(12).enumerated() {
            let cx = 64.0 + Double(idx) * (128.0 / Double(count))
            let posY = part.position.count > 1 ? part.position[1] : 0.0
            let cy = max(44.0, min(146.0, 100.0 - posY * 18.0))
            let r = max(14.0, min(42.0, part.radius * 36.0))
            let fill = part.colorHex.hasPrefix("#") ? part.colorHex : palette.accent.hexString
            if part.shape == .sphere || part.shape == .torus || part.shape == .cylinder || part.shape == .capsule {
                shapes.append("<circle cx=\"\(Int(cx))\" cy=\"\(Int(cy))\" r=\"\(Int(r))\" fill=\"\(fill)\" opacity=\"0.92\"/>")
            } else {
                let size = Int(r * 1.6)
                shapes.append("<rect x=\"\(Int(cx) - size / 2)\" y=\"\(Int(cy) - size / 2)\" width=\"\(size)\" height=\"\(size)\" rx=\"\(part.chamfer <= 0.01 ? 0 : 6)\" fill=\"\(fill)\" opacity=\"0.92\"/>")
            }
        }
        return """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 192">
          <rect width="256" height="192" fill="\(bg)"/>
          \(shapes.joined(separator: "\n  "))
        </svg>
        """
    }
}
