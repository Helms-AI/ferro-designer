import SwiftUI
import SceneKit
import FerroDesignerKit

struct AssetForgeView: View {
    @Bindable var store: StudioStore

    var body: some View {
        let p = store.activePalette
        HStack(spacing: 0) {
            // Main 3D Live Streaming Stage
            VStack(spacing: 0) {
                // Single crisp Forge toolbar
                HStack(spacing: 10) {
                    // Preset selector
                    HStack(spacing: 2) {
                        ForEach(AssetForgePreset.allCases) { preset in
                            Button(preset.title) {
                                store.forgePreset = preset
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(store.forgePreset == preset ? Color(rgb: p.textPrimary) : Color(rgb: p.textSecondary))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(store.forgePreset == preset ? Color(rgb: p.bgElevated) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .padding(2)
                    .background(Color(rgb: p.bgCanvas))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))

                    FerroSecondaryButton(title: store.isForging ? "Forging…" : "Simulate Live Forge", palette: p) {
                        store.simulateLiveForge()
                    }

                    Spacer()

                    // Render Pass Switcher
                    HStack(spacing: 2) {
                        ForEach(ForgeRenderPass.allCases) { pass in
                            Button(pass.label) {
                                store.forgePass = pass
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(store.forgePass == pass ? Color(rgb: p.textPrimary) : Color(rgb: p.textSecondary))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(store.forgePass == pass ? Color(rgb: p.bgElevated) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .padding(2)
                    .background(Color(rgb: p.bgCanvas))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))

                    // Camera presets
                    HStack(spacing: 2) {
                        ForEach(ForgeCameraPreset.allCases) { cam in
                            Button(cam.label) {
                                store.forgeCamera = cam
                                store.turntableEnabled = (cam == .turntable)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(
                                (cam == .turntable ? store.turntableEnabled : store.forgeCamera == cam && !store.turntableEnabled)
                                    ? Color(rgb: p.textPrimary) : Color(rgb: p.textSecondary)
                            )
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                (cam == .turntable ? store.turntableEnabled : store.forgeCamera == cam && !store.turntableEnabled)
                                    ? Color(rgb: p.bgElevated) : Color.clear
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .padding(2)
                    .background(Color(rgb: p.bgCanvas))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(rgb: p.bgSurface))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
                }

                // Live Interactive SceneKit 3D Viewport + Optional Split 2D/3D Wipe
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        SceneKitForgeViewport(
                            preset: store.forgePreset,
                            pass: store.forgePass,
                            cameraPreset: store.forgeCamera,
                            stage: store.forgeStage,
                            palette: p,
                            heightScale: store.forgeHeight,
                            chamfer: store.forgeChamfer,
                            seamGlow: store.forgeSeamGlow,
                            explode: store.forgeExplode,
                            metalness: store.forgeMetalness,
                            turntable: store.turntableEnabled
                        )

                        if store.forgePass == .split {
                            let wipeX = max(40, min(geo.size.width - 40, geo.size.width * store.splitWipePosition))
                            Concept2DOverlay(preset: store.forgePreset, palette: p, stage: store.forgeStage)
                                .frame(width: geo.size.width, height: geo.size.height)
                                .mask(alignment: .leading) {
                                    Rectangle().frame(width: wipeX, height: geo.size.height)
                                }
                                .allowsHitTesting(false)

                            Rectangle()
                                .fill(Color(rgb: p.accent))
                                .frame(width: 2, height: geo.size.height)
                                .position(x: wipeX, y: geo.size.height / 2)
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onChanged { value in
                                            store.splitWipePosition = Double(max(0.08, min(0.92, value.location.x / max(1, geo.size.width))))
                                        }
                                )
                            Text("2D Concept")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.65))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .padding(12)
                            HStack {
                                Spacer()
                                Text("Live 3D")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.black.opacity(0.65))
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                    .padding(12)
                            }
                        }

                        // Quiet provenance overlay (top-left when not split)
                        if store.forgePass != .split {
                            HStack(spacing: 8) {
                                StatusTag(store.forgeStage.title, tone: store.isForging ? Color(rgb: p.warning) : Color(rgb: p.success))
                                Text("Astra 6.3 · Nano Banana")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(rgb: p.bgSurface).opacity(0.84))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .padding(14)
                        }
                    }
                }
                .background(Color(rgb: p.bgCanvas))

                // Bottom Live Pass Filmstrip (v1 - v4)
                HStack(spacing: 10) {
                    Text("LIVE PASSES")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(Color(rgb: p.textMuted))
                    ForEach(ForgeStage.allCases) { st in
                        Button {
                            store.forgeStage = st
                        } label: {
                            HStack(spacing: 6) {
                                Text(st.shortLabel)
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(store.forgeStage == st ? Color(rgb: p.accent) : Color(rgb: p.textMuted))
                                Text(st.title)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(store.forgeStage == st ? Color(rgb: p.textPrimary) : Color(rgb: p.textSecondary))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(store.forgeStage == st ? Color(rgb: p.bgElevated) : Color(rgb: p.bgCanvas))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(store.forgeStage == st ? Color(rgb: p.accent) : Color(rgb: p.borderSubtle), lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    Text("Drag viewport to orbit · Scroll to zoom")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textMuted))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Color(rgb: p.bgSurface))
                .overlay(alignment: .top) {
                    Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
                }
            }

            // Right Parametric Inspector
            VStack(alignment: .leading, spacing: 14) {
                Text("OBJECT PARAMETERS")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(Color(rgb: p.textMuted))

                ForgeSlider(label: "Profile Height", valueText: String(format: "%.2f×", store.forgeHeight), value: $store.forgeHeight, range: 0.4...1.5, palette: p)
                ForgeSlider(label: "Chamfer / Bevel", valueText: "\(Int(store.forgeChamfer * 100))%", value: $store.forgeChamfer, range: 0...1, palette: p)
                ForgeSlider(label: "Seam Glow", valueText: "\(Int(store.forgeSeamGlow * 100))%", value: $store.forgeSeamGlow, range: 0...1, palette: p)
                ForgeSlider(label: "Explode Layers", valueText: "\(Int(store.forgeExplode * 100))%", value: $store.forgeExplode, range: 0...1, palette: p)
                ForgeSlider(label: "Metalness", valueText: String(format: "%.2f", store.forgeMetalness), value: $store.forgeMetalness, range: 0.1...1.0, palette: p)

                Divider().overlay(Color(rgb: p.borderSubtle))

                VStack(alignment: .leading, spacing: 4) {
                    Text("Token Binding")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("Seam emissive → \(p.accent.hexString)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    Text("Backdrop → \(p.bgCanvas.hexString)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }

                Spacer()

                if !store.lastExportStatus.isEmpty {
                    Text(store.lastExportStatus)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.success))
                        .lineLimit(2)
                }

                FerroPrimaryButton(title: "Save to Design System", palette: p) {
                    store.saveActiveDesignSystemToDisk()
                }
                .frame(maxWidth: .infinity)
            }
            .padding(16)
            .frame(width: 264)
            .background(Color(rgb: p.bgSurface))
            .overlay(alignment: .leading) {
                Rectangle().fill(Color(rgb: p.borderSubtle)).frame(width: 1)
            }
        }
    }
}

private struct ForgeSlider: View {
    let label: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let palette: ThemePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(rgb: palette.textSecondary))
                Spacer()
                Text(valueText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color(rgb: palette.textPrimary))
            }
            Slider(value: $value, in: range)
                .tint(Color(rgb: palette.accent))
        }
    }
}

