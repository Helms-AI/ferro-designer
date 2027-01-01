import Foundation

public enum BrandMarkRole: String, CaseIterable, Codable, Sendable {
    case symbol, wordmark, lockup, appIcon = "app-icon", pattern

    public var title: String {
        switch self {
        case .symbol: return "Symbol"
        case .wordmark: return "Wordmark"
        case .lockup: return "Lockup"
        case .appIcon: return "App icon"
        case .pattern: return "Pattern"
        }
    }
}

/// The background a mark is drawn for.
public enum BrandGround: String, CaseIterable, Codable, Sendable { case any, light, dark }

public enum BrandMarkStatus: String, CaseIterable, Codable, Sendable { case candidate, chosen, retired }

/// One drawing of the brand: SVG, or a picture from Asset Forge.
public struct BrandMark: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var role: BrandMarkRole
    public var ground: BrandGround
    public var status: BrandMarkStatus
    public var rationale: String
    public var svg: String?
    /// Asset Forge picture, when the mark isn't SVG.
    public var assetID: String?
    /// A product of the family; nil for the brand itself.
    public var product: String?
    var evidence: BrandArtworkEvidence?
}

/// A figure that stands for a product in pictures. Its look and its pictures go along with every scene, so that it stays the same.
public struct BrandCharacter: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// What never changes: shape, material, face and clothes.
    public var look: String
    /// What it does in a scene.
    public var job = ""
    public var product: String?
    /// Asset Forge pictures that show it.
    public var pictures: [String] = []
}

/// What ties a design system's products together: the idea, the voice, the marks and how to use them.
/// Colours and type stay in the design system.
public struct BrandKit: Codable, Equatable, Sendable {
    public var systemID: String
    public var name = ""
    public var line = ""
    public var idea = ""
    public var voice: [String] = []
    public var rules: [String] = []
    /// Empty space to keep around a mark, as a share of its height.
    public var clearSpace = 0.25
    /// Smallest height of the symbol in pixels.
    public var minimumSize = 16
    public var marks: [BrandMark] = []
    /// What all characters share: proportions, material, light, and what never appears.
    public var characterStyle = ""
    public var characters: [BrandCharacter] = []

    /// The mark to use on `ground`: the chosen one drawn for it, else the chosen one for any background.
    public func mark(_ role: BrandMarkRole, on ground: BrandGround, product: String? = nil) -> BrandMark? {
        let chosen = marks.filter { $0.product == product && $0.role == role && $0.status == .chosen }
        return chosen.first { $0.ground == ground } ?? chosen.first { $0.ground == .any }
    }

    public var products: [String] { Set(marks.compactMap(\.product)).sorted() }
}

extension BrandKit {
    /// Brands saved before characters existed have no fields for them.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        systemID = try values.decode(String.self, forKey: .systemID)
        name = try values.decode(String.self, forKey: .name)
        line = try values.decode(String.self, forKey: .line)
        idea = try values.decode(String.self, forKey: .idea)
        voice = try values.decode([String].self, forKey: .voice)
        rules = try values.decode([String].self, forKey: .rules)
        clearSpace = try values.decode(Double.self, forKey: .clearSpace)
        minimumSize = try values.decode(Int.self, forKey: .minimumSize)
        marks = try values.decode([BrandMark].self, forKey: .marks)
        characterStyle = try values.decodeIfPresent(String.self, forKey: .characterStyle) ?? ""
        characters = try values.decodeIfPresent([BrandCharacter].self, forKey: .characters) ?? []
    }
}

private struct BrandEnvelope: Codable {
    var schemaVersion = 1
    var brands: [String: BrandKit]
}

private struct LessonEnvelope: Codable {
    var schemaVersion = 1
    var lessons: [DesignLesson]
}

private struct TrialEnvelope: Codable {
    var schemaVersion = 1
    var trials: [DesignTrial]
}

extension PersistenceStoring {
    private var brandsURL: URL { rootURL.appendingPathComponent("brands.json") }
    private var lessonsURL: URL { rootURL.appendingPathComponent("design-lessons.json") }

    func loadBrands() -> [String: BrandKit] {
        (try? JSONDecoder().decode(BrandEnvelope.self, from: Data(contentsOf: brandsURL)))?.brands ?? [:]
    }

    func saveBrands(_ brands: [String: BrandKit]) throws { try write(BrandEnvelope(brands: brands), to: brandsURL) }

    func loadDesignLessons() -> [DesignLesson] {
        (try? JSONDecoder().decode(LessonEnvelope.self, from: Data(contentsOf: lessonsURL)))?.lessons ?? []
    }

    func saveDesignLessons(_ lessons: [DesignLesson]) throws { try write(LessonEnvelope(lessons: lessons), to: lessonsURL) }

    private var trialsURL: URL { rootURL.appendingPathComponent("design-trials.json") }

    func loadDesignTrials() -> [DesignTrial] {
        (try? JSONDecoder().decode(TrialEnvelope.self, from: Data(contentsOf: trialsURL)))?.trials ?? []
    }

    func saveDesignTrials(_ trials: [DesignTrial]) throws { try write(TrialEnvelope(trials: trials), to: trialsURL) }

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(value).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
