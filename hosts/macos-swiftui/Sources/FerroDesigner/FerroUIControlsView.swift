import SwiftUI
import AppKit
import FerroDesignerKit

// MARK: - Dynamic Resolved Design Tokens (100% Generic, Zero Brand Hardcoding)

public struct ResolvedDesignTokens: Sendable {
    public let systemId: String
    public let systemName: String
    public let tagline: String
    public let lightMode: Bool
    public let prefersSquareGeometry: Bool

    // Surfaces & Lines
    public let canvas: Color
    public let canvasRGB: PaletteRGB
    public let canvasDeep: Color
    public let surface: Color
    public let surfaceRGB: PaletteRGB
    public let elevated: Color
    public let elevatedRGB: PaletteRGB
    public let overlay: Color
    public let border: Color
    public let borderRGB: PaletteRGB
    public let borderSubtle: Color
    public let borderSubtleRGB: PaletteRGB
    public let borderStrong: Color
    public let borderStrongRGB: PaletteRGB

    // Text
    public let textPrimary: Color
    public let textPrimaryRGB: PaletteRGB
    public let textSecondary: Color
    public let textSecondaryRGB: PaletteRGB
    public let textMuted: Color
    public let textMutedRGB: PaletteRGB

    // Accent & Signal
    public let accent: Color
    public let accentRGB: PaletteRGB
    public let onAccent: Color
    public let accentText: Color
    public let accentTextRGB: PaletteRGB
    public let signal: Color
    public let signalNode: Color
    public let nodeRing: Color

    // Semantic Status
    public let success: Color
    public let successSoft: Color
    public let warning: Color
    public let warningSoft: Color
    public let danger: Color
    public let dangerSoft: Color
    public let info: Color
    public let infoSoft: Color

    // Agent palette (derived from imported tokens or balanced fallbacks)
    public let agentColors: [Color]

    // Geometry
    public let radiusControl: CGFloat
    public let radiusPanel: CGFloat
    public let radiusCard: CGFloat
    public let radiusRound: CGFloat
    public let railWidth: CGFloat

    // Elevation
    public let hasPopShadow: Bool
    public let popShadowColor: Color
    public let popShadowRadius: CGFloat
    public let popShadowY: CGFloat
    public let panelGlowColor: Color

    // Motion
    public let durationMicro: Double
    public let durationFast: Double
    public let durationBase: Double
    public let durationSlow: Double
    public let durationSignal: Double
    public let durationPulse: Double

    // Typography
    public let displayFontName: String?
    public let bodyFontName: String?
    public let monoFontName: String?

    /// The WCAG ratio of the main text on the canvas. It is one pair: `ContrastStanding` grades the whole system.
    public let textContrastRatio: Double

    // Bundled logo URL (if discovered in assets/)
    public let logoURL: URL?

    // Wave 1 Craft Foundations
    public let density: DensityProfile
    public let interactionStates: InteractionStateSpec
    public let layoutGrid: LayoutGridSpec
    public let guardrails: DesignGuardrailsPolicy

    /// The tokens of a system in one variant. High contrast sits on a dark canvas, so `lightMode` is false for it.
    /// This is the only place the app reads a copy shown in a variant. The copy is read here and dropped.
    public init(system: DesignSystemModel, fallback p: ThemePalette, variant: ThemeVariant, bundleURL: URL? = nil) {
        self.init(system: system.viewed(as: variant), fallback: p, lightMode: variant == .light, bundleURL: bundleURL)
    }

