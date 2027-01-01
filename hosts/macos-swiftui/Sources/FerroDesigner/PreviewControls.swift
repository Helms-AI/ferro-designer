import SwiftUI
import FerroDesignerKit

struct PreviewRunButton: View {
    let store: StudioStore
    let repo: LinkedRepo

    var body: some View {
        let palette = store.activePalette
        let active = store.isAppPreviewActive
        let kind = store.runPlan(for: repo)?.kind
        let disabled = !active && (kind == nil || kind == .sourceOnly)
        let title = active ? "Stop" : "Play"
        let shape = RoundedRectangle(cornerRadius: palette.radiusSm)
        Button {
            if store.isAppPreviewActive {
                store.stopAppPreview()
            } else {
                store.startLiveRepoPreview(fullName: repo.fullName)
            }
        } label: {
            Image(systemName: active ? "stop.fill" : "play.fill")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(rgb: active ? palette.danger : palette.textPrimary))
                .frame(width: 36, height: 28)
                .background(active ? Color(rgb: palette.danger).opacity(0.12) : Color(rgb: palette.bgElevated), in: shape)
                .overlay(shape.strokeBorder(active ? Color(rgb: palette.danger).opacity(0.35) : Color(rgb: palette.borderStrong)))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(title)
        .accessibilityValue(status)
        .help(disabled ? "Set a start command in Run Setting to play this app." : "\(title) · \(status)")
    }

    private var status: String {
        switch store.liveRepoState {
        case .idle, .stopped: "Stopped"
        case .installing: "Installing"
        case .building: "Building"
        case .starting: "Starting"
        case .running: "Running"
        case .failed: "Failed"
        }
    }
}

struct PreviewReviewActions: View {
    let store: StudioStore
    let repo: LinkedRepo

    var body: some View {
        let palette = store.activePalette
        let hasSystem = store.projectDesignSystem != nil
        let hasPage = store.liveRepoURL != nil && hasSystem
        let shape = RoundedRectangle(cornerRadius: palette.radiusSm)
        HStack(spacing: 1) {
            PreviewToolButton(title: "Rescan", symbol: "viewfinder", insetSymbol: "magnifyingglass", palette: palette,
                              busy: store.isScanningAdherence) {
                _ = store.scanRepoAdherence(fullName: repo.fullName)
                store.appDesigner.bringInspectorForward(.drift)
            }
            .disabled(!hasSystem)

            PreviewToolButton(title: "Visual Critique", symbol: "eye", palette: palette,
                              busy: store.isRunningVisualCritique) {
                Task { await runCritique() }
            }
            .disabled(!hasPage)

            PreviewToolButton(title: "Inspect", symbol: "cursorarrow.rays", palette: palette,
                              selected: store.isLiveInspectMode, action: toggleInspectMode)
                .disabled(!hasPage && !store.isLiveInspectMode)
                .keyboardShortcut(store.isLiveInspectMode ? KeyboardShortcut(.escape, modifiers: []) : nil)
        }
        .padding(2)
        .overlay(shape.strokeBorder(Color(rgb: palette.borderSubtle)))
    }

    private func toggleInspectMode() {
        let next = !store.isLiveInspectMode
        store.setLiveInspectMode(next)
        if next {
            store.appDesigner.overrideDraft.committedNote = ""
            // A pick on the Components tab chooses where to place a component.
            store.appDesigner.bringInspectorForward(store.appDesigner.pickingTab)
        }
    }

    private func runCritique() async {
        do {
            _ = try await store.runAppPreviewCritique()
        } catch {
            store.appDesigner.critiqueError = "Critique failed: \(error.localizedDescription)"
        }
        store.appDesigner.bringInspectorForward(.critique)
    }
}

private struct PreviewToolButton: View {
    let title: String
    let symbol: String
    var insetSymbol: String? = nil
    let palette: ThemePalette
    var busy = false
    var selected = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Group {
                if busy {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                        .overlay {
                            if let insetSymbol {
                                Image(systemName: insetSymbol).font(.system(size: 8, weight: .bold))
                            }
                        }
                }
            }
            .frame(width: 30, height: 24)
            .foregroundStyle(Color(rgb: selected || hovering ? palette.textPrimary : palette.textSecondary))
            .background(
                selected ? Color(rgb: palette.accent).opacity(0.25) : (hovering && enabled ? Color(rgb: palette.bgElevated) : .clear),
                in: RoundedRectangle(cornerRadius: palette.radiusSm)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(selected ? "Stop Inspecting" : title)
    }
}
