import Foundation

// MARK: - #5 Iconography Specification & Conformance

public struct IconographySpec: Codable, Equatable, Sendable {
    public var strokeWidthPx: Double
    public var lineCap: String
    public var lineJoin: String
    public var gridSizesPx: [Int]
    public var opticalPaddingPx: Double
    public var cornerRadiusPx: Double

    public init(
        strokeWidthPx: Double = 1.5,
        lineCap: String = "round",
        lineJoin: String = "round",
        gridSizesPx: [Int] = [12, 16, 20, 24],
        opticalPaddingPx: Double = 2.0,
        cornerRadiusPx: Double = 1.5
    ) {
        self.strokeWidthPx = strokeWidthPx
        self.lineCap = lineCap
        self.lineJoin = lineJoin
        self.gridSizesPx = gridSizesPx
        self.opticalPaddingPx = opticalPaddingPx
        self.cornerRadiusPx = cornerRadiusPx
    }

    public static let defaults = IconographySpec()
}

public struct IconographyIssue: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let severity: AdherenceSeverity
    public let rule: String
    public let message: String

    public init(id: String? = nil, severity: AdherenceSeverity, rule: String, message: String) {
        self.id = id ?? "\(rule):\(message.prefix(24))"
        self.severity = severity
        self.rule = rule
        self.message = message
    }
}

public struct IconographyAuditReport: Codable, Equatable, Sendable {
    public let isPassing: Bool
    public let issues: [IconographyIssue]
    public let detectedStrokeWidth: Double?
    public let detectedViewBox: String?
    public let offPaletteHexes: [String]

    public init(
        isPassing: Bool,
        issues: [IconographyIssue],
        detectedStrokeWidth: Double?,
        detectedViewBox: String?,
        offPaletteHexes: [String]
    ) {
        self.isPassing = isPassing
        self.issues = issues
        self.detectedStrokeWidth = detectedStrokeWidth
        self.detectedViewBox = detectedViewBox
        self.offPaletteHexes = offPaletteHexes
    }
}

