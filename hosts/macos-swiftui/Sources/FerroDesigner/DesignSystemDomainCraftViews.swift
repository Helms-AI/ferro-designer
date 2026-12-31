import SwiftUI
import AppKit
import FerroDesignerKit

@MainActor
private func craftCardHeader(title: String, subtitle: String, palette p: ThemePalette) -> some View {
    VStack(alignment: .leading, spacing: 2) {
        Text(title)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color(rgb: p.textPrimary))
        Text(subtitle)
            .font(.system(size: 12))
            .foregroundStyle(Color(rgb: p.textSecondary))
            .fixedSize(horizontal: false, vertical: true)
    }
}

private func craftReadableOnHex(_ hex: String) -> Color {
    let rgb = PaletteRGB(hex: hex)
    return PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#ffffff"), rgb) >= 4.5
        ? .white
        : Color(rgb: PaletteRGB(hex: "#0b0d12"))
}

// MARK: - 1. Iconography Studio (#5)

struct IconographyStudioView: View {
    @Bindable var store: StudioStore
    let ds: DesignSystemModel
    let tokens: ResolvedDesignTokens
    let palette: ThemePalette

    @State private var hasCustomSVG: Bool = false
    @State private var svgDraft: String = """
    <svg viewBox="0 0 24 24" fill="none" stroke="#f8fafc" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">
      <rect x="4" y="4" width="16" height="16" rx="2"/>
      <path d="M9 12l2 2 4-4"/>
    </svg>
    """

    private func defaultSVG(strokeHex: String, strokeWidth: Double, lineCap: String, lineJoin: String) -> String {
        """
        <svg viewBox="0 0 24 24" fill="none" stroke="\(strokeHex)" stroke-width="\(String(format: "%.2g", strokeWidth))" stroke-linecap="\(lineCap)" stroke-linejoin="\(lineJoin)">
          <rect x="4" y="4" width="16" height="16" rx="2"/>
          <path d="M9 12l2 2 4-4"/>
        </svg>
        """
    }

