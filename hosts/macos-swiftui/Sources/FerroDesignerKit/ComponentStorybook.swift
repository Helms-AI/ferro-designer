import Foundation

/// The storybook of a design system: one page, written from the components themselves, that
/// shows every component that has markup, by tier of atomic design.
///
/// The page is one HTML document with its styles inside and no script. It shows the same in the
/// app, in a browser and from a repository.
public struct ComponentStorybook: Equatable, Sendable {
    /// One component's part of the page.
    public struct Story: Identifiable, Equatable, Sendable {
        public let name: String
        /// The id of its part of the page, such as `story-pricing-card`.
        public let anchor: String

        public var id: String { anchor }
    }

    /// The stories of one tier.
    public struct Chapter: Identifiable, Equatable, Sendable {
        /// The tier as a heading, such as "Molecules". "Other" holds a tier that is none of the five.
        public let title: String
        /// By name.
        public let stories: [Story]

        public var id: String { title }
    }

    /// The name a repository has for the page.
    public static let fileName = "storybook.html"

    /// The width, in CSS pixels, that an organism, a template and a page are shown at or above.
    /// They are made for a whole window, and fall apart in the width a story has.
    public static let desktopWidth = 1024

    public let systemName: String
    /// From atoms to pages, then "Other". A tier with no component has no chapter.
    public let chapters: [Chapter]
    public let html: String

    public var storyCount: Int { chapters.reduce(0) { $0 + $1.stories.count } }

    /// What the page holds, in a few words.
    public var summary: String {
        switch storyCount {
        case 0: return "No component has markup yet"
        case 1: return "1 component"
        default: return "\(storyCount) components in \(chapters.count) tier\(chapters.count == 1 ? "" : "s")"
        }
    }

    /// `lightMode` chooses the appearance the page opens in. The page has both and a switch.
    public init(designSystem: DesignSystemModel, lightMode: Bool = false) {
        let shown = designSystem.components
            .filter { $0.definition != nil }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        var groups: [(title: String, components: [ComponentSpec])] = ComponentTier.allCases.map { tier in
            (tier.pluralLabel, shown.filter { $0.tier == tier })
        }
        groups.append(("Other", shown.filter { $0.tier == nil }))
        groups.removeAll { $0.components.isEmpty }

        systemName = designSystem.name
        chapters = groups.map { group in
            Chapter(title: group.title, stories: group.components.map { Story(name: $0.name, anchor: Self.anchor(of: $0)) })
        }
        html = StorybookPage(designSystem: designSystem, groups: groups, opensLight: lightMode).document
    }

    fileprivate static func anchor(of spec: ComponentSpec) -> String {
        "story-" + ComponentNaming.kebabCase(spec.name)
    }
}

public extension StudioStore {
    /// The running site that lends the storybook of `system` its files, such as a logo that a
    /// component names by its path in the site. Nil when no site of a project with this design
    /// system runs from a server on this Mac.
    func storybookSite(for system: DesignSystemModel) -> URL? {
        guard projectDesignSystem?.id == system.id, let page = liveRepoURL, !page.isFileURL, LocalPreviewURLPolicy.allows(page),
              var parts = URLComponents(url: page, resolvingAgainstBaseURL: false)
        else { return nil }
        // The storybook's own links are fragments. They stay in the page when its address has none.
        parts.query = nil
        parts.fragment = nil
        return parts.url
    }
}

/// Writes the storybook's HTML.
private struct StorybookPage {
    let designSystem: DesignSystemModel
    let groups: [(title: String, components: [ComponentSpec])]
    let opensLight: Bool

    var document: String {
        let name = Self.text(designSystem.name)
        var shown = designSystem
        shown.components = groups.flatMap(\.components)
        return """
        <!DOCTYPE html>
        <!-- \(ComponentSource.originMark) from the \(ComponentSource.commentText(designSystem.name)) design system. Change the components there, not here. -->
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src * data:; font-src *; media-src *">
        <base target="_blank">
        <title>\(name) storybook</title>
        <style>
        \(tokens)
        \(Self.chrome)
        \(ComponentRendering.stylesheet(for: shown))
        </style>
        </head>
        <body class="sb-body">
        \(appearanceSwitch)
        <div class="sb-layout">
        \(navigation)
        <main class="sb-main">
        <header class="sb-head">
        <h1>\(name)</h1>
        <p>\(Self.text(designSystem.version.isEmpty ? "Storybook" : "Storybook · v\(designSystem.version)"))</p>
        </header>
        \(groups.isEmpty ? empty : groups.map(chapter).joined(separator: "\n"))
        </main>
        </div>
        </body>
        </html>

        """
    }

