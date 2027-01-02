# The Plugin, the Command Line, MCP and the Checks

## 1. The Plugin (`ferro-designer`)

`plugin/` packages the command line tool and its MCP server for AI coding tools. It holds five manifests, all at the app's version:

- `.claude-plugin/plugin.json`
- `.codex-plugin/plugin.json`
- `.antigravity-plugin/plugin.json`
- `.cursor-plugin/plugin.json` (with `mcp.json`)
- `plugin.json` with `vendor.json`

The MCP settings beside them start `runtime/ferro-designer mcp`. That file is a launcher script. `scripts/bundle-macos.sh` builds the two programs it starts, for macOS on Apple Silicon. The launcher and `mcp.windows.json` also name Linux and Windows programs; those are **not built**.

### What the command line says about itself

| Command | What it prints |
| :--- | :--- |
| `ferro-designer capabilities --json` | Every tool: its name, its CLI verb, a summary and whether it writes to disk |
| `ferro-designer help --json` | The core's manifest (`schema_version: 1`): the core's 14 commands, each with its `mcp_tool` name and its side effect (`read_only`, `local_write`, `network_read`, `network_write`, `network_auth` or `storage_sync`), and the default safety policy. It does not list every tool; `capabilities` does |
| `ferro-designer help --llms` | A short card for an agent, under 2 KB. It names the core's commands |
| `ferro-designer mcp` | Serves every tool over stdio |

## 2. The assistant, CLI and MCP share one tool catalog

`StudioCapabilityCatalog` declares every tool once. Run `ferro-designer capabilities --json` for the CLI verb and summary of each one, and whether it writes to disk.

| Area | Tools |
| :--- | :--- |
| **Status and checks** | `designer_status`, `designer_tck` |
| **Design context** | `designer_context`, `designer_tools`, `designer_readiness`, `designer_handoff`, `designer_product` |
| **Export** | `export_bundle`, `widget_catalog_export` |
| **Models and routing** | `router_get`, `model_select`, `router_set_override`, `router_set_mode` |
| **Audits** | `gate_audit_wcag`, `audit_repo`, `mcp_events` |
| **Projects and GitHub** | `project_list`, `project_link_repos`, `project_create`, `project_select`, `project_bind_design_system`, `project_delete`, `project_audit`, `project_heal_drift`, `project_sync_design`, `project_component_source`, `project_sync_components`, `project_site_components`, `ds_adopt_from_repo`, `github_auth_status`, `github_account_switch`, `github_repos_list`, `github_repo_create` |
| **Linked repositories** | `repo_design_context`, `component_parity`, `repo_stage_patch`, `repo_heal_drift`, `repo_patch_list`, `repo_patch_dismiss`, `repo_patch_apply`, `repo_patch_open_pr`, `repo_status`, `repo_diff_preview`, `repo_clone`, `repo_update`, `repo_redetect_stack`, `repo_unlink`, `repo_recommendations_list`, `repo_recommendation_dismiss`, `component_scaffold`, `pattern_write`, `repo_brief`, `site_create` |
| **Design System** | `ds_assets`, `ds_update_token`, `ds_create`, `ds_select`, `ds_get`, `ds_upsert_component`, `ds_storybook`, `ds_list`, `ds_files_list`, `ds_principles_update`, `ds_token_delete`, `ds_tonal_ramp_apply`, `ds_theme_twins_derive`, `ds_contrast_audit`, `ds_contrast_autofix`, `ds_type_style_upsert`, `ds_type_style_delete`, `ds_density_set`, `ds_layout_grid_set`, `ds_z_layers_set`, `ds_interaction_states_set`, `ds_guardrails_set`, `ds_motion_set`, `ds_microcopy_rules_set`, `ds_iconography_set`, `ds_dataviz_set`, `ds_dataviz_regenerate`, `ds_component_delete`, `pattern_list`, `ds_asset_add`, `ds_reference_attach`, `ds_reference_remove`, `ds_import_sources`, `ds_import`, `ds_directions_explore`, `ds_directions_apply`, `design_md_library`, `design_md_plan`, `design_md_apply`, `ds_upstream_check`, `ds_upstream_apply`, `ds_visual_regression` |
| **Studio navigation and undo** | `studio_set_palette`, `layout_panel_set`, `studio_state_get`, `studio_navigate`, `studio_undo`, `studio_redo` |
| **Design checks** | `design_critique_diff`, `design_guardrails`, `design_suggest_copy`, `design_scaffold_pattern`, `design_extract_repo`, `design_extract_reference_dna` |
| **Shared conversations** | `designer_brief`, `designer_consult`, `designer_converse`, `designer_progress` |
| **Designer jobs** | `designer_delegate`, `designer_control`, `designer_rollout`, `designer_rollout_set`, `designer_rollout_record` |
| **Assistant** | `assistant_threads`, `assistant_thread_create`, `assistant_thread_select`, `assistant_thread_clear`, `assistant_ask`, `assistant_thread_delete`, `assistant_scope_set`, `assistant_config_set` |
| **Connectors** | `connector_list`, `connector_add_custom`, `connector_discover_oauth`, `mobbin_search`, `connector_connect`, `connector_configure`, `connector_disconnect`, `connector_remove_custom`, `connector_account_set_default` |
| **Releases** | `release_cut`, `release_preview`, `release_history` |
| **Asset Forge** | `forge_object_3d`, `forge_asset_list`, `forge_asset_get`, `forge_asset_select`, `forge_viewport_set`, `forge_tuning_set`, `forge_asset_refine`, `forge_refinements_list`, `forge_status`, `forge_cancel`, `forge_asset_attach`, `forge_asset_export_repo`, `forge_asset_export`, `forge_asset_compare`, `forge_image_generate`, `forge_image_models` |
| **Brand** | `brand_get`, `brand_update`, `brand_mark_save`, `brand_mark_delete`, `brand_character_save`, `brand_character_delete`, `brand_board`, `brand_export` |
| **Design knowledge** | `knowledge_search`, `knowledge_save`, `knowledge_delete`, `trial_suggest`, `trial_save`, `trial_list`, `trial_delete` |
| **Direction boards** | `designer_explore`, `designer_board` |
| **Wizard** | `wizard_start`, `wizard_get`, `wizard_step`, `wizard_control_set`, `wizard_back`, `wizard_apply` |
| **App Designer** | `designer_review`, `app_source_select`, `app_preview_start`, `app_preview_stop`, `app_preview_status`, `app_run_setting_set`, `app_viewport_set`, `app_preview_options_set`, `app_snapshot`, `app_dom_probe`, `app_critique_run`, `app_critique_fix`, `app_inspect_element`, `app_css_override`, `app_inspector_set`, `app_design_preview_set`, `app_component_place`, `app_component_remove`, `app_component_placements`, `app_component_from_element`, `app_site_components`, `app_capture`, `app_interact`, `app_diagnostics`, `app_accessibility` |
| **Storage** | `storage_list_providers`, `storage_configure`, `storage_sync`, `storage_dlq_retry` |

