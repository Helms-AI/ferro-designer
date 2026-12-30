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

// MARK: - Claude-Parity 11-Section Design System Studio

struct DesignSystemView: View {
    @Bindable var store: StudioStore

    var body: some View {
        DesignSystemStudioView(store: store)
    }
}

// MARK: - App Designer (Live Interactive Token & Control Preview, Zero Static HTML)

struct AppDesignerView: View {
    @Bindable var store: StudioStore
    @State private var lastAction = "Interact with any control to verify live dispatch."
    private let targets = [
        "macOS · SwiftUI", "Windows · WinUI 3", "Linux · GTK4",
        "Web · React", "iOS / Android", "Ferro UI", "Chat Inline 360px"
    ]

    var body: some View {
        let p = store.activePalette
        let isLight = store.designSystemPreviewLightMode
        let ds = store.activeDesignSystem
        let bundleURL = ds.map { store.persistence.bundleDirectoryURL(for: $0.id) }
        let tokens = ds.map { ResolvedDesignTokens(system: $0, fallback: p, lightMode: isLight, bundleURL: bundleURL) }
        let contrastRatio = tokens?.contrastRatio ?? p.textOnCanvasContrast
        let grade = contrastRatio >= 7.0 ? "AAA" : (contrastRatio >= 4.5 ? "AA" : "Fail")
        let targetWidth: CGFloat? = {
            switch store.activePreviewTarget {
            case "Chat Inline 360px": return 360
            case "iOS / Android": return 390
            default: return nil
            }
        }()

        VStack(spacing: 0) {
            // Single clean toolbar (Anti-AI Slop: <= 2 horizontal bars)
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
                Spacer(minLength: 8)
                Picker("Theme", selection: $store.designSystemPreviewLightMode) {
                    Text("Dark").tag(false)
                    Text("Light").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 112)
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

            if let ds, let tokens {
                ScrollView {
                    VStack(spacing: 0) {
                        liveAppFrame(ds: ds, tokens: tokens, target: store.activePreviewTarget)
                    }
                    .frame(maxWidth: targetWidth ?? 960, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(store.activePreviewTarget == "macOS · SwiftUI" ? 20 : 28)
                }
                .background(tokens.canvasDeep)
            } else {
                VStack(spacing: 10) {
                    Text("No design system loaded")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("Create or import a design system to preview live interactive controls.")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(rgb: p.bgCanvas))
            }
        }
    }

    private func liveAppFrame(ds: DesignSystemModel, tokens t: ResolvedDesignTokens, target: String) -> some View {
        let isCompact = target == "Chat Inline 360px" || target == "iOS / Android"
        let frameRadius: CGFloat = t.prefersSquareGeometry ? 0 : (target == "macOS · SwiftUI" ? 8 : 12)
        let headerSpec = ComponentSpec(name: "SiteHeader", tierLabel: "organism", states: [], collapsePx: 360, roleContract: "navigation", group: "Navigation", ferroUIControlId: "SiteHeader")
        let metricsSpec = ComponentSpec(name: "Metrics", tierLabel: "molecule", states: [], collapsePx: 320, roleContract: "region", group: "Data", ferroUIControlId: "SplitMetricStripFrame")
        let tableSpec = ComponentSpec(name: "DataTable", tierLabel: "organism", states: [], collapsePx: 360, roleContract: "table", group: "Data", ferroUIControlId: "DataTable")
        let buttonSpec = ComponentSpec(name: "Button", tierLabel: "atom", states: [], collapsePx: 260, roleContract: "button", group: "Actions", ferroUIControlId: "UiButton")
        let fieldSpec = ComponentSpec(name: "FormField", tierLabel: "atom", states: [], collapsePx: 260, roleContract: "textbox", group: "Forms", ferroUIControlId: "FormField")
        let composerSpec = ComponentSpec(name: "Composer", tierLabel: "molecule", states: [], collapsePx: 300, roleContract: "form", group: "Forms", ferroUIControlId: "PromptComposer")
        let confirmSpec = ComponentSpec(name: "InlineConfirm", tierLabel: "molecule", states: [], collapsePx: 300, roleContract: "alert", group: "Feedback", ferroUIControlId: "InlineConfirm")
        let cmdSpec = ComponentSpec(name: "InstallCommand", tierLabel: "molecule", states: [], collapsePx: 300, roleContract: "group", group: "Actions", ferroUIControlId: "InstallCommand")
        let statusBarSpec = ComponentSpec(name: "StatusBar", tierLabel: "organism", states: [], collapsePx: 320, roleContract: "status", group: "Navigation", ferroUIControlId: "StatusBar")

        return VStack(alignment: .leading, spacing: 0) {
            // Top app navigation bar
            FerroUIDynamicControl(controlId: "SiteHeader", spec: headerSpec, tokens: t) { evt in
                lastAction = evt
            }

            VStack(alignment: .leading, spacing: 18) {
                // Hero banner inside live app frame
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(target.uppercased()) · \(ds.name.uppercased()) v\(ds.version)")
                        .font(t.monoFont(size: 10.5, weight: .medium))
                        .tracking(1.0)
                        .foregroundStyle(t.accentText)
                    Text(ds.tagline.isEmpty ? ds.name : ds.tagline)
                        .font(t.displayFont(size: isCompact ? 18 : 24, weight: .semibold))
                        .foregroundStyle(t.textPrimary)
                    Text("\(ds.tokens.count) tokens · \(ds.typeScale.count) type styles · \(ds.components.count) components · \(t.prefersSquareGeometry ? "square 0px" : "rounded \(Int(t.radiusControl))px")")
                        .font(t.monoFont(size: 11.5))
                        .foregroundStyle(t.textSecondary)
                }

                // Live metrics strip
                FerroUIDynamicControl(controlId: "SplitMetricStripFrame", spec: metricsSpec, tokens: t) { evt in
                    lastAction = evt
                }

                // Actions + Install command
                FerroUIDynamicControl(controlId: "UiButton", spec: buttonSpec, tokens: t) { evt in
                    lastAction = evt
                }
                FerroUIDynamicControl(controlId: "InstallCommand", spec: cmdSpec, tokens: t) { evt in
                    lastAction = evt
                }

                if isCompact {
                    FerroUIDynamicControl(controlId: "FormField", spec: fieldSpec, tokens: t) { evt in lastAction = evt }
                    FerroUIDynamicControl(controlId: "DataTable", spec: tableSpec, tokens: t) { evt in lastAction = evt }
                    FerroUIDynamicControl(controlId: "InlineConfirm", spec: confirmSpec, tokens: t) { evt in lastAction = evt }
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            FerroUIDynamicControl(controlId: "DataTable", spec: tableSpec, tokens: t) { evt in lastAction = evt }
                            FerroUIDynamicControl(controlId: "InlineConfirm", spec: confirmSpec, tokens: t) { evt in lastAction = evt }
                        }
                        .frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: 14) {
                            FerroUIDynamicControl(controlId: "FormField", spec: fieldSpec, tokens: t) { evt in lastAction = evt }
                            FerroUIDynamicControl(controlId: "PromptComposer", spec: composerSpec, tokens: t) { evt in lastAction = evt }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }

                // Dispatch log strip
                HStack(spacing: 8) {
                    Text("LAST EVENT")
                        .font(t.monoFont(size: 10, weight: .semibold))
                        .foregroundStyle(t.textMuted)
                    Text(lastAction)
                        .font(t.monoFont(size: 11))
                        .foregroundStyle(t.accentText)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.top, 4)
            }
            .padding(isCompact ? 14 : 20)

            // Bottom live status bar
            FerroUIDynamicControl(controlId: "StatusBar", spec: statusBarSpec, tokens: t) { evt in
                lastAction = evt
            }
        }
        .background(t.canvas)
        .overlay(RoundedRectangle(cornerRadius: frameRadius).stroke(t.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: frameRadius))
    }

    public static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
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
