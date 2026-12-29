---
description: "Repository scope, host boundaries, and verification gates for Helms-AI/ferro-designer."
mode: always
priority: 70
---

# Repo Scope: `Helms-AI/ferro-designer` (AI-Native Design System Studio & 2D/3D Asset Forge)

- **Owns:** Pure-Ferro design studio core (`ferro-designer-core`), `.ferro-ds/` W3C DTCG + `@ferro/theme@1` compiler, `@ferro/design-studio@1` / `@ferro/ai-capability@1` / `@ferro/design-connector@1` / `@ferro/design-exporter@1` / `@ferro/design-gate@1` contracts, `plugger.lock`-bound native OS hosts (`hosts/`), mockups, branding, and Universal Plugin (`plugin/`).
- **Excludes:** Do not add compiler internals (belongs in `Helms-AI/ferro`), desktop UI automation (`Helms-AI/ferro-desktop`), or screen/media capture (`Helms-AI/ferro-capture`); hand off upstream needs to dedicated repo sessions.
- **Verification:** Run `ferro check --json .`, `ferro test .`, and `node .rules/sync.mjs --check` before committing or opening PRs.