### Track a mark and its variants

Use `brand mark-save` or `brand_mark_save` with `provenance` and `usage_rights` together to record the source and permitted uses of one drawing. Add `material` to describe the intended finish. The returned `mark.revision` identifies the original drawing. To derive another background variant, give it a new ID, the same product and role, its own drawing, and the original `parent_mark` and `parent_revision`. Variants inherit the material and locks. Supply separate usage evidence for each variant.

Use `lock_geometry` to preserve a simple SVG's shapes while changing its six-digit hex paint attributes. Use `lock_palette` to preserve that color set while changing shapes. Either lock freezes the entire drawing for PNGs and complex SVGs. To release a lock, set it to false in a separate edit before changing the source. Changing the drawing, product, role or background clears prior usage evidence unless you supply a new pair.

`designer_board` and `designer_product` report `rights_recorded` when the current light and dark marks both carry evidence. A single mark for any background can cover both. A board-wide rights note remains a reference. Review the recorded terms before sharing. Changed sources or terms make an earlier comparison or stage stale.

### Compare creative directions

Call `designer_explore` with a project, thread ID, brief revision, unique request ID, brief, headline, body and action label. Designer prepares two or three alternatives locally, using identical copy. The completed receipt includes a `board_id`. Reusing the request ID for identical inputs reopens that comparison. The optional `--lesson-ids` and `--trial-ids` CLI flags link existing records. Reference links and rights statements are retained for review. Designer does not fetch them or purchase assets.

Use `designer_board` with the project and board ID to read the alternatives, regional decisions and source warnings. Request `preview=true` for responsive HTML. Specify `direction_id` for an original alternative or omit it for the saved mix. Set `width` to a target listed on the board to cap the preview width. A changed logo is withheld until a new comparison is made.

Select or reject a region in Designer and record why. Decisions stay on the project board across model changes. Replacing a choice retains the earlier reason. Forgetting a region removes its decision history and keeps the alternatives. These actions leave project files, shared design lessons and other brands unchanged.

