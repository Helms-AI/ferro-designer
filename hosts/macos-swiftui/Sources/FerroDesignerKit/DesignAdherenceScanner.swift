import Foundation

// MARK: - Design System Adherence Scanner

public enum AdherenceSeverity: String, Codable, Equatable, Sendable, CaseIterable {
    case error
    case warning
    case info
}

public enum AdherenceCategory: String, Codable, Equatable, Sendable, CaseIterable {
    case hardcodedColor = "hardcoded_color"
    case offScaleSpacing = "off_scale_spacing"
    case offScaleRadius = "off_scale_radius"
    case contrastFailure = "contrast_failure"
    case tokenFileDrift = "token_file_drift"
    case guardrailViolation = "guardrail_violation"
    case microcopyViolation = "microcopy_violation"
}

public struct AdherenceViolation: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let filePath: String
    public let line: Int
    public let column: Int
    public let category: AdherenceCategory
    public let severity: AdherenceSeverity
    public let snippet: String
    public let foundValue: String
    public let suggestedToken: String?
    public let suggestedValue: String?
    public let message: String

    public var location: String { "\(filePath):\(line):\(column)" }

    public init(
        id: String? = nil,
        filePath: String,
        line: Int,
        column: Int,
        category: AdherenceCategory,
        severity: AdherenceSeverity,
        snippet: String,
        foundValue: String,
        suggestedToken: String? = nil,
        suggestedValue: String? = nil,
        message: String
    ) {
        self.id = id ?? "\(filePath):\(line):\(column):\(category.rawValue):\(foundValue)"
        self.filePath = filePath
        self.line = line
        self.column = column
        self.category = category
        self.severity = severity
        self.snippet = snippet
        self.foundValue = foundValue
        self.suggestedToken = suggestedToken
        self.suggestedValue = suggestedValue
        self.message = message
    }
}

public struct RepoAdherenceReport: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public let repoFullName: String
    public let localPath: String
    public let scannedFiles: Int
    public let violations: [AdherenceViolation]
    public let violationCount: Int
    public let baselineCount: Int
    public let delta: Int
    public let timestamp: String

    public init(
        schemaVersion: Int = 1,
        repoFullName: String,
        localPath: String,
        scannedFiles: Int,
        violations: [AdherenceViolation],
        baselineCount: Int? = nil,
        timestamp: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.schemaVersion = schemaVersion
        self.repoFullName = repoFullName
        self.localPath = localPath
        self.scannedFiles = scannedFiles
        self.violations = violations
        self.violationCount = violations.count
        let resolvedBaseline = baselineCount ?? violations.count
        self.baselineCount = resolvedBaseline
        self.delta = violations.count - resolvedBaseline
        self.timestamp = timestamp
    }
}

public enum DesignAdherenceScanner {
    public static let allowedExtensions: Set<String> = [
        "swift", "ferro", "tsx", "jsx", "ts", "css", "scss", "xaml", "html"
    ]
    public static let excludedDirectories: Set<String> = [
        ".git", "node_modules", ".build", "target", "dist", "DerivedData"
    ]
    public static let maxFileBytes: Int64 = 512 * 1024

    private struct ColorTokenEntry {
        let name: String
        let hex: String
        let rgb: PaletteRGB
    }

    private struct ScaleTokenEntry {
        let name: String
        let px: Double
        let rawValue: String
    }

    public static func scan(
        repo: LinkedRepo,
        designSystem: DesignSystemModel,
        expectedSyncedContent: String? = nil,
        previousBaseline: Int? = nil
    ) -> RepoAdherenceReport {
        guard let localPath = repo.localPath, !localPath.isEmpty else {
            return RepoAdherenceReport(
                repoFullName: repo.fullName,
                localPath: "",
                scannedFiles: 0,
                violations: [],
                baselineCount: previousBaseline ?? 0
            )
        }
        return scan(
            repoRoot: URL(fileURLWithPath: localPath, isDirectory: true),
            repoFullName: repo.fullName,
            syncPath: repo.syncPath,
            designSystem: designSystem,
            expectedSyncedContent: expectedSyncedContent,
            previousBaseline: previousBaseline
        )
    }

