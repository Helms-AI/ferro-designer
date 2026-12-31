import SwiftUI
import AppKit
import WebKit
import UniformTypeIdentifiers
import FerroDesignerKit

// MARK: - Cubic-Bezier Curve Parser Helper

struct CubicBezierCurve: Equatable, Sendable {
    let x1: Double
    let y1: Double
    let x2: Double
    let y2: Double

    static func parse(_ raw: String) -> CubicBezierCurve? {
        let lower = raw.lowercased()
        guard let start = lower.range(of: "cubic-bezier("),
              let end = lower[start.upperBound...].firstIndex(of: ")") else {
            return nil
        }
        let nums = lower[start.upperBound..<end]
            .split(separator: ",")
            .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard nums.count == 4 else { return nil }
        return CubicBezierCurve(x1: nums[0], y1: nums[1], x2: nums[2], y2: nums[3])
    }

    func evaluate(t: Double) -> (x: Double, y: Double) {
        let u = 1.0 - t
        let tt = t * t
        let uu = u * u
        let ttt = tt * t
        let x = 3 * uu * t * x1 + 3 * u * tt * x2 + ttt
        let y = 3 * uu * t * y1 + 3 * u * tt * y2 + ttt
        return (x, y)
    }
}

// MARK: - Claude-Parity 11-Section Rendered Design System Studio

struct DesignSystemStudioView: View {
    @Bindable var store: StudioStore
    @State private var searchQuery = ""
    @State private var selectedFile: BundleFileEntry? = nil
    @State private var inspectedAsset: DesignAssetEntry? = nil
    @State private var showMultiRepoBatchSheet = false
    @State private var showCutReleaseSheet = false
    @State private var showUpstreamDriftSheet = false
    @State private var showArtDirectionSheet = false
    @State private var referenceTarget: ReferenceSheetTarget? = nil
    @State private var scaffoldComponentSpec: ComponentSpec? = nil
    @State private var motionReplayToken = 0
    @State private var easingPlayToken = 0
    @State private var copiedTokenName: String? = nil
    @State private var lastDispatchLog = "Click any control below to test live dispatch."
    @State private var collapsedGroups: Set<String> = []
    @State private var componentsViewMode: Int = 0 // 0 = Specimens, 1 = State Matrix

    // Inline creation fields
    @State private var newPrinciple = ""
    @State private var newTokenTier: TokenTier = .semantic
    @State private var newTokenName = ""
    @State private var newTokenValue = ""
    @State private var newTypeRole = ""
    @State private var newTypeFamily = "System UI"
    @State private var newTypeSize = "14"
    @State private var newCompName = ""
    @State private var newCompTier = "atom"
    @State private var newCompGroup = "Actions"
    @State private var newCompStates = "default, hover, focus, disabled"

    private struct NavItem: Identifiable {
        let id: Int
        let title: String
        let icon: String
    }

    private struct NavGroup: Identifiable {
        let id: String
        let title: String
        let items: [NavItem]
    }

    private let navGroups: [NavGroup] = [
        NavGroup(
            id: "foundations",
            title: "Foundations",
            items: [
                NavItem(id: 0, title: "Overview", icon: "book.pages"),
                NavItem(id: 1, title: "Colors", icon: "paintpalette"),
                NavItem(id: 2, title: "Typography", icon: "textformat"),
                NavItem(id: 5, title: "Surfaces & Z-Index", icon: "square.on.square"),
                NavItem(id: 11, title: "Layout & Density", icon: "rectangle.grid.3x2"),
                NavItem(id: 3, title: "Spacing", icon: "arrow.left.and.right.square"),
                NavItem(id: 4, title: "Corner radius", icon: "viewfinder")
            ]
        ),
        NavGroup(
            id: "behavior",
            title: "Behavior & Guardrails",
            items: [
                NavItem(id: 12, title: "Interaction States", icon: "cursorarrow.click.2"),
                NavItem(id: 6, title: "Motion", icon: "point.topleft.down.to.point.bottomright.curvepath"),
                NavItem(id: 13, title: "Guardrails & A11y", icon: "checkmark.shield")
            ]
        ),
        NavGroup(
            id: "patterns",
            title: "Patterns & Craft",
            items: [
                NavItem(id: 14, title: "Iconography", icon: "scribble.variable"),
                NavItem(id: 15, title: "DataViz & Colorblind", icon: "chart.bar"),
                NavItem(id: 16, title: "Microcopy & Voice", icon: "text.bubble"),
                NavItem(id: 17, title: "Page Patterns", icon: "rectangle.3.group")
            ]
        ),
        NavGroup(
            id: "inventory",
            title: "Inventory",
            items: [
                NavItem(id: 8, title: "Components", icon: "cube"),
                NavItem(id: 9, title: "Assets", icon: "photo.on.rectangle"),
                NavItem(id: 10, title: "Files", icon: "folder")
            ]
        )
    ]

    private var activeSectionID: Int {
        store.designSystemSection == 7 ? 6 : store.designSystemSection
    }

    private func navTitle(for id: Int) -> String {
        for group in navGroups {
            if let item = group.items.first(where: { $0.id == id }) {
                return item.title
            }
        }
        return "Overview"
    }