    public init(system: DesignSystemModel, fallback p: ThemePalette, lightMode: Bool, bundleURL: URL? = nil) {
        self.systemId = system.id
        self.systemName = system.name
        self.tagline = system.tagline
        self.lightMode = lightMode
        self.prefersSquareGeometry = system.prefersSquareGeometry

        func resolveHex(_ candidates: [String], defaultHex: String) -> String {
            for name in candidates {
                let raw = system.resolvedColorHex(named: name, lightMode: lightMode, fallback: "")
                if raw.hasPrefix("#"), raw.count >= 4 {
                    return raw
                }
            }
            return defaultHex
        }

        func resolveStr(_ candidates: [String], defaultVal: String) -> String {
            for name in candidates {
                let raw = system.resolvedTokenValue(named: name, lightMode: lightMode, fallback: "")
                if !raw.isEmpty {
                    return raw
                }
            }
            return defaultVal
        }

        func parsePx(_ raw: String, fallback: CGFloat) -> CGFloat {
            let pattern = #"(\d+(?:\.\d+)?)"#
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..<raw.endIndex, in: raw)),
                  let r = Range(match.range(at: 1), in: raw),
                  let val = Double(raw[r]) else { return fallback }
            return CGFloat(val)
        }

        func parseMs(_ raw: String, fallback: Double) -> Double {
            let lower = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            let pattern = #"(\d+(?:\.\d+)?)"#
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: lower, range: NSRange(lower.startIndex..<lower.endIndex, in: lower)),
                  let r = Range(match.range(at: 1), in: lower),
                  let val = Double(lower[r]) else { return fallback }
            if lower.contains("ms") { return max(0.04, val / 1000.0) }
            if lower.hasSuffix("s") { return max(0.04, val) }
            return max(0.04, val / 1000.0)
        }

        let defCanvas = lightMode ? "#f8fafc" : (p.isDark ? p.bgCanvas.hexString : "#0b0d12")
        let defDeep = lightMode ? "#eef2f6" : "#060911"
        let defSurface = lightMode ? "#ffffff" : (p.isDark ? p.bgSurface.hexString : "#131720")
        let defElevated = lightMode ? "#f1f5f9" : (p.isDark ? p.bgElevated.hexString : "#1b2130")
        let defBorder = lightMode ? "#cbd5e1" : (p.isDark ? p.borderSubtle.hexString : "#262f40")
        let defBorderSubtle = lightMode ? "#e2e8f0" : defBorder
        let defBorderStrong = lightMode ? "#94a3b8" : (p.isDark ? p.borderStrong.hexString : "#364156")
        let defText = lightMode ? "#0f172a" : (p.isDark ? p.textPrimary.hexString : "#f8fafc")
        let defText2 = lightMode ? "#334155" : (p.isDark ? p.textSecondary.hexString : "#cbd5e1")
        let defMuted = lightMode ? "#526074" : (p.isDark ? p.textMuted.hexString : "#94a3b8")

        // Detect polarity mismatch when a single-theme Design System has no light/dark overrides.
        let probedCanvas = resolveHex(["color.canvas", "bg-100", "bg-canvas", "surface.canvas"], defaultHex: defCanvas)
        let canvasLuminance = OklchColor(hex: probedCanvas).l
        let polarityMismatch = lightMode ? (canvasLuminance < 0.55) : (canvasLuminance >= 0.55)

        func resolveSurfaceHex(_ candidates: [String], defaultHex: String) -> String {
            if polarityMismatch {
                for name in candidates {
                    if let override = system.lightTokenOverrides[name], lightMode, override.hasPrefix("#") {
                        return override
                    }
                }
                return defaultHex
            }
            return resolveHex(candidates, defaultHex: defaultHex)
        }

        let canvasHex = resolveSurfaceHex(["color.canvas", "bg-100", "bg-canvas", "surface.canvas"], defaultHex: defCanvas)
        let deepHex = resolveSurfaceHex(["color.canvas.deep", "bg-0", "bg-000", "color.bg.0"], defaultHex: defDeep)
        let surfaceHex = resolveSurfaceHex(["color.surface", "bg-200", "bg-surface", "surface.default"], defaultHex: defSurface)
        let elevatedHex = resolveSurfaceHex(["color.elevated", "bg-300", "bg-elevated", "surface.elevated"], defaultHex: defElevated)
        let overlayHex = resolveSurfaceHex(["color.overlay", "bg-400", "surface.overlay"], defaultHex: elevatedHex)
        let borderHex = resolveSurfaceHex(["color.border", "line-200", "line-default", "border.default"], defaultHex: defBorder)
        let borderSubtleHex = resolveSurfaceHex(["color.border.subtle", "line-100", "line-subtle", "border.subtle"], defaultHex: polarityMismatch ? defBorderSubtle : borderHex)
        let borderStrongHex = resolveSurfaceHex(["color.border.strong", "line-300", "line-strong", "border.strong"], defaultHex: defBorderStrong)

        let textHex = resolveSurfaceHex(["color.text.primary", "text-100", "text-primary"], defaultHex: defText)
        let text2Hex = resolveSurfaceHex(["color.text.secondary", "text-200", "text-secondary"], defaultHex: defText2)
        let mutedHex = resolveSurfaceHex(["color.text.muted", "text-300", "text-muted"], defaultHex: defMuted)

        let accentHex = resolveHex(["color.accent", "accent", "color.primary", "brand.primary"], defaultHex: p.accent.hexString)
        let accentRGB = PaletteRGB(hex: accentHex)
        let onAccentDefault = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#ffffff"), accentRGB) >= 4.5 ? "#ffffff" : "#0b0d12"
        let onAccentHex = resolveHex(["color.on.accent", "on-accent", "accent-fg"], defaultHex: onAccentDefault)
        let accentTextRawHex = resolveHex(["color.accent.text", "accent-text"], defaultHex: accentHex)
        let signalHex = resolveHex(["color.signal", "signal", "color.accent.signal"], defaultHex: lightMode ? "#b45309" : "#ff6b16")
        let signalNodeHex = resolveHex(["color.signal.node", "signal-node"], defaultHex: signalHex)
        let nodeRingHex = resolveHex(["color.node.ring", "node-ring"], defaultHex: signalHex)

        let okHex = resolveHex(["color.success", "success", "color.status.success"], defaultHex: lightMode ? "#15803d" : "#34d399")
        let warnHex = resolveHex(["color.warning", "warning", "color.status.warning"], defaultHex: lightMode ? "#b45309" : "#fbbf24")
        let errHex = resolveHex(["color.danger", "rose", "danger", "color.error", "color.status.error"], defaultHex: lightMode ? "#be123c" : "#fb7185")
        let infoHex = resolveHex(["color.info", "info", "color.status.info"], defaultHex: accentTextRawHex)

        self.canvasRGB = PaletteRGB(hex: canvasHex)
        self.surfaceRGB = PaletteRGB(hex: surfaceHex)
        self.elevatedRGB = PaletteRGB(hex: elevatedHex)
        self.borderRGB = PaletteRGB(hex: borderHex)
        self.borderSubtleRGB = PaletteRGB(hex: borderSubtleHex)
        self.borderStrongRGB = PaletteRGB(hex: borderStrongHex)
        self.textPrimaryRGB = PaletteRGB(hex: textHex)
        self.textSecondaryRGB = PaletteRGB(hex: text2Hex)
        self.textMutedRGB = PaletteRGB(hex: mutedHex)
        self.accentRGB = accentRGB

        self.canvas = Color(rgb: self.canvasRGB)
        self.canvasDeep = Color(rgb: PaletteRGB(hex: deepHex))
        self.surface = Color(rgb: self.surfaceRGB)
        self.elevated = Color(rgb: self.elevatedRGB)
        self.overlay = Color(rgb: PaletteRGB(hex: overlayHex))
        self.border = Color(rgb: self.borderRGB)
        self.borderSubtle = Color(rgb: self.borderSubtleRGB)
        self.borderStrong = Color(rgb: self.borderStrongRGB)

        self.textPrimary = Color(rgb: self.textPrimaryRGB)
        self.textSecondary = Color(rgb: self.textSecondaryRGB)
        self.textMuted = Color(rgb: self.textMutedRGB)

        self.accent = Color(rgb: accentRGB)
        self.onAccent = Color(rgb: PaletteRGB(hex: onAccentHex))
        // Ensure foreground accent text always clears WCAG AA (4.5:1) against both canvas and surface.
        let rawAccentTextRGB = PaletteRGB(hex: accentTextRawHex)
        let canvasRatio = PaletteRGB.wcagContrastRatio(rawAccentTextRGB, self.canvasRGB)
        let surfaceRatio = PaletteRGB.wcagContrastRatio(rawAccentTextRGB, self.surfaceRGB)
        if canvasRatio < 4.5 || surfaceRatio < 4.5 {
            let tighterBg = surfaceRatio <= canvasRatio ? self.surfaceRGB : self.canvasRGB
            let fixed = ColorScience.suggestFixedHex(
                foreground: rawAccentTextRGB,
                background: tighterBg,
                minWcag: 4.8,
                minApcaLc: 50
            )
            self.accentTextRGB = PaletteRGB(hex: fixed)
        } else {
            self.accentTextRGB = rawAccentTextRGB
        }
        self.accentText = Color(rgb: self.accentTextRGB)
        self.signal = Color(rgb: PaletteRGB(hex: signalHex))
        self.signalNode = Color(rgb: PaletteRGB(hex: signalNodeHex))
        self.nodeRing = Color(rgb: PaletteRGB(hex: nodeRingHex))

        self.success = Color(rgb: PaletteRGB(hex: okHex))
        self.successSoft = Color(rgb: PaletteRGB(hex: okHex)).opacity(lightMode ? 0.12 : 0.16)
        self.warning = Color(rgb: PaletteRGB(hex: warnHex))
        self.warningSoft = Color(rgb: PaletteRGB(hex: warnHex)).opacity(lightMode ? 0.14 : 0.16)
        self.danger = Color(rgb: PaletteRGB(hex: errHex))
        self.dangerSoft = Color(rgb: PaletteRGB(hex: errHex)).opacity(lightMode ? 0.12 : 0.16)
        self.info = Color(rgb: PaletteRGB(hex: infoHex))
        self.infoSoft = Color(rgb: PaletteRGB(hex: infoHex)).opacity(lightMode ? 0.12 : 0.16)

        let a1 = resolveHex(["agent-claude", "color.agent.1"], defaultHex: signalHex)
        let a2 = resolveHex(["agent-codex", "color.agent.2"], defaultHex: accentHex)
        let a3 = resolveHex(["agent-grok", "color.agent.3"], defaultHex: okHex)
        let a4 = resolveHex(["agent-gemini", "color.agent.4"], defaultHex: infoHex)
        let a5 = resolveHex(["agent-pi", "color.agent.5"], defaultHex: warnHex)
        self.agentColors = [a1, a2, a3, a4, a5].map { Color(rgb: PaletteRGB(hex: $0)) }

        if system.prefersSquareGeometry {
            self.radiusControl = 0
            self.radiusPanel = 0
            self.radiusCard = 0
        } else {
            let rcRaw = resolveStr(["radius.control", "radius-control", "radius.sm", "radius-sm"], defaultVal: "6px")
            let rpRaw = resolveStr(["radius.panel", "radius-panel", "radius.md", "radius-md"], defaultVal: "10px")
            let cardRaw = resolveStr(["card.radius", "radius.card", "radius.lg", "radius-lg"], defaultVal: rpRaw)
            self.radiusControl = min(20, max(0, parsePx(rcRaw, fallback: 6)))
            self.radiusPanel = min(24, max(0, parsePx(rpRaw, fallback: 10)))
            self.radiusCard = min(24, max(0, parsePx(cardRaw, fallback: self.radiusPanel)))
        }
        self.radiusRound = 999
        let railRaw = resolveStr(["rail-width", "border.rail"], defaultVal: "2px")
        self.railWidth = min(4, max(1, parsePx(railRaw, fallback: 2)))

        let popRaw = system.lightShadowOverrides["shadow-pop"] ?? system.lightShadowOverrides["shadow.pop"]
        let defaultPop = resolveStr(["shadow-pop", "shadow.pop", "shadow.overlay", "shadow.card"], defaultVal: "")
        let activeShadow = lightMode ? (popRaw ?? defaultPop) : defaultPop
        self.hasPopShadow = !activeShadow.isEmpty && activeShadow.lowercased() != "none"
        self.popShadowColor = Color.black.opacity(lightMode ? 0.16 : 0.45)
        self.popShadowRadius = lightMode ? 14 : 20
        self.popShadowY = lightMode ? 8 : 10
        self.panelGlowColor = Color(rgb: accentRGB).opacity(lightMode ? 0.08 : 0.16)

        self.durationMicro = parseMs(resolveStr(["dur-micro", "duration.micro"], defaultVal: "90ms"), fallback: 0.09)
        self.durationFast = parseMs(resolveStr(["dur-fast", "duration.fast"], defaultVal: "120ms"), fallback: 0.12)
        self.durationBase = parseMs(resolveStr(["dur-base", "duration.base"], defaultVal: "200ms"), fallback: 0.20)
        self.durationSlow = parseMs(resolveStr(["dur-slow", "duration.slow"], defaultVal: "400ms"), fallback: 0.40)
        self.durationSignal = parseMs(resolveStr(["dur-signal", "duration.signal"], defaultVal: "640ms"), fallback: 0.64)
        self.durationPulse = parseMs(resolveStr(["dur-pulse", "duration.pulse"], defaultVal: "1600ms"), fallback: 1.6)

        self.displayFontName = system.fontFamilies["display"] ?? system.fontFamilies["font-display"]
        self.bodyFontName = system.fontFamilies["sans"] ?? system.fontFamilies["body"] ?? system.fontFamilies["font-sans"]
        self.monoFontName = system.fontFamilies["mono"] ?? system.fontFamilies["font-mono"]

        self.textContrastRatio = PaletteRGB.wcagContrastRatio(self.textPrimaryRGB, self.canvasRGB)
        self.density = system.densityProfile
        self.interactionStates = system.interactionStates
        self.layoutGrid = system.layoutGrid
        self.guardrails = system.guardrails

        // Pick best logo asset from bundled assets if available.
        // Prefer compact square marks (symbol / favicon / icon) over wide horizontal lockups.
        if let bundleURL {
            let imageAssets = system.assets.filter { asset in
                let ext = (asset.relativePath as NSString).pathExtension.lowercased()
                return ["png", "svg", "jpg", "jpeg", "webp"].contains(ext)
            }
            func scoreAsset(_ asset: DesignAssetEntry) -> Int {
                let lower = (asset.name + " " + asset.relativePath).lowercased()
                let ext = (asset.relativePath as NSString).pathExtension.lowercased()
                let isRaster = (ext == "png" || ext == "webp" || ext == "jpg" || ext == "jpeg")
                var score = 0
                if lower.contains("symbol") { score += 100 }
                else if lower.contains("favicon") { score += 85 }
                else if lower.contains("mark") && !lower.contains("horizontal") { score += 75 }
                else if lower.contains("icon") { score += 65 }
                else if lower.contains("logo") || asset.category.lowercased().contains("logo") { score += 45 }
                if lower.contains("horizontal") || lower.contains("link-preview") || lower.contains("hero") { score -= 50 }
                if lightMode && (lower.contains("on-light") || lower.contains("light")) { score += 20 }
                if !lightMode && (lower.contains("on-dark") || lower.contains("dark")) { score += 20 }
                if isRaster { score += 8 }
                return score
            }
            let ranked = imageAssets
                .filter { scoreAsset($0) > 0 }
                .sorted { scoreAsset($0) > scoreAsset($1) }
            self.logoURL = ranked.first.map { bundleURL.appendingPathComponent($0.relativePath) }
        } else {
            self.logoURL = nil
        }
    }

    public func displayFont(size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        if let name = primaryFontFamily(from: displayFontName), NSFont(name: name, size: size) != nil {
            return .custom(name, size: size).weight(weight)
        }
        return .system(size: size, weight: weight)
    }

    public func bodyFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        if let name = primaryFontFamily(from: bodyFontName), NSFont(name: name, size: size) != nil {
            return .custom(name, size: size).weight(weight)
        }
        return .system(size: size, weight: weight)
    }

    public func monoFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        if let name = primaryFontFamily(from: monoFontName), NSFont(name: name, size: size) != nil {
            return .custom(name, size: size).weight(weight)
        }
        return .system(size: size, weight: weight, design: .monospaced)
    }

    private func primaryFontFamily(from stack: String?) -> String? {
        guard let stack, !stack.isEmpty else { return nil }
        let first = stack.split(separator: ",").first.map(String.init)?
            .trimmingCharacters(in: CharacterSet(charactersIn: " '\"")) ?? ""
        let lower = first.lowercased()
        if lower.isEmpty || lower.hasPrefix("var(") || lower.contains("system-ui") || lower.contains("-apple-system") || lower.contains("sans-serif") || lower.contains("monospace") {
            return nil
        }
        return first
    }

    /// Computes a readable foreground color against any arbitrary fill color.
    public static func readableForeground(on fill: PaletteRGB) -> Color {
        PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#ffffff"), fill) >= 4.5 ? .white : Color(rgb: PaletteRGB(hex: "#0b0d12"))
    }
}

