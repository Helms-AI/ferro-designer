import Foundation

// MARK: - OKLCH Color Space (Björn Ottosson sRGB <-> Linear <-> OKLab <-> OKLCH)

public struct OklchColor: Codable, Equatable, Sendable {
    public var l: Double
    public var c: Double
    public var h: Double

    public init(l: Double, c: Double, h: Double) {
        self.l = min(max(l, 0.0), 1.0)
        self.c = max(c, 0.0)
        let mod = h.truncatingRemainder(dividingBy: 360.0)
        self.h = mod < 0.0 ? mod + 360.0 : mod
    }

    public init(hex: String) {
        self = PaletteRGB(hex: hex).toOklch()
    }

    public init(rgb: PaletteRGB) {
        self = rgb.toOklch()
    }

    public var hexString: String {
        toPaletteRGB().hexString
    }

    /// Converts OKLCH to sRGB using gamut-safe chroma binary search when out of gamut.
    public func toPaletteRGB() -> PaletteRGB {
        let clampedL = min(max(l, 0.0), 1.0)
        if clampedL <= 0.0 { return PaletteRGB(r: 0, g: 0, b: 0) }
        if clampedL >= 1.0 { return PaletteRGB(r: 255, g: 255, b: 255) }

        let targetC = max(c, 0.0)
        let rad = h * .pi / 180.0
        let cosH = cos(rad)
        let sinH = sin(rad)

        let direct = ColorScience.oklabToLinearSRGB(l: clampedL, a: targetC * cosH, b: targetC * sinH)
        let linR: Double
        let linG: Double
        let linB: Double

        if ColorScience.isInLinearGamut(direct, tolerance: 1e-6) {
            linR = min(max(direct.r, 0.0), 1.0)
            linG = min(max(direct.g, 0.0), 1.0)
            linB = min(max(direct.b, 0.0), 1.0)
        } else {
            // Binary search maximum in-gamut chroma at fixed L and H.
            var lo = 0.0
            var hi = targetC
            var best = ColorScience.oklabToLinearSRGB(l: clampedL, a: 0.0, b: 0.0)
            for _ in 0..<24 {
                let mid = (lo + hi) * 0.5
                let cand = ColorScience.oklabToLinearSRGB(l: clampedL, a: mid * cosH, b: mid * sinH)
                if ColorScience.isInLinearGamut(cand, tolerance: 0.0) {
                    lo = mid
                    best = cand
                } else {
                    hi = mid
                }
            }
            linR = min(max(best.r, 0.0), 1.0)
            linG = min(max(best.g, 0.0), 1.0)
            linB = min(max(best.b, 0.0), 1.0)
        }

        func toByte(_ linear: Double) -> UInt8 {
            let srgb: Double
            if linear <= 0.0031308 {
                srgb = 12.92 * linear
            } else {
                srgb = 1.055 * pow(linear, 1.0 / 2.4) - 0.055
            }
            let clamped = min(max(srgb, 0.0), 1.0)
            return UInt8((clamped * 255.0).rounded())
        }

        return PaletteRGB(r: toByte(linR), g: toByte(linG), b: toByte(linB))
    }
}

public extension PaletteRGB {
    /// Converts sRGB to perceptual OKLCH coordinates via Björn Ottosson's OKLab matrices.
    func toOklch() -> OklchColor {
        func linearize(_ byte: UInt8) -> Double {
            let s = Double(byte) / 255.0
            if s <= 0.04045 { return s / 12.92 }
            return pow((s + 0.055) / 1.055, 2.4)
        }
        let lr = linearize(r)
        let lg = linearize(g)
        let lb = linearize(b)

        let l = 0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb
        let m = 0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb
        let s = 0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb

        let l_ = cbrt(l)
        let m_ = cbrt(m)
        let s_ = cbrt(s)

        let bigL = 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_
        let a = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_
        let b = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_

        let chroma = sqrt(a * a + b * b)
        let hueDeg: Double
        if chroma < 1e-6 {
            hueDeg = 0.0
        } else {
            let raw = atan2(b, a) * 180.0 / .pi
            hueDeg = raw < 0.0 ? raw + 360.0 : raw
        }
        return OklchColor(l: bigL, c: chroma, h: hueDeg)
    }

