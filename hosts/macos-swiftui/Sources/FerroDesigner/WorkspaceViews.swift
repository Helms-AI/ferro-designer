import SwiftUI
import WebKit
import AppKit
import UniformTypeIdentifiers
import FerroDesignerKit

// MARK: - Projects & GitHub Multi-Repo Sync

struct ProjectsView: View {
    @Bindable var store: StudioStore

    var body: some View {
        let p = store.activePalette
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.activeProject?.name ?? "Projects")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text(subtitleText)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    Spacer()
                    FerroSecondaryButton(title: store.isRefreshingGitHub ? "Refreshing…" : "Refresh GitHub", palette: p, isDisabled: store.isRefreshingGitHub) {
                        Task { await store.refreshGitHub() }
                    }
                    if store.activeProject == nil {
                        FerroPrimaryButton(title: "New Project", palette: p) {
                            store.showNewProjectSheet = true
                        }
                    } else {
                        FerroSecondaryButton(title: "Link GitHub Repo…", palette: p) {
                            store.showLinkRepoSheet = true
                        }
                        FerroPrimaryButton(
                            title: "Sync Design to Repos",
                            palette: p,
                            isDisabled: (store.activeProject?.repos.isEmpty ?? true) || store.activeDesignSystem == nil
                        ) {
                            Task { await store.syncActiveProjectToRepos() }
                        }
                    }
                }

                if let ghError = store.githubError {
                    HStack(spacing: 10) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(Color(rgb: p.warning))
                        Text(ghError)
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Spacer()
                    }
                    .padding(12)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                }

                if !store.lastSyncMessage.isEmpty {
                    Text(store.lastSyncMessage)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }

                // Accessible Organizations (adaptive grid, never clips)
                VStack(alignment: .leading, spacing: 10) {
                    Text("ACCESSIBLE ORGANIZATIONS")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color(rgb: p.textMuted))
                    if store.orgs.isEmpty {
                        Text("Sign in with `gh auth login` to load your GitHub organizations and repositories.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                            ForEach(store.orgs) { org in
                                HStack(spacing: 10) {
                                    Image(systemName: org.role == "Personal" ? "person.crop.circle" : "building.2")
                                        .foregroundStyle(Color(rgb: p.accent))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(org.login)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(Color(rgb: p.textPrimary))
                                        Text(org.role)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(Color(rgb: p.textSecondary))
                                    }
                                    Spacer()
                                }
                                .padding(12)
                                .background(Color(rgb: p.bgSurface))
                                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
                            }
                        }
                    }
                }

                // Linked Repositories
                VStack(alignment: .leading, spacing: 10) {
                    Text("LINKED REPOSITORIES")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color(rgb: p.textMuted))
                    if store.activeProject == nil {
                        Text("Create a project to link repositories and synchronize design tokens.")
                            .font(.system(size: 13))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    } else if (store.activeProject?.repos ?? []).isEmpty {
                        Text("No repositories linked yet. Click Link GitHub Repo… to attach a repo and optionally clone it locally.")
                            .font(.system(size: 13))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    } else {
                        ForEach(store.activeProject?.repos ?? []) { repo in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(repo.fullName)
                                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                    Text(repo.localPath ?? "Not cloned locally yet · \(repo.syncPath)")
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textMuted))
                                }
                                Spacer()
                                StatusTag(repo.platformTarget, tone: Color(rgb: p.textSecondary), isStatus: false, cornerRadius: p.radiusSm)
                                StatusTag(
                                    repo.syncStatus,
                                    tone: repo.syncStatus == "In Sync" ? Color(rgb: p.success) : Color(rgb: p.warning),
                                    cornerRadius: p.radiusSm
                                )
                                FerroSecondaryButton(title: "Sync PR", palette: p, isDisabled: store.activeDesignSystem == nil) {
                                    Task { await store.syncRepo(repo.fullName) }
                                }
                            }
                            .padding(12)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
                        }
                    }
                }
            }
            .padding(24)
        }
        .background(Color(rgb: p.bgCanvas))
    }

    private var subtitleText: String {
        let dsPart = store.activeDesignSystem.map { "\($0.name) v\($0.version)" } ?? "No design system"
        let ghPart = store.githubUser.isEmpty ? "GitHub signed out" : "GitHub @\(store.githubUser)"
        return "Bound design system: \(dsPart) · \(ghPart)"
    }
}