// MARK: - Component Card Container (Anti-AI Slop: <=2 badges, single clear contract tag)

struct FerroUIControlCard: View {
    let spec: ComponentSpec
    let tokens: ResolvedDesignTokens
    let chrome: ThemePalette
    let onDispatch: (String) -> Void
    let onDelete: (() -> Void)?
    let parityText: String?
    let referenceCount: Int
    let onScaffold: (() -> Void)?
    let onManageReferences: (() -> Void)?

    init(
        spec: ComponentSpec,
        tokens: ResolvedDesignTokens,
        chrome: ThemePalette,
        onDispatch: @escaping (String) -> Void,
        onDelete: (() -> Void)? = nil,
        parityText: String? = nil,
        referenceCount: Int = 0,
        onScaffold: (() -> Void)? = nil,
        onManageReferences: (() -> Void)? = nil
    ) {
        self.spec = spec
        self.tokens = tokens
        self.chrome = chrome
        self.onDispatch = onDispatch
        self.onDelete = onDelete
        self.parityText = parityText
        self.referenceCount = referenceCount
        self.onScaffold = onScaffold
        self.onManageReferences = onManageReferences
    }

    var body: some View {
        let controlId = resolvedControlId(for: spec)
        let showFooter = parityText != nil || onScaffold != nil || onManageReferences != nil
        VStack(alignment: .leading, spacing: 0) {
            // Quiet metadata header (max 2 badges: tier + ferro-ui contract)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(spec.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color(rgb: chrome.textPrimary))
                    if !spec.summary.isEmpty {
                        Text(spec.summary)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(rgb: chrome.textSecondary))
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if !spec.states.isEmpty {
                        Text("States: \(spec.states.joined(separator: " · "))")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(rgb: chrome.textMuted))
                    }
                }
                Spacer(minLength: 8)
                Text(controlId)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(rgb: chrome.textSecondary))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(rgb: chrome.bgElevated))
                    .overlay(RoundedRectangle(cornerRadius: chrome.radiusSm).stroke(Color(rgb: chrome.borderSubtle), lineWidth: 1))
                if let onDelete {
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color(rgb: chrome.textMuted))
                    }
                    .buttonStyle(.plain)
                    .help("Remove component spec")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(rgb: chrome.bgSurface))
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(rgb: chrome.borderSubtle)).frame(height: 1)
            }

            // Live interactive control stage rendered in the IMPORTED design system's exact theme
            FerroUIDynamicControl(
                controlId: controlId,
                spec: spec,
                tokens: tokens,
                onDispatch: onDispatch
            )
            .padding(CGFloat(max(8, Int(round(16.0 * tokens.density.spacingMultiplier)))))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(tokens.canvas)

            if showFooter {
                HStack(spacing: 10) {
                    if let parityText, !parityText.isEmpty {
                        Text(parityText)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: chrome.textSecondary))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Spacer(minLength: 6)
                    if let onManageReferences {
                        Button(referenceCount > 0 ? "Refs (\(referenceCount))" : "Refs") {
                            onManageReferences()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(rgb: chrome.textSecondary))
                    }
                    if let onScaffold {
                        Button("Scaffold…") {
                            onScaffold()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(tokens.accentText)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Color(rgb: chrome.bgSurface))
                .overlay(alignment: .top) {
                    Rectangle().fill(Color(rgb: chrome.borderSubtle)).frame(height: 1)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .overlay(
            RoundedRectangle(cornerRadius: max(2, tokens.radiusPanel))
                .stroke(Color(rgb: chrome.borderSubtle), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: max(2, tokens.radiusPanel)))
    }

    private func resolvedControlId(for spec: ComponentSpec) -> String {
        if !spec.ferroUIControlId.isEmpty {
            return spec.ferroUIControlId
        }
        return FerroUIControlMapper.controlId(for: spec)
    }
}

// MARK: - 1:1 Control Dispatcher

struct FerroUIDynamicControl: View {
    let controlId: String
    let spec: ComponentSpec
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void

    var body: some View {
        switch controlId {
        case "UiButton":
            DSButtonSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "SegmentedControl":
            DSSegmentedControlSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "InstallCommand":
            DSInstallCommandSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "InlineConfirm":
            DSInlineConfirmSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "UiToggle":
            DSToggleSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "UiPicker":
            DSPickerSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "StatusLight":
            DSStatusLightSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "StatusBanner":
            DSStatusBannerSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "UiBadge":
            DSBadgeSpecimen(tokens: tokens)
        case "KindChip":
            DSKindChipSpecimen(tokens: tokens)
        case "Skeleton":
            DSSkeletonSpecimen(tokens: tokens)
        case "SignalNode":
            DSSignalNodeSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "RouteMarker":
            DSRouteMarkerSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "SiteHeader":
            DSSiteHeaderSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "SiteFooter":
            DSSiteFooterSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "Breadcrumbs":
            DSBreadcrumbsSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "StatusBar":
            DSStatusBarSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "SectionLabel":
            DSSectionLabelSpecimen(tokens: tokens, title: spec.name)
        case "FormField":
            DSFormFieldSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "TextArea":
            DSTextAreaSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "PromptComposer":
            DSPromptComposerSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "ToastItem":
            DSToastSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "UiCard":
            DSCardSpecimen(tokens: tokens, spec: spec, onDispatch: onDispatch)
        case "ProjectCard":
            DSProjectCardSpecimen(tokens: tokens, spec: spec, onDispatch: onDispatch)
        case "DataTable":
            DSDataTableSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "SplitMetricStripFrame", "StatCounter":
            DSMetricStripSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "Accordion":
            DSAccordionSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "SplitAlertStackFrame":
            DSAlertStackSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "Console":
            DSConsoleSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "EnvelopeCard":
            DSEnvelopeCardSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "AgentStage":
            DSAgentStageSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "BrandMark", "ProductMark":
            DSBrandMarkSpecimen(tokens: tokens, isProduct: controlId == "ProductMark", onDispatch: onDispatch)
        case "AvatarItem":
            DSAvatarSpecimen(tokens: tokens)
        case "FingerprintBadge":
            DSFingerprintSpecimen(tokens: tokens, onDispatch: onDispatch)
        case "RevealBlock":
            DSRevealBlockSpecimen(tokens: tokens, onDispatch: onDispatch)
        default:
            DSGenericInteractiveSpecimen(spec: spec, tokens: tokens, onDispatch: onDispatch)
        }
    }
}

// MARK: - Actions

private struct DSActionButton: View {
    enum Variant { case primary, secondary, ghost, danger }

    let title: String
    let variant: Variant
    let tokens: ResolvedDesignTokens
    var disabled: Bool = false
    var compact: Bool = false
    let action: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false
    @State private var sheenOffset: CGFloat = -1.2
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let bg: Color = {
            if disabled {
                return variant == .ghost ? Color.clear : tokens.elevated
            }
            switch variant {
            case .primary: return tokens.accent
            case .secondary: return tokens.surface
            case .ghost: return isHovered ? tokens.elevated : Color.clear
            case .danger: return tokens.dangerSoft
            }
        }()
        let fg: Color = {
            if disabled {
                return tokens.textMuted
            }
            switch variant {
            case .primary: return tokens.onAccent
            case .secondary: return tokens.textPrimary
            case .ghost: return tokens.textSecondary
            case .danger: return tokens.danger
            }
        }()
        let stroke: Color = {
            if disabled {
                return variant == .ghost ? Color.clear : tokens.border
            }
            switch variant {
            case .primary: return tokens.accent
            case .secondary: return isHovered ? tokens.accentText : tokens.borderStrong
            case .ghost: return isHovered ? tokens.border : Color.clear
            case .danger: return tokens.danger.opacity(0.65)
            }
        }()

        Button {
            guard !disabled else { return }
            action()
        } label: {
            Text(title)
                .font(tokens.bodyFont(size: compact ? 11.5 : 12.5, weight: .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(fg)
                .padding(.horizontal, compact ? 10 : 14)
                .padding(.vertical, compact ? 6 : 8)
                .background(
                    ZStack {
                        bg
                        if variant == .primary && !reduceMotion && !disabled {
                            LinearGradient(
                                colors: [.clear, .white.opacity(0.28), .clear],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: 48)
                            .offset(x: sheenOffset * 120)
                        }
                    }
                    .clipped()
                )
                .overlay(
                    RoundedRectangle(cornerRadius: tokens.radiusControl)
                        .stroke(stroke, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: tokens.radiusControl))
                .offset(y: reduceMotion ? 0 : (isPressed ? 1 : (isHovered && !disabled ? -1 : 0)))
                .opacity(disabled ? 0.72 : 1.0)
                .animation(.easeOut(duration: isPressed ? tokens.durationMicro : tokens.durationFast), value: isHovered)
                .animation(.easeOut(duration: tokens.durationMicro), value: isPressed)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering in
            isHovered = hovering
            if hovering && variant == .primary && !reduceMotion && !disabled {
                sheenOffset = -1.2
                withAnimation(.easeOut(duration: tokens.durationSlow)) {
                    sheenOffset = 1.4
                }
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !disabled { isPressed = true } }
                .onEnded { _ in isPressed = false }
        )
    }
}

private struct DSWrapLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowH: CGFloat = 0
        var usedW: CGFloat = 0
        for sub in subviews {
            let s = sub.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW {
                x = 0
                y += rowH + lineSpacing
                rowH = 0
            }
            x += s.width + spacing
            usedW = max(usedW, x - spacing)
            rowH = max(rowH, s.height)
        }
        return CGSize(width: maxW.isFinite ? maxW : usedW, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowH: CGFloat = 0
        for sub in subviews {
            let s = sub.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX {
                x = bounds.minX
                y += rowH + lineSpacing
                rowH = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

private struct DSButtonSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DSWrapLayout(spacing: 8, lineSpacing: 8) {
                DSActionButton(title: "Primary action", variant: .primary, tokens: tokens) {
                    onDispatch("button.primary")
                }
                DSActionButton(title: "Secondary", variant: .secondary, tokens: tokens) {
                    onDispatch("button.secondary")
                }
                DSActionButton(title: "Ghost", variant: .ghost, tokens: tokens) {
                    onDispatch("button.ghost")
                }
                DSActionButton(title: "Danger", variant: .danger, tokens: tokens) {
                    onDispatch("button.danger")
                }
                DSActionButton(title: "Disabled", variant: .secondary, tokens: tokens, disabled: true) {}
            }
            DSWrapLayout(spacing: 8, lineSpacing: 8) {
                DSActionButton(title: "Send", variant: .primary, tokens: tokens, compact: true) {
                    onDispatch("button.compact.send")
                }
                DSActionButton(title: "Reload", variant: .secondary, tokens: tokens, compact: true) {
                    onDispatch("button.compact.reload")
                }
            }
        }
    }
}

private struct DSSegmentedControlSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var selected = 0
    private let options = ["Overview", "Tokens", "Motion", "Audit"]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { idx, label in
                Button {
                    withAnimation(.easeOut(duration: tokens.durationFast)) {
                        selected = idx
                    }
                    onDispatch("segmented:\(label.lowercased())")
                } label: {
                    Text(label)
                        .font(tokens.monoFont(size: 11.5, weight: selected == idx ? .semibold : .regular))
                        .foregroundStyle(selected == idx ? tokens.onAccent : tokens.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(selected == idx ? tokens.accent : Color.clear)
                }
                .buttonStyle(.plain)
                if idx < options.count - 1 {
                    Rectangle().fill(tokens.border).frame(width: 1, height: 26)
                }
            }
        }
        .background(tokens.surface)
        .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.borderStrong, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: tokens.radiusControl))
    }
}