    var body: some View {
        let p = store.activePalette
        if let ds = store.activeDesignSystem {
            let bundleURL = store.persistence.bundleDirectoryURL(for: ds.id)
            let bundleFiles = store.bundleFiles(for: ds.id)
            let isLight = store.designSystemPreviewLightMode
            let tokens = ResolvedDesignTokens(system: ds, fallback: p, lightMode: isLight, bundleURL: bundleURL)
            let stagePalette = Self.makeStagePalette(system: ds, fallback: p, tokens: tokens, lightMode: isLight)
            let isSearching = !searchQuery.trimmingCharacters(in: .whitespaces).isEmpty
            let stageSpacing = CGFloat(max(14, Int(round(24.0 * tokens.density.spacingMultiplier))))
            let stagePadding = CGFloat(max(18, Int(round(28.0 * tokens.density.spacingMultiplier))))

            HStack(spacing: 0) {
                // Left sidebar with collapsible architectural groups
                VStack(alignment: .leading, spacing: 6) {
                    // Search box (filters across ALL sections)
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(rgb: p.textMuted))
                        TextField("Search", text: $searchQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        if !searchQuery.isEmpty {
                            Button {
                                searchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color(rgb: p.textMuted))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(Color(rgb: p.bgElevated))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                    .padding(.horizontal, 4)
                    .padding(.bottom, 4)

                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(navGroups) { group in
                                let isExpanded = isSearching || !collapsedGroups.contains(group.id)
                                VStack(alignment: .leading, spacing: 2) {
                                    Button {
                                        if collapsedGroups.contains(group.id) {
                                            collapsedGroups.remove(group.id)
                                        } else {
                                            collapsedGroups.insert(group.id)
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                                .font(.system(size: 8.5, weight: .semibold))
                                                .foregroundStyle(Color(rgb: p.textMuted))
                                                .frame(width: 10)
                                            Text(group.title.uppercased())
                                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                                .tracking(0.8)
                                                .foregroundStyle(Color(rgb: p.textMuted))
                                                .lineLimit(1)
                                            Spacer()
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    if isExpanded {
                                        ForEach(group.items) { item in
                                            let isSelected = activeSectionID == item.id
                                            Button {
                                                store.designSystemSection = item.id
                                            } label: {
                                                HStack(spacing: 9) {
                                                    Image(systemName: item.icon)
                                                        .font(.system(size: 12))
                                                        .frame(width: 15)
                                                        .foregroundStyle(isSelected ? Color(rgb: p.textPrimary) : Color(rgb: p.textMuted))
                                                    Text(item.title)
                                                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                                        .foregroundStyle(isSelected ? Color(rgb: p.textPrimary) : Color(rgb: p.textSecondary))
                                                        .lineLimit(1)
                                                        .truncationMode(.tail)
                                                    Spacer(minLength: 4)
                                                    if item.id == 10 {
                                                        Text("\(bundleFiles.count)")
                                                            .font(.system(size: 10.5, design: .monospaced))
                                                            .foregroundStyle(Color(rgb: p.textMuted))
                                                    } else if isSearching {
                                                        let count = sectionMatchCount(item.id, ds: ds, files: bundleFiles)
                                                        if count > 0 {
                                                            Text("\(count)")
                                                                .font(.system(size: 10.5, design: .monospaced))
                                                                .foregroundStyle(Color(rgb: p.accent))
                                                        }
                                                    }
                                                }
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 6)
                                                .background(isSelected ? Color(rgb: p.bgElevated) : Color.clear)
                                                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    Divider().overlay(Color(rgb: p.borderSubtle)).padding(.vertical, 4)

                    // Dark / Light preview toggle for this design system
                    VStack(alignment: .leading, spacing: 6) {
                        Text("THEME PREVIEW")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .padding(.horizontal, 6)
                        Picker("Preview Theme", selection: $store.designSystemPreviewLightMode) {
                            Text("Dark").tag(false)
                            Text("Light").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .padding(.horizontal, 4)
                    }
                    .padding(.bottom, 4)
                }
                .padding(10)
                .frame(width: store.workspaceLayout.designSystemSidebarWidth)
                .background(Color(rgb: p.bgSurface))

                FerroSplitter(
                    orientation: .horizontal,
                    inverted: false,
                    value: Binding(
                        get: { store.workspaceLayout.designSystemSidebarWidth },
                        set: { store.workspaceLayout.designSystemSidebarWidth = $0 }
                    ),
                    range: WorkspaceLayoutState.dsSidebarWidthRange,
                    defaultValue: 228,
                    palette: p,
                    onCommit: { store.persistSettings() }
                )

                // Right rendered editorial stage (fully themed to active Dark/Light preview)
                ScrollView {
                    VStack(alignment: .leading, spacing: stageSpacing) {
                        // Top contextual header
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(navTitle(for: activeSectionID))
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(Color(rgb: stagePalette.textPrimary))
                                    .lineLimit(1)
                                Text("\(ds.name) v\(ds.version)" + (ds.origin.map { " · \(Self.humanInheritanceLabel($0.inheritanceMode))" } ?? "") + " · \(ds.densityProfile.label) · \(tokens.prefersSquareGeometry ? "Square" : "Rounded")")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Color(rgb: stagePalette.textSecondary))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            .layoutPriority(1)
                            Spacer(minLength: 8)
                            if store.rippleSummary.affectedCount > 0 {
                                let count = store.rippleSummary.affectedCount
                                FerroSecondaryButton(
                                    title: "\(count) repo\(count == 1 ? "" : "s") affected",
                                    palette: p
                                ) {
                                    showMultiRepoBatchSheet = true
                                }
                                .fixedSize()
                            }
                            let sysRefCount = ds.references.filter { $0.targetScope == "system" }.count
                            FerroSecondaryButton(
                                title: sysRefCount > 0 ? "References (\(sysRefCount))" : "References",
                                palette: p
                            ) {
                                referenceTarget = ReferenceSheetTarget(scope: "system", title: ds.name)
                            }
                            .fixedSize()
                            Menu {
                                if activeSectionID == 0 {
                                    Button("Evolve Design System…") {
                                        Task {
                                            _ = await store.startWizard(
                                                flow: .evolveDesignSystem,
                                                goal: "Evolve \(ds.name) tokens and hierarchy"
                                            )
                                        }
                                    }
                                } else if let domainTag = Self.craftDomainTag(for: activeSectionID) {
                                    Button("Refine \(domainTag)…") {
                                        Task {
                                            _ = await store.startWizard(
                                                flow: .refineCraftDomain,
                                                goal: "Refine \(domainTag) for \(ds.name)",
                                                domainTag: domainTag
                                            )
                                        }
                                    }
                                }
                                Button("Explore Directions…") {
                                    Task {
                                        _ = await store.startWizard(
                                            flow: .creativeDirection,
                                            goal: "Explore an evolved visual direction for \(ds.name)"
                                        )
                                    }
                                }
                                if ds.origin?.inheritanceMode == .linkedBase {
                                    Button("Check Upstream Drift…") {
                                        showUpstreamDriftSheet = true
                                    }
                                }
                                Divider()
                                Button("Cut Release…") {
                                    showCutReleaseSheet = true
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text("Actions")
                                        .font(.system(size: 12, weight: .medium))
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 9, weight: .semibold))
                                }
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.clear)
                                .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            let contrastAudits = ColorScience.auditContrastMatrix(for: ds, lightMode: isLight)
                            let failingPairs = contrastAudits.filter { !$0.passesWCAG || !$0.passesAPCA }.count
                            let passingPairs = contrastAudits.count - failingPairs
                            StatusTag(
                                failingPairs > 0
                                    ? "\(passingPairs)/\(contrastAudits.count) contrast"
                                    : tokens.contrastGrade,
                                tone: failingPairs > 0
                                    ? Color(rgb: stagePalette.warning)
                                    : (tokens.contrastRatio >= 4.5 ? Color(rgb: stagePalette.success) : Color(rgb: stagePalette.warning)),
                                cornerRadius: stagePalette.radiusSm
                            )
                            FerroPrimaryButton(title: "Save Bundle", palette: p) {
                                store.saveActiveDesignSystemToDisk()
                            }
                            .fixedSize()
                        }

                        switch activeSectionID {
                        case 0: overviewSection(ds: ds, tokens: tokens, palette: stagePalette, lightMode: isLight)
                        case 1: colorsSection(ds: ds, tokens: tokens, palette: stagePalette, lightMode: isLight)
                        case 2: typographySection(ds: ds, tokens: tokens, palette: stagePalette)
                        case 3: spacingSection(ds: ds, tokens: tokens, palette: stagePalette)
                        case 4: radiusSection(ds: ds, tokens: tokens, palette: stagePalette)
                        case 5:
                            SurfacesAndZIndexView(
                                store: store,
                                ds: ds,
                                tokens: tokens,
                                palette: stagePalette,
                                lightMode: isLight,
                                shadowTokensContent: AnyView(shadowsSection(ds: ds, tokens: tokens, palette: stagePalette, lightMode: isLight))
                            )
                        case 6, 7:
                            motionSection(ds: ds, tokens: tokens, palette: stagePalette)
                        case 8: componentsSection(ds: ds, tokens: tokens, palette: stagePalette)
                        case 9: assetsSection(ds: ds, bundleURL: bundleURL, palette: stagePalette)
                        case 10: filesSection(ds: ds, files: bundleFiles, palette: stagePalette)
                        case 11:
                            LayoutAndDensityView(store: store, ds: ds, tokens: tokens, palette: stagePalette)
                        case 12:
                            InteractionStatesView(store: store, ds: ds, tokens: tokens, palette: stagePalette)
                        case 13:
                            GuardrailsPolicyView(store: store, ds: ds, palette: stagePalette)
                        case 14:
                            IconographyStudioView(store: store, ds: ds, tokens: tokens, palette: stagePalette)
                        case 15:
                            DataVizStudioView(store: store, ds: ds, tokens: tokens, palette: stagePalette)
                        case 16:
                            MicrocopyStudioView(store: store, ds: ds, palette: stagePalette)
                        case 17:
                            PagePatternsStudioView(store: store, ds: ds, palette: stagePalette)
                        default:
                            overviewSection(ds: ds, tokens: tokens, palette: stagePalette, lightMode: isLight)
                        }
                    }
                    .padding(stagePadding)
                    .frame(maxWidth: 1020, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(tokens.canvas)
                .environment(\.colorScheme, isLight ? .light : .dark)
            }
            .sheet(item: $inspectedAsset) { asset in
                AssetInspectorSheet(
                    asset: asset,
                    bundleURL: bundleURL,
                    palette: p
                )
            }
            .sheet(isPresented: $showMultiRepoBatchSheet) {
                MultiRepoDiffBatchSheet(store: store)
            }
            .sheet(isPresented: $showCutReleaseSheet) {
                CutReleaseSheet(store: store)
            }
            .sheet(isPresented: $showArtDirectionSheet) {
                ArtDirectionExplorerSheet(store: store)
            }
            .sheet(isPresented: $showUpstreamDriftSheet) {
                UpstreamDriftSheet(store: store)
            }
            .sheet(item: $referenceTarget) { target in
                DesignReferencesSheet(store: store, targetScope: target.scope, title: target.title)
            }
            .sheet(item: $scaffoldComponentSpec) { spec in
                ComponentScaffoldSheet(store: store, spec: spec)
            }
            .onAppear {
                if !(store.activeProject?.repos.isEmpty ?? true) {
                    store.refreshComponentParity()
                }
            }
            .onChange(of: store.activeProjectID) { _, _ in
                store.refreshComponentParity()
            }
            .onChange(of: ds.id) { _, _ in
                lastDispatchLog = "Click any control below to test live dispatch."
                selectedFile = nil
                store.refreshComponentParity()
            }
        } else {
            emptyState(palette: p)
        }
    }

    // MARK: - Search Helpers

    private var normalizedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func matches(_ text: String...) -> Bool {
        let q = normalizedQuery
        guard !q.isEmpty else { return true }
        return text.contains { $0.lowercased().contains(q) }
    }

    private func sectionMatchCount(_ idx: Int, ds: DesignSystemModel, files: [BundleFileEntry]) -> Int {
        switch idx {
        case 0:
            return ds.principles.filter { matches($0) }.count + ds.themesNotes.filter { matches($0) }.count + ds.voiceGuidelines.filter { matches($0) }.count
        case 1:
            return ds.tokens.filter { $0.dtcgType == "color" && matches($0.name, $0.cssVar, $0.value, $0.usage, $0.group) }.count
        case 2:
            return ds.typeScale.filter { matches($0.role, $0.cssVar, $0.family, $0.usage) }.count
        case 3:
            return ds.tokens.filter { $0.dtcgType == "spacing" && matches($0.name, $0.cssVar, $0.value, $0.usage) }.count
        case 4:
            return ds.tokens.filter { $0.dtcgType == "radius" && matches($0.name, $0.cssVar, $0.value, $0.usage) }.count
        case 5:
            return ds.tokens.filter { $0.dtcgType == "shadow" && matches($0.name, $0.cssVar, $0.value, $0.usage) }.count
                + ds.surfaceElevation.filter { matches($0.name, $0.usage) }.count
                + ds.zIndexLayers.filter { matches($0.name, $0.usage) }.count
        case 6, 7:
            return ds.tokens.filter { ($0.dtcgType == "duration" || $0.dtcgType == "cubicBezier") && matches($0.name, $0.cssVar, $0.value, $0.usage) }.count
                + ds.motionEffects.filter { matches($0.whereLabel, $0.whenTrigger, $0.whatHappens) }.count
        case 8:
            return ds.components.filter { matches($0.name, $0.group, $0.summary, $0.ferroUIControlId) }.count
        case 9:
            return ds.assets.filter { matches($0.name, $0.category, $0.relativePath) }.count
        case 10:
            return files.filter { matches($0.relativePath, $0.name) }.count
        case 11:
            return ds.layoutGrid.breakpoints.filter { matches($0.name) }.count
        case 12:
            return matches("focus", "hover", "active", "disabled", "skeleton", "state matrix") ? 1 : 0
        case 13:
            return matches("guardrail", "a11y", "contrast", "picker", "badge", "cta", "hit target", "reduced motion") ? 1 : 0
        case 14:
            return matches("icon", "svg", "stroke", "viewbox", "optical") ? 1 : 0
        case 15:
            return matches("dataviz", "chart", "colorblind", "deuteranopia", "protanopia", "tritanopia", "categorical") ? 1 : 0
        case 16:
            return matches("microcopy", "voice", "cta", "error formula", "exclamation") ? 1 : 0
        case 17:
            return PagePatternSpec.builtIns.filter { matches($0.name, $0.summary, $0.layoutHint) }.count
        default:
            return 0
        }
    }

    // MARK: - Section 0: Overview (Adaptive Editorial Cover Hero + At a Glance + Themes + Voice & Rules)

    private func overviewSection(ds: DesignSystemModel, tokens t: ResolvedDesignTokens, palette p: ThemePalette, lightMode: Bool) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            // Adaptive Editorial Cover Hero (height: 288) — 100% generic across any imported system
            AdaptiveCoverHero(ds: ds, tokens: t)
                .frame(height: 288)

            if !ds.overview.isEmpty {
                Text(ds.overview)
                    .font(.system(size: 14.5))
                    .lineSpacing(5)
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .frame(maxWidth: 740, alignment: .leading)
            }

            // At a Glance grid (when imported)
            if !ds.atAGlance.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("At a glance")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                        ForEach(ds.atAGlance.filter { matches($0.label, $0.detail) }) { row in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.label.uppercased())
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .tracking(0.8)
                                    .foregroundStyle(Color(rgb: p.textMuted))
                                Text(row.detail)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
                        }
                    }
                }
            }

            // Themes notes + clickable Dark/Light tiles
            VStack(alignment: .leading, spacing: 12) {
                Text("Themes")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                HStack(spacing: 12) {
                    themeMiniTile(
                        title: "Dark",
                        tokens: ResolvedDesignTokens(system: ds, fallback: p, lightMode: false),
                        active: !lightMode
                    ) {
                        store.designSystemPreviewLightMode = false
                    }
                    themeMiniTile(
                        title: "Light",
                        tokens: ResolvedDesignTokens(system: ds, fallback: p, lightMode: true),
                        active: lightMode
                    ) {
                        store.designSystemPreviewLightMode = true
                    }
                }
                let themeBullets = ds.themesNotes.filter { matches($0) }
                ForEach(themeBullets, id: \.self) { note in
                    bulletRow(note, palette: p)
                }
            }

            // Voice & Writing guidelines (separate from editable rules when present)
            if !ds.voiceGuidelines.isEmpty {
                let voiceBullets = ds.voiceGuidelines.filter { matches($0) }
                if !voiceBullets.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Voice & writing")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        ForEach(voiceBullets, id: \.self) { note in
                            bulletRow(note, palette: p)
                        }
                    }
                }
            }

            // Editable Rules / Principles
            VStack(alignment: .leading, spacing: 10) {
                Text("Rules & principles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                ForEach(Array(ds.principles.enumerated()), id: \.offset) { idx, rule in
                    if matches(rule) {
                        HStack(alignment: .top, spacing: 10) {
                            Circle()
                                .fill(Color(rgb: p.textMuted))
                                .frame(width: 4, height: 4)
                                .padding(.top, 7)
                            Text(rule)
                                .font(.system(size: 13.5))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                            Spacer()
                            Button {
                                store.updateActiveDesignSystem { model in
                                    if idx < model.principles.count { model.principles.remove(at: idx) }
                                }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Color(rgb: p.textMuted))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                HStack(spacing: 8) {
                    TextField("Add rule or principle…", text: $newPrinciple)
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
    }

    // MARK: - Section 1: Colors (Semantically Grouped + Dark/Light Hex + Live WCAG + Usage + Copy)

    private func colorsSection(ds: DesignSystemModel, tokens t: ResolvedDesignTokens, palette p: ThemePalette, lightMode: Bool) -> some View {
        let colorTokens = ds.tokens.filter {
            $0.dtcgType == "color" && matches($0.name, $0.cssVar, $0.value, $0.usage, $0.group)
        }
        let grouped = groupColorTokens(colorTokens)

        return VStack(alignment: .leading, spacing: 20) {
            if normalizedQuery.isEmpty {
                OklchTonalGeneratorCard(store: store, ds: ds, tokens: t, palette: p, lightMode: lightMode)
                ContrastMatrixHeatmapView(store: store, ds: ds, palette: p, lightMode: lightMode)
            }

            if colorTokens.isEmpty {
                Text("No color tokens match your search.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(rgb: p.textSecondary))
            }

            ForEach(grouped, id: \.title) { section in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(section.title.uppercased())
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(Color(rgb: p.textMuted))
                        Text("\(section.tokens.count)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textMuted).opacity(0.75))
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                        ForEach(section.tokens) { tok in
                            colorTokenCard(tok, ds: ds, tokens: t, palette: p, lightMode: lightMode)
                        }
                    }
                }
            }
            addTokenBar(type: "color", placeholder: "#347cff", palette: p)
        }
    }

    private func colorTokenCard(_ tok: DesignToken, ds: DesignSystemModel, tokens t: ResolvedDesignTokens, palette p: ThemePalette, lightMode: Bool) -> some View {
        let activeHex = ds.resolvedColorHex(named: tok.name, lightMode: lightMode, fallback: tok.value)
        let darkHex = ds.resolvedColorHex(named: tok.name, lightMode: false, fallback: tok.value)
        let lightHex = ds.resolvedColorHex(named: tok.name, lightMode: true, fallback: tok.value)
        let lowerName = tok.name.lowercased()
        let contrastBg = (lowerName.contains("on.accent") || lowerName.contains("on-accent") || lowerName.contains("accent.fg") || lowerName.contains("accent-fg") || lowerName.contains("primary.fg"))
            ? t.accentRGB
            : t.canvasRGB
        let ratio = activeHex.hasPrefix("#") ? PaletteRGB.wcagContrastRatio(PaletteRGB(hex: activeHex), contrastBg) : 0
        let cssName = tok.cssVar.isEmpty ? "--\(tok.name.replacingOccurrences(of: ".", with: "-"))" : tok.cssVar

        return VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                Rectangle()
                    .fill(activeHex.hasPrefix("#") ? Color(rgb: PaletteRGB(hex: activeHex)) : Color(rgb: p.bgElevated))
                    .frame(height: 68)
                    .overlay(alignment: .bottomLeading) {
                        if darkHex.lowercased() != lightHex.lowercased() {
                            HStack(spacing: 4) {
                                swatchMiniChip(label: "D", hex: darkHex)
                                swatchMiniChip(label: "L", hex: lightHex)
                            }
                            .padding(6)
                        }
                    }
                if copiedTokenName == tok.name {
                    Text("Copied")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.72))
                        .foregroundStyle(.white)
                        .padding(6)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(tok.name)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button {
                        store.updateActiveDesignSystem { $0.tokens.removeAll { $0.name == tok.name } }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                            .foregroundStyle(Color(rgb: p.textMuted))
                    }
                    .buttonStyle(.plain)
                }
                Text(cssName)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .lineLimit(1)
                HStack {
                    Text(activeHex)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    Spacer()
                    if ratio > 0 {
                        Text(String(format: "%.1f:1", ratio))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(ratio >= 4.5 ? Color(rgb: p.success) : Color(rgb: p.textMuted))
                    }
                }
                if !tok.usage.isEmpty {
                    Text(tok.usage)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .lineLimit(2)
                        .padding(.top, 2)
                }
            }
            .padding(10)
            .background(Color(rgb: p.bgSurface))
        }
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
        .onTapGesture {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(activeHex, forType: .string)
            copiedTokenName = tok.name
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                if copiedTokenName == tok.name { copiedTokenName = nil }
            }
        }
    }

    private func swatchMiniChip(label: String, hex: String) -> some View {
        HStack(spacing: 3) {
            Circle()
                .fill(hex.hasPrefix("#") ? Color(rgb: PaletteRGB(hex: hex)) : Color.gray)
                .frame(width: 7, height: 7)
                .overlay(Circle().stroke(Color.white.opacity(0.5), lineWidth: 0.5))
            Text(label)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Color.black.opacity(0.58))
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }

    private func groupColorTokens(_ tokens: [DesignToken]) -> [(title: String, tokens: [DesignToken])] {
        let canonicalOrder = [
            "Text", "Fills & Surfaces", "Lines & Borders",
            "Accent & Signal", "Status", "Agents", "Brand & Palette"
        ]
        var buckets: [String: [DesignToken]] = [:]
        var extraOrder: [String] = []

        for tok in tokens {
            let groupName: String
            if !tok.group.trimmingCharacters(in: .whitespaces).isEmpty {
                groupName = tok.group
            } else {
                let n = tok.name.lowercased()
                if n.contains("agent") { groupName = "Agents" }
                else if n.contains("success") || n.contains("warn") || n.contains("danger") || n.contains("error") || n.contains("rose") || n.contains("info") || n.contains("status") { groupName = "Status" }
                else if n.contains("accent") || n.contains("signal") || n.contains("node") || n.contains("primary") { groupName = "Accent & Signal" }
                else if n.contains("text") || n.contains("ink") || n.contains("fg") { groupName = "Text" }
                else if n.contains("line") || n.contains("border") || n.contains("divider") { groupName = "Lines & Borders" }
                else if n.contains("bg") || n.contains("surface") || n.contains("canvas") || n.contains("elevated") || n.contains("overlay") { groupName = "Fills & Surfaces" }
                else { groupName = "Brand & Palette" }
            }
            if buckets[groupName] == nil {
                buckets[groupName] = []
                if !canonicalOrder.contains(groupName) {
                    extraOrder.append(groupName)
                }
            }
            buckets[groupName]?.append(tok)
        }

        let orderedKeys = canonicalOrder.filter { buckets[$0] != nil } + extraOrder
        return orderedKeys.compactMap { key in
            guard let items = buckets[key], !items.isEmpty else { return nil }
            return (title: key, tokens: items)
        }
    }

    // MARK: - Section 2: Typography (Font Families + Full Scale Specimens)

    private func typographySection(ds: DesignSystemModel, tokens t: ResolvedDesignTokens, palette p: ThemePalette) -> some View {
        let filteredScale = ds.typeScale.filter { matches($0.role, $0.cssVar, $0.family, $0.usage) }

        return VStack(alignment: .leading, spacing: 18) {
            if normalizedQuery.isEmpty {
                TypographyCraftPanel(ds: ds, tokens: t, palette: p)
            }

            // Font family cards
            if !ds.fontFamilies.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("FONT FAMILIES")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(Color(rgb: p.textMuted))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 12)], spacing: 12) {
                        ForEach(ds.fontFamilies.keys.sorted(), id: \.self) { key in
                            let stack = ds.fontFamilies[key] ?? ""
                            VStack(alignment: .leading, spacing: 6) {
                                Text(key.uppercased())
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textMuted))
                                Text("Aa Bb Cc 0123")
                                    .font(key.lowercased().contains("mono") ? t.monoFont(size: 22, weight: .medium) : (key.lowercased().contains("display") ? t.displayFont(size: 22, weight: .semibold) : t.bodyFont(size: 22, weight: .regular)))
                                    .foregroundStyle(t.textPrimary)
                                Text(stack)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(t.textSecondary)
                                    .lineLimit(2)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(t.surface)
                            .overlay(RoundedRectangle(cornerRadius: max(2, t.radiusPanel)).stroke(t.border, lineWidth: 1))
                        }
                    }
                }
            }

            // Type scale specimens
            ForEach(filteredScale) { entry in
                let fontWeight: Font.Weight = entry.weight >= 700 ? .bold : (entry.weight >= 600 ? .semibold : (entry.weight >= 500 ? .medium : .regular))
                let specimenSize = CGFloat(min(48, max(10, entry.sizePx)))
                let trackingVal = Self.parseTracking(entry.tracking, sizePx: Double(specimenSize))
                let sample = entry.isUppercase ? "THE QUICK BROWN FOX 0123456789" : "The quick brown fox jumps over 0123456789"
                let isMono = entry.fontCategory.lowercased() == "mono" || entry.family.lowercased().contains("mono")
                let isDisplay = entry.fontCategory.lowercased() == "display"

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(entry.role)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(t.accentText)
                        if !entry.cssVar.isEmpty {
                            Text(entry.cssVar)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                        }
                        Text("\(entry.family) · \(entry.sizePx)px · \(entry.weight) · \(entry.lineHeightPct)%" + (entry.tracking.isEmpty ? "" : " · \(entry.tracking)"))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textMuted))
                        Spacer()
                        Button {
                            store.updateActiveDesignSystem { $0.typeScale.removeAll { $0.role == entry.role } }
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11))
                                .foregroundStyle(Color(rgb: p.textMuted))
                        }
                        .buttonStyle(.plain)
                    }
                    Text(sample)
                        .font(isMono ? t.monoFont(size: specimenSize, weight: fontWeight) : (isDisplay ? t.displayFont(size: specimenSize, weight: fontWeight) : t.bodyFont(size: specimenSize, weight: fontWeight)))
                        .tracking(trackingVal)
                        .foregroundStyle(t.textPrimary)
                        .lineLimit(1)
                    if !entry.usage.isEmpty {
                        Text(entry.usage)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(rgb: p.textMuted))
                    }
                    if !entry.fluidClamp.isEmpty || entry.tabularNums || entry.maxMeasureCh != nil {
                        HStack(spacing: 12) {
                            if !entry.fluidClamp.isEmpty {
                                Text(entry.fluidClamp)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(t.accentText)
                                    .lineLimit(1)
                            }
                            if entry.tabularNums {
                                Text("tabular-nums")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                            }
                            if let ch = entry.maxMeasureCh {
                                Text("max \(ch)ch")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                            }
                        }
                    }
                }
                .padding(16)
                .background(t.surface)
                .overlay(RoundedRectangle(cornerRadius: max(2, t.radiusPanel)).stroke(t.border, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: max(2, t.radiusPanel)))
            }

            HStack(spacing: 8) {
                TextField("Role", text: $newTypeRole).textFieldStyle(.roundedBorder)
                TextField("Family", text: $newTypeFamily).textFieldStyle(.roundedBorder).frame(width: 150)
                TextField("px", text: $newTypeSize).textFieldStyle(.roundedBorder).frame(width: 60)
                FerroSecondaryButton(title: "Add", palette: p, isDisabled: newTypeRole.trimmingCharacters(in: .whitespaces).isEmpty) {
                    let role = newTypeRole.trimmingCharacters(in: .whitespacesAndNewlines)
                    store.updateActiveDesignSystem { model in
                        model.typeScale.removeAll { $0.role == role }
                        model.typeScale.append(TypeScaleEntry(role: role, family: newTypeFamily, sizePx: Int(newTypeSize) ?? 14, weight: 500, lineHeightPct: 140))
                    }
                    newTypeRole = ""
                }
            }
        }
    }

    // MARK: - Section 3: Spacing

    private func spacingSection(ds: DesignSystemModel, tokens t: ResolvedDesignTokens, palette p: ThemePalette) -> some View {
        let items = ds.tokens.filter { $0.dtcgType == "spacing" && matches($0.name, $0.cssVar, $0.value, $0.usage) }
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(items) { tok in
                let px = Self.parseNumeric(tok.value)
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tok.name)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        if !tok.cssVar.isEmpty && tok.cssVar != tok.name {
                            Text(tok.cssVar)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                        }
                    }
                    .frame(width: 155, alignment: .leading)
                    Text(tok.value)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .frame(width: 64, alignment: .trailing)
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(Color(rgb: p.bgElevated))
                            .frame(height: 18)
                        Rectangle()
                            .fill(t.accent)
                            .frame(width: CGFloat(max(2, min(420, px * 4.5))), height: 18)
                    }
                    if !tok.usage.isEmpty {
                        Text(tok.usage)
                            .font(.system(size: 11))
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .lineLimit(1)
                            .frame(maxWidth: 180, alignment: .leading)
                    }
                    Spacer()
                    Button {
                        store.updateActiveDesignSystem { $0.tokens.removeAll { $0.name == tok.name } }
                    } label: {
                        Image(systemName: "trash").font(.system(size: 10.5)).foregroundStyle(Color(rgb: p.textMuted))
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            }
            addTokenBar(type: "spacing", placeholder: "24px", palette: p)
        }
    }

    // MARK: - Section 4: Corner Radius

    private func radiusSection(ds: DesignSystemModel, tokens t: ResolvedDesignTokens, palette p: ThemePalette) -> some View {
        let items = ds.tokens.filter { $0.dtcgType == "radius" && matches($0.name, $0.cssVar, $0.value, $0.usage) }
        return VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 12)], spacing: 12) {
                ForEach(items) { tok in
                    let r = CGFloat(min(44, max(0, Self.parseNumeric(tok.value))))
                    VStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: r)
                            .fill(t.surface)
                            .frame(width: 96, height: 72)
                            .overlay(
                                RoundedRectangle(cornerRadius: r)
                                    .stroke(t.accent, lineWidth: 2)
                            )
                        VStack(spacing: 2) {
                            Text(tok.name)
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                            Text(tok.value)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                            if !tok.usage.isEmpty {
                                Text(tok.usage)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Color(rgb: p.textMuted))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                }
            }
            addTokenBar(type: "radius", placeholder: "8px", palette: p)
        }
    }

    // MARK: - Section 5: Shadows (Respecting Light-Mode Shadow Overrides)

    private func shadowsSection(ds: DesignSystemModel, tokens t: ResolvedDesignTokens, palette p: ThemePalette, lightMode: Bool) -> some View {
        let items = ds.tokens.filter { $0.dtcgType == "shadow" && matches($0.name, $0.cssVar, $0.value, $0.usage) }
        return VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 14)], spacing: 14) {
                ForEach(items) { tok in
                    let effectiveValue = (lightMode ? (ds.lightShadowOverrides[tok.name] ?? ds.lightShadowOverrides[tok.cssVar]) : nil) ?? tok.value
                    let isNone = effectiveValue.lowercased() == "none"
                    let isGlow = tok.name.lowercased().contains("glow") || tok.name.lowercased().contains("halo")
                    let blur: CGFloat = isNone ? 0 : (tok.name.contains("pop") || tok.name.contains("overlay") ? 22 : (isGlow ? 16 : 8))
                    let yOff: CGFloat = isNone ? 0 : (isGlow ? 0 : (tok.name.contains("pop") || tok.name.contains("overlay") ? 10 : 4))
                    VStack(alignment: .leading, spacing: 12) {
                        ZStack {
                            t.canvas
                            RoundedRectangle(cornerRadius: t.radiusPanel)
                                .fill(t.surface)
                                .frame(height: 64)
                                .padding(.horizontal, 24)
                                .overlay(
                                    RoundedRectangle(cornerRadius: t.radiusPanel)
                                        .stroke(isGlow ? t.accent.opacity(0.45) : t.border, lineWidth: 1)
                                        .padding(.horizontal, 24)
                                )
                                .shadow(
                                    color: isNone ? .clear : (isGlow ? t.accent.opacity(lightMode ? 0.22 : 0.38) : Color.black.opacity(lightMode ? 0.16 : 0.50)),
                                    radius: blur,
                                    x: 0,
                                    y: yOff
                                )
                        }
                        .frame(height: 112)
                        .clipShape(RoundedRectangle(cornerRadius: max(2, t.radiusPanel)))
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(tok.name)
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                Spacer()
                                if lightMode && ds.lightShadowOverrides[tok.name] != nil {
                                    Text("light override")
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textMuted))
                                }
                            }
                            Text(effectiveValue)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .lineLimit(2)
                            if !tok.usage.isEmpty {
                                Text(tok.usage)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color(rgb: p.textMuted))
                                    .lineLimit(2)
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                }
            }
            addTokenBar(type: "shadow", placeholder: "0 8px 24px rgba(0,0,0,0.3)", palette: p)
        }
    }

    // MARK: - Section 6: Unified Motion Studio (Duration + Easing + Rules & Effects)

    private func motionSection(ds: DesignSystemModel, tokens t: ResolvedDesignTokens, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            durationSection(ds: ds, tokens: t, palette: p)
            Divider().overlay(Color(rgb: p.borderSubtle))
            easingSection(ds: ds, tokens: t, palette: p)
            Divider().overlay(Color(rgb: p.borderSubtle))
            MotionChoreographyPanel(store: store, ds: ds, tokens: t, palette: p)
        }
    }

    // MARK: - Section 6a: Duration (Replay All + Per-Row Click-to-Replay)

    private func durationSection(ds: DesignSystemModel, tokens t: ResolvedDesignTokens, palette p: ThemePalette) -> some View {
        let items = ds.tokens.filter { $0.dtcgType == "duration" && matches($0.name, $0.cssVar, $0.value, $0.usage) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Transition timing tokens · Click any row to replay")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                Spacer()
                FerroSecondaryButton(title: "Replay All", palette: p) {
                    motionReplayToken += 1
                }
            }
            ForEach(items) { tok in
                let ms = max(40, Self.parseDurationMs(tok.value))
                DurationBarRow(token: tok, ms: ms, accent: t.accent, replayToken: motionReplayToken, palette: p)
            }
            addTokenBar(type: "duration", placeholder: "200ms", palette: p)
        }
    }

    // MARK: - Section 7: Easing (Live Curves + Animated Play Motion + Motion Rules/Effects)

    private func easingSection(ds: DesignSystemModel, tokens t: ResolvedDesignTokens, palette p: ThemePalette) -> some View {
        let items = ds.tokens.filter { $0.dtcgType == "cubicBezier" && matches($0.name, $0.cssVar, $0.value, $0.usage) }
        return VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Interactive easing curves")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                Spacer()
                FerroSecondaryButton(title: "Play Motion", palette: p) {
                    easingPlayToken += 1
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 14)], spacing: 14) {
                ForEach(items) { tok in
                    let curve = CubicBezierCurve.parse(tok.value) ?? CubicBezierCurve(x1: 0.4, y1: 0, x2: 0.2, y2: 1)
                    EasingInteractiveCard(
                        token: tok,
                        curve: curve,
                        tokens: t,
                        palette: p,
                        playToken: easingPlayToken
                    )
                }
            }
            addTokenBar(type: "cubicBezier", placeholder: "cubic-bezier(0.4, 0, 0.2, 1)", palette: p)

            if !ds.motionRules.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("MOTION RULES")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(Color(rgb: p.textMuted))
                    ForEach(ds.motionRules.filter { matches($0) }, id: \.self) { rule in
                        bulletRow(rule, palette: p)
                    }
                }
            }

            if !ds.motionEffects.isEmpty {
                let effects = ds.motionEffects.filter { matches($0.whereLabel, $0.whenTrigger, $0.whatHappens, $0.category) }
                if !effects.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("MOTION EFFECTS")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .padding(.bottom, 8)
                        VStack(spacing: 0) {
                            HStack {
                                Text("WHERE").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted)).frame(width: 140, alignment: .leading)
                                Text("WHEN").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted)).frame(width: 140, alignment: .leading)
                                Text("WHAT HAPPENS").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted)).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(rgb: p.bgElevated))
                            ForEach(effects) { fx in
                                HStack(alignment: .top) {
                                    Text(fx.whereLabel).font(.system(size: 12, weight: .medium)).foregroundStyle(Color(rgb: p.textPrimary)).frame(width: 140, alignment: .leading)
                                    Text(fx.whenTrigger).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Color(rgb: p.textSecondary)).frame(width: 140, alignment: .leading)
                                    Text(fx.whatHappens).font(.system(size: 12)).foregroundStyle(Color(rgb: p.textSecondary)).frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .overlay(alignment: .top) { Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1) }
                            }
                        }
                        .background(Color(rgb: p.bgSurface))
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
                    }
                }
            }
        }
    }

    // MARK: - Section 8: Components (100% Real Interactive FerroUIControls, Grouped)

    private func componentsSection(ds: DesignSystemModel, tokens t: ResolvedDesignTokens, palette p: ThemePalette) -> some View {
        let filtered = ds.components.filter {
            matches($0.name, $0.group, $0.summary, $0.ferroUIControlId, $0.tierLabel)
        }
        let grouped = groupComponents(filtered)

        return VStack(alignment: .leading, spacing: 20) {
            // View mode switcher + live action dispatch telemetry bar
            HStack(spacing: 12) {
                Picker("View Mode", selection: $componentsViewMode) {
                    Text("Specimens").tag(0)
                    Text("State Matrix").tag(1)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 196)

                HStack(spacing: 8) {
                    Circle()
                        .fill(t.signalNode)
                        .frame(width: 7, height: 7)
                    Text(componentsViewMode == 1 ? "6 states · 4 control families" : lastDispatchLog)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                        .lineLimit(1)
                    Spacer()
                    if componentsViewMode == 0 {
                        Text("\(filtered.count) interactive controls")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textMuted))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            }

            if componentsViewMode == 1 {
                ComponentStateMatrixView(tokens: t, palette: p, spec: ds.interactionStates)
            } else {

            if filtered.isEmpty {
                Text("No components match your search. Add a component specification below or import a design system bundle.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            }

            ForEach(grouped, id: \.title) { section in
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text(section.title.uppercased())
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(Color(rgb: p.textMuted))
                        Text("\(section.items.count)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textMuted).opacity(0.75))
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: 14)], spacing: 14) {
                        ForEach(section.items) { comp in
                            let parityText = componentParitySummary(for: comp)
                            let refCount = ds.references.filter { $0.targetScope == "component:\(comp.name)" }.count
                            FerroUIControlCard(
                                spec: comp,
                                tokens: t,
                                chrome: p,
                                onDispatch: { evt in
                                    lastDispatchLog = "\(comp.name) → \(evt)"
                                },
                                onDelete: {
                                    store.updateActiveDesignSystem { $0.components.removeAll { $0.name == comp.name } }
                                },
                                parityText: parityText,
                                referenceCount: refCount,
                                onScaffold: {
                                    scaffoldComponentSpec = comp
                                },
                                onManageReferences: {
                                    referenceTarget = ReferenceSheetTarget(scope: "component:\(comp.name)", title: comp.name)
                                }
                            )
                        }
                    }
                }
            }

            // Inline Add Component form
            HStack(spacing: 8) {
                TextField("Component name", text: $newCompName).textFieldStyle(.roundedBorder)
                StudioMenuPicker(
                    selection: $newCompGroup,
                    options: ["Actions", "Status", "Navigation", "Forms", "Containers", "Data", "Feedback", "Console", "Brand", "Motion", "Core"],
                    label: { $0 },
                    palette: p
                )
                .frame(width: 126)
                StudioMenuPicker(
                    selection: $newCompTier,
                    options: ["atom", "molecule", "organism"],
                    label: { $0 },
                    palette: p
                )
                .frame(width: 106)
                TextField("States", text: $newCompStates).textFieldStyle(.roundedBorder)
                FerroSecondaryButton(title: "Add", palette: p, isDisabled: newCompName.trimmingCharacters(in: .whitespaces).isEmpty) {
                    let name = newCompName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let states = newCompStates.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                    let mapped = FerroUIControlMapper.controlId(forName: name, group: newCompGroup)
                    store.updateActiveDesignSystem { model in
                        model.components.removeAll { $0.name == name }
                        model.components.append(
                            ComponentSpec(
                                name: name,
                                tierLabel: newCompTier,
                                states: states,
                                collapsePx: 320,
                                roleContract: name.lowercased(),
                                group: newCompGroup,
                                summary: "",
                                ferroUIControlId: mapped
                            )
                        )
                    }
                    newCompName = ""
                }
            }
            } // end specimens mode
        }
    }

    private func componentParitySummary(for comp: ComponentSpec) -> String? {
        guard let row = store.componentParityRows.first(where: {
            $0.componentName.lowercased() == comp.name.lowercased()
                || (!comp.ferroUIControlId.isEmpty && $0.ferroUIControlId == comp.ferroUIControlId)
        }), !row.matches.isEmpty else {
            return nil
        }
        return row.matches.map { match in
            match.status == .implemented
                ? "\(match.platformLabel) ✓"
                : "\(match.platformLabel) missing"
        }.joined(separator: " · ")
    }

    private func groupComponents(_ items: [ComponentSpec]) -> [(title: String, items: [ComponentSpec])] {
        let canonical = ["Actions", "Status", "Navigation", "Forms", "Feedback", "Containers", "Data", "Console", "Brand", "Motion", "Core"]
        var buckets: [String: [ComponentSpec]] = [:]
        var extra: [String] = []
        for comp in items {
            let g = comp.group.trimmingCharacters(in: .whitespaces).isEmpty ? "Core" : comp.group
            if buckets[g] == nil {
                buckets[g] = []
                if !canonical.contains(g) { extra.append(g) }
            }
            buckets[g]?.append(comp)
        }
        return (canonical.filter { buckets[$0] != nil } + extra).compactMap { k in
            guard let list = buckets[k], !list.isEmpty else { return nil }
            return (title: k, items: list)
        }
    }

    // MARK: - Section 9: Assets (Checkerboard Contrasting Wells + Click-to-Inspect)

    private func assetsSection(ds: DesignSystemModel, bundleURL: URL, palette p: ThemePalette) -> some View {
        let filtered = ds.assets.filter { matches($0.name, $0.category, $0.relativePath) }
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("\(filtered.count) persisted asset\(filtered.count == 1 ? "" : "s") inside \(ds.id).ferro-ds/assets/")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                Spacer()
                FerroSecondaryButton(title: "Add Asset…", palette: p) {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = true
                    panel.canChooseDirectories = false
                    if panel.runModal() == .OK, let url = panel.url {
                        store.addAssetToActiveDesignSystem(from: url)
                    }
                }
            }

            if filtered.isEmpty {
                Text("No assets bundled yet. Add an SVG, PNG, JPG, or import a Claude Design plugin or handoff bundle.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                    ForEach(filtered) { asset in
                        let fileURL = bundleURL.appendingPathComponent(asset.relativePath)
                        let wellLight = asset.relativePath.lowercased().contains("on-light") || asset.name.lowercased().contains("on-light")
                        let wellDark = asset.relativePath.lowercased().contains("on-dark") || asset.name.lowercased().contains("on-dark")
                        Button {
                            inspectedAsset = asset
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                ZStack {
                                    if wellLight {
                                        Color(hex: "#f8fafc")
                                    } else if wellDark {
                                        Color(hex: "#0b1120")
                                    } else {
                                        CheckerboardWell(isDark: p.isDark)
                                    }
                                    BundleAssetThumbnail(url: fileURL, palette: p)
                                }
                                .frame(height: 132)
                                .frame(maxWidth: .infinity)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: 6))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(asset.name)
                                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Text(asset.category)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textMuted))
                                        .lineLimit(1)
                                }
                            }
                            .padding(10)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Section 10: Files Explorer + 8 Export Targets

    private func filesSection(ds: DesignSystemModel, files: [BundleFileEntry], palette p: ThemePalette) -> some View {
        let filtered = files.filter { matches($0.relativePath, $0.name, $0.fileExtension) }
        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 12) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(filtered) { entry in
                            Button {
                                selectedFile = entry
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: fileIcon(for: entry.fileExtension))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(Color(rgb: p.textMuted))
                                    Text(entry.relativePath)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(selectedFile?.id == entry.id ? Color(rgb: p.textPrimary) : Color(rgb: p.textSecondary))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    Text(ByteCountFormatter.string(fromByteCount: entry.byteSize, countStyle: .file))
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textMuted))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(selectedFile?.id == entry.id ? Color(rgb: p.bgElevated) : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                }
                .frame(width: 300, height: 340, alignment: .topLeading)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))

                // Selected file split preview
                VStack(alignment: .leading, spacing: 8) {
                    if let active = selectedFile ?? filtered.first {
                        HStack {
                            Text(active.relativePath)
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text(active.fileExtension.uppercased())
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                        }
                        if ["png", "jpg", "jpeg", "webp", "svg"].contains(active.fileExtension) {
                            ZStack {
                                CheckerboardWell(isDark: p.isDark)
                                BundleAssetThumbnail(url: active.fullURL, palette: p)
                            }
                            .frame(height: 290)
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        } else if let text = try? String(contentsOf: active.fullURL, encoding: .utf8) {
                            ScrollView {
                                Text(text.prefix(16000))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.bottom, 16)
                                    .textSelection(.enabled)
                            }
                            .frame(height: 290)
                        }
                    } else {
                        Text("Save the bundle to inspect generated files.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: 340, alignment: .topLeading)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            }

            // Export Targets
            VStack(alignment: .leading, spacing: 10) {
                Text("CROSS-PLATFORM EXPORT TARGETS")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(Color(rgb: p.textMuted))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 10)], spacing: 10) {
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

            AgentContractsExportPanel(store: store, ds: ds, palette: p)
        }
    }

    // MARK: - Helpers

    private func emptyState(palette p: ThemePalette) -> some View {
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

    private func addTokenBar(type: String, placeholder: String, palette p: ThemePalette) -> some View {
        HStack(spacing: 8) {
            StudioMenuPicker(
                selection: $newTokenTier,
                options: TokenTier.allCases,
                label: { $0.label },
                palette: p
            )
            .frame(width: 118)
            TextField("token.name", text: $newTokenName).textFieldStyle(.roundedBorder)
            TextField(placeholder, text: $newTokenValue).textFieldStyle(.roundedBorder).frame(width: 190)
            FerroSecondaryButton(
                title: "Add",
                palette: p,
                isDisabled: newTokenName.trimmingCharacters(in: .whitespaces).isEmpty || newTokenValue.trimmingCharacters(in: .whitespaces).isEmpty
            ) {
                let name = newTokenName.trimmingCharacters(in: .whitespacesAndNewlines)
                let val = newTokenValue.trimmingCharacters(in: .whitespacesAndNewlines)
                store.updateActiveDesignSystem { model in
                    model.tokens.removeAll { $0.name == name }
                    model.tokens.append(DesignToken(tier: newTokenTier, name: name, dtcgType: type, value: val))
                }
                newTokenName = ""
                newTokenValue = ""
            }
        }
    }

    private func themeMiniTile(title: String, tokens t: ResolvedDesignTokens, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Circle().fill(t.accent).frame(width: 14, height: 14)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(t.textPrimary)
                    Text("\(t.canvasRGB.hexString) · \(String(format: "%.1f:1", t.contrastRatio))")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(t.textSecondary)
                }
                Spacer()
            }
            .padding(12)
            .frame(maxWidth: 260)
            .background(t.canvas)
            .overlay(RoundedRectangle(cornerRadius: max(2, t.radiusPanel)).stroke(active ? t.accent : t.border, lineWidth: active ? 1.5 : 1))
            .clipShape(RoundedRectangle(cornerRadius: max(2, t.radiusPanel)))
        }
        .buttonStyle(.plain)
    }

    private func bulletRow(_ text: String, palette p: ThemePalette) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(Color(rgb: p.textMuted)).frame(width: 4, height: 4).padding(.top, 7)
            Text(text).font(.system(size: 13.5)).lineSpacing(3).foregroundStyle(Color(rgb: p.textSecondary))
        }
    }

    private func fileIcon(for ext: String) -> String {
        switch ext {
        case "png", "jpg", "jpeg", "webp", "svg": return "photo"
        case "json": return "curlybraces"
        case "css": return "paintbrush"
        case "md": return "doc.text"
        case "ferro": return "chevron.left.forwardslash.chevron.right"
        case "html": return "globe"
        default: return "doc"
        }
    }

    private func exportExt(for target: String) -> String {
        switch target {
        case "dtcg-json", "dtcg-2025", "three-3d", "widget-catalog": return "json"
        case "tailwind-v4", "react-ts", "web-css": return "css"
        case "swiftui": return "swift"
        case "ferro-ui": return "ferro"
        case "html-pdf": return "html"
        case "design-agent-md": return "md"
        case "llms-txt": return "txt"
        default: return "txt"
        }
    }

    private static func makeStagePalette(
        system: DesignSystemModel,
        fallback p: ThemePalette,
        tokens t: ResolvedDesignTokens,
        lightMode: Bool
    ) -> ThemePalette {
        func hex(_ names: [String], _ def: String) -> PaletteRGB {
            for n in names {
                let raw = system.resolvedColorHex(named: n, lightMode: lightMode, fallback: "")
                if raw.hasPrefix("#"), raw.count >= 4 {
                    return PaletteRGB(hex: raw)
                }
            }
            return PaletteRGB(hex: def)
        }
        let defOk = lightMode ? "#15803d" : p.success.hexString
        let defWarn = lightMode ? "#b45309" : p.warning.hexString
        let defDanger = lightMode ? "#be123c" : p.danger.hexString
        let accentRGB = t.accentRGB
        let accentFg = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#ffffff"), accentRGB) >= 4.5
            ? PaletteRGB(hex: "#ffffff")
            : PaletteRGB(hex: "#0b0d12")
        return ThemePalette(
            id: p.id,
            name: system.name,
            isDark: !lightMode,
            bgCanvas: t.canvasRGB,
            bgSurface: t.surfaceRGB,
            bgElevated: t.elevatedRGB,
            borderSubtle: t.borderSubtleRGB,
            borderStrong: t.borderStrongRGB,
            textPrimary: t.textPrimaryRGB,
            textSecondary: t.textSecondaryRGB,
            textMuted: t.textMutedRGB,
            accent: accentRGB,
            accentFg: accentFg,
            success: hex(["color.success", "success"], defOk),
            warning: hex(["color.warning", "warning"], defWarn),
            danger: hex(["color.danger", "rose", "danger"], defDanger),
            radiusSm: t.prefersSquareGeometry ? 0 : min(6, t.radiusControl)
        )
    }

    private static func craftDomainTag(for sectionID: Int) -> String? {
        switch sectionID {
        case 1: return "colors"
        case 2: return "typography"
        case 6, 7: return "motion"
        case 14: return "iconography"
        case 15: return "dataviz"
        case 16: return "microcopy"
        case 17: return "patterns"
        default: return nil
        }
    }

    private static func humanInheritanceLabel(_ mode: InheritanceMode) -> String {
        switch mode {
        case .standalone: return "Standalone"
        case .fork: return "Fork"
        case .linkedBase: return "Linked Base"
        }
    }

    private static func parseNumeric(_ raw: String) -> Double {
        let pattern = #"(\d+(?:\.\d+)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..<raw.endIndex, in: raw)),
              let r = Range(match.range(at: 1), in: raw) else { return 0 }
        return Double(raw[r]) ?? 0
    }

    private static func parseDurationMs(_ raw: String) -> Double {
        let lower = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let n = parseNumeric(lower)
        if lower.contains("ms") { return n }
        if lower.hasSuffix("s") { return n * 1000.0 }
        return n
    }

    private static func parseTracking(_ raw: String, sizePx: Double) -> CGFloat {
        let lower = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = try? NSRegularExpression(pattern: #"(-?\d+(?:\.\d+)?)"#),
              let match = regex.firstMatch(in: lower, range: NSRange(lower.startIndex..<lower.endIndex, in: lower)),
              let r = Range(match.range(at: 1), in: lower),
              let v = Double(lower[r]) else { return 0 }
        if lower.contains("em") { return CGFloat(v * sizePx) }
        return CGFloat(v)
    }
}

