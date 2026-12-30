# Universal Plugin, Quality Gates & AI-Native CLI/MCP

## 1. Universal Plugin (`ferro-designer@helms-ai`)

Matches `ferro-capture` and `ferro-desktop` packaging with **5 harness manifests** kept in strict SemVer lockstep:
- `.antigravity-plugin/plugin.json`
- `.claude-plugin/plugin.json`
- `.codex-plugin/plugin.json`
- `.cursor-plugin/plugin.json` (+ `mcp.json`)
- `plugin.json` + `vendor.json` (Agent Plugins)

### AI-Native CLI Discovery
- **`ferro-designer help --json`** — Deterministic RFC 8259 (`schema_version: 1`) manifest listing live capabilities, detected harnesses, 1:1 `mcp_tool` names, side-effect enums (`read_only`, `local_write`, `storage_sync`, `network_auth`, `network_read`, `harness_exec`), and active process policy.
- **`ferro-designer help --llms`** — Compact agent orientation card (`< 2 KB`).

## 2. 1:1 CLI == stdio MCP Tool Matrix (11 Domains)

| Domain | Tools (1:1 CLI subcommands == stdio MCP) |
| :--- | :--- |
| **Discovery & Health** | `designer_status`, `designer_studios_list`, `designer_capabilities_list`, `designer_health` |
| **GitHub & Projects** | `github_auth_status`, `github_orgs_list`, `github_repos_list`, `github_repo_create`, `project_list`, `project_create`, `project_add_repo`, `project_sync_design` |
| **Design System CRUD** | `ds_list`, `ds_create`, `ds_get`, `ds_ingest`, `ds_tokens_get`, `ds_tokens_upsert`, `ds_component_upsert`, `ds_diff`, `ds_publish`, `ds_delete` |
| **Storage & Sync** | `storage_list_providers`, `storage_connect`, `storage_sync`, `storage_pull`, `storage_conflicts`, `storage_dlq_retry` |
| **Connectors & OAuth** | `connector_list`, `connector_auth_status`, `connector_connect`, `connector_disconnect`, `connector_browse`, `connector_import_base`, `connector_sync_diff` |
| **Prototype Canvas** | `canvas_generate`, `canvas_screen_list`, `canvas_element_edit`, `canvas_comment_add`, `canvas_flow_link`, `canvas_preview_state` |
| **2D / 3D Asset Forge** | `forge_mockup_2d`, `forge_texture_2d`, `forge_object_3d`, `forge_scene_3d`, `forge_asset_list`, `forge_asset_attach` |
| **Router & Orchestration** | `router_get`, `router_set_override`, `router_set_mode` (`auto_parallel` / `director`), `orchestrate_prompt`, `orchestrate_approve_stage` |
| **Quality & Taste Gates** | `gate_audit_static`, `gate_audit_wcag`, `gate_design_eye`, `gate_lookup_patterns` |
| **Gen UI (`@ferro/gen-ui@1`)** | `gen_ui_spawn_console`, `gen_ui_preview_widget`, `gen_ui_export_catalog`, `gen_ui_audit_widget` |
| **Export & Artifacts** | `export_bundle`, `export_targets_list`, `deck_generate`, `deck_export` |

## 3. Quality, Accessibility & Taste Gates (`@ferro/design-gate@1`)

1. **Deterministic Static Gate (Every Render — Offline):**
   - `ferro-ui` `UiAuditVisitor`: badge cap (`<= 2`/row, `<= 3`/card), single solid primary CTA per surface, distinct control vs. tag grammar, persistent form labels, concise placeholders (`<= 40` chars), preserved technical casing, zero mid-word clipping, honest viewport-fit pagination, clean checklist states (no strikethrough).
   - WCAG 2.1 AA (and optional AAA) contrast TCK across every theme mode.
2. **Qualitative Design Eye Critique (Claude — Auto or On-Demand):** Scores hierarchy, typographic rhythm, whitespace balance, focal clarity, density, and brand coherence, emitting reviewable **`FERRO_PROPOSAL`** tweak cards (`Preview` / `Apply` / `Dismiss`).
3. **Real-App Pattern Lookup (Mobbin MCP — Optional):** Surfaces comparable real-world flows and screens beside the canvas when connected.
4. **Strict Publish / Export Gate:** Canvas displays inline warnings; publish/export requires deterministic Anti-AI-Slop + WCAG AA pass or an explicit, reason-tagged override logged to the audit trail.

## 4. Process-Level Safety Boundaries

External MCP callers can **never** override host process policy:
- **`read_only_default: true`:** Mutations require explicit write opt-in or interactive `FERRO_PROPOSAL` approval.
- **`--allow-storage-sync` (Off by default):** Remote cloud/Git pushes require explicit opt-in.
- **`--allow-connector-network` (Off by default for headless MCP):** Outbound OAuth/API requests to 3rd-party connectors require explicit opt-in; tokens never leave the OS secret store.
- **`--allow-local-3d-tools` (Off by default for headless MCP):** Allowlisted local Blender/CadQuery subprocesses run in a scoped workspace directory with strict timeouts.
- **Audit Log:** Every CLI/MCP invocation appends to an `O_APPEND` JSONL audit log inspectable inside **Settings -> CLI/MCP & Audit**.
