---
name: ferro-designer
description: Work with Ferro Designer through its CLI and stdio MCP server. Create and edit .ferro-ds design systems, check their contrast, sync them to GitHub repositories by pull request, run and restyle a linked app in App Designer, and generate SVG and basic-shape 3D assets.
---

# Ferro Designer Skill

Use the `ferro-designer` MCP server, or the matching CLI verbs, to do anything the studio can do. List every tool with `ferro-designer capabilities --json`.

## How to work
1. Read first: `studio_state_get`, `project_list`, `ds_list`, `ds_get`, `forge_asset_list`, `app_preview_status`.
2. Use the IDs those tools return. An unknown ID is an error.
3. Make the change, then check `"ok": true` in the result before you report it.
4. If a result has `"confirmation_required": true`, ask the person. Repeat the call with `confirm=true` only after they agree.

## Main tool groups
- **Projects:** `project_*`, `repo_*`, `github_*`
- **Design System:** `ds_*`, `component_scaffold`, `pattern_*`, `release_*`
- **App Designer:** `app_*`. Ferro Designer must be open.
- **Asset Forge:** `forge_*`
- **Studio:** `studio_*`, `router_*`, `wizard_*`, `connector_*`, `storage_*`

## Safety defaults
Storage sync, connector network calls and local asset generation are off. The person turns them on in Settings -> CLI / MCP & Audit, or starts the server with `--allow-storage-sync`, `--allow-connector-network` or `--allow-local-3d-tools`. Pull requests and repository creation need the Storage Sync setting itself.
