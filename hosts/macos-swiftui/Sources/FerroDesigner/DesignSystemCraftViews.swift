import SwiftUI
import AppKit
import FerroDesignerKit

// MARK: - Shared Atomic Form Controls (Persistent Labels, Square Checkboxes, Switches)

struct StudioFormFieldLabel: View {
    let text: String
    var detail: String = ""
    let palette: ThemePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(text)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color(rgb: palette.textPrimary))
                .lineLimit(1)
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(rgb: palette.textMuted))
                    .lineLimit(2)
            }
        }
    }
}

struct StudioSquareCheckbox: View {
    let isChecked: Bool
    var isDisabled: Bool = false
    let accent: Color
    let onAccent: Color
    let border: Color
    let surface: Color
    var radius: CGFloat = 3

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: min(4, radius))
                .fill(isChecked ? accent : surface)
                .overlay(
                    RoundedRectangle(cornerRadius: min(4, radius))
                        .stroke(isChecked ? accent : border, lineWidth: 1.5)
                )
            if isChecked {
                Image(systemName: "checkmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(onAccent)
            }
        }
        .frame(width: 16, height: 16)
        .opacity(isDisabled ? 0.5 : 1.0)
    }
}

struct StudioNumericFieldRow: View {
    let label: String
    let detail: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let unit: String
    let palette: ThemePalette

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            StudioFormFieldLabel(text: label, detail: detail, palette: palette)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                Button {
                    value = max(range.lowerBound, value - 1)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(value <= range.lowerBound ? Color(rgb: palette.textMuted) : Color(rgb: palette.textPrimary))
                        .frame(width: 24, height: 24)
                        .background(Color(rgb: palette.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: palette.radiusSm).stroke(Color(rgb: palette.borderSubtle), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(value <= range.lowerBound)

                Text("\(value)\(unit)")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(Color(rgb: palette.textPrimary))
                    .frame(minWidth: 54, alignment: .center)

                Button {
                    value = min(range.upperBound, value + 1)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(value >= range.upperBound ? Color(rgb: palette.textMuted) : Color(rgb: palette.textPrimary))
                        .frame(width: 24, height: 24)
                        .background(Color(rgb: palette.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: palette.radiusSm).stroke(Color(rgb: palette.borderSubtle), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(value >= range.upperBound)
            }
        }
        .padding(.vertical, 6)
    }
}

struct StudioSwitchRow: View {
    let label: String
    let detail: String
    @Binding var isOn: Bool
    let palette: ThemePalette

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            StudioFormFieldLabel(text: label, detail: detail, palette: palette)
            Spacer(minLength: 12)
            Toggle(label, isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
        .padding(.vertical, 5)
    }
}

@MainActor
private func sectionCardHeader(title: String, subtitle: String, palette p: ThemePalette) -> some View {
    VStack(alignment: .leading, spacing: 2) {
        Text(title)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color(rgb: p.textPrimary))
        Text(subtitle)
            .font(.system(size: 12))
            .foregroundStyle(Color(rgb: p.textSecondary))
    }
}

private func readableOnHex(_ hex: String) -> Color {
    let rgb = PaletteRGB(hex: hex)
    return PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#ffffff"), rgb) >= 4.5
        ? .white
        : Color(rgb: PaletteRGB(hex: "#0b0d12"))
}

private func isValidHex(_ raw: String) -> Bool {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let stripped = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
    guard stripped.count == 6 || stripped.count == 3 else { return false }
    return stripped.allSatisfy { $0.isHexDigit }
}

private func normalizedHex(_ raw: String, fallback: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard isValidHex(trimmed) else { return fallback }
    return trimmed.hasPrefix("#") ? trimmed.lowercased() : "#\(trimmed.lowercased())"
}

// MARK: - 1. OKLCH Tonal Generator Card

struct OklchTonalGeneratorCard: View {
    @Bindable var store: StudioStore
    let ds: DesignSystemModel
    let tokens: ResolvedDesignTokens
    let palette: ThemePalette
    let lightMode: Bool

    @State private var seedHex: String = ""
    @State private var rampPrefix: String = "brand"
    @State private var neutralSeedHex: String = ""
    @State private var statusMessage: String = ""

    private var activeSeedHex: String {
        normalizedHex(seedHex.isEmpty ? tokens.accentRGB.hexString : seedHex, fallback: tokens.accentRGB.hexString)
    }

    private var stops: [OklchRampStop] {
        ColorScience.generateTonalRamp(seedHex: activeSeedHex)
    }

    var body: some View {
        let p = palette
        let seedOklch = OklchColor(hex: activeSeedHex)

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                sectionCardHeader(
                    title: "OKLCH Tonal Generator",
                    subtitle: "Perceptually uniform 11-step ramp (50–950) with constant hue.",
                    palette: p
                )
                Spacer()
                Text(String(format: "L %.2f · C %.3f · H %.0f°", seedOklch.l, seedOklch.c, seedOklch.h))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(rgb: p.bgElevated))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            }

            // Persistent-label inputs
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Seed hex")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color(rgb: PaletteRGB(hex: activeSeedHex)))
                            .frame(width: 22, height: 22)
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(rgb: p.borderStrong), lineWidth: 1))
                        TextField("#347cff", text: $seedHex)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 110)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Token prefix")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    TextField("brand", text: $rampPrefix)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 110)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Neutral seed (optional)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    TextField("Auto from brand", text: $neutralSeedHex)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 136)
                }

                Spacer(minLength: 8)

                FerroSecondaryButton(
                    title: "Apply Tonal Ramp",
                    palette: p,
                    isDisabled: rampPrefix.trimmingCharacters(in: .whitespaces).isEmpty
                ) {
                    let prefix = rampPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
                    store.applyOklchTonalRamp(prefix: prefix, seedHex: activeSeedHex)
                    statusMessage = "Applied \(prefix).50–950 tonal ramp from \(activeSeedHex)."
                }

                FerroSecondaryButton(title: "Derive Dark/Light/HC Twins", palette: p) {
                    let neutral = neutralSeedHex.trimmingCharacters(in: .whitespacesAndNewlines)
                    let resolvedNeutral = isValidHex(neutral) ? normalizedHex(neutral, fallback: "") : nil
                    store.applyDerivedThemeTwins(brandHex: activeSeedHex, neutralSeedHex: resolvedNeutral)
                    statusMessage = "Derived Dark, Light & High-Contrast twins from \(activeSeedHex)."
                }
            }

            // Live 11-step perceptual ramp strip
            HStack(spacing: 2) {
                ForEach(stops) { stop in
                    let fg = readableOnHex(stop.hex)
                    VStack(spacing: 4) {
                        Text("\(stop.step)")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(fg)
                        Text(stop.hex)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(fg.opacity(0.9))
                            .lineLimit(1)
                        Text(String(format: "L%.2f", stop.oklch.l))
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(fg.opacity(0.78))
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 2)
                    .frame(maxWidth: .infinity)
                    .background(Color(rgb: PaletteRGB(hex: stop.hex)))
                    .clipShape(RoundedRectangle(cornerRadius: max(2, p.radiusSm)))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(stop.hex, forType: .string)
                        statusMessage = "Copied \(stop.step) (\(stop.hex)) to clipboard."
                    }
                    .help("Click to copy \(stop.hex)")
                }
            }

            if !statusMessage.isEmpty {
                Text(statusMessage)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.success))
            }
        }
        .padding(16)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
        .onAppear {
            if seedHex.isEmpty {
                seedHex = tokens.accentRGB.hexString
            }
        }
        .onChange(of: ds.id) { _, _ in
            seedHex = tokens.accentRGB.hexString
            statusMessage = ""
        }
    }
}

