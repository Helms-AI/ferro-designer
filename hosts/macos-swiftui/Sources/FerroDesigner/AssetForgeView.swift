import SwiftUI
import SceneKit
import WebKit
import AppKit
import UniformTypeIdentifiers
import FerroDesignerKit

/// What the pictures of the pass filmstrip are drawn from. They are drawn again when it changes.
private struct PassPictureSubject: Equatable {
    /// What stands on the stage.
    var stage: ForgeStageKey
    /// The asset on show when it is a 3D scene, with its control values. Nil while a draft is on show.
    var asset: ForgeAsset?
    /// The stage that arrives in the draft on show. Each stage before it is complete and gets its picture.
    var arriving: ForgePass?
    var ink: ForgeSceneInk
}

/// The small pictures of the passes of what stands on the stage.
private struct PassPictures {
    /// What stood on the stage when they were drawn. Pictures of something else are not shown.
    let stage: ForgeStageKey
    /// The generated scene of the asset they show. Nil for the pictures of a draft.
    let generated: ForgeSceneSpec?
    let byPass: [ForgePass: CGImage]
}

/// How much a cell of the pass filmstrip shows. A narrower stage takes a smaller form.
private enum PassCellForm: CaseIterable {
    /// The picture, the version and the name of the pass.
    case named
    /// The picture with the version beside it.
    case brief
    /// A smaller picture with the version under it.
    case small

    /// The size of a picture in the two larger forms. The pictures are drawn at this size.
    static let fullPictureSize = CGSize(width: 64, height: 40)

    var pictureSize: CGSize {
        self == .small ? CGSize(width: 48, height: 30) : Self.fullPictureSize
    }
}

struct AssetForgeView: View {
    @Bindable var store: StudioStore
    @State private var showHistory = false
    @State private var showRepoExportPopover = false
    @State private var showExportPopover = false
    @State private var actionNotice: (message: String, isError: Bool)? = nil
    @State private var passPictures: PassPictures?
    @State private var passSnapshotter: ForgeSceneSnapshotter?
    /// True on a machine with no graphics device: the filmstrip then shows no picture slot.
    @State private var cannotDrawPassPictures = false

    private var clonedRepos: [LinkedRepo] {
        (store.activeProject?.repos ?? []).filter { !($0.localPath ?? "").isEmpty }
    }