private struct Concept2DOverlay: View {
    let preset: AssetForgePreset
    let palette: ThemePalette
    let stage: ForgeStage

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(rgb: palette.bgCanvas), Color(rgb: palette.bgElevated)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color(rgb: palette.accent).opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .frame(width: 220, height: 140)
                    .overlay(
                        VStack(spacing: 6) {
                            Text(preset.title)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Color(rgb: palette.textPrimary))
                            Text("Nano Banana 2D Reference · \(stage.title)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Color(rgb: palette.textSecondary))
                        }
                    )
            }
        }
    }
}

struct SceneKitForgeViewport: NSViewRepresentable {
    let preset: AssetForgePreset
    let pass: ForgeRenderPass
    let cameraPreset: ForgeCameraPreset
    let stage: ForgeStage
    let palette: ThemePalette
    let heightScale: Double
    let chamfer: Double
    let seamGlow: Double
    let explode: Double
    let metalness: Double
    let turntable: Bool

    final class Coordinator {
        var lastPreset: AssetForgePreset?
        var lastCamera: ForgeCameraPreset?
        let rootNode = SCNNode()
        let cameraNode = SCNNode()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        let scene = SCNScene()
        scene.background.contents = NSColor(rgb: palette.bgCanvas)

        let cam = SCNCamera()
        cam.zNear = 0.1
        cam.zFar = 100
        context.coordinator.cameraNode.camera = cam
        context.coordinator.cameraNode.position = SCNVector3(4.2, 2.8, 4.8)
        context.coordinator.cameraNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(context.coordinator.cameraNode)

        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .directional
        keyLight.light?.intensity = 1200
        keyLight.eulerAngles = SCNVector3(-0.7, 0.7, 0)
        scene.rootNode.addChildNode(keyLight)

        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .directional
        rimLight.light?.intensity = 600
        rimLight.light?.color = NSColor(rgb: palette.accent)
        rimLight.eulerAngles = SCNVector3(0.4, -2.2, 0)
        scene.rootNode.addChildNode(rimLight)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = palette.isDark ? 360 : 720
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
        rebuildGeometry(in: coord.rootNode)

        if coord.lastCamera != cameraPreset {
            coord.lastCamera = cameraPreset
            switch cameraPreset {
            case .iso: coord.cameraNode.position = SCNVector3(4.2, 2.8, 4.8)
            case .front: coord.cameraNode.position = SCNVector3(0, 0.4, 5.8)
            case .top: coord.cameraNode.position = SCNVector3(0, 6.2, 0.4)
            case .turntable: coord.cameraNode.position = SCNVector3(4.2, 2.6, 4.8)
            }
            coord.cameraNode.look(at: SCNVector3(0, 0, 0))
        }

