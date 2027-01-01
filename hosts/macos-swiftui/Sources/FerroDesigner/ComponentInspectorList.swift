import SwiftUI
import FerroDesignerKit

/// The body of the inspector's Components tab: where a component goes, the components that
/// can be placed there, and the ones this repository already has.
struct ComponentInspectorList: View {
    @Bindable var store: StudioStore
    let palette: ThemePalette

    @State private var position: ComponentPlacementPosition = .after
    /// False places a component on the page on show only.
    @State private var onEveryPage = false
    /// Why the last Place or Remove did not work.
    @State private var problem: String? = nil
    /// The component being placed, so that a second press does not place it twice.
    @State private var placing: String? = nil

    var body: some View {
        let model = store.componentInspector
        let p = palette
        VStack(alignment: .leading, spacing: 16) {
            if model.placeable.isEmpty && model.placed.isEmpty && model.elsewhere.isEmpty {
                Text("A component with markup can go next to any element of the running page. After shows it. The repository does not change.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 8)
            }
            if !model.placeable.isEmpty {
                placeSection(model, palette: p)
            }
            if !model.placed.isEmpty {
                placedSection(model, palette: p)
            }
            if !model.elsewhere.isEmpty {
                elsewhereSection(model, palette: p)
            }
            if let problem {
                Text(problem)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: p.danger))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Place

    private func placeSection(_ model: ComponentInspectorModel, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("PLACE NEXT TO", palette: p)
            if let target = model.target {
                VStack(alignment: .leading, spacing: 2) {
                    if let tag = store.inspectedElement?.tag, !tag.isEmpty {
                        Text("<\(tag)>")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                    }
                    Text(target)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .help(target)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Position")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    StudioMenuPicker(
                        selection: $position, options: ComponentPlacementPosition.allCases, label: { $0.label }, palette: p)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Show on")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    Picker("Show on", selection: $onEveryPage) {
                        Text("This page").tag(false)
                        Text("Every page").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            } else if let hint = model.placingHint {
                Text(hint)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.placeable) { item in
                row(palette: p) {
                    Text(item.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(item.tier) · \(item.detail)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .lineLimit(1)
                } action: {
                    FerroSecondaryButton(title: "Place", palette: p, isDisabled: model.target == nil || placing != nil) {
                        place(item.name)
                    }
                }
            }
        }
    }

    // MARK: - Placed

    private func placedSection(_ model: ComponentInspectorModel, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("PLACED", palette: p)
            ForEach(model.placed) { item in
                row(palette: p) {
                    Text(item.component)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(item.place)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .help(item.place)
                    if item.isOnEveryPage {
                        Text("On every page")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    if let problem = item.problem {
                        Text(problem)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color(rgb: p.warning))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } action: {
                    FerroSecondaryButton(title: "Remove", palette: p) { remove(item.id) }
                }
            }
        }
    }

    // MARK: - On other pages

    private func elsewhereSection(_ model: ComponentInspectorModel, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("ON OTHER PAGES", palette: p)
            ForEach(model.elsewhere) { item in
                row(palette: p) {
                    Text(item.component)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(item.page)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(item.page)
                } action: {
                    FerroSecondaryButton(title: "Remove", palette: p) { remove(item.id) }
                }
            }
        }
    }

    // MARK: - Actions

    private func place(_ name: String) {
        placing = name
        problem = nil
        Task {
            do {
                try await store.placeComponentAtPickedElement(named: name, position: position, onEveryPage: onEveryPage)
                // Every page is the exception, so the next component is for this page again.
                onEveryPage = false
            } catch {
                problem = error.localizedDescription
            }
            placing = nil
        }
    }

    private func remove(_ id: String) {
        problem = nil
        Task {
            do {
                try await store.removeComponentPlacements([id])
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    // MARK: - Small parts

    private func sectionLabel(_ text: String, palette p: ThemePalette) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(Color(rgb: p.textMuted))
    }

    /// A card with text on the left and one quiet action on the right.
    private func row<Lines: View, Action: View>(
        palette p: ThemePalette, @ViewBuilder lines: () -> Lines, @ViewBuilder action: () -> Action
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) { lines() }
                .frame(maxWidth: .infinity, alignment: .leading)
            action()
        }
        .padding(8)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
    }
}
