import Foundation
import CoreGraphics
import ImageIO

// MARK: - Reference Visual DNA Extraction Models

public struct ExtractedColorSwatch: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let hex: String
    public let proportion: Double
    public let role: String
    public let oklch: OklchColor

    public init(id: String, hex: String, proportion: Double, role: String, oklch: OklchColor) {
        self.id = id
        self.hex = hex
        self.proportion = proportion
        self.role = role
        self.oklch = oklch
    }
}

public struct ReferenceDNAReport: Codable, Equatable, Sendable {
    public let id: String
    public let sourceLabel: String
    public let swatches: [ExtractedColorSwatch]
    public let isDarkDominant: Bool
    public let suggestedContrastRatio: Double
    public let rhythmNotes: [String]
    public let aiModelLabel: String
    public let proposal: DesignProposal

    public init(
        id: String = UUID().uuidString,
        sourceLabel: String,
        swatches: [ExtractedColorSwatch],
        isDarkDominant: Bool,
        suggestedContrastRatio: Double,
        rhythmNotes: [String],
        aiModelLabel: String,
        proposal: DesignProposal
    ) {
        self.id = id
        self.sourceLabel = sourceLabel
        self.swatches = swatches
        self.isDarkDominant = isDarkDominant
        self.suggestedContrastRatio = suggestedContrastRatio
        self.rhythmNotes = rhythmNotes
        self.aiModelLabel = aiModelLabel
        self.proposal = proposal
    }
}

public enum ReferenceDNAError: Error, LocalizedError, Equatable, Sendable {
    case noInputProvided
    case unreadableImage(String)

    public var errorDescription: String? {
        switch self {
        case .noInputProvided:
            return "Provide a local image file or attached reference to extract DNA."
        case .unreadableImage(let path):
            return "Could not decode image pixels from \(path)."
        }
    }
}

// MARK: - Reference DNA Extractor Service

