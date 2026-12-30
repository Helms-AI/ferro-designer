# Changelog

All notable changes to `ferro-designer` are documented in this file.

## [0.1.0] - 2026-12-29

### Added
- **Phase 1 — Bootstrap & Specs:** `Helms-AI/ferro-designer` repository, GitFlow (`main` + `develop`), Rulebook (`ferro-hub`), pinned `Helms-AI/ferro` `v0.2.0` CI, Day-0 pure-Ferro core, TDD suite, and complete `docs/` specifications.
- **Phase 2 — Branding:** Locked app icon **Concept A — Bezier** (`branding/ferro-designer-icon-1024.png`, `branding/ferro-designer-icon-512.png`, `branding/AppIcon.icns`), tray glyphs, and dark/light wordmarks.
- **Phase 3 — Visual UI Mockups:** 6 Nano Banana concept mockups (`mockups/concepts/01..06-*.png`) and `docs/MOCKUPS.md`.
- **Phase 4 — Clickable Interactive Mockup:** Self-contained `mockups/index.html` covering all 9 surfaces, 6 official `@ferro/theme@1` palettes, real provider SVG icons, Claude-modeled 5-section design systems, GitHub Project repo linking, Workshop-style global bottom AI assistant dock, and 4-stage progressive live-streaming Asset Forge (`docs/ASSET_FORGE.md`, `docs/GEN_UI.md`, `docs/PROJECTS_AND_GITHUB.md`).
- **Phase 5 — Pure-Ferro MVU Core, 7 Contracts & TCKs:** Zero-vtable, zero-`unsafe` `ferro-designer-core` (`88 KB`, 3-target checked & LLVM IR emitted), FIPS 180-4 SHA-256 lock manifests, zero-`libm` WCAG 2.1 AA/AAA checks, all 7 contract TCKs (`22/22` checks passing), fail-closed `ProcessPolicy`, undo/redo MVU state, and `stdio` NDJSON loop.
- **Phase 6 — Native macOS SwiftUI 6 Studio & Universal Plugin:** `FerroDesigner.app` with native `SceneKit` live 3D Asset Forge (`PBR`/`Wireframe`/`Clay`/`Normals`/`Split 2D/3D` wipe, `Turntable`, `v1`–`v4` filmstrip), Claude 5-section Design System studio, full-width `WKWebView` App Designer, Projects/GitHub sync, Connectors (RFC 7636 PKCE + Keychain), 9 Storage Providers, global bottom AI dock (`harness-detection` alphabetical providers, latest models first), 1:1 `ferro-designer` CLI == stdio MCP server (`11` tools), Universal Plugin (`plugin/`, 5 manifests), and `scripts/bundle-macos.sh`.
- **Phase 7 — Cross-Platform Parity Hosts:** Windows WinUI 3 (`hosts/windows-winui3/`) and Linux GTK4/Wayland (`hosts/linux-gtk4-wayland/`) parity hosts with 8 platform-appropriate storage backends (`icloud` omitted outside macOS), PKCE `S256`, secret redaction, dead-letter retry queues, and headless Linux unit tests.