    public static func scan(
        repoRoot: URL,
        repoFullName: String,
        syncPath: String,
        designSystem: DesignSystemModel,
        expectedSyncedContent: String? = nil,
        previousBaseline: Int? = nil
    ) -> RepoAdherenceReport {
        let fm = FileManager.default
        let resolvedRoot = repoRoot.resolvingSymlinksInPath().standardizedFileURL
        guard fm.fileExists(atPath: resolvedRoot.path) else {
            return RepoAdherenceReport(
                repoFullName: repoFullName,
                localPath: resolvedRoot.path,
                scannedFiles: 0,
                violations: [],
                baselineCount: previousBaseline ?? 0
            )
        }

        let colorTokens = extractColorTokens(from: designSystem)
        let allowedHexes = Set(colorTokens.map(\.hex))
        let spacingScale = extractPxScale(from: designSystem, matching: { tok in
            tok.dtcgType == "spacing" || tok.name.hasPrefix("space.") || tok.name.hasPrefix("spacing.")
        })
        let radiusScale = extractPxScale(from: designSystem, matching: { tok in
            tok.dtcgType == "radius" || tok.name.lowercased().contains("radius")
        })
        let normalizedSyncPath = syncPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        var violations: [AdherenceViolation] = []
        var scannedFiles = 0

        // 1. Check generated token file drift
        if !normalizedSyncPath.isEmpty, let expected = expectedSyncedContent {
            let syncURL = resolvedRoot.appendingPathComponent(normalizedSyncPath)
            if PathValidator.isContained(child: syncURL, within: resolvedRoot) {
                if let actual = try? String(contentsOf: syncURL, encoding: .utf8) {
                    let syncExt = syncURL.pathExtension.lowercased()
                    let matchesWebCSS = (syncExt == "css" || syncExt == "scss")
                        && actual == StudioCommandExecutor.generateWebCSS(for: designSystem)
                    if actual != expected && !matchesWebCSS {
                        violations.append(AdherenceViolation(
                            filePath: normalizedSyncPath,
                            line: 1,
                            column: 1,
                            category: .tokenFileDrift,
                            severity: .warning,
                            snippet: normalizedSyncPath,
                            foundValue: "drifted",
                            suggestedToken: designSystem.id,
                            suggestedValue: nil,
                            message: "Generated token file '\(normalizedSyncPath)' differs from \(designSystem.name) v\(designSystem.version)."
                        ))
                    }
                } else if !fm.fileExists(atPath: syncURL.path) {
                    violations.append(AdherenceViolation(
                        filePath: normalizedSyncPath,
                        line: 1,
                        column: 1,
                        category: .tokenFileDrift,
                        severity: .warning,
                        snippet: normalizedSyncPath,
                        foundValue: "missing",
                        suggestedToken: designSystem.id,
                        suggestedValue: nil,
                        message: "Expected token sync file '\(normalizedSyncPath)' does not exist yet."
                    ))
                }
            }
        }

        // 2. Walk eligible source files inside repoRoot
        let rootPrefix = resolvedRoot.path.hasSuffix("/") ? resolvedRoot.path : resolvedRoot.path + "/"
        if let enumerator = fm.enumerator(
            at: resolvedRoot,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey, .isSymbolicLinkKey],
            options: [.skipsPackageDescendants]
        ) {
            for case let itemURL as URL in enumerator {
                let name = itemURL.lastPathComponent
                let vals = try? itemURL.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey, .isSymbolicLinkKey])
                if vals?.isDirectory == true {
                    if excludedDirectories.contains(name) {
                        enumerator.skipDescendants()
                    }
                    continue
                }
                guard vals?.isRegularFile == true else { continue }
                let resolvedFile = itemURL.resolvingSymlinksInPath().standardizedFileURL
                guard PathValidator.isContained(child: resolvedFile, within: resolvedRoot) else { continue }

                let relPath = String(resolvedFile.path.dropFirst(rootPrefix.count))
                if relPath.split(separator: "/").contains(where: { excludedDirectories.contains(String($0)) }) {
                    continue
                }
                if !normalizedSyncPath.isEmpty && relPath == normalizedSyncPath {
                    continue
                }
                let ext = resolvedFile.pathExtension.lowercased()
                guard allowedExtensions.contains(ext) else { continue }
                let byteSize = Int64(vals?.fileSize ?? 0)
                guard byteSize > 0 && byteSize <= maxFileBytes else { continue }
                guard let content = try? String(contentsOf: resolvedFile, encoding: .utf8) else { continue }

