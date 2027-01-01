# Ferro Designer — Product Plan & Delivery Pipeline

> **Design, not built.** This document is the plan the app started from. Much of it is not built, and some of it changed. It is kept as a record. For what the app does, read the [README](../README.md).

## 1. Executive Vision

**Ferro Designer** (`Helms-AI/ferro-designer`) is a zero-Electron, local-first, AI-native design system studio and interactive prototyping workbench—think **Claude Design for Ferro, and for every frontend**.

- **Dual Scope:** Works both as a standalone design studio (design systems, clickable multi-screen prototypes, 2D/3D Asset Forge, brand decks, and handoff packs) **and** as a universal frontend partner ingesting from and exporting to `ferro-ui` (`@ferro/theme@1`), React / Next.js / Tailwind v4 / CSS, SwiftUI, and HTML/CSS.
- **Zero Proprietary Cloud & Zero Required API Keys:** Transparently orchestrates whichever local AI harnesses and MCP servers the user already has installed (`Claude`, `Nano Banana`, `GPT-6.3 Astra`, `Ollama`, `Mobbin`, Blender/CadQuery).
- **Pluggable by Construction:** Every subsystem conforms to typed, zero-vtable `Helms-AI/ferro-plugger` contracts verified by executable TCKs.

## 2. Locked Product Decisions

| Dimension | Locked Decision |
| :--- | :--- |
| **Targets & Outputs** | Standalone studio + universal frontend/Ferro outputs (`@ferro/theme@1`, React/Tailwind/CSS, SwiftUI, HTML/CSS, `.glb`/`.usdz`). |
| **v0.1 Studios** | Design System Studio, Interactive Prototype Canvas, Multi-Modal Asset Forge (2D + Live 3D), Decks & Brand Artifacts — all pluggable. |
| **Design System Storage** | W3C DTCG tokens + `@ferro/theme@1` + Atomic component specs + 2D/3D assets across 9 pluggable `@ferro/storage@1` backends. |
| **Product Consumption** | Read-only ingest; versioned export packs + live MCP queries + explicit `ferro-designer pull` (zero unasked cross-repo edits). |
| **3rd-Party Connectors** | Pluggable `@ferro/design-connector@1` OAuth 2.0 PKCE connectors (Claude Design, Figma, Mobbin) + local MCP pass-through; Claude Design base seeding (`fork` / `linked_base`). |
| **Harness Routing** | Auto-detected via `ferro-harness-detection` with an inspectable, editable Capability Router and per-asset provenance attribution. |
| **3D Pipeline Depth** | End-to-end 2D (Nano Banana) + live 3D (GPT-6.3 Astra -> Three.js/WebGPU scenes or local Blender/CadQuery -> `.glb`/`.usdz`). |
| **Orchestration Mode** | User-configurable switch between **Auto-Parallel Mode** and **Director Mode** (gated sequential stages). |
| **Quality Gates** | Always-on static `UiAuditVisitor` + WCAG 2.1 AA/AAA + auto/on-demand Claude Design Eye + optional Mobbin MCP; strict export/publish gate with logged override. |
| **App Form Factor** | Pure-Ferro MVU core + native macOS SwiftUI 6 studio (+ WinUI 3 & GTK4 parity hosts) + Universal Plugin (`1:1 CLI == stdio MCP`). |
| **Generative UI (`@ferro/gen-ui@1`)** | 3-pillar Gen UI: In-Studio Generative Tweak Consoles, SEP-1865 MCP App Agent Widgets, and exportable `gen-ui-catalog.json` with `Chat Inline (360px)` & `Side Pane` Canvas preview modes. |

## 3. Seven-Phase Delivery Procedure

1. **Phase 1 — Repo Bootstrap & Canonical Specs:** Local repository at `Helms-AI/ferro-designer`, GitFlow (`main` + `develop`), Rulebook (`ferro-hub`), pinned `Helms-AI/ferro` `v0.2.0` CI, Day-0 pure-Ferro core + TDD tests, and all 8 `docs/*.md` specifications.
2. **Phase 2 — Branding Lock:** Generate 4 forged-steel app icon concepts (Nano Banana) matching the FerroDisk/FerroCapture family, wordmarks (dark/light), and tray glyphs; refine if needed and lock the final icon (`AppIcon.icns`, `.ico`, `hicolor`).
3. **Phase 3 — Nano Banana Visual UI Mockups:** Generate high-fidelity static visual concept mockups of all 4 studios, Capability Router, Connectors/Claude Design Base Import picker, Storage Manager, and Execution Mode switch before writing HTML/UI code.
4. **Phase 4 — Clickable Interactive Mockup (`mockups/index.html`):** Build an interactive browser prototype covering every surface across all 6 official `@ferro/theme@1` palettes (`ferro`, `ferro-light`, `obsidian`, `paper`, `helms`, `high-contrast`), audited against `UiAuditVisitor` and WCAG 2.1 AA.
5. **Phase 5 — Pure-Ferro MVU Core, Contracts & TCKs (`ferro-designer-core`):** Implement `@ferro/design-studio@1`, `@ferro/ai-capability@1`, `@ferro/design-connector@1`, `@ferro/design-exporter@1`, and `@ferro/design-gate@1`; `.ferro-ds/` W3C DTCG <-> `@ferro/theme@1` compiler, `origin`/`linked_base` inheritance, `lock.sha256` manifest, Capability Router (`ferro-harness-detection` + `ferro-acp`), and 3-target cross-compilation.
6. **Phase 6 — Native macOS SwiftUI 6 Studio & Universal Plugin (`v0.1.0`):** Ship `FerroDesigner.app` (`stdio_ndjson`, native chrome, sandboxed `WKWebView` Prototype Stage, `SceneKit`/`RealityKit` + Three.js/WebGPU 3D Viewport), 9 storage backends, **Settings -> Connectors** + Claude Design system picker, and `ferro-designer@helms-ai` (`1:1 CLI == stdio MCP`).
7. **Phase 7 — Cross-Platform Parity, Marketplace Release & Dogfooding:** Complete Windows WinUI 3 and Linux GTK4/Wayland parity hosts, publish `ferro-designer@helms-ai` to `Helms-AI/marketplace`, and dogfood on sibling Ferro products (`ferro-ui`, `ferro-capture`, `ferro-desktop`).

## 4. Non-Regression Budgets

- **Core Binary Size:** Keep `ferro-designer-core` compact and zero-GC (`<= 128 KB` target for Phase 5 MVU core without external asset bundles).
- **Startup Latency:** Native shell interactive frame in `< 300 ms` on Apple Silicon with lazy Preview/3D stage hydration.
- **Anti-AI-Slop & Contrast:** `0` `UiAuditVisitor` errors and `100%` WCAG 2.1 AA text/surface pass across all 6 built-in themes before publish/export.
- **Security:** `0` leaked credentials, API keys, or OAuth tokens in logs, receipts, CLI stdout, or MCP responses.
