import SwiftUI
import AppKit
import FerroDesignerKit

struct StudioShellView: View {
    @Bindable var store: StudioStore

    var body: some View {
        let p = store.activePalette
        VStack(spacing: 0) {
            // Single clean top bar
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    BezierBrandMark(palette: p)
                    HStack(spacing: 0) {
                        Text("FERRO")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text("DESIGNER")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color(rgb: p.accent))
                    }
                }

                // Projects Dropdown
                Menu {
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
                    Text("\(store.activeProject?.name ?? "No Project")")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                // Design System Dropdown
                Menu {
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
                    Text("\(store.activeDesignSystem?.name ?? "No System")")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Spacer()

                // Primary Workspace Tabs
                HStack(spacing: 4) {
                    ForEach(StudioScreen.allCases.filter(\.isPrimaryTab)) { tab in
                        Button {
                            store.navigate(to: tab)
                        } label: {
                            Text(tab.title)
                                .font(.system(size: 12.5, weight: store.screen == tab ? .semibold : .medium))
                                .foregroundStyle(store.screen == tab ? Color(rgb: p.textPrimary) : Color(rgb: p.textSecondary))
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

                Spacer()

                // GitHub identity menu (zero orgs listed here) + Settings menu
                HStack(spacing: 8) {
                    if let syncNotice = store.lastLiveSyncNotice, !syncNotice.isEmpty {
                        Button {
                            store.toggleMcpStreamDrawer()
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(Color(rgb: store.policy.pauseExternalMcpWrites ? p.warning : p.success))
                                    .frame(width: 6, height: 6)
                                Text(syncNotice)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                                    .lineLimit(1)
                                    .frame(maxWidth: 220, alignment: .leading)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(rgb: p.bgElevated))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                        }
                        .buttonStyle(.plain)
                        .help("Open Live MCP Stream")
                    }

                    Button {
                        store.toggleMcpStreamDrawer()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 11))
                            Text(store.unreadMcpEventCount > 0 && !store.isMcpStreamDrawerOpen ? "MCP Stream (\(store.unreadMcpEventCount))" : "MCP Stream")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(Color(rgb: store.isMcpStreamDrawerOpen ? p.accent : p.textSecondary))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(rgb: p.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: store.isMcpStreamDrawerOpen ? p.accent : p.borderSubtle), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .help("Toggle Live MCP Stream drawer")

                    Menu {
                        if store.githubUser.isEmpty {
                            Text("Not signed in to GitHub")
                        } else {
                            Text("Signed in as @\(store.githubUser)")
                        }
                        if store.githubAccounts.count > 1 {
                            Menu("Switch Account") {
                                ForEach(store.githubAccounts) { acct in
                                    Button {
                                        Task { await store.switchGitHubAccount(login: acct.login) }
                                    } label: {
                                        if acct.login.lowercased() == store.githubUser.lowercased() {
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
                        Button("Open Projects") {
                            store.navigate(to: .projects)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: store.githubUser.isEmpty ? "person.crop.circle.badge.exclamationmark" : "person.crop.circle.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color(rgb: store.githubUser.isEmpty ? p.warning : p.textSecondary))
                            Text(store.githubUser.isEmpty ? "GitHub: signed out" : "@\(store.githubUser)")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(rgb: p.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Menu {
                        Button("Capability Router") { store.navigate(to: .router) }
                        Button("Connectors") { store.navigate(to: .connectors) }
                        Button("Storage") { store.navigate(to: .storage) }
                        Button("CLI / MCP & Audit") { store.navigate(to: .cliMcp) }
                    } label: {
                        Text("Settings")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(rgb: p.bgSurface))
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
            }

            // Active workspace surface + dockable/pinnable/resizable Assistant & Live MCP Stream
            GeometryReader { geo in
                let clamped = store.workspaceLayout.clamped(
                    viewportWidth: Double(geo.size.width),
                    viewportHeight: Double(geo.size.height)
                )
                let dockEdge = clamped.assistantDockEdge
                let showSideAssistant = dockEdge != .bottom
                let showMcpDrawer = store.isMcpStreamDrawerOpen && geo.size.width >= (showSideAssistant && store.aiDrawerOpen ? 1140 : 920)
                let showBottomAssistant = dockEdge == .bottom

                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        if dockEdge == .left {
                            AssistantDockView(
                                store: store,
                                dockEdge: .left,
                                panelHeight: clamped.assistantBottomHeight,
                                panelWidth: clamped.assistantSideWidth
                            )
                            if store.aiDrawerOpen {
                                FerroSplitter(
                                    orientation: .horizontal,
                                    inverted: false,
                                    value: Binding(
                                        get: { store.workspaceLayout.assistantSideWidth },
                                        set: { store.workspaceLayout.assistantSideWidth = $0 }
                                    ),
                                    range: WorkspaceLayoutState.sideWidthRange,
                                    defaultValue: 360,
                                    palette: p,
                                    onCommit: { store.persistSettings() }
                                )
                            }
                        }

                        Group {
                            switch store.screen {
                            case .projects: ProjectsView(store: store)
                            case .designSystem: DesignSystemView(store: store)
                            case .appDesigner: AppDesignerView(store: store)
                            case .assetForge: AssetForgeView(store: store)
                            case .router: CapabilityRouterView(store: store)
                            case .connectors: ConnectorsView(store: store)
                            case .storage: StorageManagerView(store: store)
                            case .cliMcp: CliMcpAuditView(store: store)
                            }
                        }
                        .frame(minWidth: min(WorkspaceLayoutState.minCenterWidth, max(0, geo.size.width - 320)), maxWidth: .infinity, maxHeight: .infinity)

                        if showMcpDrawer {
                            FerroSplitter(
                                orientation: .horizontal,
                                inverted: true,
                                value: Binding(
                                    get: { store.workspaceLayout.mcpStreamDrawerWidth },
                                    set: { store.workspaceLayout.mcpStreamDrawerWidth = $0 }
                                ),
                                range: WorkspaceLayoutState.mcpWidthRange,
                                defaultValue: 340,
                                palette: p,
                                onCommit: { store.persistSettings() }
                            )
                            McpEventStreamDrawer(store: store, width: clamped.mcpStreamDrawerWidth)
                        }

                        if dockEdge == .right {
                            if store.aiDrawerOpen {
                                FerroSplitter(
                                    orientation: .horizontal,
                                    inverted: true,
                                    value: Binding(
                                        get: { store.workspaceLayout.assistantSideWidth },
                                        set: { store.workspaceLayout.assistantSideWidth = $0 }
                                    ),
                                    range: WorkspaceLayoutState.sideWidthRange,
                                    defaultValue: 360,
                                    palette: p,
                                    onCommit: { store.persistSettings() }
                                )
                            }
                            AssistantDockView(
                                store: store,
                                dockEdge: .right,
                                panelHeight: clamped.assistantBottomHeight,
                                panelWidth: clamped.assistantSideWidth
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if showBottomAssistant {
                        if store.aiDrawerOpen && (!store.messages.isEmpty || !store.stagedRepoPatches.isEmpty || !store.mcpTrafficClusters.isEmpty) {
                            FerroSplitter(
                                orientation: .vertical,
                                inverted: true,
                                value: Binding(
                                    get: { store.workspaceLayout.assistantBottomHeight },
                                    set: { store.workspaceLayout.assistantBottomHeight = $0 }
                                ),
                                range: WorkspaceLayoutState.bottomHeightRange,
                                defaultValue: 260,
                                palette: p,
                                onCommit: { store.persistSettings() }
                            )
                        }
                        AssistantDockView(
                            store: store,
                            dockEdge: .bottom,
                            panelHeight: clamped.assistantBottomHeight,
                            panelWidth: clamped.assistantSideWidth
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(rgb: p.bgCanvas))
        .sheet(isPresented: $store.showNewProjectSheet) {
            NewProjectSheet(store: store)
        }
        .sheet(isPresented: $store.showLinkRepoSheet) {
            LinkGitHubRepoSheet(store: store)
        }
        .sheet(isPresented: $store.showClaudeImportSheet) {
            ClaudeDesignImportSheet(store: store)
        }
        .sheet(item: $store.activeWizardSession) { session in
            AdaptiveWizardSheet(store: store, initialSession: session)
        }
    }
}

struct ProposalCardView: View {
    @Bindable var store: StudioStore
    let proposal: DesignProposal
    let palette: ThemePalette
    let onInspectPatch: (StagedRepoPatch, Bool) -> Void
    @State private var isPreviewExpanded: Bool = false

    var body: some View {
        let p = palette
        let actions = proposal.effectiveActions
        let hasPreview = !actions.isEmpty || !proposal.detail.isEmpty

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(proposal.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    if !proposal.detail.isEmpty {
                        Text(proposal.detail)
                            .font(.system(size: 11))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let meta = metadataLine(actionsCount: actions.count) {
                        Text(meta)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    if hasPreview {
                        Button {
                            withAnimation(.easeOut(duration: 0.14)) {
                                isPreviewExpanded.toggle()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(isPreviewExpanded ? "Hide" : "Preview")
                                    .font(.system(size: 11.5, weight: .medium))
                                Image(systemName: isPreviewExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 9, weight: .semibold))
                            }
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                        }
                        .buttonStyle(.plain)
                    }
                    if proposal.applied {
                        StatusTag("Applied", tone: Color(rgb: p.success), cornerRadius: p.radiusSm)
                        FerroSecondaryButton(title: "Undo", palette: p) {
                            store.undoProposal(proposal.id)
                        }
                    } else {
                        FerroSecondaryButton(title: "Apply", palette: p) {
                            store.applyProposal(proposal.id)
                        }
                    }
                }
            }

            if isPreviewExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
                    if actions.isEmpty {
                        Text(proposal.detail.isEmpty ? "No typed actions attached to this proposal." : proposal.detail)
                            .font(.system(size: 11))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    } else {
                        ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                            actionRow(action, palette: p)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(10)
        .background(Color(rgb: p.bgElevated))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderStrong), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
    }

    private func metadataLine(actionsCount: Int) -> String? {
        var parts: [String] = []
        if let cap = proposal.capabilityTag, !cap.isEmpty {
            parts.append(cap)
        }
        if actionsCount > 0 {
            parts.append("\(actionsCount) action\(actionsCount == 1 ? "" : "s")")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func actionRow(_ action: ProposalAction, palette p: ThemePalette) -> some View {
        switch action {
        case .setPalette(let paletteID):
            let resolved = ThemePalette.resolve(paletteID)
            HStack(spacing: 8) {
                Text("Palette")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .frame(width: 72, alignment: .leading)
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 2).fill(Color(rgb: resolved.bgCanvas)).frame(width: 10, height: 10)
                        .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(rgb: p.borderStrong), lineWidth: 0.5))
                    RoundedRectangle(cornerRadius: 2).fill(Color(rgb: resolved.accent)).frame(width: 10, height: 10)
                        .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(rgb: p.borderStrong), lineWidth: 0.5))
                    RoundedRectangle(cornerRadius: 2).fill(Color(rgb: resolved.textPrimary)).frame(width: 10, height: 10)
                        .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(rgb: p.borderStrong), lineWidth: 0.5))
                }
                Text(resolved.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                Text("(\(paletteID.rawValue))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textMuted))
                Spacer()
            }

        case .updateToken(let name, let darkValue, let lightValue):
            HStack(alignment: .top, spacing: 8) {
                Text("Token")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .frame(width: 72, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    HStack(spacing: 12) {
                        if let darkValue {
                            tokenValueChip(label: "Dark", value: darkValue, palette: p)
                        }
                        if let lightValue {
                            tokenValueChip(label: "Light", value: lightValue, palette: p)
                        }
                    }
                }
                Spacer()
            }

        case .upsertComponent(let spec):
            HStack(alignment: .top, spacing: 8) {
                Text("Component")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .frame(width: 72, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(spec.name)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    let groupPart = spec.group.isEmpty ? "" : " · \(spec.group)"
                    let statesPart = spec.states.isEmpty ? "" : " · \(spec.states.count) state\(spec.states.count == 1 ? "" : "s")"
                    Text("\(spec.tierLabel)\(groupPart)\(statesPart)")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                Spacer()
            }

        case .triggerAssetForge(let prompt):
            HStack(alignment: .top, spacing: 8) {
                Text("Asset Forge")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .frame(width: 72, alignment: .leading)
                Text(prompt)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }

        case .runAdherenceScan(let repoFullName):
            HStack(spacing: 8) {
                Text("Adherence")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .frame(width: 72, alignment: .leading)
                Text(repoFullName.flatMap { $0.isEmpty ? nil : $0 } ?? "All linked repositories")
                    .font(.system(size: 11.5, design: repoFullName == nil ? .default : .monospaced))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
            }

        case .stageRepoPatch(let repoFullName, let relativePath, let summary, let patchContent):
            HStack(alignment: .top, spacing: 8) {
                Text("Repo patch")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .frame(width: 72, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(repoFullName) · \(relativePath)")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !summary.isEmpty {
                        Text(summary)
                            .font(.system(size: 11))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 6)
                FerroSecondaryButton(title: "Inspect", palette: p) {
                    if let existing = store.stagedRepoPatches.first(where: {
                        $0.proposalID == proposal.id && $0.repoFullName == repoFullName && $0.relativePath == relativePath
                    }) {
                        onInspectPatch(existing, true)
                    } else {
                        let preview = StagedRepoPatch(
                            id: "preview-\(proposal.id)-\(repoFullName)-\(relativePath)",
                            proposalID: proposal.id,
                            repoFullName: repoFullName,
                            relativePath: relativePath,
                            summary: summary,
                            patchContent: patchContent
                        )
                        onInspectPatch(preview, false)
                    }
                }
            }

        case .linkRecommendedRepos(let fullNames):
            HStack(alignment: .top, spacing: 8) {
                Text("Link repos")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .frame(width: 72, alignment: .leading)
                Text(fullNames.isEmpty ? "No repositories specified" : fullNames.joined(separator: ", "))
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
        }
    }

    private func tokenValueChip(label: String, value: String, palette p: ThemePalette) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(Color(rgb: p.textMuted))
            if let swatch = colorFromHex(value) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(swatch)
                    .frame(width: 10, height: 10)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(rgb: p.borderStrong), lineWidth: 0.5))
            }
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color(rgb: p.textPrimary))
        }
    }

    private func colorFromHex(_ raw: String) -> Color? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#") else { return nil }
        let hex = String(trimmed.dropFirst())
        guard hex.count == 6 || hex.count == 3 else { return nil }
        let expanded: String
        if hex.count == 3 {
            expanded = hex.map { "\($0)\($0)" }.joined()
        } else {
            expanded = hex
        }
        guard let value = UInt32(expanded, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

struct StagedRepoPatchSheet: View {
    @Bindable var store: StudioStore
    let previewPatch: StagedRepoPatch?
    let initialPatchID: String?
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID: String? = nil
    @State private var copiedFeedback: Bool = false
    @State private var isApplying: Bool = false
    @State private var applyError: String? = nil

    private var patches: [StagedRepoPatch] {
        if let previewPatch { return [previewPatch] }
        return store.stagedRepoPatches
    }

    private var isPreviewOnly: Bool {
        previewPatch != nil
    }

    private var activePatch: StagedRepoPatch? {
        if let selectedID, let match = patches.first(where: { $0.id == selectedID }) {
            return match
        }
        return patches.first
    }

    var body: some View {
        let p = store.activePalette
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(isPreviewOnly ? "Staged Patch Preview" : "Staged Repo Patches")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        if !isPreviewOnly && !patches.isEmpty {
                            Text("\(patches.count) staged")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                        }
                    }
                    if let active = activePatch {
                        Text("\(active.repoFullName) · \(active.relativePath)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer()
                FerroSecondaryButton(title: "Close", palette: p) { dismiss() }
            }

            if let active = activePatch {
                if patches.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(patches) { patch in
                                let isSelected = patch.id == active.id
                                Button {
                                    selectedID = patch.id
                                    copiedFeedback = false
                                    applyError = nil
                                } label: {
                                    Text(patch.relativePath)
                                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium, design: .monospaced))
                                        .foregroundStyle(Color(rgb: isSelected ? p.textPrimary : p.textSecondary))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(isSelected ? Color(rgb: p.bgElevated) : Color.clear)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: p.radiusSm)
                                                .stroke(isSelected ? Color(rgb: p.accent) : Color(rgb: p.borderSubtle), lineWidth: 1)
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if !active.summary.isEmpty {
                    Text(active.summary)
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }

                ScrollView([.vertical, .horizontal]) {
                    Text(active.patchContent.isEmpty ? "No diff content provided." : active.patchContent)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                        .textSelection(.enabled)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(minHeight: 260, maxHeight: 400)
                .background(Color(rgb: p.bgCanvas))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))

                if let applyError {
                    Text(applyError)
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: p.danger))
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    if !isPreviewOnly {
                        FerroSecondaryButton(title: "Dismiss Patch", palette: p) {
                            let targetID = active.id
                            store.dismissStagedPatch(id: targetID)
                            applyError = nil
                            if store.stagedRepoPatches.isEmpty {
                                dismiss()
                            } else {
                                selectedID = store.stagedRepoPatches.first?.id
                            }
                        }
                        if patches.count > 1 {
                            FerroSecondaryButton(title: "Dismiss All", palette: p) {
                                store.dismissAllStagedPatches()
                                dismiss()
                            }
                        }
                    } else {
                        Text("Preview only — apply the proposal to stage this patch.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(rgb: p.textMuted))
                    }
                    Spacer()
                    FerroSecondaryButton(title: copiedFeedback ? "Copied" : "Copy Diff", palette: p, isDisabled: active.patchContent.isEmpty) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(active.patchContent, forType: .string)
                        copiedFeedback = true
                    }
                    if !isPreviewOnly {
                        FerroPrimaryButton(
                            title: isApplying ? "Applying…" : "Apply to Clone", palette: p,
                            isDisabled: isApplying || active.patchContent.isEmpty
                        ) {
                            isApplying = true
                            applyError = nil
                            Task {
                                let result = await store.applyStagedPatch(id: active.id)
                                isApplying = false
                                switch result {
                                case .success:
                                    if store.stagedRepoPatches.isEmpty { dismiss() } else { selectedID = store.stagedRepoPatches.first?.id }
                                case .failure(let error):
                                    applyError = error.errorDescription
                                }
                            }
                        }
                    }
                }
            } else {
                Text("No staged patches remaining.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(rgb: p.bgCanvas))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            }
        }
        .padding(20)
        .frame(width: 680)
        .background(Color(rgb: p.bgSurface))
        .onAppear {
            selectedID = initialPatchID ?? patches.first?.id
        }
    }
}

// MARK: - Modal Sheets

private struct NewProjectSheet: View {
    @Bindable var store: StudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        let p = store.activePalette
        VStack(alignment: .leading, spacing: 14) {
            Text("New Project")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color(rgb: p.textPrimary))
            VStack(alignment: .leading, spacing: 4) {
                Text("Project Name")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                TextField("e.g. Commerce App", text: $name)
                    .textFieldStyle(.roundedBorder)
            }
            HStack {
                Spacer()
                FerroSecondaryButton(title: "Cancel", palette: p) { dismiss() }
                FerroPrimaryButton(
                    title: "Create Project",
                    palette: p,
                    isDisabled: PathValidator.slugify(name).isEmpty
                ) {
                    store.createProject(name: name, designSystemId: store.activeDesignSystemID)
                    dismiss()
                }
            }
        }
        .padding(20)
        .frame(width: 380)
        .background(Color(rgb: p.bgSurface))
    }
}

private struct LinkGitHubRepoSheet: View {
    @Bindable var store: StudioStore
    @Environment(\.dismiss) private var dismiss

    @State private var tab: Int = 0
    @State private var selectedOwnerFilter: String = "__all__"
    @State private var filterRecommendedOnly: Bool = false
    @State private var searchQuery: String = ""
    @State private var repoFullName: String = ""
    @State private var showManualEntry: Bool = false
    @State private var needsClone: Bool = false
    @State private var clonePath: String = ""
    @State private var detectedLocalPath: String? = nil
    @State private var detectedStack: DetectedRepoStack? = nil

    // Create New Repo fields
    @State private var createOwner: String = ""
    @State private var createName: String = ""
    @State private var createDescription: String = ""
    @State private var createPrivate: Bool = true
    @State private var createCloneLocally: Bool = true
    @State private var createCloneParent: String = ""

    @State private var isSubmitting: Bool = false
    @State private var errorText: String? = nil

    private var ownerFilterOptions: [String] {
        ["__all__"] + store.availableRepoOwners.map(\.login)
    }

    private func ownerFilterLabel(_ id: String) -> String {
        if id == "__all__" {
            return "All Owners (\(store.availableRepos.count))"
        }
        if let entry = store.availableRepoOwners.first(where: { $0.login == id }) {
            let prefix = entry.isPersonal ? "@\(entry.login)" : entry.login
            return "\(prefix) (\(entry.count))"
        }
        return id
    }

    private var filteredRepos: [GitHubRepoSummary] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let recommendedIDs = Set(store.activeProjectRecommendations.map(\.id))
        return store.availableRepos.filter { repo in
            if filterRecommendedOnly && !recommendedIDs.contains(repo.nameWithOwner.lowercased()) {
                return false
            }
            if selectedOwnerFilter != "__all__" && repo.owner.lowercased() != selectedOwnerFilter.lowercased() {
                return false
            }
            if !q.isEmpty {
                return repo.nameWithOwner.lowercased().contains(q)
                    || repo.description.lowercased().contains(q)
            }
            return true
        }
    }

    private var canCreateRemotely: Bool {
        !store.policy.readOnlyDefault && store.policy.allowStorageSync
    }

    var body: some View {
        let p = store.activePalette
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Link GitHub Repository")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                Spacer()
                if store.isLoadingRepos {
                    ProgressView().controlSize(.small)
                }
            }

            Picker("Mode", selection: $tab) {
                Text("Link Existing").tag(0)
                Text("Create New Repo").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if tab == 0 {
                linkExistingTab(palette: p)
            } else {
                createRepoTab(palette: p)
            }

            if let errorText {
                Text(errorText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.danger))
            }

            HStack(spacing: 10) {
                if tab == 1 && !canCreateRemotely {
                    Button("Open Policy Settings") {
                        dismiss()
                        store.navigate(to: .cliMcp)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color(rgb: p.accent))
                }
                Spacer()
                FerroSecondaryButton(title: "Cancel", palette: p) { dismiss() }
                if tab == 0 {
                    let validRepo = (try? PathValidator.validateRepoFullName(repoFullName)) != nil
                    let cloneMissing = detectedLocalPath == nil && needsClone && clonePath.trimmingCharacters(in: .whitespaces).isEmpty
                    FerroPrimaryButton(
                        title: isSubmitting ? (needsClone ? "Cloning…" : "Linking…") : "Link Repo",
                        palette: p,
                        isDisabled: !validRepo || cloneMissing,
                        isLoading: isSubmitting
                    ) {
                        submitLinkExisting()
                    }
                } else {
                    let owner = createOwner.isEmpty ? (store.orgs.first?.login ?? store.githubUser) : createOwner
                    let validNew = (try? PathValidator.validateRepoFullName("\(owner)/\(createName)")) != nil
                    let cloneMissing = createCloneLocally && createCloneParent.trimmingCharacters(in: .whitespaces).isEmpty
                    FerroPrimaryButton(
                        title: isSubmitting ? "Creating…" : "Create & Link",
                        palette: p,
                        isDisabled: !canCreateRemotely || !validNew || cloneMissing,
                        isLoading: isSubmitting
                    ) {
                        submitCreateRepo(owner: owner)
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 600)
        .background(Color(rgb: p.bgSurface))
        .onAppear {
            if createOwner.isEmpty {
                createOwner = store.githubUser.isEmpty ? (store.orgs.first?.login ?? "") : store.githubUser
            }
            if createCloneParent.isEmpty && !createOwner.isEmpty {
                createCloneParent = defaultCloneParent(for: createOwner)
            }
        }
    }

    private func linkExistingTab(palette p: ThemePalette) -> some View {
        let matches = filteredRepos
        return VStack(alignment: .leading, spacing: 12) {
            // Owner / Organization filter lives strictly inside this resource selector.
            HStack(spacing: 8) {
                StudioMenuPicker(
                    selection: $selectedOwnerFilter,
                    options: ownerFilterOptions,
                    label: ownerFilterLabel,
                    palette: p
                )
                .frame(width: 190)
                .onChange(of: selectedOwnerFilter) { _, newOwner in
                    if newOwner != "__all__" && !store.availableRepos.contains(where: { $0.owner.lowercased() == newOwner.lowercased() }) {
                        Task { await store.loadRepos(owner: newOwner) }
                    }
                }

                if !store.activeProjectRecommendations.isEmpty {
                    FerroSecondaryButton(
                        title: "Recommended (\(store.activeProjectRecommendations.count))",
                        palette: p,
                        isActive: filterRecommendedOnly
                    ) {
                        filterRecommendedOnly.toggle()
                    }
                }

                TextField("Filter repositories…", text: $searchQuery)
                    .textFieldStyle(.roundedBorder)

                FerroSecondaryButton(title: "Refresh", palette: p, isDisabled: store.isLoadingRepos) {
                    Task {
                        if selectedOwnerFilter == "__all__" {
                            await store.refreshGitHub()
                        } else {
                            await store.loadRepos(owner: selectedOwnerFilter)
                        }
                    }
                }
            }

            // Whole-row repository browser
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if matches.isEmpty {
                        Text(store.githubUser.isEmpty
                             ? "Sign in with `gh auth login` to browse all accessible repositories."
                             : "No repositories match the selected owner and filter.")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .padding(14)
                    } else {
                        ForEach(matches.prefix(200)) { repo in
                            let isSelected = repoFullName.lowercased() == repo.nameWithOwner.lowercased()
                            let localURL = store.githubService.detectLocalCheckout(for: repo.nameWithOwner)
                            Button {
                                selectRepo(repo, localURL: localURL)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: isSelected ? "checkmark" : (repo.isPrivate ? "lock" : "book.closed"))
                                        .font(.system(size: 11.5, weight: isSelected ? .bold : .regular))
                                        .foregroundStyle(Color(rgb: isSelected ? p.accent : p.textMuted))
                                        .frame(width: 14)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(repo.nameWithOwner)
                                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium, design: .monospaced))
                                            .foregroundStyle(Color(rgb: p.textPrimary))
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        if !repo.description.isEmpty {
                                            Text(repo.description)
                                                .font(.system(size: 11))
                                                .foregroundStyle(Color(rgb: p.textMuted))
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 8)
                                    if localURL != nil {
                                        Text("Local")
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundStyle(Color(rgb: p.success))
                                    }
                                    if repo.isArchived {
                                        Text("Archived")
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(Color(rgb: p.textMuted))
                                    } else {
                                        Text(repo.defaultBranch)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(Color(rgb: p.textMuted))
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(isSelected ? Color(rgb: p.bgElevated) : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                            }
                            .buttonStyle(.plain)
                        }
                        if matches.count > 200 {
                            Text("Showing first 200 of \(matches.count). Narrow with the owner filter or search box.")
                                .font(.system(size: 11))
                                .foregroundStyle(Color(rgb: p.textMuted))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                        }
                    }
                }
                .padding(6)
            }
            .frame(height: 244)
            .background(Color(rgb: p.bgCanvas))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))

