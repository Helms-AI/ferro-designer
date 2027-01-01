import Foundation

/// All variants share the same copy. Every regional choice affects rendered markup or styling.
enum DirectionPreview {
    static func render(board: DesignerDirectionBoard, directionID: String?, artwork: [DirectionArtwork], width: Int?) throws -> String {
        guard let first = board.directions.first, directionID == nil || board.directions.contains(where: { $0.id == directionID }),
              width.map({ board.widths.contains($0) }) ?? true else {
            throw StudioToolError.failed("Choose a direction and size from this comparison.")
        }
        func pick(_ region: DesignerDirectionRegion) -> DesignerDirection {
            let id = directionID ?? board.selection(for: region)
            if let chosen = board.directions.first(where: { $0.id == id }) { return chosen }
            return board.directions.first { candidate in
                let latest = board.decisions.last { $0.directionID == candidate.id && $0.region == region }
                return latest?.rejected != true || (latest?.expiresAt ?? .distantFuture) <= Date()
            } ?? first
        }
        let hero = pick(.hero)
        let navigation = pick(.navigation).style
        let interaction = pick(.interaction).style
        let imagery = pick(.imagery).style
        let ground: BrandGround = hero.style == .editorial ? .light : .dark
        let logo = artwork.first { $0.mark.ground == ground && board.marks.contains($0.mark) }
        let brand = BrandBoard.escape(board.brandName)
        let links = "<a href=\"#overview\">Overview</a><a href=\"#details\">Details</a>"
        let menu = navigation == .gallery ? "<details><summary>Menu</summary><nav>\(links)</nav></details>" : "<nav>\(links)</nav>"
        let supporting = "<p id=\"details\" tabindex=\"-1\">\(BrandBoard.escape(board.body))</p>"
        let label = BrandBoard.escape(board.action)
        let action: String
        switch interaction {
        case .index:
            action = "<a class=\"action\" href=\"#details\">\(label) ↓</a>\(supporting)"
        case .editorial:
            action = "<details open><summary class=\"action\">\(label)</summary>\(supporting)</details>"
        case .gallery:
            action = "<a class=\"action\" href=\"#details\">\(label) →</a><aside>\(supporting)</aside>"
        }
        let lead = "<article><h1>\(BrandBoard.escape(board.headline))</h1>\(action)</article>"
        let visual = "<figure data-image=\"\(imagery.rawValue)\" aria-hidden=\"true\">\(illustration(imagery, brand: brand))</figure>"
        let content = hero.style == .gallery ? visual + lead : lead + visual
        let maxWidth = width.map { "\($0)px" } ?? "100%"
        let color = hero.accent.hasPrefix("#") && hero.accent.dropFirst().allSatisfy(\.isHexDigit) ? hero.accent : "#dc2626"
        return """
        <!doctype html><html lang="en"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
        <title>\(brand)</title><style>
        :root{color-scheme:\(ground.rawValue);--accent:\(color);--background:\(ground == .light ? "#faf9f6" : "#101419");--ink:\(ground == .light ? "#202025" : "#f8f9fc")}
        *{box-sizing:border-box}body{min-height:100vh;background:var(--background);color:var(--ink);font:16px/1.55 system-ui;margin:auto;max-width:\(maxWidth);container-type:inline-size;overflow-wrap:anywhere}
        a,summary{cursor:pointer;color:inherit;text-underline-offset:.35em}a:focus-visible,summary:focus-visible{outline:3px solid currentColor;outline-offset:5px}
        header,nav,.brand{display:flex;align-items:center;flex-wrap:wrap;gap:1em}header{justify-content:space-between;margin:0 6cqw;padding:1.5em 0;border-bottom:1px solid color-mix(in srgb,currentColor 26%,transparent)}
        .brand{font-weight:700;gap:.6em}img{display:block;max-width:min(40cqw,150px);height:2em;object-fit:contain}
        [data-navigation=editorial]{flex-direction:column;gap:.65em}[data-navigation=gallery] details nav{padding-top:.8em}
        main{display:grid;grid-template-columns:minmax(0,1.2fr) minmax(0,1fr);gap:6cqw;align-items:center;padding:9cqw 6cqw}
        main[data-hero=editorial]{display:block}main[data-hero=editorial] figure{margin-top:5cqw;aspect-ratio:3}
        article{min-width:0}h1{font:750 clamp(2rem,5.4cqw,6rem)/1.04 system-ui;letter-spacing:-.045em;text-wrap:balance;margin:0 0 .65em}
        [data-type=editorial] h1{font:500 clamp(2.35rem,7cqw,7rem)/1.08 Georgia,serif}
        [data-type=gallery] h1{font:600 clamp(2rem,4.3cqw,5rem)/1.13 ui-monospace,monospace}
        p{max-width:54ch;font-size:clamp(1rem,1.5cqw,1.25rem)}.action{font-weight:650;display:inline-block;padding:.5em 0;text-decoration:underline;text-decoration-color:var(--accent);text-decoration-thickness:3px}
        aside{border-inline-start:3px solid var(--accent);padding-left:1em}p:target{outline:1px solid currentColor;outline-offset:.35em}
        figure{margin:0;aspect-ratio:1;display:grid;place-content:center;overflow:hidden;color:var(--accent);background:color-mix(in srgb,var(--accent) 11%,var(--background))}
        [data-image=index]{grid-template-columns:repeat(3,1fr);grid-template-rows:repeat(3,1fr);gap:2px}
        [data-image=index] i{background:currentColor;width:100%;height:100%}
        [data-image=editorial]{font:italic 600 clamp(2rem,7cqw,8rem)/1 Georgia,serif;text-align:center;padding:4cqw;aspect-ratio:auto!important;min-height:22cqw;overflow:visible}
        [data-image=gallery]{background:repeating-radial-gradient(circle at 37% 62%,currentColor 0 3%,transparent 3.6% 8%)}
        [data-motion=editorial] article{animation:fade .32s ease-out}[data-motion=gallery] figure{animation:slide .4s ease-out}
        @keyframes fade{from{opacity:.86}}@keyframes slide{from{transform:translateY(16px)}}
        @media(prefers-reduced-motion:reduce){*{animation:none!important}}
        @container(max-width:680px){main{grid-template-columns:minmax(0,1fr)}figure{aspect-ratio:2.5}header{align-items:flex-start}}
        </style></head><body>
        <header data-navigation="\(navigation.rawValue)"><div class="brand">\(logo?.html ?? "")\(logo?.mark.role == .lockup || logo?.mark.role == .wordmark ? "" : brand)</div>\(menu)</header>
        <main id="overview" data-hero="\(hero.style.rawValue)" data-type="\(pick(.typography).style.rawValue)" data-motion="\(pick(.motion).style.rawValue)">\(content)</main>
        </body></html>
        """
    }

    private static func illustration(_ style: DesignerDirection.Style, brand: String) -> String {
        switch style {
        case .index: (1...9).map { "<i style=\"opacity:\(Double($0) / 9)\"></i>" }.joined()
        case .editorial: brand
        case .gallery: ""
        }
    }
}