To reuse a kept region in future briefs, open **My mix**, select the region and choose **Remember**. This requires the Ferro Memories CLI on the local path or in `FERRO_MEMORIES_BIN`. Designer stores the decision, reason and evidence reference in a private Ring 0 store under its own data directory, scoped by project and design system. A changed, expired or rejected choice stops informing new work. Replace a saved choice explicitly or remove it from Memories before forgetting its local history. The terminal has no authority to promote a choice.

### Check optional assistant integrations

Run `ferro-designer designer readiness --json` or call `designer_readiness` to inspect the installed Ferro ACP version. Set `FERRO_ACP_BIN` to the absolute path of a released executable if needed. Adding `--scripted` checks the fixed offline fixture from Ferro ACP 0.1.0. Reproduce it directly with `ferro-acp prompt --harness opencode --text "Designer readiness" --mode scripted --json`.

A `scripted_verified` result means the delivered prompt receipt matches its final JSON-RPC frame, the chunks belong to one session in sequence, and the combined text matches. Live initialization, streaming, cancellation and permission handling remain unverified. Designer keeps direct routes and sends no events to AI Studio's prototype provider.

Supply `project` and `job_id` to receive a local `designer_progress` handoff for that job. An optional `thread_id` must match. Pass the returned `handoff.arguments` to the named tool, then use `next_cursor` for later reads. Readiness reports contain neither the job result nor any observed message text.

### Where a tool runs

1. **In-app assistant:** runs the tool on the open studio, reads the result, and repeats until it can answer.
2. **CLI or MCP with the app open:** sends the call to the app over a private socket for that data folder. The change shows at once.
3. **CLI or MCP with the app closed:** loads the saved data, runs the tool, and saves. App Designer, undo and other tools that need the open app return an error.

### Continue a conversation from a terminal

1. Use `designer_brief` with `project`, `request_id` and an `outcomes` list. Include `constraints`, `references` or `open_questions` as needed. Keep the returned `thread_id`. Passing it to a subsequent brief revises that thread.
2. Call `designer_converse` with the project, thread, a fresh request ID and a `message` to post a terminal update. Send both `artifact_id` and `revision` to anchor the note. A message calls a model only when `reply` is true.
3. Ask `designer_consult` a `question` for a read-only recommendation. Designer records the request before invoking the chosen model. If the call loses its connection, reuse the same request ID and input to retrieve its status or result. A different payload with that ID is rejected.
4. Read `designer_progress` with the project and thread. Pass the previous `next_cursor` as `cursor` for the next page. History is available offline. A cleared conversation retains its cursor position and retires its old request IDs.

Two terminal sessions can supply distinct, stable `participant` labels on writes. A label identifies a contributor and never grants approval. The CLI uses `designer brief`, `designer converse`, `designer consult` and `designer progress`. Pass array arguments as quoted JSON.

The first update to an older conversation keeps its original file beside the upgraded archive with the suffix `.v1-backup`. To roll back, close Designer and terminal clients, preserve the updated file separately and restore a copy of the backup at the original path.

### Delegate a design draft

1. Open Designer and connect a supported model. Call `designer_delegate` with `project`, `thread_id`, `brief_revision`, `request_id` and a `task`. The optional `acceptance_tests` list gives Designer the criteria to address. Save the returned `job_id`. An identical retry returns the original receipt, even after completion.
2. Read `designer_progress` with `project` and `job_id` to get the current state, ordered checkpoints and completed text. Each job has its own cursor. Poll from the previous `next_cursor`. A disconnected terminal can read progress later. Designer also adds the finished draft to the originating conversation.
3. Send `designer_control` the project, job ID, a new request ID and an `action` of `pause`, `resume` or `cancel`. A paused request can finish privately. Resuming shares that saved draft. Cancelling discards late results. The app must be open to start or control work.

Director mode and `require_approval=true` both require a decision inside Designer. A decision covers the displayed task, models and limits, expires after 15 minutes and cannot be granted from a terminal. Taking over leaves the draft on hold until the user resumes or cancels it.

Jobs support only `draft` in `allowed_effects`. A standard job permits one model request (`max_calls=1`), zero Designer tool calls (`max_tool_calls=0`) and 1 to 300 seconds (`timeout_seconds`, default 60). An optional `max_spend_usd` cap from 0.01 to 100 is passed to Claude. Other harnesses reject a dollar cap before dispatch. If Designer closes during a model call, it marks the job interrupted. Verify the earlier outcome before submitting a new request.