    /// Computes signed SAPC-APCA 0.0.98G-4g perceptual lightness contrast (Lc).
    /// Positive = dark text on light background; negative = light text on dark background.
    static func apcaContrast(text: PaletteRGB, background: PaletteRGB) -> Double {
        ColorScience.apcaContrast(text: text, background: background)
    }
}

// MARK: - Ramp, Theme Twins & Contrast Matrix Models

public struct OklchRampStop: Identifiable, Codable, Equatable, Sendable {
    public let id: Int
    public let step: Int
    public let oklch: OklchColor
    public let hex: String

    public init(id: Int? = nil, step: Int, oklch: OklchColor, hex: String) {
        self.id = id ?? step
        self.step = step
        self.oklch = oklch
        self.hex = hex
    }
}

public struct DerivedThemeTwins: Equatable, Sendable {
    public let dark: [String: String]
    public let light: [String: String]
    public let highContrast: [String: String]

    public init(
        dark: [String: String],
        light: [String: String],
        highContrast: [String: String]
    ) {
        self.dark = dark
        self.light = light
        self.highContrast = highContrast
    }
}

public struct ContrastPairAudit: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let foregroundToken: String
    public let backgroundToken: String
    public let foregroundHex: String
    public let backgroundHex: String
    public let wcagRatio: Double
    public let apcaLc: Double
    public let passesWCAG: Bool
    public let passesAPCA: Bool
    public let suggestedFixedHex: String

    public init(
        id: String? = nil,
        foregroundToken: String,
        backgroundToken: String,
        foregroundHex: String,
        backgroundHex: String,
        wcagRatio: Double,
        apcaLc: Double,
        passesWCAG: Bool,
        passesAPCA: Bool,
        suggestedFixedHex: String
    ) {
        self.id = id ?? "\(foregroundToken)->\(backgroundToken)"
        self.foregroundToken = foregroundToken
        self.backgroundToken = backgroundToken
        self.foregroundHex = foregroundHex
        self.backgroundHex = backgroundHex
        self.wcagRatio = wcagRatio
        self.apcaLc = apcaLc
        self.passesWCAG = passesWCAG
        self.passesAPCA = passesAPCA
        self.suggestedFixedHex = suggestedFixedHex
    }
}

// MARK: - ColorScience Operations

public enum ColorScience {
    public static let rampSteps: [Int] = [50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 950]

    fileprivate static func oklabToLinearSRGB(l: Double, a: Double, b: Double) -> (r: Double, g: Double, b: Double) {
        let l_ = l + 0.3963377774 * a + 0.2158037573 * b
        let m_ = l - 0.1055613458 * a - 0.0638541728 * b
        let s_ = l - 0.0894841775 * a - 1.2914855480 * b

        let l3 = l_ * l_ * l_
        let m3 = m_ * m_ * m_
        let s3 = s_ * s_ * s_

        return (
            r: +4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3,
            g: -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3,
            b: -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3
        )
    }

    fileprivate static func isInLinearGamut(_ rgb: (r: Double, g: Double, b: Double), tolerance: Double) -> Bool {
        rgb.r >= -tolerance && rgb.r <= 1.0 + tolerance
            && rgb.g >= -tolerance && rgb.g <= 1.0 + tolerance
            && rgb.b >= -tolerance && rgb.b <= 1.0 + tolerance
    }