private struct DSInstallCommandSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var copied = false
    @State private var sweepProgress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var command: String {
        "ferro design install \(tokens.systemId)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(command)
                        .font(tokens.monoFont(size: 11.5))
                        .foregroundStyle(tokens.textPrimary)
                        .fixedSize(horizontal: true, vertical: false)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                    copied = true
                    sweepProgress = 0
                    if !reduceMotion {
                        withAnimation(.easeOut(duration: tokens.durationSignal)) {
                            sweepProgress = 1
                        }
                    } else {
                        sweepProgress = 1
                    }
                    onDispatch("copy:\(command)")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                        copied = false
                        sweepProgress = 0
                    }
                } label: {
                    Text(copied ? "Copied" : "Copy")
                        .font(tokens.monoFont(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .frame(minWidth: 50)
                        .foregroundStyle(copied ? tokens.success : tokens.textPrimary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(copied ? tokens.successSoft : tokens.elevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: tokens.radiusControl)
                                .stroke(copied ? tokens.success : tokens.borderStrong, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: tokens.radiusControl))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            // Bottom animated signal border rail
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(tokens.borderSubtle).frame(height: tokens.railWidth)
                    if copied {
                        Rectangle()
                            .fill(tokens.success)
                            .frame(width: geo.size.width * sweepProgress, height: tokens.railWidth)
                    }
                }
            }
            .frame(height: tokens.railWidth)
        }
        .background(tokens.surface)
        .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: tokens.radiusControl))
    }
}

private struct DSInlineConfirmSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var confirming = false
    @State private var lastOutcome = "Paused on 2 adapters"

    var body: some View {
        HStack(spacing: 10) {
            DSLedMark(state: confirming ? .warn : .err, tokens: tokens)
            Text(lastOutcome)
                .font(tokens.bodyFont(size: 12.5))
                .foregroundStyle(tokens.textPrimary)
            Spacer()
            if confirming {
                Text("Resume all?")
                    .font(tokens.bodyFont(size: 12, weight: .medium))
                    .foregroundStyle(tokens.textSecondary)
                DSActionButton(title: "Confirm", variant: .primary, tokens: tokens, compact: true) {
                    confirming = false
                    lastOutcome = "Adapters resumed"
                    onDispatch("confirm:resumed")
                }
                DSActionButton(title: "Cancel", variant: .secondary, tokens: tokens, compact: true) {
                    confirming = false
                    onDispatch("confirm:cancelled")
                }
            } else {
                DSActionButton(title: "Resume", variant: .danger, tokens: tokens, compact: true) {
                    confirming = true
                    onDispatch("confirm:open")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(confirming ? tokens.warningSoft : tokens.dangerSoft)
        .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(confirming ? tokens.warning.opacity(0.6) : tokens.danger.opacity(0.6), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: tokens.radiusControl))
    }
}

private struct DSToggleSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var liveSync = true
    @State private var reducedMotion = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            toggleRow(title: "Live token sync", isOn: $liveSync, key: "live-sync")
            toggleRow(title: "Reduced motion override", isOn: $reducedMotion, key: "reduced-motion")
        }
    }

    private func toggleRow(title: String, isOn: Binding<Bool>, key: String) -> some View {
        HStack {
            Text(title)
                .font(tokens.bodyFont(size: 12.5))
                .foregroundStyle(tokens.textPrimary)
            Spacer()
            Button {
                withAnimation(.easeOut(duration: tokens.durationFast)) {
                    isOn.wrappedValue.toggle()
                }
                onDispatch("toggle:\(key)=\(isOn.wrappedValue)")
            } label: {
                ZStack(alignment: isOn.wrappedValue ? .trailing : .leading) {
                    RoundedRectangle(cornerRadius: tokens.prefersSquareGeometry ? 0 : 999)
                        .fill(isOn.wrappedValue ? tokens.accent : tokens.elevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: tokens.prefersSquareGeometry ? 0 : 999)
                                .stroke(isOn.wrappedValue ? tokens.accent : tokens.borderStrong, lineWidth: 1)
                        )
                        .frame(width: 38, height: 20)
                    RoundedRectangle(cornerRadius: tokens.prefersSquareGeometry ? 0 : 999)
                        .fill(isOn.wrappedValue ? tokens.onAccent : tokens.textSecondary)
                        .frame(width: 14, height: 14)
                        .padding(3)
                }
            }
            .buttonStyle(.plain)
        }
    }
}

private struct DSPickerSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var selection = "Strict AA"
    private let options = ["Strict AA", "Strict AAA", "Draft"]

    var body: some View {
        HStack(spacing: 12) {
            Text("Contrast gate")
                .font(tokens.bodyFont(size: 12.5, weight: .medium))
                .foregroundStyle(tokens.textSecondary)
            Menu {
                ForEach(options, id: \.self) { opt in
                    Button(opt) {
                        selection = opt
                        onDispatch("picker:\(opt)")
                    }
                }
            } label: {
                Text(selection)
                    .font(tokens.bodyFont(size: 12.5))
                    .foregroundStyle(tokens.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(tokens.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: tokens.radiusControl)
                            .stroke(tokens.borderStrong, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: tokens.radiusControl))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }
}

// MARK: - Status

private enum DSLedState: String, CaseIterable, Identifiable {
    case idle, ok, warn, err, busy, live
    var id: String { rawValue }
    var label: String {
        switch self {
        case .idle: return "idle"
        case .ok: return "ok"
        case .warn: return "warn"
        case .err: return "err"
        case .busy: return "busy"
        case .live: return "live"
        }
    }
}

private struct DSLedMark: View {
    let state: DSLedState
    let tokens: ResolvedDesignTokens
    @State private var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let color: Color = {
            switch state {
            case .idle: return tokens.textMuted
            case .ok: return tokens.success
            case .warn: return tokens.warning
            case .err: return tokens.danger
            case .busy: return tokens.accentText
            case .live: return tokens.signalNode
            }
        }()
        let cornerRadius: CGFloat = tokens.prefersSquareGeometry ? 0 : 999
        ZStack {
            if (state == .live || state == .busy) && !reduceMotion {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(color.opacity(pulsing ? 0 : 0.7), lineWidth: 1.5)
                    .frame(width: 7, height: 7)
                    .scaleEffect(pulsing ? 2.4 : 1.0)
                    .rotationEffect(.degrees(state == .live && tokens.prefersSquareGeometry ? 45 : 0))
            }
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(color)
                .frame(width: 7, height: 7)
                .rotationEffect(.degrees(state == .live && tokens.prefersSquareGeometry ? 45 : 0))
                .animation(.spring(response: 0.28, dampingFraction: 0.62), value: state)
        }
        .frame(width: 14, height: 14)
        .onAppear { startPulseIfNeeded() }
        .onChange(of: state) { _, _ in startPulseIfNeeded() }
    }

    private func startPulseIfNeeded() {
        pulsing = false
        guard (state == .live || state == .busy) && !reduceMotion else { return }
        withAnimation(.easeOut(duration: tokens.durationPulse).repeatForever(autoreverses: false)) {
            pulsing = true
        }
    }
}

