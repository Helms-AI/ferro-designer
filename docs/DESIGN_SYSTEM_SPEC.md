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
- **`linked_base`:** Preserves upstream `origin` metadata. `ds_upstream_check` compares the system with a newer copy of its source, given by path, and `ds_upstream_apply` merges the changes. A value changed locally is kept unless you choose the upstream one.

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
1. **Export Packs** generated inside Ferro Designer, or with `export_bundle` (CLI: `ferro-designer ds-export`).
2. **Pull requests.** `project_sync_design` and `project_sync_components` open a pull request in a linked repository, each after a confirmation (see `PROJECTS_AND_GITHUB.md`). A command that pulls a design system from a storage provider is not built.
3. **Live MCP Queries:** Coding agents call `ds_get` for the tokens and components, `repo_design_context` for what applies to one repository, `audit_repo` to check a repository against the system, and `forge_object_3d` for a 3D asset.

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

## 8. Component Definitions

A component starts as a contract: name, tier, role and states. With a definition it also has a body that can be shown and placed in a page.

### What a definition holds

| Part | Content |
| :--- | :--- |
| `markup` | An HTML fragment with one root element. `{{name}}` marks a property. |
| `styles` | CSS for that markup. |
| `properties` | The names the markup uses, each with an example text for previews. |

The definition belongs to no application stack. An application's own code, in whatever framework it uses, is written from it.

`ds_upsert_component` (CLI: `ferro-designer ds upsert-component`) saves a definition with `markup`, `styles` and `properties`. An edit that names one part keeps the others. The tier is `atom`, `molecule`, `organism`, `template` or `page`.

### Rules a definition must meet

The tool refuses a definition that breaks a rule, lists every fault, and saves nothing.

1. **One root with the root class.** The root class is `fd-` plus the component's name in kebab-case: `PricingCard` gives `fd-pricing-card`. Every element is closed.
2. **Styles stay inside the component.** Every selector starts with the root class: `.fd-pricing-card`, `.fd-pricing-card:hover`, `.fd-pricing-card .title`, `.fd-pricing-card__title` or `.fd-pricing-card--featured`. `@media`, `@supports`, `@container` and `@layer` are allowed. An animation's name starts with `fd-pricing-card-`.
3. **Colours come from the design system.** No hex value, colour function or named colour. `var(--color-accent)` and `color-mix()` over tokens are allowed. `var()` names a custom property the system defines, or one of the component's own that starts with `--fd-pricing-card-`.
4. **A component cannot run code or load files.** No `<script>`, `<style>`, `<iframe>` or similar element, no event handlers, no `style` attributes, no `javascript:` links, no `@import`, no `url()`.
5. **Properties match the markup.** Each `{{name}}` is listed, and each listed property is used.

Rule 3 is why a component follows the system: change a token and every component that uses it changes with it, in both colour modes.

### What reads a definition

- `ComponentRendering.html(of:values:)` fills the properties. A value is text: it cannot add markup or an attribute.
- `ComponentRendering.stylesheet(for:)` gives the styles of all components of a system as one stylesheet.
