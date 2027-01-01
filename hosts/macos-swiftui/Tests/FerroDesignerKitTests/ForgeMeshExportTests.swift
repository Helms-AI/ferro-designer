import SceneKit
import XCTest
@testable import FerroDesignerKit

/// Mesh files of a 3D asset: the `.usdz` file, the formats each kind of asset has, and what the store and
/// `forge_asset_export` write.
@MainActor
final class ForgeMeshExportTests: XCTestCase {
    private let lampScene = ForgeSceneSpec(parts: [
        ForgeScenePart(name: "base", shape: .box, width: 2.0, height: 0.4, length: 1.0, position: [0, -1, 0], chamfer: 0.05),
        ForgeScenePart(name: "ring", shape: .torus, radius: 0.4, position: [0, 1, 0], emissiveHex: "#ff8800", emissiveIntensity: 0.5)
    ])
    private var lamp: ForgeAsset {
        ForgeAsset(id: "lamp", prompt: "a lamp", title: "Desk Lamp", summary: "3D", providerLabel: "t", kind: .scene3d, scene3d: lampScene)
    }
    private let glyph = ForgeAsset(
        id: "glyph", prompt: "a glyph", title: "Glyph", summary: "2D", providerLabel: "t", kind: .visual2d,
        svgOrHtml: "<svg xmlns=\"http://www.w3.org/2000/svg\"/>"
    )
    private let photo = ForgeAsset(id: "photo", prompt: "a photo", title: "Photo", summary: "picture", providerLabel: "t", kind: .image)

    /// History is [lamp, glyph], newest first; the lamp is on show.
    private func harness() throws -> ToolHarness {
        let h = try ToolHarness()
        for asset in [glyph, lamp] { try h.store.persistence.saveForgeAsset(asset) }
        h.store.loadPersistedState()
        return h
    }