// MARK: - 2. Dual WCAG 2.1 + APCA (Lc) Contrast Matrix Heatmap

struct ContrastMatrixHeatmapView: View {
    @Bindable var store: StudioStore
    let ds: DesignSystemModel
    let palette: ThemePalette
    let variant: ThemeVariant

    @State private var lastFixNote: String = ""

    var body: some View {
        let p = palette
        let audits = ColorScience.auditContrastMatrix(for: ds, variant: variant)
        let failingCount = audits.filter { !$0.passesWCAG || !$0.passesAPCA }.count
        let passingCount = audits.count - failingCount
        // The repair changes dark and light colours. It does not reach the high-contrast ones.
        let canRepair = variant != .highContrast

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                sectionCardHeader(
                    title: "Dual Contrast Matrix",
                    subtitle: "WCAG 2.1 ratio paired with SAPC-APCA perceptual Lc (\(variant.label) mode).",
                    palette: p
                )
                Spacer()
                Text("\(passingCount)/\(audits.count) passing")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(failingCount == 0 ? Color(rgb: p.success) : Color(rgb: p.textSecondary))
                FerroSecondaryButton(
                    title: failingCount == 0 ? "All Pairs Pass" : "Auto-Fix Failing Pairs (\(failingCount))",
                    palette: p,
                    isDisabled: failingCount == 0 || !canRepair
                ) {
                    let fixed = store.autoFixContrastMatrix(lightMode: variant == .light)
                    lastFixNote = fixed > 0
                        ? "Adjusted \(fixed) foreground token\(fixed == 1 ? "" : "s") to satisfy WCAG & APCA thresholds."
                        : "All audited pairs already meet contrast targets."
                }
            }

            if !canRepair, failingCount > 0 {
                Text("Auto-fix changes dark and light colours only.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.textSecondary))
            }

            if audits.isEmpty {
                Text("Add semantic foreground and background color tokens to audit contrast pairs.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color(rgb: p.textSecondary))
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(audits) { pair in
                        let bothPass = pair.passesWCAG && pair.passesAPCA
                        let partial = pair.passesWCAG != pair.passesAPCA
                        let tone = bothPass ? Color(rgb: p.success) : (partial ? Color(rgb: p.warning) : Color(rgb: p.danger))
                        let label = bothPass ? "Pass" : (partial ? "Partial" : "Fail")

                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                // Live mini specimen swatch
                                ZStack {
                                    RoundedRectangle(cornerRadius: max(2, p.radiusSm))
                                        .fill(Color(rgb: PaletteRGB(hex: pair.backgroundHex)))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: max(2, p.radiusSm))
                                                .stroke(Color(rgb: p.borderSubtle), lineWidth: 1)
                                        )
                                    Text("Aa")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(Color(rgb: PaletteRGB(hex: pair.foregroundHex)))
                                }
                                .frame(width: 44, height: 32)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(pair.foregroundToken)
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Text("on \(pair.backgroundToken)")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textSecondary))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer(minLength: 4)
                                StatusTag(label, tone: tone, cornerRadius: p.radiusSm)
                            }

                            HStack(spacing: 12) {
                                HStack(spacing: 4) {
                                    Text("WCAG")
                                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textMuted))
                                    Text(ContrastLevel.ratioText(pair.wcagRatio))
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                }
                                HStack(spacing: 4) {
                                    Text("APCA")
                                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textMuted))
                                    Text(ContrastLevel.lcText(pair.apcaLc, signed: true))
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                }
                                Spacer()
                                if !bothPass {
                                    Text("Fix \(pair.suggestedFixedHex)")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textSecondary))
                                }
                            }
                        }
                        .padding(10)
                        .background(tone.opacity(p.isDark ? 0.08 : 0.06))
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(tone.opacity(0.35), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                    }
                }
            }

            if !lastFixNote.isEmpty {
                Text(lastFixNote)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.success))
            }
        }
        .padding(16)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
    }
}

// MARK: - 3. Typography Craft Panel (Fluid Clamp, Optical Tracking, Tabular Nums, Measure Ruler)

struct TypographyCraftPanel: View {
    let ds: DesignSystemModel
    let tokens: ResolvedDesignTokens
    let palette: ThemePalette

    @State private var viewportPx: Double = 1080
    @State private var fluidMinPx: Double = 22
    @State private var fluidMaxPx: Double = 40
    @State private var measureCh: Double = 68
    @State private var useTabularNums: Bool = true
    @State private var opticalTrackingEm: Double = -0.02

    private var interpolatedSizePx: Double {
        let clampedVw = min(1440.0, max(360.0, viewportPx))
        let ratio = (clampedVw - 360.0) / (1440.0 - 360.0)
        return fluidMinPx + (fluidMaxPx - fluidMinPx) * ratio
    }

    private var clampExpression: String {
        TypeScaleEntry.fluidClampExpression(minPx: fluidMinPx, maxPx: fluidMaxPx)
    }

