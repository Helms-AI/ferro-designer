import SwiftUI
import FerroDesignerKit

/// The window's top bar: the brand, the project and design system menus, the four workspace
/// tabs, the MCP Stream button, the GitHub menu and Settings.
///
/// The bar draws itself at the first `TopBarDensity` that fits the window. A narrow window
/// drops the brand name first, then shortens the two names and drops labels, so a tab title
/// never wraps and nothing is clipped.
struct StudioTopBar: View {
    @Bindable var store: StudioStore

    var body: some View {
        let p = store.activePalette
        ViewThatFits(in: .horizontal) {
            ForEach(TopBarDensity.allCases, id: \.self) { density in
                bar(density, palette: p)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(Color(rgb: p.bgSurface))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
        }
    }

    private func bar(_ density: TopBarDensity, palette p: ThemePalette) -> some View {
        HStack(spacing: 12) {
            brand(density, palette: p)
            projectMenu(density, palette: p)
            designSystemMenu(density, palette: p)
            alignmentWarning(palette: p)

            Spacer(minLength: 8)
            tabs(palette: p)
            Spacer(minLength: 8)

            HStack(spacing: 8) {
                streamButton(density, palette: p)
                accountMenu(density, palette: p)
                settingsMenu(palette: p)
            }
        }
    }

    // MARK: - Brand

    private func brand(_ density: TopBarDensity, palette p: ThemePalette) -> some View {
        HStack(spacing: 8) {
            BezierBrandMark(palette: p)
            if density.showsBrandName {
                HStack(spacing: 0) {
                    Text("FERRO")
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("DESIGNER")
                        .foregroundStyle(Color(rgb: p.accent))
                }
                .font(.system(size: 13, weight: .bold))
                .lineLimit(1)
                .fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ferro Designer")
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
            ForEach(ThemePaletteID.allCases) { tid in
                Button("Palette: \(ThemePalette.resolve(tid).name)") {
                    store.setPalette(tid)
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
        HStack(spacing: 4) {
            ForEach(StudioScreen.allCases.filter(\.isPrimaryTab)) { tab in
                Button {
                    store.navigate(to: tab)
                } label: {
                    Text(tab.title)
                        .font(.system(size: 12.5, weight: store.screen == tab ? .semibold : .medium))
                        .foregroundStyle(store.screen == tab ? Color(rgb: p.textPrimary) : Color(rgb: p.textSecondary))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .overlay(alignment: .bottom) {
                            if store.screen == tab {
                                Rectangle()
                                    .fill(Color(rgb: p.accent))
                                    .frame(height: 2)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - MCP Stream

    /// The one control in the bar that opens and closes the MCP Stream drawer.
    private func streamButton(_ density: TopBarDensity, palette p: ThemePalette) -> some View {
        let button = store.mcpStreamButton
        let tint = button.isOpen ? p.accent : p.textSecondary
        return Button {
            store.toggleMcpStreamDrawer()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: button.writesPaused ? p.warning : tint))
                if density.showsStreamTitle {
                    Text(button.title)
                } else if let unread = button.unreadLabel {
                    Text(unread)
                }
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(Color(rgb: tint))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color(rgb: p.bgElevated))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: button.isOpen ? p.accent : p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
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
        Menu {
            Button("Capability Router") { store.navigate(to: .router) }
            Button("Connectors") { store.navigate(to: .connectors) }
            Button("Storage") { store.navigate(to: .storage) }
            Button("CLI / MCP & Audit") { store.navigate(to: .cliMcp) }
        } label: {
            Text("Settings")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(rgb: p.textSecondary))
                .lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}
