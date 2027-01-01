import Foundation
import SceneKit
import simd

/// The shape of one part as triangles, about the part's own middle.
struct ForgeShapeMesh: Equatable, Sendable {
    let points: [SIMD3<Float>]
    /// The way the surface faces at each point. One for each point, of length 1.
    let normals: [SIMD3<Float>]
    /// The triangles: three numbers of points for each, with the front to the outside.
    let corners: [UInt32]
}

extension ForgeShapeMesh {
    /// The triangles SceneKit draws for `geometry`. Without a triangle for a mesh of lines or points, or for none.
    @MainActor
    init(of geometry: SCNGeometry?) {
        // In an app, SceneKit hands a shape over at the measures every shape starts with: a cube, a ball
        // or a tube of the size 1. It hands over the shape's own mesh once its waiting changes are applied.
        SCNTransaction.flush()
        let points = geometry?.sources(for: .vertex).first?.vectors ?? []
        let corners = Self.wholeTriangles((geometry?.elements ?? []).flatMap(\.triangleCorners), over: points.count)
        let given = geometry?.sources(for: .normal).first?.vectors ?? []
        self.init(
            points: points,
            normals: given.count == points.count ? given.map(Self.unit) : Self.normals(of: points, corners: corners),
            corners: corners
        )
    }

    /// The triangles whose three corners all name one of `count` points. A file must hold no other.
    private static func wholeTriangles(_ corners: [UInt32], over count: Int) -> [UInt32] {
        var kept: [UInt32] = []
        kept.reserveCapacity(corners.count)
        for start in stride(from: 0, to: corners.count - corners.count % 3, by: 3) {
            let triangle = corners[start..<start + 3]
            if triangle.allSatisfy({ Int($0) < count }) { kept.append(contentsOf: triangle) }
        }
        return kept
    }

    /// `vector` at the length 1. A vector of no length points up, so that a reader never meets a direction of length 0.
    private static func unit(_ vector: SIMD3<Float>) -> SIMD3<Float> {
        let length = simd_length(vector)
        return length > 1e-6 && length.isFinite ? vector / length : SIMD3(0, 1, 0)
    }

    /// The way the surface faces at each point, worked out from the triangles that meet there.
    /// For a mesh that comes without its own directions.
    private static func normals(of points: [SIMD3<Float>], corners: [UInt32]) -> [SIMD3<Float>] {
        var sums = [SIMD3<Float>](repeating: .zero, count: points.count)
        for start in stride(from: 0, to: corners.count - corners.count % 3, by: 3) {
            let a = Int(corners[start])
            let b = Int(corners[start + 1])
            let c = Int(corners[start + 2])
            let face = simd_cross(points[b] - points[a], points[c] - points[a])
            sums[a] += face
            sums[b] += face
            sums[c] += face
        }
        return sums.map(unit)
    }
}

/// One part of a scene as triangles: what a mesh file holds of it.
struct ForgeMeshPart: Sendable {
    let name: String
    /// The points of the mesh, about the part's own middle.
    let points: [SIMD3<Float>]
    /// The way the surface faces at each point. One for each point, of length 1.
    let normals: [SIMD3<Float>]
    /// The triangles: three numbers of points for each.
    let corners: [UInt32]
    /// Where the part's middle stands in the asset.
    let position: ForgeVector
    /// The turn of the part as x, y, z, w. Nil for a part that is not turned.
    let turn: simd_quatf?
    let surface: ForgePartSurface
}

/// A scene as meshes: the triangles the viewer draws, taken from the same parts.
struct ForgeMesh: Sendable {
    let name: String
    /// How many times as tall the asset stands as its parts say.
    let heightScale: Double
    let parts: [ForgeMeshPart]

    /// - Throws: `ForgeMeshError.noParts` for a scene with nothing to draw.
    @MainActor
    init(of scene: ForgeSceneSpec, named name: String) throws {
        guard !scene.parts.isEmpty else { throw ForgeMeshError.noParts }
        self.name = name
        heightScale = scene.drawnHeightScale
        let shading = PhysicalShading()
        parts = try scene.parts.map { part in
            let node = ForgePartNode.make(for: part, shading: shading)
            let shape = ForgeShapeMesh(of: node.geometry)
            guard !shape.corners.isEmpty else { throw ForgeMeshError.noTriangles(part.name) }
            let isTurned = (ForgeVector(part.rotationDeg) ?? .zero) != .zero
            return ForgeMeshPart(
                name: part.name,
                points: shape.points,
                normals: shape.normals,
                corners: shape.corners,
                position: ForgeVector(part.position) ?? .zero,
                turn: isTurned ? node.simdOrientation : nil,
                surface: ForgePartSurface(part)
            )
        }
    }
}

extension SCNGeometrySource {
    /// The vectors of three floats this source holds. Empty for a source of another make.
    var vectors: [SIMD3<Float>] {
        guard usesFloatComponents, componentsPerVector >= 3, bytesPerComponent == MemoryLayout<Float32>.size else { return [] }
        let last = dataOffset + (vectorCount - 1) * dataStride + 3 * MemoryLayout<Float32>.size
        guard vectorCount > 0, last <= data.count else { return [] }
        return data.withUnsafeBytes { bytes in
            (0..<vectorCount).map { index in
                let at = dataOffset + index * dataStride
                let x = bytes.loadUnaligned(fromByteOffset: at, as: Float32.self)
                let y = bytes.loadUnaligned(fromByteOffset: at + 4, as: Float32.self)
                let z = bytes.loadUnaligned(fromByteOffset: at + 8, as: Float32.self)
                return SIMD3(x, y, z)
            }
        }
    }
}

extension SCNGeometryElement {
    /// The numbers of points this element names, in its own order.
    private var indices: [UInt32] {
        let count: Int
        switch primitiveType {
        case .triangles: count = primitiveCount * 3
        case .triangleStrip: count = primitiveCount + 2
        default: return []
        }
        guard count > 0, count * bytesPerIndex <= data.count else { return [] }
        return data.withUnsafeBytes { bytes in
            (0..<count).map { index in
                let at = index * bytesPerIndex
                switch bytesPerIndex {
                case 1: return UInt32(bytes.loadUnaligned(fromByteOffset: at, as: UInt8.self))
                case 2: return UInt32(bytes.loadUnaligned(fromByteOffset: at, as: UInt16.self))
                default: return bytes.loadUnaligned(fromByteOffset: at, as: UInt32.self)
                }
            }
        }
    }

    /// The triangles of this element: three numbers of points for each, with the front to the same side.
    /// Empty for an element of lines or points.
    var triangleCorners: [UInt32] {
        let indices = indices
        guard primitiveType == .triangleStrip else { return indices }
        var corners: [UInt32] = []
        corners.reserveCapacity(max(0, indices.count - 2) * 3)
        for start in 0..<max(0, indices.count - 2) {
            // Every second triangle of a strip runs the other way round.
            let first = start.isMultiple(of: 2) ? indices[start] : indices[start + 1]
            let second = start.isMultiple(of: 2) ? indices[start + 1] : indices[start]
            corners.append(contentsOf: [first, second, indices[start + 2]])
        }
        return corners
    }
}