            DisclosureGroup("Enter owner/repo manually", isExpanded: $showManualEntry) {
                TextField("owner/repo", text: $repoFullName)
                    .textFieldStyle(.roundedBorder)
                    .padding(.top, 4)
                    .onChange(of: repoFullName) { _, newVal in
                        let found = store.githubService.detectLocalCheckout(for: newVal)
                        detectedLocalPath = found?.path
                        detectedStack = found.flatMap { store.githubService.detectRepoStack(at: $0) }
                    }
            }
            .font(.system(size: 11.5))
            .foregroundStyle(Color(rgb: p.textSecondary))

            if let local = detectedLocalPath {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle")
                            .foregroundStyle(Color(rgb: p.success))
                        Text("Local checkout found: \(local)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        FerroSecondaryButton(title: "Change…", palette: p) {
                            let panel = NSOpenPanel()
                            panel.canChooseDirectories = true
                            panel.canChooseFiles = false
                            if panel.runModal() == .OK, let url = panel.url {
                                detectedLocalPath = url.path
                                detectedStack = store.githubService.detectRepoStack(at: url)
                            }
                        }
                    }
                    if let stack = detectedStack {
                        Text("Detected: \(stack.displayName) (\(stack.reason)) · \(stack.syncPath)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(rgb: p.textMuted))
                    } else {
                        Text("Stack not detected automatically — can be configured later.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(rgb: p.textMuted))
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Clone locally into a folder", isOn: $needsClone)
                        .font(.system(size: 12))
                    if needsClone {
                        HStack(spacing: 8) {
                            TextField("/path/to/parent", text: $clonePath)
                                .textFieldStyle(.roundedBorder)
                            FerroSecondaryButton(title: "Choose…", palette: p) {
                                let panel = NSOpenPanel()
                                panel.canChooseDirectories = true
                                panel.canChooseFiles = false
                                panel.canCreateDirectories = true
                                if panel.runModal() == .OK, let url = panel.url {
                                    clonePath = url.path
                                }
                            }
                        }
                    }
                    Text("Runtime and integration target are detected automatically once cloned.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textMuted))
                }
            }
        }
    }

