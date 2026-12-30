import SwiftUI
import WebKit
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
                        Text(store.activeProject?.name ?? "No Project")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text("Bound design system: \(store.activeDesignSystem.map { "\($0.name) v\($0.version)" } ?? "None") · GitHub \(store.githubUser.isEmpty ? "signed out" : "@\(store.githubUser)")")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    Spacer()
                    FerroSecondaryButton(title: "Link GitHub Repo…", palette: p) {
                        store.showLinkRepoSheet = true
                    }
                    FerroPrimaryButton(title: "Sync Design to Repos", palette: p) {
                        if let idx = store.projects.firstIndex(where: { $0.id == store.activeProjectID }) {
                            for ri in store.projects[idx].repos.indices {
                                store.projects[idx].repos[ri].syncStatus = "PR Opened"
                            }
                        }
                    }
                }

                // Accessible Organizations
                VStack(alignment: .leading, spacing: 10) {
                    Text("ACCESSIBLE ORGANIZATIONS")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color(rgb: p.textMuted))
                    HStack(spacing: 12) {
                        ForEach(store.orgs) { org in
                            HStack(spacing: 10) {
                                Image(systemName: "building.2")
                                    .foregroundStyle(Color(rgb: p.accent))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(org.login)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                    Text(org.canCreateRepos ? "\(org.role) · Can create repos" : "Read-only")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(Color(rgb: p.textSecondary))
                                }
                                Spacer()
                            }
                            .padding(12)
                            .frame(maxWidth: 290)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }

                // Linked Repositories
                VStack(alignment: .leading, spacing: 10) {
                    Text("LINKED REPOSITORIES")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color(rgb: p.textMuted))
                    if (store.activeProject?.repos ?? []).isEmpty {
                        Text("No repositories linked yet. Click Link GitHub Repo… to attach a repo and choose its clone folder.")
                            .font(.system(size: 13))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    } else {
                        ForEach(store.activeProject?.repos ?? []) { repo in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(repo.fullName)
                                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                    Text(repo.localPath ?? "Not cloned locally yet")
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textMuted))
                                }
                                Spacer()
                                StatusTag(repo.platformTarget, tone: Color(rgb: p.textSecondary), isStatus: false)
                                StatusTag(repo.syncStatus, tone: repo.syncStatus == "In Sync" ? Color(rgb: p.success) : Color(rgb: p.warning))
                            }
                            .padding(12)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
            .padding(24)
        }
        .background(Color(rgb: p.bgCanvas))
    }
}

// MARK: - Claude-Modeled 5-Section Design System Studio

struct DesignSystemView: View {
    @Bindable var store: StudioStore
    private let sections = ["Principles & Brand", "Tokens", "Typography & Scales", "Components & Variants", "Sync & Export"]

    var body: some View {
        let p = store.activePalette
        let ds = store.activeDesignSystem ?? DesignSystemModel.blank(id: "empty", name: "No System", paletteID: store.paletteID)

        HStack(spacing: 0) {
            // Left section rail
            VStack(alignment: .leading, spacing: 4) {
                Text(ds.name.uppercased())
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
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
                        .clipShape(RoundedRectangle(cornerRadius: 6))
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
                        .clipShape(RoundedRectangle(cornerRadius: 5))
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
                        StatusTag(p.passesWCAG ? "WCAG Pass" : "Contrast Warn", tone: p.passesWCAG ? Color(rgb: p.success) : Color(rgb: p.warning))
                        FerroPrimaryButton(title: "Save Bundle", palette: p) {
                            store.saveActiveDesignSystemToDisk()
                        }
                    }

                    if store.designSystemSection == 0 {
                        ForEach(Array(ds.principles.enumerated()), id: \.offset) { idx, rule in
                            HStack(spacing: 12) {
                                Text("0\(idx + 1)")
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.accent))
                                Text(rule)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                Spacer()
                            }
                            .padding(12)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        }
                    } else if store.designSystemSection == 1 {
                        ForEach(TokenTier.allCases, id: \.self) { tier in
                            Text(tier.label.uppercased())
                                .font(.system(size: 10.5, weight: .semibold))
                                .tracking(0.8)
                                .foregroundStyle(Color(rgb: p.textMuted))
                            ForEach(ds.tokens.filter { $0.tier == tier }) { tok in
                                HStack {
                                    Text(tok.name)
                                        .font(.system(size: 12.5, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                    Spacer()
                                    if tok.value.hasPrefix("#") {
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(Color(rgb: PaletteRGB(hex: tok.value)))
                                            .frame(width: 16, height: 16)
                                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.2), lineWidth: 1))
                                    }
                                    Text(tok.value)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textSecondary))
                                }
                                .padding(10)
                                .background(Color(rgb: p.bgSurface))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                            }
                        }
                    } else if store.designSystemSection == 2 {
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
                            }
                            .padding(12)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        }
                    } else if store.designSystemSection == 3 {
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
                                StatusTag(comp.tierLabel, tone: Color(rgb: p.textSecondary), isStatus: false)
                            }
                            .padding(12)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        }
                    } else {
                        Text("8 Cross-Platform Export Targets")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                            ForEach(ds.exportTargets, id: \.self) { target in
                                HStack {
                                    Text(target)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                    Spacer()
                                }
                                .padding(10)
                                .background(Color(rgb: p.bgSurface))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                            }
                        }
                        if !store.lastExportStatus.isEmpty {
                            Text(store.lastExportStatus)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.success))
                        }
                    }
                }
                .padding(24)
            }
            .background(Color(rgb: p.bgCanvas))
        }
    }
}