    private func temporaryFile(_ name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("forge-mesh-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent(name)
    }

    private func meshCount(inFileAt url: URL) throws -> Int {
        let scene = try SCNScene(url: url)
        var meshes = 0
        scene.rootNode.enumerateHierarchy { node, _ in if node.geometry != nil { meshes += 1 } }
        return meshes
    }

    // MARK: The formats of each kind of asset

    func testA3DAssetCanBeExportedAsAMeshOrAsItsScene() {
        XCTAssertEqual(ForgeExportFormat.formats(for: lamp), [.usdz, .glb, .json])
    }

    func testTheOtherKindsKeepTheirFormats() {
        XCTAssertEqual(ForgeExportFormat.formats(for: glyph), [.svg, .json])
        XCTAssertEqual(ForgeExportFormat.formats(for: photo), [.png, .jpg, .avif])
    }

    func testEachFormatHasANameAndALineForTheMenu() {
        XCTAssertEqual(ForgeExportFormat.usdz.title, "USDZ")
        XCTAssertEqual(ForgeExportFormat.glb.title, "GLB")
        XCTAssertEqual(ForgeExportFormat.json.title, "JSON")
        XCTAssertEqual(ForgeExportFormat.svg.title, "SVG")
        XCTAssertEqual(ForgeExportFormat.jpg.title, "JPEG")
        for format in ForgeExportFormat.allCases {
            XCTAssertFalse(format.title.isEmpty, format.rawValue)
            XCTAssertFalse(format.use.isEmpty, format.rawValue)
            XCTAssertLessThanOrEqual(format.use.count, 40, "the line fits a menu: \(format.use)")
        }
        XCTAssertEqual(Set(ForgeExportFormat.allCases.map(\.use)).count, ForgeExportFormat.allCases.count, "each line tells its format from the others")
    }

    func testAFileIsNamedAfterItsAssetAndItsFormat() {
        XCTAssertEqual(ForgeExportFormat.usdz.fileName(for: lamp), "desk-lamp.usdz")
        XCTAssertEqual(ForgeExportFormat.glb.fileName(for: lamp), "desk-lamp.glb")
        XCTAssertEqual(ForgeExportFormat.jpg.fileName(for: photo), "photo.jpg")
    }

    func testAFileOfAnAssetWithNoUsableTitleStillHasAName() {
        var unnamed = lamp
        unnamed.title = "???"

        XCTAssertEqual(ForgeExportFormat.glb.fileName(for: unnamed), "forge-asset.glb")
    }

    func testOnlyTheMeshFormatsAreMeshes() {
        XCTAssertEqual(ForgeExportFormat.allCases.filter(\.isMesh), [.usdz, .glb])
    }

    // MARK: The USDZ file

    func testAUSDZFileIsAnArchiveWithOneMeshForEachPart() throws {
        let url = try temporaryFile("lamp.usdz")

        try ForgeMeshFile.writeUSDZ(of: lampScene, named: "Desk Lamp", to: url)

        let data = try Data(contentsOf: url)
        XCTAssertEqual(Array(data.prefix(4)), [0x50, 0x4B, 0x03, 0x04], "a usdz file is a zip archive")
        XCTAssertEqual(try meshCount(inFileAt: url), 2)
    }

    /// The lowest and the highest point of the meshes in a `.usdz` file, each in its own mesh's measures.
    private func borders(ofMeshesIn url: URL) throws -> (low: SIMD3<Float>, high: SIMD3<Float>, points: Int) {
        var points: [SIMD3<Float>] = []
        try SCNScene(url: url).rootNode.enumerateHierarchy { node, _ in
            points.append(contentsOf: node.geometry?.sources(for: .vertex).first?.vectors ?? [])
        }
        var low = try XCTUnwrap(points.first, "the file holds no mesh")
        var high = low
        for point in points {
            low = simd_min(low, point)
            high = simd_max(high, point)
        }
        return (low, high, points.count)
    }

    func testEveryShapeIsWrittenAsAUSDZFileWithTheMeasuresOfItsGLBFile() throws {
        // SceneKit's own cylinder, cone and pyramid are meshes of several pieces, which it fails to write.
        for shape in ForgePrimitiveShape.allCases {
            let scene = ForgeSceneSpec(parts: [ForgeScenePart(name: shape.rawValue, shape: shape, width: 2, height: 1.2, length: 0.8, radius: 0.6)])
            let url = try temporaryFile("\(shape.rawValue).usdz")

            try ForgeMeshFile.writeUSDZ(of: scene, named: "Shape", to: url)

            XCTAssertEqual(try meshCount(inFileAt: url), 1, shape.rawValue)
            let inUSDZ = try borders(ofMeshesIn: url)
            let position = try GLBContents(try ForgeMeshFile.glb(of: scene, named: "Shape")).list("accessors")[0]
            let low = try XCTUnwrap(position["min"] as? [Double])
            let high = try XCTUnwrap(position["max"] as? [Double])
            for axis in 0..<3 {
                XCTAssertEqual(Double(inUSDZ.low[axis]), low[axis], accuracy: 1e-4, "\(shape.rawValue), axis \(axis)")
                XCTAssertEqual(Double(inUSDZ.high[axis]), high[axis], accuracy: 1e-4, "\(shape.rawValue), axis \(axis)")
            }
        }
    }

    func testAUSDZFileHoldsARoundedBoxAtItsMeasures() throws {
        // Before its changes are applied, SceneKit hands such a box over as a plain cube of the size 1.
        let slab = ForgeSceneSpec(parts: [ForgeScenePart(name: "slab", shape: .box, width: 2, height: 0.4, length: 1, chamfer: 0.1)])
        let url = try temporaryFile("slab.usdz")

        try ForgeMeshFile.writeUSDZ(of: slab, named: "Slab", to: url)

        // The points of the mesh as the file holds them, not the measures SceneKit says the shape has.
        let mesh = try borders(ofMeshesIn: url)
        let measures: SIMD3<Float> = mesh.high - mesh.low
        XCTAssertEqual(Double(measures.x), 2, accuracy: 1e-4)
        XCTAssertEqual(Double(measures.y), 0.4, accuracy: 1e-4)
        XCTAssertEqual(Double(measures.z), 1, accuracy: 1e-4)
        XCTAssertGreaterThan(mesh.points, 24, "a box with sharp edges has 24 points")
    }

    private struct NoColour: Error, CustomStringConvertible {
        let description: String
    }

    /// The numbers of a colour as SceneKit read them from a file: red, green and blue.
    private func numbers(ofColour contents: Any?) throws -> [Double] {
        let value = try XCTUnwrap(contents, "the file holds no colour")
        if let colour = value as? NSColor { return (colour.cgColor.components ?? []).prefix(3).map { Double($0) } }
        let reference = value as CFTypeRef
        guard CFGetTypeID(reference) == CGColor.typeID else { throw NoColour(description: "SceneKit read \(value) as a colour") }
        return ((reference as! CGColor).components ?? []).prefix(3).map { Double($0) }
    }

    /// The surface of the one part of `scene`, written as a `.usdz` file and read again.
    private func surfaceInUSDZ(of part: ForgeScenePart) throws -> SCNMaterial {
        let url = try temporaryFile("part.usdz")
        try ForgeMeshFile.writeUSDZ(of: ForgeSceneSpec(parts: [part]), named: "Part", to: url)
        var surfaces: [SCNMaterial] = []
        try SCNScene(url: url).rootNode.enumerateHierarchy { node, _ in
            surfaces.append(contentsOf: node.geometry?.materials ?? [])
        }
        return try XCTUnwrap(surfaces.first, "the file holds no surface")
    }

    private func assertNumbers(_ numbers: [Double], _ expected: [Double], _ message: String, line: UInt = #line) {
        XCTAssertEqual(numbers.count, expected.count, message, line: line)
        for (number, wanted) in zip(numbers, expected) {
            XCTAssertEqual(number, wanted, accuracy: 0.002, "\(message): \(numbers) is not \(expected)", line: line)
        }
    }

    func testAUSDZFileHoldsTheColourOfAPartInLinearLight() throws {
        // A USD file holds its colours in linear light. #cc1a1a is 0.8, 0.1, 0.1 as a screen shows it.
        let part = ForgeScenePart(name: "base", shape: .sphere, radius: 0.5, colorHex: "#cc1a1a")

        let surface = try surfaceInUSDZ(of: part)

        assertNumbers(try numbers(ofColour: surface.diffuse.contents), [0.6038, 0.0103, 0.0103], "the colour")
    }

    func testAUSDZFileHoldsTheGlowOfAPartAtItsStrength() throws {
        // A USD file has no strength for a glow, so the colour carries it. #ff8000 in linear light is 1, 0.2158, 0.
        let part = ForgeScenePart(name: "bulb", shape: .sphere, radius: 0.5, emissiveHex: "#ff8000", emissiveIntensity: 0.5)

        let surface = try surfaceInUSDZ(of: part)

        assertNumbers(try numbers(ofColour: surface.emission.contents), [0.5, 0.1079, 0], "the glow at half its strength")
    }

    func testAGlowBrighterThanAUSDZFileHoldsKeepsItsColour() throws {
        // The file cuts a number above 1. A glow that only lost its red above 1 would turn towards green.
        let part = ForgeScenePart(name: "bulb", shape: .sphere, radius: 0.5, emissiveHex: "#ff8000", emissiveIntensity: 4)

        let surface = try surfaceInUSDZ(of: part)

        assertNumbers(try numbers(ofColour: surface.emission.contents), [1, 0.2158, 0], "the glow as bright as the file holds")
    }

    func testAPartThatDoesNotGlowHasNoGlowInAUSDZFile() throws {
        let part = ForgeScenePart(name: "base", shape: .sphere, radius: 0.5)

        let surface = try surfaceInUSDZ(of: part)

        // SceneKit reads a part that does not glow as no colour, or as black.
        var glow: [Double] = [0, 0, 0]
        if let contents = surface.emission.contents { glow = try numbers(ofColour: contents) }
        assertNumbers(glow, [0, 0, 0], "no glow")
    }

    func testAUSDZFileKeepsMetalRoughnessAndSeeThrough() throws {
        let part = ForgeScenePart(name: "glass", shape: .sphere, radius: 0.5, metalness: 0.7, roughness: 0.3, opacity: 0.5)

        let surface = try surfaceInUSDZ(of: part)

        XCTAssertEqual(try XCTUnwrap(surface.metalness.contents as? NSNumber).doubleValue, 0.7, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(surface.roughness.contents as? NSNumber).doubleValue, 0.3, accuracy: 0.001)
        // SceneKit reads the see-through of a file as one of two values.
        let asMap = (surface.transparent.contents as? NSNumber)?.doubleValue ?? 1
        XCTAssertEqual(Double(surface.transparency) * asMap, 0.5, accuracy: 0.001)
    }

    func testAUSDZFileKeepsTheNamesThePlacesAndTheStretchOfTheAsset() throws {
        var scene = lampScene
        scene.heightScale = 1.5
        let url = try temporaryFile("tall.usdz")

        try ForgeMeshFile.writeUSDZ(of: scene, named: "Desk Lamp", to: url)

        var places: [String: SIMD3<Float>] = [:]
        try SCNScene(url: url).rootNode.enumerateHierarchy { node, _ in
            guard node.geometry != nil, let name = node.name else { return }
            places[name] = node.simdWorldPosition
        }
        XCTAssertEqual(places.keys.sorted(), ["base", "ring"])
        // The base stands at -1 and the ring at 1. The asset is 1.5 times as tall.
        XCTAssertEqual(Double(try XCTUnwrap(places["base"]).y), -1.5, accuracy: 0.001)
        XCTAssertEqual(Double(try XCTUnwrap(places["ring"]).y), 1.5, accuracy: 0.001)
    }

    func testAUSDZFileOfASceneWithNoPartIsNotWritten() throws {
        let url = try temporaryFile("nothing.usdz")

        XCTAssertThrowsError(try ForgeMeshFile.writeUSDZ(of: ForgeSceneSpec(parts: []), named: "Nothing", to: url)) { error in
            XCTAssertEqual(error as? ForgeMeshError, .noParts)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testAUSDZFileThatCannotBeWrittenIsAnError() throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("no-such-folder-\(UUID().uuidString)/lamp.usdz")

        XCTAssertThrowsError(try ForgeMeshFile.writeUSDZ(of: lampScene, named: "Desk Lamp", to: missing)) { error in
            XCTAssertEqual(error as? ForgeMeshError, .notWritten("lamp.usdz"))
        }
    }

    func testFailedUSDZReplacementPreservesPreviousBytesAndRemovesPartialFile() throws {
        let url = try temporaryFile("lamp.usdz")
        let bytes = Data("Previous export".utf8)
        try bytes.write(to: url)

        XCTAssertThrowsError(try ForgeMeshFile.saveUSDZ(to: url) { output in
            XCTAssertTrue(FileManager.default.createFile(atPath: output.path, contents: Data("Partial export".utf8)))
            return false
        }) { error in
            XCTAssertEqual(error as? ForgeMeshError, .notWritten("lamp.usdz"))
        }
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path), ["lamp.usdz"])
    }

