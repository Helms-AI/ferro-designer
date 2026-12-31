import Foundation

// MARK: - Surface Elevation & Z-Index Stack

public struct SurfaceElevationStep: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var level: Int
    public var name: String
    public var darkHex: String
    public var lightHex: String
    public var borderHex: String
    public var blurPx: Int
    public var shadowToken: String
    public var usage: String

    public init(
        id: String,
        level: Int,
        name: String,
        darkHex: String,
        lightHex: String,
        borderHex: String,
        blurPx: Int = 0,
        shadowToken: String = "",
        usage: String = ""
    ) {
        self.id = id
        self.level = level
        self.name = name
        self.darkHex = darkHex
        self.lightHex = lightHex
        self.borderHex = borderHex
        self.blurPx = blurPx
        self.shadowToken = shadowToken
        self.usage = usage
    }

    public static let defaults: [SurfaceElevationStep] = [
        SurfaceElevationStep(id: "elevation-0", level: 0, name: "Canvas", darkHex: "#0b0d12", lightHex: "#f8fafc", borderHex: "#1c212e", blurPx: 0, shadowToken: "none", usage: "Primary workspace background"),
        SurfaceElevationStep(id: "elevation-1", level: 1, name: "Surface", darkHex: "#131720", lightHex: "#ffffff", borderHex: "#272e3f", blurPx: 0, shadowToken: "shadow.control", usage: "Panels, cards, and docked sidebars"),
        SurfaceElevationStep(id: "elevation-2", level: 2, name: "Elevated", darkHex: "#1c212e", lightHex: "#f1f5f9", borderHex: "#3e4860", blurPx: 8, shadowToken: "shadow.card", usage: "Popovers, menus, and active rails"),
        SurfaceElevationStep(id: "elevation-3", level: 3, name: "Overlay", darkHex: "#242b3c", lightHex: "#ffffff", borderHex: "#4b5773", blurPx: 20, shadowToken: "shadow.overlay", usage: "Sheets, modals, and command palettes")
    ]
}

public struct ZIndexLayerToken: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var value: Int
    public var usage: String

    public init(id: String, name: String, value: Int, usage: String = "") {
        self.id = id
        self.name = name
        self.value = value
        self.usage = usage
    }

    public static let defaults: [ZIndexLayerToken] = [
        ZIndexLayerToken(id: "base", name: "base", value: 0, usage: "Document flow and workspace canvas"),
        ZIndexLayerToken(id: "sticky", name: "sticky", value: 100, usage: "Sticky headers and docked toolbars"),
        ZIndexLayerToken(id: "dropdown", name: "dropdown", value: 200, usage: "Select menus and autocomplete lists"),
        ZIndexLayerToken(id: "popover", name: "popover", value: 300, usage: "Anchored popovers and hover inspectors"),
        ZIndexLayerToken(id: "modal", name: "modal", value: 400, usage: "Blocking sheets and confirmation dialogs"),
        ZIndexLayerToken(id: "toast", name: "toast", value: 500, usage: "Non-blocking transient notifications")
    ]
}

// MARK: - Layout Grid, Breakpoints & Density

public struct LayoutBreakpoint: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var minWidthPx: Int
    public var columns: Int
    public var gutterPx: Int

    public init(id: String, name: String, minWidthPx: Int, columns: Int, gutterPx: Int) {
        self.id = id
        self.name = name
        self.minWidthPx = minWidthPx
        self.columns = columns
        self.gutterPx = gutterPx
    }

    public static let defaults: [LayoutBreakpoint] = [
        LayoutBreakpoint(id: "compact", name: "Compact", minWidthPx: 0, columns: 4, gutterPx: 12),
        LayoutBreakpoint(id: "medium", name: "Medium", minWidthPx: 640, columns: 8, gutterPx: 16),
        LayoutBreakpoint(id: "expanded", name: "Expanded", minWidthPx: 1024, columns: 12, gutterPx: 20),
        LayoutBreakpoint(id: "wide", name: "Wide", minWidthPx: 1440, columns: 12, gutterPx: 24)
    ]
}

