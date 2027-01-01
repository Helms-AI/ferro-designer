import AppKit
import UniformTypeIdentifiers

/// The brand of each design system, and its files.
extension StudioStore {
    public func brand(for systemID: String) -> BrandKit { brands[systemID] ?? BrandKit(systemID: systemID) }

    func saveBrand(_ brand: BrandKit) throws {
        var all = persistence.loadBrands()
        all[brand.systemID] = brand
        try persistence.saveBrands(all)
        brands = all
        log("brand", "Saved the brand of \(brand.systemID)")
    }

    /// Saves a mark. Choosing one returns the earlier choice for the same role and background to the candidates.
    public func saveBrandMark(_ mark: BrandMark, systemID: String) throws {
        _ = try saveBrandMark(mark, systemID: systemID, edit: BrandEvidenceEdit())
    }

    func saveBrandMark(_ input: BrandMark, systemID: String, edit: BrandEvidenceEdit) throws -> BrandMark {
        var brand = persistence.loadBrands()[systemID] ?? brand(for: systemID)
        var mark = input
        mark.evidence = try edit.bind(mark, brand: brand, store: self)
        if mark.status == .chosen {
            for index in brand.marks.indices where brand.marks[index].id != mark.id && brand.marks[index].product == mark.product && brand.marks[index].role == mark.role
                && brand.marks[index].ground == mark.ground && brand.marks[index].status == .chosen {
                brand.marks[index].status = .candidate
            }
        }
        if let index = brand.marks.firstIndex(where: { $0.id == mark.id }) { brand.marks[index] = mark } else { brand.marks.append(mark) }
        try saveBrand(brand)
        return mark
    }

    public func brandBoardHTML(for system: DesignSystemModel, focus: String?) -> String {
        BrandBoard.html(brand: brand(for: system.id), system: system, focus: focus) { [forgeHistory] id in
            forgeHistory.first { $0.id == id }.flatMap(self.forgeImageURL).flatMap { try? Data(contentsOf: $0) }
        }
    }

    func picture(of mark: BrandMark, height: Int) -> CGImage? {
        if let id = mark.assetID, let asset = forgeHistory.first(where: { $0.id == id }), let file = forgeImageURL(asset) { return try? PictureFile.read(file) }
        guard let svg = mark.svg, let image = NSImage(data: Data(svg.utf8)), image.size.height > 0 else { return nil }
        let size = CGSize(width: image.size.width * Double(height) / image.size.height, height: Double(height))
        return Self.draw(CGSize(width: size.width.rounded(), height: size.height)) { image.draw(in: CGRect(origin: .zero, size: $0)) }
    }