    var body: some View {
        let p = palette
        let t = tokens
        let computedSize = CGFloat(interpolatedSizePx)
        let trackingPx = CGFloat(opticalTrackingEm * interpolatedSizePx)
        let measurePx = CGFloat(measureCh * 7.6)

        VStack(alignment: .leading, spacing: 16) {
            sectionCardHeader(
                title: "Fluid Scale & Optical Craft",
                subtitle: "Live CSS clamp() interpolation, optical tracking, tabular figures, and line-length measure ruler.",
                palette: p
            )

            // Fluid clamp controls + live preview
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Viewport width: \(Int(viewportPx))px")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        Slider(value: $viewportPx, in: 360...1440, step: 10)
                            .frame(width: 210)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Min size: \(Int(fluidMinPx))px")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        Slider(value: $fluidMinPx, in: 14...32, step: 1).frame(width: 110)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Max size: \(Int(fluidMaxPx))px")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        Slider(value: $fluidMaxPx, in: 28...64, step: 1).frame(width: 110)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(format: "Optical tracking: %+.3fem", opticalTrackingEm))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        Slider(value: $opticalTrackingEm, in: -0.05...0.08, step: 0.005)
                            .frame(width: 150)
                    }
                    Spacer()
                }

                HStack {
                    Text(clampExpression)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(t.accentText)
                        .textSelection(.enabled)
                    Spacer()
                    Text(String(format: "%.1fpx @ %dpx", interpolatedSizePx, Int(viewportPx)))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color(rgb: p.bgElevated))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))

                Text("Precision design systems scale cleanly")
                    .font(t.displayFont(size: computedSize, weight: .semibold))
                    .tracking(trackingPx)
                    .foregroundStyle(t.textPrimary)
                    .lineLimit(1)
                    .padding(.vertical, 4)
            }

            Divider().overlay(Color(rgb: p.borderSubtle))

            // Tabular nums specimen vs proportional
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Text("Numeric alignment")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Picker("Figures", selection: $useTabularNums) {
                            Text("Tabular").tag(true)
                            Text("Proportional").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 170)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(["1,111.00 ms", "8,888.88 ms", "4,209.15 ms"], id: \.self) { row in
                            HStack(spacing: 16) {
                                Text(useTabularNums ? "tabular-nums" : "proportional")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textMuted))
                                    .frame(width: 96, alignment: .leading)
                                if useTabularNums {
                                    Text(row)
                                        .font(t.bodyFont(size: 18, weight: .medium).monospacedDigit())
                                        .foregroundStyle(t.textPrimary)
                                } else {
                                    Text(row)
                                        .font(t.bodyFont(size: 18, weight: .medium))
                                        .foregroundStyle(t.textPrimary)
                                }
                            }
                        }
                    }
                    .padding(10)
                    .background(t.canvas)
                    .overlay(RoundedRectangle(cornerRadius: max(2, t.radiusControl)).stroke(t.borderSubtle, lineWidth: 1))
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Measure ruler (60-75ch)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Reading measure: \(Int(measureCh))ch")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Spacer()
                        Text((60...75).contains(Int(measureCh)) ? "Optimal 60–75ch" : "Outside ideal")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle((60...75).contains(Int(measureCh)) ? Color(rgb: p.success) : Color(rgb: p.warning))
                    }
                    Slider(value: $measureCh, in: 45...90, step: 1)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 0) {
                            Rectangle()
                                .fill(t.accent.opacity(0.7))
                                .frame(width: min(440, measurePx), height: 3)
                            Spacer(minLength: 0)
                        }
                        Text("Clear typographic rhythm keeps body copy effortless to scan across narrow rails, split inspectors, and wide editorial canvases without tiring the eye.")
                            .font(t.bodyFont(size: 13))
                            .lineSpacing(4)
                            .foregroundStyle(t.textSecondary)
                            .frame(maxWidth: min(440, measurePx), alignment: .leading)
                    }
                    .padding(10)
                    .background(t.canvas)
                    .overlay(RoundedRectangle(cornerRadius: max(2, t.radiusControl)).stroke(t.borderSubtle, lineWidth: 1))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
    }
}

// MARK: - 4. Surfaces & Z-Index Studio

struct SurfacesAndZIndexView: View {
    @Bindable var store: StudioStore
    let ds: DesignSystemModel
    let tokens: ResolvedDesignTokens
    let palette: ThemePalette
    let variant: ThemeVariant
    let shadowTokensContent: AnyView

    @State private var newLayerName: String = ""
    @State private var newLayerValue: String = "600"
    @State private var newLayerUsage: String = ""

