import SwiftUI
import FerroDesignerKit

/// The tokens of the optional style file for one variant, one group at a time.
struct ThemeStyleEditor: View {
    let review: ThemeStyleReview
    /// The engine's reason for the whole file, which another variant can cause.
    let otherRefusal: String?
    let mode: ThemeVariant
    let palette: ThemePalette
    @Binding var group: ThemeStyleGroup
    /// Nil clears the value.
    let change: (String, String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Style for \(mode.label)").font(.headline)
                Spacer()
                Picker("Group", selection: $group) {
                    ForEach(ThemeStyleGroup.allCases.filter { !$0.fields.isEmpty }) { group in
                        Text(title(of: group)).tag(group)
                    }
                }.fixedSize()
            }
            Text("Optional depth in a second file. Clear a value to inherit it again. Use {token} to copy another value, such as {accent}.")
                .font(.caption).foregroundStyle(Color(rgb: palette.textSecondary)).fixedSize(horizontal: false, vertical: true)
            if let refusal = review.refusal ?? otherRefusal { StyleRefusalNote(reason: refusal, palette: palette) }
            ForEach(group.fields) { field in
                if let value = review.values[field.key] {
                    ThemeStyleRow(field: field, value: value, palette: palette) { change(field.key, $0) }
                }
            }
        }
    }

    private func title(of group: ThemeStyleGroup) -> String {
        let count = group.fields.filter { field in review.values[field.key].map { $0.source != .theme } ?? false }.count
        return count == 0 ? group.title : "\(group.title) (\(count) set)"
    }
}

/// Why a style is left out, in the engine's words.
struct StyleRefusalNote: View {
    let reason: String
    let palette: ThemePalette

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Color(rgb: palette.warning)).accessibilityHidden(true)
            Text(verbatim: "The style is left out. The engine says: \(reason). The theme is not affected.")
                .font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
}