public enum IconographyConformanceService {
    private static let viewBoxRegex = try! NSRegularExpression(pattern: #"viewBox\s*=\s*["']([^"']+)["']"#, options: [.caseInsensitive])
    private static let strokeWidthRegex = try! NSRegularExpression(pattern: #"stroke-width\s*=\s*["']?([0-9]+(?:\.[0-9]+)?)["']?"#, options: [.caseInsensitive])
    private static let hexRegex = try! NSRegularExpression(pattern: #"#[0-9a-fA-F]{6}\b|#[0-9a-fA-F]{3}\b"#)
    private static let unsafeEventRegex = try! NSRegularExpression(pattern: #"\bon[a-z]+\s*="#, options: [.caseInsensitive])

    public static func auditSVG(
        _ svg: String,
        spec: IconographySpec,
        allowedPaletteHexes: [String]
    ) -> IconographyAuditReport {
        var issues: [IconographyIssue] = []
        let nsRange = NSRange(svg.startIndex..<svg.endIndex, in: svg)
        let lower = svg.lowercased()

        // 1. Unsafe script / event markup
        if lower.contains("<script") || lower.contains("javascript:") || unsafeEventRegex.firstMatch(in: svg, range: nsRange) != nil {
            issues.append(IconographyIssue(
                severity: .error,
                rule: "unsafe_markup",
                message: "SVG contains forbidden active markup (<script>, javascript:, or inline event handler)."
            ))
        }

        // 2. ViewBox grid check
        var detectedViewBox: String? = nil
        if let m = viewBoxRegex.firstMatch(in: svg, range: nsRange),
           let r = Range(m.range(at: 1), in: svg) {
            let vb = String(svg[r]).trimmingCharacters(in: .whitespaces)
            detectedViewBox = vb
            let parts = vb.split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Double($0) }
            if parts.count == 4 {
                let w = Int(parts[2].rounded())
                let h = Int(parts[3].rounded())
                if w != h || (!spec.gridSizesPx.isEmpty && !spec.gridSizesPx.contains(w)) {
                    let allowedList = spec.gridSizesPx.map { "\($0)" }.joined(separator: ", ")
                    issues.append(IconographyIssue(
                        severity: .warning,
                        rule: "grid_size",
                        message: "viewBox \(w)×\(h) does not match configured icon grid (\(allowedList)px)."
                    ))
                }
            }
        } else {
            issues.append(IconographyIssue(
                severity: .warning,
                rule: "missing_viewbox",
                message: "SVG is missing an explicit viewBox attribute."
            ))
        }

        // 3. Stroke width check
        var detectedStrokeWidth: Double? = nil
        for m in strokeWidthRegex.matches(in: svg, range: nsRange) {
            if let r = Range(m.range(at: 1), in: svg), let val = Double(svg[r]) {
                detectedStrokeWidth = detectedStrokeWidth ?? val
                if abs(val - spec.strokeWidthPx) > 0.25 {
                    issues.append(IconographyIssue(
                        severity: .warning,
                        rule: "stroke_width",
                        message: "Detected stroke-width \(formatNum(val))px deviates from target \(formatNum(spec.strokeWidthPx))px."
                    ))
                    break
                }
            }
        }

        // 4. Allowed palette check
        var offPaletteHexes: [String] = []
        let allowedNorm = Set(allowedPaletteHexes.map { normalizeHex($0) })
        if !allowedNorm.isEmpty {
            var seen = Set<String>()
            for m in hexRegex.matches(in: svg, range: nsRange) {
                guard let r = Range(m.range, in: svg) else { continue }
                let norm = normalizeHex(String(svg[r]))
                if norm.count == 7 && !allowedNorm.contains(norm) && seen.insert(norm).inserted {
                    offPaletteHexes.append(norm)
                }
            }
            if !offPaletteHexes.isEmpty {
                issues.append(IconographyIssue(
                    severity: .warning,
                    rule: "off_palette_color",
                    message: "Off-palette SVG color(s): \(offPaletteHexes.joined(separator: ", "))."
                ))
            }
        }

        return IconographyAuditReport(
            isPassing: issues.isEmpty,
            issues: issues,
            detectedStrokeWidth: detectedStrokeWidth,
            detectedViewBox: detectedViewBox,
            offPaletteHexes: offPaletteHexes
        )
    }

    private static func normalizeHex(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard lower.hasPrefix("#") else { return lower }
        let body = String(lower.dropFirst())
        if body.count == 3 { return "#" + body.map { "\($0)\($0)" }.joined() }
        return "#\(body)"
    }

    private static func formatNum(_ v: Double) -> String {
        v.rounded() == v ? String(Int(v)) : String(format: "%.1f", v)
    }
}

// MARK: - #7 Motion Studio Specifications & Spring Sampler

public struct SpringSamplePoint: Identifiable, Codable, Equatable, Sendable {
    public let id: Int
    public let time: Double
    public let value: Double

    public init(id: Int, time: Double, value: Double) {
        self.id = id
        self.time = time
        self.value = value
    }
}

public struct SpringRecipe: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var stiffness: Double
    public var damping: Double
    public var mass: Double
    public var usage: String

    public init(id: String, name: String, stiffness: Double, damping: Double, mass: Double = 1.0, usage: String = "") {
        self.id = id
        self.name = name
        self.stiffness = stiffness
        self.damping = damping
        self.mass = mass
        self.usage = usage
    }

    public static let defaults: [SpringRecipe] = [
        SpringRecipe(id: "snappy", name: "Snappy", stiffness: 380, damping: 32, mass: 1.0, usage: "Toggles, chips, and segmented controls"),
        SpringRecipe(id: "smooth", name: "Smooth", stiffness: 260, damping: 28, mass: 1.0, usage: "Panels, drawers, and sheet transitions"),
        SpringRecipe(id: "tactile", name: "Tactile", stiffness: 420, damping: 22, mass: 1.0, usage: "Drag settle and subtle emphasis cues")
    ]
}

public struct ChoreographyRecipe: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var staggerMs: Int
    public var enterDurationMs: Int
    public var exitDurationMs: Int
    public var easingToken: String

    public init(id: String, name: String, staggerMs: Int, enterDurationMs: Int, exitDurationMs: Int, easingToken: String) {
        self.id = id
        self.name = name
        self.staggerMs = staggerMs
        self.enterDurationMs = enterDurationMs
        self.exitDurationMs = exitDurationMs
        self.easingToken = easingToken
    }

    public static let defaults: [ChoreographyRecipe] = [
        ChoreographyRecipe(id: "list-enter", name: "List Entrance", staggerMs: 30, enterDurationMs: 180, exitDurationMs: 110, easingToken: "ease.out"),
        ChoreographyRecipe(id: "overlay-sheet", name: "Overlay Sheet", staggerMs: 0, enterDurationMs: 220, exitDurationMs: 140, easingToken: "ease.standard")
    ]
}

public struct ReducedMotionPolicy: Codable, Equatable, Sendable {
    public var strategy: String
    public var maxDurationMs: Int
    public var disableParallax: Bool
    public var disableScale: Bool

