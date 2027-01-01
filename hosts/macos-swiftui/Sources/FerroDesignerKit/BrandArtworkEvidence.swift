import Foundation

/// Evidence belongs to one design system, product, role, background and exact drawing.
struct BrandArtworkEvidence: Codable, Sendable, Equatable {
    let system: String
    let mark: String
    let role: BrandMarkRole
    let ground: BrandGround
    let product: String?
    let asset: String?
    let revision: String
    let parentMark: String?
    let parentRevision: String?
    let provenance: String?
    let usageRights: String?
    let material: String?
    let lockGeometry: Bool
    let lockPalette: Bool

    enum CodingKeys: String, CodingKey {
        case system, mark, role, ground, product, asset, revision, provenance, material
        case parentMark = "parent_mark", parentRevision = "parent_revision", usageRights = "usage_rights"
        case lockGeometry = "lock_geometry", lockPalette = "lock_palette"
    }

    var recorded: Bool { provenance?.isEmpty == false && usageRights?.isEmpty == false }

    func matches(_ source: BrandMark, systemID: String, digest: String) -> Bool {
        system == systemID && source.id == mark && source.role == role && source.ground == ground &&
            source.product == product && source.assetID == asset && digest == revision
    }
}

/// Plain SVG paint attributes can change independently of geometry. Complex paint and bitmap
/// sources stay byte-locked because their shapes and colours cannot be separated reliably.
private struct MarkFingerprint {
    let geometry: String
    let palette: [String]

    init(_ art: DirectionArtwork) {
        let digest = art.mark.revision
        guard art.mime == "image/svg+xml",
              let source = String(data: art.data, encoding: .utf8),
              !source.contains("<!"), !source.contains("<?"),
              let xml = try? XMLDocument(data: art.data, options: [.nodeLoadExternalEntitiesNever]),
              let elements = try? xml.nodes(forXPath: "//*") as? [XMLElement],
              !elements.isEmpty, elements.count <= 4096 else {
            geometry = digest
            palette = [digest]
            return
        }
        let shapes = ["svg", "g", "path", "rect", "circle", "ellipse", "polygon", "polyline", "line"]
        var paints = Set<String>()
        for element in elements {
            guard shapes.contains(element.name ?? "") else {
                geometry = digest
                palette = [digest]
                return
            }
            for attribute in element.attributes ?? [] {
                let name = attribute.name ?? ""
                let value = attribute.stringValue ?? ""
                if ["style", "class", "filter", "mask"].contains(name) || value.contains("url(") {
                    geometry = digest
                    palette = [digest]
                    return
                }
                if ["fill", "stroke", "color"].contains(name), value.wholeMatch(of: /#[a-fA-F0-9]{6}/) != nil {
                    paints.insert(value.lowercased())
                    attribute.stringValue = "#000000"
                } else if ["fill", "stroke", "color"].contains(name), value != "none" {
                    geometry = digest
                    palette = [digest]
                    return
                }
            }
        }
        geometry = HandoffFile.hash(xml.xmlData)
        palette = paints.sorted()
    }
}

struct BrandEvidenceEdit {
    var provenance: String?
    var rights: String?
    var material: String?
    var parent: String?
    var revision: String?
    var geometry: Bool?
    var palette: Bool?

    init(_ args: StudioToolArguments = StudioToolArguments()) throws {
        func note(_ key: String) throws -> String? {
            guard args[key] != nil else { return nil }
            guard case .string = args[key], let value = args.text(key), value.count <= 512,
                  SecretRedactor.redact(value) == value, value.rangeOfCharacter(from: .controlCharacters) == nil else {
                throw StudioToolError.invalidArgument(name: key, reason: "use a short description without credentials")
            }
            return value
        }
        provenance = try note("provenance")
        rights = try note("usage_rights")
        material = try note("material")
        parent = try note("parent_mark")
        revision = try note("parent_revision")
        geometry = try args.bool("lock_geometry")
        palette = try args.bool("lock_palette")
        guard (provenance == nil) == (rights == nil), (parent == nil) == (revision == nil) else {
            throw StudioToolError.failed("Pair provenance with usage_rights and parent_mark with parent_revision.")
        }
    }

    @MainActor
    func bind(_ mark: BrandMark, brand: BrandKit, store: StudioStore) throws -> BrandArtworkEvidence? {
        let original = brand.marks.first { $0.id == mark.id }
        let source = parent.flatMap { id in brand.marks.first { $0.id == id } } ?? original
        let prior = source?.evidence
        guard prior != nil || provenance != nil || material != nil || parent != nil || geometry != nil || palette != nil else {
            return nil
        }
        guard let drawing = DirectionArtwork(store: store, mark: mark, ground: mark.ground) else {
            throw StudioToolError.failed("Provide a readable local SVG or PNG for this mark.")
        }
        let digest = drawing.mark.revision
        let unchanged = prior?.matches(mark, systemID: brand.systemID, digest: digest) == true
        if let source {
            guard let previous = DirectionArtwork(store: store, mark: source, ground: source.ground),
                  prior?.matches(source, systemID: brand.systemID, digest: previous.mark.revision) != false,
                  parent == nil || (original == nil && source.id == parent && source.product == mark.product &&
                                    source.role == mark.role && previous.mark.revision == revision) else {
                throw StudioToolError.failed("Choose a current parent drawing for the same product and role.")
            }
            if !unchanged, let prior {
                let old = MarkFingerprint(previous), new = MarkFingerprint(drawing)
                guard !prior.lockGeometry || (old.geometry == new.geometry && geometry != false) else {
                    throw StudioToolError.failed("This mark's geometry is locked.")
                }
                guard !prior.lockPalette || (old.palette == new.palette && palette != false) else {
                    throw StudioToolError.failed("This mark's palette is locked.")
                }
            }
        } else if parent != nil {
            throw StudioToolError.failed("The parent mark is missing.")
        }
        return BrandArtworkEvidence(
            system: brand.systemID, mark: mark.id, role: mark.role, ground: mark.ground, product: mark.product,
            asset: mark.assetID, revision: digest, parentMark: unchanged ? prior?.parentMark : source?.id,
            parentRevision: unchanged ? prior?.parentRevision : revision ?? prior?.revision,
            provenance: provenance ?? (unchanged ? prior?.provenance : nil),
            usageRights: rights ?? (unchanged ? prior?.usageRights : nil),
            material: material ?? prior?.material, lockGeometry: geometry ?? prior?.lockGeometry ?? false,
            lockPalette: palette ?? prior?.lockPalette ?? false)
    }
}
