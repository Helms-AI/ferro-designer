import SwiftUI
import FerroDesignerKit

/// A patch built from the visual critique, waiting for the person's review.
private struct CritiquePatchTarget: Identifiable {
    let id = UUID()
    let repo: LinkedRepo
    let patch: RepoDriftPatch
}

/// What the last Heal Drift did, for the repository it ran on.
private struct HealNote: Equatable {
    let repo: String
    let text: String
}

/// App Designer's inspector for one repository: drift, visual critique, the picked element and
/// the components placed on its pages. It shows in its own pane, or as a tab in the Assistant's dock.
struct AppInspectorPanel: View {
    @Bindable var store: StudioStore
    let repo: LinkedRepo

    @State private var driftPatchRepo: LinkedRepo? = nil
    @State private var healNote: HealNote? = nil
    @State private var critiquePatchTarget: CritiquePatchTarget? = nil
    @State private var asksToRemoveAllPlacements = false
    @State private var reviewsComponentSource = false

    private var report: RepoAdherenceReport? { store.adherenceReportsByRepo[repo.fullName] }

    /// Heal Drift and Patch Drift both need a design system and a scan that found drift.
    private var hasDriftToFix: Bool {
        store.projectDesignSystem != nil && (report?.violationCount ?? 0) > 0
    }

    private var critique: VisualCritiqueReport? {
        store.latestVisualCritique?.repoFullName == repo.fullName ? store.latestVisualCritique : nil
    }