// MARK: - Adaptive Editorial Cover Hero (Generic for ANY Design System)

private struct AdaptiveCoverHero: View {
    let ds: DesignSystemModel
    let tokens: ResolvedDesignTokens

    var body: some View {
        let hasArchitecturalCover = !(ds.coverArtRelativePath?.isEmpty ?? true)
        let cornerRadius: CGFloat = tokens.prefersSquareGeometry ? 0 : 12

        ZStack(alignment: .leading) {
            tokens.canvas

            if hasArchitecturalCover {
                // Architectural cover matching crisp editorial reference:
                // left display wordmark + sans tagline; right cobalt block w/ confined + grid,
                // small crisp signal bar, clean white/surface & ice-tint blocks, single bottom + row.
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 10) {
                        Spacer()
                        Text(ds.name)
                            .font(tokens.displayFont(size: ds.name.count > 14 ? 44 : 68, weight: .semibold))
                            .tracking(-2.0)
                            .foregroundStyle(tokens.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                        if !ds.tagline.isEmpty {
                            Text(ds.tagline)
                                .font(tokens.bodyFont(size: 13.5))
                                .foregroundStyle(tokens.textSecondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 24)
                    }
                    .padding(.leading, 36)
                    .padding(.trailing, 24)
                    .padding(.top, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    architecturalComposition()
                        .frame(width: 420, height: 288)
                        .clipped()
                }
            } else {
                // Clean token-authentic cover vertically balanced against the bundled logo or swatch motif
                ZStack {
                    LinearGradient(
                        colors: [tokens.canvas, tokens.accent.opacity(tokens.lightMode ? 0.08 : 0.14)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    HStack(alignment: .center, spacing: 32) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(ds.name)
                                .font(tokens.displayFont(size: ds.name.count > 14 ? 42 : 56, weight: .semibold))
                                .tracking(-1.8)
                                .foregroundStyle(tokens.textPrimary)
                                .lineLimit(2)
                                .minimumScaleFactor(0.6)
                            if !ds.tagline.isEmpty {
                                Text(ds.tagline)
                                    .font(tokens.bodyFont(size: 13.5))
                                    .lineSpacing(3)
                                    .foregroundStyle(tokens.textSecondary)
                                    .lineLimit(2)
                                    .frame(maxWidth: 440, alignment: .leading)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if let url = tokens.logoURL, let img = NSImage(contentsOf: url) {
                            Image(nsImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 112, height: 112)
                                .padding(18)
                                .background(tokens.surface.opacity(0.95))
                                .overlay(RoundedRectangle(cornerRadius: tokens.radiusPanel).stroke(tokens.border, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: tokens.radiusPanel))
                        } else {
                            VStack(alignment: .trailing, spacing: 10) {
                                HStack(spacing: 10) {
                                    RoundedRectangle(cornerRadius: tokens.radiusCard)
                                        .fill(tokens.accent)
                                        .frame(width: 84, height: 84)
                                    RoundedRectangle(cornerRadius: tokens.radiusCard)
                                        .fill(tokens.signalNode)
                                        .frame(width: 44, height: 84)
                                }
                                RoundedRectangle(cornerRadius: tokens.radiusCard)
                                    .fill(tokens.surface)
                                    .overlay(RoundedRectangle(cornerRadius: tokens.radiusCard).stroke(tokens.borderStrong, lineWidth: 1))
                                    .frame(width: 138, height: 48)
                            }
                        }
                    }
                    .padding(.horizontal, 36)
                    .padding(.vertical, 28)
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(tokens.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }

    /// Crisp architectural block + confined crosshair grid + single bottom + row
    private func architecturalComposition() -> some View {
        let blockInk = tokens.lightMode ? tokens.canvas.opacity(0.65) : Color.black.opacity(0.45)
        return VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 18) {
                // Primary accent block with confined 4x5 crosshair grid
                ZStack {
                    Rectangle().fill(tokens.accent)
                    VStack(spacing: 22) {
                        ForEach(0..<5, id: \.self) { _ in
                            HStack(spacing: 22) {
                                ForEach(0..<4, id: \.self) { _ in
                                    Text("+")
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(blockInk)
                                }
                            }
                        }
                    }
                }
                .frame(width: 158, height: 222)

                // Small crisp signal bar + high-contrast surface block
                VStack(alignment: .leading, spacing: 18) {
                    Rectangle()
                        .fill(tokens.signalNode)
                        .frame(width: 42, height: 14)
                    Rectangle()
                        .fill(tokens.textPrimary)
                        .frame(width: 82, height: 100)
                }

                // Quiet tinted accent block
                Rectangle()
                    .fill(tokens.accent.opacity(tokens.lightMode ? 0.36 : 0.62))
                    .frame(width: 104, height: 164)
            }
            .frame(maxWidth: .infinity, maxHeight: 226, alignment: .bottomTrailing)
            .padding(.trailing, 24)

            // Single bottom row of quiet crosshair + marks
            HStack(spacing: 22) {
                ForEach(0..<12, id: \.self) { _ in
                    Text("+")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(tokens.textMuted.opacity(0.55))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: 62, alignment: .center)
            .padding(.trailing, 18)
        }
    }
}

// MARK: - Supporting Views

private struct DurationBarRow: View {
    let token: DesignToken
    let ms: Double
    let accent: Color
    let replayToken: Int
    let palette: ThemePalette
    @State private var active = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                Text(token.name)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(rgb: palette.textPrimary))
                    .frame(width: 150, alignment: .leading)
                Text(token.value)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color(rgb: palette.textSecondary))
                    .frame(width: 64, alignment: .trailing)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color(rgb: palette.bgElevated)).frame(height: 16)
                        Rectangle()
                            .fill(accent)
                            .frame(width: active ? geo.size.width : 12, height: 16)
                            .animation(.easeInOut(duration: min(3.0, ms / 1000.0)), value: active)
                    }
                }
                .frame(height: 16)
            }
            if !token.usage.isEmpty {
                Text(token.usage)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: palette.textMuted))
                    .padding(.leading, 164)
            }
        }
        .padding(12)
        .background(Color(rgb: palette.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: palette.radiusSm + 2).stroke(Color(rgb: palette.borderSubtle), lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { replay() }
        .onChange(of: replayToken) { _, _ in replay() }
        .onAppear { active = true }
    }

    private func replay() {
        active = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            active = true
        }
    }
}

