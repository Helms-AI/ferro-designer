import Foundation
import CryptoKit

// MARK: - Navigation & Workspace Surfaces

public enum StudioScreen: String, CaseIterable, Codable, Sendable, Identifiable {
    case projects
    case designSystem
    case appDesigner
    case assetForge
    case router
    case connectors
    case storage
    case cliMcp

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .projects: return "Projects"
        case .designSystem: return "Design System"
        case .appDesigner: return "App Designer"
        case .assetForge: return "Asset Forge"
        case .router: return "Capability Router"
        case .connectors: return "Connectors"
        case .storage: return "Storage"
        case .cliMcp: return "CLI / MCP & Audit"
        }
    }

    public var coreSlug: String {
        switch self {
        case .projects: return "projects"
        case .designSystem: return "design-system"
        case .appDesigner: return "app-designer"
        case .assetForge: return "asset-forge"
        case .router: return "router"
        case .connectors: return "connectors"
        case .storage: return "storage"
        case .cliMcp: return "cli-mcp"
        }
    }

    public var isPrimaryTab: Bool {
        switch self {
        case .projects, .designSystem, .appDesigner, .assetForge: return true
        default: return false
        }
    }
}

// MARK: - 6 Official @ferro/theme@1 Palettes & Exact WCAG 2.1 Contrast

