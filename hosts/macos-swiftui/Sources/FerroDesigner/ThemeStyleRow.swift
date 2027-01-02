import AppKit
import SwiftUI
import FerroDesignerKit

/// One style token: its name, where its value comes from, and a control that fits its kind.
struct ThemeStyleRow: View {
    let field: ThemeStyleField
    let value: ThemeStyleValue
    let palette: ThemePalette
    /// Nil clears the value.
    let change: (String?) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(field.label).font(.callout.weight(.medium))
                Text(verbatim: details).font(.caption).foregroundStyle(Color(rgb: palette.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control.frame(width: 216, alignment: .leading)
            // The space stays, so a control does not move while a person types.
            ZStack {
                if value.source == .draft {
                    FerroSecondaryButton(title: "Clear", palette: palette) { change(nil) }
                        .accessibilityLabel("Clear \(field.label)")
                }
            }.frame(width: 58, alignment: .trailing)
        }
    }

    private var details: String {
        let origin = switch value.source {
        case .draft: "Set in this draft"
        case .system(let name): "From \(name)"
        case .theme: "Theme’s own look"
        }
        guard case let .number(range, _) = field.control else { return "\(field.key) · \(origin)" }
        let unit = field.unit == "px" ? " px" : field.unit
        return "\(field.key) · \(range.lowerBound) to \(range.upperBound)\(unit) · \(origin)"
    }

    /// What applies while this draft sets nothing.
    private var inherited: String { value.source == .draft ? "Inherit" : value.shown ?? (value.text.isEmpty ? "Inherit" : value.text) }

    private var text: Binding<String> {
        Binding(get: { value.source == .draft ? value.text : "" }, set: { typed in
            let next = typed.trimmingCharacters(in: .whitespacesAndNewlines)
            change(next.isEmpty ? nil : next)
        })
    }

    private var entry: some View {
        TextField(field.label, text: text, prompt: Text(verbatim: inherited))
            .textFieldStyle(.roundedBorder).labelsHidden().accessibilityLabel(field.label).help(field.hint)
    }

    @ViewBuilder private var control: some View {
        switch field.control {
        case .color:
            HStack(spacing: 8) {
                ColorPicker(field.label, selection: color, supportsOpacity: false).labelsHidden()
                    .accessibilityLabel("\(field.label) color")
                entry
            }
        case let .number(range, step):
            HStack(spacing: 8) {
                entry
                if !field.unit.isEmpty { Text(field.unit).font(.callout) }
                Stepper(field.label, value: number(in: range), in: range, step: step).labelsHidden()
            }
        case .choice(let choices):
            Picker(field.label, selection: text) {
                Text(verbatim: value.source == .draft ? "Inherit" : "Inherit (\(inherited))").tag("")
                ForEach(choices, id: \.self) { choice in Text(choice.capitalized).tag(choice) }
                // An imported style can hold a reference.
                if !text.wrappedValue.isEmpty, !choices.contains(text.wrappedValue) {
                    Text(verbatim: text.wrappedValue).tag(text.wrappedValue)
                }
            }.labelsHidden()
        case .curve: entry
        }
    }

    private var color: Binding<Color> {
        Binding(get: {
            let hex = value.shown ?? value.text
            return hex.hasPrefix("#") ? Color(rgb: PaletteRGB(hex: hex)) : Color(rgb: palette.bgSurface)
        }, set: { picked in
            guard let rgb = NSColor(picked).usingColorSpace(.sRGB) else { return }
            func byte(_ part: CGFloat) -> UInt8 { UInt8(clamping: Int((part * 255).rounded())) }
            let hex = PaletteRGB(r: byte(rgb.redComponent), g: byte(rgb.greenComponent), b: byte(rgb.blueComponent)).hexString
            // The color panel reports the color it was given when it opens. That is not a change.
            if hex != value.shown { change(hex) }
        })
    }

    private func number(in range: ClosedRange<Int>) -> Binding<Int> {
        Binding(get: {
            let current = Int(value.text) ?? value.shown.flatMap(Int.init) ?? range.lowerBound
            return min(max(current, range.lowerBound), range.upperBound)
        }, set: { change(String($0)) })
    }
}
