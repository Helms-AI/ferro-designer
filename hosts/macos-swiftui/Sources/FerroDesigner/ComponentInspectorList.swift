import SwiftUI
import FerroDesignerKit

/// The body of the inspector's Components tab: the picked element, a form that makes a
/// component from it, the components that can go next to it, and the ones this repository
/// already has.
struct ComponentInspectorList: View {
    @Bindable var store: StudioStore
    let palette: ThemePalette

    @State private var position: ComponentPlacementPosition = .after
    /// False places a component on the page on show only.
    @State private var onEveryPage = false
    /// Why the last Place, Remove or Make did not work.
    @State private var problem: String? = nil
    /// The component being placed, so that a second press does not place it twice.
    @State private var placing: String? = nil

    /// The name of the component to make. It starts as the model's draft for the picked element.
    @State private var newName = ""
    @State private var newTier: ComponentTier = .molecule
    /// False shows the new component in the element's place.
    @State private var keepsElement = false
    @State private var isMaking = false
    /// What the last Make did, and what the component leaves out.
    @State private var made: [String] = []
    /// The site's component being made, so that a second press does not make it twice.
    @State private var makingSiteComponent: String? = nil
    @State private var showsStorybook = false

    /// Changes when the site shows another page or another app runs. The site's components are
    /// read again then.
    private var pageOnShow: String {
        "\(store.liveRepoURL?.absoluteString ?? "") \(store.appDesigner.previewReport?.page ?? "")"
    }

