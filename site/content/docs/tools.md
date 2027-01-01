# Every tool

All 147, by area. The names are the same for your agent and the command.

A tool that changes something is marked. The list comes from `ferro-designer capabilities --json`.

## Design systems

| Tool | What it does | Changes |
|---|---|---|
| `export_bundle` | Compile a design system to ferro-ui, dtcg-json, dtcg-2025, web-css, llms-txt, design-agent-md, tailwind-v4, react-ts, swiftui, three-3d, html-pdf, or widget-catalog. | No |
| `widget_catalog_export` | Export constrained token-bound adaptive widget catalog. | No |
| `ds_assets` | List bundled assets with absolute paths and categories for a design system. | No |
| `ds_update_token` | Update or create a design system token (dark and/or light override) and persist bundle. | Yes |
| `ds_create` | Create and persist a new .ferro-ds bundle (optionally selecting it). | Yes |
| `ds_select` | Select the active design system in settings.json for live Studio sync. | Yes |
| `ds_get` | Read a design system: tokens, type styles, components, guardrails and other rules, with counts and lock. Pass sections to keep the result small. | No |
| `ds_upsert_component` | Create a component contract, or change only the given fields of an existing one. | Yes |
| `release_cut` | Cut a SemVer release: save the version, lock and agent files, sync connected storage and optionally open repository sync PRs. | Yes |
| `ds_adopt_from_repo` | Create a design system from a cloned repository's existing styles and optionally bind it to the project. | Yes |
| `ds_list` | List every design system with its version, counts and which one is active. | No |
| `ds_files_list` | List the files in a design system bundle. | No |
| `ds_principles_update` | Replace, add or remove design principles. | Yes |
| `ds_token_delete` | Delete a token and its light and dark overrides. | Yes |
| `ds_tonal_ramp_apply` | Generate an OKLCH tonal ramp from one color and save its stops as primitive tokens. | Yes |
| `ds_theme_twins_derive` | Derive matching dark and light semantic colors from a brand color and save them. | Yes |
| `ds_contrast_audit` | Check text and background token pairs against the system's WCAG and APCA limits. | No |
| `ds_contrast_autofix` | Adjust failing text colors until they meet the system's contrast limits. | Yes |
| `ds_type_style_upsert` | Create a type style, or change only the given fields of an existing one. | Yes |
| `ds_type_style_delete` | Delete a type style. | Yes |
| `ds_density_set` | Set the density profile. | Yes |
| `ds_layout_grid_set` | Change the layout grid and breakpoints. | Yes |
| `ds_z_layers_set` | Add, change or remove z-index layers. | Yes |
| `ds_interaction_states_set` | Change focus, hover, pressed, disabled and loading behavior. | Yes |
| `ds_guardrails_set` | Change the design guardrails that audits enforce. | Yes |
| `ds_motion_set` | Add, change or remove springs and choreographies, and set the reduced-motion policy. | Yes |
| `ds_microcopy_rules_set` | Change the microcopy rules and examples. | Yes |
| `ds_iconography_set` | Change the icon drawing rules. | Yes |
| `ds_dataviz_set` | Change chart axis, gridline and numeral settings. | Yes |
| `ds_dataviz_regenerate` | Rebuild the chart palettes from the accent color. | Yes |
| `ds_component_delete` | Delete a component contract. | Yes |
| `component_scaffold` | Preview the source file for a component in a linked repo, or write it with write=true. | Yes |
| `pattern_list` | List the built-in page patterns. | No |
| `pattern_write` | Preview a page pattern for a linked repo, or write it with write=true. | Yes |
| `ds_asset_add` | Copy a local image into the design system (15 MB limit). | Yes |
| `ds_reference_attach` | Attach a design reference that the assistant sees as context. | Yes |
| `ds_reference_remove` | Remove an attached design reference. | Yes |
| `ds_import_sources` | List design systems found on this Mac that ds_import can bring in. | No |
| `ds_import` | Import a design system and make it active. Give exactly one of source, path or content. | Yes |
| `ds_directions_explore` | Generate three art directions from a brief, to review before ds_directions_apply. | No |
| `ds_directions_apply` | Apply chosen layers of an explored art direction. | Yes |
| `ds_upstream_check` | Compare a design system with an upstream copy and suggest what to take. | No |
| `ds_upstream_apply` | Merge upstream changes, using the suggestions from ds_upstream_check unless you override them. | Yes |
| `release_preview` | Show the next version and changelog without releasing. | No |
| `release_history` | List past releases, newest first. | No |
| `ds_visual_regression` | Compare the system's rendered specimen with its saved baseline, or save a new baseline. | Yes |

## Projects and repositories