                scannedFiles += 1
                let fileViolations = scanFile(
                    content: content,
                    relPath: relPath,
                    ext: ext,
                    colorTokens: colorTokens,
                    allowedHexes: allowedHexes,
                    spacingScale: spacingScale,
                    radiusScale: radiusScale,
                    prefersSquareGeometry: designSystem.prefersSquareGeometry,
                    guardrails: designSystem.guardrails,
                    microcopyRules: designSystem.microcopyRules
                )
                violations.append(contentsOf: fileViolations)
            }
        }

        violations.sort {
            if $0.filePath != $1.filePath { return $0.filePath < $1.filePath }
            if $0.line != $1.line { return $0.line < $1.line }
            if $0.column != $1.column { return $0.column < $1.column }
            return $0.category.rawValue < $1.category.rawValue
        }

        return RepoAdherenceReport(
            repoFullName: repoFullName,
            localPath: resolvedRoot.path,
            scannedFiles: scannedFiles,
            violations: violations,
            baselineCount: previousBaseline
        )
    }

    // MARK: - File Scanning

    private static let hexRegex = try! NSRegularExpression(pattern: #"#[0-9a-fA-F]{6}\b|#[0-9a-fA-F]{3}\b"#)
    private static let cssSpacingRegex = try! NSRegularExpression(pattern: #"\b(?:padding|margin|gap|row-gap|column-gap)(?:-[a-z]+)?\s*:\s*([^;}{]+)"#, options: [.caseInsensitive])
    private static let pxValueRegex = try! NSRegularExpression(pattern: #"([0-9]+(?:\.[0-9]+)?)px\b"#, options: [.caseInsensitive])
    private static let swiftSpacingRegex = try! NSRegularExpression(pattern: #"(?:\.padding\(|spacing\s*:\s*)([0-9]+(?:\.[0-9]+)?)\b"#)
    private static let cssRadiusRegex = try! NSRegularExpression(pattern: #"\b(?:border-radius|border-[a-z-]+-radius)\s*:\s*([^;}{]+)"#, options: [.caseInsensitive])
    private static let swiftRadiusRegex = try! NSRegularExpression(pattern: #"\bcornerRadius\s*:\s*([0-9]+(?:\.[0-9]+)?)\b"#)
    private static let fgColorRegex = try! NSRegularExpression(pattern: #"(?:^|[;\s{])color\s*:\s*(#[0-9a-fA-F]{3,6})\b"#, options: [.caseInsensitive])
    private static let bgColorRegex = try! NSRegularExpression(pattern: #"\bbackground(?:-color)?\s*:\s*(#[0-9a-fA-F]{3,6})\b"#, options: [.caseInsensitive])
    private static let swiftPickerRegex = try! NSRegularExpression(pattern: #"\bPicker\s*\("#)
    private static let swiftPrimaryCtaRegex = try! NSRegularExpression(pattern: #"\.buttonStyle\(\s*\.borderedProminent\s*\)"#)
    private static let webPrimaryCtaRegex = try! NSRegularExpression(pattern: #"\bvariant\s*=\s*["']primary["']"#)
    private static let swiftFrameSizeRegex = try! NSRegularExpression(pattern: #"\.frame\([^)]*\b(?:width|height)\s*:\s*([0-9]+(?:\.[0-9]+)?)\b"#)
    private static let technicalUpperRegex = try! NSRegularExpression(pattern: #"\b([A-Za-z_][A-Za-z0-9_.]*(?:path|id|slug|ref|sha|flag|code|contract|url|branch|commit|token|key|version|cmd|cli|file|dir)[A-Za-z0-9_]*)\.(?:uppercased|toUpperCase)\(\)"#, options: [.caseInsensitive])
    private static let uiStringLiteralRegex = try! NSRegularExpression(pattern: #"(?:Button|Text|Label|title\s*:)\s*\(\s*"([^"\n]{2,120})""#)
    private static let webStringLiteralRegex = try! NSRegularExpression(pattern: #"(?:button|a|h1|h2|h3|label|span)[^>]*>([^<\n]{2,120})<"#)

    private static func scanFile(
        content: String,
        relPath: String,
        ext: String,
        colorTokens: [ColorTokenEntry],
        allowedHexes: Set<String>,
        spacingScale: [ScaleTokenEntry],
        radiusScale: [ScaleTokenEntry],
        prefersSquareGeometry: Bool,
        guardrails: DesignGuardrailsPolicy,
        microcopyRules: MicrocopyRuleSpec
    ) -> [AdherenceViolation] {
        var out: [AdherenceViolation] = []
        let lines = content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var primaryCtaCount = 0

        // Track fg/bg color pair inside simple CSS rule blocks for contrast checking
        var blockFG: (hex: String, line: Int, col: Int, snippet: String)? = nil
        var blockBG: (hex: String, line: Int, col: Int, snippet: String)? = nil

        func evaluateContrastPair() {
            guard let fg = blockFG, let bg = blockBG else { return }
            let ratio = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: fg.hex), PaletteRGB(hex: bg.hex))
            if ratio < 4.5 {
                let ratioStr = String(format: "%.2f", ratio)
                out.append(AdherenceViolation(
                    filePath: relPath,
                    line: fg.line,
                    column: fg.col,
                    category: .contrastFailure,
                    severity: .error,
                    snippet: fg.snippet,
                    foundValue: "\(fg.hex) on \(bg.hex)",
                    suggestedToken: "color.text.primary",
                    suggestedValue: nil,
                    message: "Contrast ratio \(ratioStr):1 (\(fg.hex) on \(bg.hex)) is below WCAG AA 4.5:1."
                ))
            }
            blockFG = nil
            blockBG = nil
        }

        let isSwift = (ext == "swift")
        let isStyleOrWeb = ["css", "scss", "html", "tsx", "jsx", "ts"].contains(ext)

        for (zeroLine, rawLine) in lines.enumerated() {
            let lineNum = zeroLine + 1
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") || trimmed.hasPrefix("/*") || trimmed.hasPrefix("*") || trimmed.hasPrefix("<!--") {
                continue
            }
            let nsRange = NSRange(rawLine.startIndex..<rawLine.endIndex, in: rawLine)
            let snippet = String(trimmed.prefix(120))

            // Track contrast pairs in CSS/HTML rules
            if isStyleOrWeb {
                if rawLine.contains("{"), rawLine.contains("}") {
                    // Single-line rule
                    blockFG = nil
                    blockBG = nil
                    if let m = fgColorRegex.firstMatch(in: rawLine, range: nsRange),
                       let r = Range(m.range(at: 1), in: rawLine) {
                        let col = rawLine.distance(from: rawLine.startIndex, to: r.lowerBound) + 1
                        blockFG = (normalizeHex(String(rawLine[r])), lineNum, col, snippet)
                    }
                    if let m = bgColorRegex.firstMatch(in: rawLine, range: nsRange),
                       let r = Range(m.range(at: 1), in: rawLine) {
                        let col = rawLine.distance(from: rawLine.startIndex, to: r.lowerBound) + 1
                        blockBG = (normalizeHex(String(rawLine[r])), lineNum, col, snippet)
                    }
                    evaluateContrastPair()
                } else {
                    if let m = fgColorRegex.firstMatch(in: rawLine, range: nsRange),
                       let r = Range(m.range(at: 1), in: rawLine) {
                        let col = rawLine.distance(from: rawLine.startIndex, to: r.lowerBound) + 1
                        blockFG = (normalizeHex(String(rawLine[r])), lineNum, col, snippet)
                    }
                    if let m = bgColorRegex.firstMatch(in: rawLine, range: nsRange),
                       let r = Range(m.range(at: 1), in: rawLine) {
                        let col = rawLine.distance(from: rawLine.startIndex, to: r.lowerBound) + 1
                        blockBG = (normalizeHex(String(rawLine[r])), lineNum, col, snippet)
                    }
                    if rawLine.contains("}") {
                        evaluateContrastPair()
                    }
                }
            }

            // Hardcoded hex colors (skip geometric CSS alpha mask declarations)
            let lowerLine = rawLine.lowercased()
            let isCSSAlphaMaskLine = lowerLine.contains("mask-image:") || lowerLine.contains("-webkit-mask-image:")
            if !isCSSAlphaMaskLine {
                for match in hexRegex.matches(in: rawLine, range: nsRange) {
                    guard let range = Range(match.range, in: rawLine) else { continue }
                    let rawHex = String(rawLine[range])
                    let norm = normalizeHex(rawHex)
                    if !allowedHexes.isEmpty && !allowedHexes.contains(norm) {
                        let col = rawLine.distance(from: rawLine.startIndex, to: range.lowerBound) + 1
                        let nearest = nearestColorToken(to: norm, in: colorTokens)
                        out.append(AdherenceViolation(
                            filePath: relPath,
                            line: lineNum,
                            column: col,
                            category: .hardcodedColor,
                            severity: .warning,
                            snippet: snippet,
                            foundValue: rawHex,
                            suggestedToken: nearest?.name,
                            suggestedValue: nearest?.hex,
                            message: nearest.map {
                                "Hardcoded color \(rawHex) not in active design system; nearest token is \($0.name) (\($0.hex))."
                            } ?? "Hardcoded color \(rawHex) not in active design system."
                        ))
                    }
                }
            }

            // Off-scale spacing (handles multi-value CSS shorthands like `padding: 9px 15px;`)
            if !spacingScale.isEmpty {
                if isSwift {
                    for match in swiftSpacingRegex.matches(in: rawLine, range: nsRange) {
                        guard let range = Range(match.range(at: 1), in: rawLine),
                              let px = Double(rawLine[range]), px > 0 else { continue }
                        let onScale = spacingScale.contains { abs($0.px - px) < 0.01 }
                        if !onScale {
                            let col = rawLine.distance(from: rawLine.startIndex, to: range.lowerBound) + 1
                            let found = String(rawLine[range])
                            let nearest = nearestPxToken(to: px, in: spacingScale)
                            out.append(AdherenceViolation(
                                filePath: relPath,
                                line: lineNum,
                                column: col,
                                category: .offScaleSpacing,
                                severity: .warning,
                                snippet: snippet,
                                foundValue: found,
                                suggestedToken: nearest?.name,
                                suggestedValue: nearest.map { formatPxNumber($0.px) },
                                message: nearest.map {
                                    "Spacing \(found) is off scale; nearest token is \($0.name) (\($0.rawValue))."
                                } ?? "Spacing \(found) is off the active design system scale."
                            ))
                        }
                    }
                } else {
                    for declMatch in cssSpacingRegex.matches(in: rawLine, range: nsRange) {
                        let valueRange = declMatch.range(at: 1)
                        for pxMatch in pxValueRegex.matches(in: rawLine, range: valueRange) {
                            guard let numRange = Range(pxMatch.range(at: 1), in: rawLine),
                                  let px = Double(rawLine[numRange]), px > 0 else { continue }
                            let onScale = spacingScale.contains { abs($0.px - px) < 0.01 }
                            if !onScale {
                                let col = rawLine.distance(from: rawLine.startIndex, to: numRange.lowerBound) + 1
                                let found = "\(rawLine[numRange])px"
                                let nearest = nearestPxToken(to: px, in: spacingScale)
                                out.append(AdherenceViolation(
                                    filePath: relPath,
                                    line: lineNum,
                                    column: col,
                                    category: .offScaleSpacing,
                                    severity: .warning,
                                    snippet: snippet,
                                    foundValue: found,
                                    suggestedToken: nearest?.name,
                                    suggestedValue: nearest?.rawValue,
                                    message: nearest.map {
                                        "Spacing \(found) is off scale; nearest token is \($0.name) (\($0.rawValue))."
                                    } ?? "Spacing \(found) is off the active design system scale."
                                ))
                            }
                        }
                    }
                }
            }

            // Off-scale radius (handles multi-value CSS shorthands & square geometry enforcement)
            if isSwift {
                for match in swiftRadiusRegex.matches(in: rawLine, range: nsRange) {
                    guard let range = Range(match.range(at: 1), in: rawLine),
                          let px = Double(rawLine[range]) else { continue }
                    let col = rawLine.distance(from: rawLine.startIndex, to: range.lowerBound) + 1
                    let found = String(rawLine[range])
                    if prefersSquareGeometry && px > 0 {
                        out.append(AdherenceViolation(
                            filePath: relPath,
                            line: lineNum,
                            column: col,
                            category: .offScaleRadius,
                            severity: .error,
                            snippet: snippet,
                            foundValue: found,
                            suggestedToken: "radius.none",
                            suggestedValue: "0",
                            message: "Non-zero radius \(found) violates square-geometry design system."
                        ))
                    } else if !radiusScale.isEmpty && px > 0 && px < 999 {
                        let onScale = radiusScale.contains { abs($0.px - px) < 0.01 }
                        if !onScale {
                            let nearest = nearestPxToken(to: px, in: radiusScale)
                            out.append(AdherenceViolation(
                                filePath: relPath,
                                line: lineNum,
                                column: col,
                                category: .offScaleRadius,
                                severity: .warning,
                                snippet: snippet,
                                foundValue: found,
                                suggestedToken: nearest?.name,
                                suggestedValue: nearest.map { formatPxNumber($0.px) },
                                message: nearest.map {
                                    "Radius \(found) is off scale; nearest token is \($0.name) (\($0.rawValue))."
                                } ?? "Radius \(found) is off the active design system scale."
                            ))
                        }
                    }
                }
            } else {
                for declMatch in cssRadiusRegex.matches(in: rawLine, range: nsRange) {
                    let valueRange = declMatch.range(at: 1)
                    for pxMatch in pxValueRegex.matches(in: rawLine, range: valueRange) {
                        guard let numRange = Range(pxMatch.range(at: 1), in: rawLine),
                              let px = Double(rawLine[numRange]) else { continue }
                        let col = rawLine.distance(from: rawLine.startIndex, to: numRange.lowerBound) + 1
                        let found = "\(rawLine[numRange])px"
                        if prefersSquareGeometry && px > 0 {
                            out.append(AdherenceViolation(
                                filePath: relPath,
                                line: lineNum,
                                column: col,
                                category: .offScaleRadius,
                                severity: .error,
                                snippet: snippet,
                                foundValue: found,
                                suggestedToken: "radius.none",
                                suggestedValue: "0px",
                                message: "Non-zero radius \(found) violates square-geometry design system."
                            ))
                        } else if !radiusScale.isEmpty && px > 0 && px < 999 {
                            let onScale = radiusScale.contains { abs($0.px - px) < 0.01 }
                            if !onScale {
                                let nearest = nearestPxToken(to: px, in: radiusScale)
                                out.append(AdherenceViolation(
                                    filePath: relPath,
                                    line: lineNum,
                                    column: col,
                                    category: .offScaleRadius,
                                    severity: .warning,
                                    snippet: snippet,
                                    foundValue: found,
                                    suggestedToken: nearest?.name,
                                    suggestedValue: nearest?.rawValue,
                                    message: nearest.map {
                                        "Radius \(found) is off scale; nearest token is \($0.name) (\($0.rawValue))."
                                    } ?? "Radius \(found) is off the active design system scale."
                                ))
                            }
                        }
                    }
                }
            }

            // Guardrails: forbid unstyled macOS Picker double-arrow popups
            if isSwift && guardrails.forbidDoubleArrowPickers,
               let match = swiftPickerRegex.firstMatch(in: rawLine, range: nsRange),
               let r = Range(match.range, in: rawLine) {
                let lookaheadEnd = min(lines.count, zeroLine + 6)
                let window = lines[zeroLine..<lookaheadEnd].joined(separator: "\n")
                let hasAllowedStyle = window.contains(".pickerStyle(.segmented)")
                    || window.contains(".pickerStyle(.radioGroup)")
                    || window.contains(".pickerStyle(.inline)")
                    || window.contains(".pickerStyle(.palette)")
                    || window.contains(".pickerStyle(SegmentedPickerStyle")
                if !hasAllowedStyle {
                    let col = rawLine.distance(from: rawLine.startIndex, to: r.lowerBound) + 1
                    out.append(AdherenceViolation(
                        filePath: relPath,
                        line: lineNum,
                        column: col,
                        category: .guardrailViolation,
                        severity: .warning,
                        snippet: snippet,
                        foundValue: "Picker(",
                        suggestedToken: "StudioMenuPicker",
                        suggestedValue: nil,
                        message: "Unstyled SwiftUI Picker renders double-arrow popup chrome; use a custom menu picker or explicit .pickerStyle(.segmented)."
                    ))
                }
            }

            // Guardrails: single solid primary CTA per surface
            if guardrails.singlePrimaryCtaPerSurface {
                let ctaRegex = isSwift ? swiftPrimaryCtaRegex : (["tsx", "jsx"].contains(ext) ? webPrimaryCtaRegex : nil)
                if let ctaRegex {
                    for match in ctaRegex.matches(in: rawLine, range: nsRange) {
                        guard let r = Range(match.range, in: rawLine) else { continue }
                        primaryCtaCount += 1
                        if primaryCtaCount > 1 {
                            let col = rawLine.distance(from: rawLine.startIndex, to: r.lowerBound) + 1
                            out.append(AdherenceViolation(
                                filePath: relPath,
                                line: lineNum,
                                column: col,
                                category: .guardrailViolation,
                                severity: .warning,
                                snippet: snippet,
                                foundValue: String(rawLine[r]),
                                suggestedToken: "secondary",
                                suggestedValue: nil,
                                message: "Multiple solid primary CTA buttons in the same view; reserve primary fill for one action per surface."
                            ))
                        }
                    }
                }
            }

            // Guardrails: minimum desktop hit target size on interactive controls
            if isSwift {
                let frameMatches = swiftFrameSizeRegex.matches(in: rawLine, range: nsRange)
                if !frameMatches.isEmpty {
                    var chainStart = zeroLine
                    var steps = 0
                    while chainStart > 0 && steps < 6 {
                        let curTrimmed = lines[chainStart].trimmingCharacters(in: .whitespaces)
                        if curTrimmed.hasPrefix(".") {
                            chainStart -= 1
                            steps += 1
                        } else {
                            break
                        }
                    }
                    let contextWindow = lines[chainStart...zeroLine].joined(separator: " ")
                    let isInteractive = contextWindow.contains("Button(")
                        || contextWindow.contains("Button {")
                        || contextWindow.contains(".onTapGesture")
                        || contextWindow.contains("Toggle(")
                    if isInteractive {
                        for match in frameMatches {
                            guard let r = Range(match.range(at: 1), in: rawLine),
                                  let px = Double(rawLine[r]),
                                  px > 0,
                                  px < Double(guardrails.minDesktopHitTargetPx) else { continue }
                            let col = rawLine.distance(from: rawLine.startIndex, to: r.lowerBound) + 1
                            out.append(AdherenceViolation(
                                filePath: relPath,
                                line: lineNum,
                                column: col,
                                category: .guardrailViolation,
                                severity: .warning,
                                snippet: snippet,
                                foundValue: "\(formatPxNumber(px))px",
                                suggestedToken: "hitTarget.desktop.min",
                                suggestedValue: "\(guardrails.minDesktopHitTargetPx)",
                                message: "Interactive hit target \(formatPxNumber(px))px is below minimum desktop target (\(guardrails.minDesktopHitTargetPx)px)."
                            ))
                            break
                        }
                    }
                }
            }

            // Guardrails: preserve technical casing on identifiers/paths/codes
            if guardrails.preserveTechnicalCasing && (isSwift || isStyleOrWeb) {
                for match in technicalUpperRegex.matches(in: rawLine, range: nsRange) {
                    guard let r = Range(match.range, in: rawLine),
                          let identRange = Range(match.range(at: 1), in: rawLine) else { continue }
                    let ident = String(rawLine[identRange])
                    let col = rawLine.distance(from: rawLine.startIndex, to: r.lowerBound) + 1
                    out.append(AdherenceViolation(
                        filePath: relPath,
                        line: lineNum,
                        column: col,
                        category: .guardrailViolation,
                        severity: .warning,
                        snippet: snippet,
                        foundValue: String(rawLine[r]),
                        suggestedToken: ident,
                        suggestedValue: ident,
                        message: "Avoid uppercasing technical identifier '\(ident)'; preserve original casing."
                    ))
                }
            }

            // Microcopy: lint visible UI labels in Swift, Ferro, TSX, and HTML
            if ["swift", "ferro", "tsx", "html"].contains(ext) {
                let copyRegex = (ext == "swift" || ext == "ferro") ? uiStringLiteralRegex : webStringLiteralRegex
                for match in copyRegex.matches(in: rawLine, range: nsRange) {
                    guard let r = Range(match.range(at: 1), in: rawLine) else { continue }
                    let text = String(rawLine[r])
                    let findings = MicrocopyLinter.lint(text: text, rules: microcopyRules)
                    let col = rawLine.distance(from: rawLine.startIndex, to: r.lowerBound) + 1
                    for f in findings {
                        out.append(AdherenceViolation(
                            filePath: relPath,
                            line: lineNum,
                            column: col,
                            category: .microcopyViolation,
                            severity: f.severity,
                            snippet: snippet,
                            foundValue: f.found,
                            suggestedToken: f.rule,
                            suggestedValue: nil,
                            message: f.message
                        ))
                    }
                }
            }
        }
        return out
    }

    // MARK: - Token Extraction Helpers

    private static func extractColorTokens(from ds: DesignSystemModel) -> [ColorTokenEntry] {
        var out: [ColorTokenEntry] = []
        var seen = Set<String>()
        for tok in ds.tokens {
            let darkVal = ds.resolvedTokenValue(named: tok.name, lightMode: false, fallback: "")
            let lightVal = ds.resolvedTokenValue(named: tok.name, lightMode: true, fallback: "")
            for candidate in [darkVal, lightVal] {
                let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.hasPrefix("#") else { continue }
                let norm = normalizeHex(trimmed)
                guard norm.count == 7 else { continue }
                let key = "\(tok.name)|\(norm)"
                if !seen.contains(key) {
                    seen.insert(key)
                    out.append(ColorTokenEntry(name: tok.name, hex: norm, rgb: PaletteRGB(hex: norm)))
                }
            }
        }
        for (name, val) in ds.lightTokenOverrides {
            let trimmed = val.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("#") else { continue }
            let norm = normalizeHex(trimmed)
            guard norm.count == 7 else { continue }
            let key = "\(name)|\(norm)"
            if !seen.contains(key) {
                seen.insert(key)
                out.append(ColorTokenEntry(name: name, hex: norm, rgb: PaletteRGB(hex: norm)))
            }
        }
        return out
    }

    private static func extractPxScale(from ds: DesignSystemModel, matching: (DesignToken) -> Bool) -> [ScaleTokenEntry] {
        var out: [ScaleTokenEntry] = []
        for tok in ds.tokens where matching(tok) {
            let resolved = ds.resolvedTokenValue(named: tok.name, lightMode: false, fallback: tok.value)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if resolved == "0" || resolved == "0px" || resolved == "none" {
                out.append(ScaleTokenEntry(name: tok.name, px: 0, rawValue: "0px"))
            } else if resolved.hasSuffix("px"), let val = Double(resolved.dropLast(2).trimmingCharacters(in: .whitespaces)) {
                out.append(ScaleTokenEntry(name: tok.name, px: val, rawValue: "\(formatPxNumber(val))px"))
            } else if resolved.hasSuffix("rem"), let val = Double(resolved.dropLast(3).trimmingCharacters(in: .whitespaces)) {
                let px = val * 16.0
                out.append(ScaleTokenEntry(name: tok.name, px: px, rawValue: "\(formatPxNumber(px))px"))
            }
        }
        return out
    }

    private static func nearestColorToken(to hex: String, in tokens: [ColorTokenEntry]) -> ColorTokenEntry? {
        guard !tokens.isEmpty else { return nil }
        let target = PaletteRGB(hex: hex)
        var best: ColorTokenEntry? = nil
        var bestDist = Int.max
        for entry in tokens {
            let dr = Int(target.r) - Int(entry.rgb.r)
            let dg = Int(target.g) - Int(entry.rgb.g)
            let db = Int(target.b) - Int(entry.rgb.b)
            // Perceptual RGB weighting
            let dist = 2 * dr * dr + 4 * dg * dg + 3 * db * db
            if dist < bestDist {
                bestDist = dist
                best = entry
            }
        }
        return best
    }

    private static func nearestPxToken(to px: Double, in tokens: [ScaleTokenEntry]) -> ScaleTokenEntry? {
        tokens.min { abs($0.px - px) < abs($1.px - px) }
    }

    private static func normalizeHex(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard lower.hasPrefix("#") else { return lower }
        let body = String(lower.dropFirst())
        if body.count == 3 {
            return "#" + body.map { "\($0)\($0)" }.joined()
        }
        return "#\(body)"
    }

    private static func formatPxNumber(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }
}