    var body: some View {
        let model = store.componentInspector
        let p = palette
        VStack(alignment: .leading, spacing: 16) {
            if model.placeable.isEmpty && model.placed.isEmpty && model.elsewhere.isEmpty && model.target == nil && model.siteTiers.isEmpty {
                Text("Pick an element of the running page to make a component from it, or ask the Assistant to add one. After shows it. The repository does not change.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 8)
            }
            pickedSection(model, palette: p)
            if !made.isEmpty {
                madeLines(palette: p)
            }
            if model.draft != nil {
                makeSection(palette: p)
            }
            if !model.siteTiers.isEmpty || model.siteNote != nil {
                siteSection(model, palette: p)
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
        // A new pick starts the form again from what the site calls that element.
        .onChange(of: model.target, initial: true) { _, target in
            guard target != nil, let draft = store.componentInspector.draft else { return }
            newName = draft.name
            newTier = draft.tier
            keepsElement = false
            made = []
            problem = nil
        }
        .task(id: pageOnShow) {
            await store.refreshSiteComponents()
        }
        .sheet(isPresented: $showsStorybook) {
            if let system = store.projectDesignSystem {
                ComponentStorybookSheet(store: store, system: system)
            }
        }
    }

    // MARK: - The site's components

    /// The site's own components that this page shows, by tier of atomic design. `Make` saves
    /// one as a component of the design system, under the site's name and in its tier.
    private func siteSection(_ model: ComponentInspectorModel, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("THE SITE'S COMPONENTS", palette: p)
            ForEach(model.siteTiers) { tier in
                Text(tier.title)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                ForEach(tier.rows) { item in
                    row(palette: p) {
                        Text(item.name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(item.name)
                        Text(item.detail)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .fixedSize(horizontal: false, vertical: true)
                    } action: {
                        if item.canMake {
                            FerroSecondaryButton(
                                title: makingSiteComponent == item.name ? "Making…" : "Make", palette: p,
                                isDisabled: makingSiteComponent != nil || isMaking
                            ) {
                                makeFromSite(item.name)
                            }
                            // Every row has this button, so its label names the component.
                            .accessibilityLabel("Make \(item.name)")
                        }
                    }
                }
            }
            if let note = model.siteNote {
                Text(note)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Picked element

    /// The element the person picked, or what to do to pick one. One hint at most: the one
    /// about placing while there is something to place, else the one about making.
    @ViewBuilder
    private func pickedSection(_ model: ComponentInspectorModel, palette p: ThemePalette) -> some View {
        if let target = model.target {
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("PICKED ELEMENT", palette: p)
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
            }
        } else if let hint = model.placingHint ?? model.makingHint {
            Text(hint)
                .font(.system(size: 11))
                .foregroundStyle(Color(rgb: p.textMuted))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Make

    /// Why Make Component cannot be pressed. Nil when it can.
    private var makeBlocker: String? {
        newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Give the component a name." : nil
    }

    private func makeSection(palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("MAKE A COMPONENT", palette: p)
            labelled("Name", palette: p) {
                TextField("PricingCard", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .accessibilityLabel("Component name")
                    .onSubmit(make)
            }
            labelled("Tier", palette: p) {
                StudioMenuPicker(selection: $newTier, options: ComponentTier.allCases, label: { $0.rawValue.capitalized }, palette: p)
                    .accessibilityLabel("Tier")
            }
            labelled("The picked element", palette: p) {
                Picker("The picked element", selection: $keepsElement) {
                    Text("Replace it").tag(false)
                    Text("Keep it").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            Text(keepsElement
                 ? "The component is saved. The page stays as it is."
                 : "After shows the component in the element's place.")
                .font(.system(size: 10.5))
                .foregroundStyle(Color(rgb: p.textMuted))
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                FerroSecondaryButton(
                    title: isMaking ? "Making…" : "Make Component", palette: p, isDisabled: isMaking || makeBlocker != nil, action: make)
                if let makeBlocker {
                    Text(makeBlocker)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// The outcome of the last Make: one line that says what happened, then what the component leaves out.
    private func madeLines(palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(made.enumerated()), id: \.offset) { index, line in
                Text(line)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: index == 0 ? p.textPrimary : p.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func labelled<Control: View>(_ title: String, palette p: ThemePalette, @ViewBuilder control: () -> Control) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(Color(rgb: p.textSecondary))
            control()
        }
    }

    // MARK: - Place

    private func placeSection(_ model: ComponentInspectorModel, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                sectionLabel("PLACE A COMPONENT", palette: p)
                Spacer(minLength: 0)
                // Every component below on one page, by tier.
                FerroSecondaryButton(title: "Storybook", palette: p) { showsStorybook = true }
                    .help("See every component of the design system on one page")
            }
            if model.target != nil {
                labelled("Position", palette: p) {
                    StudioMenuPicker(
                        selection: $position, options: ComponentPlacementPosition.allCases, label: { $0.label }, palette: p)
                }
                labelled("Show on", palette: p) {
                    Picker("Show on", selection: $onEveryPage) {
                        Text("This page").tag(false)
                        Text("Every page").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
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

    private func make() {
        guard !isMaking, makeBlocker == nil else { return }
        isMaking = true
        problem = nil
        made = []
        let keeps = keepsElement
        Task {
            do {
                let result = try await store.makeComponentFromPickedElement(named: newName, tier: newTier, replacingElement: !keeps)
                let name = result.component.name
                made = [keeps ? "\(name) is saved. It can be placed now." : "\(name) is saved. After shows it in the element's place."]
                    + result.notes
                // The element can stay picked. The next component from it needs another name.
                if let draft = store.componentInspector.draft { newName = draft.name }
            } catch {
                problem = error.localizedDescription
            }
            isMaking = false
        }
    }

    private func makeFromSite(_ name: String) {
        guard makingSiteComponent == nil else { return }
        makingSiteComponent = name
        problem = nil
        made = []
        Task {
            do {
                let result = try await store.makeComponent(fromSiteComponent: name)
                let saved = result.component.name
                // A component the page shows several times stays where it is. It can be placed.
                made = [result.placement == nil
                    ? "\(saved) is saved. The page shows it more than once, so the page stays as it is."
                    : "\(saved) is saved. After shows it in the element's place."] + result.notes
            } catch {
                problem = error.localizedDescription
            }
            makingSiteComponent = nil
        }
    }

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
