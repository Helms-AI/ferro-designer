import Foundation
import CryptoKit

// MARK: - Navigation & Workspace Surfaces

public enum StudioScreen: String, CaseIterable, Sendable, Identifiable {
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

public struct PaletteRGB: Equatable, Sendable {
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

public enum ThemePaletteID: String, CaseIterable, Sendable, Identifiable {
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
}

public struct ComponentSpec: Identifiable, Codable, Equatable, Sendable {
    public var id: String { name }
    public var name: String
    public var tierLabel: String
    public var states: [String]
    public var collapsePx: Int
    public var roleContract: String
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
}

public struct DesignSystemModel: Identifiable, Codable, Equatable, Sendable {
    public var schemaVersion: Int = 1
    public var id: String
    public var name: String
    public var version: String
    public var defaultTheme: String
    public var principles: [String]
    public var tokens: [DesignToken]
    public var typeScale: [TypeScaleEntry]
    public var components: [ComponentSpec]
    public var exportTargets: [String]
    public var origin: DesignSystemOrigin?

    public static func ferroCoreDefault() -> DesignSystemModel {
        DesignSystemModel(
            id: "ferro-core",
            name: "Ferro Core",
            version: "1.0.0",
            defaultTheme: "ferro",
            principles: [
                "At most 1 status badge and 1 category tag per row.",
                "Reserve solid primary accent fill for one CTA per surface.",
                "Preserve exact technical casing for paths, refs, and contracts.",
                "Maintain WCAG 2.1 AA contrast across all 6 official themes."
            ],
            tokens: [
                DesignToken(tier: .primitive, name: "palette.steel.950", dtcgType: "color", value: "#0b0d12"),
                DesignToken(tier: .primitive, name: "palette.steel.900", dtcgType: "color", value: "#131720"),
                DesignToken(tier: .primitive, name: "palette.forge.600", dtcgType: "color", value: "#dc2626"),
                DesignToken(tier: .primitive, name: "scale.space.4", dtcgType: "dimension", value: "16px"),
                DesignToken(tier: .semantic, name: "color.canvas", dtcgType: "color", value: "#0b0d12"),
                DesignToken(tier: .semantic, name: "color.surface", dtcgType: "color", value: "#131720"),
                DesignToken(tier: .semantic, name: "color.text.primary", dtcgType: "color", value: "#f1f5f9"),
                DesignToken(tier: .semantic, name: "color.accent", dtcgType: "color", value: "#dc2626"),
                DesignToken(tier: .component, name: "button.primary.bg", dtcgType: "color", value: "{color.accent}"),
                DesignToken(tier: .component, name: "input.border", dtcgType: "color", value: "#272e3f"),
                DesignToken(tier: .component, name: "card.radius", dtcgType: "dimension", value: "8px")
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
                ComponentSpec(name: "MetricCard", tierLabel: "molecule", states: ["default", "hover", "focus"], collapsePx: 360, roleContract: "region"),
                ComponentSpec(name: "NavBar", tierLabel: "organism", states: ["default", "active", "focus"], collapsePx: 480, roleContract: "navigation")
            ],
            exportTargets: ["ferro-ui", "dtcg-json", "tailwind-v4", "react-ts", "swiftui", "three-3d", "html-pdf", "gen-ui-catalog"],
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

    public func saveBundle(to directoryURL: URL) throws -> String {
        let fm = FileManager.default
        let themesDir = directoryURL.appendingPathComponent("themes", isDirectory: true)
        let receiptsDir = directoryURL.appendingPathComponent("receipts", isDirectory: true)
        try fm.createDirectory(at: themesDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: receiptsDir, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: directoryURL.appendingPathComponent("design-system.json"))
        try Data(dtcgJSON().utf8).write(to: directoryURL.appendingPathComponent("tokens.dtcg.json"))

        let palette = ThemePalette.resolve(ThemePaletteID(rawValue: defaultTheme) ?? .ferro)
        let themeSource = """
        // Generated @ferro/theme@1 provider for "\(palette.id.rawValue)"
        namespace theme;
        pub fn resolve_\(palette.id.rawValue.replacingOccurrences(of: "-", with: "_"))_tokens() -> ThemeTokens {
            // bg_canvas: \(palette.bgCanvas.hexString) · accent: \(palette.accent.hexString)
            resolve_theme_by_id("\(palette.id.rawValue)")
        }
        """
        try Data(themeSource.utf8).write(to: themesDir.appendingPathComponent("dark.ferro"))

        let lock = computeLockSha256()
        try Data("\(lock)  design-system.json\n".utf8).write(to: receiptsDir.appendingPathComponent("lock.sha256"))
        return lock
    }
}

// MARK: - GitHub Projects, Connectors, Storage & Dead-Letter Queue

public struct LinkedRepo: Identifiable, Equatable, Sendable {
    public var id: String { fullName }
    public var fullName: String
    public var platformTarget: String
    public var syncPath: String
    public var localPath: String?
    public var syncStatus: String
}

public struct GitHubOrg: Identifiable, Equatable, Sendable {
    public var id: String { login }
    public var login: String
    public var canCreateRepos: Bool
    public var role: String
}

public struct GitHubProject: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var designSystemId: String
    public var repos: [LinkedRepo]
}

public struct ConnectorRecord: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var authLabel: String
    public var status: String
    public var isConnected: Bool
    public var resourcesSummary: String
}

public struct StorageProviderRecord: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var protocolLabel: String
    public var status: String
    public var isConnected: Bool
    public var requiresNetwork: Bool
    public var platformNote: String
}

public struct DeadLetterRecord: Identifiable, Equatable, Sendable {
    public let id: String
    public let providerId: String
    public let reason: String
    public let timestamp: Date
}

// MARK: - Harness Detection & Capability Routing

public struct DetectedModel: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let tag: String
    public let harnessId: String
}

