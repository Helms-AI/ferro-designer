import SwiftUI
import AppKit
import FerroDesignerKit

extension Color {
    init(rgb: PaletteRGB) {
        self.init(
            red: Double(rgb.r) / 255.0,
            green: Double(rgb.g) / 255.0,
            blue: Double(rgb.b) / 255.0
        )
    }
}

extension NSColor {
    convenience init(rgb: PaletteRGB) {
        self.init(
            srgbRed: CGFloat(rgb.r) / 255.0,
            green: CGFloat(rgb.g) / 255.0,
            blue: CGFloat(rgb.b) / 255.0,
            alpha: 1.0
        )
    }
}

struct BezierBrandMark: View {
    let palette: ThemePalette

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(rgb: palette.bgElevated))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color(rgb: palette.borderStrong), lineWidth: 1)
                )
            Path { path in
                path.move(to: CGPoint(x: 6, y: 18))
                path.addCurve(to: CGPoint(x: 18, y: 6), control1: CGPoint(x: 8, y: 8), control2: CGPoint(x: 13, y: 6))
                path.move(to: CGPoint(x: 7, y: 18))
                path.addLine(to: CGPoint(x: 7, y: 6))
                path.addLine(to: CGPoint(x: 15, y: 6))
            }
            .stroke(Color(rgb: palette.textPrimary), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            Circle()
                .fill(Color(rgb: palette.accent))
                .frame(width: 5, height: 5)
                .offset(x: 5, y: -5)
        }
        .frame(width: 24, height: 24)
    }
}

struct StatusTag: View {
    let text: String
    let tone: Color
    let isStatus: Bool
    var cornerRadius: CGFloat = 4

    init(_ text: String, tone: Color, isStatus: Bool = true, cornerRadius: CGFloat = 4) {
        self.text = text
        self.tone = tone
        self.isStatus = isStatus
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        HStack(spacing: 5) {
            if isStatus {
                Circle()
                    .fill(tone)
                    .frame(width: 6, height: 6)
            }
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isStatus ? tone : tone.opacity(0.92))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tone.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

/// The contrast standing of a design system as one tag. Hovering names the pair behind the grade.
struct ContrastStandingTag: View {
    let standing: ContrastStanding
    let palette: ThemePalette

    private var tone: PaletteRGB {
        if standing.meetsTarget { return palette.success }
        return standing.isAudited ? palette.warning : palette.textMuted
    }

    var body: some View {
        StatusTag(standing.label, tone: Color(rgb: tone), cornerRadius: palette.radiusSm)
            .help(standing.detail)
            .accessibilityLabel("\(standing.label). \(standing.detail)")
    }
}

struct FerroPrimaryButton: View {
    let title: String
    let palette: ThemePalette
    var isDisabled: Bool = false
    var isLoading: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isLoading {
                    ProgressView()
                        .controlSize(.mini)
                }
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(isDisabled ? Color(rgb: palette.textSecondary) : Color(rgb: palette.accentFg))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(isDisabled ? Color(rgb: palette.bgElevated) : Color(rgb: palette.accent).opacity(isLoading ? 0.85 : 1.0))
            .overlay(
                RoundedRectangle(cornerRadius: palette.radiusSm)
                    .stroke(isDisabled ? Color(rgb: palette.borderSubtle) : Color.clear, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: palette.radiusSm))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled || isLoading)
    }
}

struct FerroSecondaryButton: View {
    let title: String
    let palette: ThemePalette
    var isActive: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isDisabled ? Color(rgb: palette.textMuted) : (isActive ? Color(rgb: palette.textPrimary) : Color(rgb: palette.textSecondary)))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(isDisabled ? Color(rgb: palette.bgElevated).opacity(0.6) : (isActive ? Color(rgb: palette.bgElevated) : Color.clear))
                .overlay(
                    RoundedRectangle(cornerRadius: palette.radiusSm)
                        .stroke(isActive ? Color(rgb: palette.borderStrong) : Color(rgb: palette.borderSubtle), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: palette.radiusSm))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }
}

/// Token-styled dropdown menu picker with a single disclosure chevron (no macOS double-arrow popup chrome).
struct StudioMenuPicker<T: Hashable>: View {
    @Binding var selection: T
    let options: [T]
    let label: (T) -> String
    let palette: ThemePalette

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { opt in
                Button {
                    selection = opt
                } label: {
                    if opt == selection {
                        Label(label(opt), systemImage: "checkmark")
                    } else {
                        Text(label(opt))
                    }
                }
            }
        } label: {
            Text(label(selection))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(rgb: palette.textPrimary))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.leading, 10)
                .padding(.trailing, 24)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        // The plain button style lays the label out in the given width, so a long name is shortened before the arrow.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .background(Color(rgb: palette.bgElevated))
        .overlay(alignment: .trailing) {
            Image(systemName: "chevron.down")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(Color(rgb: palette.textMuted))
                .padding(.trailing, 9)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay(
            RoundedRectangle(cornerRadius: palette.radiusSm + 2)
                .stroke(Color(rgb: palette.borderSubtle), lineWidth: 1)
                .allowsHitTesting(false)
        )
        .clipShape(RoundedRectangle(cornerRadius: palette.radiusSm + 2))
    }
}

struct StudioActionMenu<MenuContent: View>: View {
    let title: String
    let palette: ThemePalette
    var displayTitle: String? = nil
    @ViewBuilder let menuContent: () -> MenuContent

    var body: some View {
        HStack(spacing: 5) {
            Text(displayTitle ?? title)
                .accessibilityLabel(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(rgb: palette.textSecondary))
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color(rgb: palette.textMuted))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(rgb: palette.bgElevated))
        .overlay {
            Menu {
                menuContent()
            } label: {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .accessibilityLabel(title)
        }
        .overlay(
            RoundedRectangle(cornerRadius: palette.radiusSm + 2)
                .stroke(Color(rgb: palette.borderSubtle), lineWidth: 1)
                .allowsHitTesting(false)
        )
        .clipShape(RoundedRectangle(cornerRadius: palette.radiusSm + 2))
        .fixedSize()
    }
}
