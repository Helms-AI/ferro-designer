import SwiftUI
import FerroDesignerKit

/// The page can change independently of the address that started the run.
struct PreviewBrowserToolbar: View {
    let store: StudioStore
    let controller: LocalPreviewWebController
    let startURL: URL

    var body: some View {
        let palette = store.activePalette
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                navigationButton("Back", icon: "chevron.backward", action: controller.goBack)
                    .disabled(!controller.canGoBack)
                navigationButton("Forward", icon: "chevron.forward", action: controller.goForward)
                    .disabled(!controller.canGoForward)
                navigationButton("Reload", icon: "arrow.clockwise", action: controller.reload)
            }
            .foregroundStyle(Color(rgb: palette.textPrimary))

            PreviewAddress(url: controller.currentURL ?? startURL, palette: palette)
            comparison
            Divider().frame(height: 18)
            PreviewSizePicker(selection: Bindable(store.appDesigner).viewport)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(rgb: palette.bgSurface))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color(rgb: palette.borderSubtle)).frame(height: 1)
        }
    }

    private func navigationButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
    }

    private var comparison: some View {
        let hasSystem = store.projectDesignSystem != nil
        return Picker("Design preview", selection: Binding(
            get: { hasSystem ? store.appDesigner.previewSide : .before },
            set: { store.showDesignPreviewSide($0) }
        )) {
            ForEach(DesignPreviewSide.allCases) { side in
                Text(side.label).tag(side)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 128)
        .disabled(!hasSystem)
        .help("Before is the site as it runs. After applies the project’s design system.")
    }
}

struct PreviewAddress: View {
    let url: URL
    let palette: ThemePalette

    /// Keep the same hash routes as the design preview. A redirect may also carry
    /// credentials or sign-in parameters, which don't belong in the toolbar.
    var address: String {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return url.path }
        parts.user = nil
        parts.password = nil
        parts.query = nil
        if let route = parts.percentEncodedFragment, route.hasPrefix("/") || route.hasPrefix("!/") {
            parts.percentEncodedFragment = String(route.prefix { $0 != "?" })
        } else {
            parts.fragment = nil
        }
        return parts.string ?? url.path
    }

    var body: some View {
        let location = address
        HStack(spacing: 6) {
            Image(systemName: url.isFileURL ? "doc" : "globe")
                .foregroundStyle(Color(rgb: palette.textMuted))
                .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                Text(location).fixedSize()
                Text(url.isFileURL ? url.lastPathComponent : location)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .textSelection(.enabled)
        }
        .font(.system(size: 12))
        .foregroundStyle(Color(rgb: palette.textSecondary))
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
        .background(Color(rgb: palette.bgCanvas), in: RoundedRectangle(cornerRadius: palette.radiusSm))
        .overlay {
            RoundedRectangle(cornerRadius: palette.radiusSm).strokeBorder(Color(rgb: palette.borderSubtle))
        }
        .help(location)
    }
}

private struct PreviewSizePicker: View {
    @Binding var selection: CritiqueViewport

    var body: some View {
        Picker("Viewport", selection: $selection) {
            ForEach(CritiqueViewport.allCases) { size in
                Image(systemName: size.symbol)
                    .accessibilityLabel(size.description)
                    .help(size.description)
                    .tag(size)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}

private extension CritiqueViewport {
    var symbol: String {
        switch self {
        case .desktop1440: "desktopcomputer"
        case .split820: "ipad"
        case .compact390: "iphone"
        }
    }

    var description: String {
        switch self {
        case .desktop1440: "Desktop, \(label)"
        case .split820: "Tablet, \(label)"
        case .compact390: "Phone, \(label)"
        }
    }
}
