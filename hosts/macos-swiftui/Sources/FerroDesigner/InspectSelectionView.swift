import SwiftUI
import FerroDesignerKit

/// The selected element replaces the instruction as soon as the first pick arrives.
struct InspectSelectionView: View {
    let store: StudioStore
    let palette: ThemePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let selection = store.inspectedElement {
                ElementStyles(snapshot: selection, palette: palette)
            } else if let prompt = store.inspectPrompt {
                Text(prompt)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(rgb: palette.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if store.isLiveInspectMode {
                HStack(spacing: 6) {
                    Text("Esc")
                        .font(.system(size: 11, design: .monospaced))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color(rgb: palette.bgElevated), in: RoundedRectangle(cornerRadius: palette.radiusSm))
                        .overlay(RoundedRectangle(cornerRadius: palette.radiusSm).strokeBorder(Color(rgb: palette.borderStrong)))
                    Text("Exit Inspect")
                }
                .font(.system(size: 12))
                .foregroundStyle(Color(rgb: palette.textSecondary))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Press Escape to exit Inspect")
                .frame(maxWidth: .infinity, alignment: .trailing)
            }

            if store.inspectedElement != nil {
                Divider().overlay(Color(rgb: palette.borderSubtle))
                LiveOverrideEditor(store: store, palette: palette)
            }
        }
    }
}

private struct ElementStyles: View {
    let snapshot: InspectedElementSnapshot
    let palette: ThemePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(snapshot.selector.isEmpty ? snapshot.tag : snapshot.selector)
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .help(snapshot.path.isEmpty ? snapshot.selector : snapshot.path)
                if !snapshot.text.isEmpty {
                    Text("“\(snapshot.text)”")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: palette.textSecondary))
                        .lineLimit(2)
                }
            }
            rule
            property("Text color", key: "color", value: snapshot.computedColorHex)
            rule
            property("Background", key: "background-color", value: snapshot.computedBackgroundHex)
            rule
            let radius = property("Radius", key: "border-radius", value: "\(snapshot.computedRadiusPx.formatted())px")
            let padding = property("Padding", key: "padding", value: snapshot.computedPadding)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 22) { radius; padding }
                VStack(spacing: 8) { radius; padding }
            }
            if !snapshot.violatedProperties.isEmpty {
                Label("Check \(snapshot.violatedProperties.joined(separator: ", "))", systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(rgb: palette.warning))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Color(rgb: palette.textPrimary))
        .textSelection(.enabled)
    }

    private var rule: some View {
        Divider().overlay(Color(rgb: palette.borderSubtle))
    }

    private func property(_ label: String, key: String, value: String) -> some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                if let token = snapshot.matchedTokens[key] {
                    Text(token)
                        .foregroundStyle(Color(rgb: palette.textSecondary))
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .help(token)
                }
            }
            Spacer(minLength: 0)
            InspectorSwatch(value: value, palette: palette)
            Text(value.isEmpty ? "—" : value)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
        }
        .font(.system(size: 12, design: .monospaced))
    }
}

private struct InspectorSwatch: View {
    let value: String
    let palette: ThemePalette

    var body: some View {
        if let color = InspectorColor(value) {
            let shape = RoundedRectangle(cornerRadius: palette.radiusSm)
            shape.fill(Color(rgb: color.rgb).opacity(color.opacity))
                .overlay(shape.strokeBorder(Color(rgb: palette.borderStrong)))
                .frame(width: 15, height: 15)
                .accessibilityHidden(true)
        }
    }
}

private struct LiveOverrideEditor: View {
    let store: StudioStore
    let palette: ThemePalette

    var body: some View {
        let review = store.overrideReview
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Live override")
                    .font(.system(size: 13, weight: .semibold))
                    .fixedSize()
                Spacer(minLength: 0)
                if let system = store.projectDesignSystem {
                    Text("\(system.name) v\(system.version)")
                        .foregroundStyle(Color(rgb: palette.textSecondary))
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            field("Design token") {
                TextField(TokenOverrideDraft.defaultTokenName, text: Bindable(store.appDesigner).overrideDraft.tokenName)
                    .accessibilityLabel("Design token")
            }
            field("CSS variable") {
                TextField(TokenOverrideDraft.defaultVariable, text: Bindable(store.appDesigner).overrideDraft.variable)
                    .accessibilityLabel("CSS variable")
            }
            let original = field("Original") {
                HStack(spacing: 6) {
                    if let value = review.original {
                        InspectorSwatch(value: value, palette: palette)
                        Text(value)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                            .help(value)
                    } else {
                        Text(store.projectDesignSystem == nil || review.tokenName.isEmpty ? "—" : "New token")
                            .foregroundStyle(Color(rgb: palette.textSecondary))
                    }
                }
                .frame(minHeight: 21)
            }
            let proposed = field("Proposed") {
                HStack(spacing: 6) {
                    InspectorSwatch(value: review.proposed, palette: palette)
                    // Only direct edits should affect the preview. Picking an element also fills this field.
                    TextField("Value", text: Binding(
                        get: { store.appDesigner.overrideDraft.value },
                        set: { store.editOverrideValue($0) }
                    ))
                    .accessibilityLabel("Proposed value")
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    original.frame(maxWidth: .infinity, alignment: .leading)
                    proposed.frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minWidth: 248)
                VStack(alignment: .leading, spacing: 8) { original; proposed }
            }
            if let system = store.projectDesignSystem {
                Text("Applies wherever \(system.name) uses this token.")
                    .foregroundStyle(Color(rgb: palette.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Color(rgb: palette.textPrimary))
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(Color(rgb: palette.textSecondary))
            content()
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
        }
    }
}

struct LiveOverrideFooter: View {
    let store: StudioStore
    let palette: ThemePalette

    var body: some View {
        let review = store.overrideReview
        let note = store.appDesigner.overrideDraft.committedNote
        let status = Text(note.isEmpty || review.canCommit ? review.status : note)
            .font(.system(size: 12))
            .foregroundStyle(Color(rgb: note.isEmpty || review.canCommit ? palette.textSecondary : palette.success))
            .fixedSize(horizontal: false, vertical: true)
        let commit = FerroPrimaryButton(title: review.commitTitle, palette: palette, isDisabled: !review.canCommit) {
            guard review.canCommit, store.overrideReview == review else { return }
            store.commitLiveTokenOverride(
                tokenName: review.tokenName, value: review.proposed, lightMode: store.designSystemPreviewLightMode)
            store.appDesigner.overrideDraft.committedNote = "Committed \(review.tokenName) = \(review.proposed)"
        }
        .fixedSize(horizontal: false, vertical: true)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { status; Spacer(minLength: 0); commit }
            VStack(alignment: .leading, spacing: 6) {
                status
                commit.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