private struct DSStatusLightSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var active: DSLedState = .live

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DSWrapLayout(spacing: 8, lineSpacing: 8) {
                ForEach(DSLedState.allCases) { st in
                    Button {
                        active = st
                        onDispatch("status-light:\(st.rawValue)")
                    } label: {
                        HStack(spacing: 6) {
                            DSLedMark(state: st, tokens: tokens)
                            Text(st.label.uppercased())
                                .font(tokens.monoFont(size: 10.5, weight: active == st ? .semibold : .regular))
                                .foregroundStyle(active == st ? tokens.textPrimary : tokens.textSecondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(active == st ? tokens.elevated : tokens.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: tokens.radiusControl)
                                .stroke(active == st ? tokens.accentText : tokens.border, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: tokens.radiusControl))
                    }
                    .buttonStyle(.plain)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("feed")
                        .font(tokens.monoFont(size: 11))
                        .foregroundStyle(tokens.textMuted)
                    DSLedMark(state: active, tokens: tokens)
                    Text(active.label)
                        .font(tokens.monoFont(size: 11, weight: .semibold))
                        .foregroundStyle(tokens.textPrimary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(tokens.canvasDeep)
                .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.borderSubtle, lineWidth: 1))

                Text("Square idle rotates 45° to diamond when live (square geometry).")
                    .font(tokens.bodyFont(size: 11))
                    .foregroundStyle(tokens.textMuted)
                    .padding(.horizontal, 2)
            }
        }
    }
}

private struct DSStatusBannerSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var toneIdx = 0

    var body: some View {
        let tones: [(String, Color, Color, DSLedState, String)] = [
            ("info", tokens.info, tokens.infoSoft, .busy, "Token bundle synced with local store."),
            ("ok", tokens.success, tokens.successSoft, .ok, "Changes saved to the local bundle."),
            ("warning", tokens.warning, tokens.warningSoft, .warn, "1 custom token uses non-standard spacing."),
            ("error", tokens.danger, tokens.dangerSoft, .err, "Remote export endpoint returned 503.")
        ]
        let t = tones[toneIdx]
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(Array(tones.enumerated()), id: \.offset) { idx, item in
                    Button {
                        toneIdx = idx
                        onDispatch("banner:\(item.0)")
                    } label: {
                        Text(item.0)
                            .font(tokens.monoFont(size: 10.5, weight: toneIdx == idx ? .semibold : .regular))
                            .foregroundStyle(toneIdx == idx ? item.1 : tokens.textMuted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(toneIdx == idx ? item.2 : Color.clear)
                            .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(toneIdx == idx ? item.1 : tokens.borderSubtle, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 10) {
                DSLedMark(state: t.3, tokens: tokens)
                Text(t.4)
                    .font(tokens.bodyFont(size: 12.5))
                    .foregroundStyle(tokens.textPrimary)
                Spacer()
            }
            .padding(12)
            .background(t.2)
            .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(t.1.opacity(0.6), lineWidth: 1))
        }
    }
}

private struct DSBadgeSpecimen: View {
    let tokens: ResolvedDesignTokens

    var body: some View {
        HStack(spacing: 8) {
            badge("neutral", fg: tokens.textSecondary, bg: tokens.surface, border: tokens.border)
            badge("accent", fg: tokens.accentText, bg: tokens.infoSoft, border: tokens.accentText.opacity(0.6))
            badge("live", fg: tokens.signal, bg: tokens.signal.opacity(0.14), border: tokens.signal.opacity(0.6))
            badge("ok", fg: tokens.success, bg: tokens.successSoft, border: tokens.success.opacity(0.6))
            badge("warn", fg: tokens.warning, bg: tokens.warningSoft, border: tokens.warning.opacity(0.6))
        }
    }

    private func badge(_ text: String, fg: Color, bg: Color, border: Color) -> some View {
        Text(text.uppercased())
            .font(tokens.monoFont(size: 10.5, weight: .medium))
            .tracking(0.6)
            .foregroundStyle(fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(bg)
            .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: tokens.radiusControl))
    }
}

private struct DSKindChipSpecimen: View {
    let tokens: ResolvedDesignTokens

    var body: some View {
        HStack(spacing: 8) {
            chip("PROGRESS", color: tokens.accentText)
            chip("QUESTION", color: tokens.warning)
            chip("HANDOFF", color: tokens.signal)
            chip("VERIFIED", color: tokens.success)
        }
    }

    private func chip(_ label: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Rectangle().fill(color).frame(width: 4, height: 10)
            Text(label)
                .font(tokens.monoFont(size: 10.5, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(tokens.textPrimary)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(tokens.surface)
        .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.border, lineWidth: 1))
    }
}

private struct DSSkeletonSpecimen: View {
    let tokens: ResolvedDesignTokens
    @State private var dim = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: tokens.radiusControl)
                .fill(tokens.elevated)
                .frame(width: 160, height: 14)
            RoundedRectangle(cornerRadius: tokens.radiusControl)
                .fill(tokens.elevated)
                .frame(maxWidth: .infinity)
                .frame(height: 11)
            RoundedRectangle(cornerRadius: tokens.radiusControl)
                .fill(tokens.elevated)
                .frame(width: 240, height: 11)
        }
        .opacity(reduceMotion ? 0.75 : (dim ? 0.42 : 0.92))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: dim)
        .onAppear { dim = true }
    }
}

private struct DSSignalNodeSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var live = true
    @State private var ping = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 14) {
            Button {
                live.toggle()
                onDispatch("signal-node:\(live ? "live" : "idle")")
            } label: {
                ZStack {
                    if live && !reduceMotion {
                        Circle()
                            .stroke(tokens.nodeRing.opacity(ping ? 0 : 0.65), lineWidth: 1.5)
                            .frame(width: 16, height: 16)
                            .scaleEffect(ping ? 2.4 : 1.0)
                    }
                    Circle()
                        .stroke(tokens.nodeRing.opacity(live ? 0.5 : 0.25), lineWidth: 2)
                        .frame(width: 22, height: 22)
                    Circle()
                        .fill(live ? tokens.signalNode : tokens.textMuted)
                        .frame(width: 10, height: 10)
                }
                .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 2) {
                Text(live ? "Signal live" : "Signal paused")
                    .font(tokens.bodyFont(size: 12.5, weight: .semibold))
                    .foregroundStyle(tokens.textPrimary)
                Text("Click node to toggle pulse state.")
                    .font(tokens.bodyFont(size: 11.5))
                    .foregroundStyle(tokens.textMuted)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: tokens.durationPulse).repeatForever(autoreverses: false)) {
                ping = true
            }
        }
    }
}

private struct DSRouteMarkerSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var step = 1
    private let stations = ["Ingest", "Validate", "Build", "Export"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geo in
                let w = max(1, geo.size.width)
                let progress = CGFloat(step) / CGFloat(max(1, stations.count - 1))
                ZStack(alignment: .leading) {
                    Rectangle().fill(tokens.border).frame(height: tokens.railWidth)
                    Rectangle().fill(tokens.accent).frame(width: w * progress, height: tokens.railWidth)
                    HStack {
                        ForEach(Array(stations.enumerated()), id: \.offset) { idx, st in
                            Button {
                                withAnimation(.easeOut(duration: tokens.durationBase)) {
                                    step = idx
                                }
                                onDispatch("route:\(st.lowercased())")
                            } label: {
                                Circle()
                                    .fill(idx == step ? tokens.signalNode : (idx < step ? tokens.accent : tokens.surface))
                                    .overlay(Circle().stroke(idx <= step ? tokens.accent : tokens.borderStrong, lineWidth: 1.5))
                                    .frame(width: 12, height: 12)
                            }
                            .buttonStyle(.plain)
                            if idx < stations.count - 1 { Spacer() }
                        }
                    }
                }
            }
            .frame(height: 16)
            HStack {
                ForEach(Array(stations.enumerated()), id: \.offset) { idx, st in
                    Text(st)
                        .font(tokens.monoFont(size: 10.5, weight: idx == step ? .semibold : .regular))
                        .foregroundStyle(idx == step ? tokens.textPrimary : tokens.textMuted)
                    if idx < stations.count - 1 { Spacer() }
                }
            }
        }
    }
}

// MARK: - Navigation

