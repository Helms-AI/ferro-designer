import Foundation
import CryptoKit

// MARK: - Autonomous Art Direction Exploration Models

public enum ArtDirectionLayer: String, CaseIterable, Codable, Equatable, Sendable, Identifiable {
    case colors
    case typography
    case surfacesAndRadius = "surfaces_and_radius"
    case brandMark = "brand_mark"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .colors: return "Colors"
        case .typography: return "Typography"
        case .surfacesAndRadius: return "Surfaces & Radius"
        case .brandMark: return "Brand Mark"
        }
    }
}

public struct ArtDirectionCandidate: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let rationale: String
    public let modelLabel: String
    public let designSystem: DesignSystemModel
    public let emblemSVG: String
    public let apcaMinLc: Double
    public let wcagMinRatio: Double
    public let guardrailScore: Int

    public init(
        id: String,
        title: String,
        rationale: String,
        modelLabel: String,
        designSystem: DesignSystemModel,
        emblemSVG: String,
        apcaMinLc: Double,
        wcagMinRatio: Double,
        guardrailScore: Int
    ) {
        self.id = id
        self.title = title
        self.rationale = rationale
        self.modelLabel = modelLabel
        self.designSystem = designSystem
        self.emblemSVG = emblemSVG
        self.apcaMinLc = apcaMinLc
        self.wcagMinRatio = wcagMinRatio
        self.guardrailScore = guardrailScore
    }
}

public struct ArtDirectionExplorationResult: Codable, Equatable, Sendable {
    public let brief: String
    public let candidates: [ArtDirectionCandidate]
    public let generatedAt: String
    public let sourceLabel: String

    public init(
        brief: String,
        candidates: [ArtDirectionCandidate],
        generatedAt: String = ISO8601DateFormatter().string(from: Date()),
        sourceLabel: String
    ) {
        self.brief = brief
        self.candidates = candidates
        self.generatedAt = generatedAt
        self.sourceLabel = sourceLabel
    }
}

// MARK: - Art Direction Explorer Service

public enum ArtDirectionExplorerService {
    private struct DirectionAxis: Sendable {
        let slot: Int
        let title: String
        let specialty: CapabilitySpecialty
        let hueOffset: Double
        let chromaScale: Double
        let radiusPx: Int
        let displayFont: String
        let sansFont: String
        let monoFont: String
        let density: DensityProfile
        let rationale: String
        let motif: Int
    }

