# Ferro Designer — Visual UI Mockups & Interactive Prototype Plan

> **Design, not built.** The pictures in `mockups/concepts/` and the browser prototype `mockups/index.html` show a plan. They show more than the app has, and the app looks different in places. For what the app does, read the [README](../README.md).

## Phase 3 — Nano Banana Visual UI Concepts (`mockups/concepts/`)

Six high-fidelity visual concept mockups defining the layout, token density, hierarchy, and Anti-AI-Slop constraints before authoring the clickable browser prototype (`mockups/index.html`).

| # | File | Surface | Theme | Key Design Decisions |
| :---: | :--- | :--- | :---: | :--- |
| 01 | `mockups/concepts/01-design-system-studio.png` | Design System Studio (`studio-design-system`) | `ferro` | Native top studio tabs, `.ferro-ds/` sidebar, OKLCH ramp + Atomic showcase, DTCG token inspector, single crimson CTA `Publish v1.3` |
| 02 | `mockups/concepts/02-claude-design-import-modal.png` | New Design System & Claude Design OAuth Base Picker | `ferro` | Starting-point tabs, OAuth PKCE status row, swatch-equipped system list, `Fork` / `Linked Base` toggle, single CTA `Import as Base` |
| 03 | `mockups/concepts/03-prototype-canvas-and-director.png` | Interactive Prototype Canvas & Orchestrator | `ferro` | Flow tree, breakpoint switcher, anchored pin comment, `Design Eye` `FERRO_PROPOSAL` card, docked composer with **`Auto-Parallel` / `Director`** switch |
| 04 | `mockups/concepts/04-asset-forge-2d-3d.png` | Multi-Modal 2D/3D Asset Forge | `ferro` | `2D Mockups · Nano Banana` / `3D Objects · Astra 6.3` switch, live PBR 3D viewport + orbit gizmo + telemetry, Nano Banana filmstrip, single CTA `Insert into Canvas` |
| 05 | `mockups/concepts/05-capability-router-and-connectors.png` | Capability Router & 3rd-Party OAuth Connectors | `ferro` | 5-row specialty router table, default execution mode switch, Claude Design / Figma / Mobbin cards, truthful `macOS Keychain · Protected` row |
| 06 | `mockups/concepts/06-storage-and-light-mode.png` | Storage Providers (`@ferro/storage@1`) | `ferro-light` | Light-mode parity across all 9 backends, `lock.sha256` summary strip, token diff card, copyable `ferro-designer pull` CLI snippet |

## Phase 4 — Clickable Interactive Mockup (`mockups/index.html`)

Open [`mockups/index.html`](../mockups/index.html) directly in any modern browser (zero CDN, zero external asset dependencies):
- **Overlay Hover/Click Top-Bar Dropdowns:** `Projects ▾` (switcher, `+ New Project`, `Link GitHub Repo…`), `Design System ▾` (switcher, `+ New Design System`, `Import from Claude Design…`), and `Settings ▾` (`Router & Connectors`, `Storage`, `CLI & MCP`) — zero top-bar overflow or clipped menus.
- **9 interactive surfaces (`1`–`9` shortcuts):**
  1. `projects` (default) — Direct GitHub auth, orgs/repos, anytime **`Link GitHub Repo`** modal with **local clone destination prompt** when uncloned, `+ Create Repo`, active Design System banner, and **`Sync Design to Repos`**.
  2. `link-repo` — Link existing GitHub repo (detects local clone vs. prompts where to clone) or create new repo inside an allowed org.
  3. `new-system` — Pick an existing `.ferro-ds/` from Storage, import from Claude Design (`Fork` / `Linked Base`), Figma/Mobbin, or start blank.
  4. `design-system` — **Claude-modeled 5-section Design System** (`Principles & Brand`, 3-tier `Primitive -> Semantic -> Component` Tokens, `Typography & Scales`, `Components & Variants` with interactive states, `Sync & Export`).
  5. `app-designer` — Full-width studio displaying the active **Project's Design System** (toggleable to cross-platform App Preview across macOS, Windows, Linux, Web, and iOS/Android) with zero right-hand AI clutter.
  6. `asset-forge` — **4-Stage Progressive Live-Streaming 3D Viewer** (`Simulate Live Forge`, `PBR | Wireframe | Clay | Normals | Split 2D/3D`, draggable orbit, `Iso | Front | Top | Turntable`, live pass filmstrip `v1`–`v4`, `Profile Height`, `Chamfer`, `Seam Glow`, and `Explode Layers` parametric sliders).
- **Persistent Global Bottom AI Bar (Every Page):** docked composer + expandable conversation drawer (`Ask anything…`, upward-opening `harness-detection` model picker alphabetized by provider with latest versions first, Effort pill, `Auto-Parallel` / `Director` mode pill, `82% ctx`, and live `Preview` / `Apply` proposal cards).
  7. `decks-brand` — Live-token brand deck.
  8. `router-connectors` — Real brand icons for all 5 AI harnesses & 4 OAuth connectors (`GitHub`, `Claude Design`, `Figma`, `Mobbin`).
  9. `storage` — Clean 9-provider `@ferro/storage@1` grid with real brand SVG icons (`Sync All` + `Configure`, zero Token Diff / CLI pull clutter).
- **Live 6-theme hot-swapper:** `ferro`, `ferro-light`, `obsidian`, `paper`, `helms`, and `high-contrast` (`@ferro/theme@1`).
- **Query parameters:** `?screen=<slug>&theme=<theme-id>&embed=1`.