// MARK: - Claude-Modeled 5-Section Design System Studio (Full CRUD)

struct DesignSystemView: View {
    @Bindable var store: StudioStore
    private let sections = ["Principles & Brand", "Tokens", "Typography & Scales", "Components & Variants", "Sync & Export"]

    @State private var newPrinciple = ""
    @State private var newTokenTier: TokenTier = .semantic
    @State private var newTokenName = ""
    @State private var newTokenType = "color"
    @State private var newTokenValue = ""
    @State private var newTypeRole = ""
    @State private var newTypeFamily = "System UI"
    @State private var newTypeSize = "14"
    @State private var newTypeWeight = "400"
    @State private var newCompName = ""
    @State private var newCompTier = "atom"
    @State private var newCompStates = "default, hover, focus, disabled"

    var body: some View {
        let p = store.activePalette
        if let ds = store.activeDesignSystem {
            HStack(spacing: 0) {
                // Left section rail
                VStack(alignment: .leading, spacing: 4) {
                    Text(ds.name)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                        .lineLimit(1)
                    ForEach(Array(sections.enumerated()), id: \.offset) { idx, title in
                        Button {
                            store.designSystemSection = idx
                        } label: {
                            HStack {
                                Text(title)
                                    .font(.system(size: 12.5, weight: store.designSystemSection == idx ? .semibold : .regular))
                                    .foregroundStyle(store.designSystemSection == idx ? Color(rgb: p.textPrimary) : Color(rgb: p.textSecondary))
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(store.designSystemSection == idx ? Color(rgb: p.bgElevated) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                        }
                        .buttonStyle(.plain)
                    }

                    Divider().overlay(Color(rgb: p.borderSubtle)).padding(.vertical, 10)

                    Text("ACTIVE PALETTE")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .padding(.horizontal, 12)
                    ForEach(ThemePaletteID.allCases) { tid in
                        let tp = ThemePalette.resolve(tid)
                        Button {
                            store.setPalette(tid)
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(Color(rgb: tp.accent))
                                    .frame(width: 9, height: 9)
                                Text(tp.name)
                                    .font(.system(size: 12))
                                    .foregroundStyle(store.paletteID == tid ? Color(rgb: p.textPrimary) : Color(rgb: p.textSecondary))
                                Spacer()
                                Text(String(format: "%.1f:1", tp.textOnCanvasContrast))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.success))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(store.paletteID == tid ? Color(rgb: p.bgElevated) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(10)
                .frame(width: 230)
                .background(Color(rgb: p.bgSurface))
                .overlay(alignment: .trailing) {
                    Rectangle().fill(Color(rgb: p.borderSubtle)).frame(width: 1)
                }

                // Right section editor
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(sections[store.designSystemSection])
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                Text(ds.origin.map { "Origin: Claude Design · \($0.inheritanceMode.rawValue)" } ?? "Local .ferro-ds/ bundle · v\(ds.version)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                            }
                            Spacer()
                            StatusTag(wcagLabel(palette: p), tone: p.passesWCAG ? Color(rgb: p.success) : Color(rgb: p.warning), cornerRadius: p.radiusSm)
                            FerroPrimaryButton(title: "Save Bundle", palette: p) {
                                store.saveActiveDesignSystemToDisk()
                            }
                        }

                        if store.designSystemSection == 0 {
                            principlesSection(ds: ds, palette: p)
                        } else if store.designSystemSection == 1 {
                            tokensSection(ds: ds, palette: p)
                        } else if store.designSystemSection == 2 {
                            typeSection(ds: ds, palette: p)
                        } else if store.designSystemSection == 3 {
                            componentsSection(ds: ds, palette: p)
                        } else {
                            exportSection(ds: ds, palette: p)
                        }
                    }
                    .padding(24)
                }
                .background(Color(rgb: p.bgCanvas))
            }
        } else {
            VStack(spacing: 14) {
                Text("No design system loaded")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                Text("Start from a blank system, load the Ferro Core template, or import from Claude Design.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                HStack(spacing: 10) {
                    FerroSecondaryButton(title: "New Blank System", palette: p) {
                        store.createBlankDesignSystem(name: "Design System 1")
                    }
                    FerroPrimaryButton(title: "Start from Ferro Core", palette: p) {
                        store.createDesignSystemFromTemplate(name: "Ferro Core")
                    }
                    FerroSecondaryButton(title: "Import…", palette: p) {
                        store.showClaudeImportSheet = true
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(rgb: p.bgCanvas))
        }
    }

    private func principlesSection(ds: DesignSystemModel, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(ds.principles.enumerated()), id: \.offset) { idx, rule in
                HStack(spacing: 12) {
                    Text(String(format: "%02d", idx + 1))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.accent))
                    Text(rule)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Spacer()
                    Button {
                        store.updateActiveDesignSystem { model in
                            if idx < model.principles.count { model.principles.remove(at: idx) }
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(rgb: p.textMuted))
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            }
            HStack(spacing: 8) {
                TextField("Add design principle…", text: $newPrinciple)
                    .textFieldStyle(.roundedBorder)
                FerroSecondaryButton(title: "Add", palette: p, isDisabled: newPrinciple.trimmingCharacters(in: .whitespaces).isEmpty) {
                    let rule = newPrinciple.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !rule.isEmpty else { return }
                    store.updateActiveDesignSystem { $0.principles.append(rule) }
                    newPrinciple = ""
                }
            }
        }
    }

    private func tokensSection(ds: DesignSystemModel, palette p: ThemePalette) -> some View {
        let canvasHex = ds.resolvedColorHex(named: "color.canvas", fallback: p.bgCanvas.hexString)
        let canvasRGB = PaletteRGB(hex: canvasHex)
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(TokenTier.allCases, id: \.self) { tier in
                Text(tier.label.uppercased())
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(Color(rgb: p.textMuted))
                ForEach(ds.tokens.filter { $0.tier == tier }) { tok in
                    let resolved = tok.dtcgType == "color" ? ds.resolvedColorHex(named: tok.name, fallback: tok.value) : tok.value
                    HStack(spacing: 10) {
                        Text(tok.name)
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Spacer()
                        if tok.dtcgType == "color", resolved.hasPrefix("#") {
                            let ratio = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: resolved), canvasRGB)
                            Text(String(format: "%.1f:1", ratio))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(ratio >= 4.5 ? Color(rgb: p.success) : Color(rgb: p.textMuted))
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color(rgb: PaletteRGB(hex: resolved)))
                                .frame(width: 16, height: 16)
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(rgb: p.borderStrong), lineWidth: 1))
                        }
                        Text(tok.value)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        Button {
                            store.updateActiveDesignSystem { model in
                                model.tokens.removeAll { $0.name == tok.name }
                            }
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11))
                                .foregroundStyle(Color(rgb: p.textMuted))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(10)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                }
            }
            // Add token row
            HStack(spacing: 8) {
                Picker("Tier", selection: $newTokenTier) {
                    ForEach(TokenTier.allCases, id: \.self) { t in Text(t.label).tag(t) }
                }
                .labelsHidden()
                .frame(width: 110)
                TextField("token.name", text: $newTokenName)
                    .textFieldStyle(.roundedBorder)
                Picker("Type", selection: $newTokenType) {
                    Text("color").tag("color")
                    Text("dimension").tag("dimension")
                    Text("fontFamily").tag("fontFamily")
                }
                .labelsHidden()
                .frame(width: 105)
                TextField("#dc2626 or 12px", text: $newTokenValue)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
                FerroSecondaryButton(
                    title: "Add",
                    palette: p,
                    isDisabled: newTokenName.trimmingCharacters(in: .whitespaces).isEmpty || newTokenValue.trimmingCharacters(in: .whitespaces).isEmpty
                ) {
                    let name = newTokenName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let val = newTokenValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    store.updateActiveDesignSystem { model in
                        model.tokens.removeAll { $0.name == name }
                        model.tokens.append(DesignToken(tier: newTokenTier, name: name, dtcgType: newTokenType, value: val))
                    }
                    newTokenName = ""
                    newTokenValue = ""
                }
            }
        }
    }

    private func typeSection(ds: DesignSystemModel, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(ds.typeScale) { entry in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.role)
                            .font(.system(size: CGFloat(min(26, entry.sizePx)), weight: entry.weight >= 600 ? .bold : .regular))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text("\(entry.family) · \(entry.sizePx)px · weight \(entry.weight) · \(entry.lineHeightPct)%")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    Spacer()
                    Button {
                        store.updateActiveDesignSystem { model in
                            model.typeScale.removeAll { $0.role == entry.role }
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(rgb: p.textMuted))
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            }
            HStack(spacing: 8) {
                TextField("Role", text: $newTypeRole).textFieldStyle(.roundedBorder)
                TextField("Family", text: $newTypeFamily).textFieldStyle(.roundedBorder).frame(width: 130)
                TextField("px", text: $newTypeSize).textFieldStyle(.roundedBorder).frame(width: 60)
                TextField("wt", text: $newTypeWeight).textFieldStyle(.roundedBorder).frame(width: 60)
                FerroSecondaryButton(title: "Add", palette: p, isDisabled: newTypeRole.trimmingCharacters(in: .whitespaces).isEmpty) {
                    let role = newTypeRole.trimmingCharacters(in: .whitespacesAndNewlines)
                    let px = Int(newTypeSize) ?? 14
                    let wt = Int(newTypeWeight) ?? 400
                    store.updateActiveDesignSystem { model in
                        model.typeScale.removeAll { $0.role == role }
                        model.typeScale.append(TypeScaleEntry(role: role, family: newTypeFamily, sizePx: px, weight: wt, lineHeightPct: 145))
                    }
                    newTypeRole = ""
                }
            }
        }
    }

    private func componentsSection(ds: DesignSystemModel, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(ds.components) { comp in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(comp.name)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text("States: \(comp.states.joined(separator: " · ")) · Collapse < \(comp.collapsePx)px")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    Spacer()
                    StatusTag(comp.tierLabel, tone: Color(rgb: p.textSecondary), isStatus: false, cornerRadius: p.radiusSm)
                    Button {
                        store.updateActiveDesignSystem { model in
                            model.components.removeAll { $0.name == comp.name }
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(rgb: p.textMuted))
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            }
            HStack(spacing: 8) {
                TextField("Component name", text: $newCompName).textFieldStyle(.roundedBorder)
                Picker("Tier", selection: $newCompTier) {
                    Text("atom").tag("atom")
                    Text("molecule").tag("molecule")
                    Text("organism").tag("organism")
                }
                .labelsHidden()
                .frame(width: 110)
                TextField("States", text: $newCompStates).textFieldStyle(.roundedBorder)
                FerroSecondaryButton(title: "Add", palette: p, isDisabled: newCompName.trimmingCharacters(in: .whitespaces).isEmpty) {
                    let name = newCompName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let states = newCompStates.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                    store.updateActiveDesignSystem { model in
                        model.components.removeAll { $0.name == name }
                        model.components.append(ComponentSpec(name: name, tierLabel: newCompTier, states: states, collapsePx: 320, roleContract: name.lowercased()))
                    }
                    newCompName = ""
                }
            }
        }
    }

    private func exportSection(ds: DesignSystemModel, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(ds.exportTargets.count) Cross-Platform Export Targets")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(rgb: p.textPrimary))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 10)], spacing: 10) {
                ForEach(ds.exportTargets, id: \.self) { target in
                    HStack {
                        Text(target)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Spacer()
                        FerroSecondaryButton(title: "Export", palette: p) {
                            let panel = NSSavePanel()
                            panel.nameFieldStringValue = "\(ds.id)-\(target).\(exportExt(for: target))"
                            if panel.runModal() == .OK, let url = panel.url {
                                try? store.exportActiveDesignSystem(target: target, to: url)
                            }
                        }
                    }
                    .padding(10)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                }
            }
            if !store.lastExportStatus.isEmpty {
                Text(store.lastExportStatus)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.success))
            }
        }
    }

    private func exportExt(for target: String) -> String {
        switch target {
        case "dtcg-json", "three-3d", "widget-catalog": return "json"
        case "tailwind-v4", "react-ts": return "css"
        case "swiftui": return "swift"
        case "ferro-ui": return "ferro"
        case "html-pdf": return "html"
        default: return "txt"
        }
    }

    private func wcagLabel(palette p: ThemePalette) -> String {
        if p.textOnCanvasContrast >= 7.0 && p.accentButtonContrast >= 7.0 { return "WCAG AAA" }
        if p.passesWCAG { return "WCAG AA" }
        return "Contrast Fail"
    }
}

