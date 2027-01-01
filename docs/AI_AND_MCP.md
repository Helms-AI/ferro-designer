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

## 2. The assistant, CLI and MCP share one tool catalog

`StudioCapabilityCatalog` declares every tool once. Run `ferro-designer capabilities --json` for the CLI verb, summary and side effects of each one.

| Area | Tools |
| :--- | :--- |
| **Status and checks** | `designer_status`, `designer_tck` |
| **Export** | `export_bundle`, `widget_catalog_export` |
| **Models and routing** | `router_get`, `model_select`, `router_set_override`, `router_set_mode` |
| **Audits** | `gate_audit_wcag`, `audit_repo`, `mcp_events` |
| **Projects and GitHub** | `project_list`, `project_link_repos`, `project_create`, `project_select`, `project_bind_design_system`, `project_delete`, `project_audit`, `project_heal_drift`, `project_sync_design`, `project_component_source`, `project_sync_components`, `ds_adopt_from_repo`, `github_auth_status`, `github_account_switch`, `github_repos_list`, `github_repo_create` |
| **Linked repositories** | `repo_design_context`, `component_parity`, `repo_stage_patch`, `repo_heal_drift`, `repo_patch_list`, `repo_patch_dismiss`, `repo_patch_apply`, `repo_patch_open_pr`, `repo_status`, `repo_diff_preview`, `repo_clone`, `repo_update`, `repo_redetect_stack`, `repo_unlink`, `repo_recommendations_list`, `repo_recommendation_dismiss`, `component_scaffold`, `pattern_write`, `repo_brief`, `site_create` |
| **Design System** | `ds_assets`, `ds_update_token`, `ds_create`, `ds_select`, `ds_get`, `ds_upsert_component`, `ds_list`, `ds_files_list`, `ds_principles_update`, `ds_token_delete`, `ds_tonal_ramp_apply`, `ds_theme_twins_derive`, `ds_contrast_audit`, `ds_contrast_autofix`, `ds_type_style_upsert`, `ds_type_style_delete`, `ds_density_set`, `ds_layout_grid_set`, `ds_z_layers_set`, `ds_interaction_states_set`, `ds_guardrails_set`, `ds_motion_set`, `ds_microcopy_rules_set`, `ds_iconography_set`, `ds_dataviz_set`, `ds_dataviz_regenerate`, `ds_component_delete`, `pattern_list`, `ds_asset_add`, `ds_reference_attach`, `ds_reference_remove`, `ds_import_sources`, `ds_import`, `ds_directions_explore`, `ds_directions_apply`, `design_md_library`, `design_md_plan`, `design_md_apply`, `ds_upstream_check`, `ds_upstream_apply`, `ds_visual_regression` |
| **Studio navigation and undo** | `studio_set_palette`, `layout_panel_set`, `studio_state_get`, `studio_navigate`, `studio_undo`, `studio_redo` |
| **Design checks** | `design_critique_diff`, `design_guardrails`, `design_suggest_copy`, `design_scaffold_pattern`, `design_extract_repo`, `design_extract_reference_dna` |
| **Assistant** | `assistant_threads`, `assistant_thread_create`, `assistant_thread_select`, `assistant_thread_clear`, `assistant_ask`, `assistant_thread_delete`, `assistant_scope_set`, `assistant_config_set` |
| **Connectors** | `connector_list`, `connector_add_custom`, `connector_discover_oauth`, `mobbin_search`, `connector_connect`, `connector_configure`, `connector_disconnect`, `connector_remove_custom`, `connector_account_set_default` |
| **Releases** | `release_cut`, `release_preview`, `release_history` |
| **Asset Forge** | `forge_object_3d`, `forge_asset_list`, `forge_asset_get`, `forge_asset_select`, `forge_asset_refine`, `forge_refinements_list`, `forge_status`, `forge_cancel`, `forge_asset_attach`, `forge_asset_export_repo`, `forge_asset_export`, `forge_asset_compare`, `forge_image_generate`, `forge_image_models` |
| **Brand** | `brand_get`, `brand_update`, `brand_mark_save`, `brand_mark_delete`, `brand_character_save`, `brand_character_delete`, `brand_board`, `brand_export` |
| **Design knowledge** | `knowledge_search`, `knowledge_save`, `knowledge_delete`, `trial_suggest`, `trial_save`, `trial_list`, `trial_delete` |
| **Wizard** | `wizard_start`, `wizard_get`, `wizard_step`, `wizard_control_set`, `wizard_back`, `wizard_apply` |
| **App Designer** | `app_source_select`, `app_preview_start`, `app_preview_stop`, `app_preview_status`, `app_run_setting_set`, `app_viewport_set`, `app_preview_options_set`, `app_snapshot`, `app_dom_probe`, `app_critique_run`, `app_critique_fix`, `app_inspect_element`, `app_css_override`, `app_inspector_set`, `app_design_preview_set`, `app_component_place`, `app_component_remove`, `app_component_placements`, `app_capture`, `app_interact`, `app_diagnostics`, `app_accessibility` |
| **Storage** | `storage_list_providers`, `storage_configure`, `storage_sync`, `storage_dlq_retry` |

### Where a tool runs

