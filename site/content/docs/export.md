# Export

Choose a format for your code, a design tool or an agent.

## The formats

The app, `ds-export` and `export_bundle` support all twelve formats. When you export a saved design system, the command and agent tool return its file in the JSON field `content`.

| Format | For |
|---|---|
| `web-css` | Any website: CSS variables for dark and light |
| `dtcg-2025` | Tools that read the W3C token format, 2025 version |
| `llms-txt` | A short summary for an AI agent |
| `design-agent-md` | Rules for an AI agent |
| `tailwind-v4` | A Tailwind 4 theme |
| `react-ts` | CSS variables for a React app |
| `swiftui` | A Swift file with constants |
| `ferro-ui` | A theme for Ferro UI |
| `dtcg-json` | The older W3C token format |
| `three-3d` | Four colors for a 3D scene |
| `html-pdf` | A title page to print |
| `widget-catalog` | The list of components |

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
