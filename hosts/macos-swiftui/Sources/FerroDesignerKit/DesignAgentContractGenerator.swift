import Foundation

// MARK: - W3C DTCG 2025.10 Composite Export & AI Agent Design Contracts

public extension DesignSystemModel {
    /// Emits W3C DTCG 2025.10 JSON with composite shadow, border, typography, and transition tokens.
    func exportDTCG2025JSON() -> String {
        var primitive: [String: [String: String]] = [:]
        var semantic: [String: [String: String]] = [:]
        var component: [String: [String: String]] = [:]

        for tok in tokens {
            let entry = ["$type": tok.dtcgType, "$value": tok.value]
            switch tok.tier {
            case .primitive: primitive[tok.name] = entry
            case .semantic: semantic[tok.name] = entry
            case .component: component[tok.name] = entry
            }
        }

        let borderColor = resolvedColorHex(named: "color.border", lightMode: false, fallback: "#272e3f")
        let surfaceElev = surfaceElevation.last ?? SurfaceElevationStep.defaults.last!
        let primaryType = typeScale.first(where: { $0.role.lowercased() == "body" }) ?? typeScale.first ?? TypeScaleEntry(role: "Body", family: "System UI", sizePx: 14, weight: 400, lineHeightPct: 150)

        let composites: [String: Any] = [
            "shadow": [
                "$type": "shadow",
                "$value": [
                    "color": "rgba(0, 0, 0, 0.36)",
                    "offsetX": ["value": 0, "unit": "px"],
                    "offsetY": ["value": 8, "unit": "px"],
                    "blur": ["value": surfaceElev.blurPx, "unit": "px"],
                    "spread": ["value": 0, "unit": "px"]
                ]
            ],
            "border": [
                "$type": "border",
                "$value": [
                    "color": borderColor,
                    "width": ["value": 1, "unit": "px"],
                    "style": "solid"
                ]
            ],
            "typography": [
                "$type": "typography",
                "$value": [
                    "fontFamily": primaryType.family,
                    "fontSize": ["value": primaryType.sizePx, "unit": "px"],
                    "fontWeight": primaryType.weight,
                    "lineHeight": Double(primaryType.lineHeightPct) / 100.0
                ]
            ],
            "transition": [
                "$type": "transition",
                "$value": [
                    "duration": ["value": motionStudio.choreographies.first?.enterDurationMs ?? 180, "unit": "ms"],
                    "delay": ["value": 0, "unit": "ms"],
                    "timingFunction": [0.2, 0.0, 0.0, 1.0]
                ]
            ]
        ]

        let root: [String: Any] = [
            "$schema": "https://tr.designtokens.org/format/2025.10/",
            "$extensions": [
                "ferro.designer": [
                    "id": id,
                    "name": name,
                    "version": version,
                    "defaultTheme": defaultTheme,
                    "densityProfile": densityProfile.rawValue,
                    "lockSha256": computeLockSha256()
                ]
            ],
            "primitive": primitive,
            "semantic": semantic,
            "component": component,
            "composite": composites
        ]

        let data = (try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self) + "\n"
    }
}

