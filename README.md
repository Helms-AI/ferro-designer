# Ferro Designer

**Local-first, zero-Electron, AI-native cross-platform design system studio, multi-repo GitHub Project sync workbench, and live-streaming 2D/3D Asset Forge** — built on **Ferro**, **Ferro UI**, and **Ferro Plugger**.

## Highlights
- **Claude-Modeled 5-Section Design Systems (`.ferro-ds/`):** Principles & Brand, 3-tier Tokens (`Primitive -> Semantic -> Component`), Typography & Scales, Components & Variants, and Sync & Export across **6 official `@ferro/theme@1` palettes** with exact WCAG 2.1 AA/AAA verification and FIPS 180-4 SHA-256 lock manifests.
- **Multi-Repo GitHub Projects:** Bind one managed Design System to many repositories across macOS SwiftUI, Windows WinUI 3, Linux GTK4, Web/React, iOS/Android, and `ferro-ui`, with anytime repo linking and PR-based sync.
- **Global Bottom AI Assistant Dock:** Detected live from `harness-detection` — **alphabetized by provider** (`Anthropic`, `Google`, `Local (Ollama)`, `OpenAI`) with **latest model versions first** — plus `Auto-Parallel` and `Director` execution modes.
- **Progressive Live-Streaming Asset Forge:** Native `SceneKit` 3D viewport streaming 4 stages (`Spatial Scaffold` → `Live Geometry` → `Palette-Locked PBR` → `Parametric Binding`) with `PBR`, `Wireframe`, `Clay`, `Normals`, and interactive `Split 2D/3D` wipe, camera presets + `Turntable`, `v1`–`v4` filmstrip, and live parametric controls.
- **7 Zero-Vtable Pluggable Contracts & 1:1 CLI == stdio MCP:** Verified by executable TCKs (`22/22` checks passing) and packaged as `ferro-designer@helms-ai` (`plugin/`, 5 manifests).
- **Zero Credential Leakage:** OAuth 2.0 PKCE (`S256`) stored in OS secret stores (macOS Keychain, Windows Credential Manager, Linux `libsecret`), automatic secret redaction, and fail-closed `read_only_default` process policy.

## Quick Start (macOS)
```sh
sh scripts/bundle-macos.sh
open dist/FerroDesigner.app
```

## Verification Gates
```sh
node .rules/sync.mjs --check
ferro check --json --target macos-arm64 .
ferro test .
swift test --package-path hosts/macos-swiftui
python3 -m unittest hosts/linux-gtk4-wayland/test_linux_host.py
```

## Delivery Status (v0.1.0)
All 7 phases complete: repo & specs, **Concept A — Bezier** branding, 6 Nano Banana visual mockups, interactive prototype (`mockups/index.html`), pure-Ferro MVU core (`ferro-designer-core`), native macOS SwiftUI 6 studio + Universal Plugin (`FerroDesigner.app`), and Windows WinUI 3 + Linux GTK4/Wayland parity hosts.

## License
MIT © Helms AI
