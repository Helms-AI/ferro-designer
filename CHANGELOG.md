# Changelog

All notable changes to `ferro-designer` are documented in this file.

## [Unreleased]

## [0.6.0] - 2027-01-02

### Added
- `site_create` has a third starter, `app`, for one screen of a desktop or mobile app. It has a list, a detail panel, a status line and a narrow layout. Its notes cover window sizes, empty and failed states, and the check in the real window.
- Thirty-four design lessons for app screens. They cover review and search screens, rules, maps, settings, connections, permissions to delete, actions on live lists, and work that runs while nobody watches.
- `ferro-kit build --name "Designer Scan"` makes a preview of Ferro Designer that runs beside the normal app. It has its own name, marked icon, data folder and keychain entry.
- The icon in the top bar shows the exact version in its tooltip.
- App Designer makes a component from an element of the running page. Pick the element with Inspect and give it a name in the Components tab, or call `app_component_from_element`. The component keeps the site's markup and styles, takes each colour from a token, and takes the element's place in After. The repository does not change.
- A site that uses atomic design gets each component in the folder of its tier: an atom in `atoms`, a molecule in `molecules`, and so on. A file the site wrote itself is never replaced. `project_site_components` lists the components a site already has, by tier.
- The Components tab lists the site's own components that the page on show has, by tier. `Make` saves one as a component of the design system under the site's name and tier. Picking an element that is all of one proposes that name and tier. `app_site_components` gives the assistant the same list.
- A design system has a storybook: one page that shows every component with markup, by tier of atomic design, with its examples, properties, states and markup. It is made from the components each time, in both appearances. Open it with `Storybook` in the Components tab or in the Design System screen, or call `ds_storybook`. `Write to Repo…` puts it in the repository as `storybook.html`.
- A theme export says what it leaves out. `ds-export`, `export_bundle` and the review in Designer list each color that is not in the theme, and why.
- A theme can have a style file with 62 more values, such as shadows, larger corners, type sizes, motion and code colors. The theme sheet shows, sets and clears each value for each variant. Opening and saving a theme includes the style file beside it.
- A design system fills the style from its tokens, overlay level, interaction states, type styles, icons, and sequential and diverging chart colors. `ds-export` and `export_bundle` return it as `style_filename` and `style_content`. When the theme engine refuses a style, `style_refused` says why and the theme is still exported.

### Changed
- Designer uses ferro-ui 0.9.0, ferro-theme 0.6.1 for its Ferro code, and ferro-charts 0.5.2. The prompt and search boxes show a thin gray outline while you type in them.
- Designer uses the ferro-theme 0.7.0 engine. Exported themes keep the same bytes.
- The theme sheet can be larger, and its fields follow the palette of the editor.
- A theme export includes the chart colors, the focus ring color and the surface levels that you set in the design system. Tokens still win over them. Values that Designer filled in for a new system are not exported.
- A theme export that fails for contrast names both colors, the tokens they come from and the contrast they reach.
- Ferro Designer builds and releases with `ferro-kit`, like every other Ferro product.
- `knowledge_search` takes a question in plain words, such as "how do I show an error". Before, a lesson had to contain every word, so most questions found nothing.

### Fixed
- Asset Forge no longer keeps an empty picture of a pass. On a busy Mac the first picture of a new asset could
  come back blank and stay that way. Now it is drawn again until the asset shows.
- `designer_consult` and `assistant_ask` read the project, the design system and the lessons again. Claude used to call the MCP servers of the person instead of the studio's tools, was refused, and answered without them.
- Small red words and links are readable in the dark Ferro theme. They are now coral `#ff978b`. Icons, fills and borders stay red, and the other built-in themes look the same.
- A theme export finds tokens with other spellings, such as `color.on-accent` and `color.text-muted`. It also reads `color.ink` and `color.ink-muted` as text colors, and uses `color.border` for the subtle and strong borders when they have no token. Themes you export again can gain these colors.
- A theme export accepts short hex colors such as `#fff`.
- The contrast audit reads the same token names as the theme export. Before, it missed `color.accent.fg` and `color.on-accent`.
- The accessibility check no longer misses a canvas that flashes or blinks between two pictures.

## [0.5.0] — 2027-01-01