        coord.rootNode.removeAction(forKey: "turntable")
        if turntable {
            let spin = SCNAction.repeatForever(SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 9.0))
            coord.rootNode.runAction(spin, forKey: "turntable")
        }
    }

    private func makeMaterial(isSeam: Bool) -> SCNMaterial {
        let m = SCNMaterial()
        let isWire = (pass == .wireframe) || (stage == .spatialScaffold)
        m.fillMode = isWire ? .lines : .fill

        if pass == .normals {
            m.lightingModel = .constant
            m.diffuse.contents = isSeam ? NSColor(rgb: palette.accent) : NSColor(srgbRed: 0.45, green: 0.55, blue: 0.96, alpha: 1)
            return m
        }
        if pass == .clay || stage == .liveGeometry {
            m.lightingModel = .lambert
            m.diffuse.contents = isSeam ? NSColor(rgb: palette.accent).withAlphaComponent(0.6) : NSColor(white: 0.72, alpha: 1)
            return m
        }

        m.lightingModel = .physicallyBased
        if isSeam {
            m.diffuse.contents = NSColor(rgb: palette.accent)
            m.emission.contents = NSColor(rgb: palette.accent)
            m.emission.intensity = CGFloat(stage.rawValue >= 3 ? seamGlow * 1.4 : 0.4)
            m.metalness.contents = 0.2
            m.roughness.contents = 0.25
        } else {
            m.diffuse.contents = palette.isDark
                ? NSColor(srgbRed: 0.16, green: 0.19, blue: 0.25, alpha: 1)
                : NSColor(srgbRed: 0.76, green: 0.79, blue: 0.84, alpha: 1)
            m.metalness.contents = CGFloat(metalness)
            m.roughness.contents = CGFloat(max(0.14, 0.58 - metalness * 0.38))
        }
        return m
    }

    private func rebuildGeometry(in container: SCNNode) {
        container.childNodes.forEach { $0.removeFromParentNode() }
        let bodyMat = makeMaterial(isSeam: false)
        let seamMat = makeMaterial(isSeam: true)
        let ch = CGFloat(chamfer * 0.22)
        let h = CGFloat(heightScale)
        let exp = CGFloat(explode * 0.95)

        switch preset {
        case .ssd:
            let base = SCNBox(width: 2.8, height: 0.24 * h, length: 1.9, chamferRadius: ch)
            base.materials = [bodyMat]
            let baseNode = SCNNode(geometry: base)
            baseNode.position = SCNVector3(0, -0.22 * h - exp * 0.5, 0)
            container.addChildNode(baseNode)

            let seam = SCNBox(width: 2.84, height: 0.08, length: 1.94, chamferRadius: ch * 0.4)
            seam.materials = [seamMat]
            container.addChildNode(SCNNode(geometry: seam))

            let top = SCNBox(width: 2.78, height: 0.28 * h, length: 1.88, chamferRadius: ch)
            top.materials = [bodyMat]
            let topNode = SCNNode(geometry: top)
            topNode.position = SCNVector3(0, 0.22 * h + exp * 0.6, 0)
            container.addChildNode(topNode)

        case .synth:
            let deck = SCNBox(width: 3.1, height: 0.42 * h, length: 1.7, chamferRadius: ch)
            deck.materials = [bodyMat]
            let deckNode = SCNNode(geometry: deck)
            deckNode.position = SCNVector3(0, -0.1 - exp * 0.4, 0)
            container.addChildNode(deckNode)

            let strip = SCNBox(width: 2.85, height: 0.06, length: 0.09, chamferRadius: 0.02)
            strip.materials = [seamMat]
            let stripNode = SCNNode(geometry: strip)
            stripNode.position = SCNVector3(0, 0.14 * h + exp * 0.1, 0.68)
            container.addChildNode(stripNode)

            for i in -1...1 {
                let knob = SCNCylinder(radius: 0.24, height: 0.26 * h)
                knob.materials = [bodyMat]
                let kn = SCNNode(geometry: knob)
                kn.position = SCNVector3(CGFloat(i) * 0.85, 0.28 * h + exp * 0.6, -0.15)
                container.addChildNode(kn)
            }

        case .prism:
            let outer = SCNPyramid(width: 2.0, height: 2.1 * h, length: 2.0)
            outer.materials = [bodyMat]
            let oNode = SCNNode(geometry: outer)
            oNode.position = SCNVector3(0, -0.8 * h + exp * 0.4, 0)
            container.addChildNode(oNode)

            let ring = SCNTorus(ringRadius: 1.15, pipeRadius: 0.07)
            ring.materials = [seamMat]
            let rNode = SCNNode(geometry: ring)
            rNode.position = SCNVector3(0, -exp * 0.45, 0)
            container.addChildNode(rNode)
        }
    }
}
