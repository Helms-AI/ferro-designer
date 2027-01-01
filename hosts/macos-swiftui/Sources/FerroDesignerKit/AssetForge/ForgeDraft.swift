import Foundation

/// One part of a draft: what the answer has said about it so far.
public struct ForgeDraftPart: Equatable, Sendable {
    /// The part with what the answer gave. What the answer has not given holds the usual value.
    public var part: ForgeScenePart
    /// The last stage that said something about the part.
    public var reached: ForgePass

    /// The part as the viewer draws it while the answer arrives: with nothing of a stage it has not reached.
    public var shown: ForgeScenePart { part.at(reached) }
}

/// A 3D asset while the model's answer still arrives.
///
/// The answer gives the asset in three lists, in this order: `scaffold` (each part's shape, size and place),
/// `geometry` (its turn and edges) and `materials` (its surface). A draft takes the lists item by item.
public struct ForgeDraft: Equatable, Sendable {
    public private(set) var kind: ForgeAssetKind?
    public private(set) var title: String?
    public private(set) var summary: String?
    public private(set) var cameraPosition: [Double]?
    public private(set) var autoRotate: Bool?
    /// How many times as tall the whole asset is drawn as its parts say. Nil when the answer gives none.
    public private(set) var heightScale: Double?
    /// The parts in the order of the scaffold.
    public private(set) var parts: [ForgeDraftPart] = []
    /// The stage that arrives now. Nil before the first stage begins.
    public private(set) var stage: ForgePass?
    /// True once the answer has ended.
    public private(set) var isComplete = false
    /// How many items of the stage that arrives have come, with the ones that were left out.
    private var itemsOfStage = 0

    public init() {}

    /// The stages an answer gives, each under the key of its name.
    private static let stages: [ForgePass] = [.scaffold, .geometry, .materials]

    private static func stage(named key: String) -> ForgePass? {
        stages.first { $0.rawValue == key }
    }

    /// The scene as far as the answer gave it, each part as it stands at the stage it reached.
    /// Nil while no part is there.
    public var scene: ForgeSceneSpec? {
        scene(of: parts.map(\.shown))
    }

    /// The scene with all that the answer gave about each part. Nil while no part is there.
    public var wholeScene: ForgeSceneSpec? {
        scene(of: parts.map(\.part))
    }

    private func scene(of parts: [ForgeScenePart]) -> ForgeSceneSpec? {
        guard !parts.isEmpty else { return nil }
        var scene = ForgeSceneSpec(parts: parts)
        if let cameraPosition { scene.cameraPosition = cameraPosition }
        if let autoRotate { scene.autoRotate = autoRotate }
        if let heightScale { scene.heightScale = heightScale }
        return scene
    }

    /// One line on how far the answer is: the stage, and how many parts it has reached. Nil before the first stage.
    public var progress: String? {
        guard let stage else { return nil }
        let name = "\(stage.version) \(stage.title)"
        let reached = parts.filter { $0.reached >= stage }.count
        if stage == .scaffold {
            return reached == 0 ? name : "\(name) · \(reached) \(reached == 1 ? "part" : "parts")"
        }
        return "\(name) · \(reached) of \(parts.count) \(parts.count == 1 ? "part" : "parts")"
    }

    /// Takes one thing the answer has completed. Returns true when it changed the draft.
    @discardableResult
    public mutating func take(_ event: JSONMemberEvent) -> Bool {
        let before = self
        switch event {
        case .listBegan(let key):
            if let stage = Self.stage(named: key) {
                self.stage = stage
                itemsOfStage = 0
            }
        case .item(let key, let json):
            if let stage = Self.stage(named: key) {
                take(ForgePartFragment(json: json), at: itemsOfStage, of: stage)
                itemsOfStage += 1
            }
        case .value(let key, let json):
            take(key, json)
        case .ended:
            isComplete = true
        }
        return self != before
    }

    private mutating func take(_ key: String, _ json: String) {
        let data = Data(json.utf8)
        let decoder = JSONDecoder()
        switch key {
        case "kind":
            if let text = try? decoder.decode(String.self, from: data) { kind = ForgeAssetKind(rawValue: text.lowercased()) ?? kind }
        case "title":
            title = (try? decoder.decode(String.self, from: data)) ?? title
        case "summary":
            summary = (try? decoder.decode(String.self, from: data)) ?? summary
        case "cameraPosition":
            cameraPosition = (try? decoder.decode([Double].self, from: data)) ?? cameraPosition
        case "autoRotate":
            autoRotate = (try? decoder.decode(Bool.self, from: data)) ?? autoRotate
        case "heightScale":
            // A stretch is a size: a number above zero. Anything else is left out.
            if let stretch = try? decoder.decode(Double.self, from: data), stretch.isFinite, stretch > 0 { heightScale = stretch }
        default:
            break
        }
    }