    func testFailedUSDZExportPreservesAnExistingFolderAndItsContents() throws {
        let url = try temporaryFile("lamp.usdz")
        let manager = FileManager.default
        try manager.createDirectory(at: url, withIntermediateDirectories: false)
        let original = url.appendingPathComponent("original")
        let bytes = Data("Keep this file".utf8)
        try bytes.write(to: original)

        XCTAssertThrowsError(try ForgeMeshFile.writeUSDZ(of: lampScene, named: "Desk Lamp", to: url)) { error in
            XCTAssertEqual(error as? ForgeMeshError, .notWritten("lamp.usdz"))
        }
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        XCTAssertEqual(try manager.contentsOfDirectory(atPath: url.deletingLastPathComponent().path), ["lamp.usdz"])
    }

    func testUSDZReplacementLeavesThePreviousContentsIntactAtOtherLinks() throws {
        let url = try temporaryFile("lamp.usdz")
        let folder = url.deletingLastPathComponent()
        let previous = folder.appendingPathComponent("old.usdz")
        let manager = FileManager.default
        let bytes = Data("Previous export".utf8)
        try bytes.write(to: url)
        try manager.linkItem(at: url, to: previous)

        try ForgeMeshFile.writeUSDZ(of: lampScene, named: "Desk Lamp", to: url)

        XCTAssertEqual(try meshCount(inFileAt: url), 2)
        XCTAssertEqual(try Data(contentsOf: previous), bytes)
        XCTAssertEqual(try manager.contentsOfDirectory(atPath: folder.path).sorted(), ["lamp.usdz", "old.usdz"])
    }