    /// Concurrently explores 3 distinct art directions from a brief using Auto-Parallel routing
    /// with deterministic OKLCH multi-axis synthesis when harnesses are unavailable.
    public static func explore(
        brief: String,
        baseSystem: DesignSystemModel?,
        assistantEngine: (any AssistantServing)? = nil,
        routes: [CapabilityRoute] = [],
        providerGroups: [DetectedProviderGroup] = [],
        selectedModelID: String = ""
    ) async -> ArtDirectionExplorationResult {
        let trimmed = brief.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveBrief = trimmed.isEmpty ? "Precision developer workspace" : trimmed
        let digest = SHA256.hash(data: Data(effectiveBrief.lowercased().utf8))
        let bytes = Array(digest)
        let seedHue = (Double(bytes[0]) / 255.0) * 360.0
        let keywordBias = briefHueBias(effectiveBrief.lowercased())
        let baseHue = keywordBias ?? seedHue

        let axes: [DirectionAxis] = [
            DirectionAxis(
                slot: 0,
                title: AdaptiveWizardEngine.dynamicDirectionTitle(hueDeg: baseHue, chroma: 0.11, radiusPx: 2, keyword: nil),
                specialty: .uiDesignEye,
                hueOffset: 0.0,
                chromaScale: 0.65,
                radiusPx: 2,
                displayFont: "System UI",
                sansFont: "System UI",
                monoFont: "SF Mono",
                density: .compact,
                rationale: "Restrained chroma, tight hairlines, and dense scannable typography built for focused workflows.",
                motif: 0
            ),
            DirectionAxis(
                slot: 1,
                title: AdaptiveWizardEngine.dynamicDirectionTitle(hueDeg: (baseHue + 118.0).truncatingRemainder(dividingBy: 360.0), chroma: 0.15, radiusPx: 10, keyword: nil),
                specialty: .tokenArchitecture,
                hueOffset: 118.0,
                chromaScale: 0.90,
                radiusPx: 10,
                displayFont: "Georgia",
                sansFont: "System UI",
                monoFont: "IBM Plex Mono",
                density: .comfortable,
                rationale: "Generous vertical rhythm, softer surfaces, and expressive display contrast tuned for reading.",
                motif: 1
            ),
            DirectionAxis(
                slot: 2,
                title: AdaptiveWizardEngine.dynamicDirectionTitle(hueDeg: (baseHue + 224.0).truncatingRemainder(dividingBy: 360.0), chroma: 0.19, radiusPx: 6, keyword: nil),
                specialty: .mockup2dImage,
                hueOffset: 224.0,
                chromaScale: 1.15,
                radiusPx: 6,
                displayFont: "Syne",
                sansFont: "System UI",
                monoFont: "IBM Plex Mono",
                density: .default,
                rationale: "Decisive accent polarity, crisp hierarchy, and elevated contrast ratios for rapid triage.",
                motif: 2
            )
        ]

        let candidates: [ArtDirectionCandidate] = await withTaskGroup(of: (Int, ArtDirectionCandidate).self) { group in
            for axis in axes {
                group.addTask {
                    let cand = await buildCandidate(
                        axis: axis,
                        baseHue: baseHue,
                        brief: effectiveBrief,
                        baseSystem: baseSystem,
                        assistantEngine: assistantEngine,
                        routes: routes,
                        providerGroups: providerGroups,
                        selectedModelID: selectedModelID
                    )
                    return (axis.slot, cand)
                }
            }
            var collected: [(Int, ArtDirectionCandidate)] = []
            for await pair in group {
                collected.append(pair)
            }
            return collected.sorted { $0.0 < $1.0 }.map(\.1)
        }

        let usedAI = candidates.contains { !$0.modelLabel.lowercased().hasPrefix("deterministic") }
        let sourceLabel = usedAI ? "Auto-Parallel · AI + OKLCH synthesis" : "Deterministic OKLCH synthesis"

        return ArtDirectionExplorationResult(
            brief: effectiveBrief,
            candidates: candidates,
            sourceLabel: sourceLabel
        )
    }

    /// Applies only the selected layers from a candidate direction onto the target Design System.
    public static func applyLayers(
        from candidate: ArtDirectionCandidate,
        layers: Set<ArtDirectionLayer>,
        to target: inout DesignSystemModel
    ) {
        guard !layers.isEmpty else { return }

        if layers.contains(.colors) {
            for tok in candidate.designSystem.tokens where tok.dtcgType == "color" || tok.name.hasPrefix("color.") || tok.name.hasPrefix("palette.") {
                if let idx = target.tokens.firstIndex(where: { $0.name == tok.name }) {
                    target.tokens[idx] = tok
                } else {
                    target.tokens.append(tok)
                }
            }
            for (k, v) in candidate.designSystem.lightTokenOverrides {
                target.lightTokenOverrides[k] = v
            }
            for (k, v) in candidate.designSystem.darkTokenOverrides {
                target.darkTokenOverrides[k] = v
            }
        }

        if layers.contains(.typography) {
            target.typeScale = candidate.designSystem.typeScale
            target.fontFamilies = candidate.designSystem.fontFamilies
        }

        if layers.contains(.surfacesAndRadius) {
            target.surfaceElevation = candidate.designSystem.surfaceElevation
            target.zIndexLayers = candidate.designSystem.zIndexLayers
            target.layoutGrid = candidate.designSystem.layoutGrid
            target.interactionStates = candidate.designSystem.interactionStates
            target.densityProfile = candidate.designSystem.densityProfile
            for tok in candidate.designSystem.tokens where ["radius", "spacing", "shadow"].contains(tok.dtcgType)
                || tok.name.lowercased().contains("radius")
                || tok.name.hasPrefix("space.")
                || tok.name.hasPrefix("shadow.") {
                if let idx = target.tokens.firstIndex(where: { $0.name == tok.name }) {
                    target.tokens[idx] = tok
                } else {
                    target.tokens.append(tok)
                }
            }
        }

        if layers.contains(.brandMark) {
            let entry = DesignAssetEntry(
                id: "art-direction-emblem",
                name: "\(candidate.title) Emblem",
                relativePath: "assets/art-direction-emblem.svg",
                mimeType: "image/svg+xml",
                category: "brand"
            )
            if let idx = target.assets.firstIndex(where: { $0.id == entry.id || $0.relativePath == entry.relativePath }) {
                target.assets[idx] = entry
            } else {
                target.assets.append(entry)
            }
        }
    }

