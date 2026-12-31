import Foundation

// MARK: - Multimodal Visual Critique Models

public enum CritiqueViewport: String, CaseIterable, Codable, Equatable, Sendable, Identifiable {
    case desktop1440 = "desktop_1440"
    case split820 = "split_820"
    case compact390 = "compact_390"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .desktop1440: return "1440px"
        case .split820: return "820px"
        case .compact390: return "390px"
        }
    }

    public var widthPx: Int {
        switch self {
        case .desktop1440: return 1440
        case .split820: return 820
        case .compact390: return 390
        }
    }
}

public struct DOMElementMetric: Codable, Equatable, Sendable {
    public let selector: String
    public let tag: String
    public let text: String
    public let xPct: Double
    public let yPct: Double
    public let widthPx: Double
    public let heightPx: Double
    public let colorHex: String
    public let bgHex: String
    public let fontSizePx: Double
    public let borderRadiusPx: Double
    public let isClipped: Bool
    public let role: String

    public init(
        selector: String,
        tag: String,
        text: String = "",
        xPct: Double,
        yPct: Double,
        widthPx: Double,
        heightPx: Double,
        colorHex: String = "",
        bgHex: String = "",
        fontSizePx: Double = 14,
        borderRadiusPx: Double = 0,
        isClipped: Bool = false,
        role: String = ""
    ) {
        self.selector = selector
        self.tag = tag
        self.text = text
        self.xPct = xPct
        self.yPct = yPct
        self.widthPx = widthPx
        self.heightPx = heightPx
        self.colorHex = colorHex
        self.bgHex = bgHex
        self.fontSizePx = fontSizePx
        self.borderRadiusPx = borderRadiusPx
        self.isClipped = isClipped
        self.role = role
    }
}

public struct VisualCritiqueAnnotation: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var index: Int
    public let viewport: CritiqueViewport
    public let lightMode: Bool
    public let xPct: Double
    public let yPct: Double
    public let severity: AdherenceSeverity
    public let category: String
    public let title: String
    public let detail: String
    public let cssSelector: String
    public let suggestedToken: String?
    public let suggestedFix: String

    public init(
        id: String? = nil,
        index: Int = 1,
        viewport: CritiqueViewport,
        lightMode: Bool,
        xPct: Double,
        yPct: Double,
        severity: AdherenceSeverity,
        category: String,
        title: String,
        detail: String,
        cssSelector: String,
        suggestedToken: String? = nil,
        suggestedFix: String
    ) {
        self.id = id ?? "\(viewport.rawValue):\(category):\(cssSelector):\(index)"
        self.index = index
        self.viewport = viewport
        self.lightMode = lightMode
        self.xPct = min(max(xPct, 0.0), 100.0)
        self.yPct = min(max(yPct, 0.0), 100.0)
        self.severity = severity
        self.category = category
        self.title = title
        self.detail = detail
        self.cssSelector = cssSelector
        self.suggestedToken = suggestedToken
        self.suggestedFix = suggestedFix
    }
}

public struct VisualCritiqueReport: Codable, Equatable, Sendable {
    public let repoFullName: String
    public let capturedAt: String
    public let annotations: [VisualCritiqueAnnotation]
    public let deterministicCount: Int
    public let aiModelLabel: String
    public let snapshotPaths: [String]

    public init(
        repoFullName: String,
        capturedAt: String = ISO8601DateFormatter().string(from: Date()),
        annotations: [VisualCritiqueAnnotation],
        deterministicCount: Int,
        aiModelLabel: String,
        snapshotPaths: [String] = []
    ) {
        self.repoFullName = repoFullName
        self.capturedAt = capturedAt
        self.annotations = annotations
        self.deterministicCount = deterministicCount
        self.aiModelLabel = aiModelLabel
        self.snapshotPaths = snapshotPaths
    }
}

// MARK: - Visual Critique Service

public enum VisualCritiqueService {
    private static let interactiveTags: Set<String> = ["button", "a", "input", "select", "textarea"]
    private static let interactiveRoles: Set<String> = ["button", "link", "checkbox", "switch", "tab", "menuitem", "combobox"]

