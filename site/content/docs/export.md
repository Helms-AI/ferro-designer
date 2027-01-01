# Export

Twelve formats, and one thing to know first.

## In 0.3.0, use the app for most formats

The command and the agent tool export **your** system in only four formats:

`web-css`, `dtcg-2025`, `llms-txt` and `design-agent-md`

For the other eight they return Ferro’s own default colors, or a nearly empty file. They don’t warn you. **The app’s Export menu is right for all twelve**, and so are pull requests. This is fixed in the source, and will be in a later version.

## The formats

| Format | For | In 0.3.0 |
|---|---|---|
| `web-css` | Any website: CSS variables for dark and light | Both |
| `dtcg-2025` | Tools that read the W3C token format, 2025 version | Both |
| `llms-txt` | A short summary for an AI agent | Both |
| `design-agent-md` | Rules for an AI agent | Both |
| `tailwind-v4` | A Tailwind 4 theme | App only |
| `react-ts` | CSS variables for a React app | App only |
| `swiftui` | A Swift file with constants | App only |
| `ferro-ui` | A theme for Ferro UI | App only |
| `dtcg-json` | The older W3C token format | App only |
| `three-3d` | Four colors for a 3D scene | App only |
| `html-pdf` | A title page to print | App only |
| `widget-catalog` | The list of components | App only |

## From the command

```sh
fd ds-export --target web-css --system harbor
```

The file is in `content`:

```css
html[data-theme="dark"] {
  --color-canvas: #0b0d12;
  --color-accent: #45bdff;
  --ease-standard: cubic-bezier(0.4, 0, 0.2, 1);
}
```

Always name the system with `--system`.