### Added
- App Designer has a browser for linked repositories. Navigate back and forward, reload the page, switch viewport sizes and use one control to run or stop the preview.
- Start a shared design brief in Designer or from your terminal. Compare directions, review screenshots and approve a specific revision before staging changes.
- Stage a website, SwiftUI welcome screen and icons from the same approved mark. Verify the staged files before bringing them into your repository.
- The CLI and MCP now expose 200 tools. Discover their required inputs and check which optional integrations are available.
- Asset Forge exports 3D models as USDZ or GLB with part names, transforms and material colors. A failed USDZ export preserves any existing file.
- Create or open portable themes and edit all 67 fields in the macOS app. The shared v0.5.0 engine checks every variant. Save a local file or confirm the contents and license before submitting to a configured registry.
- Designer can follow shared appearance preferences. Editor palette changes leave the design system untouched.
- Export and contrast checks read saved token values and selected variants. The CLI and MCP expose portable JSON through `export_bundle`.
- A preview that a tool started keeps running when you open another tab. Before, a glance at another tab ended the work of an agent.
- `FERRO_DESIGNER_BACKGROUND=1` opens the app behind your other windows, for a copy that only an agent uses.
- Two design lessons: let a character stand on the live part of the page, and give every possible answer its own picture of one scene.

### Fixed
- `app_accessibility` measures all words over pictures. Before, it stopped after 16 lines and could pass a page with unreadable text further down. Lines in the same view now share one photograph, so a page with many labels takes seconds, not minutes.
- Asset Forge keeps every asset. Before, it forgot all but the newest 100 and left their files behind, so a brand or a character could lose its pictures. Forgotten assets come back by themselves.
- `app_accessibility` measures every line of words over a picture, also on pages that fade their text color. Before, some lines came back as "not measured".

## [0.4.0] — 2027-01-01