    var body: some View {
        let p = palette
        let lightMode = variant == .light
        // The levels with the colours the stylesheets get. A level that follows a colour token shows that token's colour.
        let levels = ds.surfaceStepColors(variant: variant)
        let layers = ds.zIndexLayers.isEmpty ? ZIndexLayerToken.defaults : ds.zIndexLayers

        VStack(alignment: .leading, spacing: 20) {
            // OKLCH Surface-Tint Elevation Stack
            VStack(alignment: .leading, spacing: 12) {
                sectionCardHeader(
                    title: "Surface-Tint Elevation Stack",
                    subtitle: "Nested planes moving from canvas to overlay using subtle OKLCH lightness shifts and hairline borders.",
                    palette: p
                )

                if levels.isEmpty {
                    Text("This design system defines no surface levels.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }

                // Nested visual preview
                ZStack {
                    ForEach(Array(levels.enumerated()), id: \.element.id) { idx, level in
                        let step = level.step
                        // A colour the app cannot draw is shown as a neutral plane, never as another colour.
                        let fillHex = level.drawableHex ?? p.bgElevated.hexString
                        let inset = CGFloat(idx * 18)
                        RoundedRectangle(cornerRadius: max(2, tokens.radiusPanel))
                            .fill(Color(rgb: PaletteRGB(hex: fillHex)))
                            .overlay(
                                RoundedRectangle(cornerRadius: max(2, tokens.radiusPanel))
                                    .stroke(Color(rgb: PaletteRGB(hex: step.borderHex)).opacity(lightMode ? 0.45 : 0.75), lineWidth: 1)
                            )
                            .overlay(alignment: .topLeading) {
                                Text("L\(step.level) · \(step.name)")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(readableOnHex(fillHex))
                                    .padding(.horizontal, 8)
                                    .padding(.top, 5)
                            }
                            .padding(inset)
                    }
                }
                .frame(height: levels.isEmpty ? 0 : CGFloat(max(130, levels.count * 44)))

                // Individual surface & hairline ladder rows
                ForEach(levels) { level in
                    let step = level.step
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: max(2, p.radiusSm))
                            .fill(Color(rgb: level.drawableHex.map { PaletteRGB(hex: $0) } ?? p.bgElevated))
                            .overlay(
                                RoundedRectangle(cornerRadius: max(2, p.radiusSm))
                                    .stroke(Color(rgb: PaletteRGB(hex: step.borderHex)), lineWidth: 1)
                            )
                            .frame(width: 44, height: 30)

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(step.name)
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                if let token = level.token {
                                    Text(token)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(Color(rgb: p.textMuted))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .help("This level takes its colour from \(token).")
                                }
                            }
                            Text(step.usage)
                                .font(.system(size: 11))
                                .foregroundStyle(Color(rgb: p.textMuted))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Text(level.value)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(width: 68, alignment: .trailing)
                            .help(level.value)
                        Text(level.drawableHex.map { String(format: "L %.2f", OklchColor(hex: $0).l) } ?? "L –")
                            .font(.system(size: 11, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .frame(width: 48, alignment: .trailing)
                        Text("blur \(step.blurPx)px")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .frame(width: 68, alignment: .trailing)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(rgb: p.bgCanvas))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                }
            }
            .padding(16)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))

            // Blur & Vibrancy preview
            HStack(spacing: 12) {
                ZStack {
                    HStack(spacing: 10) {
                        Circle().fill(tokens.accent).frame(width: 42, height: 42)
                        Circle().fill(tokens.signalNode).frame(width: 34, height: 34)
                        RoundedRectangle(cornerRadius: 6).fill(tokens.success).frame(width: 48, height: 30)
                    }
                    .blur(radius: 1)

                    RoundedRectangle(cornerRadius: max(2, tokens.radiusPanel))
                        .fill(tokens.overlay.opacity(lightMode ? 0.68 : 0.62))
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: max(2, tokens.radiusPanel)))
                        .overlay(
                            RoundedRectangle(cornerRadius: max(2, tokens.radiusPanel))
                                .stroke(tokens.borderStrong.opacity(0.6), lineWidth: 1)
                        )
                        .overlay {
                            VStack(spacing: 2) {
                                Text("Vibrancy & Blur Material")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(tokens.textPrimary)
                                Text("Translucent chrome for command bars & floating sheets")
                                    .font(.system(size: 11))
                                    .foregroundStyle(tokens.textSecondary)
                            }
                            .padding(.horizontal, 12)
                        }
                        .padding(14)
                }
                .frame(height: 100)
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            }

            // Hairline border ladder
            VStack(alignment: .leading, spacing: 10) {
                sectionCardHeader(
                    title: "Hairline Border Ladder",
                    subtitle: "Consistent 1px structural rules separating panes without heavy shadows.",
                    palette: p
                )
                HStack(spacing: 12) {
                    hairlineSwatch(label: "Subtle", color: tokens.borderSubtle, spec: "1px", palette: p)
                    hairlineSwatch(label: "Default", color: tokens.border, spec: "1px", palette: p)
                    hairlineSwatch(label: "Strong", color: tokens.borderStrong, spec: "1px", palette: p)
                    hairlineSwatch(label: "Accent Rail", color: tokens.accent, spec: "\(Int(tokens.railWidth))px", palette: p)
                }
            }
            .padding(16)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))

            // Editable global Z-Index Layer Contract
            VStack(alignment: .leading, spacing: 12) {
                sectionCardHeader(
                    title: "Z-Index Layer Contract",
                    subtitle: "Global stacking order preventing overlays, popovers, and toasts from colliding.",
                    palette: p
                )

                VStack(spacing: 0) {
                    HStack {
                        Text("LAYER").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted)).frame(width: 120, alignment: .leading)
                        Text("Z-INDEX").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted)).frame(width: 120, alignment: .leading)
                        Text("USAGE").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(rgb: p.bgElevated))

                    ForEach(Array(layers.enumerated()), id: \.element.id) { idx, layer in
                        HStack(spacing: 12) {
                            Text(layer.name)
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                                .frame(width: 120, alignment: .leading)

                            HStack(spacing: 6) {
                                Button {
                                    updateZIndex(layers: layers, at: idx, delta: -50)
                                } label: {
                                    Image(systemName: "minus").font(.system(size: 9.5))
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                        .frame(width: 22, height: 22)
                                        .background(Color(rgb: p.bgElevated))
                                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                Text("\(layer.value)")
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                    .frame(width: 44, alignment: .center)
                                Button {
                                    updateZIndex(layers: layers, at: idx, delta: 50)
                                } label: {
                                    Image(systemName: "plus").font(.system(size: 9.5))
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                        .frame(width: 22, height: 22)
                                        .background(Color(rgb: p.bgElevated))
                                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                            .frame(width: 120, alignment: .leading)

                            Text(layer.usage)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .frame(maxWidth: .infinity, alignment: .leading)

                            if layers.count > 1 {
                                Button {
                                    var updated = layers
                                    updated.remove(at: idx)
                                    store.updateZIndexLayers(updated)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Color(rgb: p.textMuted))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .overlay(alignment: .top) { Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1) }
                    }
                }
                .background(Color(rgb: p.bgCanvas))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))

                // Add custom z-index layer
                HStack(alignment: .bottom, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Layer name").font(.system(size: 10.5)).foregroundStyle(Color(rgb: p.textMuted))
                        TextField("tooltip", text: $newLayerName).textFieldStyle(.roundedBorder).frame(width: 130)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Z-index").font(.system(size: 10.5)).foregroundStyle(Color(rgb: p.textMuted))
                        TextField("600", text: $newLayerValue).textFieldStyle(.roundedBorder).frame(width: 80)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Usage").font(.system(size: 10.5)).foregroundStyle(Color(rgb: p.textMuted))
                        TextField("Floating hints above toasts", text: $newLayerUsage).textFieldStyle(.roundedBorder)
                    }
                    FerroSecondaryButton(
                        title: "Add Layer",
                        palette: p,
                        isDisabled: newLayerName.trimmingCharacters(in: .whitespaces).isEmpty
                    ) {
                        let name = newLayerName.trimmingCharacters(in: .whitespacesAndNewlines)
                        let val = Int(newLayerValue.trimmingCharacters(in: .whitespaces)) ?? 600
                        var updated = layers
                        updated.removeAll { $0.name.lowercased() == name.lowercased() }
                        updated.append(ZIndexLayerToken(id: name.lowercased(), name: name, value: val, usage: newLayerUsage.trimmingCharacters(in: .whitespacesAndNewlines)))
                        updated.sort { $0.value < $1.value }
                        store.updateZIndexLayers(updated)
                        newLayerName = ""
                        newLayerUsage = ""
                    }
                }
            }
            .padding(16)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))

            // Shadow tokens section (reused existing cards + add bar)
            VStack(alignment: .leading, spacing: 10) {
                sectionCardHeader(
                    title: "Shadow Tokens",
                    subtitle: "Ambient and overlay shadow recipes with automatic light-mode override support.",
                    palette: p
                )
                shadowTokensContent
            }
        }
    }

    private func hairlineSwatch(label: String, color: Color, spec: String, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Rectangle()
                .fill(color)
                .frame(height: spec == "2px" ? 2 : 1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            HStack {
                Text(label).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color(rgb: p.textPrimary))
                Spacer()
                Text(spec).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(rgb: p.bgCanvas))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
    }

    private func updateZIndex(layers: [ZIndexLayerToken], at index: Int, delta: Int) {
        guard layers.indices.contains(index) else { return }
        var updated = layers
        updated[index].value = max(0, updated[index].value + delta)
        updated.sort { $0.value < $1.value }
        store.updateZIndexLayers(updated)
    }
}

// MARK: - 5. Layout & Density Studio

struct LayoutAndDensityView: View {
    @Bindable var store: StudioStore
    let ds: DesignSystemModel
    let tokens: ResolvedDesignTokens
    let palette: ThemePalette