private struct EasingInteractiveCard: View {
    let token: DesignToken
    let curve: CubicBezierCurve
    let tokens: ResolvedDesignTokens
    let palette: ThemePalette
    let playToken: Int
    @State private var travel = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            EasingCurveCanvas(curve: curve, accent: tokens.accent, gridColor: Color(rgb: palette.borderSubtle))
                .frame(height: 122)
                .background(tokens.canvas)
                .clipShape(RoundedRectangle(cornerRadius: max(2, tokens.radiusControl)))

            // Animated dot track
            GeometryReader { geo in
                let maxX = max(1, geo.size.width - 12)
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color(rgb: palette.bgElevated)).frame(height: 4)
                    Circle()
                        .fill(tokens.signalNode)
                        .frame(width: 10, height: 10)
                        .offset(x: travel ? maxX : 0)
                        .animation(
                            .timingCurve(curve.x1, curve.y1, curve.x2, curve.y2, duration: 0.72),
                            value: travel
                        )
                }
            }
            .frame(height: 12)

            Text(token.name)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color(rgb: palette.textPrimary))
            Text(token.value)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Color(rgb: palette.textSecondary))
                .lineLimit(1)
            if !token.usage.isEmpty {
                Text(token.usage)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: palette.textMuted))
                    .lineLimit(2)
            }
        }
        .padding(12)
        .background(Color(rgb: palette.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: palette.radiusSm + 4).stroke(Color(rgb: palette.borderSubtle), lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { play() }
        .onChange(of: playToken) { _, _ in play() }
    }

    private func play() {
        travel = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            travel = true
        }
    }
}