public struct PaletteRGB: Equatable, Codable, Sendable {
    public let r: UInt8
    public let g: UInt8
    public let b: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    public init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        let value = UInt32(cleaned, radix: 16) ?? 0
        self.r = UInt8((value >> 16) & 0xFF)
        self.g = UInt8((value >> 8) & 0xFF)
        self.b = UInt8(value & 0xFF)
    }

    public var hexString: String {
        String(format: "#%02x%02x%02x", r, g, b)
    }

    public var relativeLuminance: Double {
        func linearize(_ byte: UInt8) -> Double {
            let s = Double(byte) / 255.0
            if s <= 0.04045 { return s / 12.92 }
            return pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    public static func wcagContrastRatio(_ a: PaletteRGB, _ b: PaletteRGB) -> Double {
        let la = a.relativeLuminance
        let lb = b.relativeLuminance
        let hi = max(la, lb)
        let lo = min(la, lb)
        return (hi + 0.05) / (lo + 0.05)
    }
}

public enum ThemePaletteID: String, CaseIterable, Codable, Sendable, Identifiable {
    case ferro
    case ferroLight = "ferro-light"
    case obsidian
    case paper
    case helms
    case highContrast = "high-contrast"

    public var id: String { rawValue }
}

public struct ThemePalette: Equatable, Sendable, Identifiable {
    public let id: ThemePaletteID
    public let name: String
    public let isDark: Bool
    public let bgCanvas: PaletteRGB
    public let bgSurface: PaletteRGB
    public let bgElevated: PaletteRGB
    public let borderSubtle: PaletteRGB
    public let borderStrong: PaletteRGB
    public let textPrimary: PaletteRGB
    public let textSecondary: PaletteRGB
    public let textMuted: PaletteRGB
    public let accent: PaletteRGB
    public let accentFg: PaletteRGB
    public let success: PaletteRGB
    public let warning: PaletteRGB
    public let danger: PaletteRGB
    public let radiusSm: CGFloat

    public var minimumContrastRequired: Double {
        id == .highContrast ? 7.0 : 4.5
    }

    public var textOnCanvasContrast: Double {
        PaletteRGB.wcagContrastRatio(textPrimary, bgCanvas)
    }

    public var accentButtonContrast: Double {
        PaletteRGB.wcagContrastRatio(accentFg, accent)
    }

    public var passesWCAG: Bool {
        textOnCanvasContrast >= minimumContrastRequired && accentButtonContrast >= minimumContrastRequired
    }

    public static func resolve(_ id: ThemePaletteID) -> ThemePalette {
        switch id {
        case .ferro:
            return ThemePalette(
                id: .ferro, name: "Ferro", isDark: true,
                bgCanvas: PaletteRGB(hex: "#0b0d12"), bgSurface: PaletteRGB(hex: "#131720"),
                bgElevated: PaletteRGB(hex: "#1c212e"), borderSubtle: PaletteRGB(hex: "#272e3f"),
                borderStrong: PaletteRGB(hex: "#3e4860"), textPrimary: PaletteRGB(hex: "#f1f5f9"),
                textSecondary: PaletteRGB(hex: "#a1adbf"), textMuted: PaletteRGB(hex: "#7c879b"),
                accent: PaletteRGB(hex: "#dc2626"), accentFg: PaletteRGB(hex: "#ffffff"),
                success: PaletteRGB(hex: "#34d399"), warning: PaletteRGB(hex: "#fbbf24"),
                danger: PaletteRGB(hex: "#f87171"), radiusSm: 4
            )
        case .ferroLight:
            return ThemePalette(
                id: .ferroLight, name: "Ferro Light", isDark: false,
                bgCanvas: PaletteRGB(hex: "#f8fafc"), bgSurface: PaletteRGB(hex: "#ffffff"),
                bgElevated: PaletteRGB(hex: "#f1f5f9"), borderSubtle: PaletteRGB(hex: "#e2e8f0"),
                borderStrong: PaletteRGB(hex: "#94a3b8"), textPrimary: PaletteRGB(hex: "#0f172a"),
                textSecondary: PaletteRGB(hex: "#475569"), textMuted: PaletteRGB(hex: "#64748b"),
                accent: PaletteRGB(hex: "#b91c1c"), accentFg: PaletteRGB(hex: "#ffffff"),
                success: PaletteRGB(hex: "#15803d"), warning: PaletteRGB(hex: "#b45309"),
                danger: PaletteRGB(hex: "#b91c1c"), radiusSm: 4
            )
        case .obsidian:
            return ThemePalette(
                id: .obsidian, name: "Obsidian", isDark: true,
                bgCanvas: PaletteRGB(hex: "#0b0f17"), bgSurface: PaletteRGB(hex: "#121826"),
                bgElevated: PaletteRGB(hex: "#1b2436"), borderSubtle: PaletteRGB(hex: "#243047"),
                borderStrong: PaletteRGB(hex: "#3b4c6e"), textPrimary: PaletteRGB(hex: "#e6edf3"),
                textSecondary: PaletteRGB(hex: "#9fb0c8"), textMuted: PaletteRGB(hex: "#7c8ea8"),
                accent: PaletteRGB(hex: "#38bdf8"), accentFg: PaletteRGB(hex: "#08121f"),
                success: PaletteRGB(hex: "#34d399"), warning: PaletteRGB(hex: "#fbbf24"),
                danger: PaletteRGB(hex: "#f87171"), radiusSm: 4
            )
        case .paper:
            return ThemePalette(
                id: .paper, name: "Paper", isDark: false,
                bgCanvas: PaletteRGB(hex: "#f8fafc"), bgSurface: PaletteRGB(hex: "#ffffff"),
                bgElevated: PaletteRGB(hex: "#f1f5f9"), borderSubtle: PaletteRGB(hex: "#e2e8f0"),
                borderStrong: PaletteRGB(hex: "#94a3b8"), textPrimary: PaletteRGB(hex: "#0f172a"),
                textSecondary: PaletteRGB(hex: "#475569"), textMuted: PaletteRGB(hex: "#64748b"),
                accent: PaletteRGB(hex: "#1d4ed8"), accentFg: PaletteRGB(hex: "#ffffff"),
                success: PaletteRGB(hex: "#15803d"), warning: PaletteRGB(hex: "#b45309"),
                danger: PaletteRGB(hex: "#b91c1c"), radiusSm: 4
            )
        case .helms:
            return ThemePalette(
                id: .helms, name: "Helms", isDark: true,
                bgCanvas: PaletteRGB(hex: "#090d16"), bgSurface: PaletteRGB(hex: "#111827"),
                bgElevated: PaletteRGB(hex: "#1c2538"), borderSubtle: PaletteRGB(hex: "#263248"),
                borderStrong: PaletteRGB(hex: "#3f5273"), textPrimary: PaletteRGB(hex: "#f1f5f9"),
                textSecondary: PaletteRGB(hex: "#a5b4cf"), textMuted: PaletteRGB(hex: "#7b8ba6"),
                accent: PaletteRGB(hex: "#60a5fa"), accentFg: PaletteRGB(hex: "#07101f"),
                success: PaletteRGB(hex: "#22c55e"), warning: PaletteRGB(hex: "#f59e0b"),
                danger: PaletteRGB(hex: "#ef4444"), radiusSm: 4
            )
        case .highContrast:
            return ThemePalette(
                id: .highContrast, name: "High Contrast", isDark: true,
                bgCanvas: PaletteRGB(hex: "#000000"), bgSurface: PaletteRGB(hex: "#0a0a0a"),
                bgElevated: PaletteRGB(hex: "#161616"), borderSubtle: PaletteRGB(hex: "#767676"),
                borderStrong: PaletteRGB(hex: "#ffffff"), textPrimary: PaletteRGB(hex: "#ffffff"),
                textSecondary: PaletteRGB(hex: "#e5e5e5"), textMuted: PaletteRGB(hex: "#cccccc"),
                accent: PaletteRGB(hex: "#ffd400"), accentFg: PaletteRGB(hex: "#000000"),
                success: PaletteRGB(hex: "#4ade80"), warning: PaletteRGB(hex: "#fde047"),
                danger: PaletteRGB(hex: "#ff6b6b"), radiusSm: 2
            )
        }
    }
}

// MARK: - Claude-Modeled 5-Section Design System (.ferro-ds/)

public enum TokenTier: String, CaseIterable, Codable, Sendable {
    case primitive
    case semantic
    case component

    public var label: String {
        switch self {
        case .primitive: return "Primitive"
        case .semantic: return "Semantic"
        case .component: return "Component"
        }
    }
}

public struct DesignToken: Identifiable, Codable, Equatable, Sendable {
    public var id: String { name }
    public var tier: TokenTier
    public var name: String
    public var dtcgType: String
    public var value: String

    public init(tier: TokenTier, name: String, dtcgType: String, value: String) {
        self.tier = tier
        self.name = name
        self.dtcgType = dtcgType
        self.value = value
    }
}

public struct TypeScaleEntry: Identifiable, Codable, Equatable, Sendable {
    public var id: String { role }
    public var role: String
    public var family: String
    public var sizePx: Int
    public var weight: Int
    public var lineHeightPct: Int

    public init(role: String, family: String, sizePx: Int, weight: Int, lineHeightPct: Int) {
        self.role = role
        self.family = family
        self.sizePx = sizePx
        self.weight = weight
        self.lineHeightPct = lineHeightPct
    }
}

public struct ComponentSpec: Identifiable, Codable, Equatable, Sendable {
    public var id: String { name }
    public var name: String
    public var tierLabel: String
    public var states: [String]
    public var collapsePx: Int
    public var roleContract: String

    public init(name: String, tierLabel: String, states: [String], collapsePx: Int, roleContract: String) {
        self.name = name
        self.tierLabel = tierLabel
        self.states = states
        self.collapsePx = collapsePx
        self.roleContract = roleContract
    }
}

public enum InheritanceMode: String, Codable, Sendable, CaseIterable {
    case standalone
    case fork
    case linkedBase = "linked_base"

    public var label: String {
        switch self {
        case .standalone: return "Standalone"
        case .fork: return "Fork (Independent Copy)"
        case .linkedBase: return "Linked Base (Track Upstream)"
        }
    }
}

public struct DesignSystemOrigin: Codable, Equatable, Sendable {
    public var connector: String
    public var sourceId: String
    public var sourceName: String
    public var syncedAt: String
    public var inheritanceMode: InheritanceMode

    public init(connector: String, sourceId: String, sourceName: String, syncedAt: String, inheritanceMode: InheritanceMode) {
        self.connector = connector
        self.sourceId = sourceId
        self.sourceName = sourceName
        self.syncedAt = syncedAt
        self.inheritanceMode = inheritanceMode
    }
}

public enum BundleLoadError: Error, Equatable, Sendable, LocalizedError {
    case missingManifest(String)
    case lockMismatch(expected: String, actual: String)
    case decodeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingManifest(let p): return "Missing design-system.json at \(p)"
        case .lockMismatch(let e, let a): return "SHA-256 lock mismatch (expected \(e.prefix(12)), got \(a.prefix(12)))"
        case .decodeFailed(let m): return "Failed to decode design system bundle: \(m)"
        }
    }
}

