import SwiftUI
import FerroDesignerKit

extension Text {
    /// Draws the words between backticks in the fixed-width font. Nothing else in `source` is interpreted.
    init(inlineCode source: String) {
        var sentence = AttributedString()
        for segment in InlineCode.segments(of: source) {
            var piece = AttributedString(segment.text)
            if segment.isCode { piece.inlinePresentationIntent = .code }
            sentence.append(piece)
        }
        self.init(sentence)
    }
}

/// Says that the GitHub sign-in needs the person, and what to do about it.
/// It draws nothing while the sign-in is fine or is still being read.
struct GitHubSignInNotice: View {
    let signIn: GitHubSignIn
    let palette: ThemePalette

    var body: some View {
        if let notice = signIn.notice {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "info.circle")
                    .foregroundStyle(Color(rgb: palette.warning))
                Text(inlineCode: notice)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(rgb: palette.textPrimary))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Color(rgb: palette.bgSurface))
            .overlay(
                RoundedRectangle(cornerRadius: palette.radiusSm + 2)
                    .stroke(Color(rgb: palette.borderSubtle), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: palette.radiusSm + 2))
        }
    }
}