    private func previewWellBackground(for svg: String, defaultBg: Color) -> Color {
        guard let regex = try? NSRegularExpression(pattern: #"stroke\s*=\s*["'](#[0-9a-fA-F]{3,6})["']"#),
              let match = regex.firstMatch(in: svg, range: NSRange(svg.startIndex..<svg.endIndex, in: svg)),
              let r = Range(match.range(at: 1), in: svg) else {
            return defaultBg
        }
        let strokeHex = String(svg[r])
        let l = OklchColor(hex: strokeHex).l
        if l >= 0.72 { return Color(rgb: PaletteRGB(hex: "#0b0d12")) }
        if l <= 0.28 { return Color(rgb: PaletteRGB(hex: "#f8fafc")) }
        return defaultBg
    }

    var body: some View {
        let p = palette
        let spec = ds.iconography
        let allowedHexes = ds.tokens
            .filter { $0.dtcgType == "color" }
            .map { ds.resolvedColorHex(named: $0.name, lightMode: tokens.lightMode, fallback: $0.value) }
        let audit = IconographyConformanceService.auditSVG(
            svgDraft,
            spec: spec,
            allowedPaletteHexes: allowedHexes
        )

        VStack(alignment: .leading, spacing: 20) {
            // Iconography rules editor
            VStack(alignment: .leading, spacing: 14) {
                craftCardHeader(
                    title: "Stroke & Optical Grid Spec",
                    subtitle: "Active rules are injected automatically into Asset Forge SVG generation prompts.",
                    palette: p
                )

                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        craftSliderRow(
                            label: "Stroke width",
                            valueText: String(format: "%.2fpx", spec.strokeWidthPx),
                            value: Binding(
                                get: { spec.strokeWidthPx },
                                set: { var s = spec; s.strokeWidthPx = $0; store.updateIconography(s) }
                            ),
                            range: 1.0...2.5,
                            step: 0.25,
                            palette: p
                        )
                        craftSliderRow(
                            label: "Optical padding",
                            valueText: String(format: "%.1fpx", spec.opticalPaddingPx),
                            value: Binding(
                                get: { spec.opticalPaddingPx },
                                set: { var s = spec; s.opticalPaddingPx = $0; store.updateIconography(s) }
                            ),
                            range: 0.0...4.0,
                            step: 0.5,
                            palette: p
                        )
                        craftSliderRow(
                            label: "Corner radius",
                            valueText: String(format: "%.1fpx", spec.cornerRadiusPx),
                            value: Binding(
                                get: { spec.cornerRadiusPx },
                                set: { var s = spec; s.cornerRadiusPx = $0; store.updateIconography(s) }
                            ),
                            range: 0.0...4.0,
                            step: 0.5,
                            palette: p
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Line cap")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                            Picker("Line cap", selection: Binding(
                                get: { spec.lineCap },
                                set: { var s = spec; s.lineCap = $0; store.updateIconography(s) }
                            )) {
                                Text("Round").tag("round")
                                Text("Square").tag("square")
                                Text("Butt").tag("butt")
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Line join")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                            Picker("Line join", selection: Binding(
                                get: { spec.lineJoin },
                                set: { var s = spec; s.lineJoin = $0; store.updateIconography(s) }
                            )) {
                                Text("Round").tag("round")
                                Text("Miter").tag("miter")
                                Text("Bevel").tag("bevel")
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        // Optical grid scale specimen (12 / 16 / 20 / 24px)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Grid scale specimen")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                            HStack(spacing: 12) {
                                ForEach(spec.gridSizesPx, id: \.self) { size in
                                    VStack(spacing: 4) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 2)
                                                .fill(Color(rgb: p.bgCanvas))
                                                .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                            Rectangle()
                                                .stroke(tokens.accent.opacity(0.45), style: StrokeStyle(lineWidth: 0.7, dash: [2, 2]))
                                                .padding(CGFloat(max(1, Int(spec.opticalPaddingPx))))
                                            Path { path in
                                                let s = CGFloat(size)
                                                let pad = CGFloat(max(2, Int(spec.opticalPaddingPx) + 1))
                                                path.move(to: CGPoint(x: pad, y: s * 0.52))
                                                path.addLine(to: CGPoint(x: s * 0.42, y: s - pad))
                                                path.addLine(to: CGPoint(x: s - pad, y: pad + 1))
                                            }
                                            .stroke(
                                                Color(rgb: p.textPrimary),
                                                style: StrokeStyle(
                                                    lineWidth: CGFloat(spec.strokeWidthPx),
                                                    lineCap: spec.lineCap == "square" ? .square : (spec.lineCap == "butt" ? .butt : .round),
                                                    lineJoin: spec.lineJoin == "miter" ? .miter : (spec.lineJoin == "bevel" ? .bevel : .round)
                                                )
                                            )
                                        }
                                        .frame(width: CGFloat(max(24, size + 10)), height: CGFloat(max(24, size + 10)))
                                        Text("\(size)px")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(Color(rgb: p.textMuted))
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(16)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))

            // SVG Conformance Audit
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    craftCardHeader(
                        title: "SVG Conformance Check",
                        subtitle: "Validates stroke width, viewBox geometry, off-palette hexes, and script safety.",
                        palette: p
                    )
                    Spacer()
                    StatusTag(
                        audit.isPassing ? "Conforming" : "\(audit.issues.count) issue\(audit.issues.count == 1 ? "" : "s")",
                        tone: audit.isPassing ? Color(rgb: p.success) : Color(rgb: p.warning),
                        cornerRadius: p.radiusSm
                    )
                }

                HStack(alignment: .top, spacing: 14) {
                    // Rendered SVG preview well (auto-contrasted against SVG stroke luminance)
                    ZStack {
                        RoundedRectangle(cornerRadius: p.radiusSm + 2)
                            .fill(previewWellBackground(for: svgDraft, defaultBg: Color(rgb: p.bgCanvas)))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        if let data = svgDraft.data(using: .utf8), let img = NSImage(data: data) {
                            Image(nsImage: img)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 56, height: 56)
                        } else {
                            Text("Invalid SVG")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                        }
                    }
                    .frame(width: 108, height: 108)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("SVG markup")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        TextEditor(text: Binding(
                            get: { svgDraft },
                            set: { svgDraft = $0; hasCustomSVG = true }
                        ))
                            .font(.system(size: 11, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .foregroundStyle(Color(rgb: p.textPrimary))
                            .padding(6)
                            .frame(height: 92)
                            .background(Color(rgb: p.bgCanvas))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    }
                    .frame(maxWidth: .infinity)
                }

                HStack(spacing: 16) {
                    Text("ViewBox: \(audit.detectedViewBox ?? "none")")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    Text("Stroke: \(audit.detectedStrokeWidth.map { String(format: "%.2fpx", $0) } ?? "unset")")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    if !audit.offPaletteHexes.isEmpty {
                        Text("Off-palette: \(audit.offPaletteHexes.joined(separator: ", "))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.warning))
                    }
                }

                if !audit.issues.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(audit.issues) { issue in
                            HStack(spacing: 10) {
                                StatusTag(
                                    issue.severity.rawValue.capitalized,
                                    tone: issue.severity == .error ? Color(rgb: p.danger) : Color(rgb: p.warning),
                                    cornerRadius: p.radiusSm
                                )
                                Text(issue.message)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                Spacer()
                            }
                            .padding(8)
                            .background(Color(rgb: p.bgCanvas))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        }
                    }
                }
            }
            .padding(16)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
        }
        .onAppear {
            if !hasCustomSVG {
                svgDraft = defaultSVG(
                    strokeHex: p.textPrimary.hexString,
                    strokeWidth: spec.strokeWidthPx,
                    lineCap: spec.lineCap,
                    lineJoin: spec.lineJoin
                )
            }
        }
        .onChange(of: tokens.lightMode) { _, _ in
            if !hasCustomSVG {
                svgDraft = defaultSVG(
                    strokeHex: p.textPrimary.hexString,
                    strokeWidth: spec.strokeWidthPx,
                    lineCap: spec.lineCap,
                    lineJoin: spec.lineJoin
                )
            }
        }
    }
}