    // MARK: - Styles

    /// The system's custom properties in both appearances. The dark ones hold until the page's
    /// switch is set to light.
    private var tokens: String {
        func canvas(_ light: Bool) -> String {
            designSystem.surfaceStepColors(lightMode: light).first?.value ?? (light ? "#ffffff" : "#0b0d12")
        }
        let lightRoot = ":root:has(#sb-light:checked)"
        return [
            designSystem.cssBlock(selector: ":root", lightMode: false),
            ":root { --sb-canvas: \(canvas(false)); color-scheme: dark; }",
            designSystem.cssBlock(selector: lightRoot, lightMode: true),
            "\(lightRoot) { --sb-canvas: \(canvas(true)); color-scheme: light; }"
        ].joined(separator: "\n")
    }

    /// The page's own styles. Every class starts with `sb-`, and no rule reaches into a
    /// component: a component looks here as it does in a site.
    private static let chrome = """
    .sb-body { margin: 0; background: Canvas; color: CanvasText; font: 13px/1.5 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; }
    .sb-layout { display: grid; grid-template-columns: 216px minmax(0, 1fr); min-height: 100vh; }
    .sb-nav { position: sticky; top: 0; align-self: start; box-sizing: border-box; height: 100vh; overflow: auto; padding: 56px 16px 24px; border-right: 1px solid color-mix(in srgb, CanvasText 14%, transparent); }
    .sb-nav h2 { margin: 18px 0 4px; font-size: 11px; font-weight: 600; color: color-mix(in srgb, CanvasText 62%, transparent); }
    .sb-nav h2:first-child { margin-top: 0; }
    .sb-nav ul { margin: 0; padding: 0; list-style: none; }
    .sb-nav a { display: block; padding: 3px 0; color: inherit; text-decoration: none; overflow-wrap: anywhere; }
    .sb-nav a:hover, .sb-nav a:focus-visible { text-decoration: underline; }
    .sb-main { box-sizing: border-box; min-width: 0; padding: 24px 32px 64px; }
    .sb-head h1 { margin: 0; font-size: 22px; line-height: 1.2; }
    .sb-head p { margin: 2px 0 0; color: color-mix(in srgb, CanvasText 62%, transparent); }
    .sb-chapter { margin-top: 36px; }
    .sb-chapter > h2 { margin: 0 0 12px; padding-bottom: 6px; font-size: 15px; border-bottom: 1px solid color-mix(in srgb, CanvasText 14%, transparent); }
    .sb-story { margin: 0 0 32px; scroll-margin-top: 16px; container-type: inline-size; }
    .sb-story > h3 { margin: 0; font-size: 14px; }
    .sb-summary, .sb-states { margin: 2px 0 0; color: color-mix(in srgb, CanvasText 72%, transparent); }
    .sb-stage { margin-top: 10px; padding: 24px; overflow: auto; background: var(--sb-canvas, Canvas); border: 1px solid color-mix(in srgb, CanvasText 14%, transparent); border-radius: 8px; }
    .sb-stage-wide > .sb-frame { min-width: \(ComponentStorybook.desktopWidth)px; }
    .sb-wide-note { margin: 6px 0 0; color: color-mix(in srgb, CanvasText 62%, transparent); }
    @container (min-width: \(ComponentStorybook.desktopWidth + 50)px) { .sb-wide-note { display: none; } }
    .sb-table { margin-top: 12px; border-collapse: collapse; }
    .sb-table caption { padding-bottom: 4px; text-align: left; font-weight: 600; }
    .sb-table th, .sb-table td { padding: 4px 16px 4px 0; text-align: left; vertical-align: top; border-bottom: 1px solid color-mix(in srgb, CanvasText 10%, transparent); }
    .sb-table th { font-weight: 400; color: color-mix(in srgb, CanvasText 62%, transparent); }
    .sb-code { margin-top: 10px; }
    .sb-code summary { cursor: pointer; }
    .sb-code pre { margin: 8px 0 0; padding: 12px; overflow: auto; border: 1px solid color-mix(in srgb, CanvasText 14%, transparent); border-radius: 8px; font: 12px/1.5 ui-monospace, SFMono-Regular, Menlo, monospace; white-space: pre-wrap; overflow-wrap: anywhere; }
    .sb-table code { font: 12px/1.5 ui-monospace, SFMono-Regular, Menlo, monospace; }
    .sb-empty { margin-top: 24px; max-width: 56ch; }
    .sb-appearance { position: fixed; top: 12px; left: 16px; z-index: 1; display: flex; gap: 12px; margin: 0; padding: 0; border: 0; }
    .sb-appearance legend { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); }
    .sb-appearance label { display: flex; align-items: center; gap: 4px; }
    @media (max-width: 720px) {
      .sb-layout { grid-template-columns: minmax(0, 1fr); }
      .sb-nav { position: static; height: auto; padding-bottom: 8px; border-right: 0; border-bottom: 1px solid color-mix(in srgb, CanvasText 14%, transparent); }
      .sb-main { padding: 16px; }
    }
    """

