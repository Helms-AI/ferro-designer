import SwiftUI
import SceneKit
import WebKit
import FerroDesignerKit

struct AssetForgeView: View {
    @Bindable var store: StudioStore

    var body: some View {
        let p = store.activePalette
        let asset = store.currentForgeAsset

        ZStack {
            if asset.kind == .visual2d, let svgOrHtml = asset.svgOrHtml {
                LiveAssetWebView(html: Self.wrapVisualHTML(svgOrHtml, palette: p))
            } else if let spec = asset.scene3d {
                DynamicSceneKitViewport(assetID: asset.id, spec: spec, palette: p)
            } else {
                Color(rgb: p.bgCanvas)
            }

            if store.isForging {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Generating with \(store.selectedModelDisplay)…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(rgb: p.bgSurface).opacity(0.9))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(rgb: p.borderSubtle), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(rgb: p.bgCanvas))
    }

    private static func wrapVisualHTML(_ content: String, palette: ThemePalette) -> String {
        if content.lowercased().contains("<html") {
            return content
        }
        return """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <style>
        *{box-sizing:border-box;margin:0;padding:0}
        html,body{width:100%;height:100%;background:\(palette.bgCanvas.hexString);display:flex;align-items:center;justify-content:center;overflow:hidden}
        svg{width:100%;height:100%;max-width:100%;max-height:100%;object-fit:contain}
        </style>
        </head>
        <body>\(content)</body>
        </html>
        """
    }
}

private struct LiveAssetWebView: NSViewRepresentable {
    let html: String

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.setValue(false, forKey: "drawsBackground")
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        web.loadHTMLString(html, baseURL: nil)
    }
}

private struct DynamicSceneKitViewport: NSViewRepresentable {
    let assetID: String
    let spec: ForgeSceneSpec
    let palette: ThemePalette

    final class Coordinator {
        var lastAssetID: String?
        let rootNode = SCNNode()
        let cameraNode = SCNNode()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        let scene = SCNScene()
        scene.background.contents = NSColor(rgb: palette.bgCanvas)

        let cam = SCNCamera()
        cam.zNear = 0.05
        cam.zFar = 200
        context.coordinator.cameraNode.camera = cam
        context.coordinator.cameraNode.position = SCNVector3(4.0, 2.6, 4.6)
        context.coordinator.cameraNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(context.coordinator.cameraNode)

        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .directional
        keyLight.light?.intensity = 1350
        keyLight.light?.castsShadow = true
        keyLight.eulerAngles = SCNVector3(-0.72, 0.72, 0)
        scene.rootNode.addChildNode(keyLight)

        let fillLight = SCNNode()
        fillLight.light = SCNLight()
        fillLight.light?.type = .directional
        fillLight.light?.intensity = 520
        fillLight.eulerAngles = SCNVector3(-0.2, -1.3, 0)
        scene.rootNode.addChildNode(fillLight)

        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .directional
        rimLight.light?.intensity = 650
        rimLight.light?.color = NSColor(rgb: palette.accent)
        rimLight.eulerAngles = SCNVector3(0.4, -2.2, 0)
        scene.rootNode.addChildNode(rimLight)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = palette.isDark ? 340 : 760
        scene.rootNode.addChildNode(ambient)

        scene.rootNode.addChildNode(context.coordinator.rootNode)
        view.scene = scene
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        view.pointOfView = context.coordinator.cameraNode
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        view.scene?.background.contents = NSColor(rgb: palette.bgCanvas)
        let coord = context.coordinator
        guard coord.lastAssetID != assetID else { return }
        coord.lastAssetID = assetID

        coord.rootNode.removeAllActions()
        coord.rootNode.eulerAngles = SCNVector3(0, 0, 0)
        coord.rootNode.childNodes.forEach { $0.removeFromParentNode() }

        for part in spec.parts {
            let geom = makeGeometry(for: part)
            let mat = SCNMaterial()
            mat.lightingModel = .physicallyBased
            mat.diffuse.contents = NSColor(rgb: PaletteRGB(hex: part.colorHex))
            mat.metalness.contents = CGFloat(max(0.0, min(1.0, part.metalness)))
            mat.roughness.contents = CGFloat(max(0.04, min(1.0, part.roughness)))
            mat.transparency = CGFloat(max(0.05, min(1.0, part.opacity)))
            if let emissiveHex = part.emissiveHex, part.emissiveIntensity > 0 {
                mat.emission.contents = NSColor(rgb: PaletteRGB(hex: emissiveHex))
                mat.emission.intensity = CGFloat(part.emissiveIntensity)
            }
            geom.materials = [mat]

            let node = SCNNode(geometry: geom)
            node.name = part.name
            node.position = vec3(part.position, fallback: (0, 0, 0))
            let rot = vec3(part.rotationDeg, fallback: (0, 0, 0))
            node.eulerAngles = SCNVector3(
                rot.x * .pi / 180.0,
                rot.y * .pi / 180.0,
                rot.z * .pi / 180.0
            )
            coord.rootNode.addChildNode(node)
        }

        let camPos = vec3(spec.cameraPosition, fallback: (4.0, 2.6, 4.6))
        coord.cameraNode.position = camPos
        coord.cameraNode.look(at: SCNVector3(0, 0, 0))

        if spec.autoRotate {
            let spin = SCNAction.repeatForever(SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 14.0))
            coord.rootNode.runAction(spin, forKey: "orbit")
        }
    }

    private func makeGeometry(for part: ForgeScenePart) -> SCNGeometry {
        let w = CGFloat(max(0.02, part.width))
        let h = CGFloat(max(0.02, part.height))
        let l = CGFloat(max(0.02, part.length))
        let r = CGFloat(max(0.02, part.radius))
        let ch = CGFloat(max(0.0, part.chamfer))
        switch part.shape {
        case .box:
            return SCNBox(width: w, height: h, length: l, chamferRadius: min(ch, min(w, min(h, l)) * 0.45))
        case .sphere:
            return SCNSphere(radius: r)
        case .cylinder:
            return SCNCylinder(radius: r, height: h)
        case .cone:
            return SCNCone(topRadius: 0, bottomRadius: r, height: h)
        case .torus:
            return SCNTorus(ringRadius: r, pipeRadius: max(0.02, min(r * 0.25, ch > 0 ? ch : 0.08)))
        case .pyramid:
            return SCNPyramid(width: w, height: h, length: l)
        case .capsule:
            return SCNCapsule(capRadius: r, height: max(h, r * 2.0))
        case .plane:
            return SCNPlane(width: w, height: l)
        }
    }

    private func vec3(_ arr: [Double], fallback: (CGFloat, CGFloat, CGFloat)) -> SCNVector3 {
        guard arr.count >= 3 else { return SCNVector3(fallback.0, fallback.1, fallback.2) }
        return SCNVector3(CGFloat(arr[0]), CGFloat(arr[1]), CGFloat(arr[2]))
    }
}
