import Foundation
import CryptoKit

// MARK: - Navigation & Workspace Surfaces

public enum StudioScreen: String, CaseIterable, Codable, Sendable, Identifiable {
    case projects
    case designSystem
    case appDesigner
    case assetForge
    case brand
    case knowledge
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
        case .brand: return "Brand"
        case .knowledge: return "Knowledge"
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
        case .brand: return "brand"
        case .knowledge: return "knowledge"
        case .router: return "router"
        case .connectors: return "connectors"
        case .storage: return "storage"
        case .cliMcp: return "cli-mcp"
        }
    }

    public var isPrimaryTab: Bool {
        switch self {
        case .projects, .designSystem, .appDesigner, .assetForge, .brand, .knowledge: return true
        default: return false
        }
    }
}

// MARK: - 7 Official @ferro/theme@2 Palettes & Exact WCAG 2.1 Contrast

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
    case cobalt
    case cobaltLight = "cobalt-light"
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
    /// Color for small words and links in the accent color. Use `accent` for icons, fills, borders and focus rings.
    public let accentText: PaletteRGB
    public let success: PaletteRGB
    public let warning: PaletteRGB
    public let danger: PaletteRGB
    public let radiusSm: CGFloat

    public init(
        id: ThemePaletteID,
        name: String,
        isDark: Bool,
        bgCanvas: PaletteRGB,
        bgSurface: PaletteRGB,
        bgElevated: PaletteRGB,
        borderSubtle: PaletteRGB,
        borderStrong: PaletteRGB,
        textPrimary: PaletteRGB,
        textSecondary: PaletteRGB,
        textMuted: PaletteRGB,
        accent: PaletteRGB,
        accentFg: PaletteRGB,
        success: PaletteRGB,
        warning: PaletteRGB,
        danger: PaletteRGB,
        radiusSm: CGFloat,
        accentText: PaletteRGB? = nil
    ) {
        self.id = id
        self.name = name
        self.isDark = isDark
        self.bgCanvas = bgCanvas
        self.bgSurface = bgSurface
        self.bgElevated = bgElevated
        self.borderSubtle = borderSubtle
        self.borderStrong = borderStrong
        self.textPrimary = textPrimary
        self.textSecondary = textSecondary
        self.textMuted = textMuted
        self.accent = accent
        self.accentFg = accentFg
        self.accentText = accentText ?? Self.readableAccentText(
            accent: accent, accentFg: accentFg, text: textPrimary,
            canvas: bgCanvas, surface: bgSurface, elevated: bgElevated, isDark: isDark
        )
        self.success = success
        self.warning = warning
        self.danger = danger
        self.radiusSm = radiusSm
    }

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
                danger: PaletteRGB(hex: "#f87171"), radiusSm: 4,
                accentText: PaletteRGB(hex: "#ff978b")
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
        case .cobalt:
            return ThemePalette(
                id: .cobalt, name: "Cobalt", isDark: true,
                bgCanvas: PaletteRGB(hex: "#090d16"), bgSurface: PaletteRGB(hex: "#111827"),
                bgElevated: PaletteRGB(hex: "#1c2538"), borderSubtle: PaletteRGB(hex: "#263248"),
                borderStrong: PaletteRGB(hex: "#3f5273"), textPrimary: PaletteRGB(hex: "#f1f5f9"),
                textSecondary: PaletteRGB(hex: "#a5b4cf"), textMuted: PaletteRGB(hex: "#7b8ba6"),
                accent: PaletteRGB(hex: "#60a5fa"), accentFg: PaletteRGB(hex: "#07101f"),
                success: PaletteRGB(hex: "#22c55e"), warning: PaletteRGB(hex: "#f59e0b"),
                danger: PaletteRGB(hex: "#ef4444"), radiusSm: 4
            )
        case .cobaltLight:
            return ThemePalette(
                id: .cobaltLight, name: "Cobalt Light", isDark: false,
                bgCanvas: PaletteRGB(hex: "#f3f8ff"), bgSurface: PaletteRGB(hex: "#ffffff"),
                bgElevated: PaletteRGB(hex: "#e6effc"), borderSubtle: PaletteRGB(hex: "#c9d8ef"),
                borderStrong: PaletteRGB(hex: "#6e80a3"), textPrimary: PaletteRGB(hex: "#080f20"),
                textSecondary: PaletteRGB(hex: "#33435f"), textMuted: PaletteRGB(hex: "#4f6185"),
                accent: PaletteRGB(hex: "#1647ac"), accentFg: PaletteRGB(hex: "#ffffff"),
                success: PaletteRGB(hex: "#006e5e"), warning: PaletteRGB(hex: "#7f5e00"),
                danger: PaletteRGB(hex: "#b4234a"), radiusSm: 4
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
    public var usage: String
    public var cssVar: String
    public var group: String

    public init(
        tier: TokenTier,
        name: String,
        dtcgType: String,
        value: String,
        usage: String = "",
        cssVar: String = "",
        group: String = ""
    ) {
        self.tier = tier
        self.name = name
        self.dtcgType = dtcgType
        self.value = value
        self.usage = usage
        self.cssVar = cssVar
        self.group = group
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.tier = (try? c.decodeIfPresent(TokenTier.self, forKey: .tier)) ?? .semantic
        self.name = try c.decode(String.self, forKey: .name)
        self.dtcgType = (try? c.decodeIfPresent(String.self, forKey: .dtcgType)) ?? "dimension"
        self.value = (try? c.decodeIfPresent(String.self, forKey: .value)) ?? ""
        self.usage = (try? c.decodeIfPresent(String.self, forKey: .usage)) ?? ""
        self.cssVar = (try? c.decodeIfPresent(String.self, forKey: .cssVar)) ?? ""
        self.group = (try? c.decodeIfPresent(String.self, forKey: .group)) ?? ""
    }
}

public struct TypeScaleEntry: Identifiable, Codable, Equatable, Sendable {
    public var id: String { role }
    public var role: String
    public var family: String
    public var sizePx: Int
    public var weight: Int
    public var lineHeightPct: Int
    public var cssVar: String
    public var tracking: String
    public var usage: String
    public var isUppercase: Bool
    public var fontCategory: String
    public var fluidClamp: String
    public var tabularNums: Bool
    public var maxMeasureCh: Int?

    public init(
        role: String,
        family: String,
        sizePx: Int,
        weight: Int,
        lineHeightPct: Int,
        cssVar: String = "",
        tracking: String = "",
        usage: String = "",
        isUppercase: Bool = false,
        fontCategory: String = "sans",
        fluidClamp: String = "",
        tabularNums: Bool = false,
        maxMeasureCh: Int? = nil
    ) {
        self.role = role
        self.family = family
        self.sizePx = sizePx
        self.weight = weight
        self.lineHeightPct = lineHeightPct
        self.cssVar = cssVar
        self.tracking = tracking
        self.usage = usage
        self.isUppercase = isUppercase
        self.fontCategory = fontCategory
        self.fluidClamp = fluidClamp
        self.tabularNums = tabularNums
        self.maxMeasureCh = maxMeasureCh
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.role = try c.decode(String.self, forKey: .role)
        self.family = (try? c.decodeIfPresent(String.self, forKey: .family)) ?? "System UI"
        self.sizePx = (try? c.decodeIfPresent(Int.self, forKey: .sizePx)) ?? 14
        self.weight = (try? c.decodeIfPresent(Int.self, forKey: .weight)) ?? 400
        self.lineHeightPct = (try? c.decodeIfPresent(Int.self, forKey: .lineHeightPct)) ?? 145
        self.cssVar = (try? c.decodeIfPresent(String.self, forKey: .cssVar)) ?? ""
        self.tracking = (try? c.decodeIfPresent(String.self, forKey: .tracking)) ?? ""
        self.usage = (try? c.decodeIfPresent(String.self, forKey: .usage)) ?? ""
        self.isUppercase = (try? c.decodeIfPresent(Bool.self, forKey: .isUppercase)) ?? false
        self.fontCategory = (try? c.decodeIfPresent(String.self, forKey: .fontCategory)) ?? "sans"
        self.fluidClamp = (try? c.decodeIfPresent(String.self, forKey: .fluidClamp)) ?? ""
        self.tabularNums = (try? c.decodeIfPresent(Bool.self, forKey: .tabularNums)) ?? false
        self.maxMeasureCh = try? c.decodeIfPresent(Int.self, forKey: .maxMeasureCh)
    }

    /// Generates a CSS `clamp(minRem, interceptRem + slopeVw, maxRem)` fluid type expression.
    public static func fluidClampExpression(
        minPx: Double,
        maxPx: Double,
        minViewportPx: Double = 360,
        maxViewportPx: Double = 1440
    ) -> String {
        func format(_ value: Double) -> String {
            let rounded = (value * 1000.0).rounded() / 1000.0
            if rounded == rounded.rounded() {
                return String(Int(rounded))
            }
            var str = String(format: "%.3f", rounded)
            while str.hasSuffix("0") { str.removeLast() }
            if str.hasSuffix(".") { str.removeLast() }
            return str
        }
        let low = min(minPx, maxPx)
        let high = max(minPx, maxPx)
        let minRem = low / 16.0
        let maxRem = high / 16.0
        guard maxViewportPx > minViewportPx, high > low else {
            return "\(format(minRem))rem"
        }
        let slope = (high - low) / (maxViewportPx - minViewportPx)
        let interceptRem = (low - slope * minViewportPx) / 16.0
        let slopeVw = slope * 100.0
        let sign = interceptRem >= 0 ? "+" : "-"
        return "clamp(\(format(minRem))rem, \(format(abs(interceptRem)))rem \(sign) \(format(slopeVw))vw, \(format(maxRem))rem)"
    }
}

public struct ComponentSpec: Identifiable, Codable, Equatable, Sendable {
    public var id: String { name }
    public var name: String
    public var tierLabel: String
    public var states: [String]
    public var collapsePx: Int
    public var roleContract: String
    public var group: String
    public var summary: String
    public var ferroUIControlId: String
    public var previewRelativePath: String?
    public var cardHeight: Int?
    public var cardWidth: Int?
    /// The component's HTML and CSS. Nil while it is a contract only.
    public var definition: ComponentDefinition?