// MARK: - 2. Motion Choreography & Springs Panel (#7, embedded inside Motion section)

struct MotionChoreographyPanel: View {
    @Bindable var store: StudioStore
    let ds: DesignSystemModel
    let tokens: ResolvedDesignTokens
    let palette: ThemePalette

    @State private var playToken: Int = 0

    var body: some View {
        let p = palette
        let spec = ds.motionStudio

        VStack(alignment: .leading, spacing: 20) {
            // Spring Recipes
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    craftCardHeader(
                        title: "Spring Recipes",
                        subtitle: "Physics-based spring curves sampled analytically and editable in place.",
                        palette: p
                    )
                    Spacer()
                    FerroSecondaryButton(title: "Play Springs", palette: p) {
                        playToken += 1
                    }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12)], spacing: 12) {
                    ForEach(Array(spec.springs.enumerated()), id: \.element.id) { idx, recipe in
                        SpringRecipeCard(
                            recipe: recipe,
                            tokens: tokens,
                            palette: p,
                            playToken: playToken,
                            onChange: { updated in
                                var next = spec
                                next.springs[idx] = updated
                                store.updateMotionSpec(next)
                            }
                        )
                    }
                }
            }

            // Choreography Recipes
            VStack(alignment: .leading, spacing: 10) {
                craftCardHeader(
                    title: "Choreography Recipes",
                    subtitle: "Coordinated stagger, enter, and exit durations across composite transitions.",
                    palette: p
                )
                VStack(spacing: 0) {
                    HStack {
                        Text("RECIPE").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted)).frame(maxWidth: .infinity, alignment: .leading)
                        Text("STAGGER").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted)).frame(width: 80, alignment: .trailing)
                        Text("ENTER").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted)).frame(width: 80, alignment: .trailing)
                        Text("EXIT").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted)).frame(width: 80, alignment: .trailing)
                        Text("EASING").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted)).frame(width: 120, alignment: .trailing)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(rgb: p.bgElevated))
                    ForEach(spec.choreographies) { choreo in
                        HStack {
                            Text(choreo.name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(choreo.staggerMs)ms").font(.system(size: 11.5, design: .monospaced)).monospacedDigit().foregroundStyle(Color(rgb: p.textSecondary)).frame(width: 80, alignment: .trailing)
                            Text("\(choreo.enterDurationMs)ms").font(.system(size: 11.5, design: .monospaced)).monospacedDigit().foregroundStyle(Color(rgb: p.textSecondary)).frame(width: 80, alignment: .trailing)
                            Text("\(choreo.exitDurationMs)ms").font(.system(size: 11.5, design: .monospaced)).monospacedDigit().foregroundStyle(Color(rgb: p.textSecondary)).frame(width: 80, alignment: .trailing)
                            Text(choreo.easingToken).font(.system(size: 11, design: .monospaced)).foregroundStyle(tokens.accentText).frame(width: 120, alignment: .trailing)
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

            // Reduced Motion Policy
            VStack(alignment: .leading, spacing: 10) {
                craftCardHeader(
                    title: "Reduced Motion Policy",
                    subtitle: "Fallback contract applied when prefers-reduced-motion is active.",
                    palette: p
                )
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Fallback strategy")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Picker("Strategy", selection: Binding(
                            get: { spec.reducedMotion.strategy },
                            set: { var next = spec; next.reducedMotion.strategy = $0; store.updateMotionSpec(next) }
                        )) {
                            Text("Opacity fade").tag("opacity-fade")
                            Text("Instant").tag("instant")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 220)
                    }
                    StudioNumericFieldRow(
                        label: "Max duration",
                        detail: "Reduced cap",
                        value: Binding(
                            get: { spec.reducedMotion.maxDurationMs },
                            set: { var next = spec; next.reducedMotion.maxDurationMs = $0; store.updateMotionSpec(next) }
                        ),
                        range: 0...250,
                        unit: "ms",
                        palette: p
                    )
                }
                HStack(spacing: 24) {
                    StudioSwitchRow(
                        label: "Disable parallax",
                        detail: "Freeze scroll-linked depth shifts.",
                        isOn: Binding(
                            get: { spec.reducedMotion.disableParallax },
                            set: { var next = spec; next.reducedMotion.disableParallax = $0; store.updateMotionSpec(next) }
                        ),
                        palette: p
                    )
                    StudioSwitchRow(
                        label: "Disable scale transforms",
                        detail: "Replace zoom transitions with opacity.",
                        isOn: Binding(
                            get: { spec.reducedMotion.disableScale },
                            set: { var next = spec; next.reducedMotion.disableScale = $0; store.updateMotionSpec(next) }
                        ),
                        palette: p
                    )
                }
            }
            .padding(16)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
        }
    }
}