    var body: some View {
        let p = store.activePalette
        let shown = store.shownForgeScene
        let isDrafting = store.isShowingForgeDraft
        let pictured = PassPictureSubject(
            stage: store.forgeStageKey,
            asset: shown != nil && !isDrafting ? store.currentForgeAsset : nil,
            arriving: isDrafting ? store.forgeDraft?.stage : nil,
            ink: ForgeSceneInk(palette: p)
        )

        VStack(spacing: 0) {
            stage(palette: p)
            if let shown {
                passStrip(palette: p)
                viewportBar(palette: p)
                // While a draft is on show, the bar is laid out for the draft: it then tells how far the answer is.
                if let generated = isDrafting ? shown : store.currentForgeAsset?.scene3d {
                    tuningBar(generated: generated, palette: p)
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
        .task(id: pictured) { await drawPassPictures(of: pictured) }
    }

    // MARK: - The pass filmstrip

    /// Draws the pictures of the filmstrip.
    ///
    /// For an asset that is all four, once the asset has rested for a moment: a slider changes the
    /// asset many times a second, and each picture is a drawing of the whole scene.
    /// For a draft it is the picture of each stage that is complete, drawn once when the next stage begins.
    private func drawPassPictures(of subject: PassPictureSubject) async {
        guard !cannotDrawPassPictures else { return }
        var scenes: [ForgePass: ForgeSceneSpec] = [:]
        var drawn: [ForgePass: CGImage] = [:]
        if let asset = subject.asset, asset.scene3d != nil {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            for pass in ForgePass.allCases { scenes[pass] = asset.scene(at: pass) }
        } else if let arriving = subject.arriving, let draft = store.forgeDraft?.wholeScene {
            // A stage that already has its picture keeps it.
            if let earlier = passPictures, earlier.stage == subject.stage { drawn = earlier.byPass }
            for pass in ForgePass.allCases where pass < arriving && drawn[pass] == nil { scenes[pass] = draft.at(pass) }
        }
        guard !scenes.isEmpty else { return }
        let snapshotter = passSnapshotter ?? ForgeSceneSnapshotter(ink: subject.ink)
        guard let snapshotter else {
            cannotDrawPassPictures = true
            return
        }
        passSnapshotter = snapshotter
        snapshotter.apply(ink: subject.ink)
        for (pass, scene) in scenes {
            drawn[pass] = snapshotter.picture(of: scene, size: PassCellForm.fullPictureSize, scale: 2)
        }
        passPictures = PassPictures(stage: subject.stage, generated: subject.asset?.scene3d, byPass: drawn)
    }

    /// The picture of a pass, when one is drawn for what stands on the stage now.
    private func picture(of pass: ForgePass) -> CGImage? {
        guard let pictures = passPictures, pictures.stage == store.forgeStageKey else { return nil }
        if store.isShowingForgeDraft {
            // Only a stage that is complete has a picture.
            guard let arriving = store.forgeDraft?.stage, pass < arriving else { return nil }
            return pictures.byPass[pass]
        }
        // An asset that took the place of its draft keeps the draft's pictures until its own are drawn.
        guard pictures.generated == nil || pictures.generated == store.currentForgeAsset?.scene3d else { return nil }
        return pictures.byPass[pass]
    }

    /// The four passes of the 3D asset on show, each with a small picture. A press shows the asset
    /// at that pass. Docked under the viewer, so it covers none of the asset.
    ///
    /// While the answer for an asset arrives, the strip marks the stage that arrives. The passes
    /// cannot be chosen then: the viewer follows the answer.
    private func passStrip(palette p: ThemePalette) -> some View {
        ViewThatFits(in: .horizontal) {
            passCells(.named, palette: p)
            passCells(.brief, palette: p)
            passCells(.small, palette: p)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(rgb: p.bgSurface))
        .overlay(alignment: .top) {
            Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
        }
    }

    private func passCells(_ form: PassCellForm, palette p: ThemePalette) -> some View {
        HStack(spacing: form == .named ? 18 : 12) {
            ForEach(ForgePass.allCases) { pass in
                passCell(pass, form: form, palette: p)
            }
        }
    }

    private func passCell(_ pass: ForgePass, form: PassCellForm, palette p: ThemePalette) -> some View {
        let isDrafting = store.isShowingForgeDraft
        let onShow = store.forgePassOnShow
        let isChosen = onShow == pass
        let version = Text(pass.version)
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(Color(rgb: isChosen ? p.accentText : p.textMuted))
        return Button {
            store.forgeViewport.pass = pass
        } label: {
            Group {
                switch form {
                case .named:
                    HStack(spacing: 8) {
                        passPicture(pass, size: form.pictureSize, isChosen: isChosen, palette: p)
                        VStack(alignment: .leading, spacing: 2) {
                            version
                            Text(pass.title)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Color(rgb: isChosen ? p.textPrimary : p.textSecondary))
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                case .brief:
                    HStack(spacing: 6) {
                        passPicture(pass, size: form.pictureSize, isChosen: isChosen, palette: p)
                        version
                    }
                case .small:
                    VStack(spacing: 3) {
                        passPicture(pass, size: form.pictureSize, isChosen: isChosen, palette: p)
                        version
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDrafting)
        // A stage the answer has not reached yet stands back.
        .opacity(isDrafting && pass > onShow ? 0.45 : 1)
        .accessibilityLabel("\(pass.version) \(pass.title)")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .help(isDrafting ? "The passes can be chosen once the asset is complete." : pass.summary)
    }

    /// The picture of the asset at a pass. Until it is drawn, its place shows the viewer's backdrop.
    /// A machine that cannot draw pictures gets no place for one.
    @ViewBuilder
    private func passPicture(_ pass: ForgePass, size: CGSize, isChosen: Bool, palette p: ThemePalette) -> some View {
        if !cannotDrawPassPictures {
            let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
            let current = picture(of: pass)
            ZStack {
                Color(rgb: p.bgCanvas)
                if let current {
                    Image(decorative: current, scale: 2).resizable()
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color(rgb: isChosen ? p.accent : p.borderSubtle), lineWidth: isChosen ? 1.5 : 1))
        }
    }

    /// View mode, camera and turntable of the 3D viewport. Docked under it, so it covers none of the asset.
    private func viewportBar(palette p: ThemePalette) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) {
                viewModeChoice(palette: p)
                Spacer(minLength: 12)
                cameraControls(palette: p)
            }
            VStack(alignment: .leading, spacing: 8) {
                viewModeChoice(palette: p)
                cameraControls(palette: p)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(rgb: p.bgSurface))
        .overlay(alignment: .top) {
            Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
        }
    }

    private func viewportBarLabel(_ text: String, palette p: ThemePalette) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(Color(rgb: p.textMuted))
    }

    private func viewModeChoice(palette p: ThemePalette) -> some View {
        HStack(spacing: 8) {
            viewportBarLabel("View", palette: p)
            Picker("View mode", selection: $store.forgeViewport.viewMode) {
                ForEach(ForgeViewMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            // Its own width, not a set one. A picture of the filmstrip that is drawn while the screen
            // opens leaves the choice at its own width, and a narrower place then lets it run over the label.
            .fixedSize()
        }
    }

    private func cameraControls(palette p: ThemePalette) -> some View {
        HStack(spacing: 8) {
            viewportBarLabel("Camera", palette: p)
            ForEach(ForgeCameraPreset.allCases) { preset in
                FerroSecondaryButton(title: preset.label, palette: p) {
                    store.chooseForgeCamera(preset)
                }
            }
            // The label is its own text: a switch that shows its label has none for VoiceOver.
            Text("Turntable")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(rgb: p.textSecondary))
                .padding(.leading, 10)
            Toggle("Turntable", isOn: $store.forgeViewport.turntable)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }

    /// The four controls of the 3D asset, and the way back to the asset as generated.
    /// All four in a row where the stage has the width, two to a row in a narrower stage, and one to a row in the narrowest.
    ///
    /// The controls act on the asset itself, which the last pass shows. At a pass before it the bar
    /// keeps its height and says so in their place, so that the viewer does not jump from pass to pass.
    /// It also says there what a follow-up prompt keeps of the asset when it starts from that pass.
    /// While the answer for an asset arrives, the bar keeps its height too, and tells how far the answer is.
    private func tuningBar(generated: ForgeSceneSpec, palette p: ThemePalette) -> some View {
        let controls = ViewThatFits(in: .horizontal) {
            tuningRows(of: 4, generated: generated, palette: p)
            tuningRows(of: 2, generated: generated, palette: p)
            tuningRows(of: 1, generated: generated, palette: p)
        }
        return Group {
            if store.isShowingForgeDraft {
                controls.hidden().accessibilityHidden(true).overlay(alignment: .leading) {
                    draftProgress(palette: p)
                }
            } else if store.forgeViewport.pass == .binding {
                controls
            } else {
                // Hidden only here: a modifier that un-hides would also bring back the names that the sliders say themselves.
                controls.hidden().accessibilityHidden(true).overlay(alignment: .leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("The controls change the asset itself. Choose \(ForgePass.binding.version) to use them.")
                        if let followUp = store.forgeFollowUpLine {
                            Text(followUp)
                        }
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    // The lines wrap in a narrow stage, where the controls they stand in for take more rows.
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(rgb: p.bgSurface))
        .overlay(alignment: .top) {
            Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
        }
    }

    /// How far the answer for the asset on the stage is, and the way to stop it.
    /// It stands where the controls will be, under the viewer: the asset that is built stays free.
    private func draftProgress(palette p: ThemePalette) -> some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            Text(store.forgeProgressLine ?? "Generating…")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color(rgb: p.textSecondary))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            FerroSecondaryButton(title: "Cancel", palette: p) {
                store.cancelForge()
            }
        }
    }

    /// The controls, `count` to a row. Reset ends the last row. The rows above it keep its place free,
    /// so that the controls stand in columns.
    private func tuningRows(of count: Int, generated: ForgeSceneSpec, palette p: ThemePalette) -> some View {
        let controls = ForgeTuningControl.allCases
        let starts = Array(stride(from: 0, to: controls.count, by: count))
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(starts, id: \.self) { start in
                HStack(alignment: .top, spacing: 18) {
                    ForEach(controls[start..<min(start + count, controls.count)]) { control in
                        tuningControl(control, blocked: generated.reasonNotTunable(control), palette: p)
                    }
                    // The controls take the width first. What they leave moves Reset to the end of the row.
                    Spacer(minLength: 0).layoutPriority(-1)
                    if start == starts.last {
                        tuningReset(palette: p)
                    } else {
                        tuningReset(palette: p).hidden().accessibilityHidden(true)
                    }
                }
            }
        }
    }

    private func tuningReset(palette p: ThemePalette) -> some View {
        FerroSecondaryButton(title: "Reset", palette: p, isDisabled: store.forgeTuning.isNeutral) {
            store.resetForgeTuning()
        }
        .help(store.forgeTuning.isNeutral ? "Every control is as generated." : "Return every control to the asset as generated.")
    }

    /// One control: its name, its value and a slider. A control with nothing to act on in this asset
    /// shows the reason where its slider would be.
    private func tuningControl(_ control: ForgeTuningControl, blocked: String?, palette p: ThemePalette) -> some View {
        let value = Binding(
            get: { store.forgeTuning[control] },
            set: { store.tuneForgeScene(control, to: $0) }
        )
        return Group {
            if let blocked {
                VStack(alignment: .leading, spacing: 4) {
                    tuningName(control, value: nil, palette: p)
                    Text(blocked)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .lineLimit(1)
                        .frame(minHeight: Self.tuningSliderHeight, alignment: .leading)
                }
                // VoiceOver reads a control with no slider as one line: its name with its reason.
                .accessibilityElement(children: .combine)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    // The slider says the name and the value itself. VoiceOver must not read them twice.
                    tuningName(control, value: control.valueLabel(value.wrappedValue), palette: p)
                        .accessibilityHidden(true)
                    // The name is its own text above: a slider that shows its label has none for VoiceOver.
                    Slider(value: value, in: control.range) {
                        Text(control.label)
                    } onEditingChanged: { isSliding in
                        // A drag is written once, at its end. A change without a drag is written by the store.
                        if isSliding { store.beginForgeTuningSlide() } else { store.saveForgeTuning() }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .accessibilityValue(control.valueLabel(value.wrappedValue))
                    .frame(minHeight: Self.tuningSliderHeight)
                }
            }
        }
        // Wide enough for the longest name with its value, and for the longest reason.
        .frame(minWidth: 148, idealWidth: 148, maxWidth: 240)
    }

    /// The name of a control, and its value at the end of the line when it has one.
    private func tuningName(_ control: ForgeTuningControl, value: String?, palette p: ThemePalette) -> some View {
        HStack(spacing: 6) {
            Text(control.label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color(rgb: value == nil ? p.textMuted : p.textSecondary))
            Spacer(minLength: 6)
            if let value {
                Text(value)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Color(rgb: p.textMuted))
            }
        }
        .lineLimit(1)
    }

    /// A reason takes the height of a slider, so that a row of controls keeps one height.
    private static let tuningSliderHeight: CGFloat = 16

    private func stage(palette p: ThemePalette) -> some View {
        ZStack {
            // Pure full-bleed interactive viewer. A 3D scene is an asset, or the draft of one whose answer arrives.
            if let spec = store.shownForgeScene {
                ForgeSceneViewport(stageKey: store.forgeStageKey, spec: spec, palette: p, viewport: store.forgeViewport)
            } else if let asset = store.currentForgeAsset {
                if asset.kind == .visual2d, let svg = asset.svgOrHtml {
                    LiveAssetWebView(html: Self.wrapVisualHTML(svg, palette: p))
                } else if let file = store.forgeImageURL(asset), let picture = NSImage(contentsOf: file) {
                    Image(nsImage: picture)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel(asset.title)
                } else {
                    Color(rgb: p.bgCanvas)
                }
            } else {
                emptyCanvas(palette: p)
            }

            // Minimal top chrome: quiet conditioning caption on left, compact action strip on right
            VStack {
                actionStrip(palette: p)
                    .padding(14)
                Spacer()
            }

            // Subtle progress + cancel pill while an asset is generated or a picture is made. Once a draft
            // is on show, the bar under the viewer tells the progress of the asset and has Cancel, so that
            // nothing of it lies over the asset that is built.
            let waitsForFirstPart = store.isForging && !store.isShowingForgeDraft
            if waitsForFirstPart || store.forgeImagesInProgress > 0 {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text(waitsForFirstPart
                         ? (store.forgeProgressLine ?? "Generating…")
                         : "Making \(store.forgeImagesInProgress == 1 ? "a picture" : "\(store.forgeImagesInProgress) pictures")…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    if waitsForFirstPart {
                        Button("Cancel") {
                            store.cancelForge()
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.accentText))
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
                    // A narrow stage moves a whole chip to the next row.
                    WrappingRow(spacing: 8, lineSpacing: 8, alignment: .center) {
                        ForEach(store.assetForgeRefinements.prefix(3)) { chip in
                            forgeBarButton(title: chip.label, palette: p) {
                                switch chip.actionKind {
                                case .regenerate:
                                    let combined = [store.activeForgePrompt, chip.promptDelta].filter { !$0.isEmpty }.joined(separator: " — ")
                                    store.generateForgeAsset(prompt: combined)
                                case .promote:
                                    promoteCurrentAsset()
                                case .export:
                                    if let asset = store.currentForgeAsset { startExport(of: asset) }
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The caption and the asset's actions over the viewer. They share one row when it fits.
    /// Otherwise the caption sits above, and the actions take as many rows as they need.
    private func actionStrip(palette p: ThemePalette) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 8) {
                conditioningCaption(palette: p)
                Spacer(minLength: 8)
                HStack(spacing: 8) { stageActions(palette: p) }
            }
            VStack(alignment: .leading, spacing: 8) {
                conditioningCaption(palette: p)
                WrappingRow(spacing: 8, lineSpacing: 8, alignment: .trailing) { stageActions(palette: p) }
            }
        }
    }

    @ViewBuilder
    private func conditioningCaption(palette p: ThemePalette) -> some View {
        if let ds = store.activeDesignSystem {
            Text("Conditioned on \(ds.name) · \(store.designSystemPreviewLightMode ? "Light" : "Dark")")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color(rgb: p.textSecondary))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(rgb: p.bgCanvas).opacity(0.78))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
        }
    }

    /// Why the actions of an asset wait while the draft of the next asset is on show.
    private static let draftReason = "Available once the new asset is complete."

    /// What a person can do with the asset on the stage, and the way to the older assets.
    ///
    /// While the draft of a new asset is on show, the actions wait: they act on the asset before it,
    /// which the stage no longer shows.
    @ViewBuilder
    private func stageActions(palette p: ThemePalette) -> some View {
        let isDrafting = store.isShowingForgeDraft
        if !store.forgeHistory.isEmpty {
            forgeBarButton(title: "History (\(store.forgeHistory.count))", palette: p, isDisabled: isDrafting) {
                showHistory.toggle()
            }
            .help(isDrafting ? Self.draftReason : "")
            .popover(isPresented: $showHistory) {
                historyPopover(palette: p)
            }
        }
        if let asset = store.currentForgeAsset {
            forgeBarButton(title: "Refine…", palette: p, isDisabled: isDrafting) {
                Task {
                    _ = await store.startWizard(
                        flow: .refineAssetForge,
                        goal: "Refine \(asset.title) to align with \(store.activeDesignSystem?.name ?? "the active system")"
                    )
                }
            }
            .help(isDrafting ? Self.draftReason : "")
            forgeBarButton(
                title: "Promote to System",
                palette: p,
                isDisabled: isDrafting || store.activeDesignSystem == nil
            ) {
                promoteCurrentAsset()
            }
            .help(isDrafting ? Self.draftReason
                  : store.activeDesignSystem == nil
                  ? "Select or create a design system first."
                  : "Save this asset into the active design system's assets/ folder.")

            forgeBarButton(title: "Export to Repo…", palette: p, isDisabled: isDrafting) {
                showRepoExportPopover.toggle()
            }
            .help(isDrafting ? Self.draftReason : "")
            .popover(isPresented: $showRepoExportPopover) {
                repoExportPopover(palette: p)
            }

            forgeBarButton(title: "Export…", palette: p, isDisabled: isDrafting) {
                startExport(of: asset)
            }
            .help(isDrafting ? Self.draftReason : "")
            .popover(isPresented: $showExportPopover) {
                exportPopover(for: asset, palette: p)
            }
        }
    }

    /// A small button on the stage. Its title stays on one line at its full width.
    private func forgeBarButton(title: String, palette p: ThemePalette, isDisabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
                .fixedSize()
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

    /// Starts an export from the screen. An asset with more than one format gets the choice first.
    private func startExport(of asset: ForgeAsset) {
        let formats = ForgeExportFormat.formats(for: asset)
        if formats.count > 1 {
            showExportPopover.toggle()
        } else if let only = formats.first {
            export(asset, as: only)
        }
    }

    /// The formats the asset can be saved as, each with what it is for.
    private func exportPopover(for asset: ForgeAsset, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Export As")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(rgb: p.textPrimary))
            ForEach(ForgeExportFormat.formats(for: asset), id: \.self) { format in
                Button {
                    showExportPopover = false
                    // The save panel opens once the list has closed.
                    DispatchQueue.main.async { export(asset, as: format) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(format.title)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text(format.use)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color(rgb: p.bgElevated))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(format.title): \(format.use)")
            }
        }
        .padding(12)
        .frame(width: 280)
        .background(Color(rgb: p.bgSurface))
    }

    /// Asks where to save the asset as `format`, writes the file and says on the stage how it went.
    private func export(_ asset: ForgeAsset, as format: ForgeExportFormat) {
        let panel = NSSavePanel()
        if let type = UTType(filenameExtension: format.rawValue) { panel.allowedContentTypes = [type] }
        panel.nameFieldStringValue = format.fileName(for: asset)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.exportCurrentForgeAsset(to: url)
            actionNotice = ("Exported \(url.lastPathComponent)", false)
        } catch {
            actionNotice = (error.localizedDescription, true)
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

/// Shows a 3D asset. The scene comes from `ForgeSceneRig`; this view adds the drag to orbit
/// and follows the viewport state.
private struct ForgeSceneViewport: NSViewRepresentable {
    /// What stands on the stage. The camera is placed anew when it changes, and not while a draft grows
    /// or when the finished asset takes the draft's place.
    let stageKey: ForgeStageKey
    let spec: ForgeSceneSpec
    let palette: ThemePalette
    let viewport: ForgeViewportState

    @MainActor
    final class Coordinator {
        let rig: ForgeSceneRig
        var shown: (spec: ForgeSceneSpec, viewMode: ForgeViewMode)?
        var placed: (stageKey: ForgeStageKey, cameraChoices: Int)?

        init(ink: ForgeSceneInk) {
            rig = ForgeSceneRig(ink: ink)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(ink: ForgeSceneInk(palette: palette)) }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = context.coordinator.rig.scene
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        view.pointOfView = context.coordinator.rig.cameraNode
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        let coord = context.coordinator
        let rig = coord.rig
        rig.apply(ink: ForgeSceneInk(palette: palette))

        if coord.shown?.spec != spec || coord.shown?.viewMode != viewport.viewMode {
            rig.show(spec, viewMode: viewport.viewMode)
            coord.shown = (spec, viewport.viewMode)
        }
        if coord.placed?.stageKey != stageKey || coord.placed?.cameraChoices != viewport.cameraChoices {
            rig.place(spec.cameraPlacement(viewport.camera))
            // A drag may have left the view looking through a camera of its own.
            view.pointOfView = rig.cameraNode
            coord.placed = (stageKey, viewport.cameraChoices)
        }
        rig.setTurntable(viewport.turntable)
    }
}