    /// Deterministically inspects live DOM metrics against the active Design System and guardrails.
    public static func analyzeDeterministically(
        metrics: [DOMElementMetric],
        viewport: CritiqueViewport,
        lightMode: Bool,
        designSystem: DesignSystemModel
    ) -> [VisualCritiqueAnnotation] {
        var out: [VisualCritiqueAnnotation] = []
        let colorTokens = extractColorTokens(from: designSystem, lightMode: lightMode)
        let allowedHexes = Set(colorTokens.map(\.hex))
        let radiusValues = extractRadiusValuesPx(from: designSystem)
        let accentHex = normalizeHex(designSystem.resolvedColorHex(named: "color.accent", lightMode: lightMode, fallback: ""))
        let minDesktop = Double(designSystem.guardrails.minDesktopHitTargetPx)
        let minWcag = designSystem.guardrails.minWcagContrast
        let minApca = designSystem.guardrails.minApcaBodyLc
        let squareGeo = designSystem.prefersSquareGeometry
        var primaryCtaCount = 0
        var reportedOffSystemHexes = Set<String>()

        for m in metrics {
            let tagLower = m.tag.lowercased()
            let roleLower = m.role.lowercased()
            let isInteractive = interactiveTags.contains(tagLower)
                || interactiveRoles.contains(where: { roleLower.contains($0) })
            let fgHex = normalizeHex(m.colorHex)
            let bgHex = normalizeHex(m.bgHex)

            // 1. Clipped text
            if m.isClipped {
                out.append(VisualCritiqueAnnotation(
                    index: out.count + 1,
                    viewport: viewport,
                    lightMode: lightMode,
                    xPct: m.xPct,
                    yPct: m.yPct,
                    severity: .error,
                    category: "clipping",
                    title: "Clipped text in \(shortLabel(for: m))",
                    detail: "Element content overflows its visible box at \(viewport.label). Allow wrapping, tighten copy, or widen the container.",
                    cssSelector: m.selector,
                    suggestedToken: nil,
                    suggestedFix: "white-space: normal; overflow-wrap: anywhere;"
                ))
            }

            // 2. Contrast failure (WCAG 2.1 + APCA Lc)
            if isHex6(fgHex), isHex6(bgHex) {
                let fgRGB = PaletteRGB(hex: fgHex)
                let bgRGB = PaletteRGB(hex: bgHex)
                let wcag = PaletteRGB.wcagContrastRatio(fgRGB, bgRGB)
                let apca = ColorScience.apcaContrast(text: fgRGB, background: bgRGB)
                if wcag < minWcag || abs(apca) < minApca {
                    let fixedHex = ColorScience.suggestFixedHex(
                        foreground: fgRGB,
                        background: bgRGB,
                        minWcag: minWcag,
                        minApcaLc: minApca
                    )
                    out.append(VisualCritiqueAnnotation(
                        index: out.count + 1,
                        viewport: viewport,
                        lightMode: lightMode,
                        xPct: m.xPct,
                        yPct: m.yPct,
                        severity: .error,
                        category: "contrast",
                        title: "Low contrast (\(String(format: "%.1f", wcag)):1 · Lc \(Int(abs(apca).rounded())))",
                        detail: "\(fgHex) on \(bgHex) inside \(m.selector) falls below WCAG \(String(format: "%.1f", minWcag)):1 or APCA Lc \(Int(minApca)).",
                        cssSelector: m.selector,
                        suggestedToken: "color.text.primary",
                        suggestedFix: fixedHex
                    ))
                }
            }

            // 3. Tiny hit target on interactive controls
            if isInteractive && m.widthPx > 0 && m.heightPx > 0 && (m.widthPx < minDesktop || m.heightPx < minDesktop) {
                let minDim = Int(min(m.widthPx, m.heightPx).rounded())
                out.append(VisualCritiqueAnnotation(
                    index: out.count + 1,
                    viewport: viewport,
                    lightMode: lightMode,
                    xPct: m.xPct,
                    yPct: m.yPct,
                    severity: .warning,
                    category: "hit_target",
                    title: "Small hit target (\(minDim)px < \(Int(minDesktop))px)",
                    detail: "Interactive control \(m.selector) measures \(Int(m.widthPx))×\(Int(m.heightPx))px, below desktop minimum \(Int(minDesktop))px.",
                    cssSelector: m.selector,
                    suggestedToken: "hitTarget.desktop.min",
                    suggestedFix: "min-width: \(Int(minDesktop))px; min-height: \(Int(minDesktop))px;"
                ))
            }

            // 4. Off-system colors (skip near-identical hues and consolidate repeated hexes)
            if !allowedHexes.isEmpty {
                for (propLabel, rawHex) in [("color", fgHex), ("background-color", bgHex)] where isHex6(rawHex) {
                    guard !allowedHexes.contains(rawHex), !reportedOffSystemHexes.contains(rawHex) else { continue }
                    let nearest = nearestColorToken(to: rawHex, in: colorTokens)
                    if let nearest {
                        let dist = ColorScience.deltaE(a: OklchColor(hex: rawHex), b: nearest.rgb.toOklch())
                        // Skip perceptually indistinguishable off-system drift (OKLab JND ~0.02)
                        if dist < 0.02 {
                            continue
                        }
                    }
                    reportedOffSystemHexes.insert(rawHex)
                    out.append(VisualCritiqueAnnotation(
                        index: out.count + 1,
                        viewport: viewport,
                        lightMode: lightMode,
                        xPct: m.xPct,
                        yPct: m.yPct,
                        severity: .warning,
                        category: "off_system_color",
                        title: "Off-system \(propLabel) \(rawHex)",
                        detail: "\(rawHex) on \(m.selector) is not in \(designSystem.name)." + (nearest.map { " Nearest token: \($0.name) (\($0.hex))." } ?? ""),
                        cssSelector: m.selector,
                        suggestedToken: nearest?.name,
                        suggestedFix: nearest?.hex ?? rawHex
                    ))
                }
            }

            // 5. Off-scale / non-square radius
            if m.borderRadiusPx > 0 {
                if squareGeo {
                    out.append(VisualCritiqueAnnotation(
                        index: out.count + 1,
                        viewport: viewport,
                        lightMode: lightMode,
                        xPct: m.xPct,
                        yPct: m.yPct,
                        severity: .error,
                        category: "radius",
                        title: "Rounded corner (\(Int(m.borderRadiusPx.rounded()))px) violates square geometry",
                        detail: "\(m.selector) renders border-radius \(formatPx(m.borderRadiusPx))px in a square-geometry system.",
                        cssSelector: m.selector,
                        suggestedToken: "radius.none",
                        suggestedFix: "border-radius: 0px;"
                    ))
                } else if !radiusValues.isEmpty && m.borderRadiusPx < 999 && !radiusValues.contains(where: { abs($0 - m.borderRadiusPx) < 0.5 }) {
                    let nearest = radiusValues.min { abs($0 - m.borderRadiusPx) < abs($1 - m.borderRadiusPx) } ?? 0
                    out.append(VisualCritiqueAnnotation(
                        index: out.count + 1,
                        viewport: viewport,
                        lightMode: lightMode,
                        xPct: m.xPct,
                        yPct: m.yPct,
                        severity: .warning,
                        category: "radius",
                        title: "Off-scale radius \(formatPx(m.borderRadiusPx))px",
                        detail: "\(m.selector) uses \(formatPx(m.borderRadiusPx))px border-radius; nearest system step is \(formatPx(nearest))px.",
                        cssSelector: m.selector,
                        suggestedToken: nil,
                        suggestedFix: "border-radius: \(formatPx(nearest))px;"
                    ))
                }
            }

            // 6. Duplicate solid primary CTAs
            if designSystem.guardrails.singlePrimaryCtaPerSurface && isInteractive {
                let selectorLower = m.selector.lowercased()
                let looksPrimary = roleLower.contains("primary")
                    || selectorLower.contains("primary")
                    || (isHex6(accentHex) && bgHex == accentHex)
                if looksPrimary {
                    primaryCtaCount += 1
                    if primaryCtaCount > 1 {
                        out.append(VisualCritiqueAnnotation(
                            index: out.count + 1,
                            viewport: viewport,
                            lightMode: lightMode,
                            xPct: m.xPct,
                            yPct: m.yPct,
                            severity: .warning,
                            category: "primary_cta",
                            title: "Multiple primary CTAs on surface",
                            detail: "\(m.selector) competes with an earlier solid primary action. Demote secondary actions to outline or ghost style.",
                            cssSelector: m.selector,
                            suggestedToken: "color.surface",
                            suggestedFix: "background-color: transparent; border: 1px solid currentColor;"
                        ))
                    }
                }
            }
        }

        return reindex(out)
    }

