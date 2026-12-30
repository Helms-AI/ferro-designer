import SwiftUI
import AppKit
import WebKit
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
}

// MARK: - Claude-Parity 11-Section Rendered Design System Studio

struct DesignSystemStudioView: View {
    @Bindable var store: StudioStore
    @State private var searchQuery = ""
    @State private var selectedFile: BundleFileEntry? = nil
    @State private var motionReplayToken = 0
    @State private var copiedTokenName: String? = nil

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
    @State private var newCompStates = "default, hover, focus, disabled"

    private let navItems: [(title: String, icon: String)] = [
        ("Overview", "book.pages"),
        ("Colors", "paintpalette"),
        ("Typography", "textformat"),
        ("Spacing", "arrow.left.and.right.square"),
        ("Corner radius", "viewfinder"),
        ("Shadows", "square.on.square"),
        ("Duration", "timer"),
        ("Easing", "point.topleft.down.to.point.bottomright.curvepath"),
        ("Components", "cube"),
        ("Assets", "photo.on.rectangle"),
        ("Files", "folder")
    ]

    var body: some View {
        let p = store.activePalette
        if let ds = store.activeDesignSystem {
            let bundleFiles = store.bundleFiles(for: ds.id)
            let isLight = store.designSystemPreviewLightMode
            let dsColors = DSResolvedColors(system: ds, fallback: p, lightMode: isLight)

            HStack(spacing: 0) {
                // Left sidebar matching Claude Design
                VStack(alignment: .leading, spacing: 4) {
                    // Search box
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(rgb: p.textMuted))
                        TextField("Search", text: $searchQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(Color(rgb: p.bgElevated))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                    .padding(.horizontal, 4)
                    .padding(.bottom, 6)

                    // 11 sections
                    ForEach(Array(navItems.enumerated()), id: \.offset) { idx, item in
                        Button {
                            store.designSystemSection = idx
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 12.5))
                                    .frame(width: 16)
                                    .foregroundStyle(store.designSystemSection == idx ? Color(rgb: p.textPrimary) : Color(rgb: p.textMuted))
                                Text(item.title)
                                    .font(.system(size: 12.5, weight: store.designSystemSection == idx ? .semibold : .regular))
                                    .foregroundStyle(store.designSystemSection == idx ? Color(rgb: p.textPrimary) : Color(rgb: p.textSecondary))
                                Spacer()
                                if idx == 10 {
                                    Text("\(bundleFiles.count)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textMuted))
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6.5)
                            .background(store.designSystemSection == idx ? Color(rgb: p.bgElevated) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    Divider().overlay(Color(rgb: p.borderSubtle)).padding(.vertical, 6)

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
                .frame(width: 230)
                .background(Color(rgb: p.bgSurface))
                .overlay(alignment: .trailing) {
                    Rectangle().fill(Color(rgb: p.borderSubtle)).frame(width: 1)
                }

                // Right rendered editorial stage
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        // Top contextual header
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(navItems[min(store.designSystemSection, navItems.count - 1)].title)
                                    .font(.system(size: 19, weight: .bold))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                Text("\(ds.name) v\(ds.version)" + (ds.origin.map { " · \($0.inheritanceMode.rawValue)" } ?? ""))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                            }
                            Spacer()
                            StatusTag(
                                dsColors.contrastGrade,
                                tone: dsColors.contrast >= 4.5 ? Color(rgb: p.success) : Color(rgb: p.warning),
                                cornerRadius: p.radiusSm
                            )
                            FerroPrimaryButton(title: "Save Bundle", palette: p) {
                                store.saveActiveDesignSystemToDisk()
                            }
                        }

                        switch store.designSystemSection {
                        case 0: overviewSection(ds: ds, colors: dsColors, palette: p)
                        case 1: colorsSection(ds: ds, colors: dsColors, palette: p, lightMode: isLight)
                        case 2: typographySection(ds: ds, colors: dsColors, palette: p)
                        case 3: spacingSection(ds: ds, colors: dsColors, palette: p)
                        case 4: radiusSection(ds: ds, colors: dsColors, palette: p)
                        case 5: shadowsSection(ds: ds, colors: dsColors, palette: p)
                        case 6: durationSection(ds: ds, colors: dsColors, palette: p)
                        case 7: easingSection(ds: ds, colors: dsColors, palette: p)
                        case 8: componentsSection(ds: ds, colors: dsColors, palette: p, lightMode: isLight)
                        case 9: assetsSection(ds: ds, bundleURL: store.persistence.bundleDirectoryURL(for: ds.id), palette: p)
                        default: filesSection(ds: ds, files: bundleFiles, palette: p)
                        }
                    }
                    .padding(28)
                    .frame(maxWidth: 980, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(rgb: p.bgCanvas))
            }
        } else {
            emptyState(palette: p)
        }
    }

