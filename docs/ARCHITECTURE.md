# Technical Architecture

Ferro Designer follows the zero-GC, zero-vtable, zero-Electron architecture proven in **FerroCapture** (`ferro-capture`), **Ferro UI** (`ferro-ui`), and **Ferro Plugger** (`ferro-plugger`).

## 1. Three Distinct Binaries

| Binary | Role | Edited in This Repo? |
| :--- | :--- | :---: |
| **`ferro`** | External Ferro compiler toolchain (`Helms-AI/ferro`) | **No** (read-only toolchain) |
| **`ferro-designer-core`** | Compiled pure-Ferro MVU core (`src/main.ferro`, cross-compiled for `macos-arm64`, `linux-aarch64`, `windows-x86_64`) | **Yes** (`src/`) |
| **`ferro-designer`** / **`FerroDesigner.app`** | Native SwiftUI 6 desktop studio (Build 1), WinUI 3 (Build 2) & GTK4/Wayland (Build 3) parity hosts, and Universal Plugin CLI + stdio MCP launcher | **Yes** (`hosts/`, `plugin/`) |

## 2. Native Chrome + Sandboxed Preview Stage

- **100% Native Workbench Chrome:** Navigation rail, Design System Studio, Token/Component editors, Capability Router, Connectors panel, Asset Forge browser, Storage Manager, Quality Gate inspector, and Provenance panels render natively from `@ferro/theme@1` tokens (zero Electron, zero WebView chrome).
- **Isolated Preview & 3D Viewport Stage:** Only the sandboxed live preview canvas embeds a target-appropriate renderer:
  - HTML / CSS / React / Tailwind / Three.js / WebGPU prototypes -> sandboxed `WKWebView` (macOS), `WebView2` (Windows), or `WebKitGTK` (Linux).
  - Real `.usdz` / `.glb` mesh previews -> native `SceneKit` / `RealityKit` quick preview on macOS (Three.js/WebGPU cross-platform fallback) with orbit camera, PBR lighting presets, and polycount telemetry.
  - Native Ferro UI apps -> `ferro-ui` `renderer-swiftui-ir` (native) or `renderer-html-css` (live preview).

```text
Native OS Host Shell (SwiftUI 6 / WinUI 3 / GTK4)
  ├── Sandboxed Preview & 3D Stage (WKWebView / RealityKit / Ferro UI IR)
  └── stdio_ndjson (typed JSON lines)
        └── ferro-designer-core (Pure-Ferro MVU + EIP Orchestrator)
              ├── @ferro/design-studio@1     (4 built-in + future studios)
              ├── @ferro/ai-capability@1     (Capability Router + Provenance)
              ├── @ferro/design-connector@1  (OAuth PKCE: Claude Design, Figma, Mobbin)
              ├── @ferro/storage@1           (Local, Git/GitHub, 8 cloud backends)
              ├── @ferro/design-exporter@1   (Ferro UI, React, SwiftUI, DTCG, 3D, PDF, Gen UI Catalog)
              ├── @ferro/design-gate@1       (UiAuditVisitor, WCAG AA, Design Eye, Mobbin)
              └── @ferro/gen-ui@1            (In-Studio Consoles, MCP Widgets, Safe Catalog)
                    ▲
                    └── Local IPC (Unix Socket / Named Pipe) <-> CLI & stdio MCP
```

## 3. Pluggable Contracts (`Helms-AI/ferro-plugger`)

All contracts use zero-vtable traits, concrete named structs/enums, and executable TCKs wired via fail-closed `plugger.lock` (`schema_version: 1`):