    private func createRepoTab(palette p: ThemePalette) -> some View {
        let owners = store.orgs.map(\.login)
        let ownerOptions = owners.isEmpty ? (store.githubUser.isEmpty ? [] : [store.githubUser]) : owners
        return VStack(alignment: .leading, spacing: 12) {
            if !canCreateRemotely {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(Color(rgb: p.warning))
                    Text("Read-only policy is active. Enable Storage Sync in Settings → CLI / MCP & Audit to create remote repositories.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(rgb: p.bgCanvas))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Owner / Organization")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    if ownerOptions.isEmpty {
                        TextField("owner", text: $createOwner)
                            .textFieldStyle(.roundedBorder)
                    } else {
                        StudioMenuPicker(
                            selection: $createOwner,
                            options: ownerOptions,
                            label: { $0 == store.githubUser ? "@\($0) (Personal)" : $0 },
                            palette: p
                        )
                        .onChange(of: createOwner) { _, newOwner in
                            createCloneParent = defaultCloneParent(for: newOwner)
                        }
                    }
                }
                .frame(width: 220)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Repository Name")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    TextField("my-design-app", text: $createName)
                        .textFieldStyle(.roundedBorder)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Description")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                TextField("Optional short description", text: $createDescription)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Visibility")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                Picker("Visibility", selection: $createPrivate) {
                    Text("Private").tag(true)
                    Text("Public").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)
            }