### Ask for independent review

Set `specialist` to `direction`, `brand`, `interface`, `usability`, `illustration`, `motion`, `accessibility`, `implementation` or `review`. This guides the lead without changing the person's model selection. For an independent review, select a local Ollama lead and supply `review_models` with one or two different local model IDs. The models must advertise completion support. Designer always asks for native approval before this workflow starts. Director mode keeps each request separate.

Set `max_calls` to the total budget for the initial draft, all reviewers and any revisions. The maximum is nine. With one reviewer and one optional revision, four calls cover the complete run. Use `refinement_passes` from zero through two. Each reviewer receives the candidate independently. A revision only starts when the remaining budget can cover every reviewer. Missing evidence, conflicting verdicts, repeated drafts, regressions and unchanged scores stop further calls.

Read `comparison` in the job progress for each candidate, evidence and stopping reason. Scores represent the reviewers' judgments. In the brief, choose **Compare drafts** to keep an earlier version. The terminal receives a feedback event linked to the job and revision. This does not authorize a source edit or release.

Use `designer rollout --project <id> --json` to read job intake and local counts. The [pilot and recovery guide](DESIGNER_ROLLOUT.md) covers draining and stopping the queue, measured outcomes, supported hosts and restoring an earlier archive.

### Which design system the assistant changes

- While App Designer shows a repository of the project, a design-system tool the assistant calls without `system` acts on the **project's** design system. The page's After side shows the change at once.
- On every other screen, and for CLI and MCP callers, a tool without `system` acts on the system that is open.
- A `system` the caller names is always used.

### Designing a page

While App Designer shows a repository, the assistant is told which page is on show and how wide it is laid out, such as `/pricing` at 820 px. When the app does not run, it is told that instead.

Asked to design or improve the page, the assistant follows one order of work:

1. **Look:** a picture of the page (`app_snapshot`), its elements and their selectors (`app_dom_probe`), and the design system's tokens and components (`ds_get`).
2. **Say** what the page lacks, in at most three changes, before it builds.
3. **Build:** reuse a component of the design system, or add one with `ds_upsert_component`. Styles use the system's tokens, never a raw colour. To turn a part of the page itself into a component, it calls `app_component_from_element` and tells you what the result leaves out.
4. **Place** each one with `app_component_place`, then check the placements and fix one whose anchor finds nothing.
5. **Look again** and correct what looks wrong.
6. **Report** what it added and where. It offers the pull request (`project_sync_components`) and does not open it unasked.

Two ways start this run with one step: `/design-page` in the composer, and the starter prompt `Design this page with its components`. Both need a running page. Without one the app says what to do first and sends nothing to a model. Any other request in your own words follows the same order.

### Reviewing the running preview

Use `designer_review` or `ferro-designer designer review` with the active `project` and a `revision` that identifies the build. The app opens a separate temporary WebKit view for each width. The default widths are 390, 820 and 1440 px. The review saves local screenshots, a report and the input plan in the project's review folder. It never changes the site repository.

For instance, to check keyboard focus after following a call to action, pass these MCP arguments with the IDs of the running build.

```json
{
  "project": "ferro-website",
  "revision": "local-build",
  "page": "/",
  "widths": [390, 820, 1440],
  "motion": "reduced",
  "input": "webkit_keyboard",
  "themes": [
    {"name": "light", "selector": ".site-header .icon-btn", "expected": "html[data-theme=light]"},
    {"name": "dark", "selector": ".site-header .icon-btn", "expected": "html[data-theme=dark]"}
  ],
  "steps": [
    {"action": "press", "selector": ".hero-actions .btn-primary", "key": "Enter", "expect_focus": "#applications-heading"}
  ]
}
```

Each theme selection is checked again after reload. Steps can inspect, click or press a key. Give each step a unique selector and each input an `expected` visible selector or an `expect_focus` selector. The default `simulated_page` dispatches JavaScript events. `webkit_keyboard` sends AppKit key events directly to the isolated view, including Tab. Keyboard order is a DOM estimate. Use explicit Tab steps to verify it.

Check each case's `findings`, `steps` and `image_path`. A completed review may still contain problems. The report measures visible interactions, heading overlap, horizontal overflow, runtime errors and automated accessibility checks. Run `app_accessibility` separately for image contrast sampling. This avoids scrolling the page between an action and its screenshot.

