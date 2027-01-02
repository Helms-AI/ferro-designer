import FerroUIKit

extension ThemePalette {
    /// Ferro UI's own rule for a theme that names no accent text: the accent when it is readable on
    /// every background, or else the accent with just enough of the text color mixed in.
    static func readableAccentText(
        accent: PaletteRGB, accentFg: PaletteRGB, text: PaletteRGB,
        canvas: PaletteRGB, surface: PaletteRGB, elevated: PaletteRGB, isDark: Bool
    ) -> PaletteRGB {
        func rgb(_ color: PaletteRGB) -> FerroRgb { FerroRgb(r: color.r, g: color.g, b: color.b) }
        // The rule reads the accent, the text and the three backgrounds. The other colors do not change it.
        let derived = FerroThemeTokens(
            bgCanvas: rgb(canvas), bgSurface: rgb(surface), bgElevated: rgb(elevated),
            borderSubtle: rgb(elevated), borderStrong: rgb(elevated),
            textPrimary: rgb(text), textSecondary: rgb(text), textMuted: rgb(text),
            accent: rgb(accent), accentFg: rgb(accentFg),
            success: rgb(accent), warning: rgb(accent), danger: rgb(accent),
            radiusSm: 0, isDark: isDark
        ).accentText
        return PaletteRGB(r: derived.r, g: derived.g, b: derived.b)
    }
}
