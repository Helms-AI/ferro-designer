import Foundation

/// Finds the colours behind a theme that the shared engine rejects for contrast.
///
/// The engine decides whether a theme passes. This only explains a rejection, and always runs after one.
enum ThemeContrast {
    struct Failure: Equatable {
        struct Side: Equatable {
            let field: String
            let hex: String
            /// The token or section the colour comes from. Nil for a colour of the base theme or the draft.
            let origin: String?
        }

        let mode: ThemeVariant
        let text: Side
        let background: Side
        let ratio: Double
        let required: Double
    }

    /// The pairs that ferro-theme checks in every variant.
    private static let pairs: [(text: String, background: String)] = [
        ("text_primary", "bg_canvas"), ("text_primary", "bg_surface"), ("text_primary", "bg_elevated"),
        ("text_secondary", "bg_surface"), ("text_muted", "bg_surface"), ("text_muted", "bg_elevated"),
        ("accent_fg", "accent"), ("reason", "bg_surface"),
        ("info", "info_soft"), ("warning", "warning_soft"), ("danger", "danger_soft"),
        ("terminal_fg", "terminal_bg"), ("terminal_ansi_muted", "terminal_bg"), ("terminal_fg", "terminal_selection_bg"),
        ("chart_tooltip_fg", "chart_tooltip_bg"), ("chart_tick", "bg_surface")
    ]

    /// Fields that follow another field while the theme does not set them.
    private static let followed: [String: String] = [
        "terminal_bg": "bg_canvas", "terminal_fg": "text_primary", "terminal_ansi_muted": "text_muted",
        "terminal_selection_bg": "accent_soft", "chart_tooltip_bg": "bg_elevated", "chart_tooltip_fg": "text_primary",
        "chart_tick": "text_secondary"
    ]

    static func failures(in variant: PortableVariant, origins: [String: String]) -> [Failure] {
        guard let mode = SharedAppearance.Mode(rawValue: variant.mode.rawValue),
              let own = try? variant.resolved(),
              let base = try? ThemeEngine.snapshot(SharedAppearance(theme: variant.base.rawValue, mode: mode), source: Data(),
                                                   systemDark: variant.mode != .light).tokens else { return [] }
        func side(_ field: String) -> Failure.Side? {
            let set = own[field] != nil ? field : (followed[field] ?? field)
            guard let hex = (own[set] ?? base[field])?.string else { return nil }
            return Failure.Side(field: field, hex: hex, origin: origins[set])
        }
        let required = variant.mode == .highContrast ? ContrastLevel.aaaRatio : ContrastLevel.aaRatio
        var found: [Failure] = []
        for pair in pairs {
            guard let text = side(pair.text), let background = side(pair.background) else { continue }
            let ratio = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: text.hex), PaletteRGB(hex: background.hex))
            // A terminal or chart colour that follows a named pair fails with it. One report is enough.
            let known = found.contains { $0.text.hex == text.hex && $0.background.hex == background.hex }
            guard ratio < required, !known else { continue }
            found.append(Failure(mode: variant.mode, text: text, background: background, ratio: ratio, required: required))
        }
        return found
    }

    static func message(for failures: [Failure]) -> String {
        func name(_ side: Failure.Side) -> String {
            "\(side.field) \(side.hex)" + (side.origin.map { " from \($0)" } ?? "")
        }
        let shown = failures.prefix(3).map { failure in
            "\(failure.mode.label): \(name(failure.text)) on \(name(failure.background)) has a contrast of "
                + "\(ContrastLevel.ratioText(failure.ratio, decimals: 2)) and needs \(ContrastLevel.ratioText(failure.required))."
        }
        let more = failures.count - shown.count
        return (shown + (more > 0 ? ["\(more) more \(more == 1 ? "pair fails" : "pairs fail")."] : [])
            + ["Change one color of each pair."]).joined(separator: " ")
    }
}