    public init(
        strategy: String = "opacity-fade",
        maxDurationMs: Int = 120,
        disableParallax: Bool = true,
        disableScale: Bool = true
    ) {
        self.strategy = strategy
        self.maxDurationMs = maxDurationMs
        self.disableParallax = disableParallax
        self.disableScale = disableScale
    }

    public static let defaults = ReducedMotionPolicy()
}

public struct MotionStudioSpec: Codable, Equatable, Sendable {
    public var springs: [SpringRecipe]
    public var choreographies: [ChoreographyRecipe]
    public var reducedMotion: ReducedMotionPolicy

    public init(
        springs: [SpringRecipe] = SpringRecipe.defaults,
        choreographies: [ChoreographyRecipe] = ChoreographyRecipe.defaults,
        reducedMotion: ReducedMotionPolicy = .defaults
    ) {
        self.springs = springs
        self.choreographies = choreographies
        self.reducedMotion = reducedMotion
    }

    public static let defaults = MotionStudioSpec()
}

public enum MotionStudioService {
    /// Integrates a damped harmonic oscillator from 0 -> 1 over ~1.0s returning `steps` sample points.
    public static func sampleSpring(
        stiffness: Double,
        damping: Double,
        mass: Double = 1.0,
        steps: Int = 40
    ) -> [SpringSamplePoint] {
        let count = max(2, steps)
        let k = max(stiffness, 1.0)
        let c = max(damping, 0.0)
        let m = max(mass, 0.05)

        let totalTime = 1.0
        let subSteps = 200
        let dt = totalTime / Double(subSteps)
        var x = 0.0
        var v = 0.0
        var dense: [(t: Double, x: Double)] = [(0.0, 0.0)]

        // Semi-implicit Euler integration (stable for interactive UI springs)
        for s in 1...subSteps {
            let force = k * (1.0 - x) - c * v
            let accel = force / m
            v += accel * dt
            x += v * dt
            dense.append((Double(s) * dt, x))
        }

        return (0..<count).map { idx in
            let frac = Double(idx) / Double(count - 1)
            let dIdx = min(dense.count - 1, Int((frac * Double(dense.count - 1)).rounded()))
            return SpringSamplePoint(id: idx, time: dense[dIdx].t, value: dense[dIdx].x)
        }
    }
}

// MARK: - #8 DataViz Palettes & Colorblindness Simulation

public enum ColorblindnessMode: String, CaseIterable, Codable, Equatable, Sendable, Identifiable {
    case normal
    case deuteranopia
    case protanopia
    case tritanopia

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .normal: return "Normal"
        case .deuteranopia: return "Deuteranopia"
        case .protanopia: return "Protanopia"
        case .tritanopia: return "Tritanopia"
        }
    }
}

