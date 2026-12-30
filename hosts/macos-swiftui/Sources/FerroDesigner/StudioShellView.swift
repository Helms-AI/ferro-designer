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
                                store.activeProjectID = proj.id
                                store.persistSettings()
                                store.navigate(to: .projects)
                            }
                        }
                    }
                    Divider()
                    Button("+ New Project") { store.showNewProjectSheet = true }
                    Button("Link GitHub Repo…") { store.showLinkRepoSheet = true }
                        .disabled(store.activeProject == nil)
                } label: {
                    Text("\(store.activeProject?.name ?? "No Project") ▾")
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
                                store.activeDesignSystemID = ds.id
                                store.persistSettings()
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
                    Text("\(store.activeDesignSystem?.name ?? "No System") ▾")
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

                // GitHub identity + Settings menu
                HStack(spacing: 8) {
                    StatusTag(
                        store.githubUser.isEmpty ? "GitHub: signed out" : "@\(store.githubUser)",
                        tone: Color(rgb: p.textSecondary),
                        isStatus: false,
                        cornerRadius: p.radiusSm
                    )
                    Menu {
                        Button("Capability Router") { store.navigate(to: .router) }
                        Button("Connectors") { store.navigate(to: .connectors) }
                        Button("Storage") { store.navigate(to: .storage) }
                        Button("CLI / MCP & Audit") { store.navigate(to: .cliMcp) }
                    } label: {
                        Text("Settings ▾")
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

            // Active workspace surface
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Persistent Global Workshop-Style Bottom AI Assistant Dock
            BottomAssistantDock(store: store)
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
    }
}

private struct BottomAssistantDock: View {
    @Bindable var store: StudioStore

    var body: some View {
        let p = store.activePalette
        VStack(spacing: 0) {
            if store.aiDrawerOpen && !store.messages.isEmpty {
                VStack(spacing: 0) {
                    HStack {
                        Text("Conversation")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textMuted))
                        Spacer()
                        Button("Clear") {
                            store.clearAssistantThread()
                        }
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(alignment: .top) {
                        Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
                    }

                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(store.messages) { msg in
                                    HStack {
                                        if msg.isUser { Spacer(minLength: 80) }
                                        VStack(alignment: msg.isUser ? .trailing : .leading, spacing: 5) {
                                            Text("\(msg.author) · \(msg.modelLabel)")
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(Color(rgb: p.textMuted))
                                            Text(msg.text)
                                                .font(.system(size: 12.5))
                                                .foregroundStyle(Color(rgb: p.textPrimary))
                                                .textSelection(.enabled)
                                                .padding(10)
                                                .background(msg.isUser ? Color(rgb: p.bgElevated) : Color(rgb: p.bgCanvas))
                                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                                .clipShape(RoundedRectangle(cornerRadius: 8))

                                            if let prop = msg.proposal {
                                                HStack(spacing: 10) {
                                                    VStack(alignment: .leading, spacing: 2) {
                                                        Text(prop.title)
                                                            .font(.system(size: 12, weight: .semibold))
                                                            .foregroundStyle(Color(rgb: p.textPrimary))
                                                        Text(prop.detail)
                                                            .font(.system(size: 11))
                                                            .foregroundStyle(Color(rgb: p.textSecondary))
                                                    }
                                                    Spacer()
                                                    if prop.applied {
                                                        StatusTag("Applied", tone: Color(rgb: p.success), cornerRadius: p.radiusSm)
                                                    } else {
                                                        FerroSecondaryButton(title: "Apply", palette: p) {
                                                            store.applyProposal(prop.id)
                                                        }
                                                    }
                                                }
                                                .padding(10)
                                                .background(Color(rgb: p.bgElevated))
                                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(rgb: p.borderStrong), lineWidth: 1))
                                            }
                                        }
                                        if !msg.isUser { Spacer(minLength: 80) }
                                    }
                                    .id(msg.id)
                                }
                            }
                            .padding(14)
                        }
                        .onChange(of: store.messages.count) { _, _ in
                            if let lastID = store.messages.last?.id {
                                withAnimation(.easeOut(duration: 0.15)) {
                                    proxy.scrollTo(lastID, anchor: .bottom)
                                }
                            }
                        }
                    }
                    .frame(height: 180)
                    .background(Color(rgb: p.bgSurface))
                }
            }

            // Docked Composer Bar
            HStack(spacing: 10) {
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        store.aiDrawerOpen.toggle()
                    }
                } label: {
                    Image(systemName: store.aiDrawerOpen ? "chevron.down" : "chevron.up")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)

                TextField(store.screen == .assetForge ? "Describe an object to generate…" : "Ask anything…", text: $store.aiInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                    .onSubmit { store.submitAssistantPrompt() }

                // Provider-alphabetized, latest-models-first picker
                Menu {
                    if store.providerGroups.isEmpty {
                        Text("No harnesses detected")
                    } else {
                        ForEach(store.providerGroups) { group in
                            Section(group.provider) {
                                ForEach(group.models) { model in
                                    Button {
                                        store.selectModel(model)
                                    } label: {
                                        let suffix = model.tag.isEmpty ? "" : " · \(model.tag)"
                                        Text("\(model.label)\(suffix)")
                                    }
                                }
                            }
                        }
                    }
                    Divider()
                    Button("Refresh Harnesses") {
                        Task { await store.refreshHarnesses() }
                    }
                } label: {
                    Text("\(store.selectedModelDisplay) ▾")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(rgb: p.bgElevated))
                        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                // Dynamic effort selector populated from models-v1 effort.values
                if !store.selectedModelEffortOptions.isEmpty {
                    Menu {
                        ForEach(store.selectedModelEffortOptions, id: \.self) { eff in
                            Button(eff.capitalized) {
                                store.aiEffort = eff
                                store.persistSettings()
                            }
                        }
                    } label: {
                        Text("\(store.aiEffort.isEmpty ? "Effort" : store.aiEffort.capitalized) ▾")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                if store.screen != .assetForge {
                    Menu {
                        ForEach(ExecutionMode.allCases) { md in
                            Button(md.label) {
                                store.executionMode = md
                                store.persistSettings()
                            }
                        }
                    } label: {
                        Text("Mode: \(store.executionMode.label) ▾")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                if store.isBusy {
                    Button {
                        store.cancelAssistant()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color(rgb: p.accentFg))
                            .frame(width: 26, height: 26)
                            .background(Color(rgb: p.accent))
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                    }
                    .buttonStyle(.plain)
                    .help("Stop generation")
                } else {
                    Button {
                        store.submitAssistantPrompt()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color(rgb: p.accentFg))
                            .frame(width: 26, height: 26)
                            .background(Color(rgb: p.accent).opacity(store.aiInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1.0))
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.aiInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color(rgb: p.bgSurface))
            .overlay(alignment: .top) {
                Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
            }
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
    @State private var repoFullName = ""
    @State private var platformTarget = "web-react"
    @State private var needsClone = false
    @State private var clonePath = ""
    @State private var isCloning = false
    @State private var errorText: String? = nil

    var body: some View {
        let p = store.activePalette
        let validRepo = (try? PathValidator.validateRepoFullName(repoFullName)) != nil
        VStack(alignment: .leading, spacing: 14) {
            Text("Link GitHub Repository")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color(rgb: p.textPrimary))

            if !store.availableRepos.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Detected GitHub Repositories")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    Picker("Repository", selection: $repoFullName) {
                        Text("Select or type below…").tag("")
                        ForEach(store.availableRepos) { repo in
                            Text(repo.nameWithOwner).tag(repo.nameWithOwner)
                        }
                    }
                    .labelsHidden()
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Repository (owner/name)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                TextField("owner/repo", text: $repoFullName)
                    .textFieldStyle(.roundedBorder)
                if !repoFullName.isEmpty && !validRepo {
                    Text("Expected owner/repo without traversal segments.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.danger))
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Platform Target")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                Picker("Target", selection: $platformTarget) {
                    Text("macOS · SwiftUI").tag("macos-swiftui")
                    Text("Ferro UI").tag("ferro-ui")
                    Text("Windows · WinUI 3").tag("windows-winui3")
                    Text("Linux · GTK4").tag("linux-gtk4")
                    Text("Web · React").tag("web-react")
                    Text("iOS / Android").tag("ios-android")
                }
                .labelsHidden()
            }
            Toggle("Clone locally into a folder", isOn: $needsClone)
                .font(.system(size: 12))
            if needsClone {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Clone Parent Folder")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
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
            }
            if let errorText {
                Text(errorText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.danger))
            }
            HStack {
                Spacer()
                FerroSecondaryButton(title: "Cancel", palette: p) { dismiss() }
                FerroPrimaryButton(
                    title: isCloning ? "Cloning…" : "Link Repo",
                    palette: p,
                    isDisabled: !validRepo || (needsClone && clonePath.trimmingCharacters(in: .whitespaces).isEmpty),
                    isLoading: isCloning
                ) {
                    Task {
                        isCloning = true
                        errorText = nil
                        let parentURL = (needsClone && !clonePath.trimmingCharacters(in: .whitespaces).isEmpty)
                            ? URL(fileURLWithPath: clonePath, isDirectory: true) : nil
                        let res = await store.cloneAndLinkRepo(fullName: repoFullName, platformTarget: platformTarget, cloneParent: parentURL)
                        isCloning = false
                        switch res {
                        case .success:
                            dismiss()
                        case .failure(let err):
                            errorText = err.errorDescription
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(Color(rgb: p.bgSurface))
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
                        Text("No local Claude design-system plugins or repo DESIGN.md files found yet.")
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
                        .frame(maxHeight: 190)
                    }
                    Text("Cloud systems on claude.ai/design have no public list API yet. Open claude.ai/design, export a handoff bundle, and drop it into Handoff File / .zip.")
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
                Picker("Mode", selection: $mode) {
                    Text("Linked Base (Track Upstream)").tag(InheritanceMode.linkedBase)
                    Text("Fork (Independent Copy)").tag(InheritanceMode.fork)
                }
                .labelsHidden()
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