private struct EasingCurveCanvas: View {
    let curve: CubicBezierCurve
    let accent: Color
    let gridColor: Color

    var body: some View {
        GeometryReader { geo in
            let pad: CGFloat = 18
            let w = max(1, geo.size.width - pad * 2)
            let h = max(1, geo.size.height - pad * 2)
            let p0 = CGPoint(x: pad, y: pad + h)
            let p1 = CGPoint(x: pad + CGFloat(curve.x1) * w, y: pad + CGFloat(1.0 - curve.y1) * h)
            let p2 = CGPoint(x: pad + CGFloat(curve.x2) * w, y: pad + CGFloat(1.0 - curve.y2) * h)
            let p3 = CGPoint(x: pad + w, y: pad)

            ZStack {
                Path { path in
                    path.addRect(CGRect(x: pad, y: pad, width: w, height: h))
                    path.move(to: p0); path.addLine(to: p3)
                }
                .stroke(gridColor, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                Path { path in
                    path.move(to: p0); path.addLine(to: p1)
                    path.move(to: p3); path.addLine(to: p2)
                }
                .stroke(gridColor.opacity(0.9), lineWidth: 1)

                Path { path in
                    path.move(to: p0)
                    path.addCurve(to: p3, control1: p1, control2: p2)
                }
                .stroke(accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

                Circle().fill(accent).frame(width: 6, height: 6).position(p0)
                Circle().fill(accent).frame(width: 6, height: 6).position(p3)
                Circle().stroke(accent, lineWidth: 1.5).frame(width: 7, height: 7).position(p1)
                Circle().stroke(accent, lineWidth: 1.5).frame(width: 7, height: 7).position(p2)
            }
        }
    }
}

private struct CheckerboardWell: View {
    let isDark: Bool

    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 12
            let c1 = isDark ? Color(hex: "#181f2c") : Color(hex: "#eef2f6")
            let c2 = isDark ? Color(hex: "#232c3d") : Color(hex: "#e2e8f0")
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(c1))
            var y: CGFloat = 0
            var row = 0
            while y < size.height {
                var x: CGFloat = row % 2 == 0 ? 0 : step
                while x < size.width {
                    ctx.fill(Path(CGRect(x: x, y: y, width: step, height: step)), with: .color(c2))
                    x += step * 2
                }
                y += step
                row += 1
            }
        }
    }
}

private struct AssetInspectorSheet: View {
    let asset: DesignAssetEntry
    let bundleURL: URL
    let palette: ThemePalette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let fileURL = bundleURL.appendingPathComponent(asset.relativePath)
        let wellLight = asset.relativePath.lowercased().contains("on-light")
        let wellDark = asset.relativePath.lowercased().contains("on-dark")
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(asset.name)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: palette.textPrimary))
                    Text("\(asset.relativePath) · \(asset.mimeType)")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: palette.textSecondary))
                }
                Spacer()
                FerroSecondaryButton(title: "Done", palette: palette) { dismiss() }
            }
            ZStack {
                if wellLight { Color(hex: "#f8fafc") }
                else if wellDark { Color(hex: "#0b1120") }
                else { CheckerboardWell(isDark: palette.isDark) }
                BundleAssetThumbnail(url: fileURL, palette: palette)
            }
            .frame(height: 360)
            .frame(maxWidth: .infinity)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(rgb: palette.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .padding(20)
        .frame(width: 600)
        .background(Color(rgb: palette.bgSurface))
    }
}

private struct BundleAssetThumbnail: View {
    let url: URL
    let palette: ThemePalette

    var body: some View {
        let ext = url.pathExtension.lowercased()
        if ext == "svg", let svgText = try? String(contentsOf: url, encoding: .utf8) {
            let safe = SVGSanitizer.sanitize(svgText)
            LivePreviewWebView(html: "<!doctype html><html><head><meta http-equiv='Content-Security-Policy' content=\"default-src 'none'; style-src 'unsafe-inline';\"><style>html,body{margin:0;width:100%;height:100%;display:flex;align-items:center;justify-content:center;background:transparent}svg{max-width:85%;max-height:85%}</style></head><body>\(safe)</body></html>")
        } else if let img = NSImage(contentsOf: url) {
            Image(nsImage: img)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .padding(10)
        } else {
            Image(systemName: "photo")
                .font(.system(size: 24))
                .foregroundStyle(Color(rgb: palette.textMuted))
        }
    }
}

private struct MultiRepoDiffBatchSheet: View {
    @Bindable var store: StudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var selectedRepoNames: Set<String> = []
    @State private var focusedRepoName: String? = nil
    @State private var isSyncing: Bool = false
    @State private var outcomesByRepo: [String: BatchSyncOutcome] = [:]

    private var affected: [RepoDiffResult] {
        store.rippleSummary.affectedRepos
    }

    private var focusedRepo: RepoDiffResult? {
        if let focusedRepoName, let match = affected.first(where: { $0.fullName == focusedRepoName }) {
            return match
        }
        return affected.first
    }

    private var canSyncPR: Bool {
        !store.policy.readOnlyDefault && store.policy.allowStorageSync
    }

    var body: some View {
        let p = store.activePalette
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Multi-Repo Sync Batch")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("\(affected.count) affected repo\(affected.count == 1 ? "" : "s") · \(store.rippleSummary.totalChangedLines) changed lines")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                Spacer()
                FerroSecondaryButton(title: "Close", palette: p) { dismiss() }
            }