public struct DesignAssetEntry: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var relativePath: String
    public var mimeType: String
    public var category: String

    public init(id: String, name: String, relativePath: String, mimeType: String, category: String) {
        self.id = id
        self.name = name
        self.relativePath = relativePath
        self.mimeType = mimeType
        self.category = category
    }
}

public struct DesignGuidelineCard: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var subtitle: String
    public var group: String
    public var relativePath: String?

    public init(id: String, name: String, subtitle: String, group: String, relativePath: String? = nil) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.group = group
        self.relativePath = relativePath
    }
}

public struct DesignSystemModel: Identifiable, Codable, Equatable, Sendable {
    public var schemaVersion: Int = 1
    public var id: String
    public var name: String
    public var version: String
    public var defaultTheme: String
    public var tagline: String
    public var overview: String
    public var themesNotes: [String]
    public var voiceGuidelines: [String]
    public var principles: [String]
    public var tokens: [DesignToken]
    public var lightTokenOverrides: [String: String]
    public var typeScale: [TypeScaleEntry]
    public var components: [ComponentSpec]
    public var assets: [DesignAssetEntry]
    public var guidelineCards: [DesignGuidelineCard]
    public var exportTargets: [String]
    public var origin: DesignSystemOrigin?

    public init(
        schemaVersion: Int = 1,
        id: String,
        name: String,
        version: String,
        defaultTheme: String,
        tagline: String = "",
        overview: String = "",
        themesNotes: [String] = [],
        voiceGuidelines: [String] = [],
        principles: [String],
        tokens: [DesignToken],
        lightTokenOverrides: [String: String] = [:],
        typeScale: [TypeScaleEntry],
        components: [ComponentSpec],
        assets: [DesignAssetEntry] = [],
        guidelineCards: [DesignGuidelineCard] = [],
        exportTargets: [String] = ["ferro-ui", "dtcg-json", "tailwind-v4", "react-ts", "swiftui", "three-3d", "html-pdf", "widget-catalog"],
        origin: DesignSystemOrigin? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.version = version
        self.defaultTheme = defaultTheme
        self.tagline = tagline
        self.overview = overview
        self.themesNotes = themesNotes
        self.voiceGuidelines = voiceGuidelines
        self.principles = principles
        self.tokens = tokens
        self.lightTokenOverrides = lightTokenOverrides
        self.typeScale = typeScale
        self.components = components
        self.assets = assets
        self.guidelineCards = guidelineCards
        self.exportTargets = exportTargets
        self.origin = origin
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = (try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 1
        self.id = try c.decode(String.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.version = (try? c.decodeIfPresent(String.self, forKey: .version)) ?? "0.1.0"
        self.defaultTheme = (try? c.decodeIfPresent(String.self, forKey: .defaultTheme)) ?? "ferro"
        self.tagline = (try? c.decodeIfPresent(String.self, forKey: .tagline)) ?? ""
        self.overview = (try? c.decodeIfPresent(String.self, forKey: .overview)) ?? ""
        self.themesNotes = (try? c.decodeIfPresent([String].self, forKey: .themesNotes)) ?? []
        self.voiceGuidelines = (try? c.decodeIfPresent([String].self, forKey: .voiceGuidelines)) ?? []
        self.principles = (try? c.decodeIfPresent([String].self, forKey: .principles)) ?? []
        self.tokens = (try? c.decodeIfPresent([DesignToken].self, forKey: .tokens)) ?? []
        self.lightTokenOverrides = (try? c.decodeIfPresent([String: String].self, forKey: .lightTokenOverrides)) ?? [:]
        self.typeScale = (try? c.decodeIfPresent([TypeScaleEntry].self, forKey: .typeScale)) ?? []
        self.components = (try? c.decodeIfPresent([ComponentSpec].self, forKey: .components)) ?? []
        self.assets = (try? c.decodeIfPresent([DesignAssetEntry].self, forKey: .assets)) ?? []
        self.guidelineCards = (try? c.decodeIfPresent([DesignGuidelineCard].self, forKey: .guidelineCards)) ?? []
        self.exportTargets = (try? c.decodeIfPresent([String].self, forKey: .exportTargets)) ?? ["ferro-ui", "dtcg-json", "tailwind-v4", "react-ts", "swiftui", "three-3d", "html-pdf", "widget-catalog"]
        self.origin = try? c.decodeIfPresent(DesignSystemOrigin.self, forKey: .origin)
    }

    public static func blank(id: String, name: String, paletteID: ThemePaletteID = .ferro) -> DesignSystemModel {
        let p = ThemePalette.resolve(paletteID)
        return DesignSystemModel(
            id: id,
            name: name,
            version: "0.1.0",
            defaultTheme: paletteID.rawValue,
            tagline: "Custom cross-platform design system.",
            principles: [],
            tokens: [
                DesignToken(tier: .semantic, name: "color.canvas", dtcgType: "color", value: p.bgCanvas.hexString),
                DesignToken(tier: .semantic, name: "color.surface", dtcgType: "color", value: p.bgSurface.hexString),
                DesignToken(tier: .semantic, name: "color.text.primary", dtcgType: "color", value: p.textPrimary.hexString),
                DesignToken(tier: .semantic, name: "color.accent", dtcgType: "color", value: p.accent.hexString),
                DesignToken(tier: .primitive, name: "space.1", dtcgType: "spacing", value: "4px"),
                DesignToken(tier: .primitive, name: "space.2", dtcgType: "spacing", value: "8px"),
                DesignToken(tier: .primitive, name: "space.3", dtcgType: "spacing", value: "12px"),
                DesignToken(tier: .primitive, name: "space.4", dtcgType: "spacing", value: "16px"),
                DesignToken(tier: .primitive, name: "space.5", dtcgType: "spacing", value: "24px"),
                DesignToken(tier: .primitive, name: "radius.sm", dtcgType: "radius", value: "4px"),
                DesignToken(tier: .primitive, name: "radius.md", dtcgType: "radius", value: "8px"),
                DesignToken(tier: .primitive, name: "duration.fast", dtcgType: "duration", value: "120ms"),
                DesignToken(tier: .primitive, name: "ease.standard", dtcgType: "cubicBezier", value: "cubic-bezier(0.4, 0, 0.2, 1)")
            ],
            typeScale: [
                TypeScaleEntry(role: "Body", family: "System UI", sizePx: 14, weight: 400, lineHeightPct: 150)
            ],
            components: [],
            origin: nil
        )
    }

    /// Explicit opt-in starter template (never forced automatically on clean launch).
    public static func ferroCoreDefault() -> DesignSystemModel {
        DesignSystemModel(
            id: "ferro-core",
            name: "Ferro Core",
            version: "1.0.0",
            defaultTheme: "ferro",
            tagline: "Dark, dense and precision-aligned. Built for native developer tools.",
            overview: "Ferro Core pairs a deep steel canvas with high-contrast ink, crisp 1px hairlines, and a single forge-red primary accent reserved for one meaningful action per surface.",
            themesNotes: [
                "Dark is the default studio theme; Light is its daylight twin with deepened status and accent contrast.",
                "Every semantic color token keeps its name and role in both themes."
            ],
            voiceGuidelines: [
                "Write concise, literal, present-tense UI copy without exclamation marks.",
                "Preserve exact technical casing for identifiers, paths, and CLI flags."
            ],
            principles: [
                "At most 1 status badge and 1 category tag per row.",
                "Reserve solid primary accent fill for one CTA per surface.",
                "Preserve exact technical casing for paths, refs, and contracts.",
                "Maintain WCAG 2.1 AA contrast across all 6 official themes."
            ],
            tokens: [
                DesignToken(tier: .primitive, name: "palette.steel.950", dtcgType: "color", value: "#0b0d12"),
                DesignToken(tier: .primitive, name: "palette.steel.900", dtcgType: "color", value: "#131720"),
                DesignToken(tier: .primitive, name: "palette.steel.800", dtcgType: "color", value: "#1c212e"),
                DesignToken(tier: .primitive, name: "palette.forge.600", dtcgType: "color", value: "#dc2626"),
                DesignToken(tier: .primitive, name: "space.1", dtcgType: "spacing", value: "4px"),
                DesignToken(tier: .primitive, name: "space.2", dtcgType: "spacing", value: "8px"),
                DesignToken(tier: .primitive, name: "space.3", dtcgType: "spacing", value: "12px"),
                DesignToken(tier: .primitive, name: "space.4", dtcgType: "spacing", value: "16px"),
                DesignToken(tier: .primitive, name: "space.5", dtcgType: "spacing", value: "24px"),
                DesignToken(tier: .primitive, name: "space.6", dtcgType: "spacing", value: "32px"),
                DesignToken(tier: .primitive, name: "space.7", dtcgType: "spacing", value: "48px"),
                DesignToken(tier: .primitive, name: "space.8", dtcgType: "spacing", value: "64px"),
                DesignToken(tier: .primitive, name: "radius.none", dtcgType: "radius", value: "0px"),
                DesignToken(tier: .primitive, name: "radius.xs", dtcgType: "radius", value: "2px"),
                DesignToken(tier: .primitive, name: "radius.sm", dtcgType: "radius", value: "4px"),
                DesignToken(tier: .primitive, name: "radius.md", dtcgType: "radius", value: "8px"),
                DesignToken(tier: .primitive, name: "radius.lg", dtcgType: "radius", value: "16px"),
                DesignToken(tier: .primitive, name: "radius.pill", dtcgType: "radius", value: "999px"),
                DesignToken(tier: .primitive, name: "shadow.control", dtcgType: "shadow", value: "0 1px 2px rgba(0,0,0,0.28)"),
                DesignToken(tier: .primitive, name: "shadow.card", dtcgType: "shadow", value: "0 8px 24px rgba(0,0,0,0.36)"),
                DesignToken(tier: .primitive, name: "shadow.overlay", dtcgType: "shadow", value: "0 20px 48px rgba(0,0,0,0.48)"),
                DesignToken(tier: .primitive, name: "duration.micro", dtcgType: "duration", value: "90ms"),
                DesignToken(tier: .primitive, name: "duration.fast", dtcgType: "duration", value: "120ms"),
                DesignToken(tier: .primitive, name: "duration.base", dtcgType: "duration", value: "200ms"),
                DesignToken(tier: .primitive, name: "duration.slow", dtcgType: "duration", value: "400ms"),
                DesignToken(tier: .primitive, name: "duration.reveal", dtcgType: "duration", value: "600ms"),
                DesignToken(tier: .primitive, name: "ease.standard", dtcgType: "cubicBezier", value: "cubic-bezier(0.4, 0, 0.2, 1)"),
                DesignToken(tier: .primitive, name: "ease.out", dtcgType: "cubicBezier", value: "cubic-bezier(0, 0, 0.2, 1)"),
                DesignToken(tier: .primitive, name: "ease.exit", dtcgType: "cubicBezier", value: "cubic-bezier(0.4, 0, 1, 1)"),
                DesignToken(tier: .semantic, name: "color.canvas", dtcgType: "color", value: "#0b0d12"),
                DesignToken(tier: .semantic, name: "color.surface", dtcgType: "color", value: "#131720"),
                DesignToken(tier: .semantic, name: "color.elevated", dtcgType: "color", value: "#1c212e"),
                DesignToken(tier: .semantic, name: "color.border", dtcgType: "color", value: "#272e3f"),
                DesignToken(tier: .semantic, name: "color.text.primary", dtcgType: "color", value: "#f1f5f9"),
                DesignToken(tier: .semantic, name: "color.text.secondary", dtcgType: "color", value: "#a1adbf"),
                DesignToken(tier: .semantic, name: "color.accent", dtcgType: "color", value: "#dc2626"),
                DesignToken(tier: .component, name: "button.primary.bg", dtcgType: "color", value: "{color.accent}"),
                DesignToken(tier: .component, name: "input.border", dtcgType: "color", value: "#272e3f"),
                DesignToken(tier: .component, name: "card.radius", dtcgType: "radius", value: "8px")
            ],
            lightTokenOverrides: [
                "color.canvas": "#f8fafc",
                "color.surface": "#ffffff",
                "color.elevated": "#f1f5f9",
                "color.border": "#e2e8f0",
                "color.text.primary": "#0f172a",
                "color.text.secondary": "#475569",
                "color.accent": "#b91c1c"
            ],
            typeScale: [
                TypeScaleEntry(role: "Display", family: "Syne", sizePx: 32, weight: 700, lineHeightPct: 115),
                TypeScaleEntry(role: "Heading 1", family: "Syne", sizePx: 24, weight: 600, lineHeightPct: 120),
                TypeScaleEntry(role: "Heading 2", family: "System UI", sizePx: 18, weight: 600, lineHeightPct: 130),
                TypeScaleEntry(role: "Body", family: "System UI", sizePx: 14, weight: 400, lineHeightPct: 150),
                TypeScaleEntry(role: "Code", family: "IBM Plex Mono", sizePx: 12, weight: 400, lineHeightPct: 145)
            ],
            components: [
                ComponentSpec(name: "Button", tierLabel: "atom", states: ["default", "hover", "focus", "disabled"], collapsePx: 260, roleContract: "button"),
                ComponentSpec(name: "Input", tierLabel: "atom", states: ["default", "hover", "focus", "disabled", "error"], collapsePx: 260, roleContract: "textbox"),
                ComponentSpec(name: "Badge", tierLabel: "atom", states: ["default", "active"], collapsePx: 200, roleContract: "status"),
                ComponentSpec(name: "MetricCard", tierLabel: "molecule", states: ["default", "hover", "focus"], collapsePx: 360, roleContract: "region"),
                ComponentSpec(name: "NavBar", tierLabel: "organism", states: ["default", "active", "focus"], collapsePx: 480, roleContract: "navigation")
            ],
            exportTargets: ["ferro-ui", "dtcg-json", "tailwind-v4", "react-ts", "swiftui", "three-3d", "html-pdf", "widget-catalog"],
            origin: nil
        )
    }

    public func computeLockSha256() -> String {
        var canonical = "ferro-ds-lock-v1|\(id)|\(version)|\(defaultTheme)"
        if let origin {
            canonical += "|origin:\(origin.connector):\(origin.sourceId):\(origin.inheritanceMode.rawValue)"
        }
        for tok in tokens {
            canonical += "|\(tok.tier.rawValue):\(tok.name)=\(tok.value)"
        }
        let digest = SHA256.hash(data: Data(canonical.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public func dtcgJSON() -> String {
        var grouped: [String: [String: [String: String]]] = [
            "primitive": [:], "semantic": [:], "component": [:]
        ]
        for tok in tokens {
            grouped[tok.tier.rawValue]?[tok.name] = ["$type": tok.dtcgType, "$value": tok.value]
        }
        let data = (try? JSONSerialization.data(withJSONObject: grouped, options: [.prettyPrinted, .sortedKeys])) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    public func resolvedColorHex(named tokenName: String, lightMode: Bool = false, fallback: String) -> String {
        if lightMode, let ov = lightTokenOverrides[tokenName]?.trimmingCharacters(in: .whitespacesAndNewlines), ov.hasPrefix("#") {
            return ov
        }
        guard let tok = tokens.first(where: { $0.name == tokenName }) else { return fallback }
        let val = tok.value.trimmingCharacters(in: .whitespacesAndNewlines)
        if val.hasPrefix("{"), val.hasSuffix("}") {
            let ref = String(val.dropFirst().dropLast())
            return resolvedColorHex(named: ref, lightMode: lightMode, fallback: fallback)
        }
        return val.hasPrefix("#") ? val : fallback
    }

    public func saveBundle(to directoryURL: URL) throws -> String {
        let fm = FileManager.default
        let themesDir = directoryURL.appendingPathComponent("themes", isDirectory: true)
        let receiptsDir = directoryURL.appendingPathComponent("receipts", isDirectory: true)
        try fm.createDirectory(at: directoryURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.createDirectory(at: themesDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.createDirectory(at: receiptsDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: directoryURL.appendingPathComponent("design-system.json"), options: .atomic)
        try Data(dtcgJSON().utf8).write(to: directoryURL.appendingPathComponent("tokens.dtcg.json"), options: .atomic)

        let paletteID = ThemePaletteID(rawValue: defaultTheme) ?? .ferro
        let palette = ThemePalette.resolve(paletteID)
        let canvasHex = resolvedColorHex(named: "color.canvas", fallback: palette.bgCanvas.hexString)
        let accentHex = resolvedColorHex(named: "color.accent", fallback: palette.accent.hexString)
        let themeFilename = "\(paletteID.rawValue).ferro"
        let themeSource = """
        // Generated @ferro/theme@1 provider for "\(paletteID.rawValue)"
        namespace theme;
        pub fn resolve_\(paletteID.rawValue.replacingOccurrences(of: "-", with: "_"))_tokens() -> ThemeTokens {
            // bg_canvas: \(canvasHex) · accent: \(accentHex)
            resolve_theme_by_id("\(paletteID.rawValue)")
        }
        """
        try Data(themeSource.utf8).write(to: themesDir.appendingPathComponent(themeFilename), options: .atomic)

        let lock = computeLockSha256()
        try Data("\(lock)  design-system.json\n".utf8).write(to: receiptsDir.appendingPathComponent("lock.sha256"), options: .atomic)
        return lock
    }

    public static func loadBundle(from directoryURL: URL, verifyLock: Bool = true) throws -> DesignSystemModel {
        let manifestURL = directoryURL.appendingPathComponent("design-system.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw BundleLoadError.missingManifest(manifestURL.path)
        }
        let data = try Data(contentsOf: manifestURL)
        let model: DesignSystemModel
        do {
            model = try JSONDecoder().decode(DesignSystemModel.self, from: data)
        } catch {
            throw BundleLoadError.decodeFailed(error.localizedDescription)
        }
        if verifyLock {
            let lockURL = directoryURL.appendingPathComponent("receipts/lock.sha256")
            if let lockContent = try? String(contentsOf: lockURL, encoding: .utf8) {
                let expected = lockContent.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
                let actual = model.computeLockSha256()
                if !expected.isEmpty && expected != actual {
                    throw BundleLoadError.lockMismatch(expected: expected, actual: actual)
                }
            }
        }
        return model
    }
}

// MARK: - GitHub Projects, Connectors, Storage & Dead-Letter Queue

public struct LinkedRepo: Identifiable, Codable, Equatable, Sendable {
    public var id: String { fullName }
    public var fullName: String
    public var platformTarget: String
    public var syncPath: String
    public var localPath: String?
    public var syncStatus: String
    public var defaultBranch: String?
    public var openPrUrl: String?
    public var openPrNumber: Int?
    public var lastSyncedSha: String?
    public var syncMode: String

    public init(
        fullName: String,
        platformTarget: String,
        syncPath: String,
        localPath: String? = nil,
        syncStatus: String = "Pending check",
        defaultBranch: String? = nil,
        openPrUrl: String? = nil,
        openPrNumber: Int? = nil,
        lastSyncedSha: String? = nil,
        syncMode: String = "pr"
    ) {
        self.fullName = fullName
        self.platformTarget = platformTarget
        self.syncPath = syncPath
        self.localPath = localPath
        self.syncStatus = syncStatus
        self.defaultBranch = defaultBranch
        self.openPrUrl = openPrUrl
        self.openPrNumber = openPrNumber
        self.lastSyncedSha = lastSyncedSha
        self.syncMode = syncMode
    }
}

public struct GitHubOrg: Identifiable, Codable, Equatable, Sendable {
    public var id: String { login }
    public var login: String
    public var canCreateRepos: Bool
    public var role: String

    public init(login: String, canCreateRepos: Bool, role: String) {
        self.login = login
        self.canCreateRepos = canCreateRepos
        self.role = role
    }
}

public struct GitHubProject: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var designSystemId: String
    public var repos: [LinkedRepo]

    public init(id: String, name: String, designSystemId: String, repos: [LinkedRepo]) {
        self.id = id
        self.name = name
        self.designSystemId = designSystemId
        self.repos = repos
    }
}

public struct ConnectorRecord: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var authLabel: String
    public var status: String
    public var isConnected: Bool
    public var resourcesSummary: String
    public var mcpSource: String?

    public init(
        id: String,
        name: String,
        authLabel: String,
        status: String,
        isConnected: Bool,
        resourcesSummary: String,
        mcpSource: String? = nil
    ) {
        self.id = id
        self.name = name
        self.authLabel = authLabel
        self.status = status
        self.isConnected = isConnected
        self.resourcesSummary = resourcesSummary
        self.mcpSource = mcpSource
    }
}

public struct StorageProviderRecord: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var protocolLabel: String
    public var status: String
    public var isConnected: Bool
    public var requiresNetwork: Bool
    public var platformNote: String
    public var endpointURL: String?
    public var configuredRepo: String?

    public init(
        id: String,
        name: String,
        protocolLabel: String,
        status: String,
        isConnected: Bool,
        requiresNetwork: Bool,
        platformNote: String,
        endpointURL: String? = nil,
        configuredRepo: String? = nil
    ) {
        self.id = id
        self.name = name
        self.protocolLabel = protocolLabel
        self.status = status
        self.isConnected = isConnected
        self.requiresNetwork = requiresNetwork
        self.platformNote = platformNote
        self.endpointURL = endpointURL
        self.configuredRepo = configuredRepo
    }
}

public struct DeadLetterRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let providerId: String
    public let designSystemId: String?
    public var reason: String
    public var attemptCount: Int
    public var lastError: String?
    public let timestamp: Date

    public init(
        id: String,
        providerId: String,
        designSystemId: String? = nil,
        reason: String,
        attemptCount: Int = 1,
        lastError: String? = nil,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.providerId = providerId
        self.designSystemId = designSystemId
        self.reason = reason
        self.attemptCount = attemptCount
        self.lastError = lastError ?? reason
        self.timestamp = timestamp
    }
}

// MARK: - Harness Detection & Capability Routing

public struct DetectedModel: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let tag: String
    public let harnessId: String
    public let resolvedId: String?
    public let effortValues: [String]
    public let defaultEffort: String?

    public init(
        id: String,
        label: String,
        tag: String = "",
        harnessId: String,
        resolvedId: String? = nil,
        effortValues: [String] = [],
        defaultEffort: String? = nil
    ) {
        self.id = id
        self.label = label
        self.tag = tag
        self.harnessId = harnessId
        self.resolvedId = resolvedId
        self.effortValues = effortValues
        self.defaultEffort = defaultEffort
    }
}

public struct DetectedProviderGroup: Identifiable, Codable, Equatable, Sendable {
    public var id: String { provider }
    public let provider: String
    public let harnessName: String
    public let authSummary: String
    public let models: [DetectedModel]

    public init(provider: String, harnessName: String, authSummary: String, models: [DetectedModel]) {
        self.provider = provider
        self.harnessName = harnessName
        self.authSummary = authSummary
        self.models = models
    }
}

public enum ExecutionMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case autoParallel = "auto_parallel"
    case director = "director"

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .autoParallel: return "Auto-Parallel"
        case .director: return "Director"
        }
    }
}