| Tool | What it does | Changes |
|---|---|---|
| `project_list` | List persisted GitHub Projects from projects.json. | No |
| `repo_design_context` | Return live bound Design System tokens, component contracts, assets, and adherence violations for a repo. | No |
| `audit_repo` | Scan repository against active Design System adherence, guardrail, and microcopy rules. | No |
| `component_parity` | Return cross-repo component implementation parity matrix for a project. | No |
| `repo_stage_patch` | Persist a previewable design sync patch to staged-patches.json. | Yes |
| `project_link_repos` | Link one or more repositories to a persisted project in projects.json. | Yes |
| `project_create` | Create and persist a new project bound to a design system. | Yes |
| `repo_heal_drift` | Build a targeted adherence/drift fix patch for a linked repo checkout. | No |
| `repo_patch_list` | List staged repository patches with their content. | No |
| `repo_patch_dismiss` | Dismiss one staged patch, or all of them. | Yes |
| `repo_patch_apply` | Apply one staged patch to its file in the local clone. It doesn't commit or push. | Yes |
| `repo_patch_open_pr` | Commit the drift or critique fix for one repository to a branch and open a GitHub pull request. | Yes |
| `project_select` | Make a project the active one. | Yes |
| `project_bind_design_system` | Bind a design system to a project. | Yes |
| `project_delete` | Delete a project from Ferro Designer. Local clones and GitHub repositories are not deleted. | Yes |
| `project_audit` | Scan every cloned repository in a project for design drift. | No |
| `project_heal_drift` | Build drift fixes for every cloned repository in a project and stage them for review. No repository file changes. | Yes |
| `project_sync_design` | Commit design tokens to a branch and open a GitHub pull request for one, several or all linked repositories. | Yes |
| `repo_status` | Show clone, platform, sync and pull request status for linked repositories. | No |
| `repo_diff_preview` | Preview the token file change that a sync would make in a cloned repository. | No |
| `repo_clone` | Clone a GitHub repository into a new folder and link it, or link a folder that is already cloned. Never overwrites a folder. | Yes |
| `repo_update` | Change a linked repository's platform, token file path or local folder. | Yes |
| `repo_redetect_stack` | Detect a cloned repository's platform and token file path again. | Yes |
| `repo_unlink` | Remove a repository from a project. The local clone and the GitHub repository are not deleted. | Yes |
| `repo_recommendations_list` | List GitHub repositories that may belong in a project. | No |
| `repo_recommendation_dismiss` | Hide a recommended repository, or show all hidden ones again. | Yes |
| `github_auth_status` | Show the signed-in GitHub account and other available accounts. | No |
| `github_account_switch` | Switch the active GitHub CLI account. This affects every app that uses gh on this Mac. | Yes |
| `github_repos_list` | List GitHub repositories the signed-in account can use. | No |
| `github_repo_create` | Create a GitHub repository, link it to a project and optionally clone it. | Yes |

## App Designer

| Tool | What it does | Changes |
|---|---|---|
| `app_source_select` | Choose what App Designer shows: a cloned repo or the design system sandbox. Stops any running preview. | No |
| `app_preview_start` | Run the selected repo's local preview in App Designer and wait for its page. | Yes |
| `app_preview_stop` | Stop the running App Designer preview. | No |
| `app_preview_status` | Report the App Designer source, preview state, URL, view options, inspector and recent logs. | No |
| `app_viewport_set` | Set the live preview width: 1440, 820 or 390 pixels. A narrow window can render less. | No |
| `app_preview_options_set` | Set the sandbox platform target or the light/dark theme. | Yes |
| `app_snapshot` | Save a PNG of the live preview to a temporary file and return its path. | No |
| `app_dom_probe` | List up to 80 visible page elements with size, colors, radius and clipping. | No |
| `app_critique_run` | Check the live page for contrast, clipping, hit-target and geometry problems. | No |
| `app_critique_fix` | Stage the critique's automatic fixes as patches for review. Does not edit the repo. | Yes |
| `app_inspect_element` | Read one element's computed styles, matching tokens and violations. | No |
| `app_css_override` | Try a CSS variable value on the live page. Lost on reload; use ds_update_token to keep it. | No |
| `app_inspector_set` | Control the App Designer inspector: tab, visibility, critique pins, selected finding, click-to-inspect. | No |

## Asset Forge

| Tool | What it does | Changes |
|---|---|---|
| `forge_object_3d` | Generate a 2D or 3D asset with a local AI harness, using the active design system and current asset, and save it to Asset Forge history. | Yes |
| `forge_asset_list` | List generated assets, newest first. | No |
| `forge_asset_get` | Return one asset with its full SVG or 3D scene. | No |
| `forge_asset_select` | Show an asset from history on the Asset Forge screen. | No |
| `forge_asset_refine` | Generate a changed version of an asset, wait for it and save it to history as a new asset. | Yes |
| `forge_refinements_list` | Suggest next steps for an asset, with the tool and prompt that carry each one out. | No |
| `forge_status` | Report whether an asset is being generated, the last error and the asset on screen. | No |
| `forge_cancel` | Stop the asset being generated. | No |
| `forge_asset_attach` | Add an asset to a design system's bundle; replaces an entry with the same name and variant. | Yes |
| `forge_asset_export_repo` | Write an asset into the assets folder of a linked repository's local checkout. | Yes |
| `forge_asset_export` | Export an asset to a file: svg for 2D, json for 2D or 3D. | Yes |

