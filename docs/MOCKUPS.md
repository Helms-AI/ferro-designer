# Ferro Designer — Visual UI Mockups & Interactive Prototype Plan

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
- **9 interactive surfaces (`1`–`9` shortcuts):**
  1. `projects` (default) — Direct GitHub auth, orgs/repos, permission-aware `+ Create Repo`, active Design System banner, and multi-repo **`Sync Design to Repos`** PR flow.
  2. `new-system` (`+ New System`) — Pick an existing `.ferro-ds/` from any Storage provider, import from Claude Design (`Fork` / `Linked Base`), Figma/Mobbin, or start blank.
  3. `design-system` — Cross-platform Design System Studio with OKLCH ramps, computed WCAG contrast, and export target checklist (`Ferro UI`, `SwiftUI`, `WinUI 3`, `GTK4`, `React`, `iOS / Android`).
  4. `app-designer` — Cross-platform App Designer with authentic target chrome (`macOS · SwiftUI`, `Windows · WinUI 3`, `Linux · GTK4`, `Web · React`, `iOS / Android`), passive context-sensitive inspector controls (zero "Gen UI" chrome callouts), `Design Eye` proposal card, and **`Auto-Parallel` / `Director`** composer switch.
  5. `asset-forge` — Interactive draggable 3D forged-titanium cube `<canvas>` + PBR sliders + 2D Nano Banana mode.
  6. `decks-brand` — Live-token 4-slide brand deck.
  7. `router-connectors` — Real brand icons for all 5 AI harnesses & 4 OAuth connectors (`GitHub`, `Claude Design`, `Figma`, `Mobbin`).
  8. `storage` — All 9 `@ferro/storage@1` providers with real brand SVG icons and clean vertical card hierarchy.
  9. `cli-mcp` — Universal Plugin discovery (`help --llms`, `help --json`), safety gates, and audit log.
- **Live 6-theme hot-swapper:** `ferro`, `ferro-light`, `obsidian`, `paper`, `helms`, and `high-contrast` (`@ferro/theme@1`).
- **Query parameters:** `?screen=<slug>&theme=<theme-id>&embed=1`.