    // MARK: - Candidate Synthesis

    private static func buildCandidate(
        axis: DirectionAxis,
        baseHue: Double,
        brief: String,
        baseSystem: DesignSystemModel?,
        assistantEngine: (any AssistantServing)?,
        routes: [CapabilityRoute],
        providerGroups: [DetectedProviderGroup],
        selectedModelID: String
    ) async -> ArtDirectionCandidate {
        let seedH = (baseHue + axis.hueOffset).truncatingRemainder(dividingBy: 360.0)
        var title = axis.title
        var rationale = axis.rationale
        var brandHex = OklchColor(l: 0.58, c: min(0.18 * axis.chromaScale, 0.24), h: seedH).hexString
        var neutralSeedHex = OklchColor(l: 0.24, c: min(0.022 * axis.chromaScale, 0.03), h: seedH).hexString
        var radiusPx = axis.radiusPx
        var displayFont = axis.displayFont
        var sansFont = axis.sansFont
        var monoFont = axis.monoFont
        var rawSVG = deterministicEmblemSVG(accentHex: brandHex, surfaceHex: OklchColor(l: 0.16, c: 0.02, h: seedH).hexString, motif: axis.motif)
        var modelLabel = "Deterministic OKLCH"

        if let assistantEngine {
            let target = CapabilityDispatchResolver.resolveTarget(
                for: axis.specialty,
                routes: routes,
                providerGroups: providerGroups,
                selectedModelID: selectedModelID
            )
            if !target.modelID.isEmpty || !providerGroups.isEmpty {
                let prompt = """
                Propose ONE distinct visual direction ("\(axis.title)" axis) for brief: "\(brief)".
                Return ONLY JSON: {"title":"...","rationale":"...","brandHex":"#rrggbb","neutralSeedHex":"#rrggbb","radiusPx":0-16,"displayFont":"...","sansFont":"...","monoFont":"...","emblemSVG":"<svg ...>"}
                """
                let ctx = AssistantContext(
                    screen: .designSystem,
                    executionMode: .autoParallel,
                    palette: ThemePalette.resolve(ThemePaletteID(rawValue: baseSystem?.defaultTheme ?? "ferro") ?? .ferro),
                    designSystem: baseSystem,
                    designSystemSectionTitle: "Creative Explore",
                    routes: routes,
                    routedSpecialty: axis.specialty
                )
                if case .success(let reply) = await assistantEngine.respond(
                    prompt: prompt,
                    modelID: target.modelID,
                    modelLabel: target.modelLabel,
                    context: ctx
                ), let json = extractJSONObject(from: reply.text) {
                    if let t = json["title"] as? String, !t.trimmingCharacters(in: .whitespaces).isEmpty { title = t }
                    if let r = json["rationale"] as? String, !r.trimmingCharacters(in: .whitespaces).isEmpty { rationale = r }
                    if let b = json["brandHex"] as? String, isHex6(b) { brandHex = b.lowercased() }
                    if let n = json["neutralSeedHex"] as? String, isHex6(n) { neutralSeedHex = n.lowercased() }
                    if let rad = json["radiusPx"] as? Int { radiusPx = max(0, min(24, rad)) }
                    if let f = json["displayFont"] as? String, !f.isEmpty { displayFont = f }
                    if let f = json["sansFont"] as? String, !f.isEmpty { sansFont = f }
                    if let f = json["monoFont"] as? String, !f.isEmpty { monoFont = f }
                    if let svg = json["emblemSVG"] as? String, svg.contains("<svg") { rawSVG = svg }
                    modelLabel = reply.modelLabel
                }
            }
        }

        let sanitizedSVG = SVGSanitizer.sanitize(rawSVG)
        let twins = ColorScience.deriveThemeTwins(brandHex: brandHex, neutralSeedHex: neutralSeedHex)
        let ramp = ColorScience.generateTonalRamp(seedHex: brandHex)

        var ds = baseSystem ?? DesignSystemModel.blank(id: PathValidator.slugify(title), name: title)
        ds.id = PathValidator.slugify("\(title)-\(axis.slot + 1)")
        ds.name = title
        ds.tagline = rationale
        ds.densityProfile = axis.density
        ds.fontFamilies = ["display": displayFont, "sans": sansFont, "mono": monoFont]
        ds.typeScale = [
            TypeScaleEntry(role: "Display", family: displayFont, sizePx: axis.slot == 1 ? 36 : 32, weight: 700, lineHeightPct: 112, fluidClamp: TypeScaleEntry.fluidClampExpression(minPx: 24, maxPx: axis.slot == 1 ? 36 : 32), maxMeasureCh: 30),
            TypeScaleEntry(role: "Heading 1", family: displayFont, sizePx: 24, weight: 600, lineHeightPct: 120, fluidClamp: TypeScaleEntry.fluidClampExpression(minPx: 20, maxPx: 24), maxMeasureCh: 44),
            TypeScaleEntry(role: "Heading 2", family: sansFont, sizePx: 18, weight: 600, lineHeightPct: 130, maxMeasureCh: 56),
            TypeScaleEntry(role: "Body", family: sansFont, sizePx: axis.slot == 0 ? 13 : 14, weight: 400, lineHeightPct: axis.slot == 1 ? 160 : 148, maxMeasureCh: 68),
            TypeScaleEntry(role: "Metric", family: monoFont, sizePx: 22, weight: 600, lineHeightPct: 115, tabularNums: true),
            TypeScaleEntry(role: "Code", family: monoFont, sizePx: 12, weight: 400, lineHeightPct: 145, tabularNums: true)
        ]

        // Strip inherited color tokens so stale base primitives (e.g. palette.forge.600) never leak into new directions
        ds.tokens.removeAll { tok in
            tok.dtcgType == "color" || tok.name.hasPrefix("palette.") || tok.name.hasPrefix("color.")
        }
        ds.darkTokenOverrides = [:]
        ds.lightTokenOverrides = twins.light

        // Put canonical semantic colors first so preview swatch strips accurately reflect each direction
        let leadingKeys = ["color.canvas", "color.surface", "color.elevated", "color.accent", "color.text.primary"]
        let remainingKeys = twins.dark.keys.filter { !leadingKeys.contains($0) }.sorted()
        var derivedTokens: [DesignToken] = []
        for key in leadingKeys + remainingKeys {
            guard let darkHex = twins.dark[key] else { continue }
            derivedTokens.append(DesignToken(tier: .semantic, name: key, dtcgType: "color", value: darkHex, cssVar: "--\(key.replacingOccurrences(of: ".", with: "-"))", group: "semantic"))
            ds.darkTokenOverrides[key] = darkHex
        }

        // Add fresh tonal brand ramp
        for stop in ramp {
            let name = "palette.brand.\(stop.step)"
            derivedTokens.append(DesignToken(tier: .primitive, name: name, dtcgType: "color", value: stop.hex, cssVar: "--palette-brand-\(stop.step)", group: "palette.brand"))
        }
        ds.tokens = derivedTokens + ds.tokens

        // Apply radius tokens matching this direction
        let radiusUpdates: [(String, Int)] = [
            ("radius.sm", max(0, radiusPx / 2)),
            ("radius.md", radiusPx),
            ("radius.lg", radiusPx == 0 ? 0 : radiusPx + 4),
            ("card.radius", radiusPx)
        ]
        for (name, px) in radiusUpdates {
            let tok = DesignToken(tier: name.hasPrefix("card.") ? .component : .primitive, name: name, dtcgType: "radius", value: "\(px)px", cssVar: "--\(name.replacingOccurrences(of: ".", with: "-"))", group: "radius")
            if let idx = ds.tokens.firstIndex(where: { $0.name == name }) { ds.tokens[idx] = tok }
            else { ds.tokens.append(tok) }
        }

        // Update surface elevation steps from derived twins
        let dCanvas = twins.dark["color.canvas"] ?? "#0b0d12"
        let dSurface = twins.dark["color.surface"] ?? "#131720"
        let dElevated = twins.dark["color.elevated"] ?? "#1c212e"
        let lCanvas = twins.light["color.canvas"] ?? "#f8fafc"
        let lSurface = twins.light["color.surface"] ?? "#ffffff"
        let lElevated = twins.light["color.elevated"] ?? "#f1f5f9"
        let border = twins.dark["color.border"] ?? "#272e3f"
        ds.surfaceElevation = [
            SurfaceElevationStep(id: "elevation-0", level: 0, name: "Canvas", darkHex: dCanvas, lightHex: lCanvas, borderHex: border, blurPx: 0, shadowToken: "none", usage: "Primary workspace background"),
            SurfaceElevationStep(id: "elevation-1", level: 1, name: "Surface", darkHex: dSurface, lightHex: lSurface, borderHex: border, blurPx: 0, shadowToken: "shadow.control", usage: "Panels and cards"),
            SurfaceElevationStep(id: "elevation-2", level: 2, name: "Elevated", darkHex: dElevated, lightHex: lElevated, borderHex: twins.dark["color.border.strong"] ?? border, blurPx: axis.slot == 1 ? 12 : 6, shadowToken: "shadow.card", usage: "Active rails and popovers"),
            SurfaceElevationStep(id: "elevation-3", level: 3, name: "Overlay", darkHex: dElevated, lightHex: lSurface, borderHex: twins.dark["color.border.strong"] ?? border, blurPx: 20, shadowToken: "shadow.overlay", usage: "Sheets and dialogs")
        ]
        ds.interactionStates.focusRingColor = twins.dark["color.focus.ring"] ?? brandHex

        let darkAudit = ColorScience.auditContrastMatrix(for: ds, lightMode: false)
        let lightAudit = ColorScience.auditContrastMatrix(for: ds, lightMode: true)
        let allAudits = darkAudit + lightAudit
        let minWcag = allAudits.map(\.wcagRatio).min() ?? 4.5
        let minApca = allAudits.map { abs($0.apcaLc) }.min() ?? 60.0
        let passing = allAudits.filter { $0.passesWCAG && $0.passesAPCA }.count
        let score = allAudits.isEmpty ? 100 : Int(((Double(passing) / Double(allAudits.count)) * 100.0).rounded())

        return ArtDirectionCandidate(
            id: "direction-\(axis.slot + 1)-\(PathValidator.slugify(title))",
            title: title,
            rationale: rationale,
            modelLabel: modelLabel,
            designSystem: ds,
            emblemSVG: sanitizedSVG.isEmpty ? deterministicEmblemSVG(accentHex: brandHex, surfaceHex: dSurface, motif: axis.motif) : sanitizedSVG,
            apcaMinLc: minApca,
            wcagMinRatio: minWcag,
            guardrailScore: max(0, min(100, score))
        )
    }

