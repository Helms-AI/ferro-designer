import Foundation

/// The parts of an app screen: a window with a list, a detail panel and a status line.
extension SiteStarter {
    var appPage: String {
        let name = Self.escaped(title)
        return """
        <!doctype html>
        <html lang="en">
          <head>
            <meta charset="utf-8" />
            <meta name="viewport" content="width=device-width, initial-scale=1" />
            <meta name="application-name" content="\(name)" />
            <title>\(name)</title>
            <link rel="icon" href="/favicon.svg" type="image/svg+xml" />
            <script type="module" src="/src/main.ts"></script>
          </head>
          <body>
            <header class="bar"><h1>\(name)</h1></header>
            <main>
              <section class="list" aria-label="Items"></section>
              <section class="detail" aria-label="Details"></section>
            </main>
            <footer class="status" role="status"></footer>
          </body>
        </html>

        """
    }

    static let appMain = """
    import './fonts';
    import './tokens.css';
    import './base.css';
    import './app.css';

    """

    static let appBundler = """
    import { defineConfig } from 'vite';

    export default defineConfig({ base: './' });

    """

    /// The window holds still and each pane scrolls by itself. A narrow window puts the panes in one column.
    static let appStyle = """
    html, body { height: 100%; }
    body { display: grid; grid-template-rows: auto minmax(0, 1fr) auto; font-size: 0.875rem; }
    .bar, .status { padding: 0.75rem 1.25rem; }
    .bar { border-bottom: 1px solid var(--color-border, currentColor); }
    .status { min-height: 2.75rem; border-top: 1px solid var(--color-border, currentColor); }
    h1 { font-size: 1.125rem; }
    main { display: grid; grid-template-columns: minmax(0, 1fr) 25rem; min-height: 0; }
    .list, .detail { min-width: 0; padding: 1rem 1.25rem; overflow-y: auto; }
    .detail { border-left: 1px solid var(--color-border, currentColor); }
    button, select, input { min-height: 1.75rem; font: inherit; }
    @media (max-width: 760px) {
      body { display: block; height: auto; }
      main { grid-template-columns: minmax(0, 1fr); }
      .list, .detail { overflow-y: visible; }
      .detail { border-left: 0; border-top: 1px solid var(--color-border, currentColor); }
      button, select, input { min-height: 2.75rem; }
    }

    """

    var appNotes: String {
        """
        # \(title)

        A design of one app screen, to try before you build it in the product. It is not the product.

        ## Parts
        - `index.html`: a bar, a list, a detail panel and a status line. Change or remove any of them.
        - `src/tokens.css`: the brand's values. Use these variables for colour, type, space, radius and motion. `data-theme="light"` or `"dark"` on a section gives that section the other colour mode.
        - `src/app.css`: the window holds still and each pane scrolls by itself. Below 760 pixels the panes stand in one column and controls grow to 44 pixels.
        - \(logoNote)

        ## Before you start
        - Write down the one question that the screen answers. The answer goes at the top.
        - Put what needs the person's attention before what is in order. Say why in plain words, and give each problem an action that solves it.
        - Put the actions for an item in one place, not on every row.
        - Use sample data with real lengths: a long name, an empty field and a list longer than the window.
        - Install a package for each font in `src/tokens.css`. The family name must match, or the page falls back without an error.

        ## Before it is done
        - Every label and value comes from the product: \(sources.isEmpty ? "the client's brief" : sources.joined(separator: ", ")).
        - There is a design for an empty list, for work in progress, for a failure and for a long list.
        - `app_capture` looks right at 1440 by 900, 1180 by 780 and the smallest window that the product allows. For a phone, 390 by 844.
        - `app_accessibility` shows no AA or AAA issues at those sizes, in each theme.
        - Every action works with the keyboard alone.

        ## After you build it in the product
        - Look at the real window, with sample data and never with a person's own. Fonts, menus, focus and live changes behave differently there.
        - Read the screen's accessibility tree as well as its picture. Open each menu and form, and check what was saved.

        """
    }
}