    /// Gives the part an item of a stage belongs to what the item says.
    private mutating func take(_ fragment: ForgePartFragment?, at place: Int, of stage: ForgePass) {
        guard let fragment else { return }
        if stage == .scaffold {
            var part = ForgeScenePart()
            fragment.give(to: &part)
            parts.append(ForgeDraftPart(part: part, reached: .scaffold))
            return
        }
        guard let index = indexOfPart(for: fragment, at: place, before: stage) else { return }
        fragment.give(to: &parts[index].part)
        parts[index].reached = stage
    }

    /// The part an item of a later stage belongs to: the first part of its name that the stage has not reached,
    /// or else the part at the item's place in the list.
    private func indexOfPart(for fragment: ForgePartFragment, at place: Int, before stage: ForgePass) -> Int? {
        if let name = fragment.name.map(Self.plain), !name.isEmpty,
           let named = parts.firstIndex(where: { $0.reached < stage && Self.plain($0.part.name) == name }) {
            return named
        }
        return parts.indices.contains(place) && parts[place].reached < stage ? place : nil
    }

    private static func plain(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

/// What one item of a stage says about a part. A stage gives some of the fields; the rest stay nil.
struct ForgePartFragment: Decodable, Equatable, Sendable {
    var name: String?
    var shape: ForgePrimitiveShape?
    var width: Double?
    var height: Double?
    var length: Double?
    var radius: Double?
    var position: [Double]?
    var rotationDeg: [Double]?
    var colorHex: String?
    var metalness: Double?
    var roughness: Double?
    var emissiveHex: String?
    var emissiveIntensity: Double?
    var chamfer: Double?
    var opacity: Double?

    private enum CodingKeys: String, CodingKey {
        case name, shape, width, height, length, radius, position, rotationDeg
        case colorHex, metalness, roughness, emissiveHex, emissiveIntensity, chamfer, opacity
    }

    /// Reads an item. Nil when the item is not a JSON object.
    init?(json: String) {
        guard let fragment = try? JSONDecoder().decode(ForgePartFragment.self, from: Data(json.utf8)) else { return nil }
        self = fragment
    }

    /// A field of the wrong type is left out. A shape the viewer does not know is a box.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try? c.decode(String.self, forKey: .name)
        shape = (try? c.decode(String.self, forKey: .shape)).map { ForgePrimitiveShape(rawValue: $0.lowercased()) ?? .box }
        width = try? c.decode(Double.self, forKey: .width)
        height = try? c.decode(Double.self, forKey: .height)
        length = try? c.decode(Double.self, forKey: .length)
        radius = try? c.decode(Double.self, forKey: .radius)
        position = try? c.decode([Double].self, forKey: .position)
        rotationDeg = try? c.decode([Double].self, forKey: .rotationDeg)
        colorHex = try? c.decode(String.self, forKey: .colorHex)
        metalness = try? c.decode(Double.self, forKey: .metalness)
        roughness = try? c.decode(Double.self, forKey: .roughness)
        emissiveHex = try? c.decode(String.self, forKey: .emissiveHex)
        emissiveIntensity = try? c.decode(Double.self, forKey: .emissiveIntensity)
        chamfer = try? c.decode(Double.self, forKey: .chamfer)
        opacity = try? c.decode(Double.self, forKey: .opacity)
    }

    /// Sets each field the item gives on the part. The other fields of the part stay.
    func give(to part: inout ForgeScenePart) {
        if let name { part.name = name }
        if let shape { part.shape = shape }
        if let width { part.width = width }
        if let height { part.height = height }
        if let length { part.length = length }
        if let radius { part.radius = radius }
        if let position { part.position = position }
        if let rotationDeg { part.rotationDeg = rotationDeg }
        if let colorHex { part.colorHex = colorHex }
        if let metalness { part.metalness = metalness }
        if let roughness { part.roughness = roughness }
        if let emissiveHex { part.emissiveHex = emissiveHex }
        if let emissiveIntensity { part.emissiveIntensity = emissiveIntensity }
        if let chamfer { part.chamfer = chamfer }
        if let opacity { part.opacity = opacity }
    }
}

/// Builds the draft of an asset from the model's answer while the answer arrives.
public struct ForgeAnswerReader: Sendable {
    private var scanner = JSONMemberScanner()
    public private(set) var draft = ForgeDraft()

    public init() {}

    /// Takes the next piece of the answer. Returns true when the piece changed the draft.
    @discardableResult
    public mutating func read(_ text: String) -> Bool {
        var changed = false
        for event in scanner.read(text) {
            if draft.take(event) { changed = true }
        }
        return changed
    }
}
