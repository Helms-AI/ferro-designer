import SceneKit

extension PaletteRGB {
    var sceneColor: CGColor {
        CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }

    /// The colour in linear light, as a mesh file holds it: red, green and blue from 0 to 1.
    var linear: SIMD3<Double> {
        func channel(_ value: UInt8) -> Double {
            let onScreen = Double(value) / 255
            return onScreen <= 0.04045 ? onScreen / 12.92 : pow((onScreen + 0.055) / 1.055, 2.4)
        }
        return SIMD3(channel(r), channel(g), channel(b))
    }
}

/// Makes the surface of one part. Each view mode has its own.
@MainActor
protocol ForgePartShading {
    func material(for part: ForgeScenePart) -> SCNMaterial
}

/// A part's own surface, held to values that can be drawn. The viewer and the mesh files take it from here,
/// so that a file holds what the viewer shows.
struct ForgePartSurface: Equatable, Sendable {
    let colour: PaletteRGB
    let metalness: Double
    let roughness: Double
    /// 1 is solid. A part is never fully clear.
    let opacity: Double
    /// The colour the part glows in, when it glows.
    let glow: PaletteRGB?
    /// How strong the glow is. 0 for a part that does not glow.
    let glowStrength: Double

    init(_ part: ForgeScenePart) {
        colour = PaletteRGB(hex: part.colorHex)
        metalness = max(0.0, min(1.0, part.metalness))
        roughness = max(0.04, min(1.0, part.roughness))
        opacity = max(0.05, min(1.0, part.opacity))
        if let hex = part.emissiveHex, part.emissiveIntensity > 0 {
            glow = PaletteRGB(hex: hex)
            glowStrength = part.emissiveIntensity
        } else {
            glow = nil
            glowStrength = 0
        }
    }
}

/// PBR: the part's own colour, metal, roughness, glow and see-through.
struct PhysicalShading: ForgePartShading {
    func material(for part: ForgeScenePart) -> SCNMaterial {
        let surface = ForgePartSurface(part)
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = surface.colour.sceneColor
        material.metalness.contents = surface.metalness
        material.roughness.contents = surface.roughness
        material.transparency = CGFloat(surface.opacity)
        if let glow = surface.glow {
            material.emission.contents = glow.sceneColor
            material.emission.intensity = CGFloat(surface.glowStrength)
        }
        return material
    }
}

/// Makes the surface of a part for a `.usdz` file, which SceneKit writes.
///
/// A USD file holds a colour in linear light, and a glow without a strength. SceneKit writes the numbers of
/// a colour as it gets them and leaves the strength out: the file would show a paler part with a glow at
/// full strength. So the surface made here has numbers that are in linear light already, with the strength
/// of the glow worked into its colour.
@MainActor
enum USDFileSurface {
    static func material(of surface: ForgePartSurface) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = asWritten(surface.colour.linear)
        material.metalness.contents = surface.metalness
        material.roughness.contents = surface.roughness
        material.transparency = CGFloat(surface.opacity)
        if let glow = surface.glow {
            // The file cuts a number above 1, which would change the colour of a strong glow.
            // The glow is therefore as bright as the file can hold it in its own colour.
            let light = glow.linear
            let brightest = light.max() > 0 ? 1 / light.max() : 1
            material.emission.contents = asWritten(light * min(surface.glowStrength, brightest))
        }
        return material
    }

    /// A colour whose numbers SceneKit writes into the file as they are.
    private static func asWritten(_ numbers: SIMD3<Double>) -> CGColor {
        CGColor(srgbRed: numbers.x, green: numbers.y, blue: numbers.z, alpha: 1)
    }
}

/// Wireframe: only the edges of the mesh, in one colour that reads on the backdrop.
struct WireShading: ForgePartShading {
    let line: PaletteRGB

    func material(for part: ForgeScenePart) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.fillMode = .lines
        material.isDoubleSided = true
        material.diffuse.contents = line.sceneColor
        // Unlocked and black, so the room light does not brighten the line colour.
        material.locksAmbientWithDiffuse = false
        material.ambient.contents = PaletteRGB(r: 0, g: 0, b: 0).sceneColor
        return material
    }
}

/// Clay: one matte colour for every part, so that only the shape shows.
struct ClayShading: ForgePartShading {
    /// Mid grey, so that the lit faces do not burn out to white.
    static let clay = PaletteRGB(hex: "#a8a299")

    func material(for part: ForgeScenePart) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = Self.clay.sceneColor
        material.metalness.contents = 0.0
        material.roughness.contents = 0.9
        material.emission.contents = PaletteRGB(r: 0, g: 0, b: 0).sceneColor
        return material
    }
}

/// Normals: each point takes the colour of the way its surface faces, seen from the camera.
/// Right is red, up is green, towards the camera is blue.
struct NormalShading: ForgePartShading {
    static let colourByDirection = "_output.color = vec4(_surface.normal * 0.5 + 0.5, 1.0);"

    func material(for part: ForgeScenePart) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.shaderModifiers = [.fragment: Self.colourByDirection]
        return material
    }
}

extension ForgeViewMode {
    @MainActor
    func shading(ink: ForgeSceneInk) -> any ForgePartShading {
        switch self {
        case .pbr: PhysicalShading()
        case .wireframe: WireShading(line: ink.line)
        case .clay: ClayShading()
        case .normals: NormalShading()
        }
    }
}

/// Makes the mesh of one part.
@MainActor
enum ForgePartGeometry {
    static func make(for part: ForgeScenePart) -> SCNGeometry {
        let size = ForgePartSize(part)
        let width = CGFloat(size.width)
        let height = CGFloat(size.height)
        let length = CGFloat(size.length)
        let radius = CGFloat(size.radius)
        switch part.shape {
        case .box:
            return SCNBox(width: width, height: height, length: length, chamferRadius: CGFloat(size.boxChamfer))
        case .sphere:
            return SCNSphere(radius: radius)
        case .cylinder:
            return SCNCylinder(radius: radius, height: height)
        case .cone:
            return SCNCone(topRadius: 0, bottomRadius: radius, height: height)
        case .torus:
            return SCNTorus(ringRadius: radius, pipeRadius: CGFloat(size.pipeRadius))
        case .pyramid:
            return SCNPyramid(width: width, height: height, length: length)
        case .capsule:
            return SCNCapsule(capRadius: radius, height: CGFloat(size.capsuleHeight))
        case .plane:
            return SCNPlane(width: width, height: length)
        }
    }
}

/// Makes the node of one part: its mesh with its surface, at its place and in its turn.
/// The viewer and the mesh files build a part here, so that a file holds what the viewer shows.
@MainActor
enum ForgePartNode {
    static func make(for part: ForgeScenePart, shading: any ForgePartShading) -> SCNNode {
        let geometry = ForgePartGeometry.make(for: part)
        geometry.materials = [shading.material(for: part)]
        let node = SCNNode(geometry: geometry)
        node.name = part.name
        let place = ForgeVector(part.position) ?? .zero
        node.position = SCNVector3(place.x, place.y, place.z)
        let turn = ForgeVector(part.rotationDeg) ?? .zero
        node.eulerAngles = SCNVector3(turn.x * .pi / 180, turn.y * .pi / 180, turn.z * .pi / 180)
        return node
    }
}