public struct DataVizSpec: Codable, Equatable, Sendable {
    public var categoricalHexes: [String]
    public var sequentialHexes: [String]
    public var divergingHexes: [String]
    public var axisOpacity: Double
    public var gridlineOpacity: Double
    public var useTabularNums: Bool

    public init(
        categoricalHexes: [String],
        sequentialHexes: [String],
        divergingHexes: [String],
        axisOpacity: Double = 0.35,
        gridlineOpacity: Double = 0.14,
        useTabularNums: Bool = true
    ) {
        self.categoricalHexes = categoricalHexes
        self.sequentialHexes = sequentialHexes
        self.divergingHexes = divergingHexes
        self.axisOpacity = axisOpacity
        self.gridlineOpacity = gridlineOpacity
        self.useTabularNums = useTabularNums
    }

    public static let defaults: DataVizSpec = DataVizService.generatePalettes(brandHex: "#38bdf8", isDark: true)
}

public enum DataVizService {
    /// Generates 8 OKLCH-spaced categorical hues, a 5-step sequential ramp, and a 5-step diverging ramp.
    public static func generatePalettes(brandHex: String, isDark: Bool = true) -> DataVizSpec {
        let seed = OklchColor(hex: brandHex)
        let baseL = isDark ? 0.70 : 0.52
        let baseC = max(min(seed.c, 0.18), 0.12)

        // 8 evenly distributed OKLCH hues anchored at brand hue
        let categorical = (0..<8).map { i -> String in
            let hue = (seed.h + Double(i) * 45.0).truncatingRemainder(dividingBy: 360.0)
            let lumJitter = (i % 2 == 0) ? 0.0 : (isDark ? -0.06 : 0.06)
            return OklchColor(l: baseL + lumJitter, c: baseC, h: hue).hexString
        }

        // 5-step sequential lightness ramp
        let seqLs: [Double] = isDark ? [0.28, 0.42, 0.56, 0.70, 0.84] : [0.88, 0.72, 0.56, 0.42, 0.28]
        let sequential = seqLs.map { l in
            OklchColor(l: l, c: baseC * (0.45 + (1.0 - abs(l - 0.56)) * 0.55), h: seed.h).hexString
        }

        // 5-step diverging ramp (opposite pole -> neutral -> brand pole)
        let oppH = (seed.h + 180.0).truncatingRemainder(dividingBy: 360.0)
        let midHex = isDark ? OklchColor(l: 0.42, c: 0.01, h: seed.h).hexString : OklchColor(l: 0.90, c: 0.01, h: seed.h).hexString
        let diverging: [String] = [
            OklchColor(l: isDark ? 0.62 : 0.42, c: baseC, h: oppH).hexString,
            OklchColor(l: isDark ? 0.50 : 0.64, c: baseC * 0.65, h: oppH).hexString,
            midHex,
            OklchColor(l: isDark ? 0.54 : 0.62, c: baseC * 0.65, h: seed.h).hexString,
            OklchColor(l: isDark ? 0.68 : 0.44, c: baseC, h: seed.h).hexString
        ]

        return DataVizSpec(
            categoricalHexes: categorical,
            sequentialHexes: sequential,
            divergingHexes: diverging,
            axisOpacity: 0.35,
            gridlineOpacity: 0.14,
            useTabularNums: true
        )
    }

    /// Computes minimum pairwise perceptual OKLab distance across a palette under simulated vision.
    public static func minPairwiseDeltaE(hexes: [String], mode: ColorblindnessMode) -> Double {
        guard hexes.count >= 2 else { return 0.0 }
        let simmed = hexes.map { OklchColor(hex: ColorScience.simulateColorblindness($0, mode: mode)) }
        var minDist = Double.greatestFiniteMagnitude
        for i in 0..<simmed.count {
            for j in (i + 1)..<simmed.count {
                let d = ColorScience.deltaE(a: simmed[i], b: simmed[j])
                if d < minDist { minDist = d }
            }
        }
        return minDist == Double.greatestFiniteMagnitude ? 0.0 : minDist
    }
}