    /// Generates an 11-stop perceptually uniform OKLCH tonal ramp (50…950) from a seed hex color.
    public static func generateTonalRamp(seedHex: String) -> [OklchRampStop] {
        let seed = OklchColor(hex: seedHex)
        let targetStops: [(step: Int, lightness: Double, chromaScale: Double)] = [
            (50, 0.97, 0.20),
            (100, 0.93, 0.34),
            (200, 0.86, 0.56),
            (300, 0.77, 0.76),
            (400, 0.67, 0.92),
            (500, 0.58, 1.00),
            (600, 0.49, 0.98),
            (700, 0.41, 0.88),
            (800, 0.33, 0.72),
            (900, 0.25, 0.54),
            (950, 0.17, 0.38)
        ]

        return targetStops.map { spec in
            let scaled = OklchColor(
                l: spec.lightness,
                c: seed.c * spec.chromaScale,
                h: seed.h
            )
            let rgb = scaled.toPaletteRGB()
            return OklchRampStop(
                id: spec.step,
                step: spec.step,
                oklch: rgb.toOklch(),
                hex: rgb.hexString
            )
        }
    }

    /// Derives dark, light, and high-contrast semantic token twins from brand (and optional neutral) seeds.
    public static func deriveThemeTwins(brandHex: String, neutralSeedHex: String? = nil) -> DerivedThemeTwins {
        let brand = OklchColor(hex: brandHex)
        let neutralBase = neutralSeedHex.map { OklchColor(hex: $0) } ?? OklchColor(l: 0.25, c: min(brand.c * 0.14, 0.025), h: brand.h)
        let neutralChroma = min(neutralBase.c, 0.028)
        let nh = neutralBase.h

        func hex(_ l: Double, _ c: Double, _ h: Double) -> String {
            OklchColor(l: l, c: c, h: h).hexString
        }

        // Dark twin
        let darkCanvasHex = hex(0.145, neutralChroma * 0.65, nh)
        let darkSurfaceHex = hex(0.195, neutralChroma * 0.75, nh)
        let darkElevatedHex = hex(0.245, neutralChroma * 0.85, nh)
        let darkBorderSubtleHex = hex(0.305, neutralChroma * 0.85, nh)
        let darkBorderStrongHex = hex(0.415, neutralChroma * 0.90, nh)

        let darkCanvasRGB = PaletteRGB(hex: darkCanvasHex)
        let darkSurfaceRGB = PaletteRGB(hex: darkSurfaceHex)
        let darkTextPrimary = suggestFixedHex(
            foreground: PaletteRGB(hex: hex(0.955, neutralChroma * 0.25, nh)),
            background: darkCanvasRGB,
            minWcag: 10.0,
            minApcaLc: 85.0
        )
        let darkTextSecondary = suggestFixedHex(
            foreground: PaletteRGB(hex: hex(0.76, neutralChroma * 0.45, nh)),
            background: darkElevatedHex.isEmpty ? darkSurfaceRGB : PaletteRGB(hex: darkElevatedHex),
            minWcag: 4.5,
            minApcaLc: 60.0
        )
        let darkTextMuted = suggestFixedHex(
            foreground: PaletteRGB(hex: hex(0.65, neutralChroma * 0.45, nh)),
            background: darkSurfaceRGB,
            minWcag: 4.5,
            minApcaLc: 45.0
        )
        let darkAccentHex = suggestFixedHex(
            foreground: OklchColor(l: max(brand.l, 0.56), c: brand.c, h: brand.h).toPaletteRGB(),
            background: darkSurfaceRGB,
            minWcag: 4.5,
            minApcaLc: 55.0
        )
        let darkAccentRGB = PaletteRGB(hex: darkAccentHex)
        let darkOnAccentHex = preferredOnAccent(background: darkAccentRGB, minWcag: 4.5, minApcaLc: 60.0)
        let darkAccentSoftHex = hex(0.26, min(brand.c * 0.42, 0.08), brand.h)
        let darkSuccessHex = suggestFixedHex(foreground: OklchColor(l: 0.72, c: 0.15, h: 152).toPaletteRGB(), background: darkSurfaceRGB, minWcag: 4.5, minApcaLc: 55.0)
        let darkWarningHex = suggestFixedHex(foreground: OklchColor(l: 0.80, c: 0.15, h: 82).toPaletteRGB(), background: darkSurfaceRGB, minWcag: 4.5, minApcaLc: 60.0)
        let darkDangerHex = suggestFixedHex(foreground: OklchColor(l: 0.68, c: 0.18, h: 25).toPaletteRGB(), background: darkSurfaceRGB, minWcag: 4.5, minApcaLc: 55.0)

        let dark: [String: String] = [
            "color.canvas": darkCanvasHex,
            "color.surface": darkSurfaceHex,
            "color.elevated": darkElevatedHex,
            "color.border": darkBorderSubtleHex,
            "color.border.subtle": darkBorderSubtleHex,
            "color.border.strong": darkBorderStrongHex,
            "color.text.primary": darkTextPrimary,
            "color.text.secondary": darkTextSecondary,
            "color.text.muted": darkTextMuted,
            "color.accent": darkAccentHex,
            "color.accent.soft": darkAccentSoftHex,
            "color.on.accent": darkOnAccentHex,
            "color.focus.ring": darkAccentHex,
            "color.success": darkSuccessHex,
            "color.warning": darkWarningHex,
            "color.danger": darkDangerHex
        ]

        // Light twin
        let lightCanvasHex = hex(0.978, neutralChroma * 0.25, nh)
        let lightSurfaceHex = "#ffffff"
        let lightElevatedHex = hex(0.945, neutralChroma * 0.35, nh)
        let lightBorderSubtleHex = hex(0.885, neutralChroma * 0.45, nh)
        let lightBorderStrongHex = hex(0.71, neutralChroma * 0.55, nh)

        let lightCanvasRGB = PaletteRGB(hex: lightCanvasHex)
        let lightSurfaceRGB = PaletteRGB(hex: lightSurfaceHex)
        let lightElevatedRGB = PaletteRGB(hex: lightElevatedHex)
        let lightTextPrimary = suggestFixedHex(
            foreground: PaletteRGB(hex: hex(0.18, neutralChroma * 0.6, nh)),
            background: lightCanvasRGB,
            minWcag: 10.0,
            minApcaLc: 85.0
        )
        let lightTextSecondary = suggestFixedHex(
            foreground: PaletteRGB(hex: hex(0.41, neutralChroma * 0.55, nh)),
            background: lightElevatedRGB,
            minWcag: 4.5,
            minApcaLc: 60.0
        )
        let lightTextMuted = suggestFixedHex(
            foreground: PaletteRGB(hex: hex(0.50, neutralChroma * 0.5, nh)),
            background: lightSurfaceRGB,
            minWcag: 4.5,
            minApcaLc: 50.0
        )
        let lightAccentHex = suggestFixedHex(
            foreground: OklchColor(l: min(brand.l, 0.49), c: brand.c, h: brand.h).toPaletteRGB(),
            background: lightSurfaceRGB,
            minWcag: 4.5,
            minApcaLc: 60.0
        )
        let lightAccentRGB = PaletteRGB(hex: lightAccentHex)
        let lightOnAccentHex = preferredOnAccent(background: lightAccentRGB, minWcag: 4.5, minApcaLc: 60.0)
        let lightAccentSoftHex = hex(0.935, min(brand.c * 0.28, 0.05), brand.h)
        let lightSuccessHex = suggestFixedHex(foreground: OklchColor(l: 0.44, c: 0.14, h: 150).toPaletteRGB(), background: lightSurfaceRGB, minWcag: 4.5, minApcaLc: 60.0)
        let lightWarningHex = suggestFixedHex(foreground: OklchColor(l: 0.48, c: 0.14, h: 68).toPaletteRGB(), background: lightSurfaceRGB, minWcag: 4.5, minApcaLc: 60.0)
        let lightDangerHex = suggestFixedHex(foreground: OklchColor(l: 0.46, c: 0.18, h: 25).toPaletteRGB(), background: lightSurfaceRGB, minWcag: 4.5, minApcaLc: 60.0)

        let light: [String: String] = [
            "color.canvas": lightCanvasHex,
            "color.surface": lightSurfaceHex,
            "color.elevated": lightElevatedHex,
            "color.border": lightBorderSubtleHex,
            "color.border.subtle": lightBorderSubtleHex,
            "color.border.strong": lightBorderStrongHex,
            "color.text.primary": lightTextPrimary,
            "color.text.secondary": lightTextSecondary,
            "color.text.muted": lightTextMuted,
            "color.accent": lightAccentHex,
            "color.accent.soft": lightAccentSoftHex,
            "color.on.accent": lightOnAccentHex,
            "color.focus.ring": lightAccentHex,
            "color.success": lightSuccessHex,
            "color.warning": lightWarningHex,
            "color.danger": lightDangerHex
        ]

        // High Contrast twin (>= 7.0:1 WCAG AAA)
        let hcCanvasHex = "#000000"
        let hcSurfaceHex = "#0a0a0a"
        let hcElevatedHex = "#161616"
        let hcSurfaceRGB = PaletteRGB(hex: hcSurfaceHex)
        let hcAccentHex = suggestFixedHex(
            foreground: OklchColor(l: 0.85, c: max(brand.c, 0.14), h: brand.h).toPaletteRGB(),
            background: hcSurfaceRGB,
            minWcag: 7.0,
            minApcaLc: 75.0
        )
        let hcAccentRGB = PaletteRGB(hex: hcAccentHex)
        let hcOnAccentHex = preferredOnAccent(background: hcAccentRGB, minWcag: 7.0, minApcaLc: 75.0)

        let highContrast: [String: String] = [
            "color.canvas": hcCanvasHex,
            "color.surface": hcSurfaceHex,
            "color.elevated": hcElevatedHex,
            "color.border": "#b3b3b3",
            "color.border.subtle": "#8c8c8c",
            "color.border.strong": "#ffffff",
            "color.text.primary": "#ffffff",
            "color.text.secondary": "#e5e5e5",
            "color.text.muted": "#d4d4d4",
            "color.accent": hcAccentHex,
            "color.accent.soft": hex(0.24, min(brand.c * 0.4, 0.08), brand.h),
            "color.on.accent": hcOnAccentHex,
            "color.focus.ring": hcAccentHex,
            "color.success": suggestFixedHex(foreground: OklchColor(l: 0.84, c: 0.17, h: 148).toPaletteRGB(), background: hcSurfaceRGB, minWcag: 7.0, minApcaLc: 75.0),
            "color.warning": suggestFixedHex(foreground: OklchColor(l: 0.90, c: 0.16, h: 90).toPaletteRGB(), background: hcSurfaceRGB, minWcag: 7.0, minApcaLc: 75.0),
            "color.danger": suggestFixedHex(foreground: OklchColor(l: 0.78, c: 0.17, h: 25).toPaletteRGB(), background: hcSurfaceRGB, minWcag: 7.0, minApcaLc: 75.0)
        ]

        return DerivedThemeTwins(dark: dark, light: light, highContrast: highContrast)
    }

