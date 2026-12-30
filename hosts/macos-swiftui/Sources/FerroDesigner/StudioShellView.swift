import SwiftUI
import FerroDesignerKit

struct StudioShellView: View {
    @Bindable var store: StudioStore
    @State private var modelPickerOpen = false

    var body: some View {
        let p = store.activePalette
        VStack(spacing: 0) {
            // Single clean top bar
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    BezierBrandMark(accent: Color(rgb: p.accent))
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
                    ForEach(store.projects) { proj in
                        Button(proj.name) {
                            store.activeProjectID = proj.id
                            store.navigate(to: .projects)
                        }
                    }
                    Divider()
                    Button("+ New Project") { store.showNewProjectSheet = true }
                    Button("Link GitHub Repo…") { store.showLinkRepoSheet = true }
                } label: {
                    Text("\(store.activeProject.name) ▾")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                // Design System Dropdown
                Menu {
                    ForEach(store.designSystems) { ds in
                        Button(ds.name) {
                            store.activeDesignSystemID = ds.id
                            store.navigate(to: .designSystem)
                        }
                    }
                    Divider()
                    Button("Import from Claude Design…") { store.showClaudeImportSheet = true }
                    Divider()
                    ForEach(ThemePaletteID.allCases) { tid in
                        Button("Palette: \(ThemePalette.resolve(tid).name)") {
                            store.setPalette(tid)
                        }
                    }
                } label: {
                    Text("\(store.activeDesignSystem.name) ▾")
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
                    StatusTag("@\(store.githubUser)", tone: Color(rgb: p.textSecondary), isStatus: false)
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
            BottomAssistantDock(store: store, modelPickerOpen: $modelPickerOpen)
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
    @Binding var modelPickerOpen: Bool

    var body: some View {
        let p = store.activePalette
        VStack(spacing: 0) {
            if store.aiDrawerOpen {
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
                                                StatusTag("Applied", tone: Color(rgb: p.success))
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
                        }
                    }
                    .padding(14)
                }
                .frame(height: 190)
                .background(Color(rgb: p.bgSurface))
                .overlay(alignment: .top) {
                    Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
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
                    ForEach(store.providerGroups) { group in
                        Section(group.provider) {
                            ForEach(group.models) { model in
                                Button {
                                    store.selectedModelID = model.id
                                } label: {
                                    let suffix = model.tag.isEmpty ? "" : " · \(model.tag)"
                                    Text("\(model.label)\(suffix)")
                                }
                            }
                        }
                    }
                } label: {
                    Text("\(store.selectedModelDisplay) ▾")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(rgb: p.bgElevated))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                if store.screen != .assetForge {
                    Menu {
                        ForEach(ExecutionMode.allCases) { md in
                            Button(md.label) { store.executionMode = md }
                        }
                    } label: {
                        Text("Mode: \(store.executionMode.label) ▾")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                Button {
                    store.submitAssistantPrompt()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color(rgb: p.accentFg))
                        .frame(width: 26, height: 26)
                        .background(Color(rgb: p.accent))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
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
        VStack(alignment: .leading, spacing: 14) {
            Text("New Project")
                .font(.system(size: 17, weight: .bold))
            VStack(alignment: .leading, spacing: 4) {
                Text("Project Name")
                    .font(.system(size: 12, weight: .medium))
                TextField("e.g. Ferro Commerce", text: $name)
                    .textFieldStyle(.roundedBorder)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Create Project") {
                    store.createProject(name: name, designSystemId: store.activeDesignSystemID)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
    }
}

private struct LinkGitHubRepoSheet: View {
    @Bindable var store: StudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var repoFullName = "Helms-AI/"
    @State private var platformTarget = "web-react"
    @State private var needsClone = true
    @State private var clonePath = "~/GitHub/Helms-AI/"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Link GitHub Repository")
                .font(.system(size: 17, weight: .bold))
            VStack(alignment: .leading, spacing: 4) {
                Text("Repository (org/name)")
                    .font(.system(size: 12, weight: .medium))
                TextField("Helms-AI/my-app", text: $repoFullName)
                    .textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Platform Target")
                    .font(.system(size: 12, weight: .medium))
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
            Toggle("Not cloned locally yet — specify clone destination", isOn: $needsClone)
                .font(.system(size: 12))
            if needsClone {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Clone Destination Path")
                        .font(.system(size: 12, weight: .medium))
                    TextField("~/GitHub/org/repo", text: $clonePath)
                        .textFieldStyle(.roundedBorder)
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Link Repo") {
                    store.linkGitHubRepo(
                        fullName: repoFullName,
                        platformTarget: platformTarget,
                        cloneDestination: needsClone ? clonePath : nil
                    )
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

private struct ClaudeDesignImportSheet: View {
    @Bindable var store: StudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Acme Product System"
    @State private var sourceId = "ds_claude_01"
    @State private var mode: InheritanceMode = .linkedBase

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Import from Claude Design")
                .font(.system(size: 17, weight: .bold))
            Text("Uses OAuth 2.0 PKCE (S256) with local CLI fallback. Tokens stay protected in macOS Keychain.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text("System Name")
                    .font(.system(size: 12, weight: .medium))
                TextField("Acme Product System", text: $name)
                    .textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Upstream System ID")
                    .font(.system(size: 12, weight: .medium))
                TextField("ds_claude_01", text: $sourceId)
                    .textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Inheritance Mode")
                    .font(.system(size: 12, weight: .medium))
                Picker("Mode", selection: $mode) {
                    Text("Linked Base (Track Upstream)").tag(InheritanceMode.linkedBase)
                    Text("Fork (Independent Copy)").tag(InheritanceMode.fork)
                }
                .labelsHidden()
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Import Base") {
                    store.importClaudeDesignBase(name: name, sourceId: sourceId, mode: mode)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
