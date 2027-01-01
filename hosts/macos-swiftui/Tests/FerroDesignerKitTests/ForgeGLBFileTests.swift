import SceneKit
import XCTest
@testable import FerroDesignerKit

/// A `.glb` file taken apart: its JSON part and its binary part.
struct GLBContents {
    enum Problem: Error { case tooShort, notGLB, noJSON, noBinary, notAnObject }

    let declaredLength: Int
    let version: Int
    let json: [String: Any]
    let jsonLength: Int
    let binary: Data

    init(_ data: Data) throws {
        guard data.count >= 28 else { throw Problem.tooShort }
        func word(_ offset: Int) -> Int {
            Int(data.subdata(in: offset..<offset + 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).littleEndian })
        }
        guard word(0) == 0x4654_6C67 else { throw Problem.notGLB }
        version = word(4)
        declaredLength = word(8)
        jsonLength = word(12)
        guard word(16) == 0x4E4F_534A else { throw Problem.noJSON }
        let jsonEnd = 20 + jsonLength
        guard let object = try JSONSerialization.jsonObject(with: data.subdata(in: 20..<jsonEnd)) as? [String: Any] else {
            throw Problem.notAnObject
        }
        json = object
        guard data.count >= jsonEnd + 8, word(jsonEnd + 4) == 0x004E_4942 else { throw Problem.noBinary }
        binary = data.subdata(in: jsonEnd + 8..<jsonEnd + 8 + word(jsonEnd))
    }

    func list(_ key: String) -> [[String: Any]] { json[key] as? [[String: Any]] ?? [] }

    /// The numbers an accessor points at: floats for a vector, whole numbers for indices.
    func numbers(ofAccessor index: Int) throws -> [Double] {
        let accessor = list("accessors")[index]
        let view = list("bufferViews")[try XCTUnwrap(accessor["bufferView"] as? Int)]
        let start = (view["byteOffset"] as? Int ?? 0) + (accessor["byteOffset"] as? Int ?? 0)
        let each = ["SCALAR": 1, "VEC3": 3][try XCTUnwrap(accessor["type"] as? String)] ?? 0
        let count = try XCTUnwrap(accessor["count"] as? Int) * each
        let isFloat = accessor["componentType"] as? Int == 5126
        return (0..<count).map { i in
            binary.subdata(in: start + i * 4..<start + i * 4 + 4).withUnsafeBytes {
                isFloat ? Double($0.loadUnaligned(as: Float32.self)) : Double($0.loadUnaligned(as: UInt32.self).littleEndian)
            }
        }
    }
}

/// A 3D scene as a `.glb` file: what the file holds, and that a reader can take it apart.
@MainActor
final class ForgeGLBFileTests: XCTestCase {
    private let lamp = ForgeSceneSpec(parts: [
        ForgeScenePart(
            name: "base", shape: .box, width: 2, height: 0.4, length: 1, position: [0, -1, 0.5],
            colorHex: "#ff8000", metalness: 0.9, roughness: 0.3
        ),
        ForgeScenePart(
            name: "shade", shape: .cone, height: 0.6, radius: 0.5, position: [0.4, 2.3, 0], rotationDeg: [0, 0, 90],
            colorHex: "#336699", metalness: 0.1, roughness: 0.6, emissiveHex: "#ffffff", emissiveIntensity: 0.5, opacity: 0.8
        )
    ])

    private func glb(_ scene: ForgeSceneSpec, named name: String = "Desk Lamp") throws -> GLBContents {
        try GLBContents(try ForgeMeshFile.glb(of: scene, named: name))
    }