    /// White or black, whichever reads on an accent: white when it meets both floors, else black when it does,
    /// else the one with the higher ratio.
    static func preferredOnAccent(background: PaletteRGB, minWcag: Double, minApcaLc: Double) -> String {
        let white = PaletteRGB(hex: "#ffffff")
        let black = PaletteRGB(hex: "#000000")
        let whiteRatio = PaletteRGB.wcagContrastRatio(white, background)
        let blackRatio = PaletteRGB.wcagContrastRatio(black, background)
        let whiteApca = abs(apcaContrast(text: white, background: background))
        let blackApca = abs(apcaContrast(text: black, background: background))

        if whiteRatio >= minWcag && whiteApca >= minApcaLc && whiteRatio >= blackRatio {
            return "#ffffff"
        }
        if blackRatio >= minWcag && blackApca >= minApcaLc {
            return "#000000"
        }
        return whiteRatio >= blackRatio ? "#ffffff" : "#000000"
    }

    /// Exact SAPC-APCA 0.0.98G-4g contrast calculation returning signed Lc.
    public static func apcaContrast(text: PaletteRGB, background: PaletteRGB) -> Double {
        let mainTRC = 2.4
        let sRco = 0.2126729
        let sGco = 0.7151522
        let sBco = 0.0721750

        let normBG = 0.56
        let normTXT = 0.57
        let revTXT = 0.62
        let revBG = 0.65

        let blkThrs = 0.022
        let blkClmp = 1.414
        let scaleBoW = 1.14
        let scaleWoB = 1.14
        let loBoWoffset = 0.027
        let loWoBoffset = 0.027
        let deltaYmin = 0.0005
        let loClip = 0.1

        func luminance(_ rgb: PaletteRGB) -> Double {
            let r = pow(Double(rgb.r) / 255.0, mainTRC)
            let g = pow(Double(rgb.g) / 255.0, mainTRC)
            let b = pow(Double(rgb.b) / 255.0, mainTRC)
            var y = sRco * r + sGco * g + sBco * b
            if y <= blkThrs {
                y += pow(blkThrs - y, blkClmp)
            }
            return y
        }

        let txtY = luminance(text)
        let bgY = luminance(background)
        if abs(bgY - txtY) < deltaYmin {
            return 0.0
        }

        let outputContrast: Double
        if bgY > txtY {
            let sapc = (pow(bgY, normBG) - pow(txtY, normTXT)) * scaleBoW
            outputContrast = sapc < loClip ? 0.0 : sapc - loBoWoffset
        } else {
            let sapc = (pow(bgY, revBG) - pow(txtY, revTXT)) * scaleWoB
            outputContrast = sapc > -loClip ? 0.0 : sapc + loWoBoffset
        }

        return outputContrast * 100.0
    }