private struct DSSiteHeaderSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var activeTab = 0
    @State private var markHovered = false
    private let links = ["Overview", "Systems", "Docs", "Changelog"]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: tokens.prefersSquareGeometry ? 0 : 4)
                        .fill(tokens.accent)
                        .frame(width: 14, height: 14)
                        .rotationEffect(.degrees(markHovered ? 45 : 0))
                        .animation(.easeOut(duration: tokens.durationFast), value: markHovered)
                    Text(tokens.systemName)
                        .font(tokens.displayFont(size: 14, weight: .semibold))
                        .foregroundStyle(tokens.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .onHover { markHovered = $0 }

                Spacer(minLength: 8)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(links.enumerated()), id: \.offset) { idx, link in
                            Button {
                                withAnimation(.easeOut(duration: tokens.durationBase)) { activeTab = idx }
                                onDispatch("header.nav:\(link.lowercased())")
                            } label: {
                                Text(link)
                                    .font(tokens.bodyFont(size: 12, weight: activeTab == idx ? .semibold : .regular))
                                    .foregroundStyle(activeTab == idx ? tokens.textPrimary : tokens.textSecondary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Text(tokens.lightMode ? "Light" : "Dark")
                    .font(tokens.monoFont(size: 10.5))
                    .foregroundStyle(tokens.textSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.border, lineWidth: 1))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(tokens.surface)

            // Scroll / route progress rail
            GeometryReader { geo in
                let pos = (CGFloat(activeTab) + 0.5) / CGFloat(links.count)
                ZStack(alignment: .leading) {
                    Rectangle().fill(tokens.borderSubtle).frame(height: tokens.railWidth)
                    Rectangle().fill(tokens.accent).frame(width: geo.size.width * pos, height: tokens.railWidth)
                    Circle()
                        .fill(tokens.signalNode)
                        .frame(width: 8, height: 8)
                        .offset(x: max(0, geo.size.width * pos - 4))
                }
            }
            .frame(height: 8)
            .background(tokens.surface)
        }
        .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.border, lineWidth: 1))
    }
}

private struct DSSiteFooterSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void

    var body: some View {
        HStack {
            Text("© \(tokens.systemName)")
                .font(tokens.monoFont(size: 11))
                .foregroundStyle(tokens.textMuted)
            Spacer()
            HStack(spacing: 14) {
                ForEach(["Tokens", "Privacy", "Status"], id: \.self) { label in
                    Button(label) { onDispatch("footer:\(label.lowercased())") }
                        .font(tokens.bodyFont(size: 11.5))
                        .foregroundStyle(tokens.textSecondary)
                        .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(tokens.surface)
        .overlay(alignment: .top) { Rectangle().fill(tokens.border).frame(height: 1) }
    }
}

private struct DSBreadcrumbsSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var selected = 2
    private let trail = ["Systems", "Tokens", "Colors"]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(trail.enumerated()), id: \.offset) { idx, part in
                Button {
                    selected = idx
                    onDispatch("breadcrumb:\(part.lowercased())")
                } label: {
                    Text(part)
                        .font(tokens.monoFont(size: 11.5, weight: idx == selected ? .semibold : .regular))
                        .foregroundStyle(idx == selected ? tokens.textPrimary : tokens.accentText)
                }
                .buttonStyle(.plain)
                if idx < trail.count - 1 {
                    Text("/")
                        .font(tokens.monoFont(size: 11))
                        .foregroundStyle(tokens.textMuted)
                }
            }
        }
    }
}

private struct DSStatusBarSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var lastAction = "ready"

    var body: some View {
        HStack(spacing: 12) {
            Text("// session")
                .font(tokens.monoFont(size: 10.5))
                .foregroundStyle(tokens.textMuted)
            HStack(spacing: 5) {
                DSLedMark(state: .ok, tokens: tokens)
                Text("feed").font(tokens.monoFont(size: 10.5)).foregroundStyle(tokens.textMuted)
                Text("live").font(tokens.monoFont(size: 10.5, weight: .semibold)).foregroundStyle(tokens.textPrimary)
            }
            HStack(spacing: 5) {
                DSLedMark(state: .ok, tokens: tokens)
                Text("tokens").font(tokens.monoFont(size: 10.5)).foregroundStyle(tokens.textMuted)
                Text("ok").font(tokens.monoFont(size: 10.5, weight: .semibold)).foregroundStyle(tokens.textPrimary)
            }
            Spacer()
            Button {
                lastAction = "pinged"
                onDispatch("status-bar:ping")
            } label: {
                Text("last: \(lastAction)")
                    .font(tokens.monoFont(size: 10.5))
                    .foregroundStyle(tokens.accentText)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(tokens.canvasDeep)
        .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.border, lineWidth: 1))
    }
}

private struct DSSectionLabelSpecimen: View {
    let tokens: ResolvedDesignTokens
    let title: String

    var body: some View {
        HStack(spacing: 10) {
            Text("01 // \(title.uppercased())")
                .font(tokens.monoFont(size: 11, weight: .medium))
                .tracking(1.1)
                .foregroundStyle(tokens.accentText)
            Rectangle().fill(tokens.border).frame(height: 1)
        }
    }
}

// MARK: - Forms

private struct DSFormFieldSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var value = "ferro-studio"
    @State private var forceError = false
    @FocusState private var focused: Bool

    var body: some View {
        let invalid = forceError || value.trimmingCharacters(in: .whitespaces).isEmpty
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Bundle identifier")
                    .font(tokens.bodyFont(size: 12, weight: .medium))
                    .foregroundStyle(tokens.textSecondary)
                Spacer()
                Button(forceError ? "Clear error" : "Test error") {
                    forceError.toggle()
                    onDispatch("field:error=\(forceError)")
                }
                .font(tokens.monoFont(size: 10.5))
                .foregroundStyle(tokens.accentText)
                .buttonStyle(.plain)
            }
            TextField("e.g. my-system", text: $value)
                .textFieldStyle(.plain)
                .font(tokens.monoFont(size: 12.5))
                .foregroundStyle(tokens.textPrimary)
                .focused($focused)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(tokens.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: tokens.radiusControl)
                        .stroke(invalid ? tokens.danger : (focused ? tokens.signal : tokens.borderStrong), lineWidth: focused ? 2 : 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: tokens.radiusControl))
            Text(invalid ? "Enter a valid lowercase identifier." : "Persisted to design-system.json.")
                .font(tokens.bodyFont(size: 11))
                .foregroundStyle(invalid ? tokens.danger : tokens.textMuted)
        }
    }
}

private struct DSTextAreaSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var text = "Keep interfaces legible, honest, and anchored to semantic tokens."
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Voice guideline")
                    .font(tokens.bodyFont(size: 12, weight: .medium))
                    .foregroundStyle(tokens.textSecondary)
                Spacer()
                Text("\(text.count) / 140")
                    .font(tokens.monoFont(size: 10.5))
                    .foregroundStyle(text.count > 140 ? tokens.danger : tokens.textMuted)
            }
            TextEditor(text: $text)
                .font(tokens.bodyFont(size: 12.5))
                .foregroundStyle(tokens.textPrimary)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .frame(height: 68)
                .padding(6)
                .background(tokens.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: tokens.radiusControl)
                        .stroke(focused ? tokens.signal : tokens.borderStrong, lineWidth: focused ? 2 : 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: tokens.radiusControl))
                .onChange(of: text) { _, _ in onDispatch("textarea:edited") }
        }
    }
}

private struct DSPromptComposerSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var draft = ""
    @State private var feed: [String] = ["Ready for messages."]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(feed.suffix(3).enumerated()), id: \.offset) { _, line in
                    Text("> \(line)")
                        .font(tokens.monoFont(size: 11.5))
                        .foregroundStyle(tokens.textSecondary)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tokens.canvasDeep)
            .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.borderSubtle, lineWidth: 1))

            HStack(spacing: 8) {
                TextField(
                    "",
                    text: $draft,
                    prompt: Text("Send a message…").foregroundStyle(tokens.textSecondary)
                )
                    .textFieldStyle(.plain)
                    .font(tokens.bodyFont(size: 12.5))
                    .foregroundStyle(tokens.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(tokens.surface)
                    .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.borderStrong, lineWidth: 1))
                    .onSubmit(send)
                DSActionButton(
                    title: "Send",
                    variant: .secondary,
                    tokens: tokens,
                    disabled: draft.trimmingCharacters(in: .whitespaces).isEmpty,
                    compact: true,
                    action: send
                )
            }
        }
    }

    private func send() {
        let msg = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !msg.isEmpty else { return }
        feed.append(msg)
        draft = ""
        onDispatch("composer:send(\(msg))")
    }
}

// MARK: - Feedback

private struct DSToastSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var visible = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DSActionButton(title: visible ? "Toast shown" : "Trigger toast", variant: .secondary, tokens: tokens, compact: true) {
                withAnimation(.easeOut(duration: tokens.durationBase)) {
                    visible = true
                }
                onDispatch("toast:show")
            }
            if visible {
                HStack(spacing: 10) {
                    DSLedMark(state: .ok, tokens: tokens)
                    Text("Changes saved to bundle.")
                        .font(tokens.bodyFont(size: 12.5, weight: .medium))
                        .foregroundStyle(tokens.textPrimary)
                    Spacer()
                    Button("Dismiss") {
                        withAnimation(.easeOut(duration: tokens.durationFast)) {
                            visible = false
                        }
                        onDispatch("toast:dismiss")
                    }
                    .font(tokens.monoFont(size: 11))
                    .foregroundStyle(tokens.accentText)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(tokens.surface)
                .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.borderStrong, lineWidth: 1))
                .shadow(color: tokens.hasPopShadow ? tokens.popShadowColor : .clear, radius: tokens.popShadowRadius, x: 0, y: tokens.popShadowY)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}

// MARK: - Containers & Data