private struct SpringRecipeCard: View {
    let recipe: SpringRecipe
    let tokens: ResolvedDesignTokens
    let palette: ThemePalette
    let playToken: Int
    let onChange: (SpringRecipe) -> Void
    @State private var travel = false

    var body: some View {
        let p = palette
        let samples = MotionStudioService.sampleSpring(stiffness: recipe.stiffness, damping: recipe.damping, mass: recipe.mass, steps: 40)

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(recipe.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                Spacer()
                Text("k\(Int(recipe.stiffness)) · c\(Int(recipe.damping))")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textSecondary))
            }

            // Analytical curve canvas
            Canvas { ctx, size in
                let pad: CGFloat = 10
                let w = max(1, size.width - pad * 2)
                let h = max(1, size.height - pad * 2)
                let targetY = pad + h * 0.25
                var baseline = Path()
                baseline.move(to: CGPoint(x: pad, y: targetY))
                baseline.addLine(to: CGPoint(x: pad + w, y: targetY))
                ctx.stroke(baseline, with: .color(Color(rgb: p.borderSubtle)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                var curve = Path()
                for (i, pt) in samples.enumerated() {
                    let x = pad + CGFloat(i) / CGFloat(max(1, samples.count - 1)) * w
                    let clamped = min(1.35, max(-0.15, pt.value))
                    let y = pad + h - CGFloat(clamped / 1.35) * h
                    if i == 0 { curve.move(to: CGPoint(x: x, y: y)) }
                    else { curve.addLine(to: CGPoint(x: x, y: y)) }
                }
                ctx.stroke(curve, with: .color(tokens.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .frame(height: 80)
            .background(tokens.canvas)
            .clipShape(RoundedRectangle(cornerRadius: max(2, p.radiusSm)))

            // Animated spring ball track
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color(rgb: p.bgElevated)).frame(height: 4)
                    Circle()
                        .fill(tokens.accent)
                        .frame(width: 10, height: 10)
                        .offset(x: travel ? max(0, geo.size.width - 10) : 0)
                        .animation(.interpolatingSpring(mass: recipe.mass, stiffness: recipe.stiffness, damping: recipe.damping), value: travel)
                }
            }
            .frame(height: 12)

            craftSliderRow(
                label: "Stiffness",
                valueText: "\(Int(recipe.stiffness))",
                value: Binding(
                    get: { recipe.stiffness },
                    set: { var r = recipe; r.stiffness = $0; onChange(r) }
                ),
                range: 120...600,
                step: 10,
                palette: p
            )
            craftSliderRow(
                label: "Damping",
                valueText: "\(Int(recipe.damping))",
                value: Binding(
                    get: { recipe.damping },
                    set: { var r = recipe; r.damping = $0; onChange(r) }
                ),
                range: 10...50,
                step: 1,
                palette: p
            )
        }
        .padding(12)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .onChange(of: playToken) { _, _ in
            travel = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { travel = true }
        }
    }
}