### Added
- Asset Forge shows a 3D draft as Claude Code streams its answer. Follow four stages from the scaffold to the finished model, move the camera, and tune the final shape. Cancelling restores the previous asset.
- The Designer website includes an interactive motion curve editor, installation instructions and a searchable guide to the studio and its tools.
- App Designer can place components on running pages and prepare the source changes for review. The Assistant can choose a model automatically for each task.
- `forge_asset_export` takes `unlit`, the same scene with its lights off, and writes only the light as a mask. A page can then give the lamps of one picture any colour.
- A design lesson: let one picture take any colour.
- `app_accessibility` measures each line over a picture by itself, and names the words that are hardest to read. Before, it named the first of several alike, and many good labels could hide a bad one.
- `app_accessibility` notices a canvas that flips between two pictures. It looked too seldom and could call it still.
- A click, a drag and a hover wait until the page has noticed them, so a busy Mac no longer gives a picture from before the action.
- The page stage keeps working when macOS reports its window as covered. Before, WebKit hid the page and sometimes lost pointer moves.
- `app_interact` waits until the page has its new window size before it moves the pointer. Before, a hover straight after a size change often showed the wrong place.
- A documentation heading named Search, Results or Content no longer shares its id with a part of the page.
- `app_capture` takes `sizes`, such as `1440x900` and `390x844`, and puts the same place at each size on one picture.
- Brand characters. Save a figure's look and pictures once with `brand_character_save`, and name it in `forge_image_generate` to keep it the same in every scene. The chosen logo of its product goes along.
- A new site writes its scroll and pointer values to the page only if a style reads them, and only when they change. Before, scrolling a page with many theme values could fall to 17 frames a second.
- Three design lessons: keep the page root quiet, carry a photograph's material to the edges, and audit every theme.
- A new site's documentation names every faulty page, link and missing file in one message. Before, it stopped at the first one.
- Three design lessons: bring answers forward without hiding the rest, let links place the 3D objects, and ask about the job before listing products.
- `forge_asset_compare` says where two versions of a picture differ, in percent, to place buttons, labels or a mask there.
- The search box in a new site's documentation keeps its visible label on phones.
- Three design lessons: heat only the chosen part, pair each hotspot with a list, and check that a command does what it says.
- `app_diagnostics` lists `cut_by_first_screen`: headings, buttons and fields that the bottom of the first screen cuts in two.
- `app_diagnostics` lists `cut_off_words`: text that runs under the edge of the page or of a box, where nobody can scroll to it.
- `app_accessibility` checks only the dialog when a modal dialog is open. Before, it reported the dimmed page behind it.
- Hover in `app_interact` reaches the page without a click first, so lamps, menus and tooltips that follow the pointer can be seen. Before, the page received nothing.
- Three design lessons: give the pointer a job, let an empty place show what is missing, and let visitors see their own data.
- `forge_asset_export` can keep one part of a picture (`crop`), so versions of one scene line up on a page.
- Three design lessons: let the first picture be the tool, make the empty scene before its moving part, and run every example in the documentation.
- `app_diagnostics` lists pictures that are drawn out of shape (`stretched_images`), with their drawn size and own size.
- `brand_board` shows a mark's partner for the other background. Before, it drew a dark mark on the dark panel, where nobody could see it.
- In a new site's documentation, pictures keep their shape and the copy button never covers code.
- Four design lessons: show one thing in several materials, let a library draw its own catalogue, keep buttons out of scrolling code, and keep pictures in shape.
- `app_accessibility` can try each choice on a page, such as every theme of a theme switch, and report on each one (`each`).
- Three design lessons: check every theme, let the page wear the product, and size a side picture from the words beside it.
- `app_accessibility` measures words that are in view where they are, and leaves the page at the same scroll position. Before, it scrolled to them, which faded words in a pinned scene and reported a false failure.
- `app_interact` can press a key on a `selector`, and sliders, choices, checkboxes, buttons and links react as they do in a browser. Before, the key was sent but nothing moved.
- `app_diagnostics` and `app_accessibility` read the page again when it reloads itself. Before, they failed.
- Three design lessons: compare one picture in two states, say when a promise doesn't hold, and take screenshots with sample data.
- `app_capture`, `app_interact`, `app_diagnostics` and `app_accessibility` stay on the page that is open when you leave out `page`. Before, they went back to the front page.
- Links that stand alone in a list or table of a new site's documentation are 44 pixels high.
- `app_accessibility` reads the color of a section that is painted by a `::before` or `::after` layer. Before, it compared the text with the page behind it.
- The 3D starter draws the scene in the right place with reduced motion. Before, it stayed one scroll step behind.
- `app_capture` and `app_interact` always give the page its `wait`. Before, they skipped it unless the page scrolled or reloaded.
- `app_accessibility` tries each hover style, and lists labels that become hard to read under the pointer.
- A new site names only its own product's repository as a source, and asks for a check at 1024 by 768.
- `app_capture` looks again when the page reloads itself during a capture. Before, it failed after about 20 seconds.
- `app_interact` can drag from one element or point to another.
- `forge_asset_export` can cut the subject from a flat green background (`cut_out`), for PNG and AVIF.
- `app_accessibility` reports motion that lasts over five seconds on a page with no pause button (WCAG 2.2.2), and canvases that move by themselves.
- **Brand in new sites:** `site_create` starts a site with the brand's own logo for that product. If the brand has none, `SITE.md` says so. Documentation pages can link to files in `public/`.
- **Site from repositories:** `repo_brief` reads cloned repositories and returns what a website can say about them, with the file and line of each statement. `site_create` makes a local website with the design system's values, a scroll engine and an optional WebGPU stage.
- **Tools that see:** `app_capture` returns pictures of the running page at any size, scroll position or moment. `app_interact` clicks, hovers, types and presses keys. `app_diagnostics` reports errors, frame rate and weight. MCP clients receive real images.
- **Pictures in Asset Forge:** `forge_image_generate` makes pictures with Astra or Nano Banana through the installed Codex and Antigravity tools. Refine a picture, export it as PNG, JPEG or AVIF, and attach it to a design system.
- **Brand area:** keep product marks, wordmarks, lockups and app icons with the design system. `brand_board` shows them at each size on light and dark, and `brand_export` writes SVG, PNG, favicon and macOS icon files.
- **Design knowledge base:** lessons about what works, what fails and how to build it, for web, desktop, mobile, brand, images, motion and 3D. Search with `knowledge_search`, and add with `knowledge_save`.
- **Accessibility audit:** `app_accessibility` checks the running page against WCAG 2.2 AA and AAA. It measures text over a picture from the picture's own pixels.
- **Reduced motion:** the page tools take `motion=reduced`, which shows the page to a visitor who asked for less motion.
- **Documentation in new sites:** `site_create` adds Markdown pages with navigation, search, copy buttons, and installation commands for each system.
- **Design trials:** `trial_suggest` offers combinations of layout, medium, motion, type, palette and interaction that were not tried yet. `trial_save` records whether each one was good, neutral or bad. The Knowledge screen shows them.
- **Move to an item:** `studio_navigate` opens the Brand and Knowledge screens, and one asset, mark or lesson.

