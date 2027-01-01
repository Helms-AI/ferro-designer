import CryptoKit
import Foundation

struct DirectionArtwork {
    let mark: DirectionMark
    let title: String
    let mime: String
    let data: Data

    @MainActor
    init?(store: StudioStore, mark: BrandMark, ground: BrandGround) {
        if let svg = mark.svg {
            let safe = SVGSanitizer.sanitize(svg)
            guard safe.contains("<svg"), safe.contains("viewBox"), safe.utf8.count <= 512_000 else { return nil }
            data = Data(safe.utf8)
            mime = "image/svg+xml"
        } else {
            guard let asset = store.forgeHistory.first(where: { $0.id == mark.assetID }),
                  let file = store.forgeImageURL(asset),
                  let metadata = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  metadata.isRegularFile == true, metadata.isSymbolicLink != true,
                  let size = metadata.fileSize, size <= 5_000_000, let pixels = try? Data(contentsOf: file),
                  pixels.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) else { return nil }
            data = pixels
            mime = "image/png"
        }
        title = mark.title
        self.mark = DirectionMark(
            id: mark.id, role: mark.role, ground: ground,
            revision: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(), evidence: mark.evidence)
    }

    var html: String {
        "<img alt=\"\(BrandBoard.escape(title))\" src=\"data:\(mime);base64,\(data.base64EncodedString())\">"
    }
}

struct DirectionSources {
    let system: DesignSystemModel
    let brand: BrandKit
    let artwork: [DirectionArtwork]
    var warnings: [String]

    @MainActor
    init(store: StudioStore, request: DirectionRequest) throws {
        guard let project = store.projects.first(where: { $0.id == request.project }),
              let system = store.designSystems.first(where: { $0.id == project.designSystemId }) else {
            throw StudioToolError.failed("Choose a project with an assigned design system.")
        }
        self.system = system
        let brand = store.persistence.loadBrands()[system.id] ?? BrandKit(systemID: system.id)
        self.brand = brand
        var issues: [String] = []
        var sources: [DirectionArtwork] = []
        for ground in [BrandGround.dark, .light] {
            let candidates = [BrandMarkRole.lockup, .symbol, .wordmark]
            guard let mark = candidates.lazy.compactMap({ brand.mark($0, on: ground, product: request.product) }).first else {
                issues.append("Choose a logo for \(ground.rawValue) backgrounds.")
                continue
            }
            guard let image = DirectionArtwork(store: store, mark: mark, ground: ground) else {
                issues.append("Artwork is missing or unreadable for \(mark.title).")
                continue
            }
            guard mark.evidence?.matches(mark, systemID: system.id, digest: image.mark.revision) != false else {
                issues.append("The artwork no longer matches its recorded source for \(ground.rawValue) backgrounds.")
                continue
            }
            if mark.evidence?.recorded != true {
                issues.append("Record the source and usage rights for the \(ground.rawValue) background mark before sharing.")
            }
            sources.append(image)
        }
        for token in system.tokens where token.value.hasPrefix("{") {
            let unresolved = [false, true].contains { system.resolvedTokenValue(named: token.name, lightMode: $0, fallback: "").isEmpty }
            if unresolved { issues.append("Check the token alias for \(token.name).") }
        }
        artwork = sources
        warnings = issues
    }

    func checked(_ board: DesignerDirectionBoard) throws -> DesignerDirectionBoard {
        guard board.systemID == system.id else {
            throw StudioToolError.failed("This board belongs to another design system.")
        }
        var current = board
        current.warnings = warnings
        if board.systemRevision != system.computeLockSha256() {
            current.warnings.append("The design system has changed since this comparison.")
        }
        if board.marks != artwork.map(\.mark) {
            current.warnings.append("The chosen artwork or its usage evidence has changed. Start a new comparison.")
        }
        return current
    }
}