// MARK: - 3. DataViz & Colorblindness Studio (#8)

struct DataVizStudioView: View {
    @Bindable var store: StudioStore
    let ds: DesignSystemModel
    let tokens: ResolvedDesignTokens
    let palette: ThemePalette

    @State private var cvdMode: ColorblindnessMode = .normal

    var body: some View {
        let p = palette
        let spec = ds.dataViz
        let simCat = spec.categoricalHexes.map { ColorScience.simulateColorblindness($0, mode: cvdMode) }
        let simSeq = spec.sequentialHexes.map { ColorScience.simulateColorblindness($0, mode: cvdMode) }
        let simDiv = spec.divergingHexes.map { ColorScience.simulateColorblindness($0, mode: cvdMode) }
        let minDelta = DataVizService.minPairwiseDeltaE(hexes: spec.categoricalHexes, mode: cvdMode)

        VStack(alignment: .leading, spacing: 20) {
            // Colorblindness simulator bar
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    craftCardHeader(
                        title: "Colorblindness Simulation",
                        subtitle: "Live Brettel/Viénot sRGB simulation across every chart series and swatch.",
                        palette: p
                    )
                    Spacer()
                    StatusTag(
                        String(format: "Min ΔE %.2f", minDelta),
                        tone: minDelta >= 0.08 ? Color(rgb: p.success) : Color(rgb: p.warning),
                        cornerRadius: p.radiusSm
                    )
                }

                HStack(spacing: 12) {
                    Picker("Simulation", selection: $cvdMode) {
                        ForEach(ColorblindnessMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 440)
                    Spacer()
                    FerroSecondaryButton(title: "Regenerate Palettes", palette: p) {
                        store.regenerateDataVizPalettes()
                    }
                }
            }
            .padding(16)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))

            // Simulated chart specimen
            VStack(alignment: .leading, spacing: 10) {
                craftCardHeader(
                    title: "Live Series Preview (\(cvdMode.label))",
                    subtitle: "Axis opacity \(String(format: "%.2f", spec.axisOpacity)) · Gridline opacity \(String(format: "%.2f", spec.gridlineOpacity)) · \(spec.useTabularNums ? "tabular-nums" : "proportional").",
                    palette: p
                )
                HStack(alignment: .bottom, spacing: 10) {
                    let heights: [CGFloat] = [44, 78, 62, 96, 54, 84, 70, 88]
                    ForEach(Array(simCat.prefix(8).enumerated()), id: \.offset) { idx, hex in
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: max(2, tokens.radiusControl / 2))
                                .fill(Color(rgb: PaletteRGB(hex: hex)))
                                .frame(height: heights[idx % heights.count])
                            Text("S\(idx + 1)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(14)
                .background(
                    ZStack {
                        tokens.canvas
                        VStack(spacing: 22) {
                            ForEach(0..<4, id: \.self) { _ in
                                Rectangle().fill(Color(rgb: p.textPrimary).opacity(spec.gridlineOpacity)).frame(height: 1)
                            }
                        }
                        .padding(.bottom, 24)
                    }
                )
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color(rgb: p.textPrimary).opacity(spec.axisOpacity)).frame(height: 1).padding(.bottom, 28)
                }
                .clipShape(RoundedRectangle(cornerRadius: max(2, p.radiusSm + 2)))
                .overlay(RoundedRectangle(cornerRadius: max(2, p.radiusSm + 2)).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))

                HStack(spacing: 20) {
                    craftSliderRow(
                        label: "Axis opacity",
                        valueText: String(format: "%.2f", spec.axisOpacity),
                        value: Binding(
                            get: { spec.axisOpacity },
                            set: { val in store.updateActiveDesignSystem { $0.dataViz.axisOpacity = val } }
                        ),
                        range: 0.1...0.8,
                        step: 0.05,
                        palette: p
                    )
                    craftSliderRow(
                        label: "Gridline opacity",
                        valueText: String(format: "%.2f", spec.gridlineOpacity),
                        value: Binding(
                            get: { spec.gridlineOpacity },
                            set: { val in store.updateActiveDesignSystem { $0.dataViz.gridlineOpacity = val } }
                        ),
                        range: 0.04...0.4,
                        step: 0.02,
                        palette: p
                    )
                    StudioSwitchRow(
                        label: "Tabular numerals",
                        detail: "Aligned chart ticks",
                        isOn: Binding(
                            get: { spec.useTabularNums },
                            set: { val in store.updateActiveDesignSystem { $0.dataViz.useTabularNums = val } }
                        ),
                        palette: p
                    )
                }
            }
            .padding(16)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))

            // Palette strips
            paletteStripCard(title: "Categorical (8 OKLCH hues)", hexes: simCat, palette: p)
            paletteStripCard(title: "Sequential", hexes: simSeq, palette: p)
            paletteStripCard(title: "Diverging", hexes: simDiv, palette: p)
        }
    }

    private func paletteStripCard(title: String, hexes: [String], palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color(rgb: p.textPrimary))
            HStack(spacing: 3) {
                ForEach(Array(hexes.enumerated()), id: \.offset) { _, hex in
                    VStack(spacing: 2) {
                        Text(hex)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(craftReadableOnHex(hex))
                            .lineLimit(1)
                    }
                    .padding(.vertical, 14)
                    .padding(.horizontal, 2)
                    .frame(maxWidth: .infinity)
                    .background(Color(rgb: PaletteRGB(hex: hex)))
                    .clipShape(RoundedRectangle(cornerRadius: max(2, p.radiusSm)))
                }
            }
        }
        .padding(14)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
    }
}