public struct CapabilityRoute: Identifiable, Codable, Equatable, Sendable {
    public var id: String { specialty }
    public let specialty: String
    public let title: String
    public var providerId: String
    public let fallbackChain: [String]
    public var availability: String

    public init(specialty: String, title: String, providerId: String, fallbackChain: [String], availability: String) {
        self.specialty = specialty
        self.title = title
        self.providerId = providerId
        self.fallbackChain = fallbackChain
        self.availability = availability
    }
}

// MARK: - Bottom AI Assistant & Proposals

public struct DesignProposal: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let targetPalette: ThemePaletteID?
    public let tokenUpdates: [String: String]
    public var applied: Bool

    public init(
        id: String,
        title: String,
        detail: String,
        targetPalette: ThemePaletteID? = nil,
        tokenUpdates: [String: String] = [:],
        applied: Bool = false
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.targetPalette = targetPalette
        self.tokenUpdates = tokenUpdates
        self.applied = applied
    }
}

public struct AssistantMessage: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let isUser: Bool
    public let author: String
    public let modelLabel: String
    public let text: String
    public var proposal: DesignProposal?

    public init(id: String, isUser: Bool, author: String, modelLabel: String, text: String, proposal: DesignProposal? = nil) {
        self.id = id
        self.isUser = isUser
        self.author = author
        self.modelLabel = modelLabel
        self.text = text
        self.proposal = proposal
    }
}

public struct AuditEvent: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let timestamp: String
    public let category: String
    public let detail: String

    public init(id: String, timestamp: String, category: String, detail: String) {
        self.id = id
        self.timestamp = timestamp
        self.category = category
        self.detail = detail
    }
}

public struct ProcessPolicy: Codable, Equatable, Sendable {
    public var readOnlyDefault: Bool = true
    public var allowStorageSync: Bool = false
    public var allowConnectorNetwork: Bool = false
    public var allowLocal3dTools: Bool = false

    public init(
        readOnlyDefault: Bool = true,
        allowStorageSync: Bool = false,
        allowConnectorNetwork: Bool = false,
        allowLocal3dTools: Bool = false
    ) {
        self.readOnlyDefault = readOnlyDefault
        self.allowStorageSync = allowStorageSync
        self.allowConnectorNetwork = allowConnectorNetwork
        self.allowLocal3dTools = allowLocal3dTools
    }
}