    @State private var show8pxGrid: Bool = false

    var body: some View {
        let p = palette
        let grid = ds.layoutGrid
        let stepPx = show8pxGrid ? 8 : max(4, grid.baseUnitPx)

        VStack(alignment: .leading, spacing: 20) {
            // Live Density Profile Selector
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    sectionCardHeader(
                        title: "Density Profile",
                        subtitle: "Applies live across both Design System Studio and App Designer.",
                        palette: p
                    )
                    Spacer()
                    Picker("Density Profile", selection: Binding(
                        get: { ds.densityProfile },
                        set: { store.setDensityProfile($0) }
                    )) {
                        ForEach(DensityProfile.allCases) { profile in
                            Text(profile.label).tag(profile)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 260)
                }

                // Live density metrics row
                HStack(spacing: 12) {
                    densityMetricCard(label: "Spacing scale", value: String(format: "%.2g×", ds.densityProfile.spacingMultiplier), palette: p)
                    densityMetricCard(label: "Row height", value: "\(ds.densityProfile.rowHeightPx)px", palette: p)
                    densityMetricCard(label: "Control Y-pad", value: "\(ds.densityProfile.controlPaddingY)px", palette: p)
                }

                // Live list row specimen reflecting density
                VStack(spacing: 0) {
                    ForEach(["Design tokens synced", "Contrast audit passed", "Breakpoints verified"], id: \.self) { row in
                        HStack {
                            Text(row)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(tokens.textPrimary)
                            Spacer()
                            Text("\(ds.densityProfile.rowHeightPx)px")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(tokens.textMuted)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: CGFloat(ds.densityProfile.rowHeightPx))
                        .overlay(alignment: .top) {
                            Rectangle().fill(tokens.borderSubtle).frame(height: 1)
                        }
                    }
                }
                .background(tokens.canvas)
                .overlay(RoundedRectangle(cornerRadius: max(2, tokens.radiusControl)).stroke(tokens.border, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: max(2, tokens.radiusControl)))
            }
            .padding(16)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))

            // 4px / 8px Spatial Grid & Fluid Gutters Preview
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    sectionCardHeader(
                        title: "Spatial Grid & Fluid Gutters",
                        subtitle: "\(grid.columns)-column grid with \(grid.gutterPx)px gutter inside \(grid.maxWidthPx)px max container.",
                        palette: p
                    )
                    Spacer()
                    Picker("Grid Base", selection: $show8pxGrid) {
                        Text("4px grid").tag(false)
                        Text("8px grid").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 150)
                }

                ZStack {
                    // Background spatial baseline grid
                    Canvas { ctx, size in
                        let step = CGFloat(stepPx * 2)
                        let line = Color(rgb: p.borderSubtle).opacity(0.6)
                        var x: CGFloat = 0
                        while x <= size.width {
                            var path = Path()
                            path.move(to: CGPoint(x: x, y: 0))
                            path.addLine(to: CGPoint(x: x, y: size.height))
                            ctx.stroke(path, with: .color(line), lineWidth: 0.5)
                            x += step
                        }
                        var y: CGFloat = 0
                        while y <= size.height {
                            var path = Path()
                            path.move(to: CGPoint(x: 0, y: y))
                            path.addLine(to: CGPoint(x: size.width, y: y))
                            ctx.stroke(path, with: .color(line), lineWidth: 0.5)
                            y += step
                        }
                    }

                    // 12-column fluid gutters overlay
                    HStack(spacing: CGFloat(max(4, min(24, grid.gutterPx / 2)))) {
                        ForEach(0..<max(1, min(12, grid.columns)), id: \.self) { col in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(tokens.accent.opacity(p.isDark ? 0.16 : 0.12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 2)
                                        .stroke(tokens.accent.opacity(0.35), lineWidth: 1)
                                )
                                .overlay {
                                    Text("\(col + 1)")
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                        .foregroundStyle(tokens.accentText)
                                }
                        }
                    }
                    .padding(14)
                }
                .frame(height: 112)
                .background(tokens.canvas)
                .overlay(RoundedRectangle(cornerRadius: max(2, p.radiusSm + 2)).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: max(2, p.radiusSm + 2)))

                // Numeric grid knobs
                HStack(spacing: 16) {
                    StudioNumericFieldRow(
                        label: "Base unit",
                        detail: "Atomic step",
                        value: Binding(
                            get: { grid.baseUnitPx },
                            set: { var g = grid; g.baseUnitPx = $0; store.updateLayoutGrid(g) }
                        ),
                        range: 2...8,
                        unit: "px",
                        palette: p
                    )
                    StudioNumericFieldRow(
                        label: "Gutter",
                        detail: "Column gap",
                        value: Binding(
                            get: { grid.gutterPx },
                            set: { var g = grid; g.gutterPx = $0; store.updateLayoutGrid(g) }
                        ),
                        range: 8...32,
                        unit: "px",
                        palette: p
                    )
                }
            }
            .padding(16)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))

            // Editable Breakpoints Table
            VStack(alignment: .leading, spacing: 12) {
                sectionCardHeader(
                    title: "Responsive Breakpoints",
                    subtitle: "Editable viewport thresholds for column collapse and fluid gutters.",
                    palette: p
                )

                VStack(spacing: 0) {
                    HStack {
                        Text("NAME").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted)).frame(width: 90, alignment: .leading)
                        Text("MIN WIDTH").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted)).frame(width: 120, alignment: .leading)
                        Text("COLUMNS").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted)).frame(width: 100, alignment: .leading)
                        Text("GUTTER").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color(rgb: p.textMuted)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(rgb: p.bgElevated))

                    ForEach(Array(grid.breakpoints.enumerated()), id: \.element.id) { idx, bp in
                        HStack(spacing: 8) {
                            Text(bp.name)
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                                .frame(width: 90, alignment: .leading)

                            Text("\(bp.minWidthPx)px")
                                .font(.system(size: 12, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .frame(width: 120, alignment: .leading)

                            HStack(spacing: 4) {
                                Button {
                                    var g = grid
                                    g.breakpoints[idx].columns = max(1, g.breakpoints[idx].columns - 1)
                                    store.updateLayoutGrid(g)
                                } label: {
                                    Image(systemName: "minus").font(.system(size: 9))
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                        .frame(width: 20, height: 20)
                                        .background(Color(rgb: p.bgElevated))
                                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                }.buttonStyle(.plain)
                                Text("\(bp.columns)")
                                    .font(.system(size: 12, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                    .frame(width: 26, alignment: .center)
                                Button {
                                    var g = grid
                                    g.breakpoints[idx].columns = min(16, g.breakpoints[idx].columns + 1)
                                    store.updateLayoutGrid(g)
                                } label: {
                                    Image(systemName: "plus").font(.system(size: 9))
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                        .frame(width: 20, height: 20)
                                        .background(Color(rgb: p.bgElevated))
                                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                }.buttonStyle(.plain)
                            }
                            .frame(width: 100, alignment: .leading)

                            HStack(spacing: 4) {
                                Button {
                                    var g = grid
                                    g.breakpoints[idx].gutterPx = max(4, g.breakpoints[idx].gutterPx - 4)
                                    store.updateLayoutGrid(g)
                                } label: {
                                    Image(systemName: "minus").font(.system(size: 9))
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                        .frame(width: 20, height: 20)
                                        .background(Color(rgb: p.bgElevated))
                                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                }.buttonStyle(.plain)
                                Text("\(bp.gutterPx)px")
                                    .font(.system(size: 12, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                    .frame(width: 40, alignment: .center)
                                Button {
                                    var g = grid
                                    g.breakpoints[idx].gutterPx = min(48, g.breakpoints[idx].gutterPx + 4)
                                    store.updateLayoutGrid(g)
                                } label: {
                                    Image(systemName: "plus").font(.system(size: 9))
                                        .foregroundStyle(Color(rgb: p.textPrimary))
                                        .frame(width: 20, height: 20)
                                        .background(Color(rgb: p.bgElevated))
                                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                }.buttonStyle(.plain)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .overlay(alignment: .top) { Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1) }
                    }
                }
                .background(Color(rgb: p.bgCanvas))
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            }
            .padding(16)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
        }
    }

    private func densityMetricCard(label: String, value: String, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(Color(rgb: p.textMuted))
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Color(rgb: p.textPrimary))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(rgb: p.bgCanvas))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
    }
}