    public init(
        name: String,
        tierLabel: String,
        states: [String],
        collapsePx: Int,
        roleContract: String,
        group: String = "Core",
        summary: String = "",
        ferroUIControlId: String = "",
        previewRelativePath: String? = nil,
        cardHeight: Int? = nil,
        cardWidth: Int? = nil,
        definition: ComponentDefinition? = nil
    ) {
        self.name = name
        self.tierLabel = tierLabel
        self.states = states
        self.collapsePx = collapsePx
        self.roleContract = roleContract
        self.group = group
        self.summary = summary
        self.ferroUIControlId = ferroUIControlId
        self.previewRelativePath = previewRelativePath
        self.cardHeight = cardHeight
        self.cardWidth = cardWidth
        self.definition = definition
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try c.decode(String.self, forKey: .name)
        self.tierLabel = (try? c.decodeIfPresent(String.self, forKey: .tierLabel)) ?? "molecule"
        self.states = (try? c.decodeIfPresent([String].self, forKey: .states)) ?? ["default", "hover", "focus", "disabled"]
        self.collapsePx = (try? c.decodeIfPresent(Int.self, forKey: .collapsePx)) ?? 320
        self.roleContract = (try? c.decodeIfPresent(String.self, forKey: .roleContract)) ?? self.name.lowercased()
        self.group = (try? c.decodeIfPresent(String.self, forKey: .group)) ?? "Core"
        self.summary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? ""
        self.ferroUIControlId = (try? c.decodeIfPresent(String.self, forKey: .ferroUIControlId)) ?? ""
        self.previewRelativePath = try? c.decodeIfPresent(String.self, forKey: .previewRelativePath)
        self.cardHeight = try? c.decodeIfPresent(Int.self, forKey: .cardHeight)
        self.cardWidth = try? c.decodeIfPresent(Int.self, forKey: .cardWidth)
        self.definition = try? c.decodeIfPresent(ComponentDefinition.self, forKey: .definition)
    }
}

public struct DesignMotionEffect: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var whereLabel: String
    public var whenTrigger: String
    public var whatHappens: String
    public var category: String

    public init(
        id: String,
        whereLabel: String,
        whenTrigger: String,
        whatHappens: String,
        category: String = "Effects"
    ) {
        self.id = id
        self.whereLabel = whereLabel
        self.whenTrigger = whenTrigger
        self.whatHappens = whatHappens
        self.category = category
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        self.whereLabel = (try? c.decodeIfPresent(String.self, forKey: .whereLabel)) ?? ""
        self.whenTrigger = (try? c.decodeIfPresent(String.self, forKey: .whenTrigger)) ?? ""
        self.whatHappens = (try? c.decodeIfPresent(String.self, forKey: .whatHappens)) ?? ""
        self.category = (try? c.decodeIfPresent(String.self, forKey: .category)) ?? "Effects"
    }
}

public struct DesignAtAGlanceRow: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var label: String
    public var detail: String

    public init(id: String, label: String, detail: String) {
        self.id = id
        self.label = label
        self.detail = detail
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        self.label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? ""
        self.detail = (try? c.decodeIfPresent(String.self, forKey: .detail)) ?? ""
    }
}

// MARK: - Generic Component -> Canonical ferro-ui Control Mapper

public enum FerroUIControlMapper {
    public static func controlId(for spec: ComponentSpec) -> String {
        if !spec.ferroUIControlId.isEmpty { return spec.ferroUIControlId }
        return controlId(forName: spec.name, group: spec.group, roleContract: spec.roleContract)
    }

    public static func controlId(
        forName rawName: String,
        group rawGroup: String = "",
        roleContract rawRole: String = "",
        path rawPath: String = ""
    ) -> String {
        let normalized = rawName.lowercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: " ", with: "")
        let group = rawGroup.lowercased()
        let role = rawRole.lowercased()
        let path = rawPath.lowercased()

        // Exact canonical matches
        let exactMap: [String: String] = [
            "button": "UiButton",
            "uibutton": "UiButton",
            "iconbutton": "UiButton",
            "linkbutton": "UiButton",
            "segmentedcontrol": "SegmentedControl",
            "filtertabs": "SegmentedControl",
            "tabrail": "SegmentedControl",
            "tabrailcontainer": "SegmentedControl",
            "verticaltabs": "SegmentedControl",
            "installcommand": "InstallCommand",
            "inlineconfirm": "InlineConfirm",
            "toggle": "UiToggle",
            "switch": "UiToggle",
            "uitoggle": "UiToggle",
            "select": "UiPicker",
            "picker": "UiPicker",
            "uipicker": "UiPicker",
            "dropdown": "UiPicker",
            "popovermenu": "UiPicker",
            "statuslight": "StatusLight",
            "statedot": "StatusLight",
            "statusnote": "StatusBanner",
            "statusbanner": "StatusBanner",
            "noticebar": "StatusBanner",
            "gapnotice": "StatusBanner",
            "emptystate": "StatusBanner",
            "tag": "UiBadge",
            "badge": "UiBadge",
            "uibadge": "UiBadge",
            "statepill": "UiBadge",
            "kind": "KindChip",
            "kindchip": "KindChip",
            "chip": "KindChip",
            "toast": "ToastItem",
            "toastitem": "ToastItem",
            "noticebell": "ToastItem",
            "skeleton": "Skeleton",
            "node": "SignalNode",
            "signalnode": "SignalNode",
            "marker": "RouteMarker",
            "routemarker": "RouteMarker",
            "siteheader": "SiteHeader",
            "header": "SiteHeader",
            "appshell": "SiteHeader",
            "sitefooter": "SiteFooter",
            "footer": "SiteFooter",
            "breadcrumbs": "Breadcrumbs",
            "breadcrumb": "Breadcrumbs",
            "statusbar": "StatusBar",
            "label": "SectionLabel",
            "sectionlabel": "SectionLabel",
            "sectionheading": "SectionLabel",
            "sectiontitle": "SectionLabel",
            "eyebrow": "SectionLabel",
            "pagehead": "SectionLabel",
            "field": "FormField",
            "formfield": "FormField",
            "input": "FormField",
            "textfield": "FormField",
            "linkfield": "FormField",
            "textarea": "TextArea",
            "composer": "PromptComposer",
            "promptcomposer": "PromptComposer",
            "panel": "UiCard",
            "card": "UiCard",
            "uicard": "UiCard",
            "surface": "UiCard",
            "suggestioncard": "UiCard",
            "pillarcard": "ProjectCard",
            "servicecard": "ProjectCard",
            "newscard": "ProjectCard",
            "teamcard": "ProjectCard",
            "featurecard": "ProjectCard",
            "connectiontile": "UiCard",
            "widgetsurface": "UiCard",
            "widgetframe": "UiCard",
            "projectcard": "ProjectCard",
            "datatable": "DataTable",
            "table": "DataTable",
            "repolist": "DataTable",
            "sourcelist": "DataTable",
            "factlist": "DataTable",
            "recordrow": "DataTable",
            "recordviews": "DataTable",
            "statusgrid": "DataTable",
            "facts": "SplitMetricStripFrame",
            "statcounter": "SplitMetricStripFrame",
            "kpitile": "SplitMetricStripFrame",
            "figure": "SplitMetricStripFrame",
            "accordion": "Accordion",
            "disclosure": "Accordion",
            "attentionlist": "SplitAlertStackFrame",
            "alertstack": "SplitAlertStackFrame",
            "brandmark": "BrandMark",
            "logo": "BrandMark",
            "productmark": "ProductMark",
            "avatar": "AvatarItem",
            "avataritem": "AvatarItem",
            "fingerprint": "FingerprintBadge",
            "fingerprintbadge": "FingerprintBadge",
            "console": "Console",
            "terminal": "Console",
            "envelope": "EnvelopeCard",
            "envelopecard": "EnvelopeCard",
            "agentstage": "AgentStage",
            "reveal": "RevealBlock",
            "revealblock": "RevealBlock"
        ]
        if let mapped = exactMap[normalized] {
            return mapped
        }

        // Suffix / keyword patterns across arbitrary design systems
        if normalized.contains("skeleton") { return "Skeleton" }
        if normalized.contains("button") || normalized.hasSuffix("btn") || role == "button" { return "UiButton" }
        if normalized.contains("segmented") || normalized.contains("tab") || role == "tablist" { return "SegmentedControl" }
        if normalized.contains("install") || normalized.contains("copycommand") { return "InstallCommand" }
        if normalized.contains("confirm") { return "InlineConfirm" }
        if normalized.contains("toggle") || normalized.contains("switch") || role == "switch" { return "UiToggle" }
        if normalized.contains("select") || normalized.contains("picker") || normalized.contains("dropdown") || normalized.contains("combobox") || normalized.contains("menu") { return "UiPicker" }
        if normalized.contains("statuslight") || normalized.contains("statedot") || normalized.contains("led") { return "StatusLight" }
        if normalized.contains("banner") || normalized.contains("notice") || normalized.contains("callout") || normalized.contains("alert") { return "StatusBanner" }
        if normalized.contains("toast") || normalized.contains("snackbar") { return "ToastItem" }
        if normalized.contains("kind") || normalized.contains("chip") { return "KindChip" }
        if normalized.contains("badge") || normalized.contains("pill") || normalized.contains("tag") { return "UiBadge" }
        if normalized.contains("breadcrumb") { return "Breadcrumbs" }
        if normalized.contains("statusbar") { return "StatusBar" }
        if normalized.contains("header") || normalized.contains("navbar") || normalized.contains("topbar") || role == "navigation" { return "SiteHeader" }
        if normalized.contains("footer") { return "SiteFooter" }
        if normalized.contains("textarea") || normalized.contains("multiline") { return "TextArea" }
        if normalized.contains("composer") || normalized.contains("prompt") { return "PromptComposer" }
        if normalized.contains("input") || normalized.contains("field") || role == "textbox" { return "FormField" }
        if normalized.contains("projectcard") { return "ProjectCard" }
        if normalized.contains("table") || normalized.contains("datagrid") || normalized.contains("list") { return "DataTable" }
        if normalized.contains("stat") || normalized.contains("kpi") || normalized.contains("metric") || normalized.contains("fact") { return "SplitMetricStripFrame" }
        if normalized.contains("accordion") || normalized.contains("disclosure") || normalized.contains("collapse") { return "Accordion" }
        if normalized.contains("attention") { return "SplitAlertStackFrame" }
        if normalized.contains("productmark") { return "ProductMark" }
        if normalized.contains("logo") || normalized.contains("brandmark") { return "BrandMark" }
        if normalized.contains("avatar") { return "AvatarItem" }
        if normalized.contains("fingerprint") { return "FingerprintBadge" }
        if normalized.contains("console") || normalized.contains("terminal") { return "Console" }
        if normalized.contains("envelope") { return "EnvelopeCard" }
        if normalized.contains("agentstage") || normalized.contains("stage") { return "AgentStage" }
        if normalized.contains("reveal") || group == "motion" { return "RevealBlock" }
        if normalized.contains("heading") || normalized.contains("eyebrow") || normalized.contains("label") || normalized.contains("title") { return "SectionLabel" }
        if normalized.contains("panel") || normalized.contains("card") || normalized.contains("tile") || path.contains("/cards/") { return "UiCard" }
        if normalized.contains("node") { return "SignalNode" }
        if normalized.contains("marker") { return "RouteMarker" }

