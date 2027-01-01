import SwiftUI
import SceneKit
import WebKit
import AppKit
import UniformTypeIdentifiers
import FerroDesignerKit

struct AssetForgeView: View {
    @Bindable var store: StudioStore
    @State private var showHistory = false
    @State private var showRepoExportPopover = false
    @State private var actionNotice: (message: String, isError: Bool)? = nil

    private var clonedRepos: [LinkedRepo] {
        (store.activeProject?.repos ?? []).filter { !($0.localPath ?? "").isEmpty }
    }

    var body: some View {
        let p = store.activePalette

        ZStack {
            // Pure full-bleed interactive viewer
            if let asset = store.currentForgeAsset {
                if asset.kind == .visual2d, let svg = asset.svgOrHtml {
                    LiveAssetWebView(html: Self.wrapVisualHTML(svg, palette: p))
                } else if let file = store.forgeImageURL(asset), let picture = NSImage(contentsOf: file) {
                    Image(nsImage: picture)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel(asset.title)
                } else if let spec = asset.scene3d {
                    DynamicSceneKitViewport(assetID: asset.id, spec: spec, palette: p)
                } else {
                    Color(rgb: p.bgCanvas)
                }
            } else {
                emptyCanvas(palette: p)
            }

            // Minimal top chrome: quiet conditioning caption on left, compact action strip on right
            VStack {
                HStack(alignment: .center, spacing: 8) {
                    if let ds = store.activeDesignSystem {
                        Text("Conditioned on \(ds.name) · \(store.designSystemPreviewLightMode ? "Light" : "Dark")")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(rgb: p.bgCanvas).opacity(0.78))
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                    }
                    Spacer()
                    if !store.forgeHistory.isEmpty || store.currentForgeAsset != nil {
                        HStack(spacing: 8) {
                            if !store.forgeHistory.isEmpty {
                                forgeBarButton(title: "History (\(store.forgeHistory.count))", palette: p) {
                                    showHistory.toggle()
                                }
                                .popover(isPresented: $showHistory) {
                                    historyPopover(palette: p)
                                }
                            }
                            if let asset = store.currentForgeAsset {
                                forgeBarButton(title: "Refine…", palette: p) {
                                    Task {
                                        _ = await store.startWizard(
                                            flow: .refineAssetForge,
                                            goal: "Refine \(asset.title) to align with \(store.activeDesignSystem?.name ?? "the active system")"
                                        )
                                    }
                                }
                                forgeBarButton(
                                    title: "Promote to System",
                                    palette: p,
                                    isDisabled: store.activeDesignSystem == nil
                                ) {
                                    promoteCurrentAsset()
                                }
                                .help(store.activeDesignSystem == nil
                                      ? "Select or create a design system first."
                                      : "Save this asset into the active design system's assets/ folder.")

                                forgeBarButton(title: "Export to Repo…", palette: p) {
                                    showRepoExportPopover.toggle()
                                }
                                .popover(isPresented: $showRepoExportPopover) {
                                    repoExportPopover(palette: p)
                                }

                                forgeBarButton(title: "Export", palette: p) {
                                    exportAsset(asset)
                                }
                            }
                        }
                    }
                }
                .padding(14)
                Spacer()
            }

            // Subtle progress + cancel pill while generating
            if store.isForging || store.forgeImagesInProgress > 0 {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text(store.isForging
                         ? (store.activeForgeModelLabel.isEmpty ? "Generating…" : "Generating with \(store.activeForgeModelLabel)…")
                         : "Making \(store.forgeImagesInProgress == 1 ? "a picture" : "\(store.forgeImagesInProgress) pictures")…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    if store.isForging {
                        Button("Cancel") {
                            store.cancelForge()
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.accent))
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(rgb: p.bgSurface).opacity(0.92))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            }