    // MARK: forge_asset_export

    func testTheToolWritesAGLBFileOfTheAssetOnShow() async throws {
        let h = try harness()
        defer { h.cleanUp() }

        let res = await h.call(.forgeAssetExport, ["format": "glb"])

        XCTAssertFalse(res.isError, res.body.jsonString)
        XCTAssertEqual(res.body["format"]?.textValue, "glb")
        let path = try XCTUnwrap(res.body["paths"]?.arrayValue?.first?.textValue)
        XCTAssertTrue(path.hasSuffix("/exports/desk-lamp.glb"), path)
        let file = try GLBContents(try Data(contentsOf: URL(fileURLWithPath: path)))
        XCTAssertEqual(file.list("nodes").map { $0["name"] as? String }, ["Desk Lamp", "base", "ring"])
    }

    func testTheToolWritesAUSDZFileOfTheAssetOnShow() async throws {
        let h = try harness()
        defer { h.cleanUp() }

        let res = await h.call(.forgeAssetExport, ["format": "usdz"])

        XCTAssertFalse(res.isError, res.body.jsonString)
        let path = try XCTUnwrap(res.body["paths"]?.arrayValue?.first?.textValue)
        XCTAssertTrue(path.hasSuffix("/exports/desk-lamp.usdz"), path)
        XCTAssertEqual(try meshCount(inFileAt: URL(fileURLWithPath: path)), 2)
    }

