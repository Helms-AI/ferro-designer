import SwiftUI
import FerroDesignerKit
import FerroUIWindow

/// The window's top bar: the brand, the project and design system menus, the workspace
/// tabs, the MCP Stream button, the GitHub menu and Settings.
///
/// It has the frame every Ferro app shares: 50 points high, the window's buttons centered in it,
/// the icon and wordmark after them, and the tabs in the middle of the window.
///
/// The bar draws itself at the first `TopBarDensity` that fits the window. A narrow window
/// shortens the two names first, then drops the wordmark and the labels, so a tab title never
/// wraps and nothing is clipped.
struct StudioTopBar: View {
    @Bindable var store: StudioStore
    @State private var appearanceError = false

    static let height: CGFloat = FerroTitlebarMetrics.barHeight
    private static let controlHeight: CGFloat = 28
    /// The space the window's close, minimize and zoom buttons take.
    private static let windowButtonsWidth: CGFloat = FerroTitlebarMetrics.contentInset

    var body: some View {
        let p = store.activePalette
        ViewThatFits(in: .horizontal) {
            ForEach(TopBarDensity.allCases, id: \.self) { density in
                bar(density, palette: p)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .alert("Could not update the shared appearance.", isPresented: $appearanceError) {
            Button("OK", role: .cancel) {}
        }
        .background(Color(rgb: p.bgSurface))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
        }
    }

    private func bar(_ density: TopBarDensity, palette p: ThemePalette) -> some View {
        CenteredTabsLayout(gap: 12) {
            HStack(spacing: 12) {
                brand(density, palette: p)
                projectMenu(density, palette: p)
                designSystemMenu(density, palette: p)
                alignmentWarning(palette: p)
            }
            .padding(.leading, Self.windowButtonsWidth)

            tabs(palette: p)

            HStack(spacing: 8) {
                accountMenu(density, palette: p)
                streamButton(density, palette: p)
                settingsMenu(palette: p)
            }
            .padding(.trailing, 14)
        }
    }

    // MARK: - Brand

    private func brand(_ density: TopBarDensity, palette p: ThemePalette) -> some View {
        HStack(spacing: 8) {
            if let icon = BuildIdentity.isPreview ? NSApplication.shared.applicationIconImage : BrandAssets.appIcon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            if density.showsBrandName {
                (
                    Text("FERRO").foregroundStyle(Color(rgb: p.textPrimary))
                        + Text("DESIGNER").foregroundStyle(Color(rgb: p.accent))
                )
                .font(.custom(BrandAssets.wordmarkFont, size: 13.5))
                .tracking(1.1)
                .lineLimit(1)
                .fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BuildIdentity.name)
        .help("\(BuildIdentity.name) \(BuildIdentity.version)")
    }

    // MARK: - Project And Design System

    private func projectMenu(_ density: TopBarDensity, palette p: ThemePalette) -> some View {
        let name = store.activeProject?.name ?? "No Project"
        return Menu {
            if store.projects.isEmpty {
                Text("No projects yet")
            } else {
                ForEach(store.projects) { proj in
                    Button(proj.name) {
                        store.selectProject(id: proj.id)
                        store.navigate(to: .projects)
                    }
                }
            }
            Divider()
            Button("+ New Project") { store.showNewProjectSheet = true }
            Button("Guided New Project…") {
                Task {
                    _ = await store.startWizard(
                        flow: .newProjectOnboarding,
                        goal: "Set up a new project and bind repositories"
                    )
                }
            }
            Button("Link GitHub Repo…") { store.showLinkRepoSheet = true }
                .disabled(store.activeProject == nil)
        } label: {
            menuName(density.name(name), palette: p)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Project: \(name)")
    }

    private func designSystemMenu(_ density: TopBarDensity, palette p: ThemePalette) -> some View {
        let name = store.activeDesignSystem?.name ?? "No System"
        return Menu {
            if let notice = store.projectSystemAlignment.notice {
                Text(notice)
                if case .differs(let mismatch) = store.projectSystemAlignment {
                    Button("Open \(mismatch.systemName)") {
                        store.selectDesignSystem(id: mismatch.systemID)
                    }
                }
                Divider()
            }
            if store.designSystems.isEmpty {
                Text("No design systems yet")
            } else {
                ForEach(store.designSystems) { ds in
                    Button(ds.name) {
                        store.selectDesignSystem(id: ds.id)
                        store.navigate(to: .designSystem)
                    }
                }
            }
            Divider()
            Button("New Blank System") {
                let name = "Design System \(store.designSystems.count + 1)"
                store.createBlankDesignSystem(name: name)
                store.navigate(to: .designSystem)
            }
            Button("Guided New System…") {
                Task {
                    _ = await store.startWizard(
                        flow: .newDesignSystem,
                        goal: "Create a cohesive design system tailored to this product"
                    )
                }
            }
            Button("Start from Ferro Core Template") {
                let name = store.designSystems.contains(where: { $0.id == "ferro-core" })
                    ? "Ferro Core \(store.designSystems.count + 1)" : "Ferro Core"
                store.createDesignSystemFromTemplate(name: name)
                store.navigate(to: .designSystem)
            }
            Button("Import from Claude Design…") { store.showClaudeImportSheet = true }
            Divider()
            Menu("Editor appearance") {
                if let shared = store.sharedPalette {
                    Button("Follow shared theme (\(shared.name))") { store.followSharedAppearance() }
                        .disabled(store.followsSharedAppearance)
                    Divider()
                }
                ForEach(ThemePaletteID.allCases) { tid in
                    Button(ThemePalette.resolve(tid).name) { store.setPalette(tid) }
                }
                if let home = SharedThemeHome.configured, !store.followsSharedAppearance || store.sharedPalette == nil {
                    Divider()
                    Button("Use \(p.name) across Ferro apps") {
                        do {
                            try home.use(store.paletteID)
                            store.sharedPalette = p
                            store.followSharedAppearance()
                        } catch { appearanceError = true }
                    }
                }
            }
        } label: {
            menuName(density.name(name), palette: p)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Design system: \(name)")
    }

    private func menuName(_ text: String, palette p: ThemePalette) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color(rgb: p.textSecondary))
            .lineLimit(1)
    }

    @ViewBuilder
    private func alignmentWarning(palette p: ThemePalette) -> some View {
        if let notice = store.projectSystemAlignment.notice {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(rgb: p.warning))
                .help(notice)
                .accessibilityLabel(notice)
        }
    }

    // MARK: - Workspace Tabs

    private func tabs(palette p: ThemePalette) -> some View {
        HStack(spacing: 2) {
            ForEach(StudioScreen.allCases.filter(\.isPrimaryTab)) { tab in
                tabButton(tab, palette: p)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: p.radiusSm).fill(Color(rgb: p.bgCanvas)))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm).strokeBorder(Color(rgb: p.borderSubtle), lineWidth: 1))
    }

    private func tabButton(_ tab: StudioScreen, palette p: ThemePalette) -> some View {
        let active = store.screen == tab
        let shape = RoundedRectangle(cornerRadius: max(2, p.radiusSm - 1))
        return Button {
            store.navigate(to: tab)
        } label: {
            Text(tab.title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color(rgb: active ? p.textPrimary : p.textSecondary))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 9)
                .frame(height: 26)
                .background(active ? Color(rgb: p.bgElevated) : .clear)
                .overlay(alignment: .bottom) {
                    if active {
                        Rectangle()
                            .fill(Color(rgb: p.accent))
                            .frame(height: 2)
                    }
                }
                .clipShape(shape)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - MCP Stream

    /// The one control in the bar that opens and closes the MCP Stream drawer.
    private func streamButton(_ density: TopBarDensity, palette p: ThemePalette) -> some View {
        let button = store.mcpStreamButton
        let iconColor = button.isOpen ? p.accent : p.textSecondary
        let titleColor = button.isOpen ? p.accentText : p.textSecondary
        return Button {
            store.toggleMcpStreamDrawer()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: button.writesPaused ? p.warning : iconColor))
                if density.showsStreamTitle {
                    Text(button.title)
                } else if let unread = button.unreadLabel {
                    Text(unread)
                }
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(Color(rgb: titleColor))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: Self.controlHeight)
            .background(RoundedRectangle(cornerRadius: p.radiusSm).fill(Color(rgb: p.bgSurface)))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm).strokeBorder(Color(rgb: button.isOpen ? p.accent : p.borderSubtle), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(button.help)
        .accessibilityLabel(button.title)
    }

    // MARK: - GitHub Account And Settings

    /// The GitHub sign-in, in the words of `GitHubSignIn`. The menu says what is true and what to do next.
    private func accountMenu(_ density: TopBarDensity, palette p: ThemePalette) -> some View {
        let signIn = store.githubSignIn
        let title = signIn.login == nil ? signIn.label : "GitHub: \(signIn.label)"
        return Menu {
            Text(signIn.statement)
            if let nextStep = signIn.nextStep {
                // A menu cannot change the font, so the words to type come without their marks.
                Text(InlineCode.plain(nextStep))
            }
            if store.githubAccounts.count > 1 {
                Menu("Switch Account") {
                    ForEach(store.githubAccounts) { acct in
                        Button {
                            Task { await store.switchGitHubAccount(login: acct.login) }
                        } label: {
                            if acct.login.lowercased() == signIn.login?.lowercased() {
                                Label("@\(acct.login)", systemImage: "checkmark")
                            } else {
                                Text("@\(acct.login)")
                            }
                        }
                    }
                }
            }
            Divider()
            Button("Refresh GitHub") {
                Task { await store.refreshGitHub() }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: signIn.needsAttention ? "person.crop.circle.badge.exclamationmark" : "person.crop.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: signIn.needsAttention ? p.warning : p.textSecondary))
                if density.showsAccountName {
                    Text(signIn.label)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .lineLimit(1)
                }
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(title)
        .accessibilityLabel(title)
    }

    private func settingsMenu(palette p: ThemePalette) -> some View {
        let active = !store.screen.isPrimaryTab
        return Menu {
            Button("Capability Router") { store.navigate(to: .router) }
            Button("Connectors") { store.navigate(to: .connectors) }
            Button("Storage") { store.navigate(to: .storage) }
            Button("CLI / MCP & Audit") { store.navigate(to: .cliMcp) }
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 13))
                .foregroundStyle(Color(rgb: active ? p.textPrimary : p.textSecondary))
                .frame(width: Self.controlHeight, height: Self.controlHeight)
                .background(RoundedRectangle(cornerRadius: p.radiusSm).fill(Color(rgb: active ? p.bgElevated : p.bgSurface)))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm).strokeBorder(Color(rgb: active ? p.borderStrong : p.borderSubtle), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Settings")
        .accessibilityLabel("Settings")
    }
}

/// Three views in a row: one at each end, and the tabs in the middle of the whole width.
private struct CenteredTabsLayout: Layout {
    let gap: CGFloat

    private func geometry(_ sizes: [CGSize]) -> TopBarGeometry {
        TopBarGeometry(leading: sizes[0].width, center: sizes[1].width, trailing: sizes[2].width, gap: gap)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return CGSize(
            width: proposal.width ?? geometry(sizes).idealWidth,
            height: sizes.map(\.height).max() ?? 0
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let origins = [0, geometry(sizes).centerOrigin(in: bounds.width), bounds.width - sizes[2].width]
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(x: bounds.minX + origins[index], y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(sizes[index])
            )
        }
    }
}
