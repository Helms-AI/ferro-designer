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
- **9 interactive surfaces (`1`–`9` shortcuts):** `design-system`, `claude-import`, `prototype-canvas` (with live **Gen UI Type & Contrast Tuner** + **`Auto-Parallel` / `Director`** switch + `Chat Inline (360px)` / `Side Pane` breakpoints), `asset-forge` (interactive draggable 3D cube `<canvas>` + PBR sliders + 2D Nano Banana mode), `decks-brand`, `router-connectors`, `storage`, `gen-ui` (all 3 `@ferro/gen-ui@1` pillars + live MCP App widgets + `gen-ui-catalog.json` inspector), and `cli-mcp`.
- **Live 6-theme hot-swapper:** `ferro`, `ferro-light`, `obsidian`, `paper`, `helms`, and `high-contrast` (`@ferro/theme@1`).
- **Query parameters:** `?screen=<slug>&theme=<theme-id>&embed=1`.