    func testAMeshFileHoldsTheSceneAsShown() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        h.store.tuneForgeScene(.profileHeight, to: 1.5)
        h.store.tuneForgeScene(.explodeLayers, to: 1)
        h.store.saveForgeTuning()
        let shown = try XCTUnwrap(h.store.shownForgeScene)
        XCTAssertNotEqual(shown.parts.map(\.position), lampScene.parts.map(\.position), "this test needs parts that the controls moved")

        let res = await h.call(.forgeAssetExport, ["format": "glb"])

        let path = try XCTUnwrap(res.body["paths"]?.arrayValue?.first?.textValue, res.body.jsonString)
        let nodes = try GLBContents(try Data(contentsOf: URL(fileURLWithPath: path))).list("nodes")
        XCTAssertEqual(try XCTUnwrap((nodes[0]["scale"] as? [Double])?[1]), shown.drawnHeightScale, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap((nodes[1]["translation"] as? [Double])?[1]), shown.parts[0].position[1], accuracy: 1e-5)
        XCTAssertEqual(h.store.currentForgeAsset?.scene3d, lampScene, "the asset in the history keeps its generated scene")
    }

    func testAnAssetThatIsNo3DSceneIsNoMesh() async throws {
        let h = try harness()
        defer { h.cleanUp() }

        for format in ["glb", "usdz"] {
            let res = await h.call(.forgeAssetExport, ["asset": "glyph", "format": .string(format)])

            XCTAssertTrue(res.isError, format)
            XCTAssertTrue(res.body.jsonString.contains("'Glyph' is not a 3D scene"), res.body.jsonString)
            XCTAssertTrue(res.body.jsonString.contains("svg or json"), "the error names the formats this asset has: \(res.body.jsonString)")
        }
        let exports = h.store.forgeExportsDirectory
        let written = (try? FileManager.default.contentsOfDirectory(atPath: exports.path)) ?? []
        XCTAssertEqual(written.filter { $0.hasSuffix(".glb") || $0.hasSuffix(".usdz") }, [])
    }

    func testA3DAssetWithNoFormatIsStillExportedAsJSON() async throws {
        let h = try harness()
        defer { h.cleanUp() }

        let res = await h.call(.forgeAssetExport)

        XCTAssertEqual(res.body["format"]?.textValue, "json", "a caller that names no format gets what it got before")
    }

    func testAMeshFileIsNotWrittenOverAnotherUnlessAsked() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        _ = await h.call(.forgeAssetExport, ["format": "glb"])

        let again = await h.call(.forgeAssetExport, ["format": "glb"])
        let replaced = await h.call(.forgeAssetExport, ["format": "glb", "overwrite": true])

        XCTAssertTrue(again.isError)
        XCTAssertFalse(replaced.isError, replaced.body.jsonString)
    }

    func testThePathOfAMeshFileMustEndInItsFormat() async throws {
        let h = try harness()
        defer { h.cleanUp() }
        let wrong = h.store.forgeExportsDirectory.appendingPathComponent("lamp.json").path

        let res = await h.call(.forgeAssetExport, ["format": "usdz", "path": .string(wrong), "overwrite": true])

        XCTAssertTrue(res.isError)
        XCTAssertTrue(res.body.jsonString.contains("path must end in .usdz"), res.body.jsonString)
    }

    // MARK: The file a person saves from the screen

    func testTheStoreWritesTheFormatThatTheFileNameEndsIn() throws {
        let h = try harness()
        defer { h.cleanUp() }
        let glb = try temporaryFile("lamp.glb")
        let usdz = try temporaryFile("lamp.usdz")

        try h.store.exportCurrentForgeAsset(to: glb)
        try h.store.exportCurrentForgeAsset(to: usdz)

        XCTAssertEqual(try GLBContents(try Data(contentsOf: glb)).list("meshes").count, 2)
        XCTAssertEqual(try meshCount(inFileAt: usdz), 2)
    }

    func testAMeshFileOfA2DAssetFromTheScreenIsAnError() throws {
        let h = try harness()
        defer { h.cleanUp() }
        h.store.selectForgeHistoryItem(glyph)
        let glb = try temporaryFile("glyph.glb")

        XCTAssertThrowsError(try h.store.exportCurrentForgeAsset(to: glb)) { error in
            XCTAssertEqual(error as? ForgeExportError, .notAScene("Glyph", use: [.svg, .json]))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: glb.path), "no JSON is written under the name of a mesh")
    }
}