### Changed
- **Shared Ferro top bar:** the window header now matches FerroCapture and the other Ferro apps. It is 50 points high, with the window buttons centered in it, the app icon and wordmark, the tabs in the middle of the window, and a gear for Settings. A narrow window shortens the project and design system names before it drops the wordmark.

### Fixed
- The accessibility check no longer asks for a pause button on a picture that comes to rest within five seconds.
- `app_capture`, `app_diagnostics` and `app_accessibility` keep the size of the open page when no size is given, and the two reports say which size they measured. Before, they went back to 1440 by 900 without a word.
- `app_accessibility` measures every one of several alike links over a picture, and reports the worst. Before, it measured only the first.
- The App Designer toolbar keeps its words whole in the smallest window. The repository's name is shortened in the middle instead.
- `app_accessibility` brings words out from under a fixed bar before it measures them, so the bar no longer counts as their background.
- New sites give links to pages with short names a full 44 pixel target.
- `export_bundle` and `ds-export` now use the selected design system in all twelve formats. For a saved system, read the file from `content` in the JSON result. Template-only calls still return raw text.
- `app_capture` waits until the page has drawn enough frames after a scroll, and warns when it has not.
- A tool refuses an option it does not know and names the right ones. Before, it ignored the option.
- Reloading a page for a picture no longer shows old images or scripts.
- New sites turn transitions off for reduced motion. The earlier setting could leave black text on a black page in Chrome.

## [0.3.0] — 2026-12-31

### Added
- **101 assistant tools:** the assistant, CLI and MCP server can now do what the studio's buttons do in Projects, Design System, App Designer, Asset Forge, routing, connectors, storage and the wizard. The catalog has 147 tools.
- **Assistant tool loop:** the in-app assistant runs tools, reads the results and continues. Changes wait for approval in the chat unless auto-apply is on.
- **Live app connection:** CLI and MCP calls act on the open app, and fall back to saved data when it is closed.
- **Apply staged patches:** Apply to Clone, or `repo_patch_apply`, writes a staged patch to the local clone. It refuses when the file has changed.
- **MCP event stream:** a docked panel shows what CLI and MCP clients do, with a switch that pauses their writes.
- **Saved assistant conversations:** threads are kept per project or globally, and past turns go to the model.
- **Assistant access modes:** Unrestricted (default), Workspace and Read-Only.
- **Movable panels:** dock the assistant at the bottom, left or right, pin it open, and resize panels with splitters.
- **Connector registry:** 12 built-in services, custom services through Add Service, several accounts per service, and a Mobbin browser. Built on `ferro-web` v0.1.0.
- **UI coverage test:** the suite fails when a UI action has no tool.

### Changed
- The Ferro core builds from `package.ferro` and `package.lock` instead of `workspace.ferro`.
- Updated to `ferro-theme` v0.3.1, `ferro-ui` v0.6.2 and `ferro-charts` v0.5.1.
- Design System overview actions moved into one Actions menu.
- `release_cut` and other outward-facing or destructive tools need `confirm=true` from CLI and MCP callers.
- `assistant_config_set` no longer changes the access mode or auto-apply.

### Fixed
- Open Sync PR in Patch Drift and Auto-Fix sends the patch shown, not the standard token export.
- Heal All Drift stages its patches, and staged patches survive a reload.
- Staged diffs are complete and work with `git apply`.
- Tools reject an unknown design system instead of using Ferro Core.
- `storage_sync`, `connector_connect`, `assistant_ask` and the wizard tools do the work they report.
- Asset Forge answers questions instead of generating an asset for every message.
- Action menus keep their border and arrow, and status badges no longer wrap or shorten in narrow panels.
- Data folders reached through a symlink no longer fail with "Path escapes allowed root directory".

## [0.2.0] — 2026-12-30