    /// Euclidean perceptual distance in OKLab space.
    public static func deltaE(a: OklchColor, b: OklchColor) -> Double {
        let arad = a.h * .pi / 180.0
        let brad = b.h * .pi / 180.0
        let dL = a.l - b.l
        let dA = a.c * cos(arad) - b.c * cos(brad)
        let dB = a.c * sin(arad) - b.c * sin(brad)
        return sqrt(dL * dL + dA * dA + dB * dB)
    }

    /// Suggests the nearest foreground hex meeting WCAG and APCA targets by adjusting ONLY OKLCH lightness (preserving H and C).
    public static func suggestFixedHex(
        foreground: PaletteRGB,
        background: PaletteRGB,
        minWcag: Double,
        minApcaLc: Double
    ) -> String {
        let currentWcag = PaletteRGB.wcagContrastRatio(foreground, background)
        let currentApca = abs(apcaContrast(text: foreground, background: background))
        if currentWcag >= minWcag && currentApca >= minApcaLc {
            return foreground.hexString
        }

        let base = foreground.toOklch()
        let bgL = background.toOklch().l
        let preferredDirections: [Double] = bgL < 0.5 ? [1.0, -1.0] : [-1.0, 1.0]

        var bestPass: (hex: String, dist: Double)? = nil
        var bestFallbackHex = background.relativeLuminance > 0.5 ? "#000000" : "#ffffff"
        var bestFallbackScore = -1.0

        for dir in preferredDirections {
            var step = 0.005
            while step <= 1.0 {
                let candidateL = base.l + dir * step
                if candidateL < 0.0 || candidateL > 1.0 {
                    break
                }
                let rgb = OklchColor(l: candidateL, c: base.c, h: base.h).toPaletteRGB()
                let ratio = PaletteRGB.wcagContrastRatio(rgb, background)
                let apca = abs(apcaContrast(text: rgb, background: background))
                if ratio >= minWcag && apca >= minApcaLc {
                    let dist = abs(candidateL - base.l)
                    if bestPass == nil || dist < bestPass!.dist {
                        bestPass = (rgb.hexString, dist)
                    }
                    break
                }
                let score = min(ratio / max(minWcag, 0.01), apca / max(minApcaLc, 0.01))
                if score > bestFallbackScore {
                    bestFallbackScore = score
                    bestFallbackHex = rgb.hexString
                }
                step += 0.005
            }
        }

        return bestPass?.hex ?? bestFallbackHex
    }

