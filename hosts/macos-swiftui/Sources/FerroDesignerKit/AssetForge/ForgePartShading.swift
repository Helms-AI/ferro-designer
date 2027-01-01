import SceneKit

extension PaletteRGB {
    var sceneColor: CGColor {
        CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }
}

/// Makes the surface of one part. Each view mode has its own.
@MainActor
protocol ForgePartShading {
    func material(for part: ForgeScenePart) -> SCNMaterial
}

/// PBR: the part's own colour, metal, roughness, glow and see-through.
struct PhysicalShading: ForgePartShading {
    func material(for part: ForgeScenePart) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = PaletteRGB(hex: part.colorHex).sceneColor
        material.metalness.contents = max(0.0, min(1.0, part.metalness))
        material.roughness.contents = max(0.04, min(1.0, part.roughness))
        material.transparency = CGFloat(max(0.05, min(1.0, part.opacity)))
        if let glow = part.emissiveHex, part.emissiveIntensity > 0 {
            material.emission.contents = PaletteRGB(hex: glow).sceneColor
            material.emission.intensity = CGFloat(part.emissiveIntensity)
        }
        return material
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
