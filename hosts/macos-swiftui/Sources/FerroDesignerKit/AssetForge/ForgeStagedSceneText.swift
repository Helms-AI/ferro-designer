import Foundation

/// What the scaffold says about one part: its shape, size and place.
private struct ScaffoldItem: Encodable {
    let name: String
    let shape: String
    let width: Double
    let height: Double
    let length: Double
    let radius: Double
    let position: [Double]

    init(_ part: ForgeScenePart) {
        name = part.name
        shape = part.shape.rawValue
        width = StagedNumber.thousandth(part.width)
        height = StagedNumber.thousandth(part.height)
        length = StagedNumber.thousandth(part.length)
        radius = StagedNumber.thousandth(part.radius)
        position = part.position.map(StagedNumber.thousandth)
    }
}

/// What the geometry says about one part: its turn and its edges.
private struct GeometryItem: Encodable {
    let name: String
    let rotationDeg: [Double]
    let chamfer: Double

    init(_ part: ForgeScenePart) {
        name = part.name
        rotationDeg = part.rotationDeg.map(StagedNumber.thousandth)
        chamfer = StagedNumber.thousandth(part.chamfer)
    }
}

/// What the materials say about one part: its surface. A part with no glow colour gives none.
private struct MaterialItem: Encodable {
    let name: String
    let colorHex: String
    let metalness: Double
    let roughness: Double
    let emissiveHex: String?
    let emissiveIntensity: Double
    let opacity: Double

    init(_ part: ForgeScenePart) {
        name = part.name
        colorHex = part.colorHex
        metalness = StagedNumber.thousandth(part.metalness)
        roughness = StagedNumber.thousandth(part.roughness)
        emissiveHex = part.emissiveHex
        emissiveIntensity = StagedNumber.thousandth(part.emissiveIntensity)
        opacity = StagedNumber.thousandth(part.opacity)
    }
}

/// The numbers of a scene as the text gives them.
private enum StagedNumber {
    /// The number to the thousandth: a model reads `0.3`, not `0.30000000000000004`.
    /// A number that is none, such as the result of a division by zero, is given as 0.
    static func thousandth(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        let rounded = (value * 1000).rounded() / 1000
        return rounded == 0 ? 0 : rounded
    }

    /// The value as one line of JSON. The keys of an object stand in the order of the alphabet.
    static func json<Value: Encodable>(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else { return "null" }
        return String(decoding: data, as: UTF8.self)
    }
}

extension ForgeSceneSpec {
    /// The scene as one line of JSON, in the stages a model answers in: `scaffold`, `geometry` and `materials`.
    /// A stage after `pass` is left out. A scene that is stretched in height says so before its stages.
    ///
    /// `ForgeAnswerReader` reads the text of the whole scene back as the same scene, to the thousandth.
    public func stagedJSON(upTo pass: ForgePass = .binding) -> String {
        var members = [
            "\"cameraPosition\":\(StagedNumber.json(cameraPosition.map(StagedNumber.thousandth)))",
            "\"autoRotate\":\(autoRotate)"
        ]
        if heightScale != 1 {
            members.append("\"heightScale\":\(StagedNumber.json(StagedNumber.thousandth(heightScale)))")
        }
        members.append("\"\(ForgePass.scaffold.rawValue)\":\(StagedNumber.json(parts.map(ScaffoldItem.init)))")
        if pass >= .geometry {
            members.append("\"\(ForgePass.geometry.rawValue)\":\(StagedNumber.json(parts.map(GeometryItem.init)))")
        }
        if pass >= .materials {
            members.append("\"\(ForgePass.materials.rawValue)\":\(StagedNumber.json(parts.map(MaterialItem.init)))")
        }
        return "{" + members.joined(separator: ",") + "}"
    }
}
