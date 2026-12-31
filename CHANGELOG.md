# Changelog

All notable changes to `ferro-designer` are documented in this file.

## [0.2.0] — 2026-12-30

### Changed
- **Unified onto Standalone `Helms-AI/ferro-theme` `v0.1.0` (`@ferro/theme@2`):** Added `../ferro-theme/src/theme` to `workspace.ferro` and deleted all duplicated `Rgb`, hex encoding, sRGB linearization, WCAG 2.1 luminance/contrast math, `ThemePalette`, and hardcoded palette hex strings from `src/design_system.ferro`.
- **Direct Layer-0 Delegation:** Delegated theme resolution (`resolve_theme_by_id`, `list_official_theme_ids`), WCAG 2.1 AA/AAA compliance (`wcag_luminance`, `wcag_contrast_x100`, `run_theme_tck`, `run_theme_tck_aaa`), W3C DTCG JSON export (`export_theme_dtcg_json`), and CSS custom property emission (`emit_theme_css_vars`) directly to `Helms-AI/ferro-theme`.
- **7 Brand-Neutral Official Themes:** Replaced the org-branded built-in preset with the 7 brand-neutral themes from `ferro-theme` (`ferro`, `ferro-light`, `obsidian`, `paper`, `cobalt`, `cobalt-light`, `high-contrast`) across the pure-Ferro core and native SwiftUI studio.
- **CI, Atomic Guard & Rulebook Sync:** Upgraded `.github/workflows/ferro.yml` to `Helms-AI/ferro-workflows@v1.2.0` (`ferro-version: "0.3.0"`, `deps: "Helms-AI/ferro-theme@v0.1.0"`, `atomic-guard: true`, `architect-version: "0.5.0"`) and synced `.rules/` from `Helms-AI/ferro-rulebook-hub` (picking up locked `cli-domains-and-no-scripts.md` and `atomic-ui-architecture.md`).

## [0.1.0] - 2026-12-29

### Added
- **Phase 1 — Bootstrap & Specs:** `Helms-AI/ferro-designer` repository, GitFlow (`main` + `develop`), Rulebook (`ferro-hub`), pinned `Helms-AI/ferro` `v0.2.0` CI, Day-0 pure-Ferro core, TDD suite, and complete `docs/` specifications.
- **Phase 2 — Branding:** Locked app icon **Concept A — Bezier** (`branding/ferro-designer-icon-1024.png`, `branding/ferro-designer-icon-512.png`, `branding/AppIcon.icns`), tray glyphs, and dark/light wordmarks.
- **Phase 3 — Visual UI Mockups:** 6 Nano Banana concept mockups (`mockups/concepts/01..06-*.png`) and `docs/MOCKUPS.md`.
- **Phase 4 — Clickable Interactive Mockup:** Self-contained `mockups/index.html` covering all 9 surfaces, 6 official `@ferro/theme@1` palettes, real provider SVG icons, Claude-modeled 5-section design systems, GitHub Project repo linking, Workshop-style global bottom AI assistant dock, and 4-stage progressive live-streaming Asset Forge (`docs/ASSET_FORGE.md`, `docs/GEN_UI.md`, `docs/PROJECTS_AND_GITHUB.md`).
- **Phase 5 — Pure-Ferro MVU Core, 7 Contracts & TCKs:** Zero-vtable, zero-`unsafe` `ferro-designer-core` (`88 KB`, 3-target checked & LLVM IR emitted), FIPS 180-4 SHA-256 lock manifests, zero-`libm` WCAG 2.1 AA/AAA checks, all 7 contract TCKs (`22/22` checks passing), fail-closed `ProcessPolicy`, undo/redo MVU state, and `stdio` NDJSON loop.
- **Phase 6 — Native macOS SwiftUI 6 Studio & Universal Plugin:** `FerroDesigner.app` with native `SceneKit` live 3D Asset Forge (`PBR`/`Wireframe`/`Clay`/`Normals`/`Split 2D/3D` wipe, `Turntable`, `v1`–`v4` filmstrip), Claude 5-section Design System studio, full-width `WKWebView` App Designer, Projects/GitHub sync, Connectors (RFC 7636 PKCE + Keychain), 9 Storage Providers, global bottom AI dock (`harness-detection` alphabetical providers, latest models first), 1:1 `ferro-designer` CLI == stdio MCP server (`11` tools), Universal Plugin (`plugin/`, 5 manifests), and `scripts/bundle-macos.sh`.
- **Phase 7 — Cross-Platform Parity Hosts:** Windows WinUI 3 (`hosts/windows-winui3/`) and Linux GTK4/Wayland (`hosts/linux-gtk4-wayland/`) parity hosts with 8 platform-appropriate storage backends (`icloud` omitted outside macOS), PKCE `S256`, secret redaction, dead-letter retry queues, and headless Linux unit tests.