    /// Runs deterministic critique and optionally merges validated, deduplicated AI critique via `ui_design_eye`.
    public static func runCritique(
        repoFullName: String,
        metrics: [DOMElementMetric],
        viewport: CritiqueViewport,
        lightMode: Bool,
        designSystem: DesignSystemModel,
        snapshotPaths: [String] = [],
        assistantEngine: (any AssistantServing)? = nil,
        routes: [CapabilityRoute] = [],
        providerGroups: [DetectedProviderGroup] = [],
        selectedModelID: String = ""
    ) async -> VisualCritiqueReport {
        var annotations = analyzeDeterministically(
            metrics: metrics,
            viewport: viewport,
            lightMode: lightMode,
            designSystem: designSystem
        )
        let deterministicCount = annotations.count
        var aiModelLabel = "Deterministic only"

        if let assistantEngine {
            let target = CapabilityDispatchResolver.resolveTarget(
                for: .uiDesignEye,
                routes: routes,
                providerGroups: providerGroups,
                selectedModelID: selectedModelID
            )
            if !target.modelID.isEmpty || !providerGroups.isEmpty {
                let prompt = buildCritiquePrompt(
                    metrics: metrics,
                    deterministic: annotations,
                    viewport: viewport,
                    lightMode: lightMode,
                    designSystem: designSystem
                )
                let ctx = AssistantContext(
                    screen: .appDesigner,
                    executionMode: .autoParallel,
                    palette: ThemePalette.resolve(ThemePaletteID(rawValue: designSystem.defaultTheme) ?? .ferro),
                    designSystem: designSystem,
                    designSystemSectionTitle: "Visual Critique",
                    designSystemLightMode: lightMode,
                    driftFindings: annotations.map { "[\($0.category)] \($0.cssSelector): \($0.title)" },
                    routes: routes,
                    routedSpecialty: .uiDesignEye
                )
                let result = await assistantEngine.respond(
                    prompt: prompt,
                    modelID: target.modelID,
                    modelLabel: target.modelLabel,
                    context: ctx
                )
                switch result {
                case .success(let reply):
                    let parsed = parseAIAnnotations(
                        from: reply.text,
                        viewport: viewport,
                        lightMode: lightMode
                    )
                    var existingKeys = Set(annotations.map { dedupeKey(selector: $0.cssSelector, category: $0.category) })
                    for item in parsed {
                        let key = dedupeKey(selector: item.cssSelector, category: item.category)
                        if !existingKeys.contains(key) {
                            existingKeys.insert(key)
                            annotations.append(item)
                        }
                    }
                    aiModelLabel = "Deterministic + \(reply.modelLabel)"
                case .failure:
                    aiModelLabel = "Deterministic only (AI unavailable)"
                }
            } else {
                aiModelLabel = "Deterministic only (no harness)"
            }
        }

        return VisualCritiqueReport(
            repoFullName: repoFullName,
            annotations: reindex(annotations),
            deterministicCount: deterministicCount,
            aiModelLabel: aiModelLabel,
            snapshotPaths: snapshotPaths
        )
    }