// MARK: - 6. Interaction States & Focus Studio

struct InteractionStatesView: View {
    @Bindable var store: StudioStore
    let ds: DesignSystemModel
    let tokens: ResolvedDesignTokens
    let palette: ThemePalette

    @State private var ringColorDraft: String = ""

    var body: some View {
        let p = palette
        let spec = ds.interactionStates

        VStack(alignment: .leading, spacing: 20) {
            // Focus ring & interactive state values editor
            VStack(alignment: .leading, spacing: 14) {
                sectionCardHeader(
                    title: "Focus Ring & Interaction Values",
                    subtitle: "Configure keyboard focus visibility, press feedback, disabled attenuation, and skeleton shimmer cadence.",
                    palette: p
                )

                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Focus ring color")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color(rgb: PaletteRGB(hex: normalizedHex(spec.focusRingColor, fallback: tokens.accentRGB.hexString))))
                                    .frame(width: 24, height: 24)
                                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(rgb: p.borderStrong), lineWidth: 1))
                                TextField("#347cff", text: $ringColorDraft)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12, design: .monospaced))
                                    .frame(width: 116)
                                FerroSecondaryButton(title: "Apply", palette: p) {
                                    var updated = spec
                                    updated.focusRingColor = normalizedHex(ringColorDraft, fallback: spec.focusRingColor)
                                    store.updateInteractionStates(updated)
                                    ringColorDraft = updated.focusRingColor
                                }
                            }
                        }

                        sliderRow(
                            label: "Focus ring width",
                            valueText: String(format: "%.1fpx", spec.focusRingWidthPx),
                            value: Binding(
                                get: { spec.focusRingWidthPx },
                                set: { var u = spec; u.focusRingWidthPx = $0; store.updateInteractionStates(u) }
                            ),
                            range: 1...4,
                            step: 0.5,
                            palette: p
                        )

                        sliderRow(
                            label: "Focus ring offset",
                            valueText: String(format: "%.1fpx", spec.focusRingOffsetPx),
                            value: Binding(
                                get: { spec.focusRingOffsetPx },
                                set: { var u = spec; u.focusRingOffsetPx = $0; store.updateInteractionStates(u) }
                            ),
                            range: 0...6,
                            step: 0.5,
                            palette: p
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 10) {
                        sliderRow(
                            label: "Hover opacity",
                            valueText: String(format: "%.2f", spec.hoverOpacity),
                            value: Binding(
                                get: { spec.hoverOpacity },
                                set: { var u = spec; u.hoverOpacity = $0; store.updateInteractionStates(u) }
                            ),
                            range: 0.70...1.0,
                            step: 0.02,
                            palette: p
                        )

                        sliderRow(
                            label: "Active press scale",
                            valueText: String(format: "%.2f", spec.activeScale),
                            value: Binding(
                                get: { spec.activeScale },
                                set: { var u = spec; u.activeScale = $0; store.updateInteractionStates(u) }
                            ),
                            range: 0.92...1.0,
                            step: 0.01,
                            palette: p
                        )

                        sliderRow(
                            label: "Disabled opacity",
                            valueText: String(format: "%.2f", spec.disabledOpacity),
                            value: Binding(
                                get: { spec.disabledOpacity },
                                set: { var u = spec; u.disabledOpacity = $0; store.updateInteractionStates(u) }
                            ),
                            range: 0.30...0.75,
                            step: 0.05,
                            palette: p
                        )

                        StudioNumericFieldRow(
                            label: "Skeleton shimmer",
                            detail: "Cycle duration",
                            value: Binding(
                                get: { spec.skeletonShimmerMs },
                                set: { var u = spec; u.skeletonShimmerMs = $0; store.updateInteractionStates(u) }
                            ),
                            range: 600...2400,
                            unit: "ms",
                            palette: p
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(16)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))

            // Side-by-side live State Matrix
            ComponentStateMatrixView(tokens: tokens, palette: p, spec: spec)
        }
        .onAppear {
            ringColorDraft = spec.focusRingColor
        }
        .onChange(of: ds.id) { _, _ in
            ringColorDraft = ds.interactionStates.focusRingColor
        }
    }

    private func sliderRow(
        label: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        palette p: ThemePalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                Spacer()
                Text(valueText)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(Color(rgb: p.textSecondary))
            }
            Slider(value: value, in: range, step: step)
        }
    }
}

// MARK: - Reusable Live Component State Matrix

struct ComponentStateMatrixView: View {
    let tokens: ResolvedDesignTokens
    let palette: ThemePalette
    let spec: InteractionStateSpec

    private let columns = ["Default", "Hover", "Active", "Focus", "Disabled", "Loading"]