// MARK: - App Designer (Live Token & Component Specimen, Zero Static Copy)

struct AppDesignerView: View {
    @Bindable var store: StudioStore
    private let targets = [
        "macOS · SwiftUI", "Windows · WinUI 3", "Linux · GTK4",
        "Web · React", "iOS / Android", "Ferro UI", "Chat Inline 360px"
    ]

    var body: some View {
        let p = store.activePalette
        let ds = store.activeDesignSystem
        let contrastRatio = ds.map { model -> Double in
            let fg = PaletteRGB(hex: model.resolvedColorHex(named: "color.text.primary", fallback: p.textPrimary.hexString))
            let bg = PaletteRGB(hex: model.resolvedColorHex(named: "color.canvas", fallback: p.bgCanvas.hexString))
            return PaletteRGB.wcagContrastRatio(fg, bg)
        } ?? p.textOnCanvasContrast
        let grade = contrastRatio >= 7.0 ? "AAA" : (contrastRatio >= 4.5 ? "AA" : "Fail")

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(targets, id: \.self) { target in
                            FerroSecondaryButton(
                                title: target,
                                palette: p,
                                isActive: store.activePreviewTarget == target
                            ) {
                                store.activePreviewTarget = target
                                store.persistSettings()
                            }
                        }
                    }
                }
                Spacer()
                StatusTag(
                    String(format: "%.1f:1 %@", contrastRatio, grade),
                    tone: contrastRatio >= 4.5 ? Color(rgb: p.success) : Color(rgb: p.warning),
                    cornerRadius: p.radiusSm
                )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(rgb: p.bgSurface))
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
            }

            ZStack {
                Color(rgb: p.bgCanvas)
                if let ds {
                    LivePreviewWebView(
                        html: Self.specimenHTML(palette: p, system: ds, target: store.activePreviewTarget, contrast: contrastRatio, grade: grade)
                    )
                    .frame(maxWidth: store.activePreviewTarget == "Chat Inline 360px" ? 360 : (store.activePreviewTarget == "iOS / Android" ? 390 : .infinity))
                    .frame(maxHeight: store.activePreviewTarget == "Chat Inline 360px" ? 450 : .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: store.activePreviewTarget == "macOS · SwiftUI" ? 0 : 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: store.activePreviewTarget == "macOS · SwiftUI" ? 0 : 12)
                            .stroke(Color(rgb: p.borderSubtle), lineWidth: store.activePreviewTarget == "macOS · SwiftUI" ? 0 : 1)
                    )
                    .padding(store.activePreviewTarget == "macOS · SwiftUI" ? 0 : 24)
                } else {
                    Text("Create or load a design system to preview live tokens and components.")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
            }
        }
    }

    public static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    public static func specimenHTML(
        palette: ThemePalette,
        system: DesignSystemModel,
        target: String,
        contrast: Double,
        grade: String
    ) -> String {
        let canvas = escapeHTML(system.resolvedColorHex(named: "color.canvas", fallback: palette.bgCanvas.hexString))
        let surface = escapeHTML(system.resolvedColorHex(named: "color.surface", fallback: palette.bgSurface.hexString))
        let text = escapeHTML(system.resolvedColorHex(named: "color.text.primary", fallback: palette.textPrimary.hexString))
        let accent = escapeHTML(system.resolvedColorHex(named: "color.accent", fallback: palette.accent.hexString))
        let swatches = system.tokens.filter { $0.dtcgType == "color" }.prefix(8).map { tok -> String in
            let hex = escapeHTML(system.resolvedColorHex(named: tok.name, fallback: tok.value))
            let nm = escapeHTML(tok.name)
            return "<div class=\"m\"><div class=\"sw\" style=\"background:\(hex)\"></div><span>\(nm)</span><strong>\(hex)</strong></div>"
        }.joined()
        let comps = system.components.prefix(6).map { comp -> String in
            "<span class=\"chip\">\(escapeHTML(comp.name))</span>"
        }.joined()

        return """
        <!doctype html>
        <html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:;">
        <style>
        *{box-sizing:border-box;margin:0;padding:0;font-family:-apple-system,BlinkMacSystemFont,sans-serif}
        body{background:\(canvas);color:\(text);padding:28px;line-height:1.45}
        .card{background:\(surface);border:1px solid \(palette.borderSubtle.hexString);border-radius:10px;padding:24px;max-width:780px;margin:0 auto}
        .kicker{font-size:11px;font-weight:600;letter-spacing:.08em;text-transform:uppercase;color:\(palette.textMuted.hexString);margin-bottom:8px}
        h1{font-size:24px;margin-bottom:8px;letter-spacing:-.02em}
        p{font-size:13.5px;color:\(palette.textSecondary.hexString);margin-bottom:16px}
        .metrics{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:10px;margin-top:16px}
        .m{background:\(palette.bgElevated.hexString);border:1px solid \(palette.borderSubtle.hexString);border-radius:8px;padding:10px}
        .sw{height:22px;border-radius:4px;border:1px solid rgba(128,128,128,.25);margin-bottom:8px}
        .m span{display:block;font-size:11px;color:\(palette.textMuted.hexString);overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
        .m strong{font-size:12.5px;font-family:ui-monospace,monospace}
        .chips{display:flex;gap:8px;flex-wrap:wrap;margin-top:16px}
        .chip{font-size:11.5px;padding:4px 9px;border-radius:4px;border:1px solid \(palette.borderStrong.hexString);color:\(text)}
        .cta{display:inline-block;background:\(accent);color:\(palette.accentFg.hexString);border:0;border-radius:6px;padding:8px 14px;font-size:12.5px;font-weight:600}
        </style></head><body>
        <div class="card">
          <div class="kicker">\(escapeHTML(target)) · \(escapeHTML(system.name)) v\(escapeHTML(system.version))</div>
          <h1>\(escapeHTML(system.name))</h1>
          <p>\(system.tokens.count) tokens · \(system.typeScale.count) type styles · \(system.components.count) components · Contrast \(String(format: "%.1f:1 %@", contrast, grade))</p>
          <span class="cta">Accent Token</span>
          <div class="metrics">\(swatches)</div>
          <div class="chips">\(comps)</div>
        </div>
        </body></html>
        """
    }
}

struct LivePreviewWebView: NSViewRepresentable {
    let html: String

    final class Coordinator {
        var lastHTML: String = ""
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = false
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.setValue(false, forKey: "drawsBackground")
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        guard context.coordinator.lastHTML != html else { return }
        context.coordinator.lastHTML = html
        web.loadHTMLString(html, baseURL: nil)
    }
}
