---
description: "Mandatory 100% parity between in-app Assistant/Studio capabilities, CLI commands, and MCP tools with live bidirectional hot-reload."
mode: always
priority: 75
---

# Assistant ↔ CLI ↔ MCP Parity & Live Hot-Reload

- **Single source of truth:** Every Studio, Assistant, Background Design Ops, and Wizard capability MUST be declared once in `StudioCapabilityCatalog` (`StudioCapabilityID` + `StudioCapabilityDescriptor`). CLI subcommands and MCP `tools/list` definitions MUST be generated or routed directly from this catalog—never hand-duplicated.
- **Exhaustive action mapping:** `ProposalAction.capabilityID` MUST use an exhaustive `switch self` with **zero `default:`** branch so adding any new Assistant proposal action fails to compile until mapped to a CLI verb and MCP tool.
- **Headless disk persistence & live sync:** Every mutating CLI/MCP invocation executes through `StudioCommandExecutor` against `DiskPersistenceStore` (`settings.json`, `projects.json`, `systems/<id>.ferro-ds/`, `staged-patches.json`, `wizard-sessions.json`, `audit.jsonl`) so any running Studio instance hot-reloads changes automatically via `WorkspaceFileWatcher` (watching parent directories for atomic renames, with content-signature self-write suppression).
- **Required verification gates:** Keep `testCompleteAssistantCliAndMcpParityContract`, `testExternalCliAndMcpMutationLiveReloadsRunningStudioStore`, `testWizardSessionDrivenViaMcpLiveSyncsToStudio`, and `ferro-designer capabilities --json` (`parity_percent: 100`) green on every change.