    // MARK: - Parts

    /// Two radio buttons, so that the page can change its appearance without a script.
    private var appearanceSwitch: String {
        func option(_ id: String, _ label: String, isChosen: Bool) -> String {
            "<label><input type=\"radio\" name=\"sb-appearance\" id=\"\(id)\"\(isChosen ? " checked" : "")> \(label)</label>"
        }
        return """
        <fieldset class="sb-appearance">
        <legend>Appearance</legend>
        \(option("sb-dark", "Dark", isChosen: !opensLight))
        \(option("sb-light", "Light", isChosen: opensLight))
        </fieldset>
        """
    }

    private var navigation: String {
        let lists = groups.map { group -> String in
            // A link inside a component opens apart from the page. The page's own links stay in it.
            let links = group.components.map { spec in
                "<li><a href=\"#\(ComponentStorybook.anchor(of: spec))\" target=\"_self\">\(Self.text(spec.name))</a></li>"
            }
            return "<h2>\(group.title)</h2>\n<ul>\n\(links.joined(separator: "\n"))\n</ul>"
        }
        return "<nav class=\"sb-nav\" aria-label=\"Components\">\n\(lists.joined(separator: "\n"))\n</nav>"
    }

    private var empty: String {
        "<p class=\"sb-empty\">No component of \(Self.text(designSystem.name)) has markup yet. "
            + "Make one from an element of a running site in App Designer, or ask the Assistant for one.</p>"
    }

    private func chapter(_ group: (title: String, components: [ComponentSpec])) -> String {
        let id = "chapter-" + group.title.lowercased()
        return """
        <section class="sb-chapter" aria-labelledby="\(id)">
        <h2 id="\(id)">\(group.title)</h2>
        \(group.components.map(story).joined(separator: "\n"))
        </section>
        """
    }

    /// The tiers that are made for a whole window.
    private static let wideTiers: [ComponentTier] = [.organism, .template, .page]

    private func story(_ spec: ComponentSpec) -> String {
        var parts = ["<article class=\"sb-story\" id=\"\(ComponentStorybook.anchor(of: spec))\">", "<h3>\(Self.text(spec.name))</h3>"]
        let summary = spec.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !summary.isEmpty { parts.append("<p class=\"sb-summary\">\(Self.text(summary))</p>") }
        let shown = ComponentRendering.html(of: spec) ?? ""
        if Self.wideTiers.contains(where: { $0 == spec.tier }) {
            // The stage's padding and border are 50px: a story that wide or wider hides nothing.
            parts.append("<div class=\"sb-stage sb-stage-wide\">\n<div class=\"sb-frame\">\n\(shown)\n</div>\n</div>")
            parts.append("<p class=\"sb-wide-note\">Shown at desktop width. Scroll the frame sideways to see the rest.</p>")
        } else {
            parts.append("<div class=\"sb-stage\">\n\(shown)\n</div>")
        }
        if let properties = spec.definition?.properties, !properties.isEmpty {
            let rows = properties.map { "<tr><td><code>\(Self.text($0.name))</code></td><td>\(Self.text($0.example))</td></tr>" }
            parts.append("""
            <table class="sb-table">
            <caption>Properties</caption>
            <thead><tr><th scope="col">Name</th><th scope="col">Example</th></tr></thead>
            <tbody>
            \(rows.joined(separator: "\n"))
            </tbody>
            </table>
            """)
        }
        if !spec.states.isEmpty { parts.append("<p class=\"sb-states\">States: \(Self.text(spec.states.joined(separator: ", ")))</p>") }
        let markup = spec.definition?.markup.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        parts.append("<details class=\"sb-code\">\n<summary>Markup</summary>\n<pre><code>\(Self.text(markup))</code></pre>\n</details>")
        parts.append("</article>")
        return parts.joined(separator: "\n")
    }

    /// Text for an element or an attribute of the page.
    private static func text(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
