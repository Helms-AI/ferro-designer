import Foundation
import simd

/// The JSON part of a glTF 2.0 file, with only what a scene of plain meshes needs.
/// The names of the fields are the ones the format gives.
struct GLTFDocument: Encodable {
    struct AssetInfo: Encodable {
        let version = "2.0"
        let generator = "Ferro Designer"
    }

    struct Scene: Encodable {
        let nodes: [Int]
    }

    struct Node: Encodable {
        var name: String
        var children: [Int]?
        var mesh: Int?
        var translation: [Double]?
        /// A turn as x, y, z, w.
        var rotation: [Double]?
        var scale: [Double]?
    }

    struct Mesh: Encodable {
        let name: String
        let primitives: [Primitive]
    }

    /// The triangles of one surface. A primitive that names no mode is made of triangles.
    struct Primitive: Encodable {
        let attributes: Attributes
        let indices: Int
        let material: Int
    }

    struct Attributes: Encodable {
        let position: Int
        let normal: Int

        enum CodingKeys: String, CodingKey {
            case position = "POSITION"
            case normal = "NORMAL"
        }
    }

    struct Material: Encodable {
        let name: String
        let pbrMetallicRoughness: Surface
        var emissiveFactor: [Double]?
        /// Nil is opaque.
        var alphaMode: String?
        var extensions: MaterialExtensions?
    }

    struct Surface: Encodable {
        /// Red, green, blue and opacity. The colour is linear, not sRGB.
        let baseColorFactor: [Double]
        let metallicFactor: Double
        let roughnessFactor: Double
    }

    struct MaterialExtensions: Encodable {
        let emissiveStrength: EmissiveStrength

        enum CodingKeys: String, CodingKey {
            case emissiveStrength = "KHR_materials_emissive_strength"
        }
    }

    struct EmissiveStrength: Encodable {
        let emissiveStrength: Double
    }

    struct Accessor: Encodable {
        let bufferView: Int
        let componentType: Int
        let count: Int
        let type: String
        var min: [Double]?
        var max: [Double]?
    }

    struct BufferView: Encodable {
        let buffer = 0
        let byteOffset: Int
        let byteLength: Int
        let target: Int
    }

    struct Buffer: Encodable {
        let byteLength: Int
    }

    let asset = AssetInfo()
    let scene = 0
    var scenes: [Scene] = []
    var nodes: [Node] = []
    var meshes: [Mesh] = []
    var materials: [Material] = []
    var accessors: [Accessor] = []
    var bufferViews: [BufferView] = []
    var buffers: [Buffer] = []
    /// Nil when the file uses no extension: the format forbids an empty list.
    var extensionsUsed: [String]?
}

/// Writes meshes as one `.glb` file: the glTF 2.0 container with its JSON and its one buffer inside.
enum ForgeGLBEncoder {
    private static let magic: UInt32 = 0x4654_6C67
    private static let jsonChunk: UInt32 = 0x4E4F_534A
    private static let binaryChunk: UInt32 = 0x004E_4942
    private static let containerVersion: UInt32 = 2

    private static let floats = 5126
    private static let unsignedInts = 5125
    private static let pointData = 34962
    private static let cornerData = 34963
    private static let emissiveStrength = "KHR_materials_emissive_strength"

    static func data(of mesh: ForgeMesh) throws -> Data {
        var document = GLTFDocument()
        var binary = Data()

        var asset = GLTFDocument.Node(name: mesh.name, children: Array(1...mesh.parts.count))
        if mesh.heightScale != 1 { asset.scale = [1, tidy(mesh.heightScale), 1] }
        document.scenes = [GLTFDocument.Scene(nodes: [0])]
        document.nodes = [asset]

        for (index, part) in mesh.parts.enumerated() {
            let points = view(of: bytes(of: part.points), as: pointData, in: &document, &binary)
            let normals = view(of: bytes(of: part.normals), as: pointData, in: &document, &binary)
            let corners = view(of: bytes(of: part.corners), as: cornerData, in: &document, &binary)

            let first = document.accessors.count
            let borders = borders(of: part.points)
            document.accessors.append(GLTFDocument.Accessor(
                bufferView: points, componentType: floats, count: part.points.count, type: "VEC3", min: borders.low, max: borders.high
            ))
            document.accessors.append(GLTFDocument.Accessor(bufferView: normals, componentType: floats, count: part.normals.count, type: "VEC3"))
            document.accessors.append(GLTFDocument.Accessor(bufferView: corners, componentType: unsignedInts, count: part.corners.count, type: "SCALAR"))

            let attributes = GLTFDocument.Attributes(position: first, normal: first + 1)
            let triangles = GLTFDocument.Primitive(attributes: attributes, indices: first + 2, material: index)
            document.meshes.append(GLTFDocument.Mesh(name: part.name, primitives: [triangles]))
            document.materials.append(material(of: part))

            var node = GLTFDocument.Node(name: part.name, mesh: index)
            node.translation = [tidy(part.position.x), tidy(part.position.y), tidy(part.position.z)]
            if let turn = part.turn {
                node.rotation = [tidy(Double(turn.imag.x)), tidy(Double(turn.imag.y)), tidy(Double(turn.imag.z)), tidy(Double(turn.real))]
            }
            document.nodes.append(node)
        }

        document.buffers = [GLTFDocument.Buffer(byteLength: binary.count)]
        if document.materials.contains(where: { $0.extensions != nil }) { document.extensionsUsed = [emissiveStrength] }

        let encoder = JSONEncoder()
        // Sorted, so that the same scene always gives the same file.
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var json = try encoder.encode(document)
        pad(&json, with: 0x20)

        var file = Data()
        let length = 12 + 8 + json.count + 8 + binary.count
        for word in [magic, containerVersion, UInt32(length), UInt32(json.count), jsonChunk] { append(word, to: &file) }
        file.append(json)
        for word in [UInt32(binary.count), binaryChunk] { append(word, to: &file) }
        file.append(binary)
        return file
    }