    var body: some View {
        let p = palette
        let ringColor = Color(rgb: PaletteRGB(hex: normalizedHex(spec.focusRingColor, fallback: tokens.accentRGB.hexString)))

        VStack(alignment: .leading, spacing: 12) {
            sectionCardHeader(
                title: "Live State Matrix",
                subtitle: "Side-by-side visual verification across all six interactive control states.",
                palette: p
            )

            ScrollView(.horizontal, showsIndicators: false) {
                VStack(spacing: 0) {
                    // Header row
                    HStack(spacing: 0) {
                        Text("CONTROL")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .frame(width: 112, alignment: .leading)
                            .padding(.horizontal, 12)
                        ForEach(columns, id: \.self) { col in
                            Text(col.uppercased())
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                                .frame(width: 124, alignment: .center)
                        }
                    }
                    .padding(.vertical, 9)
                    .background(Color(rgb: p.bgElevated))

                    matrixRow(label: "Primary button", palette: p) { state in
                        let isDisabled = state == "Disabled"
                        let isLoading = state == "Loading"
                        let isFocus = state == "Focus"
                        let isActive = state == "Active"
                        let isHover = state == "Hover"
                        HStack(spacing: 5) {
                            if isLoading {
                                ProgressView().controlSize(.mini)
                            }
                            Text(isLoading ? "Saving" : "Save")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(isDisabled ? tokens.textSecondary : tokens.onAccent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, CGFloat(max(4, tokens.density.controlPaddingY - 1)))
                        .background(isDisabled ? tokens.elevated : tokens.accent.opacity(isHover ? spec.hoverOpacity : 1.0))
                        .overlay(
                            RoundedRectangle(cornerRadius: max(2, tokens.radiusControl))
                                .stroke(isDisabled ? tokens.borderSubtle : Color.clear, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: max(2, tokens.radiusControl)))
                        .scaleEffect(isActive ? spec.activeScale : 1.0)
                        .opacity(isDisabled ? max(0.55, spec.disabledOpacity) : 1.0)
                        .overlay {
                            if isFocus {
                                RoundedRectangle(cornerRadius: max(2, tokens.radiusControl) + CGFloat(spec.focusRingOffsetPx))
                                    .stroke(ringColor, lineWidth: CGFloat(spec.focusRingWidthPx))
                                    .padding(-CGFloat(spec.focusRingOffsetPx))
                            }
                        }
                    }

                    matrixRow(label: "Secondary button", palette: p) { state in
                        let isDisabled = state == "Disabled"
                        let isLoading = state == "Loading"
                        let isFocus = state == "Focus"
                        let isActive = state == "Active"
                        let isHover = state == "Hover"
                        HStack(spacing: 5) {
                            if isLoading {
                                ProgressView().controlSize(.mini)
                            }
                            Text(isLoading ? "Syncing" : "Export")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(isDisabled ? tokens.textMuted : tokens.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, CGFloat(max(4, tokens.density.controlPaddingY - 1)))
                        .background(isHover || isActive ? tokens.elevated : tokens.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: max(2, tokens.radiusControl))
                                .stroke(isHover || isActive ? tokens.borderStrong : tokens.borderSubtle, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: max(2, tokens.radiusControl)))
                        .scaleEffect(isActive ? spec.activeScale : 1.0)
                        .overlay {
                            if isFocus {
                                RoundedRectangle(cornerRadius: max(2, tokens.radiusControl) + CGFloat(spec.focusRingOffsetPx))
                                    .stroke(ringColor, lineWidth: CGFloat(spec.focusRingWidthPx))
                                    .padding(-CGFloat(spec.focusRingOffsetPx))
                            }
                        }
                    }

                    matrixRow(label: "Text input", palette: p) { state in
                        let isDisabled = state == "Disabled"
                        let isLoading = state == "Loading"
                        let isFocus = state == "Focus"
                        let isHover = state == "Hover"
                        Group {
                            if isLoading {
                                RoundedRectangle(cornerRadius: max(2, tokens.radiusControl))
                                    .fill(tokens.elevated)
                                    .frame(width: 96, height: 26)
                            } else {
                                Text(isDisabled ? "Locked" : "Token")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(isDisabled ? tokens.textMuted : tokens.textPrimary)
                                    .padding(.horizontal, 9)
                                    .frame(width: 96, height: 26, alignment: .leading)
                                    .background(isDisabled ? tokens.elevated.opacity(0.6) : tokens.canvas)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: max(2, tokens.radiusControl))
                                            .stroke(isHover ? tokens.borderStrong : tokens.borderSubtle, lineWidth: 1)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: max(2, tokens.radiusControl)))
                            }
                        }
                        .overlay {
                            if isFocus {
                                RoundedRectangle(cornerRadius: max(2, tokens.radiusControl) + CGFloat(spec.focusRingOffsetPx))
                                    .stroke(ringColor, lineWidth: CGFloat(spec.focusRingWidthPx))
                                    .padding(-CGFloat(spec.focusRingOffsetPx))
                            }
                        }
                    }

                    matrixRow(label: "Checkbox", palette: p) { state in
                        let isDisabled = state == "Disabled"
                        let isLoading = state == "Loading"
                        let isFocus = state == "Focus"
                        let isChecked = state == "Active" || state == "Focus" || state == "Hover"
                        HStack(spacing: 6) {
                            if isLoading {
                                ProgressView()
                                    .controlSize(.mini)
                                    .frame(width: 16, height: 16)
                            } else {
                                StudioSquareCheckbox(
                                    isChecked: isChecked,
                                    isDisabled: isDisabled,
                                    accent: tokens.accent,
                                    onAccent: tokens.onAccent,
                                    border: tokens.borderStrong,
                                    surface: tokens.surface,
                                    radius: tokens.radiusControl
                                )
                                .overlay {
                                    if isFocus {
                                        RoundedRectangle(cornerRadius: 4 + CGFloat(spec.focusRingOffsetPx))
                                            .stroke(ringColor, lineWidth: CGFloat(spec.focusRingWidthPx))
                                            .padding(-CGFloat(spec.focusRingOffsetPx))
                                    }
                                }
                            }
                            Text(isLoading ? "Loading" : (isChecked ? "On" : "Off"))
                                .font(.system(size: 11))
                                .foregroundStyle(isDisabled ? tokens.textMuted : tokens.textSecondary)
                        }
                    }
                }
                .background(tokens.canvas)
                .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            }
        }
        .padding(16)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
    }

    private func matrixRow<Content: View>(
        label: String,
        palette p: ThemePalette,
        @ViewBuilder cell: @escaping (String) -> Content
    ) -> some View {
        HStack(spacing: 0) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(rgb: p.textPrimary))
                .frame(width: 112, alignment: .leading)
                .padding(.horizontal, 12)
            ForEach(columns, id: \.self) { state in
                cell(state)
                    .frame(width: 124, height: 52, alignment: .center)
            }
        }
        .overlay(alignment: .top) {
            Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
        }
    }
}

// MARK: - 7. Guardrails & A11y Policy Studio

struct GuardrailsPolicyView: View {
    @Bindable var store: StudioStore
    let ds: DesignSystemModel
    let palette: ThemePalette

