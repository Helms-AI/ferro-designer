import AppKit
import CoreText

/// The brand files that ship inside the app: the wordmark's typeface and the app icon.
@MainActor
enum BrandAssets {
    /// The display typeface every Ferro wordmark is set in.
    static let wordmarkFont = "Syne-Bold"

    static let appIcon: NSImage? = Bundle.module
        .url(forResource: "ferro-designer-icon-512", withExtension: "png")
        .flatMap(NSImage.init(contentsOf:))

    private static let fontRegistration: Void = {
        guard let url = Bundle.module.url(forResource: wordmarkFont, withExtension: "ttf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }()

    /// Makes the typeface available to this process. Safe to call more than once.
    static func registerFonts() {
        _ = fontRegistration
    }
}
