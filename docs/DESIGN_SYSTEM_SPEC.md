# Design System Bundle (`.ferro-ds/`) & Exporter Specification

## 1. Canonical `.ferro-ds/` Layout

Every Ferro Design System is stored as a human-readable, Git-diffable, portable folder secured by FIPS 180-4 SHA-256 content receipts:

```text
<design-system-slug>.ferro-ds/
├── design-system.json          # schema_version: 1, id, name, SemVer, default_theme, targets[], optional origin
├── tokens.dtcg.json            # W3C Design Tokens Community Group canonical source
├── themes/
│   ├── dark.ferro              # Compiled @ferro/theme@1 provider (WCAG AA checked)
│   ├── light.ferro
│   └── high-contrast.ferro
├── components/
│   ├── atoms/                  # Button, Badge, Input, Switch, Icon...
│   ├── molecules/              # FormField, SearchBar, MetricCard, ProvenanceRow...
│   ├── organisms/              # NavRail, ComparisonGrid, TokenEditor, AssetCard...
│   └── templates/              # WorkbenchShell, SplitInspector, DeckSlide...
├── prototypes/
│   └── flows.json              # Multi-screen graphs, pin comments, tweak presets
├── decks/                      # Brand guidelines & presentation definitions
├── assets/
│   ├── 2d/                     # Mockups, illustrations, textures + .meta.json provenance
│   └── 3d/                     # .glb, .usdz, Three.js/WebGPU modules + .meta.json provenance
└── receipts/
    └── lock.sha256             # Content digest manifest for integrity & sync conflict detection
```

## 2. `design-system.json` Schema (`schema_version: 1`)

```json
{
  "schema_version": 1,
  "id": "acme-product",
  "name": "Acme Product System",
  "version": "1.0.0",
  "default_theme": "dark",
  "targets": ["ferro-ui", "tailwind-v4", "react-ts", "swiftui"],
  "origin": {
    "connector": "claude-design",
    "source_id": "ds_01J...",
    "source_name": "Acme Product System",
    "synced_at": "2026-12-29T15:45:00Z",
    "inheritance_mode": "linked_base"
  }
}
```

### Base Inheritance Modes (`origin.inheritance_mode`)
- **`fork`:** Copies tokens, typography, color ramps, component specs, and guardrails into a fully independent `.ferro-ds/` bundle with no upstream diff tracking.
- **`linked_base`:** Preserves upstream `origin` metadata so `connector_sync_diff` / `ds_diff` can preview upstream changes and perform an opt-in rebase without clobbering local Ferro overrides.

## 3. Four New Design System Starting Points

1. **Import from Claude Design (Base Seeding):** Sign in with Claude OAuth inside Ferro Designer, browse and select an existing Claude Design system, choose `fork` or `linked_base`, and seed a new `.ferro-ds/`. Falls back to local Claude CLI `/design-sync` or export bundle import when OAuth API access is restricted.
2. **Import from 3rd-Party OAuth Connector:** Pull Figma Variables/Styles/frames or Mobbin collections/moodboards.
3. **Read-Only Repo / URL / Screenshot Ingest:** Scan an existing local Git repository (read-only), screenshot, live URL, brand PDF, or natural-language brief.
4. **Blank Ferro Foundation:** Clean WCAG 2.1 AA `@ferro/theme@1` starter scaffold.

## 4. Claude-Modeled 5-Section Design System Structure

Every managed `.ferro-ds/` artifact follows the **Claude Design System** anatomy as a single editable source of truth:

1. **Principles & Brand Guidelines:** Line-by-line editable guardrails (concise rules AI harnesses enforce on every output), voice & tone, creative direction, and dark/light wordmark lockups.
2. **Tokens (3-Tier Hierarchy):**
   - **Primitive Tokens:** Raw values (OKLCH/HEX color ramps, raw pixel scales).
   - **Semantic Tokens:** Purpose-driven aliases (`--color-accent`, `--surface`, `--text-primary`, `--border-subtle`).
   - **Component Tokens:** Element-specific bindings (`--button-bg`, `--input-border`, `--card-radius`).