public struct DetectedProviderGroup: Identifiable, Equatable, Sendable {
    public var id: String { provider }
    public let provider: String
    public let harnessName: String
    public let authSummary: String
    public let models: [DetectedModel]
}

public enum ExecutionMode: String, CaseIterable, Sendable, Identifiable {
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

public struct CapabilityRoute: Identifiable, Equatable, Sendable {
    public var id: String { specialty }
    public let specialty: String
    public let title: String
    public var providerId: String
    public let fallbackChain: [String]
    public let availability: String
}

// MARK: - Asset Forge (Progressive 4-Stage Live 3D)

public enum AssetForgePreset: String, CaseIterable, Sendable, Identifiable {
    case ssd
    case synth
    case prism

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .ssd: return "Titanium SSD"
        case .synth: return "Acoustic Synth"
        case .prism: return "Prism Emblem"
        }
    }
}

public enum ForgeRenderPass: String, CaseIterable, Sendable, Identifiable {
    case pbr
    case wireframe
    case clay
    case normals
    case split

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .pbr: return "PBR"
        case .wireframe: return "Wireframe"
        case .clay: return "Clay"
        case .normals: return "Normals"
        case .split: return "Split 2D/3D"
        }
    }
}

public enum ForgeCameraPreset: String, CaseIterable, Sendable, Identifiable {
    case iso
    case front
    case top
    case turntable

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .iso: return "Iso"
        case .front: return "Front"
        case .top: return "Top"
        case .turntable: return "Turntable"
        }
    }
}

public enum ForgeStage: Int, CaseIterable, Sendable, Identifiable {
    case spatialScaffold = 1
    case liveGeometry = 2
    case paletteLockedPBR = 3
    case parametricBinding = 4

    public var id: Int { rawValue }
    public var shortLabel: String { "v\(rawValue)" }
    public var title: String {
        switch self {
        case .spatialScaffold: return "Spatial Scaffold"
        case .liveGeometry: return "Live Geometry"
        case .paletteLockedPBR: return "Palette-Locked PBR"
        case .parametricBinding: return "Parametric Binding"
        }
    }
    public var coreSlug: String {
        switch self {
        case .spatialScaffold: return "spatial_scaffold"
        case .liveGeometry: return "live_geometry"
        case .paletteLockedPBR: return "palette_locked_pbr"
        case .parametricBinding: return "parametric_binding"
        }
    }
}

// MARK: - Bottom AI Assistant & Proposals

public struct DesignProposal: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let targetPalette: ThemePaletteID?
    public var applied: Bool
}

public struct AssistantMessage: Identifiable, Equatable, Sendable {
    public let id: String
    public let isUser: Bool
    public let author: String
    public let modelLabel: String
    public let text: String
    public var proposal: DesignProposal?
}

public struct AuditEvent: Identifiable, Equatable, Sendable {
    public let id: String
    public let timestamp: String
    public let category: String
    public let detail: String
}

public struct ProcessPolicy: Equatable, Sendable {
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
