import Darwin
import Foundation
import SceneKit

/// Why a 3D scene could not be written as a mesh file.
public enum ForgeMeshError: Error, LocalizedError, Equatable, Sendable {
    /// The scene has no part to make a mesh of.
    case noParts
    /// The part of this name gave no triangle.
    case noTriangles(String)
    /// The file of this name could not be written.
    case notWritten(String)

    public var errorDescription: String? {
        switch self {
        case .noParts: return "the scene has no part, so there is no mesh to write"
        case .noTriangles(let part): return "the part '\(part)' has no mesh to write"
        case .notWritten(let name): return "\(name) could not be written"
        }
    }
}

/// Writes a 3D scene as a mesh file that other programs open.
///
/// The file holds the parts as the viewer draws them in `PBR`: the same meshes, places, turns and surfaces.
/// Both formats are written from the same triangles.
@MainActor
public enum ForgeMeshFile {
    /// The scene as one `.glb` file: glTF 2.0 with its meshes inside.
    public static func glb(of scene: ForgeSceneSpec, named name: String) throws -> Data {
        try ForgeGLBEncoder.data(of: ForgeMesh(of: scene, named: name))
    }

    /// Writes the scene as a `.usdz` file, which Quick Look and AR Quick Look open. SceneKit writes the file.
    public static func writeUSDZ(of scene: ForgeSceneSpec, named name: String, to url: URL) throws {
        let mesh = try ForgeMesh(of: scene, named: name)
        let asset = SCNNode()
        asset.name = mesh.name
        asset.scale = SCNVector3(1, mesh.heightScale, 1)
        for part in mesh.parts {
            asset.addChildNode(node(of: part))
        }
        let file = SCNScene()
        file.rootNode.addChildNode(asset)
        try saveUSDZ(to: url) { output in
            file.write(to: output, options: nil, delegate: nil, progressHandler: nil)
        }
    }

    /// SceneKit can leave a partial file. Stage it beside the destination so one rename publishes the export.
    static func saveUSDZ(to url: URL, write: (URL) -> Bool) throws {
        let folder = url.deletingLastPathComponent()
        let staged = folder.appendingPathComponent(".forge-\(UUID().uuidString).usdz")
        guard FileManager.default.fileExists(atPath: folder.path),
              write(staged),
              Darwin.rename(staged.path, url.path) == 0 else {
            try? FileManager.default.removeItem(at: staged)
            throw ForgeMeshError.notWritten(url.lastPathComponent)
        }
    }

    /// One part as a node with a plain mesh: one list of triangles and one surface.
    ///
    /// SceneKit's own tube, cone and pyramid are meshes of several pieces with one surface, and SceneKit
    /// stops with an error when it writes such a mesh into a file.
    private static func node(of part: ForgeMeshPart) -> SCNNode {
        let points = SCNGeometrySource(vertices: part.points.map { SCNVector3($0) })
        let normals = SCNGeometrySource(normals: part.normals.map { SCNVector3($0) })
        let triangles = SCNGeometryElement(indices: part.corners, primitiveType: .triangles)
        let geometry = SCNGeometry(sources: [points, normals], elements: [triangles])
        geometry.materials = [USDFileSurface.material(of: part.surface)]
        let node = SCNNode(geometry: geometry)
        node.name = part.name
        node.position = SCNVector3(part.position.x, part.position.y, part.position.z)
        if let turn = part.turn { node.simdOrientation = turn }
        return node
    }
}