3. **Typography & Scales:** Font families (`Syne`, native OS UI sans, `IBM Plex Mono`) mapped to semantic roles (`Display`, `Heading 1`, `Heading 2`, `Body`, `Caption`, `Code`) with exact size, weight, and line-height.
4. **Components & Variants:** Foundational UI (`Button`, `Input`, `Toggle`, `Status Line`) and composed patterns (`MetricCard`, `Modal`, `Table`, `Nav Bar`) with interactive states (`default`, `hover`, `focus`, `disabled`, `error`), responsive collapse thresholds (`< 260px` / `< 360px`), and accessibility role contracts.
5. **Sync & Export:** Origin metadata (`fork` or `linked_base`), cross-platform export targets, and linked Project repositories.

## 5. Target Exporters (`@ferro/design-exporter@1`)

| Target ID | Output Artifacts |
| :--- | :--- |
| **`ferro-ui`** | Pure-Ferro `@ferro/theme@1` theme files + Atomic `UiNode` scaffolds |
| **`dtcg-json`** | Canonical W3C Design Tokens Community Group JSON |
| **`tailwind-v4`** | Tailwind v4 `@theme` CSS + custom properties |
| **`react-ts`** | Strict TypeScript Atomic primitives bound to CSS custom properties |
| **`swiftui`** | `DesignTokens.swift` + SwiftUI color/type/spacing extensions |
| **`three-3d`** | `.glb` / `.usdz` + Three.js / WebGPU scene module & light rig metadata |
| **`html-pdf`** | Standalone HTML bundles and print-ready PDF brand books / decks |
| **`gen-ui-catalog`** | Constrained `gen-ui-catalog.json` schema for safe, token-only AI widgets (`<= 450px` inline & side-pane) |

## 6. Cross-Repo Product Consumption

Consuming products (`ferro-capture`, `ferro-desktop`, `ferro-ui`, or external apps) never receive unasked writes:
1. **Export Packs** generated inside Ferro Designer.
2. **Explicit Consumer Pull:** `ferro-designer pull --from <storage-backend> --system <id>@<semver> --target <format>` verifies `lock.sha256` before writing locally.
3. **Live MCP Queries:** Coding agents call `ds_get_tokens`, `ds_get_component`, `ds_audit_screen`, `forge_mockup_2d`, and `forge_object_3d`.

## 7. DESIGN.md Files

A DESIGN.md file describes a design in one text file: tokens in the front matter between two `---` lines, prose below. Ferro Designer reads the format that [getdesign.md](https://getdesign.md) publishes.

### What applying a file does

`design_md_apply` (CLI: `ferro-designer design-md apply`) maps the file's roles onto the token values of one design system. `design_md_plan` shows the same changes and saves nothing.

| Layer | From the file | Sets in the design system |
| :--- | :--- | :--- |
| `colors` | `colors:` roles such as `primary`, `canvas`, `ink`, `hairline` | `color.accent`, `color.canvas`, `color.text.primary`, `color.border` and the other semantic colours |
| `typography` | `typography:` styles | `font.display`, `font.sans`, `font.mono` and the type scale |
| `shape` | `rounded:` and `spacing:` | `radius.*` by name, `space.1` to `space.8` by step |
| `guidance` | the Do's and Don'ts section | the system's principles |

Colours, type and shape apply unless `layers` says otherwise. Four rules decide the result:

1. **A file describes one side.** A light file sets the light values. The dark values are worked out from the file's primary and canvas colours, and the plan marks them `derived`. A dark file works the other way round.
2. **Basic colours are created, further colours are not.** Canvas, surface, elevated, border, primary and secondary text, accent and on-accent are added when the system lacks them. Other tokens, such as `color.text.tertiary`, are set only where the system already has them.
3. **Component tokens keep their link.** A component token that had the value of a changed token now points at that token.
4. **Nothing is guessed silently.** The plan lists each change with its old value and the role it came from, the roles that found no place, and any text colour below the system's contrast floor.

The system records the file under its references. One undo step takes an applied file back.

### Where a file comes from

- `name`: a design from the public library. `design_md_library` lists the names. The list and the files need no account. A file is used only when it comes from the library's own host over HTTPS and matches the checksum the list gives. CLI and MCP callers need the connector network switch for this.
- `path`: a file on this Mac.
- `content`: the text itself.

### Limits

- Files without front matter are refused. Eight of the 135 library files use that older prose-only form.
- A file names its fonts but does not ship them. A page shows a font only if the page loads it.