    private static let auditedPairs: [(fg: String, bg: String)] = [
        ("color.text.primary", "color.canvas"),
        ("color.text.primary", "color.surface"),
        ("color.text.primary", "color.elevated"),
        ("color.text.secondary", "color.canvas"),
        ("color.text.secondary", "color.surface"),
        ("color.text.muted", "color.surface"),
        ("color.on.accent", "color.accent"),
        ("color.accent", "color.canvas"),
        ("color.accent", "color.surface"),
        ("color.success", "color.surface"),
        ("color.warning", "color.surface"),
        ("color.danger", "color.surface")
    ]

    /// Audits semantic foreground/background token pairs against the design system's guardrail thresholds.
    public static func auditContrastMatrix(for ds: DesignSystemModel, lightMode: Bool) -> [ContrastPairAudit] {
        auditContrastMatrix(for: ds, variant: ThemeVariant(lightMode: lightMode))
    }

    /// Audits the same pairs with the colours of one variant.
    public static func auditContrastMatrix(for ds: DesignSystemModel, variant: ThemeVariant) -> [ContrastPairAudit] {
        let minWcag = ds.guardrails.minWcagContrast
        let minApca = ds.guardrails.minApcaBodyLc

        var results: [ContrastPairAudit] = []
        for pair in auditedPairs {
            let fgHex = ds.resolvedColorHex(named: pair.fg, variant: variant, fallback: "")
            let bgHex = ds.resolvedColorHex(named: pair.bg, variant: variant, fallback: "")
            guard !fgHex.isEmpty, !bgHex.isEmpty else { continue }

            let fgRGB = PaletteRGB(hex: fgHex)
            let bgRGB = PaletteRGB(hex: bgHex)
            let wcag = PaletteRGB.wcagContrastRatio(fgRGB, bgRGB)
            let apca = apcaContrast(text: fgRGB, background: bgRGB)
            let passesWCAG = wcag >= minWcag
            let passesAPCA = abs(apca) >= minApca
            let suggested = (passesWCAG && passesAPCA)
                ? fgHex
                : suggestFixedHex(foreground: fgRGB, background: bgRGB, minWcag: minWcag, minApcaLc: minApca)

            results.append(ContrastPairAudit(
                foregroundToken: pair.fg,
                backgroundToken: pair.bg,
                foregroundHex: fgHex,
                backgroundHex: bgHex,
                wcagRatio: wcag,
                apcaLc: apca,
                passesWCAG: passesWCAG,
                passesAPCA: passesAPCA,
                suggestedFixedHex: suggested
            ))
        }
        return results
    }

