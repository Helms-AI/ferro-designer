# Adaptive UI Specification (`@ferro/gen-ui@1`)

> **Design, not built.** This document is a design for adaptive widgets. The app has none of the widgets and none of the `gen_ui_*` tools it names. What exists is the `widget-catalog` export, which lists a design system's components (see `DESIGN_SYSTEM_SPEC.md`). For what the app does, read the [README](../README.md).

> [!IMPORTANT]
> **UX Principle — Passive & Transparent by Default:** Adaptive/generative UI MUST **never** be called out as a "Gen UI" tab, badge, tuner title, or raw JSON dump in default user chrome. Controls appear silently and contextually based on what the user selects (`Typography & Spacing`, `3D Seam & Lighting`, `Quick Mood Directions`), while `@ferro/gen-ui@1` operates strictly under the hood as an internal pluggable contract and optional developer export.

Ferro Designer leverages adaptive UI across **three transparent layers**.

## 1. Pillar 1 — In-Studio Gen UI (`studio_console`)

Instead of constraining every design iteration to static sidebar inspectors, Ferro Designer spawns **bespoke, single-purpose interactive widgets** directly inside the Inspector, Composer, or Prototype Canvas—always hydrated with the active `@ferro/theme@1` tokens and gated by `UiAuditVisitor` before mounting:

- **Generative Tweak Consoles:** Prompts like *"Tune type ratio and elevation for a denser pro workbench"* spawn a live interactive control widget (modular type-ratio scrubber `1.125–1.414`, OKLCH accent chroma, spacing density, corner radius) that previews mutations on the Canvas in real time and commits strictly via a reviewable **`FERRO_PROPOSAL`**.
- **Interactive Brief & Mood Pickers:** Broad prompts render compact clickable direction cards (density, accent temperature, 2D vs. 3D hero style, layout rhythm) instead of long text questionnaires.
- **Token Blast-Radius & Accessibility Simulator:** Editing a semantic token spawns an impact matrix listing every affected Atomic component, live WCAG AA/AAA contrast ratios, and color-vision deficiency previews.
- **Responsive & State Comparators:** Continuous width scrubbers (`360px -> 1440px`) and A/B swipe comparisons expose narrow-rail clipping before export.

## 2. Pillar 2 — Agent-Facing Gen UI (`mcp_app_widget`)

The Universal Plugin (`ferro-designer@helms-ai`, `1:1 CLI == stdio MCP`) exposes interactive **SEP-1865 MCP App** widgets inside Antigravity, Claude Code, Codex, and Cursor:

| MCP Tool | Interactive Widget Rendered | Primary Action |
| :--- | :--- | :--- |
| **`ds_tokens_get`** | `TokenSwatchPicker` — clickable OKLCH ramps & live contrast matrix | Copy `ferro-ui` / Tailwind / SwiftUI token snippet |
| **`gate_design_eye`** / **`gate_audit_static`** | `AuditDiffCard` — interactive Before/After preview + contrast delta | 1-click `Apply Fix` (`FERRO_PROPOSAL`) |
| **`forge_object_3d`** | `Orbit3DPreview` — live orbitable `.glb` / Three.js preview + PBR telemetry | Pull asset into target repo |
| **`connector_browse`** | `ConnectorSystemPicker` — Claude Design / Figma / Mobbin visual picker | Import base as `fork` or `linked_base` |

## 3. Pillar 3 — Exportable Safe Gen UI Catalog (`catalog_export`)

Every `.ferro-ds/` bundle can export a **Constrained Gen UI Catalog (`gen-ui-catalog.json`)** via `@ferro/design-exporter@1` (`target: gen-ui-catalog`) so consuming Ferro and web/mobile products can ship **on-brand, non-slop AI widgets**:

- **Approved Primitive Allowlist:** Only vetted Atomic primitives with strict typed prop schemas may be composed.
- **Token-Only Styling Contract:** References semantic tokens (`--canvas`, `--surface`, `--accent`, `--text-primary`) exclusively — zero hardcoded dark/light colors and zero arbitrary CSS escapes.
- **Placement & Budget Rules:**
  - **Flush Inline Chat Embed (`<= 450px` tall, `360px` mobile-safe):** Zero outer card box, at most 1 compact control row, zero nested scroll boxes.
  - **Side-Pane Artifact (`> 450px` tall):** Full multi-tab or interactive workspace surface.
  - **Hard Floor:** `>= 12px` text minimum, `<= 2` badges per row, `<= 1` solid primary CTA per widget.
- **Canvas Preview Modes:** Prototype Canvas adds **`Chat Inline (360px)`** and **`Side Pane`** breakpoints alongside `Desktop`, `Split`, and `Mobile`.

## 4. 1:1 CLI == stdio MCP Surface

| Tool | Side Effects | Description |
| :--- | :--- | :--- |
| `gen_ui_spawn_console` | `ui_overlay` | Spawn a live token-bound Generative Tweak Console in the studio |
| `gen_ui_preview_widget` | `read_only` | Render a Gen UI widget inside `360px` inline or side-pane bounds |
| `gen_ui_export_catalog` | `local_write` | Compile & export `gen-ui-catalog.json` for a `.ferro-ds/` bundle |
| `gen_ui_audit_widget` | `read_only` | Validate a widget against `UiAuditVisitor`, WCAG AA, and `<= 450px` inline rules |