1. **In-app assistant:** runs the tool on the open studio, reads the result, and repeats until it can answer.
2. **CLI or MCP with the app open:** sends the call to the app over a private socket for that data folder. The change shows at once.
3. **CLI or MCP with the app closed:** loads the saved data, runs the tool, and saves. App Designer, undo and other tools that need the open app return an error.

### Which design system the assistant changes

- While App Designer shows a repository of the project, a design-system tool the assistant calls without `system` acts on the **project's** design system. The page's After side shows the change at once.
- On every other screen, and for CLI and MCP callers, a tool without `system` acts on the system that is open.
- A `system` the caller names is always used.

### Designing a page

While App Designer shows a repository, the assistant is told which page is on show and how wide it is laid out, such as `/pricing` at 820 px. When the app does not run, it is told that instead.

Asked to design or improve the page, the assistant follows one order of work:

1. **Look:** a picture of the page (`app_snapshot`), its elements and their selectors (`app_dom_probe`), and the design system's tokens and components (`ds_get`).
2. **Say** what the page lacks, in at most three changes, before it builds.
3. **Build:** reuse a component of the design system, or add one with `ds_upsert_component`. Styles use the system's tokens, never a raw colour.
4. **Place** each one with `app_component_place`, then check the placements and fix one whose anchor finds nothing.
5. **Look again** and correct what looks wrong.
6. **Report** what it added and where. It offers the pull request (`project_sync_components`) and does not open it unasked.

Two ways start this run with one step: `/design-page` in the composer, and the starter prompt `Design this page with its components`. Both need a running page. Without one the app says what to do first and sends nothing to a model. Any other request in your own words follows the same order.

### Where the assistant looks up design references

- On the Design System and App Designer screens the assistant is told which design sources it can use in the turn.
- The public DESIGN.md library is always offered (`design_md_library`, `design_md_apply`). It needs no account.
- Mobbin, getdesign.md and Figma are offered when the harness has an MCP server named `mobbin`, `getdesign` or `figma`. The harness calls the server with the person's own sign-in. Ferro Designer stores no credentials for it.
- getdesign.md spends the person's credits, so the assistant uses it only when asked.
- With workspace access the Claude harness may call these servers without asking (`--allowedTools mcp__<server>`). With read-only access it can call none.
- The assistant records each reference it relies on with `ds_reference_attach`. `source` is `mobbin`, `figma`, `getdesign`, `web` or `local`. Campaign tags (`utm_…`) are removed from the link.

### What needs approval

- **Some steps always wait for the person**, in every access mode of the assistant, `Unrestricted` too:
  - opening a pull request, creating a repository, switching the GitHub account and cutting a release;
  - deleting a project, a token, a type style, a component or a conversation, unlinking a repository, and signing out of or removing a connector;
  - deleting a brand mark, a brand character, a design lesson or a recorded trial;
  - deleting every message of a conversation (`assistant_thread_clear`);
  - removing everything of a kind in one call: every staged patch (`repo_patch_dismiss` with `all`) or every placed component (`app_component_remove` with `all`);
  - applying a staged patch to a local clone;
  - syncing to connected storage, and retrying a sync that failed.

  The assistant shows the step in the app and runs it after `Approve`. A declined step does not run, and the other calls of the same turn still do.
- **Edits depend on the access mode.** With `Unrestricted` access the assistant makes them without asking, also in Director mode. With `Workspace` access it asks before each change unless auto-apply is on, and Director mode always asks. `Read-Only` access makes no change. Removing one item is an edit: one staged patch, one placed component, one attached reference, or one entry of a list such as the z-index layers.
- **CLI and MCP callers** pass `confirm=true` after the person agrees, for every step of the first six groups. Storage sync needs the Storage Sync setting or its flag (see Process-Level Safety Boundaries).
- **A harness has its own shell.** With `Unrestricted` access the `claude` and `codex` harnesses run without their own permission checks, and the app cannot ask about a command that runs there. The assistant is told to take these steps only through the tools, so that the app can ask. The shell also refuses the usual ways to publish:
  - **A push.** Every harness starts with a Git configuration that refuses a push to a remote server (`https://`, `http://`, `ssh://`, `git://` and `git@` addresses). Git itself refuses, whatever the form of the command. Fetching, a push to a folder on this Mac and the person's own Git settings are unchanged. The configuration is a file in the temporary folder, named by `GIT_CONFIG_GLOBAL` for the harness only.
  - **A pull request, a repository and a release.** The `claude` harness refuses `git push`, `gh pr create`, `gh pr merge`, `gh pr close`, `gh repo create`, `gh repo delete`, `gh release create` and `gh release delete`, in every permission mode.

  This is a guard, not a sandbox. It does not cover a remote that has its own `pushurl`, another `gh` command such as `gh api`, or a `gh` command in the `codex` harness. Those still depend on the assistant following its instructions.
- No tool can change the safety policy, the assistant's access mode or auto-apply.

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
- **Storage sync, connector network and local asset generation (off by default):** turn each on in **Settings > CLI/MCP**, or pass `--allow-storage-sync`, `--allow-connector-network` or `--allow-local-3d-tools` for one process. GitHub pull requests and repository creation always need the Storage Sync setting; the flag alone is not enough. Tokens never leave the OS secret store.
- **Audit Log:** Every CLI/MCP invocation appends to an `O_APPEND` JSONL audit log inspectable inside **Settings -> CLI/MCP & Audit**.
