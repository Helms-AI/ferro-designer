# Design System Bundle (`.ferro-ds/`) & Exporter Specification

## 1. The `.ferro-ds` Bundle

The app saves each design system as a folder of readable files in its data folder:

```text
<id>.ferro-ds/
├── design-system.json     # the whole design system
├── tokens.dtcg.json       # the tokens in the W3C Design Tokens format, by tier
├── themes/
│   └── <palette>.ferro    # the tokens as a Ferro UI theme, named after the default palette
├── assets/                # images added to the system or promoted from Asset Forge
└── receipts/
    └── lock.sha256        # the SHA-256 digest of the design system
```

- **A release adds three files.** `release_cut` also writes `tokens.dtcg-2025.json`, `llms.txt` and `DESIGN_AGENT.md` into the bundle.
- **The digest is checked on load.** The app does not load a saved bundle whose content does not match `receipts/lock.sha256`. `ds_import` reads a bundle folder without this check.
- **An asset is at most 15 MB.**
- **Not built:** separate files for components, prototypes and decks, and a provenance file beside each asset. Components and every other part of the system are inside `design-system.json`.

## 2. `design-system.json`

The file holds everything the Design System screen shows. Its keys are written in camel case.

```json
{
  "schemaVersion": 1,
  "id": "acme-product",
  "name": "Acme Product System",
  "version": "1.0.0",
  "defaultTheme": "ferro",
  "exportTargets": ["ferro-ui", "dtcg-json", "tailwind-v4", "react-ts", "swiftui"],
  "tokens": [
    { "tier": "primitive", "name": "palette.steel.950", "dtcgType": "color", "value": "#0b0d12" }
  ],
  "origin": {
    "connector": "claude-design",
    "sourceId": "acme-product",
    "sourceName": "Acme Product System",
    "syncedAt": "2026-12-29T15:45:00Z",
    "inheritanceMode": "linked_base"
  }
}
```

| Keys | Content |
| :--- | :--- |
| `schemaVersion`, `id`, `name`, `version` | What the system is. A release raises `version` |
| `defaultTheme` | The built-in palette the system started from, such as `ferro` or `paper` |
| `tokens` | Every token, with its tier: `primitive`, `semantic` or `component` |
| `lightTokenOverrides`, `darkTokenOverrides`, `highContrastTokenOverrides` | The values that differ in one colour mode |
| `fontFamilies`, `typeScale` | The fonts and the type styles |
| `components` | Each component's contract and, when it has one, its definition (section 8) |
| `principles`, `voiceGuidelines`, `guardrails`, `microcopyRules` | The system's rules |
| `layoutGrid`, `densityProfile`, `surfaceElevation`, `zIndexLayers`, `interactionStates`, `motionStudio`, `iconography`, `dataViz` | One key for each further section of the screen |
| `assets`, `references` | The files in `assets/`, and the references attached to the system |
| `exportTargets` | The export targets the system offers |
| `origin` | Only on an imported system: where it came from |

### Inheritance modes (`origin.inheritanceMode`)

An import records `fork` or `linked_base`. Both keep the `origin`.

- **`linked_base`** adds **Check Upstream Drift…** to the Design System screen's menu.
- **`fork`** does not.
- The tools do not ask for the mode. `ds_upstream_check` compares any system with a newer copy of its source, given by path, and `ds_upstream_apply` merges the changes. A value changed locally is kept unless you choose the upstream one.
- The app does not fetch a newer copy itself.

## 3. Where a Design System Comes From

| Start | How |
| :--- | :--- |
| **A new system** | `ds_create`. It starts from a built-in palette and a small set of tokens, type styles and components |
| **A Claude Design export** | **Import from Claude Design**. The app finds exports on this Mac: Claude plugins, `DESIGN.md` files in linked repositories and zip files in `~/Downloads`. You can also choose a file or paste the text. `ds_import_sources` lists what it finds and `ds_import` brings one in |
| **A `.ferro-ds` bundle** | `ds_import` with its `path` |
| **A DESIGN.md file** | `design_md_apply` (section 7) |
| **A repository's styles** | `ds_adopt_from_repo` reads the colours, scales and fonts of a cloned repository |
| **Three directions to choose from** | **Explore Directions…** asks a model for three directions (`ds_directions_explore`, `ds_directions_apply`) |

**Not built:** reading a design system from Claude Design online, and import from Figma or Mobbin. For a system that exists only on `claude.ai/design`, export it as a zip file first. A screenshot gives its main colours (`design_extract_reference_dna`), not a system.

## 4. The Sections of a Design System

The Design System screen has 17 sections. Each edits one part of `design-system.json`:

Overview, Colors & Tokens, Typography, Spacing, Corner Radius, Surfaces & Elevation, Motion, Components, Assets, Files, Layout & Density, Interaction States, Guardrails & A11y, Iconography, DataViz & Colorblind, Microcopy & Voice, and Page Patterns.

- **Tokens have three tiers.** A primitive token is a raw value, such as a step of a colour ramp. A semantic token names a purpose, such as `color.accent`. A component token belongs to one element, such as `button.primary.bg`, and can point at another token.
- **Contrast is checked.** `ds_contrast_audit` checks the text and background pairs of a system against its WCAG and APCA limits, and `ds_contrast_autofix` adjusts the text colours that fail.
- **A component has a contract and can have a definition.** The contract is its name, tier, role and states. The definition is its markup and styles (section 8).

## 5. Export Targets

`export_bundle` (CLI: `ferro-designer ds-export`) returns the content of one file for a target. The export on the Design System screen saves it as a file.

| Target ID | What the file is |
| :--- | :--- |
| **`ferro-ui`** | The tokens as a Ferro UI theme, in Ferro source |
| **`dtcg-json`** | The tokens in the W3C Design Tokens format |
| **`dtcg-2025`** | The tokens in the 2025.10 edition of that format |
| **`web-css`** | A stylesheet with the tokens as CSS custom properties |
| **`tailwind-v4`** | A Tailwind v4 `@theme` block with the tokens as custom properties |
| **`react-ts`** | A `:root` block with the tokens as CSS custom properties. It holds no TypeScript and no components |
| **`swiftui`** | A Swift `DesignTokens` enum with each token's value as text |
| **`llms-txt`** | `llms.txt`: the system described for a coding agent |
| **`design-agent-md`** | `DESIGN_AGENT.md`: the system's rules for a coding agent |
| **`widget-catalog`** | A JSON list of the system's components, each with the Ferro UI control it maps to |
| **`three-3d`** | A JSON file with four colours of the system. It holds no scene and no mesh |
| **`html-pdf`** | One HTML page with the system's name, version and digest. It is not a brand book, and no PDF is written |

Components as code are not an export target. `project_sync_components` writes them into a repository (see `PROJECTS_AND_GITHUB.md`).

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

`app_component_from_element` (CLI: `ferro-designer app component-from-element`) writes a definition from an element of a running page: its HTML, and the site's rules for it with every colour taken from a token. See Making a component from an element in `PROJECTS_AND_GITHUB.md`.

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