public struct LayoutGridSpec: Codable, Equatable, Sendable {
    public var baseUnitPx: Int
    public var columns: Int
    public var gutterPx: Int
    public var maxWidthPx: Int
    public var breakpoints: [LayoutBreakpoint]

    public init(
        baseUnitPx: Int = 4,
        columns: Int = 12,
        gutterPx: Int = 16,
        maxWidthPx: Int = 1440,
        breakpoints: [LayoutBreakpoint] = LayoutBreakpoint.defaults
    ) {
        self.baseUnitPx = baseUnitPx
        self.columns = columns
        self.gutterPx = gutterPx
        self.maxWidthPx = maxWidthPx
        self.breakpoints = breakpoints
    }

    public static let defaults = LayoutGridSpec()
}

public enum DensityProfile: String, CaseIterable, Codable, Equatable, Sendable, Identifiable {
    case compact
    case `default`
    case comfortable

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .compact: return "Compact"
        case .default: return "Default"
        case .comfortable: return "Comfortable"
        }
    }

    public var spacingMultiplier: Double {
        switch self {
        case .compact: return 0.75
        case .default: return 1.0
        case .comfortable: return 1.25
        }
    }

    public var rowHeightPx: Int {
        switch self {
        case .compact: return 28
        case .default: return 36
        case .comfortable: return 44
        }
    }

    public var controlPaddingY: Int {
        switch self {
        case .compact: return 4
        case .default: return 8
        case .comfortable: return 12
        }
    }
}

// MARK: - Interaction States & Executable Guardrails

public struct InteractionStateSpec: Codable, Equatable, Sendable {
    public var focusRingColor: String
    public var focusRingWidthPx: Double
    public var focusRingOffsetPx: Double
    public var hoverOpacity: Double
    public var activeScale: Double
    public var disabledOpacity: Double
    public var skeletonShimmerMs: Int

    public init(
        focusRingColor: String = "#38bdf8",
        focusRingWidthPx: Double = 2.0,
        focusRingOffsetPx: Double = 2.0,
        hoverOpacity: Double = 0.88,
        activeScale: Double = 0.98,
        disabledOpacity: Double = 0.42,
        skeletonShimmerMs: Int = 1400
    ) {
        self.focusRingColor = focusRingColor
        self.focusRingWidthPx = focusRingWidthPx
        self.focusRingOffsetPx = focusRingOffsetPx
        self.hoverOpacity = hoverOpacity
        self.activeScale = activeScale
        self.disabledOpacity = disabledOpacity
        self.skeletonShimmerMs = skeletonShimmerMs
    }

    public static let defaults = InteractionStateSpec()
}

public struct DesignGuardrailsPolicy: Codable, Equatable, Sendable {
    public var maxBadgesPerRow: Int
    public var singlePrimaryCtaPerSurface: Bool
    public var minDesktopHitTargetPx: Int
    public var minTouchHitTargetPx: Int
    public var forbidDoubleArrowPickers: Bool
    public var preserveTechnicalCasing: Bool
    public var minWcagContrast: Double
    public var minApcaBodyLc: Double
    public var requireReducedMotionFallback: Bool

    public init(
        maxBadgesPerRow: Int = 2,
        singlePrimaryCtaPerSurface: Bool = true,
        minDesktopHitTargetPx: Int = 24,
        minTouchHitTargetPx: Int = 44,
        forbidDoubleArrowPickers: Bool = true,
        preserveTechnicalCasing: Bool = true,
        minWcagContrast: Double = 4.5,
        minApcaBodyLc: Double = 60.0,
        requireReducedMotionFallback: Bool = true
    ) {
        self.maxBadgesPerRow = maxBadgesPerRow
        self.singlePrimaryCtaPerSurface = singlePrimaryCtaPerSurface
        self.minDesktopHitTargetPx = minDesktopHitTargetPx
        self.minTouchHitTargetPx = minTouchHitTargetPx
        self.forbidDoubleArrowPickers = forbidDoubleArrowPickers
        self.preserveTechnicalCasing = preserveTechnicalCasing
        self.minWcagContrast = minWcagContrast
        self.minApcaBodyLc = minApcaBodyLc
        self.requireReducedMotionFallback = requireReducedMotionFallback
    }

    public static let defaults = DesignGuardrailsPolicy()
}