// MARK: - #9 Microcopy Rules & Linter

public struct MicrocopyExample: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var doText: String
    public var dontText: String
    public var context: String

    public init(id: String = UUID().uuidString, doText: String, dontText: String, context: String = "") {
        self.id = id
        self.doText = doText
        self.dontText = dontText
        self.context = context
    }
}

public struct MicrocopyErrorFormula: Codable, Equatable, Sendable {
    public var whatHappened: String
    public var why: String
    public var nextStep: String

    public init(
        whatHappened: String = "State what failed clearly in plain language.",
        why: String = "Explain the cause without raw stack traces or machine IDs.",
        nextStep: String = "Provide one concrete recovery action."
    ) {
        self.whatHappened = whatHappened
        self.why = why
        self.nextStep = nextStep
    }

    public static let defaults = MicrocopyErrorFormula()
}

public struct MicrocopyRuleSpec: Codable, Equatable, Sendable {
    public var examples: [MicrocopyExample]
    public var ctaTemplates: [String]
    public var errorFormula: MicrocopyErrorFormula
    public var forbidExclamationMarks: Bool
    public var forbidVagueCtas: [String]
    public var forbidMachineIdsInUI: Bool

    public init(
        examples: [MicrocopyExample] = [
            MicrocopyExample(id: "cta-verb", doText: "Save Bundle", dontText: "Submit", context: "Primary button"),
            MicrocopyExample(id: "error-action", doText: "Token file missing. Run Sync to regenerate it.", dontText: "Error 404!", context: "Validation notice")
        ],
        ctaTemplates: [String] = ["Save <Object>", "Create <Object>", "Sync <Target>", "Export <Format>"],
        errorFormula: MicrocopyErrorFormula = .defaults,
        forbidExclamationMarks: Bool = true,
        forbidVagueCtas: [String] = ["Click here", "Submit", "OK", "Done"],
        forbidMachineIdsInUI: Bool = true
    ) {
        self.examples = examples
        self.ctaTemplates = ctaTemplates
        self.errorFormula = errorFormula
        self.forbidExclamationMarks = forbidExclamationMarks
        self.forbidVagueCtas = forbidVagueCtas
        self.forbidMachineIdsInUI = forbidMachineIdsInUI
    }

    public static let defaults = MicrocopyRuleSpec()
}

public struct MicrocopyFinding: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let rule: String
    public let found: String
    public let message: String
    public let severity: AdherenceSeverity

    public init(id: String? = nil, rule: String, found: String, message: String, severity: AdherenceSeverity = .warning) {
        self.id = id ?? "\(rule):\(found)"
        self.rule = rule
        self.found = found
        self.message = message
        self.severity = severity
    }
}