            // Dismissible error banner with Retry or action confirmation notice
            if let errorMessage = store.forgeError, !store.isForging {
                VStack {
                    Spacer()
                    HStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color(rgb: p.warning))
                            .font(.system(size: 12))
                        Text(errorMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                            .lineLimit(2)
                        if !store.activeForgePrompt.isEmpty {
                            FerroSecondaryButton(title: "Retry", palette: p) {
                                store.generateForgeAsset(prompt: store.activeForgePrompt)
                            }
                        }
                        Button {
                            store.forgeError = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(rgb: p.bgSurface).opacity(0.95))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderStrong), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                    .padding(18)
                }
            } else if let notice = actionNotice, !store.isForging {
                VStack {
                    Spacer()
                    HStack(spacing: 10) {
                        Image(systemName: notice.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(Color(rgb: notice.isError ? p.warning : p.success))
                            .font(.system(size: 12))
                        Text(notice.message)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button {
                            actionNotice = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Color(rgb: p.bgSurface).opacity(0.95))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderStrong), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                    .padding(18)
                }
            }
            // Dynamic contextual refinement chips beneath the asset viewport
            if store.currentForgeAsset != nil && !store.isForging && !store.assetForgeRefinements.isEmpty && store.forgeError == nil && actionNotice == nil {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        ForEach(store.assetForgeRefinements.prefix(3)) { chip in
                            forgeBarButton(title: chip.label, palette: p) {
                                switch chip.actionKind {
                                case .regenerate:
                                    let combined = [store.activeForgePrompt, chip.promptDelta].filter { !$0.isEmpty }.joined(separator: " — ")
                                    store.generateForgeAsset(prompt: combined)
                                case .promote:
                                    promoteCurrentAsset()
                                case .export:
                                    if let asset = store.currentForgeAsset { exportAsset(asset) }
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(rgb: p.bgCanvas))
        .onAppear {
            if store.currentForgeAsset != nil {
                Task { await store.refreshAssetForgeRefinements() }
            }
        }
        .onChange(of: store.currentForgeAsset?.id) { _, newID in
            if newID != nil {
                Task { await store.refreshAssetForgeRefinements() }
            }
        }
    }

    private func forgeBarButton(title: String, palette p: ThemePalette, isDisabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color(rgb: p.textSecondary).opacity(isDisabled ? 0.45 : 1.0))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(rgb: p.bgSurface).opacity(0.88))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }

    private func promoteCurrentAsset() {
        let variant = store.designSystemPreviewLightMode ? "light" : "dark"
        switch store.promoteCurrentForgeAssetToDesignSystem(variant: variant) {
        case .success(let entry):
            actionNotice = ("Promoted to \(entry.relativePath) (\(variant))", false)
        case .failure(let err):
            actionNotice = (err.localizedDescription, true)
        }
    }

    private func repoExportPopover(palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Export to Linked Repo")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(rgb: p.textPrimary))
            if clonedRepos.isEmpty {
                Text("No locally cloned repositories in the active project. Clone or link a repo in Projects first.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(clonedRepos) { repo in
                    let assetDirLabel: String = {
                        guard let local = repo.localPath else { return "assets" }
                        let root = URL(fileURLWithPath: local, isDirectory: true)
                        let detected = store.detectRepoAssetDirectory(for: root)
                        let rel = detected.path.replacingOccurrences(of: root.path + "/", with: "")
                        return rel.isEmpty ? "assets" : rel
                    }()
                    Button {
                        showRepoExportPopover = false
                        switch store.exportCurrentForgeAssetToLinkedRepo(fullName: repo.fullName) {
                        case .success(let outURL):
                            actionNotice = ("Exported \(outURL.lastPathComponent) → \(repo.fullName)/\(assetDirLabel)", false)
                        case .failure(let err):
                            actionNotice = (err.localizedDescription, true)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(repo.fullName)
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(assetDirLabel)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color(rgb: p.bgElevated))
                        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .frame(width: 280)
        .background(Color(rgb: p.bgSurface))
    }

    private func emptyCanvas(palette p: ThemePalette) -> some View {
        VStack(spacing: 12) {
            BezierBrandMark(palette: p)
                .scaleEffect(1.4)
                .padding(.bottom, 4)
            Text("Ready to generate")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(rgb: p.textPrimary))
            Text("Describe a 3D object or 2D visual in the assistant below.")
                .font(.system(size: 12.5))
                .foregroundStyle(Color(rgb: p.textSecondary))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func historyPopover(palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Generated Assets")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(rgb: p.textPrimary))
                .padding(.bottom, 2)
            ForEach(store.forgeHistory.prefix(12)) { item in
                Button {
                    store.selectForgeHistoryItem(item)
                    showHistory = false
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                                .lineLimit(1)
                            Text(item.providerLabel)
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color(rgb: p.textMuted))
                        }
                        Spacer()
                        Text(item.kind == .scene3d ? "3D" : item.kind == .image ? "Picture" : "2D")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 6)
                    .background(store.currentForgeAsset?.id == item.id ? Color(rgb: p.bgElevated) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(width: 260)
        .background(Color(rgb: p.bgSurface))
    }

    private func exportAsset(_ asset: ForgeAsset) {
        let panel = NSSavePanel()
        if asset.kind == .visual2d {
            panel.allowedContentTypes = [.svg, .json]
            panel.nameFieldStringValue = "\(PathValidator.slugify(asset.title)).svg"
        } else if asset.kind == .image {
            panel.allowedContentTypes = [.png, .jpeg]
            panel.nameFieldStringValue = "\(PathValidator.slugify(asset.title)).png"
        } else {
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "\(PathValidator.slugify(asset.title)).json"
        }
        if panel.runModal() == .OK, let url = panel.url {
            try? store.exportCurrentForgeAsset(to: url)
        }
    }

    private static func wrapVisualHTML(_ content: String, palette: ThemePalette) -> String {
        let sanitized = SVGSanitizer.sanitize(content)
        return """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:;">
        <style>
        *{box-sizing:border-box;margin:0;padding:0}
        html,body{width:100%;height:100%;background:\(palette.bgCanvas.hexString);display:flex;align-items:center;justify-content:center;overflow:hidden}
        svg{width:100%;height:100%;max-width:100%;max-height:100%;object-fit:contain}
        </style>
        </head>
        <body>\(sanitized)</body>
        </html>
        """
    }
}

struct LiveAssetWebView: NSViewRepresentable {
    let html: String

    final class Coordinator {
        var lastHTML: String = ""
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = false
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.setValue(false, forKey: "drawsBackground")
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        guard context.coordinator.lastHTML != html else { return }
        context.coordinator.lastHTML = html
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
