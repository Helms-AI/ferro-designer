import Foundation

// MARK: - Repository Design DNA Extraction Models

public struct OklchColorCluster: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let representativeHex: String
    public let memberHexes: [String]
    public let occurrences: Int
    public let suggestedTokenName: String
    public let oklch: OklchColor

    public init(
        id: String,
        representativeHex: String,
        memberHexes: [String],
        occurrences: Int,
        suggestedTokenName: String,
        oklch: OklchColor
    ) {
        self.id = id
        self.representativeHex = representativeHex
        self.memberHexes = memberHexes
        self.occurrences = occurrences
        self.suggestedTokenName = suggestedTokenName
        self.oklch = oklch
    }
}

public struct ExtractedRepoDesignSystem: Codable, Equatable, Sendable {
    public let repoFullName: String
    public let localPath: String
    public let scannedFiles: Int
    public let colorClusters: [OklchColorCluster]
    public let spacingValuesPx: [Int]
    public let radiusValuesPx: [Int]
    public let fontFamilies: [String]
    public let detectedComponents: [String]
    public let designSystem: DesignSystemModel
    public let migrationPatch: RepoDriftPatch

    public init(
        repoFullName: String,
        localPath: String,
        scannedFiles: Int,
        colorClusters: [OklchColorCluster],
        spacingValuesPx: [Int],
        radiusValuesPx: [Int],
        fontFamilies: [String],
        detectedComponents: [String],
        designSystem: DesignSystemModel,
        migrationPatch: RepoDriftPatch
    ) {
        self.repoFullName = repoFullName
        self.localPath = localPath
        self.scannedFiles = scannedFiles
        self.colorClusters = colorClusters
        self.spacingValuesPx = spacingValuesPx
        self.radiusValuesPx = radiusValuesPx
        self.fontFamilies = fontFamilies
        self.detectedComponents = detectedComponents
        self.designSystem = designSystem
        self.migrationPatch = migrationPatch
    }
}

public enum RepoDesignExtractorError: Error, LocalizedError, Equatable, Sendable {
    case missingLocalCheckout(String)
    case directoryNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .missingLocalCheckout(let repo):
            return "Repository '\(repo)' has no local checkout to extract from."
        case .directoryNotFound(let path):
            return "Local checkout directory not found at \(path)."
        }
    }
}

// MARK: - Repo Design Extractor Service

public enum RepoDesignExtractorService {
    private static let allowedExtensions: Set<String> = ["css", "scss", "swift", "ferro", "tsx", "jsx", "html", "xaml"]
    private static let excludedDirs: Set<String> = [".git", "node_modules", ".build", "target", "dist", "DerivedData"]
    private static let maxFileBytes: Int64 = 512 * 1024