            Toggle("Clone locally after creating", isOn: $createCloneLocally)
                .font(.system(size: 12))
            if createCloneLocally {
                HStack(spacing: 8) {
                    TextField("/path/to/parent", text: $createCloneParent)
                        .textFieldStyle(.roundedBorder)
                    FerroSecondaryButton(title: "Choose…", palette: p) {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.canCreateDirectories = true
                        if panel.runModal() == .OK, let url = panel.url {
                            createCloneParent = url.path
                        }
                    }
                }
            }
        }
    }

    private func selectRepo(_ repo: GitHubRepoSummary, localURL: URL?) {
        repoFullName = repo.nameWithOwner
        errorText = nil
        if let localURL {
            detectedLocalPath = localURL.path
            detectedStack = store.githubService.detectRepoStack(at: localURL)
            needsClone = false
        } else {
            detectedLocalPath = nil
            detectedStack = nil
            if clonePath.isEmpty {
                clonePath = defaultCloneParent(for: repo.owner)
            }
        }
    }

    private func defaultCloneParent(for owner: String) -> String {
        let base = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent("GitHub", isDirectory: true)
        return owner.isEmpty ? base.path : base.appendingPathComponent(owner.lowercased(), isDirectory: true).path
    }

    private func submitLinkExisting() {
        Task {
            isSubmitting = true
            errorText = nil
            if let local = detectedLocalPath {
                store.linkGitHubRepo(fullName: repoFullName, platformTarget: detectedStack?.platformTarget, cloneDestination: local)
                isSubmitting = false
                dismiss()
                return
            }
            let parentURL = (needsClone && !clonePath.trimmingCharacters(in: .whitespaces).isEmpty)
                ? URL(fileURLWithPath: clonePath, isDirectory: true) : nil
            let res = await store.cloneAndLinkRepo(fullName: repoFullName, platformTarget: nil, cloneParent: parentURL)
            isSubmitting = false
            switch res {
            case .success:
                dismiss()
            case .failure(let err):
                errorText = err.errorDescription
            }
        }
    }

    private func submitCreateRepo(owner: String) {
        Task {
            isSubmitting = true
            errorText = nil
            let parentURL = (createCloneLocally && !createCloneParent.trimmingCharacters(in: .whitespaces).isEmpty)
                ? URL(fileURLWithPath: createCloneParent, isDirectory: true) : nil
            let res = await store.createAndLinkGitHubRepo(
                owner: owner,
                name: createName.trimmingCharacters(in: .whitespacesAndNewlines),
                description: createDescription,
                isPrivate: createPrivate,
                platformTarget: nil,
                cloneParent: parentURL
            )
            isSubmitting = false
            switch res {
            case .success:
                dismiss()
            case .failure(let err):
                errorText = err.errorDescription
            }
        }
    }
}