            if !canSyncPR {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(Color(rgb: p.warning))
                    Text("Read-only policy is active. Enable Storage Sync in Settings → CLI / MCP & Audit to open pull requests.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(rgb: p.bgCanvas))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            }

            if affected.isEmpty {
                Text("All linked repositories match the active design system.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(rgb: p.bgCanvas))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            } else {
                HStack(alignment: .top, spacing: 12) {
                    // Left repo selector with checkboxes
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Button("Select All") {
                                selectedRepoNames = Set(affected.map(\.fullName))
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(rgb: p.accent))
                            Text("·")
                                .font(.system(size: 11))
                                .foregroundStyle(Color(rgb: p.textMuted))
                            Button("None") {
                                selectedRepoNames.removeAll()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            Spacer()
                        }

                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(affected, id: \.fullName) { repo in
                                    let isChecked = selectedRepoNames.contains(repo.fullName)
                                    let isFocused = focusedRepo?.fullName == repo.fullName
                                    let outcome = outcomesByRepo[repo.fullName]
                                    HStack(alignment: .top, spacing: 8) {
                                        Button {
                                            if isChecked {
                                                selectedRepoNames.remove(repo.fullName)
                                            } else {
                                                selectedRepoNames.insert(repo.fullName)
                                            }
                                        } label: {
                                            Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                                                .font(.system(size: 13))
                                                .foregroundStyle(Color(rgb: isChecked ? p.accent : p.textMuted))
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            focusedRepoName = repo.fullName
                                        } label: {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(repo.fullName)
                                                    .font(.system(size: 11.5, weight: isFocused ? .semibold : .medium, design: .monospaced))
                                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)
                                                Text(repo.summary)
                                                    .font(.system(size: 10.5))
                                                    .foregroundStyle(Color(rgb: p.textMuted))
                                                    .lineLimit(1)
                                                if let outcome {
                                                    if outcome.succeeded, let num = outcome.prNumber {
                                                        Text("PR #\(num) opened")
                                                            .font(.system(size: 10.5, weight: .medium))
                                                            .foregroundStyle(Color(rgb: p.success))
                                                    } else if outcome.succeeded {
                                                        Text("Synced")
                                                            .font(.system(size: 10.5, weight: .medium))
                                                            .foregroundStyle(Color(rgb: p.success))
                                                    } else if let err = outcome.error {
                                                        Text(err)
                                                            .font(.system(size: 10.5))
                                                            .foregroundStyle(Color(rgb: p.danger))
                                                            .lineLimit(2)
                                                    }
                                                }
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(8)
                                    .background(isFocused ? Color(rgb: p.bgElevated) : Color(rgb: p.bgCanvas))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: p.radiusSm)
                                            .stroke(isFocused ? Color(rgb: p.accent) : Color(rgb: p.borderSubtle), lineWidth: 1)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                                }
                            }
                        }
                    }
                    .frame(width: 268)

                    // Right diff preview pane
                    VStack(alignment: .leading, spacing: 6) {
                        if let focused = focusedRepo {
                            HStack {
                                Text(focused.fullName)
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text(focused.summary)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textMuted))
                            }
                            ScrollView([.vertical, .horizontal]) {
                                Text(focused.diffPreview.isEmpty ? "No unified diff available." : focused.diffPreview)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                    .textSelection(.enabled)
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .topLeading)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color(rgb: p.bgCanvas))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 360)
            }

            HStack(spacing: 10) {
                Text("\(selectedRepoNames.count) selected")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textMuted))
                Spacer()
                FerroPrimaryButton(
                    title: isSyncing ? "Opening PRs…" : "Open Sync PRs",
                    palette: p,
                    isDisabled: !canSyncPR || selectedRepoNames.isEmpty,
                    isLoading: isSyncing
                ) {
                    let targets = affected.map(\.fullName).filter { selectedRepoNames.contains($0) }
                    Task {
                        isSyncing = true
                        let results = await store.openBatchSyncPRs(repoFullNames: targets)
                        for res in results {
                            outcomesByRepo[res.repoFullName] = res
                        }
                        isSyncing = false
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 820)
        .background(Color(rgb: p.bgSurface))
        .onAppear {
            selectedRepoNames = Set(affected.map(\.fullName))
            focusedRepoName = affected.first?.fullName
        }
    }
}

private struct ReferenceSheetTarget: Identifiable {
    let scope: String
    let title: String
    var id: String { scope }
}

private struct ComponentScaffoldSheet: View {
    @Bindable var store: StudioStore
    let spec: ComponentSpec
    @Environment(\.dismiss) private var dismiss
    @State private var selectedRepoFullName: String = ""
    @State private var statusMessage: (text: String, isError: Bool)? = nil

    private var clonedRepos: [LinkedRepo] {
        (store.activeProject?.repos ?? []).filter { !($0.localPath ?? "").isEmpty }
    }

    var body: some View {
        let p = store.activePalette
        let preview = selectedRepoFullName.isEmpty
            ? nil
            : store.previewComponentScaffold(spec: spec, repoFullName: selectedRepoFullName)

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Scaffold \(spec.name)")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("Generate token-bound starter component code inside a linked repository.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                Spacer()
                FerroSecondaryButton(title: "Close", palette: p) { dismiss() }
            }

            if clonedRepos.isEmpty {
                Text("No locally cloned repositories linked to the active project. Clone or link a repo in Projects first.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(rgb: p.bgCanvas))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Target Repository")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    StudioMenuPicker(
                        selection: $selectedRepoFullName,
                        options: clonedRepos.map(\.fullName),
                        label: { $0 },
                        palette: p
                    )
                    .frame(maxWidth: 360)
                }

                if let preview {
                    HStack(spacing: 8) {
                        Text(preview.relativePath)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text(preview.language)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textMuted))
                        if preview.fileAlreadyExists {
                            StatusTag("Exists", tone: Color(rgb: p.warning), cornerRadius: p.radiusSm)
                        }
                    }

                    ScrollView([.vertical, .horizontal]) {
                        Text(preview.content)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                            .textSelection(.enabled)
                            .padding(12)
                            .frame(maxWidth: .infinity, minHeight: 240, alignment: .topLeading)
                    }
                    .frame(height: 280, alignment: .topLeading)
                    .background(Color(rgb: p.bgCanvas))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                }
            }

            if let msg = statusMessage {
                Text(msg.text)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color(rgb: msg.isError ? p.danger : p.success))
            }

            HStack {
                if let preview, preview.fileAlreadyExists {
                    Text("Target file already exists — writing is blocked until renamed or removed.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textMuted))
                }
                Spacer()
                FerroSecondaryButton(title: "Cancel", palette: p) { dismiss() }
                FerroPrimaryButton(
                    title: "Write Scaffold",
                    palette: p,
                    isDisabled: preview == nil || (preview?.fileAlreadyExists == true)
                ) {
                    guard let preview else { return }
                    switch store.writeComponentScaffold(preview) {
                    case .success(let url):
                        statusMessage = ("Wrote \(url.lastPathComponent)", false)
                        store.refreshComponentParity()
                    case .failure(let err):
                        statusMessage = (err.localizedDescription, true)
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 680)
        .background(Color(rgb: p.bgSurface))
        .onAppear {
            if selectedRepoFullName.isEmpty {
                selectedRepoFullName = clonedRepos.first?.fullName ?? ""
            }
        }
    }
}

private struct UpstreamDriftSheet: View {
    @Bindable var store: StudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var upstreamPath: String = ""
    @State private var tokenChoices: [String: DriftResolution] = [:]
    @State private var componentChoices: [String: DriftResolution] = [:]
    @State private var errorMessage: String? = nil
    @State private var statusMessage: String? = nil

    var body: some View {
        let p = store.activePalette
        let report = store.latestUpstreamDriftReport

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Upstream Drift")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("3-way comparison (base vs. local vs. upstream) for linked design systems.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                Spacer()
                FerroSecondaryButton(title: "Close", palette: p) { dismiss() }
            }

            HStack(spacing: 8) {
                TextField(
                    "",
                    text: $upstreamPath,
                    prompt: Text("Select upstream handoff JSON/MD/folder…").foregroundStyle(Color(rgb: p.textSecondary))
                )
                .textFieldStyle(.roundedBorder)
                FerroSecondaryButton(title: "Choose…", palette: p) {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = true
                    panel.canChooseDirectories = true
                    panel.allowsMultipleSelection = false
                    if panel.runModal() == .OK, let url = panel.url {
                        upstreamPath = url.path
                        checkDrift(url: url)
                    }
                }
                FerroSecondaryButton(
                    title: "Re-check",
                    palette: p,
                    isDisabled: upstreamPath.trimmingCharacters(in: .whitespaces).isEmpty
                ) {
                    checkDrift(url: URL(fileURLWithPath: upstreamPath.trimmingCharacters(in: .whitespaces)))
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.danger))
            }
            if let statusMessage {
                Text(statusMessage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.success))
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let report {
                        if !report.hasDrift {
                            Text("No upstream drift detected against \(report.sourceLabel).")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Color(rgb: p.success))
                                .padding(12)
                        } else {
                            if !report.tokenDiffs.isEmpty {
                                Text("TOKEN DRIFT (\(report.tokenDiffs.count))")
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textMuted))
                                ForEach(report.tokenDiffs) { item in
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.tokenName)
                                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(Color(rgb: p.textPrimary))
                                            Text("base \(item.baseValue ?? "—") · local \(item.localValue ?? "—") → upstream \(item.upstreamValue ?? "—")")
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundStyle(Color(rgb: p.textSecondary))
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }
                                        Spacer()
                                        Picker("Resolution", selection: Binding(
                                            get: { tokenChoices[item.id] ?? item.resolution },
                                            set: { tokenChoices[item.id] = $0 }
                                        )) {
                                            Text("Keep Local").tag(DriftResolution.keepLocal)
                                            Text("Take Upstream").tag(DriftResolution.takeUpstream)
                                        }
                                        .pickerStyle(.segmented)
                                        .labelsHidden()
                                        .frame(width: 210)
                                    }
                                    .padding(10)
                                    .background(Color(rgb: p.bgCanvas))
                                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                                }
                            }
                            if !report.componentDiffs.isEmpty {
                                Text("COMPONENT DRIFT (\(report.componentDiffs.count))")
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textMuted))
                                ForEach(report.componentDiffs) { item in
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.componentName)
                                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(Color(rgb: p.textPrimary))
                                            Text(item.changeSummary)
                                                .font(.system(size: 11))
                                                .foregroundStyle(Color(rgb: p.textSecondary))
                                        }
                                        Spacer()
                                        Picker("Resolution", selection: Binding(
                                            get: { componentChoices[item.id] ?? item.resolution },
                                            set: { componentChoices[item.id] = $0 }
                                        )) {
                                            Text("Keep Local").tag(DriftResolution.keepLocal)
                                            Text("Take Upstream").tag(DriftResolution.takeUpstream)
                                        }
                                        .pickerStyle(.segmented)
                                        .labelsHidden()
                                        .frame(width: 210)
                                    }
                                    .padding(10)
                                    .background(Color(rgb: p.bgCanvas))
                                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                                }
                            }
                        }
                    } else {
                        Text("Choose an upstream JSON handoff, DESIGN.md, CSS token file, or folder to compare.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .padding(14)
                    }
                }
            }
            .frame(minHeight: 220, maxHeight: 340)

            HStack {
                Spacer()
                FerroPrimaryButton(
                    title: "Apply Selected",
                    palette: p,
                    isDisabled: report?.hasDrift != true
                ) {
                    guard var resolved = store.latestUpstreamDriftReport else { return }
                    for idx in resolved.tokenDiffs.indices {
                        let id = resolved.tokenDiffs[idx].id
                        if let choice = tokenChoices[id] {
                            resolved.tokenDiffs[idx].resolution = choice
                        }
                    }
                    for idx in resolved.componentDiffs.indices {
                        let id = resolved.componentDiffs[idx].id
                        if let choice = componentChoices[id] {
                            resolved.componentDiffs[idx].resolution = choice
                        }
                    }
                    store.applyUpstreamDriftResolutions(resolved)
                    statusMessage = "Applied selected upstream drift resolutions."
                }
            }
        }
        .padding(20)
        .frame(width: 700)
        .background(Color(rgb: p.bgSurface))
        .onAppear {
            if upstreamPath.isEmpty,
               let root = store.activeDesignSystem?.origin?.sourceId,
               FileManager.default.fileExists(atPath: root) {
                upstreamPath = root
            }
            if let existing = store.latestUpstreamDriftReport {
                syncChoices(from: existing)
            }
        }
    }

    private func checkDrift(url: URL) {
        errorMessage = nil
        statusMessage = nil
        switch store.checkUpstreamDrift(upstreamURL: url) {
        case .success(let report):
            syncChoices(from: report)
        case .failure(let err):
            errorMessage = err.localizedDescription
        }
    }

    private func syncChoices(from report: UpstreamDriftReport) {
        var nextTokens: [String: DriftResolution] = [:]
        for item in report.tokenDiffs { nextTokens[item.id] = item.resolution }
        tokenChoices = nextTokens
        var nextComps: [String: DriftResolution] = [:]
        for item in report.componentDiffs { nextComps[item.id] = item.resolution }
        componentChoices = nextComps
    }
}

struct DesignReferencesSheet: View {
    @Bindable var store: StudioStore
    let targetScope: String
    let title: String
    @Environment(\.dismiss) private var dismiss
    @State private var activeTab: Int = 0
    @State private var source: String = "mobbin"
    @State private var refTitle: String = ""
    @State private var urlOrPath: String = ""
    @State private var notes: String = ""
    @State private var dnaImageURL: URL? = nil
    @State private var isExtractingDNA: Bool = false
    @State private var dnaError: String? = nil
    @State private var dnaProposalAdded: Bool = false
    @State private var mobbinQuery: String = ""
    @State private var mobbinPlatform: String = "web"

    private var scopedRefs: [DesignReferenceAttachment] {
        (store.activeDesignSystem?.references ?? []).filter { $0.targetScope == targetScope }
    }