    private static let hexRegex = try! NSRegularExpression(pattern: #"#[0-9a-fA-F]{6}\b|#[0-9a-fA-F]{3}\b"#)
    private static let cssSpacingRegex = try! NSRegularExpression(pattern: #"\b(?:padding|margin|gap|row-gap|column-gap)(?:-[a-z]+)?\s*:\s*([^;}{]+)"#, options: [.caseInsensitive])
    private static let cssRadiusRegex = try! NSRegularExpression(pattern: #"\b(?:border-radius|border-[a-z-]+-radius)\s*:\s*([^;}{]+)"#, options: [.caseInsensitive])
    private static let swiftRadiusRegex = try! NSRegularExpression(pattern: #"\bcornerRadius\s*:\s*([0-9]+(?:\.[0-9]+)?)\b"#)
    private static let pxRegex = try! NSRegularExpression(pattern: #"([0-9]+(?:\.[0-9]+)?)px\b"#, options: [.caseInsensitive])
    private static let fontFamilyRegex = try! NSRegularExpression(pattern: #"font-family\s*:\s*([^;}{]+)"#, options: [.caseInsensitive])
    private static let reactCompRegex = try! NSRegularExpression(pattern: #"(?:export\s+)?(?:function|const)\s+([A-Z][A-Za-z0-9_]{2,})\s*(?:\(|=\s*(?:\(|function))"#)
    private static let swiftViewRegex = try! NSRegularExpression(pattern: #"struct\s+([A-Z][A-Za-z0-9_]+)\s*:\s*View\b"#)

    public static func extract(repo: LinkedRepo) -> Result<ExtractedRepoDesignSystem, Error> {
        guard let localPath = repo.localPath, !localPath.isEmpty else {
            return .failure(RepoDesignExtractorError.missingLocalCheckout(repo.fullName))
        }
        return extract(
            repoRoot: URL(fileURLWithPath: localPath, isDirectory: true),
            repoFullName: repo.fullName,
            syncPath: repo.syncPath.isEmpty ? "src/theme/tokens.css" : repo.syncPath,
            platformTarget: repo.platformTarget.isEmpty ? "web-react" : repo.platformTarget
        )
    }

    public static func extract(
        repoRoot: URL,
        repoFullName: String,
        syncPath: String = "src/theme/tokens.css",
        platformTarget: String = "web-react"
    ) -> Result<ExtractedRepoDesignSystem, Error> {
        let fm = FileManager.default
        let resolvedRoot = repoRoot.resolvingSymlinksInPath().standardizedFileURL
        guard fm.fileExists(atPath: resolvedRoot.path) else {
            return .failure(RepoDesignExtractorError.directoryNotFound(resolvedRoot.path))
        }

        let rootPrefix = resolvedRoot.path.hasSuffix("/") ? resolvedRoot.path : resolvedRoot.path + "/"
        var scannedFiles = 0
        var hexCounts: [String: Int] = [:]
        var spacingSet = Set<Int>()
        var radiusSet = Set<Int>()
        var fontOrder: [String] = []
        var fontSeen = Set<String>()
        var componentOrder: [String] = []
        var componentSeen = Set<String>()
        var sourceContents: [(relPath: String, content: String)] = []

        if let enumerator = fm.enumerator(
            at: resolvedRoot,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey],
            options: [.skipsPackageDescendants]
        ) {
            for case let url as URL in enumerator {
                let vals = try? url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey])
                if vals?.isDirectory == true {
                    if excludedDirs.contains(url.lastPathComponent) { enumerator.skipDescendants() }
                    continue
                }
                guard vals?.isRegularFile == true else { continue }
                let resolvedFile = url.resolvingSymlinksInPath().standardizedFileURL
                guard PathValidator.isContained(child: resolvedFile, within: resolvedRoot) else { continue }
                let relPath = String(resolvedFile.path.dropFirst(rootPrefix.count))
                guard !relPath.split(separator: "/").contains(where: { excludedDirs.contains(String($0)) }) else { continue }
                let ext = resolvedFile.pathExtension.lowercased()
                guard allowedExtensions.contains(ext) else { continue }
                let byteSize = Int64(vals?.fileSize ?? 0)
                guard byteSize > 0 && byteSize <= maxFileBytes else { continue }
                guard let content = try? String(contentsOf: resolvedFile, encoding: .utf8) else { continue }

                scannedFiles += 1
                sourceContents.append((relPath: relPath, content: content))
                let nsRange = NSRange(content.startIndex..<content.endIndex, in: content)

                // Colors
                for m in hexRegex.matches(in: content, range: nsRange) {
                    guard let r = Range(m.range, in: content) else { continue }
                    let norm = normalizeHex(String(content[r]))
                    if norm.count == 7 {
                        hexCounts[norm, default: 0] += 1
                    }
                }

                // Spacing
                for m in cssSpacingRegex.matches(in: content, range: nsRange) {
                    for pm in pxRegex.matches(in: content, range: m.range(at: 1)) {
                        if let r = Range(pm.range(at: 1), in: content), let v = Double(content[r]), v > 0, v <= 256 {
                            spacingSet.insert(Int(v.rounded()))
                        }
                    }
                }

                // Radius
                for m in cssRadiusRegex.matches(in: content, range: nsRange) {
                    for pm in pxRegex.matches(in: content, range: m.range(at: 1)) {
                        if let r = Range(pm.range(at: 1), in: content), let v = Double(content[r]), v >= 0, v <= 999 {
                            radiusSet.insert(Int(v.rounded()))
                        }
                    }
                }
                if ext == "swift" {
                    for m in swiftRadiusRegex.matches(in: content, range: nsRange) {
                        if let r = Range(m.range(at: 1), in: content), let v = Double(content[r]), v >= 0, v <= 999 {
                            radiusSet.insert(Int(v.rounded()))
                        }
                    }
                }

                // Font families
                for m in fontFamilyRegex.matches(in: content, range: nsRange) {
                    guard let r = Range(m.range(at: 1), in: content) else { continue }
                    let first = String(content[r])
                        .split(separator: ",").first
                        .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "\"' \t\r\n")) } ?? ""
                    let key = first.lowercased()
                    if !first.isEmpty && !["inherit", "initial", "unset"].contains(key) && fontSeen.insert(key).inserted {
                        fontOrder.append(first)
                    }
                }

                // Components
                let compRegexes = (ext == "swift") ? [swiftViewRegex] : [reactCompRegex]
                for regex in compRegexes {
                    for m in regex.matches(in: content, range: nsRange) {
                        if let r = Range(m.range(at: 1), in: content) {
                            let name = String(content[r])
                            if componentSeen.insert(name).inserted {
                                componentOrder.append(name)
                            }
                        }
                    }
                }
            }
        }

        let clusters = clusterColorsInOklch(hexCounts: hexCounts, thresholdDeltaE: 0.045)
        let spacings = spacingSet.sorted()
        let radii = radiusSet.sorted()
        let ds = synthesizeDesignSystem(
            repoFullName: repoFullName,
            clusters: clusters,
            spacings: spacings,
            radii: radii,
            fonts: fontOrder,
            components: componentOrder
        )

        let patch = buildMigrationPatch(
            repoFullName: repoFullName,
            syncPath: syncPath,
            platformTarget: platformTarget,
            designSystem: ds,
            clusters: clusters,
            sourceContents: sourceContents
        )

        return .success(ExtractedRepoDesignSystem(
            repoFullName: repoFullName,
            localPath: resolvedRoot.path,
            scannedFiles: scannedFiles,
            colorClusters: clusters,
            spacingValuesPx: spacings,
            radiusValuesPx: radii,
            fontFamilies: fontOrder,
            detectedComponents: componentOrder,
            designSystem: ds,
            migrationPatch: patch
        ))
    }

    // MARK: - OKLCH Clustering

    private static func clusterColorsInOklch(hexCounts: [String: Int], thresholdDeltaE: Double) -> [OklchColorCluster] {
        let sorted = hexCounts.sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            return $0.key < $1.key
        }
        var groups: [(rep: String, repOklch: OklchColor, members: [String], count: Int)] = []

        for (hex, count) in sorted {
            let color = OklchColor(hex: hex)
            if let idx = groups.firstIndex(where: { ColorScience.deltaE(a: $0.repOklch, b: color) < thresholdDeltaE }) {
                groups[idx].members.append(hex)
                groups[idx].count += count
            } else {
                groups.append((rep: hex, repOklch: color, members: [hex], count: count))
            }
        }

        var usedNames = Set<String>()
        return groups.enumerated().map { idx, g in
            let suggested = inferTokenName(for: g.repOklch, index: idx, used: &usedNames)
            return OklchColorCluster(
                id: "cluster-\(idx + 1)-\(g.rep.dropFirst())",
                representativeHex: g.rep,
                memberHexes: g.members.sorted(),
                occurrences: g.count,
                suggestedTokenName: suggested,
                oklch: g.repOklch
            )
        }
    }

    private static func inferTokenName(for color: OklchColor, index: Int, used: inout Set<String>) -> String {
        let candidate: String
        if color.c >= 0.08 {
            candidate = !used.contains("color.accent") ? "color.accent" : "palette.extracted.\(index + 1)"
        } else if color.l <= 0.16 {
            candidate = !used.contains("color.canvas") ? "color.canvas" : "palette.neutral.\(index + 1)"
        } else if color.l <= 0.28 {
            candidate = !used.contains("color.surface") ? "color.surface" : "palette.neutral.\(index + 1)"
        } else if color.l >= 0.85 {
            candidate = !used.contains("color.text.primary") ? "color.text.primary" : "palette.light.\(index + 1)"
        } else {
            candidate = "palette.extracted.\(index + 1)"
        }
        used.insert(candidate)
        return candidate
    }

    // MARK: - Design System Synthesis & Migration Patch

    private static func synthesizeDesignSystem(
        repoFullName: String,
        clusters: [OklchColorCluster],
        spacings: [Int],
        radii: [Int],
        fonts: [String],
        components: [String]
    ) -> DesignSystemModel {
        let shortName = repoFullName.split(separator: "/").last.map(String.init) ?? repoFullName
        let slug = PathValidator.slugify("\(shortName)-extracted")
        let safeID = slug.isEmpty ? "extracted-system" : slug

        let brandCluster = clusters.max { $0.oklch.c < $1.oklch.c }
        let brandHex = (brandCluster?.oklch.c ?? 0) >= 0.05 ? brandCluster!.representativeHex : "#3b82f6"
        let neutralCluster = clusters.first { $0.oklch.c < 0.05 && $0.oklch.l < 0.35 }
        let twins = ColorScience.deriveThemeTwins(brandHex: brandHex, neutralSeedHex: neutralCluster?.representativeHex)

        var tokens: [DesignToken] = []
        var seen = Set<String>()
        func addToken(_ tok: DesignToken) {
            if seen.insert(tok.name).inserted {
                tokens.append(tok)
            }
        }

        // Derived semantic tokens (guaranteed accessible dark/light twins)
        for key in twins.dark.keys.sorted() {
            if let hex = twins.dark[key] {
                addToken(DesignToken(tier: .semantic, name: key, dtcgType: "color", value: hex, cssVar: "--\(key.replacingOccurrences(of: ".", with: "-"))", group: "semantic"))
            }
        }
        // Mined representative cluster colors
        for (i, cluster) in clusters.enumerated() {
            let name = cluster.suggestedTokenName
            if !seen.contains(name) {
                addToken(DesignToken(tier: .primitive, name: name, dtcgType: "color", value: cluster.representativeHex, usage: "Mined from \(cluster.occurrences) occurrences (\(cluster.memberHexes.count) hex variants)", cssVar: "--\(name.replacingOccurrences(of: ".", with: "-"))", group: "extracted"))
            } else {
                let pName = "palette.mined.\(i + 1)"
                addToken(DesignToken(tier: .primitive, name: pName, dtcgType: "color", value: cluster.representativeHex, usage: "Mined from \(cluster.occurrences) occurrences", cssVar: "--palette-mined-\(i + 1)", group: "extracted"))
            }
        }

        let effectiveSpacings = spacings.isEmpty ? [4, 8, 12, 16, 24] : spacings
        for (idx, px) in effectiveSpacings.prefix(10).enumerated() {
            addToken(DesignToken(tier: .primitive, name: "space.\(idx + 1)", dtcgType: "spacing", value: "\(px)px", cssVar: "--space-\(idx + 1)", group: "spacing"))
        }

        let effectiveRadii = radii.isEmpty ? [0, 4, 8] : radii
        for (idx, px) in effectiveRadii.prefix(6).enumerated() {
            addToken(DesignToken(tier: .primitive, name: "radius.\(idx + 1)", dtcgType: "radius", value: "\(px)px", cssVar: "--radius-\(idx + 1)", group: "radius"))
        }

        let primaryFont = fonts.first ?? "System UI"
        let monoFont = fonts.first(where: { $0.lowercased().contains("mono") || $0.lowercased().contains("code") }) ?? "IBM Plex Mono"
        let typeScale = [
            TypeScaleEntry(role: "Display", family: primaryFont, sizePx: 32, weight: 700, lineHeightPct: 115, fluidClamp: TypeScaleEntry.fluidClampExpression(minPx: 24, maxPx: 32)),
            TypeScaleEntry(role: "Heading", family: primaryFont, sizePx: 20, weight: 600, lineHeightPct: 125),
            TypeScaleEntry(role: "Body", family: primaryFont, sizePx: 14, weight: 400, lineHeightPct: 150, maxMeasureCh: 68),
            TypeScaleEntry(role: "Code", family: monoFont, sizePx: 12, weight: 400, lineHeightPct: 145, tabularNums: true)
        ]

        let compSpecs = components.prefix(24).map {
            ComponentSpec(name: $0, tierLabel: "molecule", states: ["default", "hover", "focus", "disabled"], collapsePx: 320, roleContract: $0.lowercased())
        }

        return DesignSystemModel(
            id: safeID,
            name: "\(shortName) Design System",
            version: "0.1.0",
            defaultTheme: "ferro",
            tagline: "Extracted from \(repoFullName) (\(clusters.count) OKLCH color clusters).",
            principles: [
                "Consolidate near-duplicate color literals to canonical semantic tokens.",
                "Maintain WCAG 2.1 AA and APCA contrast across dark and light twins."
            ],
            fontFamilies: ["display": primaryFont, "sans": primaryFont, "mono": monoFont],
            tokens: tokens,
            lightTokenOverrides: twins.light,
            darkTokenOverrides: twins.dark,
            typeScale: typeScale,
            components: compSpecs
        )
    }

    private static func buildMigrationPatch(
        repoFullName: String,
        syncPath: String,
        platformTarget: String,
        designSystem: DesignSystemModel,
        clusters: [OklchColorCluster],
        sourceContents: [(relPath: String, content: String)]
    ) -> RepoDriftPatch {
        var fileReplacements: [String: String] = [:]
        var patchedFiles: [String] = []
        var diffSections: [String] = []

        // 1. Generated valid deduplicated token file
        let expectedCSS = designSystem.expectedTokenFileContent(platformTarget: platformTarget, syncPath: syncPath)
        let existingSync = sourceContents.first(where: { $0.relPath == syncPath })?.content ?? ""
        if !syncPath.isEmpty && existingSync != expectedCSS {
            fileReplacements[syncPath] = expectedCSS
            patchedFiles.append(syncPath)
            diffSections.append(unifiedDiff(path: syncPath, old: existingSync, new: expectedCSS))
        }

        // 2. Replace non-canonical duplicate hex literals with their cluster representative
        var aliasReplacements: [(old: String, new: String)] = []
        for c in clusters where c.memberHexes.count > 1 {
            for member in c.memberHexes where member != c.representativeHex {
                aliasReplacements.append((old: member, new: c.representativeHex))
            }
        }

        if !aliasReplacements.isEmpty {
            for entry in sourceContents where entry.relPath != syncPath {
                var updated = entry.content
                for pair in aliasReplacements {
                    updated = updated.replacingOccurrences(of: pair.old, with: pair.new, options: [.caseInsensitive])
                }
                if updated != entry.content {
                    fileReplacements[entry.relPath] = updated
                    patchedFiles.append(entry.relPath)
                    diffSections.append(unifiedDiff(path: entry.relPath, old: entry.content, new: updated))
                }
            }
        }

        return RepoDriftPatch(
            repoFullName: repoFullName,
            syncPath: syncPath,
            patchedFiles: patchedFiles.sorted(),
            violationCount: aliasReplacements.count,
            diffPreview: diffSections.joined(separator: "\n\n"),
            fileReplacements: fileReplacements
        )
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

    private static func unifiedDiff(path: String, old: String, new: String) -> String {
        let oldLines = old.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let newLines = new.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var out: [String] = ["--- a/\(path)", "+++ b/\(path)"]
        let diff = newLines.difference(from: oldLines)
        var changes: [String] = []
        for change in diff {
            switch change {
            case .remove(_, let el, _): changes.append("-\(el)")
            case .insert(_, let el, _): changes.append("+\(el)")
            }
        }
        if !changes.isEmpty {
            out.append("@@ -1,\(oldLines.count) +1,\(newLines.count) @@")
            out.append(contentsOf: changes.prefix(120))
        }
        return out.joined(separator: "\n")
    }
}