    private static func briefHueBias(_ lower: String) -> Double? {
        if lower.contains("warm") || lower.contains("amber") || lower.contains("coral") || lower.contains("sunset") { return 48.0 }
        if lower.contains("emerald") || lower.contains("forest") || lower.contains("botanical") || lower.contains("calm") { return 158.0 }
        if lower.contains("ocean") || lower.contains("cobalt") || lower.contains("surgical") || lower.contains("blue") { return 242.0 }
        if lower.contains("violet") || lower.contains("plum") || lower.contains("noir") { return 288.0 }
        if lower.contains("crimson") || lower.contains("signal") || lower.contains("forge") { return 26.0 }
        return nil
    }

    private static func deterministicEmblemSVG(accentHex: String, surfaceHex: String, motif: Int) -> String {
        switch motif % 3 {
        case 0:
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64">
              <rect x="4" y="4" width="56" height="56" rx="4" fill="\(surfaceHex)" stroke="\(accentHex)" stroke-width="2"/>
              <path d="M18 46L32 18L46 46" fill="none" stroke="\(accentHex)" stroke-width="3" stroke-linecap="square"/>
              <line x1="22" y1="36" x2="42" y2="36" stroke="\(accentHex)" stroke-width="2"/>
            </svg>
            """
        case 1:
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64">
              <circle cx="32" cy="32" r="28" fill="\(surfaceHex)" stroke="\(accentHex)" stroke-width="2"/>
              <circle cx="32" cy="32" r="14" fill="none" stroke="\(accentHex)" stroke-width="3"/>
              <circle cx="32" cy="32" r="4" fill="\(accentHex)"/>
            </svg>
            """
        default:
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64">
              <rect x="4" y="4" width="56" height="56" rx="12" fill="\(surfaceHex)" stroke="\(accentHex)" stroke-width="2"/>
              <polygon points="32,14 48,32 32,50 16,32" fill="none" stroke="\(accentHex)" stroke-width="3"/>
              <rect x="28" y="28" width="8" height="8" fill="\(accentHex)"/>
            </svg>
            """
        }
    }

    private static func extractJSONObject(from text: String) -> [String: Any]? {
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"),
              start < end,
              let data = String(text[start...end]).data(using: .utf8) else {
            return nil
        }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func isHex6(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.count == 7 && lower.hasPrefix("#") && lower.dropFirst().allSatisfy { $0.isHexDigit }
    }
}
