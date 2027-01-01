import SwiftUI
import AppKit
import FerroDesignerKit

// MARK: - Self-Building Adaptive Iterative Wizard Sheet

struct AdaptiveWizardSheet: View {
    @Bindable var store: StudioStore
    let initialSession: WizardSession
    @Environment(\.dismiss) private var dismiss

    @State private var selectedOptionIDs: Set<String> = []
    @State private var controlOverrides: [String: String] = [:]
    @State private var freeformText: String = ""

    private var session: WizardSession {
        store.activeWizardSession ?? initialSession
    }

    private var currentStep: WizardStepSpec? {
        session.currentStep
    }

    private var stepDisplayNumber: Int {
        session.currentStepIndex + 1
    }

    var body: some View {
        let p = store.activePalette
        let s = session
        let step = currentStep
        let draft = s.accumulatedDraft

        VStack(alignment: .leading, spacing: 14) {
            // Pinned Header
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(s.flow.title)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        StatusTag(
                            "Step \(stepDisplayNumber)",
                            tone: Color(rgb: p.textSecondary),
                            isStatus: false,
                            cornerRadius: p.radiusSm
                        )
                    }
                    if let step {
                        Text(step.question)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                            .fixedSize(horizontal: false, vertical: true)
                        if !step.rationale.isEmpty {
                            Text(step.rationale)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                Spacer(minLength: 8)
                FerroSecondaryButton(title: "Close", palette: p) {
                    store.dismissWizard()
                    dismiss()
                }
            }

            // Prior decisions breadcrumb trail (non-interactive summary text, no badge spam)
            if !draft.summaryTrail.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("Built from:")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textMuted))
                        Text(draft.summaryTrail.joined(separator: " → "))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .lineLimit(1)
                    }
                }
            }

            Divider().overlay(Color(rgb: p.borderSubtle))

            // Dynamic Block Canvas
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if store.isAdvancingWizard {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text("Synthesizing next step from your choices…")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                        }
                        .padding(32)
                        .frame(maxWidth: .infinity, minHeight: 280, alignment: .center)
                    } else if let step {
                        ForEach(step.blocks) { block in
                            renderBlock(block, draft: draft, palette: p)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(minHeight: 420, idealHeight: 480, maxHeight: 540)

            Divider().overlay(Color(rgb: p.borderSubtle))

            // Pinned Footer (Hide Previous Step on Step 1 of N, single primary CTA)
            HStack(spacing: 10) {
                if s.currentStepIndex > 0 {
                    FerroSecondaryButton(title: "Previous Step", palette: p, isDisabled: store.isAdvancingWizard) {
                        store.wizardGoBack()
                        syncInputsFromStep()
                    }
                }
                if let step, !step.modelLabel.isEmpty {
                    Text(step.modelLabel)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .lineLimit(1)
                }
                Spacer()
                if let step, step.canApply {
                    FerroPrimaryButton(
                        title: step.primaryActionLabel.isEmpty ? "Apply Changes" : step.primaryActionLabel,
                        palette: p,
                        isDisabled: store.isAdvancingWizard
                    ) {
                        store.applyActiveWizard()
                        dismiss()
                    }
                } else {
                    FerroPrimaryButton(
                        title: store.isAdvancingWizard ? "Thinking…" : "Next Step",
                        palette: p,
                        isDisabled: store.isAdvancingWizard,
                        isLoading: store.isAdvancingWizard
                    ) {
                        Task {
                            let selection = WizardStepSelection(
                                selectedOptionIds: Array(selectedOptionIDs).sorted(),
                                controlOverrides: controlOverrides,
                                freeformText: freeformText.trimmingCharacters(in: .whitespacesAndNewlines)
                            )
                            await store.advanceWizard(selection: selection)
                            syncInputsFromStep()
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 820)
        .background(Color(rgb: p.bgSurface))
        .onAppear { syncInputsFromStep() }
        .onChange(of: session.currentStepIndex) { _, _ in syncInputsFromStep() }
    }

    private func syncInputsFromStep() {
        selectedOptionIDs.removeAll()
        controlOverrides.removeAll()
        freeformText = ""
        guard let step = currentStep else { return }
        for block in step.blocks {
            if case .adaptiveControls(_, let controls) = block {
                for ctrl in controls {
                    controlOverrides[ctrl.key] = ctrl.value
                }
            }
        }
    }

    @MainActor
    @ViewBuilder
    private func renderBlock(_ block: WizardBlock, draft: WizardAccumulatedDraft, palette p: ThemePalette) -> some View {
        switch block {
        case .visualOptions(_, let promptLabel, let multiSelect, let options):
            VStack(alignment: .leading, spacing: 8) {
                if !promptLabel.isEmpty {
                    Text(promptLabel)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                let colCount = options.count == 3 ? 3 : 2
                let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: max(1, min(colCount, max(1, options.count))))
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(options) { opt in
                        visualOptionCard(opt, multiSelect: multiSelect, palette: p)
                    }
                }
            }

        case .adaptiveControls(_, let controls):
            VStack(alignment: .leading, spacing: 10) {
                ForEach(controls) { ctrl in
                    renderControl(ctrl, palette: p)
                }
            }
            .padding(14)
            .background(Color(rgb: p.bgCanvas))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))

        case .liveSpecimen(_, let kind):
            renderSpecimen(kind, draft: draft, palette: p)

        case .freeformSteer(_, let label, let placeholder):
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                TextField(String(placeholder.prefix(40)), text: $freeformText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
            }
        }
    }

    @MainActor
    private func visualOptionCard(_ opt: WizardVisualOption, multiSelect: Bool, palette p: ThemePalette) -> some View {
        let isSelected = selectedOptionIDs.contains(opt.id)

        return Button {
            if multiSelect {
                if isSelected { selectedOptionIDs.remove(opt.id) }
                else { selectedOptionIDs.insert(opt.id) }
            } else {
                selectedOptionIDs = [opt.id]
            }
            // Live-apply color seed / radius previews into current draft
            if let brand = opt.stateDelta.brandHex {
                store.updateWizardControl(key: "brandHex", value: brand)
            }
            if let radius = opt.stateDelta.radiusPx {
                store.updateWizardControl(key: "radiusPx", value: String(Int(radius)))
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    if multiSelect {
                        StudioSquareCheckbox(
                            isChecked: isSelected,
                            accent: Color(rgb: p.accent),
                            onAccent: Color(rgb: p.accentFg),
                            border: Color(rgb: p.borderStrong),
                            surface: Color(rgb: p.bgCanvas),
                            radius: p.radiusSm
                        )
                        .padding(.top, 2)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(opt.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                            .lineLimit(1)
                        if !opt.subtitle.isEmpty {
                            Text(opt.subtitle)
                                .font(.system(size: 11))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .fixedSize(horizontal: false, vertical: true)
                                .lineLimit(3)
                        }
                    }
                    Spacer(minLength: 0)
                }

                if let svg = opt.emblemSVG, !svg.isEmpty,
                   let data = svg.data(using: .utf8),
                   let img = NSImage(data: data) {
                    ZStack {
                        RoundedRectangle(cornerRadius: max(2, p.radiusSm))
                            .fill(Color(rgb: p.bgCanvas))
                            .overlay(RoundedRectangle(cornerRadius: max(2, p.radiusSm)).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .padding(8)
                    }
                    .frame(height: 52)
                }

                if !opt.swatches.isEmpty {
                    HStack(spacing: 3) {
                        ForEach(Array(opt.swatches.prefix(6).enumerated()), id: \.offset) { _, hex in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color(rgb: PaletteRGB(hex: hex)))
                                .frame(height: 16)
                                .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 0.7))
                        }
                    }
                }

                if let preview = opt.previewText, !preview.isEmpty {
                    Text(preview)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .lineLimit(2)
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(rgb: p.bgSurface))
                        .clipShape(RoundedRectangle(cornerRadius: max(2, p.radiusSm)))
                }

                if !opt.metrics.isEmpty {
                    HStack(spacing: 10) {
                        ForEach(Array(opt.metrics.prefix(2).enumerated()), id: \.offset) { _, m in
                            Text(m)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                                .lineLimit(1)
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(rgb: isSelected ? p.bgElevated : p.bgCanvas))
            .overlay(
                RoundedRectangle(cornerRadius: p.radiusSm + 2)
                    .stroke(isSelected ? Color(rgb: p.accent) : Color(rgb: p.borderSubtle), lineWidth: isSelected ? 2 : 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
        }
        .buttonStyle(.plain)
    }

    @MainActor
    @ViewBuilder
    private func renderControl(_ ctrl: WizardControlSpec, palette p: ThemePalette) -> some View {
        let currentVal = controlOverrides[ctrl.key] ?? ctrl.value
        switch ctrl.kind {
        case .slider:
            let minV = ctrl.minValue ?? 0
            let maxV = ctrl.maxValue ?? 100
            let stepV = ctrl.step ?? 1
            let num = Double(currentVal) ?? minV
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(ctrl.label)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Spacer()
                    Text("\(Int(round(num)))\(ctrl.unit)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                Slider(
                    value: Binding(
                        get: { min(maxV, max(minV, num)) },
                        set: { newV in
                            let str = String(format: stepV < 1 ? "%.2f" : "%.0f", newV)
                            controlOverrides[ctrl.key] = str
                            store.updateWizardControl(key: ctrl.key, value: str)
                        }
                    ),
                    in: minV...maxV,
                    step: stepV
                )
            }

        case .segmented:
            HStack {
                Text(ctrl.label)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                Spacer()
                Picker(ctrl.label, selection: Binding(
                    get: { currentVal },
                    set: { newV in
                        controlOverrides[ctrl.key] = newV
                        store.updateWizardControl(key: ctrl.key, value: newV)
                    }
                )) {
                    ForEach(ctrl.options, id: \.self) { opt in
                        Text(opt.capitalized).tag(opt)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 280)
            }

        case .toggle:
            StudioSwitchRow(
                label: ctrl.label,
                detail: "",
                isOn: Binding(
                    get: { currentVal == "true" || currentVal == "1" },
                    set: { newV in
                        let str = newV ? "true" : "false"
                        controlOverrides[ctrl.key] = str
                        store.updateWizardControl(key: ctrl.key, value: str)
                    }
                ),
                palette: p
            )

        case .colorSeed:
            HStack(spacing: 10) {
                Text(ctrl.label)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                Spacer()
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(rgb: PaletteRGB(hex: currentVal.hasPrefix("#") ? currentVal : "#347cff")))
                    .frame(width: 22, height: 22)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(rgb: p.borderStrong), lineWidth: 1))
                TextField("#347cff", text: Binding(
                    get: { currentVal },
                    set: { newV in
                        controlOverrides[ctrl.key] = newV
                        if newV.hasPrefix("#") && (newV.count == 7 || newV.count == 4) {
                            store.updateWizardControl(key: ctrl.key, value: newV)
                        }
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .frame(width: 108)
            }
        }
    }

    @MainActor
    @ViewBuilder
    private func renderSpecimen(_ kind: WizardSpecimenKind, draft: WizardAccumulatedDraft, palette p: ThemePalette) -> some View {
        let ds = draft.designSystem ?? store.activeDesignSystem
        VStack(alignment: .leading, spacing: 8) {
            Text(specimenTitle(for: kind))
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color(rgb: p.textMuted))

            switch kind {
            case .designSystemTwin:
                if let ds {
                    HStack(spacing: 10) {
                        twinCard(label: "Dark", ds: ds, lightMode: false, chrome: p)
                        twinCard(label: "Light", ds: ds, lightMode: true, chrome: p)
                    }
                }
            case .componentMatrix:
                if let ds {
                    let tokens = ResolvedDesignTokens(system: ds, fallback: p, lightMode: store.designSystemPreviewLightMode)
                    let btnSpec = ComponentSpec(name: "Button", tierLabel: "atom", states: [], collapsePx: 260, roleContract: "button", group: "Actions", ferroUIControlId: "UiButton")
                    FerroUIDynamicControl(controlId: "UiButton", spec: btnSpec, tokens: tokens) { _ in }
                        .padding(12)
                        .background(tokens.canvas)
                        .overlay(RoundedRectangle(cornerRadius: max(2, tokens.radiusPanel)).stroke(tokens.border, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: max(2, tokens.radiusPanel)))
                }
            case .oklchClusters:
                if let ds {
                    let colors = ds.tokens.filter { $0.dtcgType == "color" }.prefix(8)
                    HStack(spacing: 4) {
                        ForEach(Array(colors)) { tok in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color(rgb: PaletteRGB(hex: ds.resolvedColorHex(named: tok.name, lightMode: store.designSystemPreviewLightMode, fallback: tok.value))))
                                .frame(height: 28)
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(rgb: p.borderSubtle), lineWidth: 0.7))
                        }
                    }
                }
            case .migrationDiff:
                ScrollView(.horizontal) {
                    Text(draft.migrationPatch?.diffPreview ?? "No migration diff queued.")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .background(Color(rgb: p.bgCanvas))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            case .chartColorblind:
                if let ds {
                    HStack(spacing: 4) {
                        ForEach(Array(ds.dataViz.categoricalHexes.prefix(8).enumerated()), id: \.offset) { _, hex in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color(rgb: PaletteRGB(hex: hex)))
                                .frame(height: 28)
                        }
                    }
                }
            case .motionSpring:
                if let ds, let spring = ds.motionStudio.springs.first {
                    let samples = MotionStudioService.sampleSpring(stiffness: spring.stiffness, damping: spring.damping, mass: spring.mass, steps: 32)
                    Canvas { ctx, size in
                        var path = Path()
                        for (i, pt) in samples.enumerated() {
                            let x = 8 + CGFloat(i) / CGFloat(max(1, samples.count - 1)) * max(1, size.width - 16)
                            let clamped = min(1.35, max(-0.1, pt.value))
                            let y = 8 + (size.height - 16) - CGFloat(clamped / 1.35) * (size.height - 16)
                            if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
                        }
                        ctx.stroke(path, with: .color(Color(rgb: p.accent)), lineWidth: 2)
                    }
                    .frame(height: 64)
                    .background(Color(rgb: p.bgCanvas))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                }
            case .svgEmblem:
                if let svg = draft.emblemSVG, let data = svg.data(using: .utf8), let img = NSImage(data: data) {
                    ZStack {
                        RoundedRectangle(cornerRadius: p.radiusSm + 2).fill(Color(rgb: p.bgCanvas))
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).padding(10)
                    }
                    .frame(height: 84)
                }
            case .repoList:
                Text(draft.repoFullNames.isEmpty ? "No repositories selected yet." : draft.repoFullNames.joined(separator: " · "))
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textSecondary))
            case .releaseSummary:
                Text("Target release: \(draft.releaseVersion ?? ds?.version ?? "next")")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textPrimary))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(rgb: p.bgCanvas))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
    }

    @MainActor
    private func twinCard(label: String, ds: DesignSystemModel, lightMode: Bool, chrome: ThemePalette) -> some View {
        let t = ResolvedDesignTokens(system: ds, fallback: chrome, lightMode: lightMode)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(t.textPrimary)
                Spacer()
                Text("Text \(ContrastLevel.ratioText(t.textContrastRatio))")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(t.textSecondary)
            }
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: max(2, t.radiusControl))
                    .fill(t.accent)
                    .frame(width: 58, height: 22)
                    .overlay {
                        Text("Action").font(.system(size: 10, weight: .semibold)).foregroundStyle(t.onAccent)
                    }
                RoundedRectangle(cornerRadius: max(2, t.radiusControl))
                    .fill(t.surface)
                    .frame(width: 58, height: 22)
                    .overlay(RoundedRectangle(cornerRadius: max(2, t.radiusControl)).stroke(t.border, lineWidth: 1))
                Spacer()
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(t.canvas)
        .overlay(RoundedRectangle(cornerRadius: max(2, t.radiusPanel)).stroke(t.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: max(2, t.radiusPanel)))
    }

    private func specimenTitle(for kind: WizardSpecimenKind) -> String {
        switch kind {
        case .designSystemTwin: return "LIVE THEME TWIN PREVIEW"
        case .componentMatrix: return "LIVE CONTROL PREVIEW"
        case .oklchClusters: return "COLOR SCALE PREVIEW"
        case .migrationDiff: return "MIGRATION DIFF PREVIEW"
        case .chartColorblind: return "DATAVIZ PALETTE PREVIEW"
        case .motionSpring: return "SPRING CURVE PREVIEW"
        case .svgEmblem: return "EMBLEM PREVIEW"
        case .repoList: return "SELECTED REPOSITORIES"
        case .releaseSummary: return "RELEASE PREVIEW"
        }
    }
}