// MARK: - 4. Microcopy & Voice Studio (#9)

struct MicrocopyStudioView: View {
    @Bindable var store: StudioStore
    let ds: DesignSystemModel
    let palette: ThemePalette

    @State private var lintDraft: String = "Click here to save changes! Error for user__workspace_98a."

    var body: some View {
        let p = palette
        let rules = ds.microcopyRules
        let findings = store.lintMicrocopy(lintDraft)

        VStack(alignment: .leading, spacing: 20) {
            // Live Microcopy Linter
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    craftCardHeader(
                        title: "Live Microcopy Linter",
                        subtitle: "Tests UI strings against active voice rules enforced by DesignAdherenceScanner.",
                        palette: p
                    )
                    Spacer()
                    StatusTag(
                        findings.isEmpty ? "Clean" : "\(findings.count) finding\(findings.count == 1 ? "" : "s")",
                        tone: findings.isEmpty ? Color(rgb: p.success) : Color(rgb: p.warning),
                        cornerRadius: p.radiusSm
                    )
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Sample UI copy")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    TextEditor(text: $lintDraft)
                        .font(.system(size: 12.5))
                        .scrollContentBackground(.hidden)
                        .foregroundStyle(Color(rgb: p.textPrimary))
                        .padding(8)
                        .frame(height: 68)
                        .background(Color(rgb: p.bgCanvas))
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                }

                if !findings.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(findings) { finding in
                            HStack(spacing: 10) {
                                StatusTag(finding.rule.replacingOccurrences(of: "_", with: " "), tone: Color(rgb: p.warning), cornerRadius: p.radiusSm)
                                Text(finding.message)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                Spacer()
                            }
                            .padding(8)
                            .background(Color(rgb: p.bgCanvas))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        }
                    }
                }
            }
            .padding(16)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))

            // Policy switches + Error Formula
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    craftCardHeader(title: "Voice Rules", subtitle: "Editable guardrails for buttons and alerts.", palette: p)
                    StudioSwitchRow(
                        label: "Forbid exclamation marks",
                        detail: "Keep labels calm and matter-of-fact.",
                        isOn: Binding(
                            get: { rules.forbidExclamationMarks },
                            set: { var r = rules; r.forbidExclamationMarks = $0; store.updateMicrocopyRules(r) }
                        ),
                        palette: p
                    )
                    Divider().overlay(Color(rgb: p.borderSubtle))
                    StudioSwitchRow(
                        label: "Forbid machine IDs in UI",
                        detail: "Block raw hashes and transport slugs.",
                        isOn: Binding(
                            get: { rules.forbidMachineIdsInUI },
                            set: { var r = rules; r.forbidMachineIdsInUI = $0; store.updateMicrocopyRules(r) }
                        ),
                        palette: p
                    )
                    if !rules.forbidVagueCtas.isEmpty {
                        Text("Forbidden vague CTAs: \(rules.forbidVagueCtas.joined(separator: ", "))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .padding(.top, 4)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))

                VStack(alignment: .leading, spacing: 8) {
                    craftCardHeader(title: "Error Message Formula", subtitle: "Three-part template for actionable errors.", palette: p)
                    formulaField("What happened", text: Binding(
                        get: { rules.errorFormula.whatHappened },
                        set: { var r = rules; r.errorFormula.whatHappened = $0; store.updateMicrocopyRules(r) }
                    ), palette: p)
                    formulaField("Why", text: Binding(
                        get: { rules.errorFormula.why },
                        set: { var r = rules; r.errorFormula.why = $0; store.updateMicrocopyRules(r) }
                    ), palette: p)
                    formulaField("Next step", text: Binding(
                        get: { rules.errorFormula.nextStep },
                        set: { var r = rules; r.errorFormula.nextStep = $0; store.updateMicrocopyRules(r) }
                    ), palette: p)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            }

            // Do / Don't Examples (clean, zero strikethrough)
            if !rules.examples.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    craftCardHeader(title: "Do & Don't Examples", subtitle: "Preferred human-first wording across common product states.", palette: p)
                    ForEach(rules.examples) { ex in
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("DO")
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.success))
                                Text(ex.doText)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("DON'T")
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.danger))
                                Text(ex.dontText)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(12)
                        .background(Color(rgb: p.bgCanvas))
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    }
                }
                .padding(16)
                .background(Color(rgb: p.bgSurface))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            }
        }
    }

    private func formulaField(_ label: String, text: Binding<String>, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color(rgb: p.textSecondary))
            TextField(label, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
        }
    }
}

