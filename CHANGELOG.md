# Changelog

All notable changes to `ferro-designer` are documented in this file.

## [0.1.0] - 2026-12-29

### Added
- Phase 1 repository bootstrap at `Helms-AI/ferro-designer` with GitFlow (`main` + `develop`), Rulebook (`ferro-hub` with `base`, `plugger`, `app`, `ui` packs), and pinned `Helms-AI/ferro` `v0.2.0` CI with SHA-256 verification.
- Complete canonical specification suite under `docs/`: `PLAN.md`, `ARCHITECTURE.md`, `DESIGN_SYSTEM_SPEC.md`, `CAPABILITY_ROUTER.md`, `CONNECTORS.md`, `STORAGE_PROVIDERS.md`, `AI_AND_MCP.md`, and `BRANDING.md`.
- Pure-Ferro Day-0 core (`src/version.ferro`, `src/main.ferro`) exporting SemVer, all 6 `@ferro/*@1` contract IDs, `status --json`, `help --json`, and `help --llms` with process-level safety defaults (`read_only_default: true`).
- Strict TDD bootstrap test suite (`tests/designer_bootstrap_tests.ferro`).
- Phase 2 locked app icon **Concept A — Bezier** (`branding/ferro-designer-icon-1024.png`, `branding/ferro-designer-icon-512.png`, `branding/AppIcon.icns`) with matching Bézier tray glyphs and dark/light wordmarks.
- Phase 3 Nano Banana visual UI concept mockups (`mockups/concepts/01..06-*.png`) and `docs/MOCKUPS.md`.
- 3-pillar **Generative UI (`@ferro/gen-ui@1`)** contract, `docs/GEN_UI.md`, `gen_ui_export_catalog` discovery entry, and updated 7-contract status/test/CI assertions.
- Phase 4 self-contained clickable interactive mockup (`mockups/index.html`) covering all 9 surfaces and 6 official `@ferro/theme@1` palettes.