## Checks and ideas

| Tool | What it does | Changes |
|---|---|---|
| `gate_audit_wcag` | Audit all 7 official palettes against WCAG 2.1 AA/AAA. | No |
| `design_critique_diff` | Audit a repo path against active design system, guardrails, and microcopy rules returning summary critique. | No |
| `design_guardrails` | Inspect active design system guardrails policy. | No |
| `design_suggest_copy` | Lint UI microcopy text against active design system voice rules. | No |
| `design_scaffold_pattern` | Preview a stack-aware token-bound page pattern scaffold. | No |
| `design_extract_repo` | Mine OKLCH color clusters, scales, fonts, and components from a local repo. | No |
| `design_extract_reference_dna` | Sample real dominant OKLCH palette DNA from a local image file. | No |
| `mobbin_search` | Search Mobbin reference screens via active MCP bridge or OAuth lease. | No |

## The studio

| Tool | What it does | Changes |
|---|---|---|
| `designer_status` | Emit runtime version, 7 contracts, execution modes, and targets. | No |
| `designer_tck` | Run all 7 zero-vtable contract TCK suites. | No |
| `studio_set_palette` | Set the active Studio theme palette and persist settings.json. | Yes |
| `mcp_events` | Read recent live conversational MCP and CLI traffic events. | No |
| `layout_panel_set` | Configure assistant dock edge, pin state, and persisted splitter panel sizes. | Yes |
| `studio_state_get` | Read what the open app shows: screen, section, active project and system, model, mode and undo state. | No |
| `studio_navigate` | Open a screen, or a Design System section. | No |
| `studio_undo` | Undo the last change in the open app. | Yes |
| `studio_redo` | Redo the last undone change in the open app. | Yes |

## Assistant, models and wizard

| Tool | What it does | Changes |
|---|---|---|
| `router_get` | List actually detected local AI harnesses alphabetically. | No |
| `assistant_threads` | List persisted assistant conversation threads for a project or global scope. | No |
| `assistant_thread_create` | Create and activate a new persisted assistant conversation thread. | Yes |
| `assistant_thread_select` | Select an existing persisted assistant thread by ID. | Yes |
| `assistant_thread_clear` | Clear messages in the active or specified persisted assistant thread. | Yes |
| `assistant_ask` | Ask the routed design assistant. It can read the studio but not change it; suggested changes come back as a proposal. | No |
| `wizard_start` | Start a guided wizard and return its first question, options and controls. | Yes |
| `wizard_get` | Read a wizard's current question, options, controls and draft, and list saved sessions. | No |
| `wizard_step` | Answer the wizard's current question and return the next one. | Yes |
| `wizard_control_set` | Change one control of the wizard's current step and update the draft. | Yes |
| `wizard_back` | Undo the wizard's last answer and return to that question. | Yes |
| `wizard_apply` | Write a wizard's draft to the active design system, with its emblem and new project if it has them. | Yes |
| `model_select` | Choose the assistant's model, its effort, or both. | Yes |
| `router_set_override` | Choose which provider handles a specialty. | Yes |
| `router_set_mode` | Switch between Auto-Parallel and Director mode. | Yes |
| `assistant_thread_delete` | Delete a saved assistant conversation. | Yes |
| `assistant_scope_set` | Choose whether conversations belong to the active project or are global. | Yes |
| `assistant_config_set` | Change assistant timeout, history length and working folder; access mode and auto-apply are set only in the app. | Yes |

## Connectors and storage

| Tool | What it does | Changes |
|---|---|---|
| `connector_list` | List official, MDM, and custom OAuth/MCP services and linked metadata-only accounts. | No |
| `connector_add_custom` | Register a custom OAuth or MCP service in the shared connector registry. | Yes |
| `connector_discover_oauth` | Discover RFC 9728 / RFC 8414 OAuth endpoints for an issuer or MCP URL (requires --allow-connector-network). | No |
| `connector_connect` | Start browser sign-in for a connector in the open app, or cancel one; the person finishes it in the browser. | Yes |
| `connector_configure` | Save a connector's public OAuth settings; omitted fields keep their value and an empty value clears one. | Yes |
| `connector_disconnect` | Sign out of a connector, or of one of its accounts, and delete the saved token. | Yes |
| `connector_remove_custom` | Remove a custom connector with its accounts and saved tokens. | Yes |
| `connector_account_set_default` | Choose the default account of a connector. | Yes |
| `storage_list_providers` | List storage providers, their settings and the syncs waiting for a retry. | No |
| `storage_configure` | Set where a storage provider syncs; omitted fields keep their value and an empty value clears one. | Yes |
| `storage_sync` | Copy a design system to a storage provider. | Yes |
| `storage_dlq_retry` | Retry the storage syncs that failed. | Yes |