    /// Automatically repairs failing foreground tokens in-place (preserving OKLCH hue/chroma where possible) and returns how many tokens changed.
    @discardableResult
    public static func autoFixFailingPairs(in ds: inout DesignSystemModel, lightMode: Bool) -> Int {
        var updatedTokens = Set<String>()
        let minWcag = ds.guardrails.minWcagContrast
        let minApca = ds.guardrails.minApcaBodyLc

        // Iterate up to 3 passes to ensure multi-surface foreground tokens converge cleanly.
        for _ in 0..<3 {
            let failing = auditContrastMatrix(for: ds, lightMode: lightMode).filter { !$0.passesWCAG || !$0.passesAPCA }
            if failing.isEmpty { break }

            // Group failing pairs by foreground token so we pick the strongest fix satisfying all its backgrounds.
            let grouped = Dictionary(grouping: failing, by: \.foregroundToken)
            var changedInPass = false

            for fgToken in grouped.keys.sorted() {
                guard let pairs = grouped[fgToken], !pairs.isEmpty else { continue }
                let currentHex = ds.resolvedColorHex(named: fgToken, lightMode: lightMode, fallback: "")
                guard !currentHex.isEmpty else { continue }
                let base = OklchColor(hex: currentHex)

                // Find candidate lightness shift that satisfies all failing backgrounds for this foreground token.
                let bgs = pairs.map { PaletteRGB(hex: $0.backgroundHex) }
                let avgBgL = bgs.map { $0.toOklch().l }.reduce(0.0, +) / Double(bgs.count)
                let dirs: [Double] = avgBgL < 0.5 ? [1.0, -1.0] : [-1.0, 1.0]

                var chosenHex: String? = nil
                var bestDist = Double.greatestFiniteMagnitude
                for dir in dirs {
                    var step = 0.005
                    while step <= 1.0 {
                        let candL = base.l + dir * step
                        if candL < 0.0 || candL > 1.0 { break }
                        let rgb = OklchColor(l: candL, c: base.c, h: base.h).toPaletteRGB()
                        let passesAll = bgs.allSatisfy { bg in
                            PaletteRGB.wcagContrastRatio(rgb, bg) >= minWcag
                                && abs(apcaContrast(text: rgb, background: bg)) >= minApca
                        }
                        if passesAll {
                            let dist = abs(candL - base.l)
                            if dist < bestDist {
                                bestDist = dist
                                chosenHex = rgb.hexString
                            }
                            break
                        }
                        step += 0.005
                    }
                }

                let finalHex = chosenHex ?? pairs.first!.suggestedFixedHex
                if finalHex.lowercased() != currentHex.lowercased() {
                    if lightMode {
                        ds.lightTokenOverrides[fgToken] = finalHex
                    } else {
                        if let idx = ds.tokens.firstIndex(where: { $0.name == fgToken }) {
                            ds.tokens[idx].value = finalHex
                        }
                        if ds.darkTokenOverrides[fgToken] != nil {
                            ds.darkTokenOverrides[fgToken] = finalHex
                        }
                    }
                    updatedTokens.insert(fgToken)
                    changedInPass = true
                }
            }

            if !changedInPass { break }
        }

        return updatedTokens.count
    }