public enum MicrocopyLinter {
    private static let sha40Regex = try! NSRegularExpression(pattern: #"\b[0-9a-f]{40}\b"#, options: [.caseInsensitive])
    private static let machineIdRegex = try! NSRegularExpression(pattern: #"\b[a-z0-9]+__[a-z0-9_]+\b"#, options: [.caseInsensitive])

    public static func lint(text: String, rules: MicrocopyRuleSpec) -> [MicrocopyFinding] {
        var findings: [MicrocopyFinding] = []
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)

        // 1. Vague CTA phrases
        let lower = trimmed.lowercased()
        for vague in rules.forbidVagueCtas {
            let vLower = vague.lowercased()
            if !vLower.isEmpty && (lower == vLower || lower.contains("\(vLower)!") || lower.hasPrefix("\(vLower) ") || lower.hasSuffix(" \(vLower)")) {
                findings.append(MicrocopyFinding(
                    rule: "vague_cta",
                    found: vague,
                    message: "Avoid vague label '\(vague)'; use a verb + concrete noun (e.g. 'Save Bundle')."
                ))
            }
        }

        // 2. Exclamation marks in UI copy
        if rules.forbidExclamationMarks && trimmed.contains("!") {
            findings.append(MicrocopyFinding(
                rule: "exclamation_mark",
                found: "!",
                message: "Avoid exclamation marks in product UI copy; keep tone calm and factual."
            ))
        }

        // 3. Raw machine IDs / 40-char SHAs leaked in UI copy
        if rules.forbidMachineIdsInUI {
            if let m = sha40Regex.firstMatch(in: trimmed, range: nsRange),
               let r = Range(m.range, in: trimmed) {
                findings.append(MicrocopyFinding(
                    rule: "machine_id",
                    found: String(trimmed[r]),
                    message: "Avoid surfacing raw 40-character commit SHAs in UI copy; use a short hash or label."
                ))
            }
            if let m = machineIdRegex.firstMatch(in: trimmed, range: nsRange),
               let r = Range(m.range, in: trimmed) {
                findings.append(MicrocopyFinding(
                    rule: "machine_id",
                    found: String(trimmed[r]),
                    message: "Avoid surfacing internal machine identifier '\(trimmed[r])' in default UI chrome."
                ))
            }
        }

        return findings
    }
}

// MARK: - #10 Page Pattern Archetypes & Token-Bound Scaffolding

public struct PagePatternSpec: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let summary: String
    public let requiredComponents: [String]
    public let layoutHint: String
    public let recommendedDensity: DensityProfile
    public var attachedReferenceIds: [String]

    public init(
        id: String,
        name: String,
        summary: String,
        requiredComponents: [String],
        layoutHint: String,
        recommendedDensity: DensityProfile,
        attachedReferenceIds: [String] = []
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.requiredComponents = requiredComponents
        self.layoutHint = layoutHint
        self.recommendedDensity = recommendedDensity
        self.attachedReferenceIds = attachedReferenceIds
    }

    public static let builtIns: [PagePatternSpec] = [
        PagePatternSpec(
            id: "master-detail-workbench",
            name: "Master-Detail Workbench",
            summary: "Docked left list rail paired with a >= 480px detail canvas and optional inspector.",
            requiredComponents: ["NavBar", "DataTable", "Panel", "Button"],
            layoutHint: "220px left rail + fluid center stage + collapsible 280px inspector",
            recommendedDensity: .compact
        ),
        PagePatternSpec(
            id: "settings-form",
            name: "Settings Form",
            summary: "Grouped persistent-label fields with honest locks and a single footer Save CTA.",
            requiredComponents: ["Field", "Toggle", "Button", "StatusBanner"],
            layoutHint: "Single-column max 68ch container with section dividers",
            recommendedDensity: .default
        ),
        PagePatternSpec(
            id: "command-palette",
            name: "Command Palette",
            summary: "Keyboard-first search bar with grouped whole-row results and inline shortcut hints.",
            requiredComponents: ["Input", "DataTable", "Badge"],
            layoutHint: "Centered 560px elevated overlay (z-index: modal)",
            recommendedDensity: .compact
        ),
        PagePatternSpec(
            id: "empty-onboarding",
            name: "Empty Onboarding",
            summary: "Clear purpose statement, concise setup cue, and one primary action.",
            requiredComponents: ["Panel", "Button", "StatusBanner"],
            layoutHint: "Centered 480px card with balanced vertical breathing room",
            recommendedDensity: .comfortable
        ),
        PagePatternSpec(
            id: "destructive-confirm",
            name: "Destructive Confirm",
            summary: "Inline consequence summary, explicit cancel action, and single danger confirm button.",
            requiredComponents: ["Panel", "Button", "StatusBanner"],
            layoutHint: "Compact 420px modal sheet with right-aligned action pair",
            recommendedDensity: .default
        ),
        PagePatternSpec(
            id: "multi-step-wizard",
            name: "Multi-Step Wizard",
            summary: "Progress header with Back disabled on Step 1 and inline reason when Next is blocked.",
            requiredComponents: ["Breadcrumbs", "Field", "Button", "StatusBanner"],
            layoutHint: "Header progress bar + scrollable step body + pinned footer",
            recommendedDensity: .default
        )
    ]
}