For `expect_focus`, Designer waits up to five seconds for the destination to settle in view. If it stays offscreen, the step reports that the destination did not settle. Verify navigation before drawing conclusions about overlap. Designer also allows up to two seconds for visible images to decode. An `image_unavailable` finding identifies an image that was missing or still loading.

Include the current `thread_id` and the same `artifact_id` on both reviews. Open **Design brief → Review evidence** and select the newer review. Use **Compare captures** to see matching screens together. **Show one** restores the saved result. A new comparison uses the displayed files and can differ from a comparison with another baseline.

For comparisons, set `baseline` to a previous `review_id` with the same project, URL, sizes, motion, themes and input sequence. The default `max_diff_percent` is zero. Ferro Capture 0.4.1 supplies a verdict, regions and heatmap when available. Designer computes a local pixel difference when Capture is missing. Inspect `comparison.passed` for the actual verdict.

For a native observation, pass a single `pid` and `window_id` from Ferro Desktop 0.220.0. The app saves the selected window and a local accessibility tree with bounds in image pixels. An unavailable or incomplete observation cannot establish a pass. Repeat after the action to verify the outcome.

Reviews use measurements only. No model receives an image by default. With approval, `share_images` attaches only the first website screenshot to the MCP response. Check the page for personal information first. Native observations stay local.

### Where the assistant looks up design references

- On the Design System and App Designer screens the assistant is told which design sources it can use in the turn.
- The public DESIGN.md library is always offered (`design_md_library`, `design_md_apply`). It needs no account.
- Mobbin, getdesign.md and Figma are offered when the harness has an MCP server named `mobbin`, `getdesign` or `figma`. The harness calls the server with the person's own sign-in. Ferro Designer stores no credentials for it.
- getdesign.md spends the person's credits, so the assistant uses it only when asked.
- With workspace access the Claude harness may call these servers without asking (`--allowedTools mcp__<server>`). With read-only access it can call none.
- The assistant records each reference it relies on with `ds_reference_attach`. `source` is `mobbin`, `figma`, `getdesign`, `web` or `local`. Campaign tags (`utm_…`) are removed from the link.

### What needs approval

- **Pilot controls** require confirmation from a CLI or MCP caller. The assistant cannot change job intake or report outcomes itself, even in Unrestricted mode.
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

## 3. The Checks

The app has the checks below. None of them blocks an export or a release.

| What is checked | Tools | What it does |
| :--- | :--- | :--- |
| A design system's contrast | `ds_contrast_audit`, `ds_contrast_autofix` | Checks the text and background pairs against the system's WCAG and APCA limits, and adjusts the text colours that fail |
| The built-in palettes | `gate_audit_wcag` | Checks the seven built-in palettes against WCAG 2.1 |
| A repository | `audit_repo`, `design_critique_diff`, `project_audit` | Scans a repository, or every cloned repository of a project, for colours, rules and microcopy that differ from the design system |
| The running page | `app_critique_run`, `app_critique_fix` | **Visual Critique** measures the page App Designer shows for contrast, clipping, small hit targets and geometry problems. When a harness is installed, a run can also ask the model for `ui_design_eye` for further findings. The automatic fixes are staged as patches for review |
| Microcopy | `design_suggest_copy` | Checks a text against the system's voice rules |
| A system's look over time | `ds_visual_regression` | Compares the system's rendered specimen with its saved baseline |
| The core's contracts | `designer_tck` | Runs the 22 checks of the seven contracts |

**Not built:**

- A gate that stops an export or a release when a check fails.
- Ferro UI's `UiAuditVisitor` run over the app's own screens or over a generated screen.

## 4. Process-Level Safety Boundaries

A command line or MCP caller cannot change the safety policy:
- **Off by default:** storage sync, connector network and local asset generation. Turn each on in **Settings -> CLI / MCP & Audit**, or pass `--allow-storage-sync`, `--allow-connector-network` or `--allow-local-3d-tools` for one process. GitHub pull requests and repository creation always need the Storage Sync setting; the flag alone is not enough.
- **Steps that ask first** need `confirm=true` (see What needs approval).
- **No tool returns a token.** Sign-ins stay in the macOS Keychain.
- **Audit log:** every tool call is appended to `audit.jsonl` in the data folder, with secrets removed. **Settings -> CLI / MCP & Audit** shows it and exports it as JSONL.

### Resolve the project before a design session

Use `ferro-designer designer context --project web --json` to look up the project's system, repository and preview. Supply `--system` as an optional assertion. A mismatch fails before an edit. Use the returned system ID explicitly on later calls. An absent revision or preview means the information was unavailable.

