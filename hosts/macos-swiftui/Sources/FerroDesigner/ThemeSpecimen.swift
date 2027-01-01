import SwiftUI
import FerroDesignerKit

struct ThemeSpecimen: View {
    let palette: ThemePalette

    var body: some View {
        let mode: ThemeVariant = palette.id == .highContrast ? .highContrast : (palette.isDark ? .dark : .light)
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(mode.label).font(.headline).foregroundStyle(Color(rgb: palette.textPrimary))
                Spacer()
                Text("Accent").font(.callout.bold()).foregroundStyle(Color(rgb: palette.accentFg))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color(rgb: palette.accent), in: RoundedRectangle(cornerRadius: palette.radiusSm))
            }
            .padding(12)
            .background(Color(rgb: palette.bgCanvas), in: RoundedRectangle(cornerRadius: palette.radiusSm))
            Text("Text \(ContrastLevel.ratioText(palette.textOnCanvasContrast)) · Accent \(ContrastLevel.ratioText(palette.accentButtonContrast)) · \(palette.passesWCAG ? "Meets" : "Below") \(ContrastLevel(ratio: palette.minimumContrastRequired).name) for these pairs")
                .font(.caption)
        }
    }
}