public struct ScaffoldPreview: Equatable, Sendable {
    public let patternId: String
    public let relativePath: String
    public let stackLabel: String
    public let content: String
    public let targetURL: URL

    public init(patternId: String, relativePath: String, stackLabel: String, content: String, targetURL: URL) {
        self.patternId = patternId
        self.relativePath = relativePath
        self.stackLabel = stackLabel
        self.content = content
        self.targetURL = targetURL
    }
}

public enum PagePatternService {
    public static func scaffold(
        pattern: PagePatternSpec,
        designSystem: DesignSystemModel,
        repoRoot: URL,
        detectedStack: DetectedRepoStack?
    ) -> Result<ScaffoldPreview, Error> {
        let resolvedRoot = repoRoot.resolvingSymlinksInPath().standardizedFileURL
        let typeName = pattern.id
            .split(separator: "-")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined() + "Page"

        let target = detectedStack?.platformTarget ?? "web-react"
        let relPath: String
        let stackLabel: String
        let code: String

        switch target {
        case "macos-swiftui":
            relPath = "Sources/Patterns/\(typeName).swift"
            stackLabel = "SwiftUI"
            code = """
            // Pattern: \(pattern.name) · Design System: \(designSystem.name) v\(designSystem.version)
            // Density: \(pattern.recommendedDensity.label) · Layout: \(pattern.layoutHint)
            import SwiftUI

            public struct \(typeName): View {
                public init() {}

                public var body: some View {
                    VStack(alignment: .leading, spacing: \(designSystem.layoutGrid.baseUnitPx * 3)) {
                        Text("\(pattern.name)")
                            .font(.headline)
                        Text("\(pattern.summary)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(\(designSystem.layoutGrid.baseUnitPx * 4))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            """
        case "ferro-ui":
            let slug = pattern.id.replacingOccurrences(of: "-", with: "_")
            relPath = "src/ui/patterns/\(slug).ferro"
            stackLabel = "Ferro"
            code = """
            // Pattern: \(pattern.name) · Design System: \(designSystem.name) v\(designSystem.version)
            namespace ui;

            pub fn render_\(slug)() -> str {
                "\(pattern.name)"
            }
            """
        default:
            relPath = "src/patterns/\(typeName).tsx"
            stackLabel = detectedStack?.displayName ?? "Web"
            code = """
            // Pattern: \(pattern.name) · Design System: \(designSystem.name) v\(designSystem.version)
            // Density: \(pattern.recommendedDensity.label) · Layout: \(pattern.layoutHint)
            import React from "react";

            export function \(typeName)() {
              return (
                <section
                  style={{
                    background: "var(--color-canvas)",
                    color: "var(--color-text-primary)",
                    padding: "var(--space-4, 16px)",
                    borderRadius: "var(--radius-md, 8px)",
                    border: "1px solid var(--color-border)",
                  }}
                >
                  <h2>\(pattern.name)</h2>
                  <p style={{ color: "var(--color-text-secondary)" }}>
                    \(pattern.summary)
                  </p>
                </section>
              );
            }
            """
        }

        let targetURL = resolvedRoot.appendingPathComponent(relPath)
        do {
            let ensured = try PathValidator.ensureContained(child: targetURL, within: resolvedRoot)
            return .success(ScaffoldPreview(
                patternId: pattern.id,
                relativePath: relPath,
                stackLabel: stackLabel,
                content: code + "\n",
                targetURL: ensured
            ))
        } catch {
            return .failure(error)
        }
    }
}
