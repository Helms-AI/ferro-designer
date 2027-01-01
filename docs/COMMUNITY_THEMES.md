# Portable themes in Designer

Open a design system in the macOS app. In **Overview → Themes**, choose **Create theme…**. Start with a public name, a lowercase ID such as `midnight` and a version such as `1.0.0`. Choose the variants and base palettes to include. High contrast appears when the system has high-contrast values.

The draft starts with the previewed variant. Each override applies to one variant in this draft. Clear an override to inherit the system value. Closing the sheet discards draft edits. The design system and its existing bundle format stay unchanged.

## Review and save

**Review file** shows the exact JSON and a specimen for each variant. The two ratios refer to primary text on the canvas and foreground on the accent. **Save file…** writes the reviewed bytes atomically to a local `.ferro-theme.json` file. Nothing is uploaded.

The provisional `@ferro/theme-schema@1` contract allows 262144 bytes. Designer maps selected semantic colors, spacing, small radius, durations and safe font families. Document references resolve inside each variant. Draft references such as `{accent}` must point to a provided token of the same kind. The file excludes project identity, notes, assets, component definitions, source files, account data and other bundle fields. Review any public text and font names before sharing.

## Request review

Remote access is off by default. The host can supply an HTTPS origin through `FERRO_THEME_REGISTRY_URL` and authorization through `FERRO_THEME_REGISTRY_TOKEN`. Keep authorization outside Designer files, prompts and command arguments.

Choose **Submit for review**, add a public description and choose CC0-1.0, MIT or CC-BY-4.0. **Review submission** shows the destination and full request body. Check the approval box and press **Submit for review** to send that snapshot to `POST /v1/submissions`. Editing the draft clears approval. A submission is a request for review. The registry decides when to publish.

Reopen the sheet and choose **Check status** to request `GET /v1/submissions/{id}` for the latest submission. The workspace retains its receipt and any feedback in `last-theme-review.json`. A different registry cannot use that receipt. No background polling or automatic retries occur.

## Export from tools

The existing `export_bundle` tool and `ds-export` command can prepare local JSON. The returned `content` string contains the file. Submission and shared preference writes require a person in the native app.

```sh
ferro-designer ds-export --system my-system --target ferro-theme --variant all \
  --theme-id midnight --theme-name Midnight --version 1.0.0 --json
ferro-designer ds-export --system my-system --target dtcg-json --variant light --json
ferro-designer gate-audit --system my-system --variant dark --json
```

Use `dark`, `light` or `high-contrast` for one variant. A single portable variant also accepts `--base`. Only portable export supports `all`. The MCP arguments use underscores, including `theme_id` and `theme_name`. The contrast audit needs the built Ferro core. Without a system it checks the seven built-ins.

## Editor appearance

Designer reads `appearance.json` and installed `themes/{author}.{id}.ferro-theme.json` files from `~/.config/ferro/ui/theme` or the directory in `FERRO_THEME_HOME` on launch and activation. The editor uses the shared theme while following it. Missing or invalid files fall back to the local palette. An unavailable installed variant falls back to the first variant in that file.

Open the design system menu and choose **Editor appearance** to set a local palette or follow the shared selection again. **Use … across Ferro apps** explicitly writes the local built-in palette and its mode, increments the revision and preserves density and motion. Changing editor appearance leaves the document and preview variant alone.

Catalog browsing, downloading and installation belong to the distributor. The provisional wire format is tested with local fixtures until the engine and registry publish compatible releases.