private struct DSCardSpecimen: View {
    let tokens: ResolvedDesignTokens
    let spec: ComponentSpec
    let onDispatch: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(spec.name.uppercased())
                    .font(tokens.monoFont(size: 10.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(tokens.textMuted)
                Spacer()
                Text("ready")
                    .font(tokens.monoFont(size: 10.5))
                    .foregroundStyle(tokens.success)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(tokens.elevated)
            .overlay(alignment: .bottom) { Rectangle().fill(tokens.border).frame(height: 1) }

            VStack(alignment: .leading, spacing: 6) {
                Text("Surface container")
                    .font(tokens.displayFont(size: 15, weight: .semibold))
                    .foregroundStyle(tokens.textPrimary)
                Text("Uses semantic surface fill, border hairline, and \(Int(tokens.radiusCard))px corner radius.")
                    .font(tokens.bodyFont(size: 12))
                    .foregroundStyle(tokens.textSecondary)
                DSActionButton(title: "Inspect", variant: .ghost, tokens: tokens, compact: true) {
                    onDispatch("card:inspect")
                }
            }
            .padding(12)
        }
        .background(tokens.surface)
        .overlay(RoundedRectangle(cornerRadius: tokens.radiusCard).stroke(tokens.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: tokens.radiusCard))
    }
}

private struct DSProjectCardSpecimen: View {
    let tokens: ResolvedDesignTokens
    let spec: ComponentSpec
    let onDispatch: (String) -> Void
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(spec.group.uppercased())
                    .font(tokens.monoFont(size: 10.5))
                    .foregroundStyle(tokens.accentText)
                Spacer()
                Text("v1.0")
                    .font(tokens.monoFont(size: 10.5))
                    .foregroundStyle(tokens.textMuted)
            }
            Text("\(spec.name) Module")
                .font(tokens.displayFont(size: 16, weight: .semibold))
                .foregroundStyle(tokens.textPrimary)
            Text("Hover to sweep the top signal rail along the card edge without lifting the surface.")
                .font(tokens.bodyFont(size: 12.5))
                .foregroundStyle(tokens.textSecondary)
            HStack {
                Text("SwiftUI · CSS · Ferro")
                    .font(tokens.monoFont(size: 11))
                    .foregroundStyle(tokens.textMuted)
                Spacer()
                DSActionButton(title: "Open", variant: .secondary, tokens: tokens, compact: true) {
                    onDispatch("project-card:open(\(spec.name))")
                }
            }
        }
        .padding(14)
        .background(tokens.surface)
        .overlay(alignment: .top) {
            GeometryReader { geo in
                Rectangle()
                    .fill(tokens.accent)
                    .frame(width: hovered ? geo.size.width : 0, height: tokens.railWidth)
                    .animation(.easeOut(duration: tokens.durationSlow), value: hovered)
            }
            .frame(height: tokens.railWidth)
        }
        .overlay(RoundedRectangle(cornerRadius: tokens.radiusCard).stroke(hovered ? tokens.borderStrong : tokens.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: tokens.radiusCard))
        .onHover { hovered = $0 }
    }
}

private struct DSDataTableSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var sortByValueDesc = true
    @State private var selectedRow: String? = "accent"
    @State private var hoveredRow: String? = nil

    /// Each colour of the preview with its real ratio against the preview canvas.
    private var rows: [(name: String, type: String, metric: Double)] {
        func onCanvas(_ color: PaletteRGB) -> Double { PaletteRGB.wcagContrastRatio(color, tokens.canvasRGB) }
        let base = [
            ("canvas", "surface", 1.0),
            ("accent", "brand", onCanvas(tokens.accentRGB)),
            ("text.primary", "ink", onCanvas(tokens.textPrimaryRGB)),
            ("text.muted", "ink", onCanvas(tokens.textMutedRGB))
        ]
        return sortByValueDesc ? base.sorted { $0.2 > $1.2 } : base.sorted { $0.2 < $1.2 }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("TOKEN").font(tokens.monoFont(size: 10.5, weight: .semibold)).foregroundStyle(tokens.textMuted).frame(maxWidth: .infinity, alignment: .leading)
                Text("ROLE").font(tokens.monoFont(size: 10.5, weight: .semibold)).foregroundStyle(tokens.textMuted).frame(width: 80, alignment: .leading)
                Button {
                    sortByValueDesc.toggle()
                    onDispatch("table:sort=\(sortByValueDesc ? "desc" : "asc")")
                } label: {
                    HStack(spacing: 3) {
                        Text("RATIO")
                        Image(systemName: sortByValueDesc ? "chevron.down" : "chevron.up").font(.system(size: 9))
                    }
                    .font(tokens.monoFont(size: 10.5, weight: .semibold))
                    .foregroundStyle(tokens.accentText)
                }
                .buttonStyle(.plain)
                .frame(width: 72, alignment: .trailing)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(tokens.elevated)
            .overlay(alignment: .bottom) { Rectangle().fill(tokens.border).frame(height: 1) }

            ForEach(rows, id: \.name) { row in
                let isSel = selectedRow == row.name
                let isHov = hoveredRow == row.name
                HStack {
                    Text(row.name)
                        .font(tokens.monoFont(size: 11.5, weight: isSel ? .semibold : .regular))
                        .foregroundStyle(isHov || isSel ? tokens.accentText : tokens.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(row.type)
                        .font(tokens.bodyFont(size: 11.5))
                        .foregroundStyle(tokens.textSecondary)
                        .frame(width: 80, alignment: .leading)
                    Text(ContrastLevel.ratioText(row.metric))
                        .font(tokens.monoFont(size: 11.5).monospacedDigit())
                        .foregroundStyle(tokens.textPrimary)
                        .frame(width: 72, alignment: .trailing)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(isSel ? tokens.elevated : tokens.surface)
                .overlay(alignment: .bottom) { Rectangle().fill(tokens.borderSubtle).frame(height: 1) }
                .onHover { hoveredRow = $0 ? row.name : nil }
                .onTapGesture {
                    selectedRow = row.name
                    onDispatch("table:row(\(row.name))")
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: tokens.radiusControl))
    }
}

private struct DSMetricStripSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var factor: Double = 1.0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                statCell(label: "TEXT CONTRAST", value: ContrastLevel.ratioText(tokens.textContrastRatio * factor))
                statCell(label: "RADIUS", value: "\(Int(tokens.radiusControl * factor))px")
                statCell(label: "FAST", value: "\(Int(tokens.durationFast * 1000 * factor))ms")
            }
            DSActionButton(title: "Replay count-up", variant: .secondary, tokens: tokens, compact: true) {
                factor = 0
                withAnimation(.easeOut(duration: tokens.durationSlow)) {
                    factor = 1.0
                }
                onDispatch("metrics:replay")
            }
        }
    }

    private func statCell(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(tokens.monoFont(size: 10))
                .tracking(0.8)
                .foregroundStyle(tokens.textMuted)
            Text(value)
                .font(tokens.displayFont(size: 20, weight: .semibold).monospacedDigit())
                .foregroundStyle(tokens.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(tokens.surface)
        .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.border, lineWidth: 1))
    }
}

private struct DSAccordionSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var expanded: Set<String> = ["tokens-core"]

    private let repos = [
        ("tokens-core", "3 merged", ["Add light-mode overrides", "Normalize spacing ramp"]),
        ("ui-primitives", "1 open", ["Wire button hover sheen"])
    ]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(repos, id: \.0) { repo, status, prs in
                let open = expanded.contains(repo)
                VStack(spacing: 0) {
                    Button {
                        withAnimation(.easeOut(duration: tokens.durationFast)) {
                            if open { expanded.remove(repo) } else { expanded.insert(repo) }
                        }
                        onDispatch("accordion:\(repo)=\(!open)")
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: open ? "chevron.down" : "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(tokens.textMuted)
                            Text(repo)
                                .font(tokens.monoFont(size: 12, weight: .semibold))
                                .foregroundStyle(tokens.textPrimary)
                            Spacer()
                            Text(status)
                                .font(tokens.monoFont(size: 10.5))
                                .foregroundStyle(status.contains("merged") ? tokens.success : tokens.accentText)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(tokens.surface)
                    }
                    .buttonStyle(.plain)

                    if open {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(prs, id: \.self) { pr in
                                HStack(spacing: 6) {
                                    DSLedMark(state: status.contains("merged") ? .ok : .busy, tokens: tokens)
                                    Text(pr)
                                        .font(tokens.bodyFont(size: 12))
                                        .foregroundStyle(tokens.textSecondary)
                                }
                            }
                        }
                        .padding(.horizontal, 28)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(tokens.canvasDeep)
                    }
                    Rectangle().fill(tokens.borderSubtle).frame(height: 1)
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: tokens.radiusControl))
    }
}

private struct DSAlertStackSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var resolved: Set<String> = []

    private let items = [
        ("a1", "Check contrast on muted labels"),
        ("a2", "Confirm light-mode shadow override")
    ]

    var body: some View {
        VStack(spacing: 6) {
            ForEach(items, id: \.0) { id, label in
                let isDone = resolved.contains(id)
                HStack(spacing: 10) {
                    DSLedMark(state: isDone ? .ok : .warn, tokens: tokens)
                    Text(label)
                        .font(tokens.bodyFont(size: 12.5))
                        .foregroundStyle(isDone ? tokens.textMuted : tokens.textPrimary)
                    Spacer()
                    DSActionButton(
                        title: isDone ? "Reopen" : "Acknowledge",
                        variant: .secondary,
                        tokens: tokens,
                        compact: true
                    ) {
                        if isDone { resolved.remove(id) } else { resolved.insert(id) }
                        onDispatch("alert:\(id)=\(!isDone)")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(tokens.surface)
                .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.border, lineWidth: 1))
            }
        }
    }
}

// MARK: - Console, Brand & Motion