public enum ReferenceDNAExtractorService {
    /// Samples dominant perceptual OKLCH swatches directly from image pixels via CoreGraphics.
    public static func sampleDominantPalette(imageURL: URL, maxSwatches: Int = 6) -> Result<[ExtractedColorSwatch], Error> {
        guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return .failure(ReferenceDNAError.unreadableImage(imageURL.lastPathComponent))
        }
        return .success(sampleFromCGImage(cgImage, maxSwatches: maxSwatches))
    }

    /// Extracts visual DNA from a local image (or local-path reference) and emits an undoable DesignProposal.
    public static func extract(
        imageURL: URL?,
        reference: DesignReferenceAttachment?,
        activeDesignSystem: DesignSystemModel?,
        assistantEngine: (any AssistantServing)? = nil,
        routes: [CapabilityRoute] = [],
        providerGroups: [DetectedProviderGroup] = [],
        selectedModelID: String = ""
    ) async -> Result<ReferenceDNAReport, Error> {
        let resolvedImageURL: URL? = imageURL ?? reference.flatMap { ref -> URL? in
            let url = URL(fileURLWithPath: ref.urlOrPath)
            let ext = url.pathExtension.lowercased()
            if ["png", "jpg", "jpeg", "webp", "heic", "tiff"].contains(ext),
               FileManager.default.fileExists(atPath: url.path) {
                return url
            }
            return nil
        }

        if resolvedImageURL == nil && reference == nil {
            return .failure(ReferenceDNAError.noInputProvided)
        }

        var swatches: [ExtractedColorSwatch] = []
        let sourceLabel: String
        if let resolvedImageURL {
            switch sampleDominantPalette(imageURL: resolvedImageURL, maxSwatches: 6) {
            case .success(let sampled):
                swatches = sampled
            case .failure(let err):
                return .failure(err)
            }
            sourceLabel = resolvedImageURL.lastPathComponent
        } else {
            sourceLabel = reference?.title ?? "Attached Reference"
        }

        let dominant = swatches.first
        let isDarkDominant = (dominant?.oklch.l ?? 0.2) < 0.5
        let accentSwatch = swatches.max { $0.oklch.c < $1.oklch.c }
        let canvasHex = dominant?.hex ?? (activeDesignSystem?.resolvedColorHex(named: "color.canvas", lightMode: !isDarkDominant, fallback: isDarkDominant ? "#0b0d12" : "#f8fafc") ?? "#0b0d12")
        let rawAccentHex = accentSwatch?.hex ?? (activeDesignSystem?.resolvedColorHex(named: "color.accent", lightMode: !isDarkDominant, fallback: "#3b82f6") ?? "#3b82f6")

        let safeContrast: Double
        if let d = dominant, let a = accentSwatch, d.hex != a.hex {
            safeContrast = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: d.hex), PaletteRGB(hex: a.hex))
        } else {
            safeContrast = 4.5
        }

        var rhythmNotes: [String] = [
            isDarkDominant ? "Dark-dominant canvas polarity detected from sampled pixels." : "Light-dominant canvas polarity detected from sampled pixels.",
            "Preserve WCAG >= 4.5:1 and APCA >= 60 Lc when adapting sampled hues to semantic tokens."
        ]
        if let accentSwatch, accentSwatch.oklch.c >= 0.08 {
            rhythmNotes.append("Accent chroma (\(String(format: "%.2f", accentSwatch.oklch.c))) suited for single primary CTA & active focus states.")
        }

        var aiModelLabel = "Pixel OKLCH Quantizer"
        if let assistantEngine {
            let target = CapabilityDispatchResolver.resolveTarget(
                for: .uiDesignEye,
                routes: routes,
                providerGroups: providerGroups,
                selectedModelID: selectedModelID
            )
            if !target.modelID.isEmpty || !providerGroups.isEmpty {
                let swatchDesc = swatches.map { "\($0.hex) (\(Int(($0.proportion * 100).rounded()))% \($0.role))" }.joined(separator: ", ")
                let prompt = """
                Analyze visual DNA from "\(sourceLabel)" (swatches: \(swatchDesc.isEmpty ? "none" : swatchDesc)).
                Give 1-2 concise rhythm/hierarchy notes adapting this DNA safely to an existing design system.
                """
                var ctx = AssistantContext(
                    screen: .designSystem,
                    executionMode: .autoParallel,
                    palette: ThemePalette.resolve(isDarkDominant ? .ferro : .ferroLight),
                    designSystem: activeDesignSystem,
                    designSystemSectionTitle: "Reference DNA",
                    routes: routes,
                    routedSpecialty: .uiDesignEye
                )
                ctx.modelRun = target.modelRun
                if case .success(let reply) = await assistantEngine.respond(
                    prompt: prompt,
                    modelID: target.modelID,
                    modelLabel: target.modelLabel,
                    context: ctx
                ) {
                    let note = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !note.isEmpty {
                        rhythmNotes.append(String(note.prefix(200)))
                        aiModelLabel = "Pixel OKLCH + \(reply.modelLabel)"
                    }
                }
            }
        }

        // Build undoable DesignProposal using derived accessible tokens
        let twins = ColorScience.deriveThemeTwins(
            brandHex: rawAccentHex,
            neutralSeedHex: isDarkDominant ? canvasHex : nil
        )
        let actions: [ProposalAction] = [
            .updateToken(name: "color.canvas", darkValue: twins.dark["color.canvas"], lightValue: twins.light["color.canvas"]),
            .updateToken(name: "color.surface", darkValue: twins.dark["color.surface"], lightValue: twins.light["color.surface"]),
            .updateToken(name: "color.accent", darkValue: twins.dark["color.accent"], lightValue: twins.light["color.accent"]),
            .updateToken(name: "color.on.accent", darkValue: twins.dark["color.on.accent"], lightValue: twins.light["color.on.accent"])
        ]

        let proposal = DesignProposal(
            id: "dna-\(UUID().uuidString.prefix(8))",
            title: "Adapt DNA from \(sourceLabel)",
            detail: "Applies \(swatches.count) pixel-sampled OKLCH color roles with WCAG/APCA contrast guardrails.",
            targetPalette: nil,
            tokenUpdates: [
                "color.canvas": twins.dark["color.canvas"] ?? canvasHex,
                "color.accent": twins.dark["color.accent"] ?? rawAccentHex
            ],
            actions: actions,
            capabilityTag: CapabilitySpecialty.uiDesignEye.rawValue
        )

        return .success(ReferenceDNAReport(
            sourceLabel: sourceLabel,
            swatches: swatches,
            isDarkDominant: isDarkDominant,
            suggestedContrastRatio: safeContrast,
            rhythmNotes: rhythmNotes,
            aiModelLabel: aiModelLabel,
            proposal: proposal
        ))
    }

    // MARK: - CoreGraphics Downsampled OKLCH Quantization

    private static func sampleFromCGImage(_ cgImage: CGImage, maxSwatches: Int) -> [ExtractedColorSwatch] {
        let targetW = min(max(cgImage.width, 1), 64)
        let targetH = min(max(cgImage.height, 1), 64)
        let bytesPerRow = targetW * 4
        var buffer = [UInt8](repeating: 0, count: targetH * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: &buffer,
            width: targetW,
            height: targetH,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return []
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))

        // Quantize RGB slightly (bin size 8) for stable clustering before exact OKLCH merging
        var bins: [UInt32: (rSum: Int, gSum: Int, bSum: Int, count: Int)] = [:]
        var totalOpaque = 0
        for i in stride(from: 0, to: buffer.count, by: 4) {
            let a = buffer[i + 3]
            guard a >= 128 else { continue }
            let r = Int(buffer[i])
            let g = Int(buffer[i + 1])
            let b = Int(buffer[i + 2])
            let key = UInt32(((r / 8) << 16) | ((g / 8) << 8) | (b / 8))
            var cur = bins[key] ?? (0, 0, 0, 0)
            cur.rSum += r
            cur.gSum += g
            cur.bSum += b
            cur.count += 1
            bins[key] = cur
            totalOpaque += 1
        }
        guard totalOpaque > 0 else { return [] }

        let sortedBins = bins.values.sorted { $0.count > $1.count }.map { entry -> (rgb: PaletteRGB, oklch: OklchColor, count: Int) in
            let r = UInt8(clamping: entry.rSum / entry.count)
            let g = UInt8(clamping: entry.gSum / entry.count)
            let b = UInt8(clamping: entry.bSum / entry.count)
            let rgb = PaletteRGB(r: r, g: g, b: b)
            return (rgb: rgb, oklch: rgb.toOklch(), count: entry.count)
        }

        // Merge nearby perceptual clusters in OKLCH space
        var clusters: [(rgb: PaletteRGB, oklch: OklchColor, count: Int)] = []
        for item in sortedBins {
            if let idx = clusters.firstIndex(where: { ColorScience.deltaE(a: $0.oklch, b: item.oklch) < 0.055 }) {
                clusters[idx].count += item.count
            } else {
                clusters.append(item)
            }
        }

        let top = clusters.sorted { $0.count > $1.count }.prefix(max(1, maxSwatches))
        return top.enumerated().map { idx, c in
            let proportion = Double(c.count) / Double(totalOpaque)
            let role: String
            if idx == 0 {
                role = "canvas"
            } else if c.oklch.c >= 0.08 {
                role = "accent"
            } else if abs(c.oklch.l - top.first!.oklch.l) > 0.45 {
                role = "text"
            } else if idx == 1 {
                role = "surface"
            } else {
                role = "supporting"
            }
            return ExtractedColorSwatch(
                id: "swatch-\(idx + 1)-\(c.rgb.hexString.dropFirst())",
                hex: c.rgb.hexString,
                proportion: proportion,
                role: role,
                oklch: c.oklch
            )
        }
    }
}