    var body: some View {
        let p = store.activePalette
        let canAdd = !refTitle.trimmingCharacters(in: .whitespaces).isEmpty
            && !urlOrPath.trimmingCharacters(in: .whitespaces).isEmpty

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("References — \(title)")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("Attach Mobbin, Figma, or local references injected into AI assistant context.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                Spacer()
                FerroSecondaryButton(title: "Done", palette: p) { dismiss() }
            }

            Picker("View", selection: $activeTab) {
                Text("Attached & Manual").tag(0)
                Text("Browse Mobbin").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 280)

            if activeTab == 1 {
                mobbinBrowserBody(palette: p)
            } else {
                attachedAndManualBody(palette: p, canAdd: canAdd)
            }
        }
        .padding(20)
        .frame(width: 640)
        .background(Color(rgb: p.bgSurface))
    }

    @ViewBuilder
    private func mobbinBrowserBody(palette p: ThemePalette) -> some View {
        let canSearch = !mobbinQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !store.mobbinSearchLoading
        let attachedIDs = Set(scopedRefs.map(\.id))

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Search Mobbin")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    TextField("", text: $mobbinQuery, prompt: Text("Search Mobbin screens…").foregroundStyle(Color(rgb: p.textSecondary)))
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            guard canSearch else { return }
                            Task { _ = await store.searchMobbinReferences(query: mobbinQuery, platform: mobbinPlatform) }
                        }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Platform")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    StudioMenuPicker(
                        selection: $mobbinPlatform,
                        options: ["web", "ios", "android"],
                        label: { id in
                            switch id {
                            case "ios": return "iOS"
                            case "android": return "Android"
                            default: return "Web"
                            }
                        },
                        palette: p
                    )
                    .frame(width: 112)
                }
                FerroPrimaryButton(
                    title: store.mobbinSearchLoading ? "Searching…" : "Search",
                    palette: p,
                    isDisabled: !canSearch
                ) {
                    Task { _ = await store.searchMobbinReferences(query: mobbinQuery, platform: mobbinPlatform) }
                }
            }

            if let err = store.mobbinSearchError {
                HStack(spacing: 10) {
                    Text(err)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(rgb: p.warning))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    FerroSecondaryButton(title: "Open Connectors", palette: p) {
                        dismiss()
                        store.navigate(to: .connectors)
                    }
                }
                .padding(10)
                .background(Color(rgb: p.bgCanvas))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            }

            if store.mobbinSearchResults.isEmpty && !store.mobbinSearchLoading {
                VStack(spacing: 6) {
                    Image(systemName: "rectangle.stack")
                        .font(.system(size: 22))
                        .foregroundStyle(Color(rgb: p.textMuted))
                    Text("Search real app screens via Mobbin")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("Uses your connected Mobbin MCP bridge or OAuth account.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                .frame(maxWidth: .infinity, minHeight: 220)
                .background(Color(rgb: p.bgCanvas))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                        ForEach(store.mobbinSearchResults) { screen in
                            let isAttached = attachedIDs.contains("mobbin-\(screen.id)")
                            VStack(alignment: .leading, spacing: 8) {
                                mobbinPoster(screen: screen, palette: p)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(screen.title)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                        .lineLimit(1)
                                    Text("\(screen.appName) · \(screen.platformDisplay)")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Color(rgb: p.textSecondary))
                                        .lineLimit(1)
                                }
                                HStack {
                                    Spacer()
                                    if isAttached {
                                        HStack(spacing: 4) {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10, weight: .semibold))
                                            Text("Attached")
                                                .font(.system(size: 11.5, weight: .medium))
                                        }
                                        .foregroundStyle(Color(rgb: p.success))
                                    } else {
                                        FerroSecondaryButton(title: "Attach", palette: p) {
                                            store.attachMobbinReference(screen, targetScope: targetScope)
                                        }
                                    }
                                }
                            }
                            .padding(10)
                            .background(Color(rgb: p.bgCanvas))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                        }
                    }
                }
                .frame(maxHeight: 360)
            }
        }
    }

    @ViewBuilder
    private func mobbinPoster(screen: MobbinScreenSummary, palette p: ThemePalette) -> some View {
        if let raw = screen.imageURL, let url = URL(string: raw) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    mobbinStaticPoster(platform: screen.platform, platformDisplay: screen.platformDisplay, palette: p)
                }
            }
            .frame(height: 116)
            .clipShape(RoundedRectangle(cornerRadius: max(2, p.radiusSm)))
        } else {
            mobbinStaticPoster(platform: screen.platform, platformDisplay: screen.platformDisplay, palette: p)
                .frame(height: 116)
                .clipShape(RoundedRectangle(cornerRadius: max(2, p.radiusSm)))
        }
    }

    private func mobbinStaticPoster(platform: String, platformDisplay: String, palette p: ThemePalette) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: max(2, p.radiusSm))
                .fill(Color(rgb: p.bgElevated))
            VStack(spacing: 4) {
                Image(systemName: platform == "web" ? "macwindow" : "iphone")
                    .font(.system(size: 18))
                    .foregroundStyle(Color(rgb: p.textMuted))
                Text(platformDisplay)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(rgb: p.textMuted))
            }
        }
    }

    @ViewBuilder
    private func attachedAndManualBody(palette p: ThemePalette, canAdd: Bool) -> some View {
            if scopedRefs.isEmpty {
                Text("No references attached to \(title) yet.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(rgb: p.bgCanvas))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(scopedRefs) { ref in
                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 8) {
                                        Text(ref.title)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(Color(rgb: p.textPrimary))
                                        StatusTag(ref.source, tone: Color(rgb: p.textSecondary), isStatus: false, cornerRadius: p.radiusSm)
                                    }
                                    Text(ref.urlOrPath)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textSecondary))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    if !ref.notes.isEmpty {
                                        Text(ref.notes)
                                            .font(.system(size: 11))
                                            .foregroundStyle(Color(rgb: p.textMuted))
                                    }
                                }
                                Spacer()
                                Button {
                                    store.removeReference(id: ref.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Color(rgb: p.textMuted))
                                }
                                .buttonStyle(.plain)
                                .help("Remove reference")
                            }
                            .padding(10)
                            .background(Color(rgb: p.bgCanvas))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                        }
                    }
                }
                .frame(maxHeight: 160)
            }

            Divider().overlay(Color(rgb: p.borderSubtle))

            // Extract DNA from local image
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("EXTRACT DESIGN DNA")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textMuted))
                        Text(dnaImageURL?.lastPathComponent ?? "Sample dominant OKLCH colors from a local image.")
                            .font(.system(size: 11.5, design: dnaImageURL == nil ? .default : .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .lineLimit(dnaImageURL == nil ? 2 : 1)
                            .truncationMode(.middle)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    FerroSecondaryButton(title: "Choose Image…", palette: p) {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = true
                        panel.canChooseDirectories = false
                        panel.allowedContentTypes = [.png, .jpeg, .webP]
                        if panel.runModal() == .OK, let url = panel.url {
                            dnaImageURL = url
                            dnaError = nil
                            dnaProposalAdded = false
                        }
                    }
                    FerroSecondaryButton(
                        title: isExtractingDNA ? "Extracting…" : "Extract DNA",
                        palette: p,
                        isDisabled: (dnaImageURL == nil && scopedRefs.isEmpty) || isExtractingDNA
                    ) {
                        Task {
                            isExtractingDNA = true
                            dnaError = nil
                            dnaProposalAdded = false
                            let res = await store.extractReferenceDNA(
                                imageURL: dnaImageURL,
                                reference: scopedRefs.first
                            )
                            isExtractingDNA = false
                            switch res {
                            case .success:
                                dnaProposalAdded = true
                            case .failure(let err):
                                dnaError = err.localizedDescription
                            }
                        }
                    }
                }

                if let report = store.latestReferenceDNA, !report.swatches.isEmpty {
                    HStack(spacing: 2) {
                        ForEach(report.swatches) { swatch in
                            let rgb = PaletteRGB(hex: swatch.hex)
                            let fg: Color = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#ffffff"), rgb) >= 4.5
                                ? .white
                                : Color(rgb: PaletteRGB(hex: "#0b0d12"))
                            VStack(spacing: 2) {
                                Text(swatch.hex)
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(fg)
                                    .lineLimit(1)
                                Text("\(swatch.role) · \(Int(round(swatch.proportion * 100)))%")
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(fg.opacity(0.9))
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 8)
                            .padding(.horizontal, 4)
                            .frame(maxWidth: .infinity)
                            .background(Color(rgb: rgb))
                            .clipShape(RoundedRectangle(cornerRadius: max(2, p.radiusSm)))
                        }
                    }
                    HStack(spacing: 8) {
                        Text("\(report.isDarkDominant ? "Dark dominant" : "Light dominant") · \(String(format: "%.1f:1", report.suggestedContrastRatio)) · \(report.aiModelLabel)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        Spacer()
                        if dnaProposalAdded {
                            Text("Proposal added to Assistant")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color(rgb: p.success))
                        }
                        FerroSecondaryButton(title: "Guide Adaptation…", palette: p) {
                            let activeDS = store.activeDesignSystem
                            dismiss()
                            Task {
                                _ = await store.startWizard(
                                    flow: .adaptReferenceDNA,
                                    goal: "Adapt reference DNA from \(report.sourceLabel)",
                                    initialDraft: WizardAccumulatedDraft(designSystem: activeDS)
                                )
                            }
                        }
                    }
                }

                if let dnaError {
                    Text(dnaError)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.danger))
                }
            }
            .padding(10)
            .background(Color(rgb: p.bgCanvas))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))

            Divider().overlay(Color(rgb: p.borderSubtle))

            VStack(alignment: .leading, spacing: 10) {
                Text("ADD REFERENCE")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textMuted))
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Source")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        StudioMenuPicker(
                            selection: $source,
                            options: ["mobbin", "figma", "local"],
                            label: { id in
                                switch id {
                                case "mobbin": return "Mobbin"
                                case "figma": return "Figma"
                                default: return "Local File"
                                }
                            },
                            palette: p
                        )
                        .frame(width: 130)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Title")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        TextField("", text: $refTitle, prompt: Text("e.g. Onboarding Flow").foregroundStyle(Color(rgb: p.textSecondary)))
                            .textFieldStyle(.roundedBorder)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("URL or Path")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    TextField("", text: $urlOrPath, prompt: Text("https://… or /path/to/ref").foregroundStyle(Color(rgb: p.textSecondary)))
                        .textFieldStyle(.roundedBorder)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Notes (optional)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    TextField("", text: $notes, prompt: Text("Spacing or hierarchy takeaway").foregroundStyle(Color(rgb: p.textSecondary)))
                        .textFieldStyle(.roundedBorder)
                }
                HStack {
                    Spacer()
                    FerroPrimaryButton(title: "Attach Reference", palette: p, isDisabled: !canAdd) {
                        store.attachReference(DesignReferenceAttachment(
                            id: UUID().uuidString,
                            source: source,
                            title: refTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                            urlOrPath: urlOrPath.trimmingCharacters(in: .whitespacesAndNewlines),
                            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
                            targetScope: targetScope,
                            attachedAt: ISO8601DateFormatter().string(from: Date())
                        ))
                        refTitle = ""
                        urlOrPath = ""
                        notes = ""
                    }
                }
            }
    }
}

// MARK: - Art Direction Explorer Sheet (3 Parallel Variants + Layer Cherry-Pick)

private struct ArtDirectionExplorerSheet: View {
    @Bindable var store: StudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var brief: String = ""
    @State private var selectedCandidateID: String? = nil
    @State private var selectedLayers: Set<ArtDirectionLayer> = Set(ArtDirectionLayer.allCases)
    @State private var appliedBanner: String? = nil

    private var selectedCandidate: ArtDirectionCandidate? {
        guard let candidates = store.latestArtDirectionResult?.candidates, !candidates.isEmpty else {
            return nil
        }
        return candidates.first(where: { $0.id == selectedCandidateID }) ?? candidates[0]
    }

    var body: some View {
        let p = store.activePalette
        let result = store.latestArtDirectionResult
        let hasCandidates = !(result?.candidates.isEmpty ?? true)

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Creative Explore")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text(result?.sourceLabel ?? "Generate 3 distinct visual directions in parallel from one creative brief.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                Spacer()
                FerroSecondaryButton(title: "Close", palette: p) { dismiss() }
            }

