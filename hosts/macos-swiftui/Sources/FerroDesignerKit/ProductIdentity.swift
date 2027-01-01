import AppKit

/// The same chosen artwork and resolved token values feed every export.
struct ProductIdentity {
    struct Theme: Codable, Sendable {
        let mark: String
        let digest: String
        let canvas: String
        let ink: String
        var evidence: BrandArtworkEvidence?

        init(mark: String, data: Data, system: DesignSystemModel, light: Bool) {
            self.mark = mark
            digest = HandoffFile.hash(data)
            func color(_ name: String, _ fallback: String) -> String {
                let hex = system.resolvedTokenValue(named: name, lightMode: light, fallback: fallback)
                return hex.wholeMatch(of: /#[a-fA-F0-9]{6}/) != nil ? hex : fallback
            }
            canvas = color("color.canvas", light ? "#f8fafc" : "#0b0d12")
            ink = color("color.text.primary", light ? "#131720" : "#f1f5f9")
        }
    }

    struct Revision: Codable, Sendable {
        let system: String
        let lock: String
        let product: String?
        let name: String
        let light: Theme
        let dark: Theme

        func digest() throws -> String {
            try HandoffFile.hash(Data(ToolValue(encoding: self).jsonString.utf8))
        }
    }

    struct Drawing {
        let theme: Theme
        let source: Data
        let vector: Bool
        let image: NSImage

        @MainActor
        init(store: StudioStore, system: DesignSystemModel, brand: BrandKit, ground: BrandGround, product: String?) throws {
            guard let chosen = brand.mark(.symbol, on: ground, product: product) else {
                throw StudioToolError.failed("Choose a symbol for both light and dark backgrounds before staging the product.")
            }
            if let svg = chosen.svg {
                let cleaned = SVGSanitizer.sanitize(svg)
                guard cleaned.utf8.count <= 1024 * 1024,
                      cleaned.range(of: #"<svg\b"#, options: .regularExpression) != nil,
                      cleaned.range(of: #"(?i)(<!doctype|<!entity|<image\b|@import|(?:href|src)\s*=\s*["'](?!#)|url\(\s*["']?(?![#'"]))"#, options: .regularExpression) == nil
                else { throw StudioToolError.failed("Use a self-contained SVG drawing without external assets.") }
                vector = true
                source = Data(cleaned.utf8)
            } else if let id = chosen.assetID,
                      let asset = store.forgeHistory.first(where: { $0.id == id }),
                      let url = store.forgeImageURL(asset) {
                let safe = try PathValidator.ensureContained(child: url, within: store.persistence.rootURL)
                vector = false
                source = try HandoffCheckout.bytes(at: safe, limit: 16 * 1024 * 1024)
                guard source.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) else {
                    throw StudioToolError.failed("The saved brand picture must be a PNG.")
                }
            } else {
                throw StudioToolError.failed("The chosen symbol has no local drawing.")
            }
            guard let decoded = NSImage(data: source), decoded.size.height > 0, decoded.size.width > 0 else {
                throw StudioToolError.failed("The chosen symbol cannot be rendered.")
            }
            image = decoded
            var selected = Theme(mark: chosen.id, data: source, system: system, light: ground == .light)
            guard chosen.evidence?.matches(chosen, systemID: system.id, digest: selected.digest) != false else {
                throw StudioToolError.failed("The selected symbol no longer matches its recorded artwork.")
            }
            selected.evidence = chosen.evidence
            theme = selected
        }
    }

    let revision: Revision
    let light: Drawing
    let dark: Drawing

    @MainActor
    init(store: StudioStore, system: DesignSystemModel, product: String?) throws {
        guard let brand = store.persistence.loadBrands()[system.id], brand.systemID == system.id else {
            throw StudioToolError.failed("Save the project's brand before staging a product.")
        }
        light = try Drawing(store: store, system: system, brand: brand, ground: .light, product: product)
        dark = try Drawing(store: store, system: system, brand: brand, ground: .dark, product: product)
        let name = product ?? (brand.name.isEmpty ? system.name : brand.name)
        guard !name.isEmpty, name.count <= 64, name.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw StudioToolError.failed("Use a short product name without line breaks.")
        }
        revision = Revision(system: system.id, lock: system.computeLockSha256(), product: product,
                            name: name, light: light.theme, dark: dark.theme)
    }
}
/// A direction is usable only while the original mark and selected hero remain current.
struct ProductBoard: Codable, Equatable, Sendable {
    let id: String
    let revision: Int
    let thread: String
    let direction: String
    let headline: String
    let rightsRecorded: Bool

    @MainActor
    init(store: StudioStore, project: String, brand: ProductIdentity.Revision, id: String, revision: Int) throws {
        let board = try store.directionBoard(id: id, projectID: project)
        guard board.revision == revision, board.systemRevision == brand.lock, board.request.product == brand.product,
              try store.isCurrentDirectionBoard(board), let choice = board.selection(for: .hero),
              board.marks.contains(where: { $0.matches(brand.light, ground: .light) }),
              board.marks.contains(where: { $0.matches(brand.dark, ground: .dark) }) else {
            throw StudioToolError.failed("Choose a hero on the current board with the same product symbols and revision.")
        }
        self.id = id
        self.revision = revision
        thread = board.threadID
        direction = choice
        headline = board.headline
        rightsRecorded = brand.light.evidence?.recorded == true && brand.dark.evidence?.recorded == true
    }
}

private extension DirectionMark {
    func matches(_ theme: ProductIdentity.Theme, ground: BrandGround) -> Bool {
        self.ground == ground && id == theme.mark && role == .symbol &&
            revision == theme.digest && evidence == theme.evidence
    }
}