        return "GenericCard"
    }

    /// Maps a canonical `ferro-ui` control ID (or `ComponentSpec`) to the exact snake_case
    /// ID in `Helms-AI/ferro-ui` `ds_catalog_ids()` (PR #68), or `nil` for built-in core controls.
    public static func dsCatalogId(for spec: ComponentSpec) -> String? {
        dsCatalogId(forControlId: controlId(for: spec))
    }

    public static func dsCatalogId(forControlId controlId: String) -> String? {
        switch controlId {
        case "SegmentedControl": return "segmented_control"
        case "StatusLight": return "status_light"
        case "InstallCommand": return "install_command"
        case "InlineConfirm": return "inline_confirm"
        case "SiteHeader": return "site_header"
        case "SiteFooter": return "site_footer"
        case "ProjectCard": return "project_card"
        case "KindChip": return "kind_chip"
        case "SectionLabel": return "section_label"
        case "SignalNode": return "signal_node"
        case "RouteMarker": return "route_marker"
        case "BrandMark": return "brand_mark"
        case "ProductMark": return "product_mark"
        case "FingerprintBadge": return "fingerprint_badge"
        case "EnvelopeCard": return "envelope_card"
        case "AgentStage": return "agent_stage"
        case "RevealBlock": return "reveal_block"
        case "SplitMetricStripFrame": return "stat_counter"
        default: return nil
        }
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

public struct DesignReferenceAttachment: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let source: String
    public let title: String
    public let urlOrPath: String
    public let notes: String
    public let targetScope: String
    public let attachedAt: String

    public init(
        id: String = UUID().uuidString,
        source: String,
        title: String,
        urlOrPath: String,
        notes: String = "",
        targetScope: String = "system",
        attachedAt: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.id = id
        self.source = source
        self.title = title
        self.urlOrPath = urlOrPath
        self.notes = notes
        self.targetScope = targetScope
        self.attachedAt = attachedAt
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
    public var atAGlance: [DesignAtAGlanceRow]
    public var themesNotes: [String]
    public var voiceGuidelines: [String]
    public var principles: [String]
    public var motionRules: [String]
    public var motionEffects: [DesignMotionEffect]
    public var fontFamilies: [String: String]
    public var tokens: [DesignToken]
    public var lightTokenOverrides: [String: String]
    public var lightShadowOverrides: [String: String]
    public var darkTokenOverrides: [String: String]
    /// The values of the high-contrast variant, by token name. A token without a value here keeps its dark value.
    /// Empty when the system has no high-contrast variant.
    public var highContrastTokenOverrides: [String: String]
    public var typeScale: [TypeScaleEntry]
    public var components: [ComponentSpec]
    public var assets: [DesignAssetEntry]
    public var guidelineCards: [DesignGuidelineCard]
    public var coverArtRelativePath: String?
    public var exportTargets: [String]
    public var origin: DesignSystemOrigin?
    public var references: [DesignReferenceAttachment]
    public var surfaceElevation: [SurfaceElevationStep]
    public var zIndexLayers: [ZIndexLayerToken]
    public var layoutGrid: LayoutGridSpec
    public var densityProfile: DensityProfile
    public var interactionStates: InteractionStateSpec
    public var guardrails: DesignGuardrailsPolicy
    public var iconography: IconographySpec
    public var motionStudio: MotionStudioSpec
    public var dataViz: DataVizSpec
    public var microcopyRules: MicrocopyRuleSpec

    public init(
        schemaVersion: Int = 1,
        id: String,
        name: String,
        version: String,
        defaultTheme: String,
        tagline: String = "",
        overview: String = "",
        atAGlance: [DesignAtAGlanceRow] = [],
        themesNotes: [String] = [],
        voiceGuidelines: [String] = [],
        principles: [String],
        motionRules: [String] = [],
        motionEffects: [DesignMotionEffect] = [],
        fontFamilies: [String: String] = [:],
        tokens: [DesignToken],
        lightTokenOverrides: [String: String] = [:],
        lightShadowOverrides: [String: String] = [:],
        darkTokenOverrides: [String: String] = [:],
        highContrastTokenOverrides: [String: String] = [:],
        typeScale: [TypeScaleEntry],
        components: [ComponentSpec],
        assets: [DesignAssetEntry] = [],
        guidelineCards: [DesignGuidelineCard] = [],
        coverArtRelativePath: String? = nil,
        exportTargets: [String] = ["ferro-ui", "dtcg-json", "tailwind-v4", "react-ts", "swiftui", "three-3d", "html-pdf", "widget-catalog"],
        origin: DesignSystemOrigin? = nil,
        references: [DesignReferenceAttachment] = [],
        surfaceElevation: [SurfaceElevationStep] = SurfaceElevationStep.defaults,
        zIndexLayers: [ZIndexLayerToken] = ZIndexLayerToken.defaults,
        layoutGrid: LayoutGridSpec = .defaults,
        densityProfile: DensityProfile = .default,
        interactionStates: InteractionStateSpec = .defaults,
        guardrails: DesignGuardrailsPolicy = .defaults,
        iconography: IconographySpec = .defaults,
        motionStudio: MotionStudioSpec = .defaults,
        dataViz: DataVizSpec = .defaults,
        microcopyRules: MicrocopyRuleSpec = .defaults
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.version = version
        self.defaultTheme = defaultTheme
        self.tagline = tagline
        self.overview = overview
        self.atAGlance = atAGlance
        self.themesNotes = themesNotes
        self.voiceGuidelines = voiceGuidelines
        self.principles = principles
        self.motionRules = motionRules
        self.motionEffects = motionEffects
        self.fontFamilies = fontFamilies
        self.tokens = tokens
        self.lightTokenOverrides = lightTokenOverrides
        self.lightShadowOverrides = lightShadowOverrides
        self.darkTokenOverrides = darkTokenOverrides
        self.highContrastTokenOverrides = highContrastTokenOverrides
        self.typeScale = typeScale
        self.components = components
        self.assets = assets
        self.guidelineCards = guidelineCards
        self.coverArtRelativePath = coverArtRelativePath
        self.exportTargets = exportTargets
        self.origin = origin
        self.references = references
        self.surfaceElevation = surfaceElevation
        self.zIndexLayers = zIndexLayers
        self.layoutGrid = layoutGrid
        self.densityProfile = densityProfile
        self.interactionStates = interactionStates
        self.guardrails = guardrails
        self.iconography = iconography
        self.motionStudio = motionStudio
        self.dataViz = dataViz
        self.microcopyRules = microcopyRules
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
        self.atAGlance = (try? c.decodeIfPresent([DesignAtAGlanceRow].self, forKey: .atAGlance)) ?? []
        self.themesNotes = (try? c.decodeIfPresent([String].self, forKey: .themesNotes)) ?? []
        self.voiceGuidelines = (try? c.decodeIfPresent([String].self, forKey: .voiceGuidelines)) ?? []
        self.principles = (try? c.decodeIfPresent([String].self, forKey: .principles)) ?? []
        self.motionRules = (try? c.decodeIfPresent([String].self, forKey: .motionRules)) ?? []
        self.motionEffects = (try? c.decodeIfPresent([DesignMotionEffect].self, forKey: .motionEffects)) ?? []
        self.fontFamilies = (try? c.decodeIfPresent([String: String].self, forKey: .fontFamilies)) ?? [:]
        self.tokens = (try? c.decodeIfPresent([DesignToken].self, forKey: .tokens)) ?? []
        self.lightTokenOverrides = (try? c.decodeIfPresent([String: String].self, forKey: .lightTokenOverrides)) ?? [:]
        self.lightShadowOverrides = (try? c.decodeIfPresent([String: String].self, forKey: .lightShadowOverrides)) ?? [:]
        self.darkTokenOverrides = (try? c.decodeIfPresent([String: String].self, forKey: .darkTokenOverrides)) ?? [:]
        self.highContrastTokenOverrides = (try? c.decodeIfPresent([String: String].self, forKey: .highContrastTokenOverrides)) ?? [:]
        self.typeScale = (try? c.decodeIfPresent([TypeScaleEntry].self, forKey: .typeScale)) ?? []
        self.components = (try? c.decodeIfPresent([ComponentSpec].self, forKey: .components)) ?? []
        self.assets = (try? c.decodeIfPresent([DesignAssetEntry].self, forKey: .assets)) ?? []
        self.guidelineCards = (try? c.decodeIfPresent([DesignGuidelineCard].self, forKey: .guidelineCards)) ?? []
        self.coverArtRelativePath = try? c.decodeIfPresent(String.self, forKey: .coverArtRelativePath)
        self.exportTargets = (try? c.decodeIfPresent([String].self, forKey: .exportTargets)) ?? ["ferro-ui", "dtcg-json", "tailwind-v4", "react-ts", "swiftui", "three-3d", "html-pdf", "widget-catalog"]
        self.origin = try? c.decodeIfPresent(DesignSystemOrigin.self, forKey: .origin)
        self.references = (try? c.decodeIfPresent([DesignReferenceAttachment].self, forKey: .references)) ?? []
        self.surfaceElevation = (try? c.decodeIfPresent([SurfaceElevationStep].self, forKey: .surfaceElevation)) ?? SurfaceElevationStep.defaults
        self.zIndexLayers = (try? c.decodeIfPresent([ZIndexLayerToken].self, forKey: .zIndexLayers)) ?? ZIndexLayerToken.defaults
        self.layoutGrid = (try? c.decodeIfPresent(LayoutGridSpec.self, forKey: .layoutGrid)) ?? .defaults
        self.densityProfile = (try? c.decodeIfPresent(DensityProfile.self, forKey: .densityProfile)) ?? .default
        self.interactionStates = (try? c.decodeIfPresent(InteractionStateSpec.self, forKey: .interactionStates)) ?? .defaults
        self.guardrails = (try? c.decodeIfPresent(DesignGuardrailsPolicy.self, forKey: .guardrails)) ?? .defaults
        self.iconography = (try? c.decodeIfPresent(IconographySpec.self, forKey: .iconography)) ?? .defaults
        self.motionStudio = (try? c.decodeIfPresent(MotionStudioSpec.self, forKey: .motionStudio)) ?? .defaults
        self.dataViz = (try? c.decodeIfPresent(DataVizSpec.self, forKey: .dataViz)) ?? .defaults
        self.microcopyRules = (try? c.decodeIfPresent(MicrocopyRuleSpec.self, forKey: .microcopyRules)) ?? .defaults
    }

    public var isDefaultLight: Bool {
        if let canvasTok = tokens.first(where: { $0.name == "color.canvas" }),
           canvasTok.value.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("#") {
            return PaletteRGB(hex: canvasTok.value).relativeLuminance > 0.5
        }
        if let pid = ThemePaletteID(rawValue: defaultTheme) {
            return !ThemePalette.resolve(pid).isDark
        }
        return false
    }

    /// Strictly derived from imported radius tokens (e.g. `radius.control == 0px` or `radius.panel == 0px`).
    public var prefersSquareGeometry: Bool {
        let structuralKeys = [
            "radius.control",
            "radius.panel",
            "radius.card",
            "button.radius",
            "card.radius",
            "input.radius"
        ]
        var foundAny = false
        for key in structuralKeys {
            let val = resolvedTokenValue(named: key, lightMode: false, fallback: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if val.isEmpty { continue }
            foundAny = true
            if val == "0" || val == "0px" || val == "0rem" || val == "0em" || val == "none" {
                return true
            }
        }
        if foundAny { return false }
        return false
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
                "Maintain WCAG 2.1 AA contrast across all 7 official themes."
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

    /// Computes the pre-v2 tokens-only lock hash retained strictly for reading legacy `.ferro-ds` bundles.
    public func computeLegacyTokensOnlyLockSha256() -> String {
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

    public func computeLockSha256() -> String {
        var canonical = "ferro-ds-lock-v1|\(id)|\(version)|\(defaultTheme)"
        if let origin {
            canonical += "|origin:\(origin.connector):\(origin.sourceId):\(origin.inheritanceMode.rawValue)"
        }
        for tok in tokens {
            canonical += "|\(tok.tier.rawValue):\(tok.name)=\(tok.value)"
        }
        for key in lightTokenOverrides.keys.sorted() {
            if let v = lightTokenOverrides[key] { canonical += "|light:\(key)=\(v)" }
        }
        for key in darkTokenOverrides.keys.sorted() {
            if let v = darkTokenOverrides[key] { canonical += "|dark:\(key)=\(v)" }
        }
        // A system without the high-contrast set adds nothing here, so it keeps the lock it had.
        for key in highContrastTokenOverrides.keys.sorted() {
            if let v = highContrastTokenOverrides[key] { canonical += "|high-contrast:\(key)=\(v)" }
        }
        for entry in typeScale {
            canonical += "|type:\(entry.role):\(entry.family):\(entry.sizePx):\(entry.weight)"
        }
        for comp in components {
            canonical += "|comp:\(comp.name):\(comp.tierLabel):\(comp.roleContract)"
        }
        for asset in assets {
            canonical += "|asset:\(asset.id):\(asset.relativePath)"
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

    public func resolvedTokenValue(named tokenName: String, lightMode: Bool = false, fallback: String) -> String {
        resolvedTokenValue(named: tokenName, variant: ThemeVariant(lightMode: lightMode), fallback: fallback)
    }

    /// The value of a token in one variant, with references to other tokens followed inside that variant.
    public func resolvedTokenValue(named tokenName: String, variant: ThemeVariant, fallback: String) -> String {
        resolvedTokenValue(named: tokenName, variant: variant, fallback: fallback, depth: 0)
    }

    private func resolvedTokenValue(named tokenName: String, variant: ThemeVariant, fallback: String, depth: Int) -> String {
        guard depth < 8 else { return fallback }
        for table in variantValueTables(variant) {
            if let own = table[tokenName]?.trimmingCharacters(in: .whitespacesAndNewlines), !own.isEmpty {
                return dereferenceIfNeeded(own, variant: variant, fallback: fallback, depth: depth + 1)
            }
        }
        guard let tok = tokens.first(where: { $0.name == tokenName || (!tokenName.isEmpty && $0.cssVar == tokenName) }) else {
            return fallback
        }
        let val = tok.value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !val.isEmpty else { return fallback }
        return dereferenceIfNeeded(val, variant: variant, fallback: fallback, depth: depth + 1)
    }

    private func dereferenceIfNeeded(_ value: String, variant: ThemeVariant, fallback: String, depth: Int) -> String {
        if value.hasPrefix("{"), value.hasSuffix("}") {
            let ref = String(value.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            return resolvedTokenValue(named: ref, variant: variant, fallback: fallback, depth: depth)
        }
        return value
    }

    public func resolvedColorHex(named tokenName: String, lightMode: Bool = false, fallback: String) -> String {
        resolvedColorHex(named: tokenName, variant: ThemeVariant(lightMode: lightMode), fallback: fallback)
    }

    public func resolvedColorHex(named tokenName: String, variant: ThemeVariant, fallback: String) -> String {
        let val = resolvedTokenValue(named: tokenName, variant: variant, fallback: "").trimmingCharacters(in: .whitespacesAndNewlines)
        if val.hasPrefix("#") {
            return Self.normalizeHexColor(val) ?? fallback
        }
        return fallback
    }

    /// A hex colour in lower case with six or eight digits, or nil when the text is not a hex colour.
    static func normalizeHexColor(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.hasPrefix("#") else { return nil }
        let hex = String(trimmed.dropFirst())
        if hex.count == 6 || hex.count == 8 { return "#\(hex)" }
        if hex.count == 3 {
            let expanded = hex.map { "\($0)\($0)" }.joined()
            return "#\(expanded)"
        }
        return nil
    }

    public func ferroUIThemeSource() -> String {
        let paletteID = ThemePaletteID(rawValue: defaultTheme) ?? (isDefaultLight ? .ferroLight : .ferro)
        let fb = ThemePalette.resolve(paletteID)
        let fnSlug = PathValidator.slugify(id).replacingOccurrences(of: "-", with: "_")
        let safeSlug = fnSlug.isEmpty ? "imported_theme" : fnSlug
        let lightMode = isDefaultLight

        func rgbLiteral(_ hex: String) -> String {
            let c = PaletteRGB(hex: hex)
            return "Rgb { r: \(c.r)u8, g: \(c.g)u8, b: \(c.b)u8 }"
        }

        func resolvePx(_ candidates: [String], defaultValue: Int) -> Int {
            for key in candidates {
                let raw = resolvedTokenValue(named: key, lightMode: lightMode, fallback: "")
                    .lowercased()
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if raw.isEmpty { continue }
                if raw == "none" || raw == "0" || raw == "0px" || raw == "0rem" { return 0 }
                let digits = raw.prefix(while: { $0.isNumber || $0 == "." })
                if let val = Double(digits) {
                    if raw.hasSuffix("rem") || raw.hasSuffix("em") { return max(0, Int((val * 16.0).rounded())) }
                    return max(0, Int(val.rounded()))
                }
            }
            return defaultValue
        }

        func resolveMs(_ candidates: [String], defaultValue: Int) -> Int {
            for key in candidates {
                let raw = resolvedTokenValue(named: key, lightMode: lightMode, fallback: "")
                    .lowercased()
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if raw.isEmpty { continue }
                if raw.hasSuffix("ms"), let val = Double(raw.dropLast(2).trimmingCharacters(in: .whitespaces)) {
                    return max(0, Int(val.rounded()))
                }
                if raw.hasSuffix("s"), let val = Double(raw.dropLast(1).trimmingCharacters(in: .whitespaces)) {
                    return max(0, Int((val * 1000.0).rounded()))
                }
            }
            return defaultValue
        }

        func escapeFerroStr(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
        }

        func primaryFont(category: String, fallbackRole: String, fallback: String) -> String {
            if let stack = fontFamilies[category], !stack.isEmpty {
                let first = stack.split(separator: ",").first.map {
                    String($0).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                } ?? stack
                if !first.isEmpty { return first }
            }
            if let entry = typeScale.first(where: { $0.fontCategory.lowercased() == category || $0.role.lowercased().contains(fallbackRole) }) {
                let first = entry.family.split(separator: ",").first.map {
                    String($0).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                } ?? entry.family
                if !first.isEmpty { return first }
            }
            return fallback
        }

        let canvas = resolvedColorHex(named: "color.canvas", lightMode: lightMode, fallback: fb.bgCanvas.hexString)
        let surface = resolvedColorHex(named: "color.surface", lightMode: lightMode, fallback: fb.bgSurface.hexString)
        let elevated = resolvedColorHex(named: "color.elevated", lightMode: lightMode, fallback: fb.bgElevated.hexString)
        let borderSubtle = resolvedColorHex(named: "color.border.subtle", lightMode: lightMode, fallback: resolvedColorHex(named: "color.border", lightMode: lightMode, fallback: fb.borderSubtle.hexString))
        let borderStrong = resolvedColorHex(named: "color.border.strong", lightMode: lightMode, fallback: resolvedColorHex(named: "color.border", lightMode: lightMode, fallback: fb.borderStrong.hexString))
        let textPrimary = resolvedColorHex(named: "color.text.primary", lightMode: lightMode, fallback: fb.textPrimary.hexString)
        let textSecondary = resolvedColorHex(named: "color.text.secondary", lightMode: lightMode, fallback: fb.textSecondary.hexString)
        let textMuted = resolvedColorHex(named: "color.text.muted", lightMode: lightMode, fallback: fb.textMuted.hexString)
        let accent = resolvedColorHex(named: "color.accent", lightMode: lightMode, fallback: fb.accent.hexString)
        let accentFg = resolvedColorHex(named: "color.on.accent", lightMode: lightMode, fallback: fb.accentFg.hexString)
        let success = resolvedColorHex(named: "color.success", lightMode: lightMode, fallback: fb.success.hexString)
        let warning = resolvedColorHex(named: "color.warning", lightMode: lightMode, fallback: fb.warning.hexString)
        let danger = resolvedColorHex(named: "color.danger", lightMode: lightMode, fallback: fb.danger.hexString)
        let info = resolvedColorHex(named: "color.info", lightMode: lightMode, fallback: accent)
        let signal = resolvedColorHex(named: "color.signal", lightMode: lightMode, fallback: accent)
        let signalNode = resolvedColorHex(named: "color.signal.node", lightMode: lightMode, fallback: signal)
        let focusRing = resolvedColorHex(named: "color.focus.ring", lightMode: lightMode, fallback: signal)

        let accentSoft = resolvedColorHex(named: "color.accent.soft", lightMode: lightMode, fallback: resolvedColorHex(named: "accent.soft", lightMode: lightMode, fallback: elevated))
        let signalSoft = resolvedColorHex(named: "color.signal.soft", lightMode: lightMode, fallback: resolvedColorHex(named: "signal.soft", lightMode: lightMode, fallback: elevated))
        let successSoft = resolvedColorHex(named: "success.soft", lightMode: lightMode, fallback: elevated)
        let warningSoft = resolvedColorHex(named: "warning.soft", lightMode: lightMode, fallback: elevated)
        let dangerSoft = resolvedColorHex(named: "rose.soft", lightMode: lightMode, fallback: resolvedColorHex(named: "danger.soft", lightMode: lightMode, fallback: elevated))
        let infoSoft = resolvedColorHex(named: "info.soft", lightMode: lightMode, fallback: elevated)

        let radiusSm = prefersSquareGeometry ? 0 : resolvePx(["radius.control", "button.radius", "radius.sm"], defaultValue: Int(fb.radiusSm))
        let radiusMd = prefersSquareGeometry ? 0 : resolvePx(["radius.card", "card.radius", "radius.md"], defaultValue: max(radiusSm, 8))
        let radiusLg = prefersSquareGeometry ? 0 : resolvePx(["radius.panel", "radius.lg", "radius.xl"], defaultValue: max(radiusMd, 12))

        let spaceXs = resolvePx(["space.1", "space.xs"], defaultValue: 4)
        let spaceSm = resolvePx(["space.2", "space.sm"], defaultValue: 8)
        let spaceMd = resolvePx(["space.3", "space.md"], defaultValue: 12)
        let spaceLg = resolvePx(["space.4", "space.lg"], defaultValue: 16)
        let spaceXl = resolvePx(["space.5", "space.xl"], defaultValue: 24)

        let fontDisplay = primaryFont(category: "display", fallbackRole: "display", fallback: "System UI")
        let fontSans = primaryFont(category: "sans", fallbackRole: "body", fallback: "System UI")
        let fontMono = primaryFont(category: "mono", fallbackRole: "code", fallback: "IBM Plex Mono")

        let durFastMs = resolveMs(["dur.fast", "duration.fast"], defaultValue: 120)
        let durMedMs = resolveMs(["dur.base", "duration.base"], defaultValue: 200)
        let durSlowMs = resolveMs(["dur.slow", "duration.slow"], defaultValue: 400)
        let easeCurve = resolvedTokenValue(
            named: "ease.standard",
            lightMode: lightMode,
            fallback: resolvedTokenValue(named: "ease", lightMode: lightMode, fallback: "cubic-bezier(0.2, 0, 0, 1)")
        )

        var lines: [String] = [
            "// Generated by Ferro Designer for \(name) v\(version)",
            "// Target: @ferro/theme@2 (Helms-AI/ferro-theme) · Default mode: \(lightMode ? "light" : "dark") · Square geometry: \(prefersSquareGeometry)",
            "namespace ui;",
            "",
            "pub fn resolve_\(safeSlug)_tokens() -> ThemeTokens {",
            "    ThemeTokens {",
            "        id: \"\(escapeFerroStr(id))\",",
            "        name: \"\(escapeFerroStr(name))\",",
            "        is_dark: \(!lightMode),",
            "        bg_canvas: \(rgbLiteral(canvas)), // \(canvas)",
            "        bg_surface: \(rgbLiteral(surface)), // \(surface)",
            "        bg_elevated: \(rgbLiteral(elevated)), // \(elevated)",
            "        border_subtle: \(rgbLiteral(borderSubtle)), // \(borderSubtle)",
            "        border_strong: \(rgbLiteral(borderStrong)), // \(borderStrong)",
            "        text_primary: \(rgbLiteral(textPrimary)), // \(textPrimary)",
            "        text_secondary: \(rgbLiteral(textSecondary)), // \(textSecondary)",
            "        text_muted: \(rgbLiteral(textMuted)), // \(textMuted)",
            "        accent: \(rgbLiteral(accent)), // \(accent)",
            "        accent_fg: \(rgbLiteral(accentFg)), // \(accentFg)",
            "        success: \(rgbLiteral(success)), // \(success)",
            "        warning: \(rgbLiteral(warning)), // \(warning)",
            "        danger: \(rgbLiteral(danger)), // \(danger)",
            "        info: \(rgbLiteral(info)), // \(info)",
            "        signal: \(rgbLiteral(signal)), // \(signal)",
            "        signal_node: \(rgbLiteral(signalNode)), // \(signalNode)",
            "        focus_ring: \(rgbLiteral(focusRing)), // \(focusRing)",
            "        accent_soft: \(rgbLiteral(accentSoft)), // \(accentSoft)",
            "        signal_soft: \(rgbLiteral(signalSoft)), // \(signalSoft)",
            "        success_soft: \(rgbLiteral(successSoft)), // \(successSoft)",
            "        warning_soft: \(rgbLiteral(warningSoft)), // \(warningSoft)",
            "        danger_soft: \(rgbLiteral(dangerSoft)), // \(dangerSoft)",
            "        info_soft: \(rgbLiteral(infoSoft)), // \(infoSoft)",
            "        radius_sm: \(radiusSm)u32,",
            "        radius_md: \(radiusMd)u32,",
            "        radius_lg: \(radiusLg)u32,",
            "        space_xs: \(spaceXs)u32,",
            "        space_sm: \(spaceSm)u32,",
            "        space_md: \(spaceMd)u32,",
            "        space_lg: \(spaceLg)u32,",
            "        space_xl: \(spaceXl)u32,",
            "        font_display: \"\(escapeFerroStr(fontDisplay))\",",
            "        font_sans: \"\(escapeFerroStr(fontSans))\",",
            "        font_mono: \"\(escapeFerroStr(fontMono))\",",
            "        dur_fast_ms: \(durFastMs)u32,",
            "        dur_med_ms: \(durMedMs)u32,",
            "        dur_slow_ms: \(durSlowMs)u32,",
            "        ease_curve: \"\(escapeFerroStr(easeCurve))\",",
            "    }",
            "}"
        ]

        var dsCatalogIDs: [String] = []
        var seenDS = Set<String>()
        for comp in components {
            if let cid = FerroUIControlMapper.dsCatalogId(for: comp), !seenDS.contains(cid) {
                seenDS.insert(cid)
                dsCatalogIDs.append(cid)
            }
        }
        if !dsCatalogIDs.isEmpty {
            lines.append("")
            lines.append("pub fn render_\(safeSlug)_specimen() -> DsSpecimenBundle {")
            lines.append("    let ids: Vec<str> = Vec.new()")
            for cid in dsCatalogIDs {
                lines.append("    ids.push(\"\(cid)\")")
            }
            lines.append("    render_ds_specimen(\"\(escapeFerroStr(name))\", resolve_\(safeSlug)_tokens(), ids)")
            lines.append("}")
        }

        if !components.isEmpty {
            lines.append("")
            lines.append("// Mapped ferro-ui controls (\(components.count)):")
            for comp in components.prefix(64) {
                let ctrl = FerroUIControlMapper.controlId(for: comp)
                let dsID = FerroUIControlMapper.dsCatalogId(forControlId: ctrl).map { " [\($0)]" } ?? ""
                lines.append("//   \(comp.name) [\(comp.group)] -> \(ctrl)\(dsID)")
            }
        }

        return lines.joined(separator: "\n") + "\n"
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

        let paletteID = ThemePaletteID(rawValue: defaultTheme) ?? (isDefaultLight ? .ferroLight : .ferro)
        let themeFilename = "\(paletteID.rawValue).ferro"
        let themeSource = ferroUIThemeSource()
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
                let legacy = model.computeLegacyTokensOnlyLockSha256()
                if !expected.isEmpty && expected != actual && expected != legacy {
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
    /// How App Designer runs this repository, once the person has changed what detection chose.
    public var runSetting: RepoRunSetting?
    /// Components placed in this repository's pages. Nil when there are none; read `placements`.
    public var componentPlacements: [ComponentPlacement]?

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
        syncMode: String = "pr",
        runSetting: RepoRunSetting? = nil,
        componentPlacements: [ComponentPlacement]? = nil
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
        self.runSetting = runSetting
        self.componentPlacements = componentPlacements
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
    /// What App Designer shows for this project: a linked repository's full name, or
    /// `sandboxPreviewSource`. Nil means the person has not chosen, so the first cloned
    /// repository shows.
    public var previewSource: String?

    public static let sandboxPreviewSource = "sandbox"

    public init(id: String, name: String, designSystemId: String, repos: [LinkedRepo], previewSource: String? = nil) {
        self.id = id
        self.name = name
        self.designSystemId = designSystemId
        self.repos = repos
        self.previewSource = previewSource
    }
}

public struct ConnectorAccountSummary: Identifiable, Codable, Equatable, Sendable {
    public var id: String { accountHandleID }
    public var accountHandleID: String
    public var providerID: String
    public var label: String
    public var isDefault: Bool
    public var status: String
    public var authSource: String

    public init(
        accountHandleID: String,
        providerID: String,
        label: String,
        isDefault: Bool,
        status: String,
        authSource: String
    ) {
        self.accountHandleID = accountHandleID
        self.providerID = providerID
        self.label = label
        self.isDefault = isDefault
        self.status = status
        self.authSource = authSource
    }
}

public struct OAuthDiscoverySummary: Codable, Equatable, Sendable {
    public var issuer: String
    public var authorizeURL: String
    public var tokenURL: String
    public var registrationURL: String?
    public var deviceAuthorizeURL: String?
    public var supportsPKCES256: Bool

    public init(
        issuer: String,
        authorizeURL: String,
        tokenURL: String,
        registrationURL: String? = nil,
        deviceAuthorizeURL: String? = nil,
        supportsPKCES256: Bool = true
    ) {
        self.issuer = issuer
        self.authorizeURL = authorizeURL
        self.tokenURL = tokenURL
        self.registrationURL = registrationURL
        self.deviceAuthorizeURL = deviceAuthorizeURL
        self.supportsPKCES256 = supportsPKCES256
    }
}

public struct MobbinScreenSummary: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var appName: String
    public var title: String
    public var platform: String
    public var platformDisplay: String
    public var imageURL: String?

    public init(
        id: String,
        appName: String,
        title: String,
        platform: String,
        platformDisplay: String,
        imageURL: String? = nil
    ) {
        self.id = id
        self.appName = appName
        self.title = title
        self.platform = platform
        self.platformDisplay = platformDisplay
        self.imageURL = imageURL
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
    public var category: String
    public var categoryDisplayName: String
    public var portalURL: String?
    public var issuerURL: String?
    public var authorizeURL: String?
    public var tokenURL: String?
    public var sourceLayer: String
    public var blockedByPolicy: Bool
    public var accounts: [ConnectorAccountSummary]
    public var defaultAccountLabel: String?
    /// What is saved for the service: locked, connected, needing a new sign-in, or not connected.
    /// A sign-in that is open right now is not part of it. `ConnectorListEntry` adds that.
    public var state: ConnectorState
    public var signIn: ConnectorSignInOffer
    /// The account the Connectors screen names beside "Connected". Nil when there is no name worth showing.
    /// It stays on this Mac's screen: no tool returns it.
    public var signedInAs: String?
    /// For a service that signs in through a command line tool and is not connected:
    /// what the tool says and what the person does next. Nil for every other service.
    public var signInNote: String?

    public init(
        id: String,
        name: String,
        authLabel: String,
        status: String,
        isConnected: Bool,
        resourcesSummary: String,
        mcpSource: String? = nil,
        category: String = "custom",
        categoryDisplayName: String = "Custom Service",
        portalURL: String? = nil,
        issuerURL: String? = nil,
        authorizeURL: String? = nil,
        tokenURL: String? = nil,
        sourceLayer: String = "official",
        blockedByPolicy: Bool = false,
        accounts: [ConnectorAccountSummary] = [],
        defaultAccountLabel: String? = nil,
        state: ConnectorState? = nil,
        signIn: ConnectorSignInOffer = .oneClick,
        signedInAs: String? = nil,
        signInNote: String? = nil
    ) {
        self.state = state ?? Self.state(blockedByPolicy: blockedByPolicy, isConnected: isConnected)
        self.signIn = signIn
        self.signedInAs = signedInAs
        self.signInNote = signInNote
        self.id = id
        self.name = name
        self.authLabel = authLabel
        self.status = status
        self.isConnected = isConnected
        self.resourcesSummary = resourcesSummary
        self.mcpSource = mcpSource
        self.category = category
        self.categoryDisplayName = categoryDisplayName
        self.portalURL = portalURL
        self.issuerURL = issuerURL
        self.authorizeURL = authorizeURL
        self.tokenURL = tokenURL
        self.sourceLayer = sourceLayer
        self.blockedByPolicy = blockedByPolicy
        self.accounts = accounts
        self.defaultAccountLabel = defaultAccountLabel
    }

    enum CodingKeys: String, CodingKey {
        case id, name, authLabel, status, isConnected, resourcesSummary, mcpSource
        case category, categoryDisplayName, portalURL, issuerURL, authorizeURL, tokenURL
        case sourceLayer, blockedByPolicy, accounts, defaultAccountLabel, state, signIn, signedInAs, signInNote
    }

    /// The state of a record that was made without one.
    private static func state(blockedByPolicy: Bool, isConnected: Bool) -> ConnectorState {
        if blockedByPolicy { return .locked }
        return isConnected ? .connected : .notConnected
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.authLabel = try c.decode(String.self, forKey: .authLabel)
        self.status = try c.decode(String.self, forKey: .status)
        self.isConnected = try c.decode(Bool.self, forKey: .isConnected)
        self.resourcesSummary = try c.decode(String.self, forKey: .resourcesSummary)
        self.mcpSource = try c.decodeIfPresent(String.self, forKey: .mcpSource)
        self.category = (try? c.decodeIfPresent(String.self, forKey: .category)) ?? "custom"
        self.categoryDisplayName = (try? c.decodeIfPresent(String.self, forKey: .categoryDisplayName)) ?? "Custom Service"
        self.portalURL = try? c.decodeIfPresent(String.self, forKey: .portalURL)
        self.issuerURL = try? c.decodeIfPresent(String.self, forKey: .issuerURL)
        self.authorizeURL = try? c.decodeIfPresent(String.self, forKey: .authorizeURL)
        self.tokenURL = try? c.decodeIfPresent(String.self, forKey: .tokenURL)
        self.sourceLayer = (try? c.decodeIfPresent(String.self, forKey: .sourceLayer)) ?? "official"
        self.blockedByPolicy = (try? c.decodeIfPresent(Bool.self, forKey: .blockedByPolicy)) ?? false
        self.accounts = (try? c.decodeIfPresent([ConnectorAccountSummary].self, forKey: .accounts)) ?? []
        self.defaultAccountLabel = try? c.decodeIfPresent(String.self, forKey: .defaultAccountLabel)
        self.state = (try? c.decodeIfPresent(ConnectorState.self, forKey: .state))
            ?? Self.state(blockedByPolicy: blockedByPolicy, isConnected: isConnected)
        self.signIn = (try? c.decodeIfPresent(ConnectorSignInOffer.self, forKey: .signIn)) ?? .oneClick
        self.signedInAs = try? c.decodeIfPresent(String.self, forKey: .signedInAs)
        self.signInNote = try? c.decodeIfPresent(String.self, forKey: .signInNote)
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
    /// Short names the harness also accepts for this model, such as `opus`.
    public let aliases: [String]
    public let localCompletion: Bool?

    public init(
        id: String,
        label: String,
        tag: String = "",
        harnessId: String,
        resolvedId: String? = nil,
        effortValues: [String] = [],
        defaultEffort: String? = nil,
        aliases: [String] = [],
        localCompletion: Bool? = nil
    ) {
        self.id = id
        self.label = label
        self.tag = tag
        self.harnessId = harnessId
        self.resolvedId = resolvedId
        self.effortValues = effortValues
        self.defaultEffort = defaultEffort
        self.aliases = aliases
        self.localCompletion = localCompletion
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        label = try values.decode(String.self, forKey: .label)
        tag = try values.decodeIfPresent(String.self, forKey: .tag) ?? ""
        harnessId = try values.decode(String.self, forKey: .harnessId)
        resolvedId = try values.decodeIfPresent(String.self, forKey: .resolvedId)
        effortValues = try values.decodeIfPresent([String].self, forKey: .effortValues) ?? []
        defaultEffort = try values.decodeIfPresent(String.self, forKey: .defaultEffort)
        aliases = try values.decodeIfPresent([String].self, forKey: .aliases) ?? []
        localCompletion = try values.decodeIfPresent(Bool.self, forKey: .localCompletion)
    }

    /// True when `name` is this model's id or one of its short names.
    public func answers(to name: String) -> Bool {
        id == name || aliases.contains(name)
    }
}

public extension Array where Element == DetectedProviderGroup {
    /// The model with this id or short name.
    func model(named name: String) -> DetectedModel? {
        guard !name.isEmpty else { return nil }
        let models = flatMap(\.models)
        return models.first { $0.id == name } ?? models.first { $0.aliases.contains(name) }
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

public enum ProposalAction: Codable, Equatable, Sendable {
    case setPalette(ThemePaletteID)
    case updateToken(name: String, darkValue: String?, lightValue: String?)
    case upsertComponent(ComponentSpec)
    case triggerAssetForge(prompt: String)
    case runAdherenceScan(repoFullName: String?)
    case stageRepoPatch(repoFullName: String, relativePath: String, summary: String, patchContent: String)
    case linkRecommendedRepos(fullNames: [String])

    private enum CodingKeys: String, CodingKey {
        case type
        case palette
        case name
        case darkValue
        case lightValue
        case component
        case prompt
        case repoFullName
        case relativePath
        case summary
        case patchContent
        case fullNames
    }

    public var displaySummary: String {
        switch self {
        case .setPalette(let paletteID):
            return "Set palette → \(ThemePalette.resolve(paletteID).name)"
        case .updateToken(let name, let darkValue, let lightValue):
            switch (darkValue, lightValue) {
            case (let dark?, let light?):
                return "Token \(name): dark \(dark) / light \(light)"
            case (let dark?, nil):
                return "Token \(name) (dark) → \(dark)"
            case (nil, let light?):
                return "Token \(name) (light) → \(light)"
            case (nil, nil):
                return "Token \(name)"
            }
        case .upsertComponent(let spec):
            return "Upsert component \(spec.name) (\(spec.tierLabel))"
        case .triggerAssetForge(let prompt):
            return "Forge asset: \(prompt)"
        case .runAdherenceScan(let repoFullName):
            if let repoFullName, !repoFullName.isEmpty {
                return "Adherence scan: \(repoFullName)"
            }
            return "Adherence scan: all linked repos"
        case .stageRepoPatch(let repoFullName, let relativePath, let summary, _):
            return "Stage patch \(repoFullName): \(relativePath) — \(summary)"
        case .linkRecommendedRepos(let fullNames):
            return "Link \(fullNames.count) repo\(fullNames.count == 1 ? "" : "s"): \(fullNames.joined(separator: ", "))"
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type).lowercased()
        switch type {
        case "set_palette":
            let raw = try c.decode(String.self, forKey: .palette)
            guard let id = ThemePaletteID(rawValue: raw) else {
                throw DecodingError.dataCorruptedError(forKey: .palette, in: c, debugDescription: "Unknown palette '\(raw)'")
            }
            self = .setPalette(id)
        case "update_token":
            let name = try c.decode(String.self, forKey: .name)
            let dark = try c.decodeIfPresent(String.self, forKey: .darkValue)
            let light = try c.decodeIfPresent(String.self, forKey: .lightValue)
            self = .updateToken(name: name, darkValue: dark, lightValue: light)
        case "upsert_component":
            let component = try c.decode(ComponentSpec.self, forKey: .component)
            self = .upsertComponent(component)
        case "trigger_asset_forge":
            let prompt = try c.decode(String.self, forKey: .prompt)
            self = .triggerAssetForge(prompt: prompt)
        case "run_adherence_scan":
            let repo = try c.decodeIfPresent(String.self, forKey: .repoFullName)
            self = .runAdherenceScan(repoFullName: repo)
        case "stage_repo_patch":
            let repo = try c.decode(String.self, forKey: .repoFullName)
            let path = try c.decode(String.self, forKey: .relativePath)
            let summary = (try c.decodeIfPresent(String.self, forKey: .summary)) ?? "Staged design sync patch"
            let patch = (try c.decodeIfPresent(String.self, forKey: .patchContent)) ?? ""
            self = .stageRepoPatch(repoFullName: repo, relativePath: path, summary: summary, patchContent: patch)
        case "link_recommended_repos":
            let names = try c.decode([String].self, forKey: .fullNames)
            self = .linkRecommendedRepos(fullNames: names)
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown ProposalAction type '\(type)'")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .setPalette(let paletteID):
            try c.encode("set_palette", forKey: .type)
            try c.encode(paletteID.rawValue, forKey: .palette)
        case .updateToken(let name, let darkValue, let lightValue):
            try c.encode("update_token", forKey: .type)
            try c.encode(name, forKey: .name)
            try c.encodeIfPresent(darkValue, forKey: .darkValue)
            try c.encodeIfPresent(lightValue, forKey: .lightValue)
        case .upsertComponent(let spec):
            try c.encode("upsert_component", forKey: .type)
            try c.encode(spec, forKey: .component)
        case .triggerAssetForge(let prompt):
            try c.encode("trigger_asset_forge", forKey: .type)
            try c.encode(prompt, forKey: .prompt)
        case .runAdherenceScan(let repoFullName):
            try c.encode("run_adherence_scan", forKey: .type)
            try c.encodeIfPresent(repoFullName, forKey: .repoFullName)
        case .stageRepoPatch(let repoFullName, let relativePath, let summary, let patchContent):
            try c.encode("stage_repo_patch", forKey: .type)
            try c.encode(repoFullName, forKey: .repoFullName)
            try c.encode(relativePath, forKey: .relativePath)
            try c.encode(summary, forKey: .summary)
            try c.encode(patchContent, forKey: .patchContent)
        case .linkRecommendedRepos(let fullNames):
            try c.encode("link_recommended_repos", forKey: .type)
            try c.encode(fullNames, forKey: .fullNames)
        }
    }
}

public struct StagedRepoPatch: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let proposalID: String
    public let repoFullName: String
    public let relativePath: String
    public let summary: String
    public let patchContent: String
    public let createdAt: String

    public init(
        id: String = UUID().uuidString,
        proposalID: String,
        repoFullName: String,
        relativePath: String,
        summary: String,
        patchContent: String,
        createdAt: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.id = id
        self.proposalID = proposalID
        self.repoFullName = repoFullName
        self.relativePath = relativePath
        self.summary = summary
        self.patchContent = patchContent
        self.createdAt = createdAt
    }
}

public struct DesignProposal: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let targetPalette: ThemePaletteID?
    public let tokenUpdates: [String: String]
    public let actions: [ProposalAction]
    public var capabilityTag: String?
    public var applied: Bool

    private enum CodingKeys: String, CodingKey {
        case id, title, detail, targetPalette, tokenUpdates, actions, capabilityTag, applied
    }

    public init(
        id: String,
        title: String,
        detail: String,
        targetPalette: ThemePaletteID? = nil,
        tokenUpdates: [String: String] = [:],
        actions: [ProposalAction] = [],
        capabilityTag: String? = nil,
        applied: Bool = false
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.targetPalette = targetPalette
        self.tokenUpdates = tokenUpdates
        self.actions = actions
        self.capabilityTag = capabilityTag
        self.applied = applied
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.title = try c.decode(String.self, forKey: .title)
        self.detail = (try? c.decodeIfPresent(String.self, forKey: .detail)) ?? ""
        self.targetPalette = try? c.decodeIfPresent(ThemePaletteID.self, forKey: .targetPalette)
        self.tokenUpdates = (try? c.decodeIfPresent([String: String].self, forKey: .tokenUpdates)) ?? [:]
        self.actions = (try? c.decodeIfPresent([ProposalAction].self, forKey: .actions)) ?? []
        self.capabilityTag = try? c.decodeIfPresent(String.self, forKey: .capabilityTag)
        self.applied = (try? c.decodeIfPresent(Bool.self, forKey: .applied)) ?? false
    }

    public var effectiveActions: [ProposalAction] {
        if !actions.isEmpty { return actions }
        var derived: [ProposalAction] = []
        if let targetPalette {
            derived.append(.setPalette(targetPalette))
        }
        for key in tokenUpdates.keys.sorted() {
            if let value = tokenUpdates[key] {
                derived.append(.updateToken(name: key, darkValue: value, lightValue: nil))
            }
        }
        return derived
    }

    public var displaySummary: String {
        let list = effectiveActions
        guard !list.isEmpty else { return detail }
        return list.map(\.displaySummary).joined(separator: " · ")
    }
}

public enum AssistantAccessMode: String, CaseIterable, Codable, Equatable, Sendable, Identifiable {
    case unrestricted = "unrestricted"
    case workspace = "workspace"
    case readOnly = "read_only"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .unrestricted: return "Unrestricted"
        case .workspace: return "Workspace"
        case .readOnly: return "Read-Only"
        }
    }

    public var summary: String {
        switch self {
        case .unrestricted:
            return "Full studio and harness access. Edits run without asking. Pull requests, syncs and deletions still ask first."
        case .workspace:
            return "Allows edits inside the active project repository while keeping harness sandboxing active."
        case .readOnly:
            return "Advisory only — disables harness file writes and shell tools."
        }
    }
}

public struct AssistantExecutionConfig: Codable, Equatable, Sendable {
    public var accessMode: AssistantAccessMode
    public var autoApplyProposals: Bool
    public var inheritActiveRepoCwd: Bool
    public var timeoutSeconds: Int
    public var maxHistoryTurns: Int

    public init(
        accessMode: AssistantAccessMode = .unrestricted,
        autoApplyProposals: Bool = false,
        inheritActiveRepoCwd: Bool = true,
        timeoutSeconds: Int = 180,
        maxHistoryTurns: Int = 12
    ) {
        self.accessMode = accessMode
        self.autoApplyProposals = autoApplyProposals
        self.inheritActiveRepoCwd = inheritActiveRepoCwd
        self.timeoutSeconds = max(30, min(600, timeoutSeconds))
        self.maxHistoryTurns = max(0, min(40, maxHistoryTurns))
    }

    private enum CodingKeys: String, CodingKey {
        case accessMode, autoApplyProposals, inheritActiveRepoCwd, timeoutSeconds, maxHistoryTurns
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.accessMode = (try? c.decodeIfPresent(AssistantAccessMode.self, forKey: .accessMode)) ?? .unrestricted
        self.autoApplyProposals = (try? c.decodeIfPresent(Bool.self, forKey: .autoApplyProposals)) ?? false
        self.inheritActiveRepoCwd = (try? c.decodeIfPresent(Bool.self, forKey: .inheritActiveRepoCwd)) ?? true
        let rawTimeout = (try? c.decodeIfPresent(Int.self, forKey: .timeoutSeconds)) ?? 180
        let rawHistory = (try? c.decodeIfPresent(Int.self, forKey: .maxHistoryTurns)) ?? 12
        self.timeoutSeconds = max(30, min(600, rawTimeout))
        self.maxHistoryTurns = max(0, min(40, rawHistory))
    }
}

public enum AssistantDockEdge: String, CaseIterable, Codable, Equatable, Sendable, Identifiable {
    case bottom = "bottom"
    case left = "left"
    case right = "right"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .bottom: return "Bottom"
        case .left: return "Left"
        case .right: return "Right"
        }
    }
}

public struct WorkspaceLayoutState: Codable, Equatable, Sendable {
    public static let minCenterWidth: Double = 480
    /// The smallest window. It holds the page and both side panels at their minimum widths.
    public static let minWindowWidth: Double = 1080
    public static let minWindowHeight: Double = 700
    /// The width of the drag handle beside each open side panel.
    public static let splitterWidth: Double = 8
    public static let bottomHeightRange: ClosedRange<Double> = 150...560
    public static let sideWidthRange: ClosedRange<Double> = 280...620
    public static let mcpWidthRange: ClosedRange<Double> = 260...560
    public static let dsSidebarWidthRange: ClosedRange<Double> = 180...360
    public static let appInspectorWidthRange: ClosedRange<Double> = 240...520
    public static let forgeInspectorWidthRange: ClosedRange<Double> = 220...440

    public var assistantDockEdge: AssistantDockEdge
    public var assistantPinned: Bool
    public var assistantBottomHeight: Double
    public var assistantSideWidth: Double
    public var mcpStreamPinned: Bool
    public var mcpStreamDrawerWidth: Double
    public var designSystemSidebarWidth: Double
    public var appDesignerInspectorWidth: Double
    public var assetForgeInspectorWidth: Double

    public init(
        assistantDockEdge: AssistantDockEdge = .bottom,
        assistantPinned: Bool = true,
        assistantBottomHeight: Double = 260,
        assistantSideWidth: Double = 360,
        mcpStreamPinned: Bool = false,
        mcpStreamDrawerWidth: Double = 340,
        designSystemSidebarWidth: Double = 228,
        appDesignerInspectorWidth: Double = 320,
        assetForgeInspectorWidth: Double = 280
    ) {
        self.assistantDockEdge = assistantDockEdge
        self.assistantPinned = assistantPinned
        self.assistantBottomHeight = Self.clamp(assistantBottomHeight, to: Self.bottomHeightRange)
        self.assistantSideWidth = Self.clamp(assistantSideWidth, to: Self.sideWidthRange)
        self.mcpStreamPinned = mcpStreamPinned
        self.mcpStreamDrawerWidth = Self.clamp(mcpStreamDrawerWidth, to: Self.mcpWidthRange)
        self.designSystemSidebarWidth = Self.clamp(designSystemSidebarWidth, to: Self.dsSidebarWidthRange)
        self.appDesignerInspectorWidth = Self.clamp(appDesignerInspectorWidth, to: Self.appInspectorWidthRange)
        self.assetForgeInspectorWidth = Self.clamp(assetForgeInspectorWidth, to: Self.forgeInspectorWidthRange)
    }

    private enum CodingKeys: String, CodingKey {
        case assistantDockEdge, assistantPinned, assistantBottomHeight, assistantSideWidth
        case mcpStreamPinned, mcpStreamDrawerWidth
        case designSystemSidebarWidth, appDesignerInspectorWidth, assetForgeInspectorWidth
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            assistantDockEdge: (try? c.decodeIfPresent(AssistantDockEdge.self, forKey: .assistantDockEdge)) ?? .bottom,
            assistantPinned: (try? c.decodeIfPresent(Bool.self, forKey: .assistantPinned)) ?? true,
            assistantBottomHeight: (try? c.decodeIfPresent(Double.self, forKey: .assistantBottomHeight)) ?? 260,
            assistantSideWidth: (try? c.decodeIfPresent(Double.self, forKey: .assistantSideWidth)) ?? 360,
            mcpStreamPinned: (try? c.decodeIfPresent(Bool.self, forKey: .mcpStreamPinned)) ?? false,
            mcpStreamDrawerWidth: (try? c.decodeIfPresent(Double.self, forKey: .mcpStreamDrawerWidth)) ?? 340,
            designSystemSidebarWidth: (try? c.decodeIfPresent(Double.self, forKey: .designSystemSidebarWidth)) ?? 228,
            appDesignerInspectorWidth: (try? c.decodeIfPresent(Double.self, forKey: .appDesignerInspectorWidth)) ?? 320,
            assetForgeInspectorWidth: (try? c.decodeIfPresent(Double.self, forKey: .assetForgeInspectorWidth)) ?? 280
        )
    }

    public func clamped(viewportWidth: Double, viewportHeight: Double) -> WorkspaceLayoutState {
        var copy = self
        let maxBottom = max(Self.bottomHeightRange.lowerBound, min(Self.bottomHeightRange.upperBound, viewportHeight * 0.55))
        copy.assistantBottomHeight = Self.clamp(assistantBottomHeight, to: Self.bottomHeightRange.lowerBound...maxBottom)
        let availableSideBudget = max(0, viewportWidth - Self.minCenterWidth)
        if assistantDockEdge != .bottom {
            let maxAssistant = max(Self.sideWidthRange.lowerBound, min(Self.sideWidthRange.upperBound, availableSideBudget))
            copy.assistantSideWidth = Self.clamp(assistantSideWidth, to: Self.sideWidthRange.lowerBound...maxAssistant)
        }
        let maxMcp = max(Self.mcpWidthRange.lowerBound, min(Self.mcpWidthRange.upperBound, availableSideBudget))
        copy.mcpStreamDrawerWidth = Self.clamp(mcpStreamDrawerWidth, to: Self.mcpWidthRange.lowerBound...maxMcp)
        copy.designSystemSidebarWidth = Self.clamp(designSystemSidebarWidth, to: Self.dsSidebarWidthRange)
        copy.appDesignerInspectorWidth = Self.clamp(appDesignerInspectorWidth, to: Self.appInspectorWidthRange)
        copy.assetForgeInspectorWidth = Self.clamp(assetForgeInspectorWidth, to: Self.forgeInspectorWidthRange)
        return copy
    }

    /// The widths to draw with, for the side panels that are open now.
    ///
    /// `clamped` limits each panel as if it were alone. Here the open panels share what the
    /// window has left beside a page of `minCenterWidth`. When they do not fit, the MCP Stream
    /// drawer gives up width first and the Assistant second, each down to its minimum.
    /// A panel that is closed, and an Assistant docked at the bottom, take no width.
    public func fitted(
        viewportWidth: Double,
        viewportHeight: Double,
        sideAssistantOpen: Bool,
        mcpStreamOpen: Bool
    ) -> WorkspaceLayoutState {
        var copy = clamped(viewportWidth: viewportWidth, viewportHeight: viewportHeight)
        let assistantShown = sideAssistantOpen && assistantDockEdge != .bottom
        let openPanels: Double = (assistantShown ? 1 : 0) + (mcpStreamOpen ? 1 : 0)
        let budget = max(0, viewportWidth - Self.minCenterWidth - openPanels * Self.splitterWidth)
        var excess = (assistantShown ? copy.assistantSideWidth : 0) + (mcpStreamOpen ? copy.mcpStreamDrawerWidth : 0) - budget
        if mcpStreamOpen, excess > 0 {
            let given = min(excess, copy.mcpStreamDrawerWidth - Self.mcpWidthRange.lowerBound)
            copy.mcpStreamDrawerWidth -= given
            excess -= given
        }
        if assistantShown, excess > 0 {
            copy.assistantSideWidth -= min(excess, copy.assistantSideWidth - Self.sideWidthRange.lowerBound)
        }
        return copy
    }

    public static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(range.upperBound, max(range.lowerBound, value))
    }
}

public enum AssistantScopePreference: String, CaseIterable, Codable, Equatable, Sendable {
    case activeProject = "active_project"
    case global = "global"
}

public enum ConversationScope: Codable, Equatable, Hashable, Sendable {
    case global
    case project(String)

    public var isGlobal: Bool {
        if case .global = self { return true }
        return false
    }

    public var projectID: String? {
        if case .project(let id) = self { return id }
        return nil
    }

    public var storageKey: String {
        switch self {
        case .global: return "global"
        case .project(let id): return PathValidator.slugify(id)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case kind, projectID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = (try? c.decode(String.self, forKey: .kind)) ?? "global"
        if kind == "project", let pid = try? c.decodeIfPresent(String.self, forKey: .projectID), !pid.isEmpty {
            self = .project(pid)
        } else {
            self = .global
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .global:
            try c.encode("global", forKey: .kind)
        case .project(let id):
            try c.encode("project", forKey: .kind)
            try c.encode(id, forKey: .projectID)
        }
    }
}

public struct AssistantThread: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var title: String
    public let scope: ConversationScope
    public let createdAt: String
    public var updatedAt: String
    public var messages: [AssistantMessage]
    /// Additional information keyed by immutable message ID. Legacy messages need no metadata.
    var designerMetadata: [String: DesignerMessageMetadata]?
    var clearedCursor: Int?

    public init(
        id: String = UUID().uuidString,
        title: String,
        scope: ConversationScope,
        createdAt: String = ISO8601DateFormatter().string(from: Date()),
        updatedAt: String = ISO8601DateFormatter().string(from: Date()),
        messages: [AssistantMessage] = []
    ) {
        self.id = id
        self.title = title
        self.scope = scope
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messages = messages
    }
}

public struct AssistantScopeArchive: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var activeThreadID: String?
    public var threads: [AssistantThread]
    /// Retain only opaque request keys so retries cannot resurrect deleted material.
    var retiredRequests: Set<String>?

    public init(schemaVersion: Int = 1, activeThreadID: String? = nil, threads: [AssistantThread] = []) {
        self.schemaVersion = schemaVersion
        self.activeThreadID = activeThreadID
        self.threads = threads
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, activeThreadID, threads, retiredRequests
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = (try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 1
        self.activeThreadID = try? c.decodeIfPresent(String.self, forKey: .activeThreadID)
        self.threads = try c.decode([AssistantThread].self, forKey: .threads)
        self.retiredRequests = try c.decodeIfPresent(Set<String>.self, forKey: .retiredRequests)
    }
}

public struct AssistantToolTrace: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let toolName: String
    public let status: String // "running" | "succeeded" | "failed" | "denied"
    public let durationMs: Int
    public let inputJSON: String
    public let outputJSON: String

    public init(
        id: String = UUID().uuidString,
        toolName: String,
        status: String,
        durationMs: Int = 0,
        inputJSON: String = "",
        outputJSON: String = ""
    ) {
        self.id = id
        self.toolName = toolName
        self.status = status
        self.durationMs = durationMs
        self.inputJSON = inputJSON
        self.outputJSON = outputJSON
    }
}

public struct AssistantCitation: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let index: Int
    public let label: String
    public let sourcePath: String
    public let excerpt: String
    public let url: String?

    public init(
        id: String = UUID().uuidString,
        index: Int,
        label: String,
        sourcePath: String = "",
        excerpt: String = "",
        url: String? = nil
    ) {
        self.id = id
        self.index = index
        self.label = label
        self.sourcePath = sourcePath
        self.excerpt = excerpt
        self.url = url
    }
}

public struct AssistantMessage: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let isUser: Bool
    public var author: String
    public var modelLabel: String
    public var text: String
    public var proposal: DesignProposal?
    public let timestamp: String?
    public var toolTraces: [AssistantToolTrace]
    public var citations: [AssistantCitation]
    public var thinkingText: String?
    public var latencyMs: Int?
    public var feedback: String?
    // Transient live streaming state (not persisted on disk).
    public var isStreaming: Bool
    public var streamState: String // "complete" | "thinking" | "streaming" | "cancelled" | "error"
    public var thinkingMs: Int
    public var errorMessage: String?

    public init(
        id: String,
        isUser: Bool,
        author: String,
        modelLabel: String,
        text: String,
        proposal: DesignProposal? = nil,
        timestamp: String? = nil,
        toolTraces: [AssistantToolTrace] = [],
        citations: [AssistantCitation] = [],
        thinkingText: String? = nil,
        latencyMs: Int? = nil,
        feedback: String? = nil,
        isStreaming: Bool = false,
        streamState: String = "complete",
        thinkingMs: Int = 0,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.isUser = isUser
        self.author = author
        self.modelLabel = modelLabel
        self.text = text
        self.proposal = proposal
        self.timestamp = timestamp
        self.toolTraces = toolTraces
        self.citations = citations
        self.thinkingText = thinkingText
        self.latencyMs = latencyMs
        self.feedback = feedback
        self.isStreaming = isStreaming
        self.streamState = streamState
        self.thinkingMs = thinkingMs
        self.errorMessage = errorMessage
    }

    private enum CodingKeys: String, CodingKey {
        case id, isUser, author, modelLabel, text, proposal, timestamp
        case toolTraces, citations, thinkingText, latencyMs, feedback
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.isUser = try c.decode(Bool.self, forKey: .isUser)
        self.author = try c.decode(String.self, forKey: .author)
        self.modelLabel = try c.decode(String.self, forKey: .modelLabel)
        self.text = try c.decode(String.self, forKey: .text)
        self.proposal = try? c.decodeIfPresent(DesignProposal.self, forKey: .proposal)
        self.timestamp = try? c.decodeIfPresent(String.self, forKey: .timestamp)
        self.toolTraces = (try? c.decodeIfPresent([AssistantToolTrace].self, forKey: .toolTraces)) ?? []
        self.citations = (try? c.decodeIfPresent([AssistantCitation].self, forKey: .citations)) ?? []
        self.thinkingText = try? c.decodeIfPresent(String.self, forKey: .thinkingText)
        self.latencyMs = try? c.decodeIfPresent(Int.self, forKey: .latencyMs)
        self.feedback = try? c.decodeIfPresent(String.self, forKey: .feedback)
        self.isStreaming = false
        self.streamState = "complete"
        self.thinkingMs = 0
        self.errorMessage = nil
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
    public var pauseExternalMcpWrites: Bool = false

    public init(
        readOnlyDefault: Bool = true,
        allowStorageSync: Bool = false,
        allowConnectorNetwork: Bool = false,
        allowLocal3dTools: Bool = false,
        pauseExternalMcpWrites: Bool = false
    ) {
        self.readOnlyDefault = readOnlyDefault
        self.allowStorageSync = allowStorageSync
        self.allowConnectorNetwork = allowConnectorNetwork
        self.allowLocal3dTools = allowLocal3dTools
        self.pauseExternalMcpWrites = pauseExternalMcpWrites
    }

    private enum CodingKeys: String, CodingKey {
        case readOnlyDefault
        case allowStorageSync
        case allowConnectorNetwork
        case allowLocal3dTools
        case pauseExternalMcpWrites
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.readOnlyDefault = try c.decodeIfPresent(Bool.self, forKey: .readOnlyDefault) ?? true
        self.allowStorageSync = try c.decodeIfPresent(Bool.self, forKey: .allowStorageSync) ?? false
        self.allowConnectorNetwork = try c.decodeIfPresent(Bool.self, forKey: .allowConnectorNetwork) ?? false
        self.allowLocal3dTools = try c.decodeIfPresent(Bool.self, forKey: .allowLocal3dTools) ?? false
        self.pauseExternalMcpWrites = try c.decodeIfPresent(Bool.self, forKey: .pauseExternalMcpWrites) ?? false
    }

    /// True when a person may start a browser sign-in to a service: Connector Network is on.
    public var allowsConnectorSignIn: Bool { !readOnlyDefault && allowConnectorNetwork }
}

public struct MultiRepoRippleSummary: Equatable, Sendable {
    public let affectedRepos: [RepoDiffResult]
    public let totalChangedLines: Int
    public let affectedCount: Int
    public let computedAt: Date

    public init(
        affectedRepos: [RepoDiffResult] = [],
        totalChangedLines: Int = 0,
        computedAt: Date = Date()
    ) {
        self.affectedRepos = affectedRepos
        self.totalChangedLines = totalChangedLines
        self.affectedCount = affectedRepos.count
        self.computedAt = computedAt
    }
}

public struct BatchSyncOutcome: Identifiable, Equatable, Sendable {
    public var id: String { repoFullName }
    public let repoFullName: String
    public let prURL: String?
    public let prNumber: Int?
    public let error: String?
    public let succeeded: Bool

    public init(
        repoFullName: String,
        prURL: String? = nil,
        prNumber: Int? = nil,
        error: String? = nil,
        succeeded: Bool
    ) {
        self.repoFullName = repoFullName
        self.prURL = prURL
        self.prNumber = prNumber
        self.error = error
        self.succeeded = succeeded
    }
}
