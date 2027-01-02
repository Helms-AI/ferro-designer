# Portable themes in Designer

Open a design system in the macOS app. In **Overview → Themes**, choose **Create theme…**. Start with a public name, a lowercase ID such as `midnight` and a version such as `1.0.0`. Choose the variants and base palettes to include. High contrast appears when the system has high-contrast values.

The draft starts with the previewed variant. Each override applies to one variant in this draft. Clear an override to inherit the system value. Closing the sheet discards draft edits. The design system and its existing bundle format stay unchanged.

Choose **Open theme…** to replace the draft with a local `.ferro-theme.json` file. An imported draft keeps its own bases and aliases. Empty fields inherit from the base. No values from the open document are added. Choose a variant, then a token. The hint shows the allowed format or numeric range.

## What a design system puts into a theme

For each variant, a field takes the first of these that exists:

1. A change in the draft.
2. A token. The usual name comes first, such as `color.on.accent`. Then come other spellings, such as `color.on-accent`. Last comes a broader name: `color.ink` for the primary text, `color.ink-muted` for the secondary and muted text, and `color.border` for the subtle and strong borders.
3. A section of the design system: font families, chart colors, the focus ring color, and the Canvas, Surface and Elevated levels.
4. The base theme.

**Starting values are not exported.** Designer fills the chart colors, the focus ring and the surface levels of every new system. A saved file does not record whether someone chose them. So a section counts as yours only when it differs from the starting value. The eight chart colors count as one palette: change one and all eight are exported. To export a color that equals the starting value, add a token for it, such as `color.focus.ring` or `chart_series_1`.

A section holds one palette and one ring color for all variants. To use another color in one variant, add a token and give it a value there.

**Nothing is left out in silence.** The review and the export result list each color that is not in the theme, with the reason. A color can have no field in a Ferro theme, lose to a token, or have a form the theme cannot hold, such as a see-through color. A token with a usual name and a value the theme cannot hold still stops the export. A token found by another spelling does not.

The contrast audit reads the same color token names.

## Review and save

**Review file** shows the exact JSON and a specimen for each variant. The shared engine checks all 17 contrast pairs in every variant, including inherited colors. A failure blocks export and submission. The message names both colors, the tokens they come from and the contrast they reach. High contrast requires AAA. **Save file…** writes the reviewed bytes atomically to a local `.ferro-theme.json` file. Nothing is uploaded.

The `@ferro/theme-schema@1` contract allows 262,144 bytes. All 67 fields are editable, including chart colors, terminal colors, component radii and font families. Document references resolve inside each variant. Draft references such as `{accent}` must point to a provided color, integer or font of the same type. An integer alias must also fit the destination range. The file excludes project identity, notes, assets, component definitions, source files, account data and other bundle fields. Review any public text and font names before sharing.

## Request review

Remote access is off by default. The host can supply an HTTPS origin through `FERRO_THEME_REGISTRY_URL` and authorization through `FERRO_THEME_REGISTRY_TOKEN`. Keep authorization outside Designer files, prompts and command arguments.

Choose **Submit for review**, add a public description and choose CC0-1.0, MIT or CC-BY-4.0. **Review submission** shows the destination and full request body. Check the approval box and press **Submit for review** to send that snapshot to `POST /v1/submissions`. Editing the draft clears approval. A submission is a request for review. The registry decides when to publish.

Reopen the sheet and choose **Check status** to request `GET /v1/submissions/{id}` for the latest submission. The workspace retains its receipt and any feedback in `last-theme-review.json`. A different registry cannot use that receipt. Status can be pending, validated, publishing, approved or rejected. No background polling or automatic retries occur.

## Export from tools

The existing `export_bundle` tool and `ds-export` command can prepare local JSON. The returned `content` string contains the file. `not_exported` lists the colors that are not in it, each with `names`, `variants` and a `reason`. Submission and shared preference writes require a person in the native app.

```sh
ferro-designer ds-export --system my-system --target ferro-theme --variant all \
  --theme-id midnight --theme-name Midnight --version 1.0.0 --json
ferro-designer ds-export --system my-system --target dtcg-json --variant light --json
ferro-designer gate-audit --system my-system --variant dark --json
```

Use `dark`, `light` or `high-contrast` for one variant. A single portable variant also accepts `--base`. Only portable export supports `all`. The MCP arguments use underscores, including `theme_id` and `theme_name`. The contrast audit needs the built Ferro core. Without a system it checks the seven built-ins.

## Editor appearance

Designer reads `appearance.json` and installed `themes/{author}.{id}.ferro-theme.json` files from `~/.config/ferro/ui/theme` or the directory in `FERRO_THEME_HOME` on launch and activation. The editor uses the shared theme while following it. Missing or invalid files fall back to the local palette. The shared engine handles missing variants, built-in fallbacks and system accessibility preferences.

Open the design system menu and choose **Editor appearance** to set a local palette or follow the shared selection again. **Use … across Ferro apps** explicitly writes the local built-in palette and its mode, increments the revision and preserves density and motion. Changing editor appearance leaves the document and preview variant alone.

Catalog browsing, downloading and installation belong to the distributor. The public catalog has no submission endpoint. Only configure a private origin that supports review.

## Engine and fixtures

SwiftPM embeds the WASM and JSON Schema from [ferro-theme v0.5.0](https://github.com/Helms-AI/ferro-theme/releases/tag/v0.5.0) into the macOS host and standalone CLI. Both files match the release checksums. The engine runs locally in JavaScriptCore without imports. Every call uses fresh WebAssembly memory. Designer uses `validated_theme_preview_json` for package validation and `resolve_theme_snapshot_json` for the specimen and editor palette.

The regression suite pins both hashes, checks every field against the schema, and verifies the eight MIT-licensed packages in [catalog revision 1](https://ferro-theme-catalog.killacoda.workers.dev/v1/catalog.json) against their sizes and SHA-256 digests. The fixtures and tests run offline.
