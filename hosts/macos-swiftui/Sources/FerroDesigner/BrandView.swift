import SwiftUI
import FerroDesignerKit

/// The active design system's brand: its marks on the left and the board beside them.
struct BrandView: View {
    @Bindable var store: StudioStore
    @State private var notice: String? = nil

    var body: some View {
        let p = store.activePalette
        if let system = store.activeDesignSystem {
            let brand = store.brand(for: system.id)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    row("Board", detail: brand.name.isEmpty ? system.name : brand.name, isSelected: store.brandFocus == nil, palette: p) { store.brandFocus = nil }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            group(nil, in: brand, palette: p)
                            ForEach(brand.products, id: \.self) { group($0, in: brand, palette: p) }
                        }
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        if let notice {
                            Text(notice)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        HStack(spacing: 8) {
                            if let mark = brand.marks.first(where: { $0.id == store.brandFocus }), mark.status != .chosen {
                                FerroPrimaryButton(title: "Use This Mark", palette: p) { choose(mark, in: system) }
                            }
                            FerroSecondaryButton(title: "Export Files", palette: p, isDisabled: !brand.marks.contains { $0.status == .chosen }) { export(system) }
                        }
                    }
                    .padding(12)
                }
                .frame(width: 232)
                .background(Color(rgb: p.bgSurface))
                Divider()
                LiveAssetWebView(html: store.brandBoardHTML(for: system, focus: store.brandFocus))
            }
            .background(Color(rgb: p.bgSurface))
        } else {
            Text("Create a design system first. A brand belongs to one.")
                .font(.system(size: 13))
                .foregroundStyle(Color(rgb: p.textSecondary))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// One product's marks, chosen ones first.
    @ViewBuilder
    private func group(_ product: String?, in brand: BrandKit, palette p: ThemePalette) -> some View {
        let marks = brand.marks.filter { $0.product == product }
        if let product {
            Text(product)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color(rgb: p.textSecondary))
                .padding(.horizontal, 12)
                .padding(.top, 14)
                .padding(.bottom, 4)
        }
        ForEach(marks.filter { $0.status == .chosen } + marks.filter { $0.status != .chosen }) { mark in
            row(mark.title, detail: "\(mark.role.title), \(mark.status.rawValue)", isSelected: store.brandFocus == mark.id, palette: p) {
                store.brandFocus = mark.id
            }
        }
    }

    private func row(_ title: String, detail: String, isSelected: Bool, palette p: ThemePalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: p.textSecondary))
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(isSelected ? Color(rgb: p.bgElevated) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func choose(_ mark: BrandMark, in system: DesignSystemModel) {
        var chosen = mark
        chosen.status = .chosen
        do { try store.saveBrandMark(chosen, systemID: system.id); notice = nil } catch { notice = error.localizedDescription }
    }

    private func export(_ system: DesignSystemModel) {
        do {
            let files = try store.exportBrand(system, to: nil)
            notice = "Saved \(files.count) files"
            NSWorkspace.shared.activateFileViewerSelecting(files)
        } catch { notice = error.localizedDescription }
    }
}
