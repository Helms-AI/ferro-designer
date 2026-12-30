---
name: ferro-designer
description: Manage Claude-modeled .ferro-ds/ design systems, run WCAG 2.1 AA/AAA and 7 contract TCK gates, list detected harnesses alphabetically with latest models first, and orchestrate 4-stage live-streaming 2D/3D Asset Forge workflows via the ferro-designer CLI and stdio MCP server.
---

# Ferro Designer Skill

Use the `ferro-designer` MCP server (or CLI 1:1) to inspect and export design systems, audit palettes, check multi-repo GitHub Projects, and trigger Asset Forge workflows.

## Commands / MCP Tools
- `designer_status` (`ferro-designer status --json`) — version, 7 contracts, targets, execution modes.
- `designer_tck` (`ferro-designer tck --json`) — run all 7 zero-vtable contract TCK suites.
- `ds_get` (`ferro-designer ds-inspect --json`) — inspect 5-section bundle and SHA-256 lock.
- `export_bundle` (`ferro-designer ds-export --target <id>`) — compile to `ferro-ui`, `dtcg-json`, `tailwind-v4`, `react-ts`, `swiftui`, `three-3d`, `html-pdf`, or `gen-ui-catalog`.
- `router_get` (`ferro-designer router --json`) — list providers alphabetically with latest models first.
- `gate_audit_wcag` (`ferro-designer gate-audit --json`) — audit all 6 official palettes against WCAG 2.1 AA/AAA.
- `project_list` (`ferro-designer projects --json`) — list linked GitHub Projects and sync plans.

## Safety Defaults
`read_only_default=true`; outbound sync (`--allow-storage-sync`) and connector network calls (`--allow-connector-network`) require explicit process opt-in.