// MARK: - 5. Page Patterns Gallery & Scaffold Sheet (#10)

struct PagePatternsStudioView: View {
    @Bindable var store: StudioStore
    let ds: DesignSystemModel
    let palette: ThemePalette

    @State private var scaffoldPattern: PagePatternSpec? = nil

    var body: some View {
        let p = palette
        let patterns = PagePatternSpec.builtIns

        VStack(alignment: .leading, spacing: 16) {
            craftCardHeader(
                title: "Page Pattern Archetypes",
                subtitle: "Six token-bound compositions scaffolded cleanly into linked repositories.",
                palette: p
            )

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                ForEach(patterns) { pattern in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pattern.name)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                Text(pattern.summary)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 6)
                            StatusTag(pattern.recommendedDensity.label, tone: Color(rgb: p.textSecondary), isStatus: false, cornerRadius: p.radiusSm)
                        }

                        Text("Layout: \(pattern.layoutHint)")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .fixedSize(horizontal: false, vertical: true)

                        Text("Components: \(pattern.requiredComponents.joined(separator: " · "))")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .lineLimit(2)

                        Spacer(minLength: 0)

                        HStack {
                            Spacer()
                            FerroSecondaryButton(title: "Scaffold to Repo…", palette: p) {
                                scaffoldPattern = pattern
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
                }
            }
        }
        .sheet(item: $scaffoldPattern) { pattern in
            PagePatternScaffoldSheet(store: store, pattern: pattern)
        }
    }
}

private struct PagePatternScaffoldSheet: View {
    @Bindable var store: StudioStore
    let pattern: PagePatternSpec
    @Environment(\.dismiss) private var dismiss
    @State private var selectedRepoFullName: String = ""
    @State private var preview: ScaffoldPreview? = nil
    @State private var errorMessage: String? = nil
    @State private var writtenURL: URL? = nil

    private var clonedRepos: [LinkedRepo] {
        (store.activeProject?.repos ?? []).filter { !($0.localPath ?? "").isEmpty }
    }

    var body: some View {
        let p = store.activePalette

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Scaffold \(pattern.name)")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("Preview stack-aware token-bound code before writing into the repository.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                Spacer()
                FerroSecondaryButton(title: "Close", palette: p) { dismiss() }
            }

