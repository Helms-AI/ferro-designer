import SwiftUI
import FerroDesignerKit

enum PreviewZoom: Hashable {
    case fit
    case actualSize

    func layout(for viewport: CritiqueViewport, availableWidth: CGFloat) -> PreviewViewportFit {
        switch self {
        case .fit: viewport.fit(availableWidth: availableWidth)
        case .actualSize: PreviewViewportFit(frameWidth: CGFloat(viewport.widthPx), zoom: 1)
        }
    }
}

struct PreviewStatusBar: View {
    let store: StudioStore
    let stageWidth: CGFloat
    let inspectorFits: Bool
    @Binding var showsRunLog: Bool
    @Binding var zoom: PreviewZoom

    var body: some View {
        let palette = store.activePalette
        let viewport = store.appDesigner.viewport
        let fit = zoom.layout(for: viewport, availableWidth: stageWidth)
        HStack(spacing: 10) {
            Button {
                showsRunLog.toggle()
            } label: {
                Label(showsRunLog ? "Hide Log" : "Show Log", systemImage: "terminal")
                    .font(.system(size: 11, weight: .medium))
                    .frame(minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            Spacer(minLength: 0)
            status(palette: palette)
            Spacer(minLength: 0)
            Text(fit.label(for: viewport))
                .font(.system(size: 11, design: .monospaced))
                .fixedSize()
            Picker("Preview zoom", selection: $zoom) {
                Text("Fit").tag(PreviewZoom.fit).help("Fit the page to this pane")
                Text("100%").tag(PreviewZoom.actualSize).help("Show at actual size and scroll horizontally")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()
        }
        .foregroundStyle(Color(rgb: palette.textSecondary))
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Color(rgb: palette.bgSurface))
        .overlay(alignment: .top) {
            Rectangle().fill(Color(rgb: palette.borderSubtle)).frame(height: 1)
        }
    }

    @ViewBuilder
    private func status(palette p: ThemePalette) -> some View {
        let state = store.appDesigner
        let inspectVisible = state.inspectorTab == .inspect && store.isInspectorShown
            && (store.inspectorSharesAssistantDock || inspectorFits)
        if let problem = state.previewError {
            message(problem, color: p.danger, wraps: true)
        } else if store.isLiveInspectMode && !inspectVisible {
            ViewThatFits(in: .horizontal) {
                message(store.inspectedElement == nil ? "Pick an element · Esc to exit" : "Inspecting · Esc to exit", color: p.textSecondary)
                message("Esc to exit Inspect", color: p.textSecondary)
            }
        } else if store.projectDesignSystem == nil {
            message("Bind a design system to see After", color: p.textSecondary, wraps: true)
        } else if let report = state.previewReport {
            ViewThatFits(in: .horizontal) {
                message(report.summary, color: p.textSecondary)
                message(report.shortSummary, color: p.textSecondary)
                Color.clear.frame(width: 0, height: 0)
            }
        }
    }

    private func message(_ text: String, color: PaletteRGB, wraps: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(Color(rgb: color))
            .lineLimit(wraps ? 2 : 1)
            .fixedSize(horizontal: !wraps, vertical: true)
            .help(text)
    }
}