| Contract ID | Purpose | v0.1 Providers | Future Extensibility |
| :--- | :--- | :--- | :--- |
| **`@ferro/design-studio@1`** | Top-level studio workspaces, canvas tools, inspectors, and CLI/MCP sub-verbs | `studio-design-system`, `studio-prototype-canvas`, `studio-asset-forge`, `studio-decks-brand` | `studio-motion`, `studio-icon-foundry`, `studio-email`, `studio-repo-sync` |
| **`@ferro/ai-capability@1`** | Specialist AI modalities with typed inputs, outputs, latency class, and provenance | `claude`, `nano-banana`, `astra-6.3`, `ollama`, `mobbin` | BYO providers (Meshy, Tripo, Figma MCP, custom local models) |
| **`@ferro/design-connector@1`** | External design/reference platform connections (OAuth 2.0 PKCE or MCP pass-through) | `claude-design`, `figma`, `mobbin` | Canva, Linear/Notion, Storybook/Zeroheight/Supernova, Adobe CC, Framer/Webflow |
| **`@ferro/storage@1`** | `.ferro-ds/` bundle storage, versioning, sync, and DLQ retries | Local Vault, Git/GitHub, iCloud, Google Drive, OneDrive, Dropbox, Box, Nextcloud/WebDAV, S3 | Self-hosted registries, R2/MinIO presets |
| **`@ferro/design-exporter@1`** | Compiles `.ferro-ds/` & prototypes into target framework bundles | `ferro-ui`, W3C DTCG, Tailwind v4 + CSS, React/TS, SwiftUI, `.glb`/`.usdz` + Three.js, HTML/PDF | Compose Material 3, WinUI ResourceDictionary, Figma Variables JSON |
| **`@ferro/design-gate@1`** | Quality, contrast, and aesthetic taste evaluators | `UiAuditVisitor`, WCAG 2.1 AA/AAA TCK, Claude Design Eye, Mobbin comparator | Brand policy packs, i18n/RTL overflow check |
| **`@ferro/gen-ui@1`** | Sandboxed, token-bound Gen UI runtime & schema validator | In-Studio Tweak Consoles, SEP-1865 MCP App widgets, `gen-ui-catalog.json` validator | Custom domain widget packs |

## 4. Native OS Host Adapter Matrix

| Capability | macOS (`macos-swiftui`, Build 1) | Windows (`windows-winui3`, Build 2) | Linux (`linux-gtk4-wayland`, Build 3) |
| :--- | :--- | :--- | :--- |
| **UI Host** | SwiftUI 6 (native chrome) | WinUI 3 / Windows App SDK | GTK4 (Wayland-native, X11 fallback) |
| **Prototype Stage** | Sandboxed `WKWebView` | Sandboxed `WebView2` | Sandboxed `WebKitGTK` |
| **3D Quick Preview** | `SceneKit` / `RealityKit` + Three.js | Three.js / WebGPU in `WebView2` | Three.js / WebGPU in `WebKitGTK` |
| **Secret Storage** | macOS Keychain | Windows Credential Manager | Secret Service (`libsecret`) |
| **Local IPC (CLI/MCP)** | Unix domain socket | Named pipe | Unix domain socket |
| **System Tray** | `NSStatusItem` | NotifyIcon | StatusNotifierItem |

## 5. Design Patterns

- **GoF:** Strategy (execution modes, exporters), Composite (`UiNode` / Atomic trees), Chain of Responsibility (fallback harness routing, guard pipeline), Command + Memento (undo/redo & rollback receipts), Visitor (`UiAuditVisitor`, token resolvers), Adapter (OS hosts, connectors, storage).
- **EIP:** Canonical Data Model (`.ferro-ds/`), Envelope + Correlation ID (all jobs), Splitter / Aggregator (Auto-Parallel fan-out), Content-Based Router (Capability Router), Wire Tap (`O_APPEND` JSONL audit log), Idempotent Receiver + Dead Letter Channel (storage sync & retries).

## 6. Target Repository Layout

```text
ferro-designer/
├── VERSION, CHANGELOG.md, README.md, workspace.ferro, plugger.lock.example
├── .github/workflows/ci.yml
├── docs/          # 8 canonical architecture & product specifications
├── branding/      # Concept PNGs, locked icon, tray SVGs, dark/light wordmarks
├── mockups/       # Phase 3 Nano Banana UI mockups + Phase 4 interactive index.html
├── src/           # Pure-Ferro core -> target/release/ferro-designer-core
├── tests/         # Pure-Ferro TDD & contract TCK suites
├── hosts/         # macos-swiftui (Build 1), windows-winui3 (Build 2), linux-gtk4-wayland (Build 3)
└── plugin/        # Universal plugin (ferro-designer@helms-ai, 5 manifests)
```