// MARK: - App Designer (Clean Full-Width Cross-Platform Preview, Zero Right AI Sidebar)

struct AppDesignerView: View {
    @Bindable var store: StudioStore
    private let targets = [
        "macOS · SwiftUI", "Windows · WinUI 3", "Linux · GTK4",
        "Web · React", "iOS / Android", "Ferro UI", "Chat Inline 360px"
    ]

    var body: some View {
        let p = store.activePalette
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
                            }
                        }
                    }
                }
                Spacer()
                StatusTag(String(format: "%.1f:1 AA", p.textOnCanvasContrast), tone: Color(rgb: p.success))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(rgb: p.bgSurface))
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
            }

            ZStack {
                Color(rgb: p.bgCanvas)
                LivePreviewWebView(
                    html: previewHTML(
                        palette: p,
                        system: store.activeDesignSystem ?? DesignSystemModel.blank(id: "empty", name: "No System", paletteID: store.paletteID),
                        target: store.activePreviewTarget
                    )
                )
                .frame(maxWidth: store.activePreviewTarget == "Chat Inline 360px" ? 360 : (store.activePreviewTarget == "iOS / Android" ? 390 : .infinity))
                .frame(maxHeight: store.activePreviewTarget == "Chat Inline 360px" ? 450 : .infinity)
                .clipShape(RoundedRectangle(cornerRadius: store.activePreviewTarget == "macOS · SwiftUI" ? 0 : 12))
                .overlay(
                    RoundedRectangle(cornerRadius: store.activePreviewTarget == "macOS · SwiftUI" ? 0 : 12)
                        .stroke(Color(rgb: p.borderSubtle), lineWidth: store.activePreviewTarget == "macOS · SwiftUI" ? 0 : 1)
                )
                .padding(store.activePreviewTarget == "macOS · SwiftUI" ? 0 : 24)
            }
        }
    }

    private func previewHTML(palette: ThemePalette, system: DesignSystemModel, target: String) -> String {
        """
        <!doctype html>
        <html><head><meta charset="utf-8"><style>
        *{box-sizing:border-box;margin:0;padding:0;font-family:-apple-system,BlinkMacSystemFont,sans-serif}
        body{background:\(palette.bgCanvas.hexString);color:\(palette.textPrimary.hexString);padding:28px;line-height:1.45}
        .card{background:\(palette.bgSurface.hexString);border:1px solid \(palette.borderSubtle.hexString);border-radius:10px;padding:24px;max-width:720px;margin:0 auto}
        .kicker{font-size:11px;font-weight:600;letter-spacing:.08em;text-transform:uppercase;color:\(palette.textMuted.hexString);margin-bottom:8px}
        h1{font-size:26px;margin-bottom:10px;letter-spacing:-.02em}
        p{font-size:14px;color:\(palette.textSecondary.hexString);margin-bottom:18px}
        .row{display:flex;gap:10px;flex-wrap:wrap}
        .btn-p{background:\(palette.accent.hexString);color:\(palette.accentFg.hexString);border:0;border-radius:6px;padding:9px 15px;font-size:13px;font-weight:600}
        .btn-s{background:transparent;color:\(palette.textPrimary.hexString);border:1px solid \(palette.borderStrong.hexString);border-radius:6px;padding:9px 15px;font-size:13px}
        .metrics{display:grid;grid-template-columns:repeat(auto-fit,minmax(140px,1fr));gap:10px;margin-top:20px}
        .m{background:\(palette.bgElevated.hexString);border:1px solid \(palette.borderSubtle.hexString);border-radius:8px;padding:12px}
        .m span{display:block;font-size:11px;color:\(palette.textMuted.hexString)}
        .m strong{font-size:16px;font-family:ui-monospace,monospace}
        </style></head><body>
        <div class="card">
          <div class="kicker">\(target) · \(system.name) v\(system.version)</div>
          <h1>Precision Crafted Across Every Platform</h1>
          <p>Live preview hydrated strictly from your active semantic tokens. Switch palettes in Design System or ask the assistant dock below to refine layout, typography, or contrast.</p>
          <div class="row"><button class="btn-p">Primary Action</button><button class="btn-s">View Tokens</button></div>
          <div class="metrics">
            <div class="m"><span>Canvas</span><strong>\(palette.bgCanvas.hexString)</strong></div>
            <div class="m"><span>Accent</span><strong>\(palette.accent.hexString)</strong></div>
            <div class="m"><span>Contrast</span><strong>\(String(format: "%.1f:1", palette.textOnCanvasContrast))</strong></div>
          </div>
        </div>
        </body></html>
        """
    }
}

struct LivePreviewWebView: NSViewRepresentable {
    let html: String

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.setValue(false, forKey: "drawsBackground")
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        web.loadHTMLString(html, baseURL: nil)
    }
}
