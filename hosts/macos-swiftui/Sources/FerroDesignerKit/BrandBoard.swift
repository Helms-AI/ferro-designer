import Foundation

/// The brand on one page: marks on both grounds, sizes, space, colour, type and rules.
/// The Brand screen shows it, and `brand_board` returns a picture of it.
public enum BrandBoard {
    /// `picture` returns PNG data for a mark that isn't SVG.
    public static func html(brand: BrandKit, system: DesignSystemModel, focus: String?, picture: (String) -> Data? = { _ in nil }) -> String {
        func colour(_ name: String, light: Bool, _ fallback: String) -> String {
            let value = system.resolvedTokenValue(named: name, lightMode: light, fallback: fallback)
            return value.range(of: #"^#[0-9a-fA-F]{3,8}$"#, options: .regularExpression) == nil ? fallback : value
        }
        func image(_ mark: BrandMark, height: Int) -> String {
            let data = mark.svg.map { ("image/svg+xml", Data($0.utf8)) } ?? mark.assetID.flatMap(picture).map { ("image/png", $0) }
            guard let data else { return "<span class=\"none\">No drawing</span>" }
            return "<img alt=\"\(escape(mark.title))\" style=\"height:\(height)px\" src=\"data:\(data.0);base64,\(data.1.base64EncodedString())\">"
        }
        func panel(_ ground: String, _ content: String, _ style: String = "") -> String {
            "<div class=\"panel ground-\(ground)\" style=\"\(style)\">\(content)</div>"
        }
        let shown = brand.marks.filter { $0.status != .retired }
        let focused = focus.flatMap { id in brand.marks.first { $0.id == id } }
        let roles: [BrandMarkRole] = [.symbol, .lockup, .wordmark, .appIcon, .pattern]
        var sections: [String] = []

        func lead(_ ground: BrandGround) -> BrandMark? {
            if let focused {
                if focused.ground == ground || focused.ground == .any { return focused }
                return brand.mark(focused.role, on: ground, product: focused.product) ?? focused
            }
            return roles.lazy.compactMap { brand.mark($0, on: ground) }.first ?? shown.first { $0.product == nil }
        }
        if let light = lead(.light), let dark = lead(.dark) {
            sections.append("<section class=\"pair\">\(panel("light", image(light, height: 200)))\(panel("dark", image(dark, height: 200)))</section>")
            let sizes = [16, 24, 32, 48, 72]
            func scale(_ mark: BrandMark) -> String { sizes.map { "<figure>\(image(mark, height: $0))<figcaption>\($0)</figcaption></figure>" }.joined() }
            sections.append("""
            <section><h2>Size and space</h2><div class="pair">\(panel("light", "<div class=\"row\">\(scale(light))</div>"))\
            \(panel("dark", "<div class=\"space\" style=\"padding:\(Int(brand.clearSpace * 96))px\">\(image(dark, height: 96))</div>"))</div>
            <p>Smallest symbol: \(brand.minimumSize) px. Keep \(Int((brand.clearSpace * 100).rounded()))% of the height clear on every side.</p></section>
            """)
        } else {
            sections.append("<section class=\"empty\"><p>No marks yet. Save one with <code>brand_mark_save</code>.</p></section>")
        }
        if focused == nil {
            for role in roles.dropFirst() {
                guard let light = brand.mark(role, on: .light), let dark = brand.mark(role, on: .dark) else { continue }
                let height = role == .wordmark ? 56 : 96
                sections.append("<section><h2>\(role.title)</h2><div class=\"pair\">\(panel("light", image(light, height: height)))\(panel("dark", image(dark, height: height)))</div></section>")
            }
            let family = brand.products.compactMap { name in
                let role: BrandMarkRole = brand.mark(.symbol, on: .dark, product: name) == nil ? .lockup : .symbol
                guard let light = brand.mark(role, on: .light, product: name), let dark = brand.mark(role, on: .dark, product: name) else { return nil as String? }
                return "<figure><div class=\"twin\">\(panel("light", image(light, height: 72)))\(panel("dark", image(dark, height: 72)))</div><figcaption>\(escape(name))</figcaption></figure>"
            }
            if !family.isEmpty { sections.append("<section><h2>Family</h2><div class=\"grid\">\(family.joined())</div></section>") }
            let cast = brand.characters.map { character in
                let data = character.pictures.lazy.compactMap(picture).first
                let drawing = data.map { "<img alt=\"\(escape(character.name))\" src=\"data:image/png;base64,\($0.base64EncodedString())\">" } ?? "<span class=\"none\">No picture</span>"
                return "<figure>\(panel("dark", drawing))<figcaption><b>\(escape(character.name))</b><br>\(escape(character.job))</figcaption></figure>"
            }
            if !cast.isEmpty {
                sections.append("<section><h2>Characters</h2><div class=\"grid cast\">\(cast.joined())</div><p>\(escape(brand.characterStyle))</p></section>")
            }
            let candidates = shown.filter { $0.status == .candidate }
            if !candidates.isEmpty {
                let cards = candidates.map { mark in
                    "<figure>\(panel(mark.ground == .light ? "light" : "dark", image(mark, height: 88)))<figcaption>\(escape(mark.title))</figcaption></figure>"
                }.joined()
                sections.append("<section><h2>Candidates</h2><div class=\"grid\">\(cards)</div></section>")
            }
        } else if let focused {
            sections.append("<section><h2>\(escape(focused.title))</h2><p>\(escape(focused.rationale))</p></section>")
        }

        var swatches: [String] = []
        for token in system.tokens where token.dtcgType == "color" || token.value.hasPrefix("#") {
            let light = colour(token.name, light: true, ""), dark = colour(token.name, light: false, "")
            guard !dark.isEmpty, swatches.count < 12 else { continue }
            swatches.append("<li><i style=\"background:\(light.isEmpty ? dark : light)\"></i><i style=\"background:\(dark)\"></i><b>\(escape(token.name))</b></li>")
        }
        let families = system.fontFamilies.sorted { $0.key < $1.key }.prefix(4).map { role, family in
            "<div class=\"type\"><p style=\"font-family:'\(escape(family))',system-ui\">\(escape(brand.name.isEmpty ? system.name : brand.name)) 0123</p><span>\(escape(role)): \(escape(family))</span></div>"
        }.joined()
        if !swatches.isEmpty { sections.append("<section><h2>Colour</h2><ul class=\"swatches\">\(swatches.joined())</ul></section>") }
        if !families.isEmpty { sections.append("<section><h2>Type</h2>\(families)</section>") }
        func list(_ title: String, _ items: [String]) -> String {
            items.isEmpty ? "" : "<div><h2>\(title)</h2><ul>\(items.map { "<li>\(escape($0))</li>" }.joined())</ul></div>"
        }
        let words = list("Voice", brand.voice) + list("Rules", brand.rules)
        if !words.isEmpty { sections.append("<section class=\"pair words\">\(words)</section>") }

        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:">
        <style>
        :root{--canvas:\(colour("color.canvas", light: false, "#0b0d12"));--surface:\(colour("color.surface", light: false, "#131720"));\
        --line:\(colour("color.border", light: false, "#3e4860"));--ink:\(colour("color.text.primary", light: false, "#f1f5f9"));\
        --muted:\(colour("color.text.secondary", light: false, "#a1adbf"));--paper:\(colour("color.canvas", light: true, "#f8fafc"));--dark:\(colour("color.canvas", light: false, "#0b0d12"))}
        *{box-sizing:border-box;margin:0}
        body{background:var(--surface);color:var(--ink);font:15px/1.5 system-ui;padding:40px 48px 64px;max-width:1440px;margin:0 auto}
        header{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:32px;align-items:end;margin-bottom:32px}
        h1{font-size:44px;line-height:1.05;letter-spacing:-.02em} h2{font-size:15px;font-weight:600;margin-bottom:12px}
        p{color:var(--muted);max-width:68ch} header p:first-of-type{color:var(--ink);font-size:18px}
        section{margin-bottom:36px} section>p{margin-top:12px}
        .pair{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,360px),1fr));gap:16px}
        .panel{display:grid;place-items:center;min-height:176px;padding:32px;border-radius:6px;overflow:hidden}
        .panel img{max-width:100%;object-fit:contain}
        .ground-light{background:var(--paper);color:#0f172a} .ground-dark{background:var(--dark);box-shadow:inset 0 0 0 1px var(--line)}
        .row{display:flex;gap:32px;align-items:end;flex-wrap:wrap} figure{display:grid;justify-items:center;gap:10px}
        figcaption{font-size:12px;opacity:.72} .space{outline:1px dashed var(--muted)}
        .grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(220px,1fr));gap:16px} .grid figure{justify-items:stretch}
        .cast{grid-template-columns:repeat(auto-fill,minmax(300px,1fr))} .cast .panel{padding:0} .cast img{width:100%;height:220px;object-fit:cover} .cast figcaption{font-size:13px;opacity:1}
        .twin{display:grid;grid-template-columns:1fr 1fr} .twin .panel{min-height:132px;padding:24px;border-radius:0}
        ul{padding-left:18px;color:var(--muted)} .swatches{display:grid;grid-template-columns:repeat(auto-fill,minmax(200px,1fr));gap:12px;padding:0;list-style:none}
        .swatches li{display:grid;grid-template-columns:1fr 1fr} .swatches i{height:56px} .swatches b{grid-column:1/3;font:12px/2 ui-monospace,monospace;color:var(--muted)}
        .type{display:flex;gap:24px;align-items:baseline;justify-content:space-between;border-top:1px solid var(--line);padding:12px 0} .type p{font-size:32px;color:var(--ink)} .type span{font-size:13px;color:var(--muted)}
        </style></head><body>
        <header><h1>\(escape(brand.name.isEmpty ? system.name : brand.name))</h1><div><p>\(escape(brand.line))</p><p>\(escape(brand.idea))</p></div></header>
        \(sections.joined(separator: "\n"))
        </body></html>
        """
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "'", with: "&#39;")
    }
}