private struct DSConsoleSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var lines = ["[00:01] loaded design tokens", "[00:02] verified contrast ratio"]
    @State private var streaming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Circle().fill(Color.red.opacity(0.75)).frame(width: 8, height: 8)
                Circle().fill(Color.yellow.opacity(0.75)).frame(width: 8, height: 8)
                Circle().fill(Color.green.opacity(0.75)).frame(width: 8, height: 8)
                Text("session.log")
                    .font(tokens.monoFont(size: 11))
                    .foregroundStyle(tokens.textMuted)
                    .padding(.leading, 6)
                Spacer()
                Button(streaming ? "Stop" : "Stream line") {
                    streaming.toggle()
                    let next = "[00:0\(lines.count + 1)] event dispatched"
                    lines.append(next)
                    onDispatch("console:append")
                }
                .font(tokens.monoFont(size: 10.5))
                .foregroundStyle(tokens.accentText)
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(tokens.elevated)
            .overlay(alignment: .bottom) { Rectangle().fill(tokens.border).frame(height: 1) }

            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(lines.suffix(5).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(tokens.monoFont(size: 11.5))
                        .foregroundStyle(tokens.textPrimary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tokens.canvasDeep)
        }
        .overlay(
            RoundedRectangle(cornerRadius: tokens.radiusControl)
                .stroke(streaming ? tokens.accent : tokens.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: tokens.radiusControl))
    }
}

private struct DSEnvelopeCardSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var replied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("HANDOFF")
                    .font(tokens.monoFont(size: 10, weight: .semibold))
                    .foregroundStyle(tokens.signal)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(tokens.signal.opacity(0.14))
                Text("sender-01 → studio")
                    .font(tokens.monoFont(size: 11))
                    .foregroundStyle(tokens.textSecondary)
                Spacer()
                Text("id: env-4f2")
                    .font(tokens.monoFont(size: 10.5))
                    .foregroundStyle(tokens.textMuted)
            }
            Text("Tokens updated for active preview surface. Verify both dark and light states.")
                .font(tokens.bodyFont(size: 12.5))
                .foregroundStyle(tokens.textPrimary)
            DSActionButton(title: replied ? "Replied" : "Reply", variant: .secondary, tokens: tokens, compact: true) {
                replied = true
                onDispatch("envelope:reply")
            }
        }
        .padding(12)
        .background(tokens.surface)
        .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.border, lineWidth: 1))
    }
}

private struct DSAgentStageSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var activeAgent: Int? = nil
    private let roster = ["alpha", "beta", "gamma", "delta", "echo"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ForEach(Array(roster.enumerated()), id: \.offset) { idx, name in
                    let isActive = activeAgent == idx
                    let c = tokens.agentColors[idx % tokens.agentColors.count]
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                            activeAgent = idx
                        }
                        onDispatch("agent.wave:\(name)")
                    } label: {
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: tokens.prefersSquareGeometry ? 0 : 6)
                                .fill(c.opacity(isActive ? 0.28 : 0.14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: tokens.prefersSquareGeometry ? 0 : 6)
                                        .stroke(isActive ? c : tokens.border, lineWidth: isActive ? 1.5 : 1)
                                )
                                .overlay(
                                    Image(systemName: isActive ? "hand.wave.fill" : "cpu")
                                        .font(.system(size: 14))
                                        .foregroundStyle(c)
                                )
                                .frame(height: 44)
                            Text(name)
                                .font(tokens.monoFont(size: 10.5, weight: isActive ? .semibold : .regular))
                                .foregroundStyle(isActive ? tokens.textPrimary : tokens.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(activeAgent.map { "agent \(roster[$0]) waving" } ?? "Select any agent cell to trigger a live wave.")
                .font(tokens.monoFont(size: 11))
                .foregroundStyle(tokens.textMuted)
        }
    }
}

private struct DSBrandMarkSpecimen: View {
    let tokens: ResolvedDesignTokens
    let isProduct: Bool
    let onDispatch: (String) -> Void

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let url = tokens.logoURL, let img = NSImage(contentsOf: url) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(6)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: tokens.radiusControl)
                            .fill(tokens.accent.opacity(0.14))
                            .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.accent, lineWidth: 1.5))
                        if isProduct {
                            Path { p in
                                p.move(to: CGPoint(x: 8, y: 24))
                                p.addLine(to: CGPoint(x: 24, y: 24))
                                p.addLine(to: CGPoint(x: 24, y: 8))
                            }
                            .stroke(tokens.accent, lineWidth: 2)
                            Circle().fill(tokens.signalNode).frame(width: 7, height: 7).offset(x: 6, y: -6)
                        } else {
                            RoundedRectangle(cornerRadius: tokens.prefersSquareGeometry ? 0 : 3)
                                .fill(tokens.accent)
                                .frame(width: 14, height: 14)
                        }
                    }
                }
            }
            .frame(width: 44, height: 44)
            .background(tokens.surface)
            .clipShape(RoundedRectangle(cornerRadius: tokens.radiusControl))

            VStack(alignment: .leading, spacing: 2) {
                Text(tokens.systemName)
                    .font(tokens.displayFont(size: 16, weight: .semibold))
                    .foregroundStyle(tokens.textPrimary)
                Text(tokens.logoURL != nil ? "Bundled brand asset" : "Token-derived geometric mark")
                    .font(tokens.bodyFont(size: 11.5))
                    .foregroundStyle(tokens.textMuted)
            }
            Spacer()
            DSActionButton(title: "Ping", variant: .ghost, tokens: tokens, compact: true) {
                onDispatch("brand-mark:ping")
            }
        }
    }
}

private struct DSAvatarSpecimen: View {
    let tokens: ResolvedDesignTokens

    var body: some View {
        let items = [("RH", tokens.accent, true), ("OP", tokens.success, true), ("QA", tokens.signal, false)]
        HStack(spacing: 12) {
            ForEach(items, id: \.0) { initials, color, online in
                ZStack(alignment: .bottomTrailing) {
                    Text(initials)
                        .font(tokens.monoFont(size: 12, weight: .semibold))
                        .foregroundStyle(color)
                        .frame(width: 36, height: 36)
                        .background(color.opacity(0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: tokens.prefersSquareGeometry ? 0 : 999)
                                .stroke(color.opacity(0.6), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: tokens.prefersSquareGeometry ? 0 : 999))
                    Circle()
                        .fill(online ? tokens.success : tokens.textMuted)
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(tokens.canvas, lineWidth: 1.5))
                }
            }
        }
    }
}

private struct DSFingerprintSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var copied = false
    private let fp = "sha256:9f2c…41b8"

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(fp, forType: .string)
            copied = true
            onDispatch("fingerprint:copy")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: copied ? "checkmark" : "lock.shield")
                    .font(.system(size: 11))
                    .foregroundStyle(copied ? tokens.success : tokens.accentText)
                Text(copied ? "Copied fingerprint" : fp)
                    .font(tokens.monoFont(size: 11.5))
                    .foregroundStyle(tokens.textPrimary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(tokens.surface)
            .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(copied ? tokens.success : tokens.borderStrong, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

private struct DSRevealBlockSpecimen: View {
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var shown = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Arrival block")
                    .font(tokens.displayFont(size: 14, weight: .semibold))
                    .foregroundStyle(tokens.textPrimary)
                Text(reduceMotion ? "Reduced motion active: renders immediately." : "Rises smoothly with ease-out once.")
                    .font(tokens.bodyFont(size: 12))
                    .foregroundStyle(tokens.textSecondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tokens.surface)
            .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(tokens.border, lineWidth: 1))
            .opacity(shown ? 1 : 0)
            .offset(y: (shown || reduceMotion) ? 0 : 18)

            DSActionButton(title: "Replay reveal", variant: .secondary, tokens: tokens, compact: true) {
                shown = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    withAnimation(.easeOut(duration: reduceMotion ? 0 : tokens.durationSlow)) {
                        shown = true
                    }
                }
                onDispatch("reveal:replay")
            }
        }
    }
}

// MARK: - Generic Interactive Fallback (For ANY Custom Component)

private struct DSGenericInteractiveSpecimen: View {
    let spec: ComponentSpec
    let tokens: ResolvedDesignTokens
    let onDispatch: (String) -> Void
    @State private var stateIndex = 0

    var body: some View {
        let states = spec.states.isEmpty ? ["default", "hover", "focus", "disabled"] : spec.states
        let current = states[min(stateIndex, states.count - 1)]
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(Array(states.enumerated()), id: \.offset) { idx, st in
                    Button {
                        stateIndex = idx
                        onDispatch("\(spec.name):\(st)")
                    } label: {
                        Text(st)
                            .font(tokens.monoFont(size: 10.5, weight: stateIndex == idx ? .semibold : .regular))
                            .foregroundStyle(stateIndex == idx ? tokens.onAccent : tokens.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(stateIndex == idx ? tokens.accent : tokens.surface)
                            .overlay(RoundedRectangle(cornerRadius: tokens.radiusControl).stroke(stateIndex == idx ? tokens.accent : tokens.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                Text(spec.name)
                    .font(tokens.displayFont(size: 14, weight: .semibold))
                    .foregroundStyle(tokens.textPrimary)
                Spacer()
                Text(current)
                    .font(tokens.monoFont(size: 11))
                    .foregroundStyle(tokens.accentText)
            }
            .padding(12)
            .background(tokens.surface)
            .overlay(
                RoundedRectangle(cornerRadius: tokens.radiusControl)
                    .stroke(current == "focus" ? tokens.signal : (current == "hover" ? tokens.accentText : tokens.border), lineWidth: current == "focus" ? 2 : 1)
            )
            .opacity(current == "disabled" ? 0.45 : 1.0)
        }
    }
}