### Changed
- **Unified onto Standalone `Helms-AI/ferro-theme` `v0.2.0` (`@ferro/theme@2`):** Added `../ferro-theme/src/theme` to `workspace.ferro` and deleted all duplicated `Rgb`, hex encoding, sRGB linearization, WCAG 2.1 luminance/contrast math, `ThemePalette`, and hardcoded palette hex strings from `src/design_system.ferro`.
- **Direct Layer-0 Delegation:** Delegated theme resolution (`resolve_theme_by_id`, `list_official_theme_ids`), WCAG 2.1 AA/AAA compliance (`wcag_luminance`, `wcag_contrast_x100`, `run_theme_tck`, `run_theme_tck_aaa`), W3C DTCG JSON export (`export_theme_dtcg_json`), and CSS custom property emission (`emit_theme_css_vars`) directly to `Helms-AI/ferro-theme`.
- **7 Brand-Neutral Official Themes:** Replaced the org-branded built-in preset with the 7 brand-neutral themes from `ferro-theme` (`ferro`, `ferro-light`, `obsidian`, `paper`, `cobalt`, `cobalt-light`, `high-contrast`) across the pure-Ferro core and native SwiftUI studio.
- **CI, Atomic Guard & Rulebook Sync:** Upgraded `.github/workflows/ferro.yml` to `Helms-AI/ferro-workflows@v1.2.0` (`ferro-version: "0.3.0"`, `deps: "Helms-AI/ferro-theme@v0.2.0"`, `atomic-guard: true`, `architect-version: "0.5.0"`) and synced `.rules/` from `Helms-AI/ferro-rulebook-hub` (picking up locked `cli-domains-and-no-scripts.md` and `atomic-ui-architecture.md`).

## [0.1.0] - 2026-12-29

### Added
- **Phase 1 — Bootstrap & Specs:** `Helms-AI/ferro-designer` repository, GitFlow (`main` + `develop`), Rulebook (`ferro-hub`), pinned `Helms-AI/ferro` `v0.2.0` CI, Day-0 pure-Ferro core, TDD suite, and complete `docs/` specifications.
- **Phase 2 — Branding:** Locked app icon **Concept A — Bezier** (`branding/ferro-designer-icon-1024.png`, `branding/ferro-designer-icon-512.png`, `branding/AppIcon.icns`), tray glyphs, and dark/light wordmarks.
- **Phase 3 — Visual UI Mockups:** 6 Nano Banana concept mockups (`mockups/concepts/01..06-*.png`) and `docs/MOCKUPS.md`.
- **Phase 4 — Clickable Interactive Mockup:** Self-contained `mockups/index.html` covering all 9 surfaces, 6 official `@ferro/theme@1` palettes, real provider SVG icons, Claude-modeled 5-section design systems, GitHub Project repo linking, Workshop-style global bottom AI assistant dock, and 4-stage progressive live-streaming Asset Forge (`docs/ASSET_FORGE.md`, `docs/GEN_UI.md`, `docs/PROJECTS_AND_GITHUB.md`).
- **Phase 5 — Pure-Ferro MVU Core, 7 Contracts & TCKs:** Zero-vtable, zero-`unsafe` `ferro-designer-core` (`88 KB`, 3-target checked & LLVM IR emitted), FIPS 180-4 SHA-256 lock manifests, zero-`libm` WCAG 2.1 AA/AAA checks, all 7 contract TCKs (`22/22` checks passing), fail-closed `ProcessPolicy`, undo/redo MVU state, and `stdio` NDJSON loop.
- **Phase 6 — Native macOS SwiftUI 6 Studio & Universal Plugin:** `FerroDesigner.app` with native `SceneKit` live 3D Asset Forge (`PBR`/`Wireframe`/`Clay`/`Normals`/`Split 2D/3D` wipe, `Turntable`, `v1`–`v4` filmstrip), Claude 5-section Design System studio, full-width `WKWebView` App Designer, Projects/GitHub sync, Connectors (RFC 7636 PKCE + Keychain), 9 Storage Providers, global bottom AI dock (`harness-detection` alphabetical providers, latest models first), 1:1 `ferro-designer` CLI == stdio MCP server (`11` tools), Universal Plugin (`plugin/`, 5 manifests), and `scripts/bundle-macos.sh`.
- **Phase 7 — Cross-Platform Parity Hosts:** Windows WinUI 3 (`hosts/windows-winui3/`) and Linux GTK4/Wayland (`hosts/linux-gtk4-wayland/`) parity hosts with 8 platform-appropriate storage backends (`icloud` omitted outside macOS), PKCE `S256`, secret redaction, dead-letter retry queues, and headless Linux unit tests.
