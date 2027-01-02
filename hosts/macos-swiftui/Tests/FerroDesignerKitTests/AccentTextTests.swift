import XCTest
import FerroUIKit
@testable import FerroDesigner
@testable import FerroDesignerKit

/// Small words and links use the accent text color, which is readable in every built-in theme.
final class AccentTextTests: XCTestCase {
    private func snapshot(_ id: ThemePaletteID) throws -> ThemeSnapshot {
        let dark = ThemePalette.resolve(id).isDark
        let mode: SharedAppearance.Mode = id == .highContrast ? .highContrast : (dark ? .dark : .light)
        return try ThemeEngine.snapshot(SharedAppearance(theme: id.rawValue, mode: mode), source: Data(), systemDark: dark)
    }

    /// The same snapshot with another `accent_text`. Nil leaves the field out, as an older engine does.
    private func copy(of snapshot: ThemeSnapshot, accentText: String?) throws -> ThemeSnapshot {
        let tokens = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot.tokens))
        var root: [String: Any] = [
            "schema_version": snapshot.schema_version, "contract_id": snapshot.contract_id, "id": snapshot.id,
            "name": snapshot.name, "mode": snapshot.mode.rawValue, "density": snapshot.density.rawValue,
            "reduced_motion": snapshot.reduced_motion, "revision": snapshot.revision,
            "content_revision": snapshot.content_revision, "tokens": tokens
        ]
        root["accent_text"] = accentText
        return try JSONDecoder().decode(ThemeSnapshot.self, from: JSONSerialization.data(withJSONObject: root))
    }

    func testAccentTextIsReadableInEveryBuiltInTheme() {
        for id in ThemePaletteID.allCases {
            let p = ThemePalette.resolve(id)
            for (name, background) in [("canvas", p.bgCanvas), ("surface", p.bgSurface), ("raised", p.bgElevated)] {
                let ratio = PaletteRGB.wcagContrastRatio(p.accentText, background)
                XCTAssertGreaterThanOrEqual(ratio, p.minimumContrastRequired, "\(id.rawValue) on \(name)")
            }
            if id != .ferro { XCTAssertEqual(p.accentText, p.accent, id.rawValue) }
        }
        XCTAssertEqual(ThemePalette.resolve(.ferro).accentText.hexString, "#ff978b")
        XCTAssertEqual(ThemePalette.resolve(.ferro).accent.hexString, "#dc2626", "Icons, fills and borders keep the accent")
    }

    func testThePaletteReadsAccentTextFromTheTheme() throws {
        for id in ThemePaletteID.allCases {
            let engine = try snapshot(id)
            let sent = try XCTUnwrap(engine.accent_text, id.rawValue)
            XCTAssertEqual(try engine.palette(base: nil).accentText, PaletteRGB(hex: sent), id.rawValue)
            XCTAssertEqual(ThemePalette.resolve(id).accentText, PaletteRGB(hex: sent), id.rawValue)
        }
        // A value that no rule would give proves that the palette reads it.
        let chosen = try copy(of: snapshot(.ferro), accentText: "#abcdef")
        XCTAssertEqual(try chosen.palette(base: nil).accentText.hexString, "#abcdef")
    }

    func testASnapshotWithoutAccentTextGetsAReadableColor() throws {
        let older = try copy(of: snapshot(.ferro), accentText: nil)
        XCTAssertNil(older.accent_text)
        let palette = try older.palette(base: nil)
        XCTAssertNotEqual(palette.accentText, palette.accent)
        for background in [palette.bgCanvas, palette.bgSurface, palette.bgElevated] {
            XCTAssertGreaterThanOrEqual(PaletteRGB.wcagContrastRatio(palette.accentText, background), 4.5)
        }
        // Ferro UI gives the same color to its own controls.
        let t = palette.ferroThemeTokens
        let shared = FerroThemeTokens(
            bgCanvas: t.bgCanvas, bgSurface: t.bgSurface, bgElevated: t.bgElevated, borderSubtle: t.borderSubtle,
            borderStrong: t.borderStrong, textPrimary: t.textPrimary, textSecondary: t.textSecondary,
            textMuted: t.textMuted, accent: t.accent, accentFg: t.accentFg, success: t.success,
            warning: t.warning, danger: t.danger, radiusSm: t.radiusSm, isDark: t.isDark
        )
        XCTAssertEqual(palette.accentText.hexString, shared.accentText.hexString)
        // A readable accent is used as it is.
        let light = try copy(of: snapshot(.paper), accentText: nil).palette(base: nil)
        XCTAssertEqual(light.accentText, light.accent)
    }

    @MainActor
    func testSharedControlsGetTheSameAccentText() throws {
        let palette = try copy(of: snapshot(.ferro), accentText: "#abcdef").palette(base: nil)
        XCTAssertEqual(palette.ferroThemeTokens.accentText.hexString, "#abcdef")
    }

    /// The plain accent is too dark for small words. Only an icon or the wordmark may be drawn in it.
    func testNoSmallWordsUseThePlainAccent() throws {
        let app = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FerroDesigner", isDirectory: true)
        let files = try XCTUnwrap(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        var read = 0
        var found: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            read += 1
            let lines = Self.wordsInPlainAccent(try String(contentsOf: file, encoding: .utf8))
            found += lines.map { "\(file.lastPathComponent):\($0)" }
        }
        XCTAssertGreaterThan(read, 20)
        XCTAssertEqual(found.sorted(), [], "Use accentText for words and links")
    }

    func testTheCheckTellsWordsFromIcons() {
        let words = "Text(\"Staged\")\n    .font(.body)\n    .foregroundStyle(Color(rgb: p.accent))"
        let chosen = "Button(\"Open\") {\n}\n.foregroundStyle(Color(rgb: on ? palette.accent : palette.textMuted))"
        let tag = "let tone: Color = {\n    if open { return Color(rgb: p.accent) }\n}()\nStatusTag(text, tone: tone)"
        let title = "let titleColor = open ? p.accent : p.textSecondary"
        let icon = "Text(\"a\")\nImage(systemName: \"pin\")\n    .foregroundStyle(Color(rgb: p.accent))"
        let pin = "let pinBg: Color = {\n    return Color(rgb: p.accent)\n}()"
        let readable = "Text(\"a\").foregroundStyle(Color(rgb: p.accentText))"
        let onFill = "Text(\"a\").foregroundStyle(Color(rgb: p.accentFg))\n    .background(Color(rgb: p.accent))"
        XCTAssertEqual(Self.wordsInPlainAccent(words), [3])
        XCTAssertEqual(Self.wordsInPlainAccent(chosen), [3])
        XCTAssertEqual(Self.wordsInPlainAccent(tag), [2])
        XCTAssertEqual(Self.wordsInPlainAccent(title), [1])
        for fine in [icon, pin, readable, onFill] { XCTAssertEqual(Self.wordsInPlainAccent(fine), [], fine) }
    }

    /// The lines that draw words in the plain accent of the app's palette. A color stored
    /// under a name such as `tone` or `titleColor` counts too. When it colors no words, name it after the
    /// icon or the background it is for.
    private static func wordsInPlainAccent(_ source: String) -> [Int] {
        let lines = source.components(separatedBy: "\n")
        return lines.indices.filter { index in
            let line = lines[index]
            guard line.contains(/\b(p|palette)\.accent\b/), !line.contains("Text(\"DESIGNER\")") else { return false }
            let above = lines[...index].reversed()
            if line.contains(/foreground(Style|Color)\(/) {
                // The view the color belongs to is the nearest one before it.
                let view = above.lazy.compactMap { $0.matches(of: /\b(Text|Button|Label|Link|Image)\b *[({]/).last?.output.1 }.first
                return view != "Image"
            }
            guard line.contains(/\b(let|var) \w+.*=|\breturn Color\(/) else { return false }
            let name = above.lazy.compactMap { $0.firstMatch(of: /\b(?:let|var) (\w+)/)?.output.1.lowercased() }.first ?? ""
            return ["tone", "tint", "title", "text", "label"].contains { name.contains($0) }
        }.map { $0 + 1 }
    }
}