            if clonedRepos.isEmpty {
                Text("Link and clone a repository in Projects first to scaffold this pattern.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color(rgb: p.textMuted))
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(rgb: p.bgCanvas))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            } else {
                HStack(spacing: 10) {
                    Text("Target repository")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    StudioMenuPicker(
                        selection: $selectedRepoFullName,
                        options: clonedRepos.map(\.fullName),
                        label: { $0 },
                        palette: p
                    )
                    .frame(width: 280)
                    .onChange(of: selectedRepoFullName) { _, newVal in
                        refreshPreview(fullName: newVal)
                    }
                    Spacer()
                    if let preview {
                        StatusTag(preview.stackLabel, tone: Color(rgb: p.textSecondary), isStatus: false, cornerRadius: p.radiusSm)
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(rgb: p.danger))
                } else if let preview {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(preview.relativePath)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        ScrollView([.vertical, .horizontal]) {
                            Text(preview.content)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                                .textSelection(.enabled)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                        .frame(minHeight: 300, maxHeight: 400)
                        .background(Color(rgb: p.bgCanvas))
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                    }
                }

                HStack {
                    if let writtenURL {
                        Text("Wrote \(writtenURL.lastPathComponent)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.success))
                    }
                    Spacer()
                    FerroPrimaryButton(
                        title: "Write File",
                        palette: p,
                        isDisabled: preview == nil
                    ) {
                        guard let preview else { return }
                        switch store.writePagePatternScaffold(preview, overwrite: false) {
                        case .success(let url):
                            writtenURL = url
                            errorMessage = nil
                        case .failure(let err):
                            errorMessage = err.localizedDescription
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 680)
        .background(Color(rgb: p.bgSurface))
        .onAppear {
            if let first = clonedRepos.first {
                selectedRepoFullName = first.fullName
                refreshPreview(fullName: first.fullName)
            }
        }
    }

    private func refreshPreview(fullName: String) {
        writtenURL = nil
        errorMessage = nil
        switch store.previewPagePatternScaffold(patternId: pattern.id, repoFullName: fullName) {
        case .success(let p):
            preview = p
        case .failure(let err):
            preview = nil
            errorMessage = err.localizedDescription
        }
    }
}

// MARK: - 6. Agent Contracts & DTCG 2025.10 Panel (#18)

struct AgentContractsExportPanel: View {
    @Bindable var store: StudioStore
    let ds: DesignSystemModel
    let palette: ThemePalette

    @State private var selectedContract: String = "llms-txt"
    @State private var copied: Bool = false

    private var generatedContent: String {
        let lockHash = store.previewRelease(bump: .patch)?.lockSha256 ?? "unreleased"
        switch selectedContract {
        case "dtcg-2025":
            return ds.exportDTCG2025JSON()
        case "design-agent-md":
            return DesignAgentContractGenerator.generateDesignAgentMarkdown(
                designSystem: ds,
                releaseVersion: ds.version,
                lockSha256: lockHash
            )
        default:
            return DesignAgentContractGenerator.generateLLMsTxt(
                designSystem: ds,
                releaseVersion: ds.version,
                lockSha256: lockHash
            )
        }
    }

    private var filename: String {
        switch selectedContract {
        case "dtcg-2025": return "tokens.dtcg-2025.json"
        case "design-agent-md": return "DESIGN_AGENT.md"
        default: return "llms.txt"
        }
    }

    var body: some View {
        let p = palette
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                craftCardHeader(
                    title: "AI Agent Contracts & DTCG 2025.10",
                    subtitle: "Machine-readable specs bundled automatically on releases and Sync PRs.",
                    palette: p
                )
                Spacer()
                FerroSecondaryButton(title: copied ? "Copied" : "Copy", palette: p) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(generatedContent, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
                }
                FerroSecondaryButton(title: "Export", palette: p) {
                    let panel = NSSavePanel()
                    panel.nameFieldStringValue = filename
                    if panel.runModal() == .OK, let url = panel.url {
                        try? generatedContent.write(to: url, atomically: true, encoding: .utf8)
                    }
                }
            }

            Picker("Contract", selection: $selectedContract) {
                Text("llms.txt").tag("llms-txt")
                Text("DESIGN_AGENT.md").tag("design-agent-md")
                Text("DTCG 2025.10").tag("dtcg-2025")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 360)

            ScrollView([.vertical, .horizontal]) {
                Text(generatedContent.prefix(12000))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(minHeight: 160, maxHeight: 260)
            .background(Color(rgb: p.bgCanvas))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
        }
        .padding(16)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
    }
}

@MainActor
private func craftSliderRow(
    label: String,
    valueText: String,
    value: Binding<Double>,
    range: ClosedRange<Double>,
    step: Double,
    palette p: ThemePalette
) -> some View {
    VStack(alignment: .leading, spacing: 3) {
        HStack {
            Text(label)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color(rgb: p.textPrimary))
            Spacer()
            Text(valueText)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Color(rgb: p.textSecondary))
        }
        Slider(value: value, in: range, step: step)
    }
}