            // Brief bar
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Creative brief")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    TextField("Describe tone, audience, or density…", text: $brief)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))
                }
                if hasCandidates {
                    FerroSecondaryButton(
                        title: store.isExploringArtDirections ? "Exploring…" : "Explore 3 Directions",
                        palette: p,
                        isDisabled: store.isExploringArtDirections || brief.trimmingCharacters(in: .whitespaces).isEmpty
                    ) {
                        Task { await runExplore() }
                    }
                } else {
                    FerroPrimaryButton(
                        title: store.isExploringArtDirections ? "Exploring…" : "Explore 3 Directions",
                        palette: p,
                        isDisabled: store.isExploringArtDirections || brief.trimmingCharacters(in: .whitespaces).isEmpty,
                        isLoading: store.isExploringArtDirections
                    ) {
                        Task { await runExplore() }
                    }
                }
            }

            if store.isExploringArtDirections {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Exploring 3 distinct visual directions in parallel…")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: 280, alignment: .center)
                .background(Color(rgb: p.bgCanvas))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            } else if let candidates = result?.candidates, !candidates.isEmpty {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(candidates) { candidate in
                        candidateCard(
                            candidate,
                            isSelected: (selectedCandidate?.id == candidate.id),
                            chrome: p
                        )
                        .onTapGesture {
                            selectedCandidateID = candidate.id
                            appliedBanner = nil
                        }
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Text("No directions explored yet")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("Enter a brief (for example, \"Calm technical workbench with crisp borders\") and click Explore 3 Directions.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .multilineTextAlignment(.center)
                }
                .padding(32)
                .frame(maxWidth: .infinity, minHeight: 240, alignment: .center)
                .background(Color(rgb: p.bgCanvas))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            }

            if hasCandidates {
                Divider().overlay(Color(rgb: p.borderSubtle))

                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("CHERRY-PICK LAYERS")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textMuted))
                        HStack(spacing: 14) {
                            ForEach(ArtDirectionLayer.allCases) { layer in
                                let isOn = selectedLayers.contains(layer)
                                Button {
                                    if isOn { selectedLayers.remove(layer) }
                                    else { selectedLayers.insert(layer) }
                                } label: {
                                    HStack(spacing: 6) {
                                        StudioSquareCheckbox(
                                            isChecked: isOn,
                                            accent: Color(rgb: p.accent),
                                            onAccent: Color(rgb: p.accentFg),
                                            border: Color(rgb: p.borderStrong),
                                            surface: Color(rgb: p.bgCanvas),
                                            radius: p.radiusSm
                                        )
                                        Text(layer.label)
                                            .font(.system(size: 12))
                                            .foregroundStyle(Color(rgb: p.textPrimary))
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Spacer()
                    if let appliedBanner {
                        Text(appliedBanner)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.success))
                    }
                    FerroPrimaryButton(
                        title: "Apply Selected",
                        palette: p,
                        isDisabled: selectedCandidate == nil || selectedLayers.isEmpty
                    ) {
                        guard let cand = selectedCandidate else { return }
                        store.applyArtDirection(cand, layers: selectedLayers)
                        appliedBanner = "Applied \(cand.title) (⌘Z to undo)"
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 960)
        .background(Color(rgb: p.bgSurface))
        .onAppear {
            if brief.isEmpty {
                brief = store.latestArtDirectionResult?.brief ?? "High-contrast technical workbench with calm surfaces"
            }
            if selectedCandidateID == nil {
                selectedCandidateID = store.latestArtDirectionResult?.candidates.first?.id
            }
        }
    }

    private func runExplore() async {
        appliedBanner = nil
        let res = await store.exploreArtDirections(brief: brief.trimmingCharacters(in: .whitespacesAndNewlines))
        selectedCandidateID = res?.candidates.first?.id
    }

    private func candidateCard(_ candidate: ArtDirectionCandidate, isSelected: Bool, chrome p: ThemePalette) -> some View {
        let lightMode = store.designSystemPreviewLightMode
        let tokens = ResolvedDesignTokens(system: candidate.designSystem, fallback: p, lightMode: lightMode)
        let btnSpec = ComponentSpec(name: "Button", tierLabel: "atom", states: [], collapsePx: 220, roleContract: "button", group: "Actions", ferroUIControlId: "UiButton")

        return VStack(alignment: .leading, spacing: 10) {
            // Emblem + Title header
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: max(2, tokens.radiusControl))
                        .fill(tokens.canvas)
                        .overlay(
                            RoundedRectangle(cornerRadius: max(2, tokens.radiusControl))
                                .stroke(tokens.border, lineWidth: 1)
                        )
                    if let svgData = candidate.emblemSVG.data(using: .utf8),
                       let img = NSImage(data: svgData) {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .padding(6)
                    } else {
                        RoundedRectangle(cornerRadius: max(2, tokens.radiusControl))
                            .fill(tokens.accent)
                            .frame(width: 18, height: 18)
                    }
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 1) {
                    Text(candidate.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                        .lineLimit(1)
                    Text(candidate.modelLabel)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            Text(candidate.rationale)
                .font(.system(size: 11.5))
                .foregroundStyle(Color(rgb: p.textSecondary))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            // Live token-driven mini specimen
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(Array([tokens.canvas, tokens.surface, tokens.elevated, tokens.accent, tokens.textPrimary].enumerated()), id: \.offset) { _, swatch in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(swatch)
                            .frame(height: 16)
                            .overlay(RoundedRectangle(cornerRadius: 2).stroke(tokens.borderSubtle, lineWidth: 0.7))
                    }
                }

                Text("Precision design token preview")
                    .font(tokens.displayFont(size: 13, weight: .semibold))
                    .foregroundStyle(tokens.textPrimary)
                    .lineLimit(1)

                FerroUIDynamicControl(controlId: "UiButton", spec: btnSpec, tokens: tokens) { _ in }
                    .scaleEffect(0.86, anchor: .topLeading)
                    .frame(height: 60, alignment: .topLeading)
                    .clipped()
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tokens.canvas)
            .overlay(RoundedRectangle(cornerRadius: max(2, tokens.radiusPanel)).stroke(tokens.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: max(2, tokens.radiusPanel)))

            // Honest metrics strip
            HStack(spacing: 10) {
                metricPill("WCAG", String(format: "%.1f:1", candidate.wcagMinRatio), ok: candidate.wcagMinRatio >= 4.5, palette: p)
                metricPill("APCA", String(format: "Lc %.0f", abs(candidate.apcaMinLc)), ok: abs(candidate.apcaMinLc) >= 60, palette: p)
                Spacer()
                Text("Score \(candidate.guardrailScore)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(Color(rgb: candidate.guardrailScore >= 80 ? p.success : p.warning))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color(rgb: isSelected ? p.bgElevated : p.bgCanvas))
        .overlay(
            RoundedRectangle(cornerRadius: p.radiusSm + 4)
                .stroke(isSelected ? Color(rgb: p.accent) : Color(rgb: p.borderSubtle), lineWidth: isSelected ? 2 : 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
    }

    private func metricPill(_ label: String, _ value: String, ok: Bool, palette p: ThemePalette) -> some View {
        HStack(spacing: 3) {
            Text(label)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(Color(rgb: p.textMuted))
            Text(value)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Color(rgb: ok ? p.textPrimary : p.warning))
        }
    }
}

private struct ReleaseSpecimenView: View {
    let ds: DesignSystemModel
    let tokens: ResolvedDesignTokens

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: max(2, tokens.radiusControl))
                    .fill(tokens.accent)
                    .frame(width: 20, height: 20)
                Text(ds.name)
                    .font(tokens.displayFont(size: 16, weight: .bold))
                    .foregroundStyle(tokens.textPrimary)
                Spacer()
                Text(ds.densityProfile.label)
                    .font(tokens.monoFont(size: 10))
                    .foregroundStyle(tokens.textMuted)
            }
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: max(2, tokens.radiusControl))
                    .fill(tokens.accent)
                    .frame(width: 96, height: 28)
                    .overlay {
                        Text("Primary")
                            .font(tokens.bodyFont(size: 11, weight: .semibold))
                            .foregroundStyle(tokens.onAccent)
                    }
                RoundedRectangle(cornerRadius: max(2, tokens.radiusControl))
                    .fill(tokens.surface)
                    .frame(width: 96, height: 28)
                    .overlay(
                        RoundedRectangle(cornerRadius: max(2, tokens.radiusControl))
                            .stroke(tokens.border, lineWidth: 1)
                    )
                    .overlay {
                        Text("Secondary")
                            .font(tokens.bodyFont(size: 11, weight: .medium))
                            .foregroundStyle(tokens.textPrimary)
                    }
                Spacer()
            }
            HStack(spacing: 6) {
                ForEach(ds.tokens.filter { $0.dtcgType == "color" }.prefix(6)) { tok in
                    let hex = ds.resolvedColorHex(named: tok.name, lightMode: tokens.lightMode, fallback: tok.value)
                    RoundedRectangle(cornerRadius: max(1, tokens.radiusControl / 2))
                        .fill(hex.hasPrefix("#") ? Color(rgb: PaletteRGB(hex: hex)) : tokens.elevated)
                        .frame(height: 18)
                        .overlay(
                            RoundedRectangle(cornerRadius: max(1, tokens.radiusControl / 2))
                                .stroke(tokens.borderSubtle, lineWidth: 0.75)
                        )
                }
            }
        }
        .padding(14)
        .frame(width: 420, height: 112, alignment: .topLeading)
        .background(tokens.canvas)
    }
}

private struct CutReleaseSheet: View {
    @Bindable var store: StudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var bump: SemVerBump = .patch
    @State private var syncLinkedRepos: Bool = false
    @State private var isCutting: Bool = false
    @State private var lastRelease: DesignSystemRelease? = nil
    @State private var errorMessage: String? = nil
    @State private var renderedSpecimenPNG: Data? = nil
    @State private var savedBaselinePath: String? = nil

    private var canSyncPR: Bool {
        !store.policy.readOnlyDefault && store.policy.allowStorageSync
    }

    @MainActor
    private func refreshVisualRegression() {
        guard let ds = store.activeDesignSystem else {
            renderedSpecimenPNG = nil
            return
        }
        let tokens = ResolvedDesignTokens(
            system: ds,
            fallback: store.activePalette,
            lightMode: store.designSystemPreviewLightMode
        )
        let specimen = ReleaseSpecimenView(ds: ds, tokens: tokens)
        let renderer = ImageRenderer(content: specimen)
        renderer.scale = 1.0
        guard let cgImage = renderer.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        renderedSpecimenPNG = png
        _ = store.evaluateVisualRegression(candidatePNG: png, snapshotName: "specimen")
    }

    var body: some View {
        let p = store.activePalette
        let preview = store.previewRelease(bump: bump)
        let activeProviders = store.storageProviders.filter(\.isConnected)

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cut Release")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    if let ds = store.activeDesignSystem {
                        Text("\(ds.name) · current v\(ds.version)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                }
                Spacer()
                FerroSecondaryButton(title: "Close", palette: p) { dismiss() }
            }

            HStack(spacing: 12) {
                Picker("Version Bump", selection: $bump) {
                    ForEach(SemVerBump.allCases) { b in
                        Text(b.label).tag(b)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 240)
                if let preview {
                    Text("v\(preview.previousVersion) → v\(preview.version)")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.accent))
                }
                Spacer()
            }

            if let preview {
                VStack(alignment: .leading, spacing: 6) {
                    Text("LOCK.SHA256")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textMuted))
                    Text(preview.lockSha256)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(rgb: p.bgCanvas))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))

                VStack(alignment: .leading, spacing: 6) {
                    Text("CHANGELOG PREVIEW")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textMuted))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            if preview.changelogLines.isEmpty {
                                Text("No token or component changes since v\(preview.previousVersion).")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Color(rgb: p.textMuted))
                            } else {
                                ForEach(Array(preview.changelogLines.enumerated()), id: \.offset) { _, line in
                                    Text("• \(line)")
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textSecondary))
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 32, maxHeight: 110)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(rgb: p.bgCanvas))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            }

            // Visual Regression Check
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("VISUAL REGRESSION")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textMuted))
                    Spacer()
                    if let metric = store.latestVisualRegression,
                       let baseVer = store.latestVisualRegressionBaselineVersion {
                        let label = metric.passedThreshold
                            ? String(format: "%.1f%% visual diff", metric.diffPercent)
                            : String(format: "%.1f%% regression vs v%@", metric.diffPercent, baseVer)
                        StatusTag(
                            label,
                            tone: metric.passedThreshold ? Color(rgb: p.success) : Color(rgb: p.warning),
                            cornerRadius: p.radiusSm
                        )
                    } else {
                        StatusTag("No baseline yet", tone: Color(rgb: p.textMuted), isStatus: false, cornerRadius: p.radiusSm)
                    }
                }
                if let ds = store.activeDesignSystem {
                    let tokens = ResolvedDesignTokens(system: ds, fallback: p, lightMode: store.designSystemPreviewLightMode)
                    ReleaseSpecimenView(ds: ds, tokens: tokens)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                }
                if let metric = store.latestVisualRegression, let baseVer = store.latestVisualRegressionBaselineVersion {
                    Text("\(metric.changedPixels) of \(metric.totalPixels) pixels changed vs baseline v\(baseVer) (threshold \(String(format: "%.1f%%", metric.thresholdPercent))).")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                } else {
                    Text("Cutting this release saves the first specimen baseline under receipts/snapshots/.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textMuted))
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(rgb: p.bgCanvas))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))

            VStack(alignment: .leading, spacing: 4) {
                Text("STORAGE TARGETS (\(activeProviders.count) CONNECTED)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textMuted))
                Text(activeProviders.isEmpty ? "Local Vault only" : activeProviders.map(\.name).joined(separator: " · "))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.textSecondary))
            }

            Toggle("Open Sync PRs for linked repositories", isOn: $syncLinkedRepos)
                .font(.system(size: 12))
                .disabled(!canSyncPR)
            if !canSyncPR {
                Text("Read-only policy is active — enable Storage Sync to open remote PRs.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: p.textMuted))
            }

            if let release = lastRelease {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Released v\(release.version) · \(release.storageResults.count) storage result\(release.storageResults.count == 1 ? "" : "s")")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.success))
                    if let savedBaselinePath {
                        Text("Baseline saved: \(savedBaselinePath)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    ForEach(release.storageResults) { out in
                        HStack(spacing: 6) {
                            Image(systemName: out.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(Color(rgb: out.succeeded ? p.success : p.warning))
                            Text("\(out.providerName): \(out.message)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(rgb: p.bgCanvas))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.danger))
            }

            HStack {
                if !store.releasesForActiveSystem.isEmpty {
                    Text("\(store.releasesForActiveSystem.count) recorded release\(store.releasesForActiveSystem.count == 1 ? "" : "s")")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textMuted))
                }
                Spacer()
                FerroSecondaryButton(title: "Guided Rollout…", palette: p) {
                    let targetVer = preview?.version ?? store.activeDesignSystem?.version
                    dismiss()
                    Task {
                        _ = await store.startWizard(
                            flow: .cutReleaseRollout,
                            goal: "Plan and roll out release v\(targetVer ?? "next")",
                            initialDraft: WizardAccumulatedDraft(
                                designSystem: store.activeDesignSystem,
                                releaseVersion: targetVer
                            )
                        )
                    }
                }
                FerroPrimaryButton(
                    title: isCutting ? "Cutting Release…" : "Cut Release",
                    palette: p,
                    isDisabled: store.activeDesignSystem == nil,
                    isLoading: isCutting
                ) {
                    Task {
                        isCutting = true
                        errorMessage = nil
                        refreshVisualRegression()
                        let res = await store.cutRelease(bump: bump, syncRepos: syncLinkedRepos && canSyncPR)
                        isCutting = false
                        switch res {
                        case .success(let rel):
                            lastRelease = rel
                            if let png = renderedSpecimenPNG,
                               let url = store.saveReleaseVisualBaseline(pngData: png, version: rel.version, snapshotName: "specimen") {
                                savedBaselinePath = "receipts/snapshots/\(rel.version)/\(url.lastPathComponent)"
                                _ = store.evaluateVisualRegression(candidatePNG: png, snapshotName: "specimen")
                            }
                        case .failure(let err):
                            errorMessage = err.localizedDescription
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 620)
        .background(Color(rgb: p.bgSurface))
        .onAppear { refreshVisualRegression() }
        .onChange(of: bump) { _, _ in refreshVisualRegression() }
    }
}

private extension Color {
    init(hex: String) {
        self.init(rgb: PaletteRGB(hex: hex))
    }
}