    /// The value of a colour channel as glTF holds it: linear, not sRGB.
    private func linear(_ channel: Int) -> Double {
        let c = Double(channel) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private func assertEqual(_ a: [Double]?, _ b: [Double], accuracy: Double = 1e-4, _ message: String = "", line: UInt = #line) {
        guard let a, a.count == b.count else { return XCTFail("\(String(describing: a)) is not \(b) \(message)", line: line) }
        for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: accuracy, "\(a) is not \(b) \(message)", line: line) }
    }

    // MARK: The container

    func testTheFileIsAGLBContainerOfVersion2() throws {
        let data = try ForgeMeshFile.glb(of: lamp, named: "Desk Lamp")
        let file = try GLBContents(data)

        XCTAssertEqual(file.version, 2)
        XCTAssertEqual(file.declaredLength, data.count, "the header gives the length of the whole file")
        XCTAssertEqual(file.jsonLength % 4, 0, "each part of the file ends on a 4-byte border")
        XCTAssertEqual(file.binary.count % 4, 0)
        let headers = 12 + 8 + 8
        XCTAssertEqual(data.count, headers + file.jsonLength + file.binary.count, "nothing follows the binary part")
        XCTAssertEqual((file.json["asset"] as? [String: Any])?["version"] as? String, "2.0")
    }

    func testTheBinaryPartIsTheOneBufferOfTheFile() throws {
        let file = try glb(lamp)

        XCTAssertEqual(file.list("buffers").count, 1)
        XCTAssertEqual(file.list("buffers").first?["byteLength"] as? Int, file.binary.count)
        XCTAssertNil(file.list("buffers").first?["uri"], "the buffer is inside the file")
        for view in file.list("bufferViews") {
            let start = try XCTUnwrap(view["byteOffset"] as? Int)
            let length = try XCTUnwrap(view["byteLength"] as? Int)
            XCTAssertEqual(start % 4, 0)
            XCTAssertLessThanOrEqual(start + length, file.binary.count, "a view stays inside the buffer")
        }
    }

    // MARK: The nodes

    func testTheSceneHasOneNodeForTheAssetAndOneForEachPart() throws {
        let file = try glb(lamp)
        let nodes = file.list("nodes")

        XCTAssertEqual(file.json["scene"] as? Int, 0)
        XCTAssertEqual(file.list("scenes").first?["nodes"] as? [Int], [0], "the scene starts at the asset")
        XCTAssertEqual(nodes.map { $0["name"] as? String }, ["Desk Lamp", "base", "shade"])
        XCTAssertEqual(nodes[0]["children"] as? [Int], [1, 2])
        XCTAssertNil(nodes[0]["mesh"], "the asset itself has no mesh")
        XCTAssertEqual(nodes[1]["mesh"] as? Int, 0)
        XCTAssertEqual(nodes[2]["mesh"] as? Int, 1)
    }

    func testAPartStandsWhereTheSceneSaysAndIsTurnedAsItSays() throws {
        let nodes = try glb(lamp).list("nodes")

        assertEqual(nodes[1]["translation"] as? [Double], [0, -1, 0.5])
        XCTAssertNil(nodes[1]["rotation"], "a part that is not turned has no rotation")
        assertEqual(nodes[2]["translation"] as? [Double], [0.4, 2.3, 0])
        let half = (0.5).squareRoot()
        assertEqual(nodes[2]["rotation"] as? [Double], [0, 0, half, half], "a quarter turn about z, as x y z w")
    }

    func testAPartIsTurnedAsTheViewerTurnsIt() throws {
        let turned = ForgeScenePart(name: "bar", shape: .box, rotationDeg: [30, 45, 60])
        let node = SCNNode()
        node.eulerAngles = SCNVector3(30 * Double.pi / 180, 45 * Double.pi / 180, 60 * Double.pi / 180)
        let q = node.simdOrientation

        let nodes = try glb(ForgeSceneSpec(parts: [turned])).list("nodes")

        assertEqual(nodes[1]["rotation"] as? [Double], [Double(q.imag.x), Double(q.imag.y), Double(q.imag.z), Double(q.real)])
    }

    func testAnAssetThatIsStretchedInHeightHasTheStretchOnItsOwnNode() throws {
        var tall = lamp
        tall.heightScale = 1.5

        XCTAssertNil(try glb(lamp).list("nodes")[0]["scale"], "an asset at its own height has no scale")
        assertEqual(try glb(tall).list("nodes")[0]["scale"] as? [Double], [1, 1.5, 1])
        XCTAssertNil(try glb(tall).list("nodes")[1]["scale"], "the parts keep their own measures")
    }

    // MARK: The meshes

    func testTheMeshOfABoxHasTheMeasuresOfThePart() throws {
        let file = try glb(lamp)
        let primitive = try XCTUnwrap((file.list("meshes")[0]["primitives"] as? [[String: Any]])?.first)
        let position = file.list("accessors")[try XCTUnwrap((primitive["attributes"] as? [String: Int])?["POSITION"])]

        XCTAssertEqual(file.list("meshes")[0]["name"] as? String, "base")
        XCTAssertEqual(position["type"] as? String, "VEC3")
        XCTAssertEqual(position["componentType"] as? Int, 5126, "floats")
        assertEqual(position["min"] as? [Double], [-1, -0.2, -0.5])
        assertEqual(position["max"] as? [Double], [1, 0.2, 0.5])
    }

    func testTheMeshOfEachShapeHasTheMeasuresOfItsPart() throws {
        // None of the measures is the one SceneKit starts a shape with. SceneKit hands over a shape at its
        // first measures until its changes are applied, and a file must not hold that mesh.
        let borders: [(shape: ForgePrimitiveShape, low: [Double], high: [Double])] = [
            (.box, [-1, -0.8, -0.4], [1, 0.8, 0.4]),
            (.sphere, [-0.6, -0.6, -0.6], [0.6, 0.6, 0.6]),
            (.cylinder, [-0.6, -0.8, -0.6], [0.6, 0.8, 0.6]),
            (.cone, [-0.6, -0.8, -0.6], [0.6, 0.8, 0.6]),
            // The ring is 0.6 to its middle, and 0.08 thick.
            (.torus, [-0.68, -0.08, -0.68], [0.68, 0.08, 0.68]),
            // A pyramid stands on its middle.
            (.pyramid, [-1, 0, -0.4], [1, 1.6, 0.4]),
            (.capsule, [-0.6, -0.8, -0.6], [0.6, 0.8, 0.6]),
            // A plane stands upright: its length is its height.
            (.plane, [-1, -0.4, 0], [1, 0.4, 0])
        ]
        XCTAssertEqual(borders.map(\.shape), ForgePrimitiveShape.allCases, "the test names every shape")
        for expected in borders {
            let part = ForgeScenePart(name: "p", shape: expected.shape, width: 2, height: 1.6, length: 0.8, radius: 0.6, chamfer: 0)

            let position = try glb(ForgeSceneSpec(parts: [part])).list("accessors")[0]

            assertEqual(position["min"] as? [Double], expected.low, "\(expected.shape.rawValue), lowest")
            assertEqual(position["max"] as? [Double], expected.high, "\(expected.shape.rawValue), highest")
        }
    }

    func testTheBordersOfAMeshAreTheOnesOfItsPoints() throws {
        let file = try glb(lamp)
        for mesh in file.list("meshes") {
            let primitive = try XCTUnwrap((mesh["primitives"] as? [[String: Any]])?.first)
            let index = try XCTUnwrap((primitive["attributes"] as? [String: Int])?["POSITION"])
            let points = try file.numbers(ofAccessor: index)
            let accessor = file.list("accessors")[index]
            for axis in 0..<3 {
                let along = stride(from: axis, to: points.count, by: 3).map { points[$0] }
                XCTAssertEqual((accessor["min"] as? [Double])?[axis], along.min(), "a reader checks the borders against the points")
                XCTAssertEqual((accessor["max"] as? [Double])?[axis], along.max())
            }
        }
    }

    func testEveryMeshIsMadeOfWholeTrianglesOverItsOwnPoints() throws {
        let file = try glb(lamp)
        for mesh in file.list("meshes") {
            let primitives = try XCTUnwrap(mesh["primitives"] as? [[String: Any]])
            XCTAssertEqual(primitives.count, 1, "a part has one surface")
            let primitive = primitives[0]
            XCTAssertNil(primitive["mode"], "triangles are what a reader takes when the file names no mode")
            let attributes = try XCTUnwrap(primitive["attributes"] as? [String: Int])
            let points = try file.numbers(ofAccessor: try XCTUnwrap(attributes["POSITION"]))
            let normals = try file.numbers(ofAccessor: try XCTUnwrap(attributes["NORMAL"]))
            let corners = try file.numbers(ofAccessor: try XCTUnwrap(primitive["indices"] as? Int))

            XCTAssertGreaterThan(points.count, 0)
            XCTAssertEqual(normals.count, points.count, "each point has its direction")
            XCTAssertEqual(corners.count % 3, 0)
            XCTAssertGreaterThan(corners.count, 0)
            XCTAssertLessThan(try XCTUnwrap(corners.max()), Double(points.count / 3), "a corner names a point of this mesh")
            for start in stride(from: 0, to: normals.count, by: 3) {
                let direction = SIMD3<Double>(normals[start], normals[start + 1], normals[start + 2])
                XCTAssertEqual(simd_length(direction), 1, accuracy: 1e-3, "a direction has the length 1")
            }
        }
    }

    func testTheViewsSayWhatTheyHold() throws {
        let file = try glb(lamp)
        let primitive = try XCTUnwrap((file.list("meshes")[0]["primitives"] as? [[String: Any]])?.first)
        let attributes = try XCTUnwrap(primitive["attributes"] as? [String: Int])
        func view(ofAccessor index: Int) throws -> [String: Any] {
            file.list("bufferViews")[try XCTUnwrap(file.list("accessors")[index]["bufferView"] as? Int)]
        }

        XCTAssertEqual(try view(ofAccessor: try XCTUnwrap(attributes["POSITION"]))["target"] as? Int, 34962, "points")
        XCTAssertEqual(try view(ofAccessor: try XCTUnwrap(attributes["NORMAL"]))["target"] as? Int, 34962)
        let corners = try XCTUnwrap(primitive["indices"] as? Int)
        XCTAssertEqual(try view(ofAccessor: corners)["target"] as? Int, 34963, "corners")
        XCTAssertEqual(file.list("accessors")[corners]["componentType"] as? Int, 5125, "whole numbers of 4 bytes")
        XCTAssertEqual(file.list("accessors")[corners]["type"] as? String, "SCALAR")
    }

    func testEveryShapeBecomesAMesh() throws {
        for shape in ForgePrimitiveShape.allCases {
            let file = try glb(ForgeSceneSpec(parts: [ForgeScenePart(name: shape.rawValue, shape: shape, chamfer: 0.1)]))
            let primitive = try XCTUnwrap((file.list("meshes").first?["primitives"] as? [[String: Any]])?.first, shape.rawValue)
            let points = try file.numbers(ofAccessor: try XCTUnwrap((primitive["attributes"] as? [String: Int])?["POSITION"]))
            let corners = try file.numbers(ofAccessor: try XCTUnwrap(primitive["indices"] as? Int))

            XCTAssertGreaterThanOrEqual(points.count, 9, shape.rawValue)
            XCTAssertTrue(points.allSatisfy(\.isFinite), shape.rawValue)
            XCTAssertGreaterThanOrEqual(corners.count, 3, shape.rawValue)
        }
    }

    func testABoxWithRoundedEdgesHasMorePointsThanASharpOne() throws {
        func points(chamfer: Double) throws -> Int {
            let file = try glb(ForgeSceneSpec(parts: [ForgeScenePart(name: "b", shape: .box, chamfer: chamfer)]))
            return try XCTUnwrap(file.list("accessors").first?["count"] as? Int)
        }

        XCTAssertGreaterThan(try points(chamfer: 0.2), try points(chamfer: 0), "the file holds the rounding the viewer draws")
    }

    /// The points and the corners of the first mesh of a file, and the direction at each point.
    private func firstMesh(of file: GLBContents) throws -> (points: [SIMD3<Double>], normals: [SIMD3<Double>], corners: [Int]) {
        let primitive = try XCTUnwrap((file.list("meshes").first?["primitives"] as? [[String: Any]])?.first)
        let attributes = try XCTUnwrap(primitive["attributes"] as? [String: Int])
        func vectors(_ numbers: [Double]) -> [SIMD3<Double>] {
            stride(from: 0, to: numbers.count, by: 3).map { SIMD3(numbers[$0], numbers[$0 + 1], numbers[$0 + 2]) }
        }
        let points = vectors(try file.numbers(ofAccessor: try XCTUnwrap(attributes["POSITION"])))
        let normals = vectors(try file.numbers(ofAccessor: try XCTUnwrap(attributes["NORMAL"])))
        let corners = try file.numbers(ofAccessor: try XCTUnwrap(primitive["indices"] as? Int)).map { Int($0) }
        return (points, normals, corners)
    }

    func testARoundedBoxIsRoundAtItsCornersAndKeepsItsMeasures() throws {
        // Before its changes are applied, SceneKit hands a box with rounded edges over as a plain cube of the size 1.
        let box = ForgeScenePart(name: "b", shape: .box, width: 2, height: 1, length: 1, chamfer: 0.2)

        let file = try glb(ForgeSceneSpec(parts: [box]))
        let points = try firstMesh(of: file).points
        let position = file.list("accessors")[0]

        assertEqual(position["min"] as? [Double], [-1, -0.5, -0.5])
        assertEqual(position["max"] as? [Double], [1, 0.5, 0.5])
        let onASharpEdge = points.filter { abs(abs($0.x) - 1) < 1e-4 && abs(abs($0.y) - 0.5) < 1e-4 }
        XCTAssertEqual(onASharpEdge.count, 0, "a rounded box has no point where two of its sides would meet")
        // A corner reaches as far as the corner of the inner box and the rounding beyond it.
        // A sharp corner would reach 1.22, and a corner cut flat 1.09.
        let farthest = simd_length(SIMD3<Double>(0.8, 0.3, 0.3)) + 0.2
        let reach = try XCTUnwrap(points.map { simd_length($0) }.max())
        XCTAssertLessThanOrEqual(reach, farthest + 1e-4, "no point lies outside the rounding")
        XCTAssertGreaterThan(reach, farthest - 0.005, "the corner is round, not cut flat")
    }

    func testEveryPointOfARoundedBoxLiesOnItsSurface() throws {
        let box = ForgeScenePart(name: "b", shape: .box, width: 2, height: 1, length: 1, chamfer: 0.2)
        let inner = SIMD3<Double>(0.8, 0.3, 0.3)

        let mesh = try firstMesh(of: try glb(ForgeSceneSpec(parts: [box])))

        for (point, normal) in zip(mesh.points, mesh.normals) {
            // The surface is what lies 0.2 from the inner box. The direction points away from that box.
            let nearest = simd_clamp(point, -inner, inner)
            XCTAssertEqual(simd_length(point - nearest), 0.2, accuracy: 1e-4, "\(point)")
            XCTAssertEqual(simd_dot(normal, simd_normalize(point - nearest)), 1, accuracy: 1e-3, "\(point)")
        }
    }

    func testEveryTriangleFacesTheWayItsDirectionsSay() throws {
        var parts = ForgePrimitiveShape.allCases.map { ForgeScenePart(name: $0.rawValue, shape: $0, chamfer: 0) }
        parts.append(ForgeScenePart(name: "rounded box", shape: .box, width: 2, height: 1, length: 1, chamfer: 0.2))
        for part in parts {
            let mesh = try firstMesh(of: try glb(ForgeSceneSpec(parts: [part])))
            var wrong = 0
            for start in stride(from: 0, to: mesh.corners.count, by: 3) {
                let a = mesh.corners[start]
                let b = mesh.corners[start + 1]
                let c = mesh.corners[start + 2]
                let face = simd_cross(mesh.points[b] - mesh.points[a], mesh.points[c] - mesh.points[a])
                // A triangle with no area, at the tip of a cone or the pole of a sphere, faces no way.
                guard simd_length(face) > 1e-9 else { continue }
                var said: SIMD3<Double> = mesh.normals[a]
                said += mesh.normals[b]
                said += mesh.normals[c]
                if simd_dot(face, said) <= 0 { wrong += 1 }
            }
            XCTAssertEqual(wrong, 0, "\(part.name): a reader draws only the front of a triangle")
        }
    }

    // MARK: The surfaces

    func testAPartHasItsSurface() throws {
        let file = try glb(lamp)
        let materials = file.list("materials")
        let base = try XCTUnwrap(materials[0]["pbrMetallicRoughness"] as? [String: Any])

        XCTAssertEqual(materials.map { $0["name"] as? String }, ["base", "shade"])
        XCTAssertEqual((file.list("meshes")[0]["primitives"] as? [[String: Any]])?.first?["material"] as? Int, 0)
        XCTAssertEqual((file.list("meshes")[1]["primitives"] as? [[String: Any]])?.first?["material"] as? Int, 1)
        assertEqual(base["baseColorFactor"] as? [Double], [1, linear(128), 0, 1], "the colour is linear, as the format asks")
        XCTAssertEqual(try XCTUnwrap(base["metallicFactor"] as? Double), 0.9, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(base["roughnessFactor"] as? Double), 0.3, accuracy: 1e-6)
        XCTAssertNil(materials[0]["alphaMode"], "a solid part is opaque, which a reader takes when the file says nothing")
        XCTAssertNil(materials[0]["emissiveFactor"], "a part with no glow gives none")
    }

    func testASeeThroughPartIsBlended() throws {
        let shade = try glb(lamp).list("materials")[1]
        let surface = try XCTUnwrap(shade["pbrMetallicRoughness"] as? [String: Any])

        XCTAssertEqual(shade["alphaMode"] as? String, "BLEND")
        assertEqual(surface["baseColorFactor"] as? [Double], [linear(0x33), linear(0x66), linear(0x99), 0.8])
    }

    func testAGlowIsDimmedByItsStrength() throws {
        let shade = try glb(lamp).list("materials")[1]

        assertEqual(shade["emissiveFactor"] as? [Double], [0.5, 0.5, 0.5], "white at half strength")
        XCTAssertNil(shade["extensions"], "a glow up to full strength needs no extension")
    }

    func testAGlowAboveFullStrengthNamesItsStrength() throws {
        let bulb = ForgeScenePart(name: "bulb", shape: .sphere, emissiveHex: "#ffffff", emissiveIntensity: 2.5)

        let file = try glb(ForgeSceneSpec(parts: [bulb]))
        let material = file.list("materials")[0]

        assertEqual(material["emissiveFactor"] as? [Double], [1, 1, 1])
        let strength = ((material["extensions"] as? [String: Any])?["KHR_materials_emissive_strength"] as? [String: Any])?["emissiveStrength"] as? Double
        XCTAssertEqual(try XCTUnwrap(strength), 2.5, accuracy: 1e-6)
        XCTAssertEqual(file.json["extensionsUsed"] as? [String], ["KHR_materials_emissive_strength"], "a reader learns which extension the file uses")
    }

    func testAFileWithNoStrongGlowNamesNoExtension() throws {
        XCTAssertNil(try glb(lamp).json["extensionsUsed"])
    }

    func testASurfaceIsHeldToWhatTheViewerDraws() throws {
        let odd = ForgeScenePart(name: "odd", shape: .sphere, metalness: 3, roughness: -1, opacity: 0)

        let material = try glb(ForgeSceneSpec(parts: [odd])).list("materials")[0]
        let surface = try XCTUnwrap(material["pbrMetallicRoughness"] as? [String: Any])

        XCTAssertEqual(surface["metallicFactor"] as? Double, 1)
        XCTAssertEqual(try XCTUnwrap(surface["roughnessFactor"] as? Double), 0.04, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap((surface["baseColorFactor"] as? [Double])?[3]), 0.05, accuracy: 1e-6, "the viewer never draws a part fully clear")
    }

    // MARK: What cannot be a file

    func testASceneWithNoPartIsNoFile() {
        XCTAssertThrowsError(try ForgeMeshFile.glb(of: ForgeSceneSpec(parts: []), named: "Nothing")) { error in
            XCTAssertEqual(error as? ForgeMeshError, .noParts)
        }
    }

    func testTheSameSceneGivesTheSameFile() throws {
        XCTAssertEqual(try ForgeMeshFile.glb(of: lamp, named: "Desk Lamp"), try ForgeMeshFile.glb(of: lamp, named: "Desk Lamp"))
    }
}
