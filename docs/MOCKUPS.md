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

Once Phase 3 visual concepts are approved:
- Author a self-contained `mockups/index.html` covering every surface (plus Decks & Brand Artifacts and CLI/MCP Audit settings).
- Support live hot-swapping across all 6 official `@ferro/theme@1` palettes (`ferro`, `ferro-light`, `obsidian`, `paper`, `helms`, `high-contrast`).
- Verify zero `UiAuditVisitor` Anti-AI-Slop violations (badge cap, single primary CTA per surface, persistent labels, `< 40` char placeholders, zero overlapping overlays, honest lock states, WCAG 2.1 AA contrast).