public enum DesignAgentContractGenerator {
    /// Generates a concise, machine-readable `llms.txt` design contract for AI coding agents.
    public static func generateLLMsTxt(
        designSystem ds: DesignSystemModel,
        releaseVersion: String? = nil,
        lockSha256: String? = nil
    ) -> String {
        let ver = releaseVersion ?? ds.version
        let lock = lockSha256 ?? ds.computeLockSha256()
        let colorLines = ds.tokens
            .filter { $0.tier == .semantic && ($0.dtcgType == "color" || $0.value.hasPrefix("#")) }
            .prefix(16)
            .map { tok -> String in
                let dark = ds.resolvedColorHex(named: tok.name, lightMode: false, fallback: tok.value)
                let light = ds.resolvedColorHex(named: tok.name, lightMode: true, fallback: dark)
                return "- `\(tok.name)`: dark `\(dark)` / light `\(light)`"
            }

        var lines: [String] = [
            "# \(ds.name) v\(ver)",
            "",
            "> Design System lock: `\(lock.prefix(16))` · Default mode: `\(ds.isDefaultLight ? "light" : "dark")` · Density: `\(ds.densityProfile.rawValue)`",
            "",
            "## Files",
            "- `tokens.dtcg-2025.json`: W3C DTCG 2025.10 tokens (including composite shadow, border, typography, transition).",
            "- `DESIGN_AGENT.md`: Guardrails, voice/microcopy rules, iconography, and component contracts.",
            "",
            "## Core Semantic Tokens"
        ]
        lines.append(contentsOf: colorLines)
        lines.append(contentsOf: [
            "",
            "## Non-Negotiable Guardrails",
            "- Max badges per row: \(ds.guardrails.maxBadgesPerRow)",
            "- Single solid primary CTA per surface: \(ds.guardrails.singlePrimaryCtaPerSurface)",
            "- Min desktop hit target: \(ds.guardrails.minDesktopHitTargetPx)px (touch: \(ds.guardrails.minTouchHitTargetPx)px)",
            "- Min WCAG contrast: \(String(format: "%.1f", ds.guardrails.minWcagContrast)):1 · Min APCA body: Lc \(Int(ds.guardrails.minApcaBodyLc))",
            "- Iconography: \(ds.iconography.strokeWidthPx)px stroke, \(ds.iconography.lineCap) cap, grid \(ds.iconography.gridSizesPx.map(String.init).joined(separator: "/"))px",
            "- Reduced motion strategy: \(ds.motionStudio.reducedMotion.strategy) (max \(ds.motionStudio.reducedMotion.maxDurationMs)ms)"
        ])
        if !ds.components.isEmpty {
            lines.append("")
            lines.append("## Component Contracts")
            for comp in ds.components.prefix(24) {
                lines.append("- `\(comp.name)` (\(comp.tierLabel)) → `\(FerroUIControlMapper.controlId(for: comp))`")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Generates `DESIGN_AGENT.md` with enforceable design, motion, iconography, and microcopy rules.
    public static func generateDesignAgentMarkdown(
        designSystem ds: DesignSystemModel,
        releaseVersion: String? = nil,
        lockSha256: String? = nil
    ) -> String {
        let ver = releaseVersion ?? ds.version
        let lock = lockSha256 ?? ds.computeLockSha256()
        var lines: [String] = [
            "# DESIGN_AGENT — \(ds.name) v\(ver)",
            "",
            "Lock SHA-256: `\(lock)`",
            "Primary token spec: `tokens.dtcg-2025.json`",
            "",
            "## Guardrails",
            "- Max badges per row: **\(ds.guardrails.maxBadgesPerRow)**",
            "- Single primary CTA per surface: **\(ds.guardrails.singlePrimaryCtaPerSurface ? "Required" : "Optional")**",
            "- Minimum hit target: **\(ds.guardrails.minDesktopHitTargetPx)px** desktop / **\(ds.guardrails.minTouchHitTargetPx)px** touch",
            "- Forbid double-arrow macOS popup pickers: **\(ds.guardrails.forbidDoubleArrowPickers ? "Yes" : "No")**",
            "- Preserve technical casing on identifiers/paths: **\(ds.guardrails.preserveTechnicalCasing ? "Yes" : "No")**",
            "- Contrast floor: **WCAG >= \(String(format: "%.1f", ds.guardrails.minWcagContrast)):1** and **APCA >= Lc \(Int(ds.guardrails.minApcaBodyLc))**",
            "",
            "## Microcopy & Voice",
            "- Forbid exclamation marks: **\(ds.microcopyRules.forbidExclamationMarks ? "Yes" : "No")**",
            "- Forbidden vague CTAs: \(ds.microcopyRules.forbidVagueCtas.map { "`\($0)`" }.joined(separator: ", "))",
            "- Error formula: \(ds.microcopyRules.errorFormula.whatHappened) \(ds.microcopyRules.errorFormula.why) \(ds.microcopyRules.errorFormula.nextStep)",
            "",
            "## Iconography & Motion",
            "- Stroke width: **\(ds.iconography.strokeWidthPx)px**, lineCap: `\(ds.iconography.lineCap)`, grids: \(ds.iconography.gridSizesPx.map { "\($0)px" }.joined(separator: ", "))",
            "- Reduced motion: `\(ds.motionStudio.reducedMotion.strategy)` (max \(ds.motionStudio.reducedMotion.maxDurationMs)ms)"
        ]
        if !ds.principles.isEmpty {
            lines.append("")
            lines.append("## Principles")
            for p in ds.principles {
                lines.append("- \(p)")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