private struct ClaudeDesignImportSheet: View {
    @Bindable var store: StudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var tab: Int = 0
    @State private var selectedSystem: DiscoveredDesignSystem? = nil
    @State private var customName = ""
    @State private var selectedFileURL: URL? = nil
    @State private var pastedContent = ""
    @State private var mode: InheritanceMode = .linkedBase

    var body: some View {
        let p = store.activePalette
        let claudeConn = store.connectors.first(where: { $0.id == "claude-design" })
        let canImport: Bool = {
            if store.isImportingClaudeSystem { return false }
            switch tab {
            case 0: return selectedSystem != nil
            case 1: return selectedFileURL != nil
            default: return !pastedContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !PathValidator.slugify(customName).isEmpty
            }
        }()

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Import from Claude Design")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    if let claudeConn {
                        StatusTag(
                            claudeConn.status,
                            tone: claudeConn.isConnected ? Color(rgb: p.success) : Color(rgb: p.textSecondary),
                            cornerRadius: p.radiusSm
                        )
                    }
                }
                Spacer()
                FerroSecondaryButton(title: "Refresh", palette: p) {
                    store.refreshDiscoveredClaudeSystems()
                }
                FerroSecondaryButton(title: "Open claude.ai/design", palette: p) {
                    store.openConnectorPortal(id: "claude-design")
                }
            }

            Picker("Source", selection: $tab) {
                Text("Available in Claude").tag(0)
                Text("Handoff File / .zip").tag(1)
                Text("Paste Handoff").tag(2)
            }
            .pickerStyle(.segmented)

            if tab == 0 {
                VStack(alignment: .leading, spacing: 8) {
                    if store.discoveredClaudeSystems.isEmpty {
                        Text("No local Claude design-system plugins, repo DESIGN.md files, or ~/Downloads/*.zip handoff bundles found yet.")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(rgb: p.bgCanvas))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    } else {
                        ScrollView {
                            VStack(spacing: 6) {
                                ForEach(store.discoveredClaudeSystems) { item in
                                    let isSelected = selectedSystem?.id == item.id && selectedSystem?.rootPath == item.rootPath
                                    Button {
                                        selectedSystem = item
                                        customName = item.name
                                    } label: {
                                        HStack(spacing: 10) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(item.name)
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                                Text(item.summary)
                                                    .font(.system(size: 11.5))
                                                    .foregroundStyle(Color(rgb: p.textSecondary))
                                            }
                                            Spacer()
                                            StatusTag(item.sourceLabel, tone: Color(rgb: p.textSecondary), isStatus: false, cornerRadius: p.radiusSm)
                                        }
                                        .padding(10)
                                        .background(isSelected ? Color(rgb: p.bgElevated) : Color(rgb: p.bgCanvas))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: p.radiusSm + 2)
                                                .stroke(isSelected ? Color(rgb: p.accent) : Color(rgb: p.borderSubtle), lineWidth: 1)
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(maxHeight: 236)
                    }
                    Text("Auto-discovers Claude plugins, repo DESIGN.md files, and ~/Downloads/*.zip handoff bundles. For cloud-only systems on claude.ai/design, export a zip and drop it into Handoff File / .zip.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textMuted))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("System Name (optional override)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        TextField("System name", text: $customName)
                            .textFieldStyle(.roundedBorder)
                    }
                }
            } else if tab == 1 {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Select a downloaded Claude Design handoff (.zip, folder), .ferro-ds bundle, standalone .html, .css, DESIGN.md, or DTCG .json.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    HStack(spacing: 10) {
                        FerroSecondaryButton(title: "Choose Handoff Bundle / File…", palette: p) {
                            let panel = NSOpenPanel()
                            panel.canChooseFiles = true
                            panel.canChooseDirectories = true
                            panel.allowsMultipleSelection = false
                            if panel.runModal() == .OK, let url = panel.url {
                                selectedFileURL = url
                                if customName.isEmpty {
                                    customName = url.deletingPathExtension().lastPathComponent
                                        .replacingOccurrences(of: "-", with: " ")
                                        .capitalized
                                }
                            }
                        }
                        if let selectedFileURL {
                            Text(selectedFileURL.lastPathComponent)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                                .lineLimit(1)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("System Name")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        TextField("System name", text: $customName)
                            .textFieldStyle(.roundedBorder)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("System Name")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        TextField("Imported System", text: $customName)
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Paste DESIGN.md, CSS custom properties, HTML handoff, or DTCG JSON")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        TextEditor(text: $pastedContent)
                            .font(.system(size: 11.5, design: .monospaced))
                            .frame(height: 150)
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Inheritance Mode")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                StudioMenuPicker(
                    selection: $mode,
                    options: [InheritanceMode.linkedBase, InheritanceMode.fork],
                    label: { $0.label },
                    palette: p
                )
            }

            if let err = store.claudeImportError {
                Text(err)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.danger))
            }

            HStack {
                Spacer()
                FerroSecondaryButton(title: "Cancel", palette: p) { dismiss() }
                FerroPrimaryButton(
                    title: store.isImportingClaudeSystem ? "Importing…" : "Import System",
                    palette: p,
                    isDisabled: !canImport,
                    isLoading: store.isImportingClaudeSystem
                ) {
                    Task {
                        let ok: Bool
                        switch tab {
                        case 0:
                            if let item = selectedSystem {
                                ok = store.importDiscoveredClaudeSystem(item, customName: customName.isEmpty ? nil : customName, mode: mode)
                            } else { ok = false }
                        case 1:
                            if let url = selectedFileURL {
                                ok = await store.importClaudeHandoffURL(url, customName: customName.isEmpty ? nil : customName, mode: mode)
                            } else { ok = false }
                        default:
                            ok = await store.importPastedClaudeHandoff(pastedContent, name: customName, mode: mode)
                        }
                        if ok {
                            dismiss()
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 560)
        .background(Color(rgb: p.bgSurface))
        .onAppear {
            store.claudeImportError = nil
            store.refreshDiscoveredClaudeSystems()
            if selectedSystem == nil {
                selectedSystem = store.discoveredClaudeSystems.first
                if let first = selectedSystem, customName.isEmpty {
                    customName = first.name
                }
            }
        }
    }
}