    nonisolated static func draw(_ size: CGSize, _ body: (CGSize) -> Void) -> CGImage? {
        guard let context = CGContext(data: nil, width: max(1, Int(size.width)), height: max(1, Int(size.height)), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        body(size)
        return context.makeImage()
    }

    /// The chosen marks as files, plus the icons a website and a Mac app need.
    @discardableResult
    public func exportBrand(_ system: DesignSystemModel, to path: String?, product: String? = nil) throws -> [URL] {
        let brand = persistence.loadBrands()[system.id] ?? BrandKit(systemID: system.id)
        let chosen = brand.marks.filter { $0.status == .chosen && $0.product == product }
        guard !chosen.isEmpty else { throw StudioToolError.failed("no mark is chosen yet; save one with status=chosen") }
        for mark in chosen {
            guard let evidence = mark.evidence else { continue }
            guard let art = DirectionArtwork(store: self, mark: mark, ground: mark.ground),
                  evidence.matches(mark, systemID: system.id, digest: art.mark.revision) else {
                throw StudioToolError.failed("The drawing for \(mark.title) no longer matches its recorded source.")
            }
        }
        let folder = try writableFolder(path ?? forgeExportsDirectory.appendingPathComponent("brand-\(PathValidator.slugify(product ?? system.id))", isDirectory: true).path)
        var files: [URL] = []
        func add(_ name: String, _ write: (URL) throws -> Void) throws {
            let file = folder.appendingPathComponent(name)
            try write(file)
            files.append(file)
        }
        for mark in chosen {
            if let svg = mark.svg { try add("\(mark.id).svg") { try Data(svg.utf8).write(to: $0, options: .atomic) } }
            if let image = picture(of: mark, height: 512) { try add("\(mark.id).png") { try PictureFile.write(image, to: $0, format: .png) } }
        }
        if let symbol = brand.mark(.appIcon, on: .dark, product: product) ?? brand.mark(.symbol, on: .dark, product: product) ?? brand.mark(.symbol, on: .light, product: product) {
            if let svg = symbol.svg { try add("favicon.svg") { try Data(svg.utf8).write(to: $0, options: .atomic) } }
            func icon(_ size: Int) throws -> CGImage {
                guard let source = picture(of: symbol, height: size),
                      let image = Self.draw(CGSize(width: size, height: size), { _ in
                          let scale = min(Double(size) / Double(source.width), Double(size) / Double(source.height))
                          let fitted = CGSize(width: Double(source.width) * scale, height: Double(source.height) * scale)
                          NSGraphicsContext.current?.cgContext.draw(source, in: CGRect(
                              x: (Double(size) - fitted.width) / 2, y: (Double(size) - fitted.height) / 2, width: fitted.width, height: fitted.height))
                      }) else { throw ForgeImageError.cannotEncode("icon") }
                return image
            }
            for (name, size) in [("favicon-32.png", 32), ("apple-touch-icon.png", 180), ("icon-192.png", 192), ("icon-512.png", 512)] {
                try add(name) { try PictureFile.write(try icon(size), to: $0, format: .png) }
            }
            try add("AppIcon.icns") { file in
                let sizes = [16, 32, 128, 256, 512, 1024]
                let data = NSMutableData()
                guard let target = CGImageDestinationCreateWithData(data, UTType.icns.identifier as CFString, sizes.count, nil) else { throw ForgeImageError.cannotEncode("icns") }
                for size in sizes { CGImageDestinationAddImage(target, try icon(size), nil) }
                guard CGImageDestinationFinalize(target) else { throw ForgeImageError.cannotEncode("icns") }
                try (data as Data).write(to: file, options: .atomic)
            }
        }
        lastExportStatus = "Exported the brand to \(folder.lastPathComponent)"
        log("brand", lastExportStatus)
        return files
    }

    /// The chosen logo of a product on the brand's dark ground, as a temporary file for an image model. Nil when none is chosen.
    func logoReference(of product: String, in brand: BrandKit) throws -> (markID: String, file: URL)? {
        guard let mark = brand.mark(.symbol, on: .dark, product: product) ?? brand.mark(.symbol, on: .light, product: product),
              let logo = picture(of: mark, height: 768),
              let image = Self.draw(CGSize(width: 1024, height: 1024), { _ in
                  guard let canvas = NSGraphicsContext.current?.cgContext else { return }
                  let dark = mark.ground != .light
                  canvas.setFillColor(CGColor(gray: dark ? 0.06 : 0.96, alpha: 1))
                  canvas.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
                  let scale = min(768 / Double(logo.width), 768 / Double(logo.height))
                  let size = CGSize(width: Double(logo.width) * scale, height: Double(logo.height) * scale)
                  canvas.draw(logo, in: CGRect(x: (1024 - size.width) / 2, y: (1024 - size.height) / 2, width: size.width, height: size.height))
              }) else { return nil }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("logo-\(UUID().uuidString).png")
        try PictureFile.write(image, to: file, format: .png)
        return (mark.id, file)
    }

    /// Creates `path` when it is inside a folder that exports may use.
    private func writableFolder(_ path: String) throws -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { throw ForgeExportError.invalidPath("path must be absolute") }
        let fm = FileManager.default
        try fm.createDirectory(at: forgeExportsDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let folder = URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL
        // Links are resolved in the part that exists, so a link cannot lead outside.
        var existing = folder
        while !fm.fileExists(atPath: existing.path), existing.path != "/" { existing.deleteLastPathComponent() }
        let base = existing.resolvingSymlinksInPath().standardizedFileURL
        guard exportRoots.contains(where: {
            $0.resolvingSymlinksInPath().standardizedFileURL.path == base.path || PathValidator.isContained(child: base, within: $0)
        }) else { throw ForgeExportError.notAllowed(path) }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