    var body: some View {
        let p = palette
        let policy = ds.guardrails

        VStack(alignment: .leading, spacing: 20) {
            // Policy form
            VStack(alignment: .leading, spacing: 14) {
                sectionCardHeader(
                    title: "Design Guardrails Policy",
                    subtitle: "Editable thresholds persisted in your bundle and evaluated by adherence scans.",
                    palette: p
                )

                HStack(alignment: .top, spacing: 24) {
                    // Boolean rules (switches)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("ENFORCED BEHAVIORS")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .padding(.bottom, 4)

                        StudioSwitchRow(
                            label: "Single primary CTA per surface",
                            detail: "Flags multiple solid-accent primary buttons in one view.",
                            isOn: binding(\.singlePrimaryCtaPerSurface, policy),
                            palette: p
                        )
                        Divider().overlay(Color(rgb: p.borderSubtle))
                        StudioSwitchRow(
                            label: "Forbid double-arrow pickers",
                            detail: "Flags unstyled Picker( controls that render macOS ⇅ arrows.",
                            isOn: binding(\.forbidDoubleArrowPickers, policy),
                            palette: p
                        )
                        Divider().overlay(Color(rgb: p.borderSubtle))
                        StudioSwitchRow(
                            label: "Preserve technical casing",
                            detail: "Flags .uppercased() / .toUpperCase() on code identifiers.",
                            isOn: binding(\.preserveTechnicalCasing, policy),
                            palette: p
                        )
                        Divider().overlay(Color(rgb: p.borderSubtle))
                        StudioSwitchRow(
                            label: "Require reduced-motion fallback",
                            detail: "Contract flag included in exported rules and specs.",
                            isOn: binding(\.requireReducedMotionFallback, policy),
                            palette: p
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // Numeric thresholds (steppers)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("NUMERIC THRESHOLDS")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(Color(rgb: p.textMuted))
                            .padding(.bottom, 4)

                        StudioNumericFieldRow(
                            label: "Max badges per row",
                            detail: "Status + category ceiling for list/card rows.",
                            value: binding(\.maxBadgesPerRow, policy),
                            range: 1...4,
                            unit: "",
                            palette: p
                        )
                        Divider().overlay(Color(rgb: p.borderSubtle))
                        StudioNumericFieldRow(
                            label: "Min desktop hit target",
                            detail: "Flags interactive frames below this height.",
                            value: binding(\.minDesktopHitTargetPx, policy),
                            range: 20...44,
                            unit: "px",
                            palette: p
                        )
                        Divider().overlay(Color(rgb: p.borderSubtle))
                        StudioNumericFieldRow(
                            label: "Min touch hit target",
                            detail: "Mobile/tablet export contract target.",
                            value: binding(\.minTouchHitTargetPx, policy),
                            range: 36...56,
                            unit: "px",
                            palette: p
                        )
                        Divider().overlay(Color(rgb: p.borderSubtle))

                        HStack(alignment: .center, spacing: 12) {
                            StudioFormFieldLabel(
                                text: "Min WCAG contrast",
                                detail: "Body copy threshold for matrix audit.",
                                palette: p
                            )
                            Spacer()
                            Slider(value: binding(\.minWcagContrast, policy), in: 3.0...7.0, step: 0.5)
                                .frame(width: 90)
                            Text(ContrastLevel.ratioText(policy.minWcagContrast))
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(Color(rgb: p.textPrimary))
                                .frame(width: 46, alignment: .trailing)
                        }
                        .padding(.vertical, 6)

                        Divider().overlay(Color(rgb: p.borderSubtle))

                        HStack(alignment: .center, spacing: 12) {
                            StudioFormFieldLabel(
                                text: "Min APCA body Lc",
                                detail: "SAPC-APCA target for body text pairs.",
                                palette: p
                            )
                            Spacer()
                            Slider(value: binding(\.minApcaBodyLc, policy), in: 45...90, step: 5)
                                .frame(width: 90)
                            Text(ContrastLevel.lcText(policy.minApcaBodyLc))
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(Color(rgb: p.textPrimary))
                                .frame(width: 46, alignment: .trailing)
                        }
                        .padding(.vertical, 6)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(16)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))

            // Truthful Enforcement Summary
            VStack(alignment: .leading, spacing: 10) {
                sectionCardHeader(
                    title: "Scanner Enforcement Coverage",
                    subtitle: "Active checks executed by DesignAdherenceScanner and ferro-designer audit --json.",
                    palette: p
                )

                enforcementRow(
                    rule: "Double-arrow unstyled Picker(",
                    status: policy.forbidDoubleArrowPickers ? "Enforced" : "Disabled",
                    detail: "Emits guardrail_violation on SwiftUI Picker( without segmented/menu styling.",
                    active: policy.forbidDoubleArrowPickers,
                    palette: p
                )
                enforcementRow(
                    rule: "Multiple primary CTAs",
                    status: policy.singlePrimaryCtaPerSurface ? "Enforced" : "Disabled",
                    detail: "Flags files containing more than one solid-accent primary button.",
                    active: policy.singlePrimaryCtaPerSurface,
                    palette: p
                )
                enforcementRow(
                    rule: "Desktop hit target < \(policy.minDesktopHitTargetPx)px",
                    status: "Enforced",
                    detail: "Flags interactive frames smaller than the configured pixel threshold.",
                    active: true,
                    palette: p
                )
                enforcementRow(
                    rule: "Technical identifier uppercasing",
                    status: policy.preserveTechnicalCasing ? "Enforced" : "Disabled",
                    detail: "Flags .uppercased() / .toUpperCase() applied to code or path identifiers.",
                    active: policy.preserveTechnicalCasing,
                    palette: p
                )
                enforcementRow(
                    rule: "Badge ceiling / touch target / reduced motion",
                    status: "Policy contract",
                    detail: "Persisted in bundle & exported specs; static AST check not yet run by scanner.",
                    active: false,
                    palette: p
                )
            }
            .padding(16)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
        }
    }

    private func binding<V>(_ keyPath: WritableKeyPath<DesignGuardrailsPolicy, V>, _ policy: DesignGuardrailsPolicy) -> Binding<V> {
        Binding(
            get: { policy[keyPath: keyPath] },
            set: { newValue in
                var updated = policy
                updated[keyPath: keyPath] = newValue
                store.updateGuardrails(updated)
            }
        )
    }

    private func enforcementRow(rule: String, status: String, detail: String, active: Bool, palette p: ThemePalette) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(rule)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: p.textSecondary))
            }
            Spacer(minLength: 10)
            StatusTag(
                status,
                tone: active ? Color(rgb: p.success) : Color(rgb: p.textMuted),
                isStatus: active,
                cornerRadius: p.radiusSm
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(rgb: p.bgCanvas))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
    }
}