    // MARK: - Section 0: Overview (Claude Design Hero + Themes + Voice & Principles)

    private func overviewSection(ds: DesignSystemModel, colors c: DSResolvedColors, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            // Rendered Brand Hero Card with + dot-grid & geometric blocks
            ZStack {
                Color(rgb: c.canvas)
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 10) {
                        Spacer()
                        Text(ds.name)
                            .font(.system(size: 56, weight: .bold))
                            .tracking(-1.5)
                            .foregroundStyle(Color(rgb: c.textPrimary))
                        Text(ds.tagline.isEmpty ? "Design system specification and rendered token library." : ds.tagline)
                            .font(.system(size: 14))
                            .foregroundStyle(Color(rgb: c.textSecondary))
                            .lineLimit(2)
                        Spacer()
                    }
                    .padding(.leading, 36)
                    .padding(.vertical, 28)

                    Spacer(minLength: 24)

                    // Architectural geometric motif matching Claude Design
                    ZStack(alignment: .topTrailing) {
                        // Subtle + crosshair grid
                        VStack(spacing: 18) {
                            ForEach(0..<6, id: \.self) { _ in
                                HStack(spacing: 18) {
                                    ForEach(0..<10, id: \.self) { _ in
                                        Text("+")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(Color(rgb: c.textSecondary).opacity(0.32))
                                    }
                                }
                            }
                        }
                        .padding(.trailing, 20)
                        .padding(.top, 22)

                        HStack(alignment: .bottom, spacing: 14) {
                            Rectangle()
                                .fill(Color(rgb: c.accent))
                                .frame(width: 118, height: 180)
                                .overlay {
                                    VStack(spacing: 18) {
                                        ForEach(0..<4, id: \.self) { _ in
                                            HStack(spacing: 18) {
                                                ForEach(0..<4, id: \.self) { _ in
                                                    Text("+")
                                                        .font(.system(size: 10, design: .monospaced))
                                                        .foregroundStyle(Color.black.opacity(0.42))
                                                }
                                            }
                                        }
                                    }
                                }
                            VStack(alignment: .leading, spacing: 12) {
                                Rectangle()
                                    .fill(Color(rgb: c.signal))
                                    .frame(width: 44, height: 14)
                                Rectangle()
                                    .fill(Color(rgb: c.textPrimary))
                                    .frame(width: 78, height: 96)
                            }
                            Rectangle()
                                .fill(Color(rgb: c.accent).opacity(0.65))
                                .frame(width: 82, height: 132)
                        }
                        .padding(.trailing, 22)
                        .padding(.top, 12)
                    }
                }
            }
            .frame(height: 220)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(rgb: c.border), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 10))

            if !ds.overview.isEmpty {
                Text(ds.overview)
                    .font(.system(size: 14.5))
                    .lineSpacing(4)
                    .foregroundStyle(Color(rgb: p.textSecondary))
            }

            // Dark vs Light preview tiles
            VStack(alignment: .leading, spacing: 10) {
                Text("Themes")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                HStack(spacing: 12) {
                    themeMiniTile(title: "Dark", colors: DSResolvedColors(system: ds, fallback: p, lightMode: false), active: !store.designSystemPreviewLightMode) {
                        store.designSystemPreviewLightMode = false
                    }
                    themeMiniTile(title: "Light", colors: DSResolvedColors(system: ds, fallback: p, lightMode: true), active: store.designSystemPreviewLightMode) {
                        store.designSystemPreviewLightMode = true
                    }
                }
                ForEach(ds.themesNotes, id: \.self) { note in
                    bulletRow(note, palette: p)
                }
            }

            // Voice & Principles
            VStack(alignment: .leading, spacing: 10) {
                Text("Voice & Principles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                ForEach(Array(ds.principles.enumerated()), id: \.offset) { idx, rule in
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
                HStack(spacing: 8) {
                    TextField("Add principle…", text: $newPrinciple)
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

    // MARK: - Section 1: Colors

    private func colorsSection(ds: DesignSystemModel, colors c: DSResolvedColors, palette p: ThemePalette, lightMode: Bool) -> some View {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let colorTokens = ds.tokens.filter {
            $0.dtcgType == "color" && (q.isEmpty || $0.name.lowercased().contains(q) || $0.value.lowercased().contains(q))
        }
        return VStack(alignment: .leading, spacing: 18) {
            ForEach(TokenTier.allCases, id: \.self) { tier in
                let tierItems = colorTokens.filter { $0.tier == tier }
                if !tierItems.isEmpty {
                    Text(tier.label.uppercased())
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color(rgb: p.textMuted))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 12)], spacing: 12) {
                        ForEach(tierItems) { tok in
                            let hex = ds.resolvedColorHex(named: tok.name, lightMode: lightMode, fallback: tok.value)
                            let ratio = hex.hasPrefix("#") ? PaletteRGB.wcagContrastRatio(PaletteRGB(hex: hex), c.canvas) : 0
                            VStack(alignment: .leading, spacing: 0) {
                                Rectangle()
                                    .fill(hex.hasPrefix("#") ? Color(rgb: PaletteRGB(hex: hex)) : Color(rgb: p.bgElevated))
                                    .frame(height: 68)
                                    .overlay(alignment: .topTrailing) {
                                        if copiedTokenName == tok.name {
                                            Text("Copied")
                                                .font(.system(size: 10, weight: .semibold))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(Color.black.opacity(0.65))
                                                .foregroundStyle(.white)
                                                .padding(6)
                                        }
                                    }
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(tok.name)
                                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                            .foregroundStyle(Color(rgb: p.textPrimary))
                                            .lineLimit(1)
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
                                    HStack {
                                        Text(hex)
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(Color(rgb: p.textSecondary))
                                        Spacer()
                                        if ratio > 0 {
                                            Text(String(format: "%.1f:1", ratio))
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundStyle(ratio >= 4.5 ? Color(rgb: p.success) : Color(rgb: p.textMuted))
                                        }
                                    }
                                }
                                .padding(10)
                                .background(Color(rgb: p.bgSurface))
                            }
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
                            .onTapGesture {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(hex, forType: .string)
                                copiedTokenName = tok.name
                            }
                        }
                    }
                }
            }
            addTokenBar(type: "color", placeholder: "#347cff", palette: p)
        }
    }

    // MARK: - Section 2: Typography

    private func typographySection(ds: DesignSystemModel, colors c: DSResolvedColors, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(ds.typeScale) { entry in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(entry.role)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(rgb: c.accent))
                        Text("\(entry.family) · \(entry.sizePx)px · \(entry.weight) · \(entry.lineHeightPct)%")
                            .font(.system(size: 11.5, design: .monospaced))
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
                    Text("The quick brown fox jumps over 0123456789")
                        .font(.system(
                            size: CGFloat(min(44, max(12, entry.sizePx))),
                            weight: entry.weight >= 700 ? .bold : (entry.weight >= 600 ? .semibold : (entry.weight >= 500 ? .medium : .regular)),
                            design: entry.family.lowercased().contains("mono") ? .monospaced : .default
                        ))
                        .foregroundStyle(Color(rgb: c.textPrimary))
                        .lineLimit(1)
                }
                .padding(18)
                .background(Color(rgb: c.surface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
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

    private func spacingSection(ds: DesignSystemModel, colors c: DSResolvedColors, palette p: ThemePalette) -> some View {
        let items = ds.tokens.filter { $0.dtcgType == "spacing" }
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(items) { tok in
                let px = Self.parseNumeric(tok.value)
                HStack(spacing: 14) {
                    Text(tok.name)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                        .frame(width: 140, alignment: .leading)
                    Text(tok.value)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .frame(width: 72, alignment: .trailing)
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(Color(rgb: p.bgElevated))
                            .frame(height: 18)
                        Rectangle()
                            .fill(Color(rgb: c.accent))
                            .frame(width: CGFloat(max(2, min(460, px * 3.5))), height: 18)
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

    private func radiusSection(ds: DesignSystemModel, colors c: DSResolvedColors, palette p: ThemePalette) -> some View {
        let items = ds.tokens.filter { $0.dtcgType == "radius" }
        return VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                ForEach(items) { tok in
                    let r = CGFloat(min(44, max(0, Self.parseNumeric(tok.value))))
                    VStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: r)
                            .fill(Color(rgb: c.surface))
                            .frame(width: 96, height: 72)
                            .overlay(
                                RoundedRectangle(cornerRadius: r)
                                    .stroke(Color(rgb: c.accent), lineWidth: 2)
                            )
                        VStack(spacing: 2) {
                            Text(tok.name)
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                            Text(tok.value)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                }
            }
            addTokenBar(type: "radius", placeholder: "8px", palette: p)
        }
    }

    // MARK: - Section 5: Shadows

    private func shadowsSection(ds: DesignSystemModel, colors c: DSResolvedColors, palette p: ThemePalette) -> some View {
        let items = ds.tokens.filter { $0.dtcgType == "shadow" }
        return VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                ForEach(items) { tok in
                    let isNone = tok.value.lowercased() == "none"
                    let blur: CGFloat = isNone ? 0 : (tok.name.contains("overlay") ? 26 : (tok.name.contains("card") ? 14 : 4))
                    let yOff: CGFloat = isNone ? 0 : (tok.name.contains("overlay") ? 12 : (tok.name.contains("card") ? 6 : 2))
                    VStack(alignment: .leading, spacing: 14) {
                        ZStack {
                            Color(rgb: c.canvas)
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(rgb: c.surface))
                                .frame(height: 64)
                                .padding(.horizontal, 22)
                                .shadow(color: Color.black.opacity(isNone ? 0 : 0.48), radius: blur, x: 0, y: yOff)
                        }
                        .frame(height: 108)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tok.name)
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                            Text(tok.value)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                                .lineLimit(2)
                        }
                    }
                    .padding(12)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                }
            }
            addTokenBar(type: "shadow", placeholder: "0 8px 24px rgba(0,0,0,0.3)", palette: p)
        }
    }

    // MARK: - Section 6: Duration

    private func durationSection(ds: DesignSystemModel, colors c: DSResolvedColors, palette p: ThemePalette) -> some View {
        let items = ds.tokens.filter { $0.dtcgType == "duration" }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Transition timing tokens")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                Spacer()
                FerroSecondaryButton(title: "Replay", palette: p) {
                    motionReplayToken += 1
                }
            }
            ForEach(items) { tok in
                let ms = max(50, Self.parseNumeric(tok.value))
                DurationBarRow(token: tok, ms: ms, accent: Color(rgb: c.accent), replayToken: motionReplayToken, palette: p)
            }
            addTokenBar(type: "duration", placeholder: "200ms", palette: p)
        }
    }

    // MARK: - Section 7: Easing (Rendered Cubic-Bezier Curves)

    private func easingSection(ds: DesignSystemModel, colors c: DSResolvedColors, palette p: ThemePalette) -> some View {
        let items = ds.tokens.filter { $0.dtcgType == "cubicBezier" }
        return VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                ForEach(items) { tok in
                    let curve = CubicBezierCurve.parse(tok.value) ?? CubicBezierCurve(x1: 0.4, y1: 0, x2: 0.2, y2: 1)
                    VStack(alignment: .leading, spacing: 10) {
                        EasingCurveCanvas(curve: curve, accent: Color(rgb: c.accent), gridColor: Color(rgb: p.borderSubtle))
                            .frame(height: 128)
                            .background(Color(rgb: c.canvas))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        Text(tok.name)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text(tok.value)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    .padding(12)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                }
            }
            addTokenBar(type: "cubicBezier", placeholder: "cubic-bezier(0.4, 0, 0.2, 1)", palette: p)
        }
    }

    // MARK: - Section 8: Components (Live Rendered Specimens + Guideline Cards)

    private func componentsSection(ds: DesignSystemModel, colors c: DSResolvedColors, palette p: ThemePalette, lightMode: Bool) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            // Live rendered interactive-style component showcase
            LivePreviewWebView(html: Self.componentsSpecimenHTML(system: ds, colors: c, lightMode: lightMode))
                .frame(height: 360)
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: c.border), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))

            // Component spec list
            Text("COMPONENT SPECIFICATIONS")
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Color(rgb: p.textMuted))
            ForEach(ds.components) { comp in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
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
                        store.updateActiveDesignSystem { $0.components.removeAll { $0.name == comp.name } }
                    } label: {
                        Image(systemName: "trash").font(.system(size: 11)).foregroundStyle(Color(rgb: p.textMuted))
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

    // MARK: - Section 9: Assets (Real Persisted Brand Logos & Screens)

    private func assetsSection(ds: DesignSystemModel, bundleURL: URL, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("\(ds.assets.count) persisted asset\(ds.assets.count == 1 ? "" : "s") inside \(ds.id).ferro-ds/assets/")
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

            if ds.assets.isEmpty {
                Text("No assets bundled yet. Add an SVG, PNG, JPG, or import a Claude Design plugin or handoff bundle.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                    ForEach(ds.assets) { asset in
                        let fileURL = bundleURL.appendingPathComponent(asset.relativePath)
                        VStack(alignment: .leading, spacing: 8) {
                            BundleAssetThumbnail(url: fileURL, palette: p)
                                .frame(height: 132)
                                .frame(maxWidth: .infinity)
                                .background(Color(rgb: p.bgElevated))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            HStack {
                                Text(asset.name)
                                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                    .lineLimit(1)
                                Spacer()
                                StatusTag(asset.category, tone: Color(rgb: p.textSecondary), isStatus: false, cornerRadius: p.radiusSm)
                            }
                        }
                        .padding(10)
                        .background(Color(rgb: p.bgSurface))
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    }
                }
            }
        }
    }

    // MARK: - Section 10: Files Explorer + 8 Export Targets

    private func filesSection(ds: DesignSystemModel, files: [BundleFileEntry], palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(files) { entry in
                        Button {
                            selectedFile = entry
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: fileIcon(for: entry.fileExtension))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Color(rgb: p.textMuted))
                                Text(entry.relativePath)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(selectedFile?.id == entry.id ? Color(rgb: p.textPrimary) : Color(rgb: p.textSecondary))
                                    .lineLimit(1)
                                Spacer()
                                Text(ByteCountFormatter.string(fromByteCount: entry.byteSize, countStyle: .file))
                                    .font(.system(size: 10.5, design: .monospaced))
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
                .frame(width: 280, alignment: .topLeading)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))

                // Selected file preview
                VStack(alignment: .leading, spacing: 8) {
                    if let active = selectedFile ?? files.first {
                        Text(active.relativePath)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        if ["png", "jpg", "jpeg", "webp", "svg"].contains(active.fileExtension) {
                            BundleAssetThumbnail(url: active.fullURL, palette: p)
                                .frame(height: 280)
                                .frame(maxWidth: .infinity)
                        } else if let text = try? String(contentsOf: active.fullURL, encoding: .utf8) {
                            ScrollView {
                                Text(text.prefix(12000))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                            .frame(height: 280)
                        }
                    } else {
                        Text("Save the bundle to inspect generated files.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            }

            // Export Targets
            VStack(alignment: .leading, spacing: 10) {
                Text("CROSS-PLATFORM EXPORT TARGETS")
                    .font(.system(size: 10.5, weight: .semibold))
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
            Picker("Tier", selection: $newTokenTier) {
                ForEach(TokenTier.allCases, id: \.self) { t in Text(t.label).tag(t) }
            }
            .labelsHidden()
            .frame(width: 110)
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

    private func themeMiniTile(title: String, colors c: DSResolvedColors, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Circle().fill(Color(rgb: c.accent)).frame(width: 14, height: 14)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color(rgb: c.textPrimary))
                    Text("\(c.canvas.hexString) · \(String(format: "%.1f:1", c.contrast))")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: c.textSecondary))
                }
                Spacer()
            }
            .padding(12)
            .frame(maxWidth: 260)
            .background(Color(rgb: c.canvas))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? Color(rgb: c.accent) : Color(rgb: c.border), lineWidth: active ? 1.5 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    private func bulletRow(_ text: String, palette p: ThemePalette) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(Color(rgb: p.textMuted)).frame(width: 4, height: 4).padding(.top, 7)
            Text(text).font(.system(size: 13.5)).foregroundStyle(Color(rgb: p.textSecondary))
        }
    }

    private func fileIcon(for ext: String) -> String {
        switch ext {
        case "png", "jpg", "jpeg", "webp", "svg": return "photo"
        case "json": return "curlybraces"
        case "css": return "paintbrush"
        case "md": return "doc.text"
        case "ferro": return "chevron.left.forwardslash.chevron.right"
        default: return "doc"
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

    private static func parseNumeric(_ raw: String) -> Double {
        let pattern = #"(\d+(?:\.\d+)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..<raw.endIndex, in: raw)),
              let r = Range(match.range(at: 1), in: raw) else { return 0 }
        return Double(raw[r]) ?? 0
    }

    private static func componentsSpecimenHTML(system: DesignSystemModel, colors c: DSResolvedColors, lightMode: Bool) -> String {
        let radiusStr = system.tokens.first(where: { $0.name.contains("radius.control") || $0.name.contains("radius.sm") })?.value ?? "4px"
        let esc = AppDesignerView.escapeHTML
        let btnBg = esc(c.accent.hexString)
        let bg = esc(c.canvas.hexString)
        let surf = esc(c.surface.hexString)
        let brd = esc(c.border.hexString)
        let fg = esc(c.textPrimary.hexString)
        let sub = esc(c.textSecondary.hexString)
        let sig = esc(c.signal.hexString)
        let btnFg = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#ffffff"), c.accent) >= 4.5 ? "#ffffff" : "#080f20"
        let r = esc(radiusStr)
        let themeLabel = lightMode ? "Light" : "Dark"

        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline';">
        <style>
        *{box-sizing:border-box;margin:0;padding:0;font-family:-apple-system,BlinkMacSystemFont,sans-serif}
        body{background:\(bg);color:\(fg);padding:24px;display:grid;gap:18px}
        .section{display:grid;gap:10px}
        .lbl{font:600 10px/1 ui-monospace,monospace;letter-spacing:.08em;text-transform:uppercase;color:\(sub)}
        .row{display:flex;gap:10px;align-items:center;flex-wrap:wrap}
        .btn{border:1px solid \(brd);border-radius:\(r);padding:8px 14px;font:600 12.5px/1 -apple-system,sans-serif;background:\(surf);color:\(fg)}
        .btn-p{background:\(btnBg);border-color:\(btnBg);color:\(btnFg)}
        .btn-f{box-shadow:0 0 0 2px \(sig)}
        .btn-d{opacity:.42}
        .inp{background:\(surf);border:1px solid \(brd);border-radius:\(r);padding:8px 12px;font-size:12.5px;color:\(fg);width:200px}
        .inp-f{border-color:\(sig)}
        .badge{font:600 11px/1 ui-monospace,monospace;padding:4px 8px;border-radius:\(r);border:1px solid \(brd);color:\(sub)}
        .badge-a{border-color:\(btnBg);color:\(btnBg)}
        .badge-s{border-color:\(sig);color:\(sig)}
        .grid{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:10px}
        .card{background:\(surf);border:1px solid \(brd);border-radius:\(r);padding:14px}
        .card span{display:block;font-size:11px;color:\(sub);margin-bottom:4px}
        .card strong{font:600 16px/1.2 ui-monospace,monospace;color:\(fg)}
        .nav{background:\(surf);border:1px solid \(brd);border-radius:\(r);padding:10px 14px;display:flex;justify-content:space-between;align-items:center}
        .tabs{display:flex;gap:14px;font-size:12.5px;color:\(sub)}
        .tabs b{color:\(fg);border-bottom:2px solid \(sig);padding-bottom:4px}
        </style></head><body>
        <div class="nav"><strong>\(esc(system.name))</strong><div class="tabs"><b>Overview</b><span>Tokens</span><span>Components</span></div><span class="badge">\(themeLabel)</span></div>
        <div class="section"><span class="lbl">Button · default / secondary / focus / disabled</span>
          <div class="row"><span class="btn btn-p">Primary Action</span><span class="btn">Secondary</span><span class="btn btn-f">Focused</span><span class="btn btn-d">Disabled</span></div>
        </div>
        <div class="section"><span class="lbl">Input & Badges</span>
          <div class="row"><span class="inp">Search tokens…</span><span class="inp inp-f">Active focus</span><span class="badge badge-a">Active</span><span class="badge badge-s">Signal</span><span class="badge">Neutral</span></div>
        </div>
        <div class="section"><span class="lbl">MetricCard</span>
          <div class="grid">
            <div class="card"><span>Tokens</span><strong>\(system.tokens.count)</strong></div>
            <div class="card"><span>Components</span><strong>\(system.components.count)</strong></div>
            <div class="card"><span>Contrast</span><strong>\(String(format: "%.1f:1", c.contrast))</strong></div>
          </div>
        </div>
        </body></html>
        """
    }
}

// MARK: - Supporting Views

private struct DSResolvedColors {
    let canvas: PaletteRGB
    let surface: PaletteRGB
    let border: PaletteRGB
    let textPrimary: PaletteRGB
    let textSecondary: PaletteRGB
    let accent: PaletteRGB
    let signal: PaletteRGB
    let contrast: Double
    let contrastGrade: String

    init(system: DesignSystemModel, fallback p: ThemePalette, lightMode: Bool) {
        self.canvas = PaletteRGB(hex: system.resolvedColorHex(named: "color.canvas", lightMode: lightMode, fallback: lightMode ? "#f8fafc" : p.bgCanvas.hexString))
        self.surface = PaletteRGB(hex: system.resolvedColorHex(named: "color.surface", lightMode: lightMode, fallback: lightMode ? "#ffffff" : p.bgSurface.hexString))
        self.border = PaletteRGB(hex: system.resolvedColorHex(named: "color.border", lightMode: lightMode, fallback: lightMode ? "#cbd5e1" : p.borderSubtle.hexString))
        self.textPrimary = PaletteRGB(hex: system.resolvedColorHex(named: "color.text.primary", lightMode: lightMode, fallback: lightMode ? "#0f172a" : p.textPrimary.hexString))
        self.textSecondary = PaletteRGB(hex: system.resolvedColorHex(named: "color.text.secondary", lightMode: lightMode, fallback: lightMode ? "#475569" : p.textSecondary.hexString))
        self.accent = PaletteRGB(hex: system.resolvedColorHex(named: "color.accent", lightMode: lightMode, fallback: p.accent.hexString))
        self.signal = PaletteRGB(hex: system.resolvedColorHex(named: "color.signal", lightMode: lightMode, fallback: lightMode ? "#b03e08" : "#ff6b16"))
        self.contrast = PaletteRGB.wcagContrastRatio(self.textPrimary, self.canvas)
        self.contrastGrade = self.contrast >= 7.0 ? "WCAG AAA" : (self.contrast >= 4.5 ? "WCAG AA" : "Contrast Warn")
    }
}

private struct DurationBarRow: View {
    let token: DesignToken
    let ms: Double
    let accent: Color
    let replayToken: Int
    let palette: ThemePalette
    @State private var active = false

    var body: some View {
        HStack(spacing: 14) {
            Text(token.name)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color(rgb: palette.textPrimary))
                .frame(width: 140, alignment: .leading)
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
                        .animation(.easeInOut(duration: ms / 1000.0), value: active)
                }
            }
            .frame(height: 16)
        }
        .padding(12)
        .background(Color(rgb: palette.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: palette.radiusSm + 2).stroke(Color(rgb: palette.borderSubtle), lineWidth: 1))
        .onChange(of: replayToken) { _, _ in
            active = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                active = true
            }
        }
        .onAppear { active = true }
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
                .padding(8)
        } else {
            Image(systemName: "photo")
                .font(.system(size: 24))
                .foregroundStyle(Color(rgb: palette.textMuted))
        }
    }
}