    // MARK: The surface

    private static func material(of part: ForgeMeshPart) -> GLTFDocument.Material {
        let surface = part.surface
        let colour = linear(surface.colour) + [tidy(surface.opacity)]
        var material = GLTFDocument.Material(
            name: part.name,
            pbrMetallicRoughness: GLTFDocument.Surface(
                baseColorFactor: colour, metallicFactor: tidy(surface.metalness), roughnessFactor: tidy(surface.roughness)
            )
        )
        if surface.opacity < 1 { material.alphaMode = "BLEND" }
        if let glow = surface.glow {
            // The format holds a glow up to full strength in its colour, and a stronger one in an extension.
            let dimmed = min(surface.glowStrength, 1)
            material.emissiveFactor = linear(glow).map { tidy($0 * dimmed) }
            if surface.glowStrength > 1 {
                let strength = GLTFDocument.EmissiveStrength(emissiveStrength: tidy(surface.glowStrength))
                material.extensions = GLTFDocument.MaterialExtensions(emissiveStrength: strength)
            }
        }
        return material
    }

    /// A colour as the format holds it: each channel linear, from 0 to 1.
    private static func linear(_ colour: PaletteRGB) -> [Double] {
        let light = colour.linear
        return [tidy(light.x), tidy(light.y), tidy(light.z)]
    }

    /// A number with no more than six places, so that the file reads well.
    private static func tidy(_ value: Double) -> Double {
        (value * 1_000_000).rounded() / 1_000_000
    }

    // MARK: The buffer

    /// The lowest and the highest point along each axis. A reader checks them against the points, so they are exact.
    private static func borders(of points: [SIMD3<Float>]) -> (low: [Double], high: [Double]) {
        var low = points.first ?? .zero
        var high = low
        for point in points {
            low = simd_min(low, point)
            high = simd_max(high, point)
        }
        return ([Double(low.x), Double(low.y), Double(low.z)], [Double(high.x), Double(high.y), Double(high.z)])
    }

    private static func bytes(of vectors: [SIMD3<Float>]) -> Data {
        var data = Data(capacity: vectors.count * 12)
        for vector in vectors {
            for value in [vector.x, vector.y, vector.z] { append(value.bitPattern, to: &data) }
        }
        return data
    }

    private static func bytes(of numbers: [UInt32]) -> Data {
        var data = Data(capacity: numbers.count * 4)
        for number in numbers { append(number, to: &data) }
        return data
    }

    /// Adds `bytes` to the buffer on a 4-byte border, and a view of them to the document. Returns the number of the view.
    private static func view(of bytes: Data, as target: Int, in document: inout GLTFDocument, _ binary: inout Data) -> Int {
        pad(&binary, with: 0)
        document.bufferViews.append(GLTFDocument.BufferView(byteOffset: binary.count, byteLength: bytes.count, target: target))
        binary.append(bytes)
        pad(&binary, with: 0)
        return document.bufferViews.count - 1
    }

    /// Writes a 4-byte number with its lowest byte first, as the format asks.
    private static func append(_ word: UInt32, to data: inout Data) {
        withUnsafeBytes(of: word.littleEndian) { data.append(contentsOf: $0) }
    }

    private static func pad(_ data: inout Data, with byte: UInt8) {
        let over = data.count % 4
        if over != 0 { data.append(contentsOf: [UInt8](repeating: byte, count: 4 - over)) }
    }
}