Use `ferro-designer designer tools --query ds_upsert_component --known-inputs name,system --json` to compare a client's inputs with this server. Omitting `--known-inputs` lets you search by topic. The tool reports the full input schema, effects and known prerequisites. Authorization is checked again at execution. Compare `catalog_fingerprint` from `capabilities --json` with the same field in the MCP tool list's `_meta` when diagnosing an older installation.

### Review a proposed page change

`designer_handoff` reads a linked checkout and keeps its proposals in Designer’s local data folder. A terminal or other client can use `ferro-designer designer handoff` with the same arguments.

1. Supply `--project`, `--repo` and `--action catalog`. Pass `--sources` as a JSON array of relative source paths. The catalog separates descriptions and HTML specimens from source components. It recognizes a named TSX function and its local props interface, or a same-module SwiftUI view with stored inputs. It reports unresolved inputs for manual review.
2. Post a revision to the project thread with `designer_converse`. In the app, pin feedback to that revision. Feedback identifies the reviewed revision. It never gives permission to write files.
3. Use `--action draft` with `--thread-id`, `--artifact-id`, `--revision`, `--page` and `--placements`. Each placement names a source file and maps the component’s inputs to existing identifiers on the page. For example, `[{"source":"src/atoms/ThemeSwitch.tsx","bindings":{"theme":"theme","onToggle":"toggleTheme"}}]` connects the component to the page’s own state and action. Insertions use a single `{/* Designer */}` or `// Designer` line. A TSX page with one closing `</main>` line can use that line as the insertion point. A page in an unsupported language gets guidance only.
4. Attach a completed passing visual review with `--review-id` or a saved direction selection with `--board-id`. Include extra tests with `--acceptance`. To revise a draft, send the complete new proposal with `--parent-id` pointing to the previous draft. The original remains available.
5. Run `--action verify --draft-id ID` with the same project and repository immediately before applying a proposed diff. Changed source, assets, feedback or evidence require fresh review. Only `proposed` contains an applicable proposal. Build and test in a separate checkout, including focus, callbacks and saved state. The source checks are conservative and do not replace a compiler or a running test. The handoff tool never applies a change, runs a build or reports that these tests passed.
### Stage a shared product identity

Use `designer_product` or `ferro-designer designer product` to prepare a local website specimen, a SwiftUI welcome view with a macOS asset catalog and a standalone icon family. These actions never write to the linked checkout.

1. Choose a symbol in the project's brand for each background, or one suitable for both. Supply `product` for a named product. Run `--action stage --project ID` to save one content-addressed snapshot. The brand revision pins the original drawings, product name, light and dark colors, and design-system revision.
2. Optionally include `board_id` with `board_revision` to carry the selected hero headline into both previews. A current hero choice and matching symbols are required. To pin an existing handoff, supply `web_repo` and `web_handoff_id` or `native_repo` and `native_handoff_id`. When both are present they must refer to the same thread, artifact, revision and board. A proposal for the wrong platform fails the check.
3. Open `web/index.html` under the returned `folder`. Add `native/Welcome.swift` and `native/Assets.xcassets` to an isolated macOS target to preview `ProductWelcome`. The export includes a favicon, responsive hero images, social cards and icons at 16, 32 and 128 px on both grounds. These are standalone specimens. Verify application behavior and usage rights before sharing.
4. After choosing a new mark, run `stage` with `previous_id` set to the earlier `stage_id`. Inspect `changed` and the affected destinations. Run `--action verify --project ID --stage-id STAGE` to check source references and saved file hashes. `drifts` names stale inputs or files, including a replaced favicon. Designer leaves the evidence intact.
5. Choose `adopt` or `defer` with one `destination` of `web`, `native` or `icons`, along with the project and stage IDs. This records a local decision only for that destination. Adoption requires a clean verification. No build or deployment is implied.

For a read-only asset inventory, add `--asset-audit` to `verify` or pass `asset_audit=true` over MCP. The report lists verified file sizes, their total, byte-identical groups and missing derivatives. Identical copies are often required across platforms. Designer never deletes or rewrites them.

With FerroDisk 0.4.0 installed, Designer also requests a directory total including the manifest and duplicate counts for files at least 1 KiB. Only the exact stage folder is eligible. Changed or missing files, links and unlisted entries prevent the scan. Check `asset_audit.disk.status` before using the provider measurements. Missing or unsupported versions leave the manifest report available.
