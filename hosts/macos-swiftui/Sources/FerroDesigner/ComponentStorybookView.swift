import SwiftUI
import FerroDesignerKit

/// The storybook of a design system, drawn from its own page. The page runs no script.
struct ComponentStorybookPane: View {
    let book: ComponentStorybook
    let palette: ThemePalette
    /// The running site that lends the page its files, such as a logo a component names by path.
    var site: URL? = nil

    var body: some View {
        ZStack {
            // The page covers this line when it is drawn. Until then the frame is not empty.
            Text("Drawing the storybook…")
                .font(.system(size: 12))
                .foregroundStyle(Color(rgb: palette.textMuted))
                .accessibilityHidden(true)
            LivePreviewWebView(html: book.html, baseURL: site)
        }
            .background(Color(rgb: palette.bgCanvas))
            .clipShape(RoundedRectangle(cornerRadius: palette.radiusSm + 2))
            .overlay(RoundedRectangle(cornerRadius: palette.radiusSm + 2).stroke(Color(rgb: palette.borderSubtle), lineWidth: 1))
            .accessibilityLabel("Storybook of \(book.systemName)")
    }
}

/// Shows every component of a design system that has markup, by tier of atomic design.
/// Nothing is written: the page is made from the components each time the sheet opens.
struct ComponentStorybookSheet: View {
    @Bindable var store: StudioStore
    let system: DesignSystemModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let p = store.activePalette
        let book = ComponentStorybook(designSystem: system, lightMode: store.designSystemPreviewLightMode)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Storybook")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("\(system.name) · \(book.summary)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                FerroSecondaryButton(title: "Close", palette: p) { dismiss() }
            }
            ComponentStorybookPane(book: book, palette: p, site: store.storybookSite(for: system))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text("Write to Repo… puts this page in the repository as \(ComponentStorybook.fileName), next to the components' styles.")
                .font(.system(size: 11.5))
                .foregroundStyle(Color(rgb: p.textMuted))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 980, height: 720)
        .background(Color(rgb: p.bgSurface))
    }
}