    /// Generates a targeted, previewable `RepoDriftPatch` syncing tokens and applying critique fixes to local repo files.
    public static func buildCritiqueFixPatch(
        report: VisualCritiqueReport,
        repo: LinkedRepo,
        designSystem: DesignSystemModel
    ) -> RepoDriftPatch {
        var fileReplacements: [String: String] = [:]
        var patchedFiles: [String] = []
        var diffSections: [String] = []

        let expectedTokens = repo.syncPath.isEmpty
            ? designSystem.exportTarget(repo.platformTarget)
            : designSystem.expectedTokenFileContent(platformTarget: repo.platformTarget, syncPath: repo.syncPath)

        guard let localPath = repo.localPath, !localPath.isEmpty else {
            return RepoDriftPatch(
                repoFullName: repo.fullName,
                syncPath: repo.syncPath,
                patchedFiles: [],
                violationCount: report.annotations.count,
                diffPreview: "",
                fileReplacements: [:]
            )
        }

        let repoRoot = URL(fileURLWithPath: localPath, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL

        // 1. Sync generated token file if drifted or missing
        if !repo.syncPath.isEmpty {
            let syncURL = repoRoot.appendingPathComponent(repo.syncPath)
            if PathValidator.isContained(child: syncURL, within: repoRoot) {
                let existing = (try? String(contentsOf: syncURL, encoding: .utf8)) ?? ""
                if existing != expectedTokens {
                    fileReplacements[repo.syncPath] = expectedTokens
                    patchedFiles.append(repo.syncPath)
                    diffSections.append(unifiedDiff(path: repo.syncPath, old: existing, new: expectedTokens))
                }
            }
        }

        // 2. Replace offending literal hex values referenced by contrast / off-system color annotations
        var hexReplacements: [(old: String, new: String)] = []
        for ann in report.annotations {
            let fixHex = normalizeHex(ann.suggestedFix)
            guard isHex6(fixHex) else { continue }
            for raw in extractHexLiterals(in: ann.detail + " " + ann.title) {
                let norm = normalizeHex(raw)
                if isHex6(norm), norm != fixHex, !hexReplacements.contains(where: { $0.old == norm }) {
                    hexReplacements.append((old: norm, new: fixHex))
                }
            }
        }

        if !hexReplacements.isEmpty {
            let fm = FileManager.default
            let styleExtensions: Set<String> = ["css", "scss", "html", "tsx", "jsx", "swift"]
            let excluded: Set<String> = [".git", "node_modules", ".build", "target", "dist", "DerivedData"]
            let rootPrefix = repoRoot.path.hasSuffix("/") ? repoRoot.path : repoRoot.path + "/"

            if let enumerator = fm.enumerator(
                at: repoRoot,
                includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
                options: [.skipsPackageDescendants]
            ) {
                for case let url as URL in enumerator {
                    let vals = try? url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
                    if vals?.isDirectory == true {
                        if excluded.contains(url.lastPathComponent) { enumerator.skipDescendants() }
                        continue
                    }
                    guard vals?.isRegularFile == true else { continue }
                    let resolved = url.resolvingSymlinksInPath().standardizedFileURL
                    guard PathValidator.isContained(child: resolved, within: repoRoot) else { continue }
                    let relPath = String(resolved.path.dropFirst(rootPrefix.count))
                    guard relPath != repo.syncPath else { continue }
                    guard styleExtensions.contains(resolved.pathExtension.lowercased()) else { continue }
                    guard let original = try? String(contentsOf: resolved, encoding: .utf8) else { continue }

                    var updated = original
                    for pair in hexReplacements {
                        updated = updated.replacingOccurrences(of: pair.old, with: pair.new, options: [.caseInsensitive])
                    }
                    if updated != original {
                        fileReplacements[relPath] = updated
                        if !patchedFiles.contains(relPath) { patchedFiles.append(relPath) }
                        diffSections.append(unifiedDiff(path: relPath, old: original, new: updated))
                    }
                }
            }
        }

        return RepoDriftPatch(
            repoFullName: repo.fullName,
            syncPath: repo.syncPath,
            patchedFiles: patchedFiles.sorted(),
            violationCount: report.annotations.count,
            diffPreview: diffSections.joined(separator: "\n\n"),
            fileReplacements: fileReplacements
        )
    }

    // MARK: - Helpers

    private struct ColorEntry { let name: String; let hex: String; let rgb: PaletteRGB }

    private static func extractColorTokens(from ds: DesignSystemModel, lightMode: Bool) -> [ColorEntry] {
        var out: [ColorEntry] = []
        var seen = Set<String>()
        for tok in ds.tokens {
            let resolved = ds.resolvedColorHex(named: tok.name, lightMode: lightMode, fallback: "")
            let norm = normalizeHex(resolved)
            guard isHex6(norm), !seen.contains("\(tok.name)|\(norm)") else { continue }
            seen.insert("\(tok.name)|\(norm)")
            out.append(ColorEntry(name: tok.name, hex: norm, rgb: PaletteRGB(hex: norm)))
        }
        return out
    }

    private static func extractRadiusValuesPx(from ds: DesignSystemModel) -> [Double] {
        var vals: [Double] = []
        for tok in ds.tokens where tok.dtcgType == "radius" || tok.name.lowercased().contains("radius") {
            let raw = ds.resolvedTokenValue(named: tok.name, lightMode: false, fallback: tok.value)
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if raw == "0" || raw == "0px" || raw == "none" {
                vals.append(0)
            } else if raw.hasSuffix("px"), let n = Double(raw.dropLast(2).trimmingCharacters(in: .whitespaces)) {
                vals.append(n)
            } else if raw.hasSuffix("rem"), let n = Double(raw.dropLast(3).trimmingCharacters(in: .whitespaces)) {
                vals.append(n * 16.0)
            }
        }
        return vals
    }

    private static func nearestColorToken(to hex: String, in tokens: [ColorEntry]) -> ColorEntry? {
        guard !tokens.isEmpty else { return nil }
        let target = OklchColor(hex: hex)
        return tokens.min { ColorScience.deltaE(a: target, b: $0.rgb.toOklch()) < ColorScience.deltaE(a: target, b: $1.rgb.toOklch()) }
    }

    private static func normalizeHex(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard lower.hasPrefix("#") else { return "" }
        let body = String(lower.dropFirst())
        if body.count == 3 {
            return "#" + body.map { "\($0)\($0)" }.joined()
        }
        return body.count == 6 ? "#\(body)" : ""
    }

    private static func isHex6(_ hex: String) -> Bool {
        hex.count == 7 && hex.hasPrefix("#") && hex.dropFirst().allSatisfy { $0.isHexDigit }
    }

    private static let hexLiteralRegex = try! NSRegularExpression(pattern: #"#[0-9a-fA-F]{6}\b"#)

    private static func extractHexLiterals(in text: String) -> [String] {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return hexLiteralRegex.matches(in: text, range: range).compactMap { m in
            Range(m.range, in: text).map { String(text[$0]) }
        }
    }

    private static func shortLabel(for metric: DOMElementMetric) -> String {
        let t = metric.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return "\"\(t.prefix(24))\"" }
        return metric.selector
    }

    private static func formatPx(_ val: Double) -> String {
        val.rounded() == val ? String(Int(val)) : String(format: "%.1f", val)
    }

    private static func dedupeKey(selector: String, category: String) -> String {
        "\(selector.lowercased().trimmingCharacters(in: .whitespaces))|\(category.lowercased().trimmingCharacters(in: .whitespaces))"
    }

    private static func reindex(_ list: [VisualCritiqueAnnotation]) -> [VisualCritiqueAnnotation] {
        list.enumerated().map { offset, item in
            VisualCritiqueAnnotation(
                id: "\(item.viewport.rawValue):\(item.category):\(item.cssSelector):\(offset + 1)",
                index: offset + 1,
                viewport: item.viewport,
                lightMode: item.lightMode,
                xPct: item.xPct,
                yPct: item.yPct,
                severity: item.severity,
                category: item.category,
                title: item.title,
                detail: item.detail,
                cssSelector: item.cssSelector,
                suggestedToken: item.suggestedToken,
                suggestedFix: item.suggestedFix
            )
        }
    }

    private static func buildCritiquePrompt(
        metrics: [DOMElementMetric],
        deterministic: [VisualCritiqueAnnotation],
        viewport: CritiqueViewport,
        lightMode: Bool,
        designSystem: DesignSystemModel
    ) -> String {
        let sample = metrics.prefix(24).map {
            "- \($0.selector) (\($0.tag)) rect=(\(Int($0.xPct))%,\(Int($0.yPct))%) size=\(Int($0.widthPx))x\(Int($0.heightPx)) fg=\($0.colorHex) bg=\($0.bgHex) radius=\(Int($0.borderRadiusPx)) clipped=\($0.isClipped)"
        }.joined(separator: "\n")
        return """
        Return ONLY a JSON array of additional UX/hierarchy critique items (do not repeat existing findings) for \(designSystem.name) at \(viewport.label) (\(lightMode ? "light" : "dark") mode).
        Each item: {"cssSelector":"...","category":"hierarchy|spacing|polish","severity":"warning|info|error","title":"...","detail":"...","xPct":0-100,"yPct":0-100,"suggestedToken":null,"suggestedFix":"..."}
        Existing deterministic findings: \(deterministic.count)
        DOM snapshot:
        \(sample)
        """
    }

    private static func parseAIAnnotations(
        from raw: String,
        viewport: CritiqueViewport,
        lightMode: Bool
    ) -> [VisualCritiqueAnnotation] {
        guard let start = raw.firstIndex(of: "["),
              let end = raw.lastIndex(of: "]"),
              start < end else { return [] }
        let jsonSlice = String(raw[start...end])
        guard let data = jsonSlice.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }

        var parsed: [VisualCritiqueAnnotation] = []
        for obj in array {
            guard let selector = obj["cssSelector"] as? String, !selector.isEmpty,
                  let title = obj["title"] as? String, !title.isEmpty else { continue }
            let category = (obj["category"] as? String) ?? "polish"
            let severityRaw = ((obj["severity"] as? String) ?? "info").lowercased()
            let severity = AdherenceSeverity(rawValue: severityRaw) ?? .info
            let xPct = (obj["xPct"] as? Double) ?? Double(obj["xPct"] as? Int ?? 50)
            let yPct = (obj["yPct"] as? Double) ?? Double(obj["yPct"] as? Int ?? 50)
            let detail = (obj["detail"] as? String) ?? title
            let suggestedToken = obj["suggestedToken"] as? String
            let suggestedFix = (obj["suggestedFix"] as? String) ?? ""

            parsed.append(VisualCritiqueAnnotation(
                index: parsed.count + 1,
                viewport: viewport,
                lightMode: lightMode,
                xPct: xPct,
                yPct: yPct,
                severity: severity,
                category: category,
                title: title,
                detail: detail,
                cssSelector: selector,
                suggestedToken: suggestedToken,
                suggestedFix: suggestedFix
            ))
        }
        return parsed
    }

    private static func unifiedDiff(path: String, old: String, new: String) -> String {
        let oldLines = old.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let newLines = new.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var out: [String] = ["--- a/\(path)", "+++ b/\(path)"]
        let diff = newLines.difference(from: oldLines)
        var changes: [String] = []
        for change in diff {
            switch change {
            case .remove(_, let element, _):
                changes.append("-\(element)")
            case .insert(_, let element, _):
                changes.append("+\(element)")
            }
        }
        if !changes.isEmpty {
            out.append("@@ -1,\(oldLines.count) +1,\(newLines.count) @@")
            out.append(contentsOf: changes.prefix(120))
            if changes.count > 120 {
                out.append("... (\(changes.count - 120) more changed lines)")
            }
        }
        return out.joined(separator: "\n")
    }
}
