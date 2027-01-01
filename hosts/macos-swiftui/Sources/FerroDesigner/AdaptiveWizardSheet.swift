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

    private var stepOptions: [WizardVisualOption] {
        (currentStep?.blocks ?? []).flatMap { block -> [WizardVisualOption] in
            if case .visualOptions(_, _, _, let options) = block { return options }
            return []
        }
    }

    /// The system a preview shows. A refinement shows its chosen direction before the step is answered;
    /// the session takes the direction when the step is.
    private func shownSystem(_ draft: WizardAccumulatedDraft) -> DesignSystemModel? {
        let base = draft.designSystem ?? store.activeDesignSystem
        guard let base, let refinement = session.craftDomain?.refinement else { return base }
        let chosen = stepOptions.first { opt in selectedOptionIDs.contains(opt.id) && opt.stateDelta.domainValues != nil }
        guard let values = chosen?.stateDelta.domainValues else { return base }
        return refinement.applying(values, to: base)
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
                        Text(s.title)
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
                    renderControl(ctrl, choicesAsMenus: controls.showsChoicesAsMenus, palette: p)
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
                        .font(previewFont(for: opt))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .lineLimit(2)
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(rgb: p.bgSurface))
                        .clipShape(RoundedRectangle(cornerRadius: max(2, p.radiusSm)))
                }

                if !opt.metrics.isEmpty {
                    // One measure per line: side by side, two of them clip in a narrow card.
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(opt.metrics.prefix(2).enumerated()), id: \.offset) { _, m in
                            Text(m)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                                .fixedSize(horizontal: false, vertical: true)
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

    /// A typeface direction shows its sample in the display face it sets. Every other card keeps the code face.
    private func previewFont(for opt: WizardVisualOption) -> Font {
        guard let family = opt.stateDelta.domainValues?[FontRole.display.controlKey] else {
            return .system(size: 11, design: .monospaced)
        }
        // One weight for every sample, so the cards differ by typeface only.
        return NSFont(name: family, size: 15) == nil ? .system(size: 15) : .custom(family, size: 15)
    }

    /// A slider's value as its label shows it: whole for whole steps, else with its decimals.
    private func sliderText(_ value: Double, step: Double) -> String {
        guard step < 1 else { return String(Int(value.rounded())) }
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        return text.hasSuffix(".") ? String(text.dropLast()) : text
    }

    @MainActor
    @ViewBuilder
    private func renderControl(_ ctrl: WizardControlSpec, choicesAsMenus: Bool, palette p: ThemePalette) -> some View {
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
                    Text("\(sliderText(num, step: stepV))\(ctrl.unit)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                let position = Binding(
                    get: { min(maxV, max(minV, num)) },
                    set: { newV in
                        let str = ctrl.snapped(newV)
                        guard str != currentVal else { return }
                        controlOverrides[ctrl.key] = str
                        store.updateWizardControl(key: ctrl.key, value: str)
                    }
                )
                // A mark for each step helps on a short scale only. A long scale snaps without marks.
                if ctrl.marksEachStep {
                    Slider(value: position, in: minV...maxV, step: stepV)
                } else {
                    // A neutral fill: the accent stays for the one primary action of the sheet.
                    Slider(value: position, in: minV...maxV)
                        .tint(Color(rgb: p.textSecondary))
                }
            }

        case .segmented:
            HStack {
                Text(ctrl.label)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                Spacer()
                let choice = Binding(
                    get: { currentVal },
                    set: { (newV: String) in
                        controlOverrides[ctrl.key] = newV
                        store.updateWizardControl(key: ctrl.key, value: newV)
                    }
                )
                // A long list would outgrow the row as segments. Then every choice in the step is a menu.
                if choicesAsMenus {
                    StudioMenuPicker(
                        selection: choice,
                        options: ctrl.options,
                        label: { ctrl.label(forOption: $0) },
                        palette: p
                    )
                    .frame(width: 200)
                    .accessibilityLabel(ctrl.label)
                } else {
                    Picker(ctrl.label, selection: choice) {
                        ForEach(ctrl.options, id: \.self) { opt in
                            Text(ctrl.label(forOption: opt)).tag(opt)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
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
        let ds = shownSystem(draft)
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
                    chartSpecimen(ds.dataViz, palette: p)
                }
            case .typeSpecimen:
                if let ds {
                    let t = ResolvedDesignTokens(system: ds, fallback: p, lightMode: false)
                    VStack(alignment: .leading, spacing: 10) {
                        typeRow("Display", family: FontRole.display.family(in: ds), sample: "Design with one voice", font: t.displayFont(size: 22), palette: p)
                        typeRow("Text", family: FontRole.sans.family(in: ds), sample: "Body text sets the reading rhythm of every screen.", font: t.bodyFont(size: 13), palette: p)
                        typeRow("Code", family: FontRole.mono.family(in: ds), sample: "let tokens = 0123456789", font: t.monoFont(size: 12), palette: p)
                    }
                }
            case .iconStroke:
                if let ds {
                    iconStrokeSpecimen(ds.iconography, palette: p)
                }
            case .microcopyCheck:
                if let ds {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(MicrocopyLinter.specimenLabels, id: \.self) { label in
                            let finding = MicrocopyLinter.lint(text: label, rules: ds.microcopyRules).first
                            HStack(spacing: 8) {
                                Text(label)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                Spacer(minLength: 8)
                                Text(finding.map { microcopyReason($0.rule) } ?? "Passes")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Color(rgb: finding == nil ? p.textMuted : p.warning))
                            }
                        }
                    }
                }
            case .motionSpring:
                if let ds, let spring = ds.motionStudio.springs.first {
                    let samples = MotionStudioService.sampleSpring(stiffness: spring.stiffness, damping: spring.damping, mass: spring.mass, steps: 96)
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
        case .chartColorblind: return "CHART PREVIEW"
        case .motionSpring: return "SPRING CURVE PREVIEW"
        case .svgEmblem: return "EMBLEM PREVIEW"
        case .repoList: return "SELECTED REPOSITORIES"
        case .releaseSummary: return "RELEASE PREVIEW"
        case .typeSpecimen: return "TYPE PREVIEW"
        case .iconStroke: return "ICON STROKE PREVIEW"
        case .microcopyCheck: return "COPY CHECK PREVIEW"
        }
    }

    // MARK: Previews of one craft domain

    /// One font role: its name and family on the left, a sample in the face on the right.
    private func typeRow(_ role: String, family: String, sample: String, font: Font, palette p: ThemePalette) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(role)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                Text(family)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .lineLimit(1)
            }
            .frame(width: 112, alignment: .leading)
            Text(sample)
                .font(font)
                .foregroundStyle(Color(rgb: p.textPrimary))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
    }

    /// Three glyphs on a 24px grid at three times their size, drawn with the system's stroke width, ends and corners.
    private func iconStrokeSpecimen(_ icons: IconographySpec, palette p: ThemePalette) -> some View {
        let caps: [String: CGLineCap] = ["round": .round, "butt": .butt, "square": .square]
        let joins: [String: CGLineJoin] = ["round": .round, "miter": .miter, "bevel": .bevel]
        let capNames = ["round": "round ends", "butt": "flat ends", "square": "square ends"]
        let joinNames = ["round": "round corners", "miter": "sharp corners", "bevel": "bevelled corners"]
        return VStack(alignment: .leading, spacing: 6) {
            Canvas { ctx, size in
                let scale = size.height / 24
                let style = StrokeStyle(
                    lineWidth: icons.strokeWidthPx * scale,
                    lineCap: caps[icons.lineCap] ?? .round,
                    lineJoin: joins[icons.lineJoin] ?? .round
                )
                var glyphs = Path()
                glyphs.addLines([CGPoint(x: 4, y: 18), CGPoint(x: 9, y: 6), CGPoint(x: 14, y: 18), CGPoint(x: 19, y: 6)])
                glyphs.addRect(CGRect(x: 29, y: 5, width: 14, height: 14))
                glyphs.addLines([CGPoint(x: 32, y: 12.5), CGPoint(x: 35, y: 15.5), CGPoint(x: 40, y: 9.5)])
                glyphs.addEllipse(in: CGRect(x: 52, y: 4, width: 16, height: 16))
                glyphs.addLines([CGPoint(x: 60, y: 8), CGPoint(x: 60, y: 12), CGPoint(x: 63, y: 14)])
                ctx.stroke(glyphs.applying(CGAffineTransform(scaleX: scale, y: scale)), with: .color(Color(rgb: p.textPrimary)), style: style)
            }
            .frame(width: 216, height: 72)
            Text("\(sliderText(icons.strokeWidthPx, step: 0.25))px stroke, \(capNames[icons.lineCap] ?? icons.lineCap), \(joinNames[icons.lineJoin] ?? icons.lineJoin)")
                .font(.system(size: 11))
                .foregroundStyle(Color(rgb: p.textSecondary))
        }
    }

    /// A bar chart in the categorical palette with its axes and gridlines, the two ramps, and a row of numbers.
    private func chartSpecimen(_ charts: DataVizSpec, palette p: ThemePalette) -> some View {
        let ink = Color(rgb: p.textPrimary)
        let heights: [CGFloat] = [0.55, 0.8, 0.4, 0.95, 0.65, 0.5, 0.75, 0.35]
        let numbers = Text("1,204   980   76   1,118").font(.system(size: 11))
        return VStack(alignment: .leading, spacing: 8) {
            Canvas { ctx, size in
                let plot = CGRect(x: 1, y: 0, width: size.width - 1, height: size.height - 1)
                for line in 1...3 {
                    let y = plot.maxY - plot.height * CGFloat(line) / 4
                    var grid = Path()
                    grid.move(to: CGPoint(x: plot.minX, y: y))
                    grid.addLine(to: CGPoint(x: plot.maxX, y: y))
                    ctx.stroke(grid, with: .color(ink.opacity(charts.gridlineOpacity)), lineWidth: 1)
                }
                let bars = Array(charts.categoricalHexes.prefix(heights.count))
                let slot = plot.width / CGFloat(max(1, bars.count))
                for (index, hex) in bars.enumerated() {
                    let height = plot.height * heights[index]
                    let bar = CGRect(x: plot.minX + slot * CGFloat(index) + slot * 0.2, y: plot.maxY - height, width: slot * 0.6, height: height)
                    ctx.fill(Path(bar), with: .color(Color(rgb: PaletteRGB(hex: hex))))
                }
                var axes = Path()
                axes.move(to: CGPoint(x: plot.minX, y: plot.minY))
                axes.addLine(to: CGPoint(x: plot.minX, y: plot.maxY))
                axes.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
                ctx.stroke(axes, with: .color(ink.opacity(charts.axisOpacity)), lineWidth: 1)
            }
            .frame(height: 96)
            HStack(spacing: 12) {
                rampStrip(charts.sequentialHexes)
                rampStrip(charts.divergingHexes)
            }
            HStack(spacing: 8) {
                (charts.useTabularNums ? numbers.monospacedDigit() : numbers)
                    .foregroundStyle(Color(rgb: p.textSecondary))
                Text(charts.useTabularNums ? "Fixed-width digits" : "Proportional digits")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: p.textMuted))
            }
        }
    }

    private func rampStrip(_ hexes: [String]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(hexes.enumerated()), id: \.offset) { _, hex in
                Rectangle().fill(Color(rgb: PaletteRGB(hex: hex))).frame(height: 10)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 2))
    }

    private func microcopyReason(_ rule: String) -> String {
        switch rule {
        case "vague_cta": "Vague label"
        case "exclamation_mark": "Exclamation mark"
        case "machine_id": "Machine ID"
        default: "Flagged"
        }
    }
}