    var body: some View {
        let p = store.activePalette
        VStack(alignment: .leading, spacing: 0) {
            header(palette: p)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    switch store.appDesigner.inspectorTab {
                    case .drift: driftList(palette: p)
                    case .critique: critiqueList(palette: p)
                    case .inspect: pickedElement(palette: p)
                    case .components: ComponentInspectorList(store: store, palette: p)
                    }
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(rgb: p.bgCanvas))
            footer(palette: p)
        }
        .sheet(item: $driftPatchRepo) { repo in
            RepoDriftPatchSheet(store: store, repo: repo)
        }
        .sheet(item: $critiquePatchTarget) { target in
            RepoDriftPatchSheet(
                store: store,
                repo: target.repo,
                overridePatch: target.patch,
                titlePrefix: "Auto-Fix Visual Critique"
            )
        }
        .sheet(isPresented: $reviewsComponentSource) {
            ComponentSourceSheet(store: store, repo: repo)
        }
        .confirmationDialog(
            "Remove every placed component from \(repo.fullName)?",
            isPresented: $asksToRemoveAllPlacements
        ) {
            let count = store.componentPlacements.count
            Button("Remove \(count) Component\(count == 1 ? "" : "s")", role: .destructive) {
                Task { _ = try? await store.removeComponentPlacements(nil) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let elsewhere = store.componentInspector.removeAllNote.map { "\($0) " } ?? ""
            Text("\(elsewhere)The page goes back to the site's own content. The repository does not change.")
        }
    }

    // MARK: - Header: the four views and one status line

    private func header(palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Inspector", selection: Bindable(store.appDesigner).inspectorTab) {
                ForEach(AppInspectorTab.allCases) { tab in
                    Text(tab.label).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch store.appDesigner.inspectorTab {
            case .drift:
                if let report {
                    Text(Self.driftSummary(report))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(store.projectDesignSystem == nil ? "Select a design system to scan." : "Click Rescan to audit this repo.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textMuted))
                }
                if let healNote, healNote.repo == repo.fullName {
                    Text(healNote.text)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .critique:
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let critiqueError = store.appDesigner.critiqueError {
                        Text(critiqueError)
                            .font(.system(size: 11))
                            .foregroundStyle(Color(rgb: p.danger))
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let critique {
                        Text("\(critique.annotations.count) issue\(critique.annotations.count == 1 ? "" : "s") · \(critique.aiModelLabel)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else {
                        Text("Click Visual Critique to inspect DOM & contrast.")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    if critique != nil {
                        Button {
                            store.appDesigner.showsCritiquePins.toggle()
                        } label: {
                            Text(store.appDesigner.showsCritiquePins ? "Pins On" : "Pins Off")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color(rgb: store.appDesigner.showsCritiquePins ? p.textPrimary : p.textMuted))
                                .fixedSize()
                        }
                        .buttonStyle(.plain)
                    }
                }
            case .inspect:
                Text(inspectStatus)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: p.textMuted))
            case .components:
                Text(store.componentInspector.status)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(rgb: p.bgSurface))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
        }
    }

    private static func driftSummary(_ report: RepoAdherenceReport) -> String {
        let delta: String
        if report.delta < 0 {
            delta = " · ↓ \(-report.delta)"
        } else if report.delta > 0 {
            delta = " · ↑ \(report.delta)"
        } else {
            delta = report.baselineCount > 0 ? " · baseline \(report.baselineCount)" : ""
        }
        return "\(report.violationCount) violation\(report.violationCount == 1 ? "" : "s") across \(report.scannedFiles) file\(report.scannedFiles == 1 ? "" : "s")\(delta)"
    }

    // MARK: - Drift

    @ViewBuilder
    private func driftList(palette p: ThemePalette) -> some View {
        if let report {
            if report.violations.isEmpty {
                note("Zero drift violations detected.", color: p.success)
            } else {
                ForEach(report.violations) { violation in
                    AdherenceViolationRow(violation: violation, palette: p, isCompact: true)
                }
            }
        } else {
            note("No adherence report yet for \(repo.fullName).", color: p.textMuted)
        }
    }

    // MARK: - Critique

    @ViewBuilder
    private func critiqueList(palette p: ThemePalette) -> some View {
        if let critique {
            if critique.annotations.isEmpty {
                note("No visual defects detected at \(store.appDesigner.viewport.label).", color: p.success)
            } else {
                ForEach(critique.annotations) { annotation in
                    critiqueRow(annotation, isSelected: store.appDesigner.selectedAnnotationID == annotation.id, palette: p)
                        .onTapGesture {
                            store.appDesigner.selectedAnnotationID = annotation.id
                        }
                }
            }
        } else {
            note("Run Visual Critique while the preview is running to check clipping, contrast, hit targets, and geometry.", color: p.textMuted)
        }
    }

    private func critiqueRow(_ ann: VisualCritiqueAnnotation, isSelected: Bool, palette p: ThemePalette) -> some View {
        let toneRGB: PaletteRGB = {
            switch ann.severity {
            case .error: return p.danger
            case .warning: return p.warning
            case .info: return p.textSecondary
            }
        }()
        let tone = Color(rgb: toneRGB)
        let pinFg: Color = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#ffffff"), toneRGB) >= 4.5
            ? .white
            : Color(rgb: PaletteRGB(hex: "#0b0d12"))
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("\(ann.index)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(pinFg)
                    .frame(width: 18, height: 18)
                    .background(tone)
                    .clipShape(Circle())
                StatusTag(ann.severity.rawValue.capitalized, tone: tone, cornerRadius: p.radiusSm)
                Spacer(minLength: 4)
                Text(Self.humanCritiqueCategory(ann.category))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .lineLimit(1)
            }
            Text(ann.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(rgb: p.textPrimary))
            Text(ann.detail)
                .font(.system(size: 11))
                .foregroundStyle(Color(rgb: p.textSecondary))
                .fixedSize(horizontal: false, vertical: true)
            if !ann.cssSelector.isEmpty {
                Text(ann.cssSelector)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if !ann.suggestedFix.isEmpty {
                Text("Fix: \(ann.suggestedFix)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(rgb: isSelected ? p.bgElevated : p.bgSurface))
        .overlay(
            RoundedRectangle(cornerRadius: p.radiusSm + 2)
                .stroke(isSelected ? tone : Color(rgb: p.borderSubtle), lineWidth: isSelected ? 1.5 : 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
    }

    private static func humanCritiqueCategory(_ raw: String) -> String {
        switch raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
        case "off_system_color", "off-system-color", "color": return "Off-system color"
        case "off_scale_radius", "off-scale-radius", "radius", "square_geometry": return "Off-scale radius"
        case "clipped_text", "clipping", "overflow": return "Clipped text"
        case "contrast", "contrast_failure", "low_contrast": return "Low contrast"
        case "hit_target", "tiny_hit_target": return "Small hit target"
        case "multiple_primary_ctas", "duplicate_cta", "cta": return "Multiple CTAs"
        case "guardrail_violation": return "Guardrail violation"
        default:
            let cleaned = raw.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
            return cleaned.prefix(1).uppercased() + cleaned.dropFirst()
        }
    }

    // MARK: - Inspect

    @ViewBuilder
    private func pickedElement(palette p: ThemePalette) -> some View {
        if let snap = store.inspectedElement {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("<\(snap.tag)>")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text(snap.selector)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .lineLimit(2)
                        .truncationMode(.middle)
                    if !snap.text.isEmpty {
                        Text("\"\(snap.text)\"")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .lineLimit(2)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    keyValue("Color", snap.computedColorHex, swatch: snap.computedColorHex, palette: p)
                    keyValue("Background", snap.computedBackgroundHex, swatch: snap.computedBackgroundHex, palette: p)
                    keyValue("Radius", "\(Int(snap.computedRadiusPx))px", swatch: nil, palette: p)
                    keyValue("Padding", snap.computedPadding, swatch: nil, palette: p)
                }
                .padding(8)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))

                if !snap.violatedProperties.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        sectionLabel("VIOLATIONS", color: p.warning)
                        ForEach(snap.violatedProperties, id: \.self) { property in
                            Text("• \(property)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                        }
                    }
                }

                if !snap.matchedTokens.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        sectionLabel("MATCHED TOKENS", color: p.textMuted)
                        ForEach(snap.matchedTokens.keys.sorted(), id: \.self) { key in
                            keyValue(key, snap.matchedTokens[key] ?? "", swatch: snap.matchedTokens[key], palette: p)
                        }
                    }
                }

                Divider().overlay(Color(rgb: p.borderSubtle))
                liveOverride(palette: p)
            }
        } else {
            note("A picked element shows its computed styles, its matched tokens and a live override.", color: p.textMuted)
        }
    }

    /// One line that says what to do next, for the state the page is in.
    private var inspectStatus: String {
        if store.isLiveInspectMode { return "Click any element in the page." }
        if store.liveRepoURL == nil { return "Run the app, then choose Inspect to pick an element." }
        return "Choose Inspect in the toolbar to pick an element."
    }

    private func liveOverride(palette p: ThemePalette) -> some View {
        let draft = store.appDesigner.overrideDraft
        return VStack(alignment: .leading, spacing: 8) {
            sectionLabel("LIVE OVERRIDE", color: p.textMuted)
            labeledField("CSS variable", palette: p) {
                TextField(TokenOverrideDraft.defaultVariable, text: Bindable(store.appDesigner).overrideDraft.variable)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))
            }
            labeledField("Design token", palette: p) {
                TextField(TokenOverrideDraft.defaultTokenName, text: Bindable(store.appDesigner).overrideDraft.tokenName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))
            }
            labeledField("Value", palette: p) {
                HStack(spacing: 6) {
                    if draft.value.hasPrefix("#") {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color(rgb: PaletteRGB(hex: draft.value)))
                            .frame(width: 22, height: 22)
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(rgb: p.borderStrong), lineWidth: 1))
                    }
                    // Typing changes the page. Picking an element fills the field and must not.
                    TextField("#347cff", text: Binding(
                        get: { store.appDesigner.overrideDraft.value },
                        set: { store.editOverrideValue($0) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))
                }
            }
            if !draft.committedNote.isEmpty {
                Text(draft.committedNote)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.success))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Footer: what to do with the view on screen

    private func footer(palette p: ThemePalette) -> some View {
        HStack(spacing: 8) {
            switch store.appDesigner.inspectorTab {
            case .drift:
                // Stages the fixes for review. The repository does not change.
                FerroSecondaryButton(
                    title: "Heal Drift",
                    palette: p,
                    isDisabled: !hasDriftToFix
                ) {
                    let patch = store.healRepoDrift(fullName: repo.fullName)
                    healNote = HealNote(
                        repo: repo.fullName,
                        text: StudioStore.healSummary(forRepository: repo.fullName, patch: patch)
                    )
                }
                .help("Stage this repository's drift fixes for review")
                FerroPrimaryButton(
                    title: "Patch Drift",
                    palette: p,
                    isDisabled: !hasDriftToFix
                ) {
                    driftPatchRepo = repo
                }
                .help("Review the patch and open a pull request")
            case .critique:
                FerroPrimaryButton(
                    title: "Auto-Fix",
                    palette: p,
                    isDisabled: store.projectDesignSystem == nil || (critique?.annotations.isEmpty ?? true)
                ) {
                    if let patch = store.buildCritiqueFixPatch(for: repo.fullName) {
                        critiquePatchTarget = CritiquePatchTarget(repo: repo, patch: patch)
                    }
                }
            case .inspect:
                FerroPrimaryButton(
                    title: "Commit to Design System",
                    palette: p,
                    isDisabled: store.projectDesignSystem == nil || !store.appDesigner.overrideDraft.canCommit
                ) {
                    let name = store.appDesigner.overrideDraft.tokenName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let value = store.appDesigner.overrideDraft.value.trimmingCharacters(in: .whitespacesAndNewlines)
                    store.commitLiveTokenOverride(tokenName: name, value: value, lightMode: store.designSystemPreviewLightMode)
                    store.appDesigner.overrideDraft.committedNote = "Committed \(name) = \(value)"
                }
            case .components:
                FerroSecondaryButton(
                    title: "Remove All…",
                    palette: p,
                    isDisabled: store.componentPlacements.isEmpty
                ) {
                    asksToRemoveAllPlacements = true
                }
                // Opens a review. Nothing is written before the person presses Open PR there.
                FerroPrimaryButton(
                    title: "Write to Repo…",
                    palette: p,
                    isDisabled: store.componentInspector.placeable.isEmpty
                ) {
                    reviewsComponentSource = true
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color(rgb: p.bgSurface))
        .overlay(alignment: .top) {
            Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
        }
    }

    // MARK: - Small parts

    private func note(_ text: String, color: PaletteRGB) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Color(rgb: color))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 8)
    }

    private func sectionLabel(_ text: String, color: PaletteRGB) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(Color(rgb: color))
    }

    private func labeledField<Field: View>(_ label: String, palette p: ThemePalette, @ViewBuilder field: () -> Field) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(Color(rgb: p.textSecondary))
            field()
        }
    }

    private func keyValue(_ key: String, _ value: String, swatch: String?, palette p: ThemePalette) -> some View {
        HStack(spacing: 6) {
            Text(key)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Color(rgb: p.textMuted))
                .lineLimit(1)
            Spacer(minLength: 4)
            if let swatch, swatch.hasPrefix("#"), swatch.count >= 4 {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(rgb: PaletteRGB(hex: swatch)))
                    .frame(width: 11, height: 11)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(rgb: p.borderStrong), lineWidth: 0.7))
            }
            Text(value.isEmpty ? "—" : value)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Color(rgb: p.textPrimary))
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}