    /// Simulates color vision deficiency using Viénot/Brettel linear sRGB 3×3 transformation matrices.
    public static func simulateColorblindness(_ hex: String, mode: ColorblindnessMode) -> String {
        if mode == .normal {
            return PaletteRGB(hex: hex).hexString
        }
        let rgb = PaletteRGB(hex: hex)
        func toLinear(_ byte: UInt8) -> Double {
            let s = Double(byte) / 255.0
            return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        func toSRGB(_ linear: Double) -> UInt8 {
            let c = min(max(linear, 0.0), 1.0)
            let s = c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1.0 / 2.4) - 0.055
            return UInt8((min(max(s, 0.0), 1.0) * 255.0).rounded())
        }
        let r = toLinear(rgb.r)
        let g = toLinear(rgb.g)
        let b = toLinear(rgb.b)

        let nr: Double, ng: Double, nb: Double
        switch mode {
        case .normal:
            nr = r; ng = g; nb = b
        case .protanopia:
            nr = 0.152286 * r + 1.052583 * g - 0.204868 * b
            ng = 0.114503 * r + 0.786281 * g + 0.099216 * b
            nb = -0.003882 * r - 0.048116 * g + 1.051998 * b
        case .deuteranopia:
            nr = 0.367322 * r + 0.860646 * g - 0.227968 * b
            ng = 0.280085 * r + 0.672501 * g + 0.047413 * b
            nb = -0.011820 * r + 0.042940 * g + 0.968881 * b
        case .tritanopia:
            nr = 1.255528 * r - 0.076749 * g - 0.178779 * b
            ng = -0.078411 * r + 0.930809 * g + 0.147602 * b
            nb = 0.004733 * r + 0.691367 * g + 0.303900 * b
        }

        return PaletteRGB(r: toSRGB(nr), g: toSRGB(ng), b: toSRGB(nb)).hexString
    }
}
