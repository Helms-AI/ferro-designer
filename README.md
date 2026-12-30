# Ferro Designer

Zero-Electron, local-first, AI-native design system studio, interactive prototyping workbench, and 2D/3D Asset Forge built on **Ferro**, **Ferro UI**, and **Ferro Plugger**.

Think **Claude Design for Ferro — and for every frontend**. Zero proprietary cloud hosting. Zero forced subscriptions. Zero required API keys.

## Three Distinct Binaries

| Binary | Role | Edited in This Repo? |
| :--- | :--- | :---: |
| **`ferro`** | External Ferro language compiler toolchain (`Helms-AI/ferro`) | **No** (read-only toolchain) |
| **`ferro-designer-core`** | Compiled pure-Ferro MVU core (`src/main.ferro`, cross-compiled for `macos-arm64`, `linux-aarch64`, and `windows-x86_64`) | **Yes** (`src/`) |
| **`ferro-designer`** / **`FerroDesigner.app`** | Native SwiftUI 6 desktop studio (plus WinUI 3 & GTK4 parity hosts) and Universal Plugin CLI + stdio MCP launcher (`plugin/runtime/ferro-designer`) | **Yes** (`hosts/`, `plugin/`) |

## Highlights (`v0.1.0` Architecture)

- **Four Pluggable Studios (`@ferro/design-studio@1`):** Design System Studio, Interactive Prototype Canvas, Multi-Modal Asset Forge (Nano Banana 2D + GPT-6.3 Astra live 3D / Blender / CadQuery), and Decks & Brand Artifacts.
- **Canonical `.ferro-ds/` Bundles + 9 Storage Providers (`@ferro/storage@1`):** W3C DTCG tokens + `@ferro/theme@1` themes + Atomic component specs + 2D/3D assets + SHA-256 `lock.sha256` manifests across Local Vault, Git/GitHub, iCloud, Google Drive, OneDrive, Dropbox, Box, Nextcloud/WebDAV, and S3-Compatible BYO.
- **3rd-Party OAuth Connectors & Claude Design Base Import (`@ferro/design-connector@1`):** PKCE (`S256`) OAuth 2.0 + local MCP pass-through for Claude Design, Figma, and Mobbin — seed any new `.ferro-ds/` from an existing Claude Design system (`fork` or `linked_base`).
- **Transparent Capability Router (`@ferro/ai-capability@1`):** Built on `ferro-harness-detection` and `ferro-acp`, routing specialties automatically (Claude -> UI/Design Eye, Nano Banana -> 2D mockups, GPT-6.3 Astra -> 3D, Mobbin -> patterns, Ollama -> offline fast edits) with a user-configurable **Auto-Parallel** vs. **Director** execution switch.
- **Always-On Quality & Taste Gates (`@ferro/design-gate@1`):** Deterministic `UiAuditVisitor` (Anti-AI-Slop) + WCAG 2.1 AA/AAA contrast TCK + optional Claude Design Eye critique & Mobbin reference lookup.
- **Universal Plugin (`ferro-designer@helms-ai`):** `1:1 CLI == stdio MCP` with AI-native discovery (`help --json`, `help --llms`) and fail-closed process policy (`read_only_default: true`).
- **3-Pillar Generative UI (`@ferro/gen-ui@1`):** In-studio Generative Tweak Consoles, SEP-1865 MCP App agent widgets, and exportable `gen-ui-catalog.json` verified for `Chat Inline (360px)` and `Side Pane` containers.

## Quickstart (Day-0 Pure-Ferro Core)

```sh
# Check, test, and build the pure-Ferro core
ferro check --json .
ferro test .
ferro build src -o target/release/ferro-designer-core

# AI-native discovery
target/release/ferro-designer-core status --json
target/release/ferro-designer-core help --json
target/release/ferro-designer-core help --llms
```

## Documentation

- [Product Plan & Visual Pipeline](docs/PLAN.md)
- [GitHub Auth, Orgs & Multi-Repo Projects](docs/PROJECTS_AND_GITHUB.md)
- [Technical Architecture](docs/ARCHITECTURE.md)
- [Design System Bundle & Exporter Spec](docs/DESIGN_SYSTEM_SPEC.md)
- [Capability Router & Execution Modes](docs/CAPABILITY_ROUTER.md)
- [Live-Streaming Asset Forge](docs/ASSET_FORGE.md)
- [3rd-Party OAuth Connectors & Claude Design Import](docs/CONNECTORS.md)
- [Storage Providers & OAuth Specification](docs/STORAGE_PROVIDERS.md)
- [Universal Plugin, Quality Gates & AI-Native CLI/MCP](docs/AI_AND_MCP.md)
- [Generative UI Specification (`@ferro/gen-ui@1`)](docs/GEN_UI.md)
- [Logo, Branding & Theme Guide](docs/BRANDING.md)
- [Visual Mockups & Interactive Prototype](docs/MOCKUPS.md)

## Procedure & Status

| Phase | Deliverable | Status |
| :---: | :--- | :---: |
| **1** | Repo bootstrap, canonical `docs/`, Rulebook, Day-0 pure-Ferro core, CI | **Done (`Helms-AI/ferro-designer`, public)** |
| **2** | Branding (4 Nano Banana icon concepts, wordmarks, tray glyphs -> lock) | **Locked (Concept A — Bezier)** |
| **3** | Nano Banana visual UI mockups for core studios & sheets | **Done (6 concepts approved)** |
| **4** | Clickable interactive mockup (`mockups/index.html`, 9 surfaces, 6 themes, Gen UI) | **In Review** |
| **5** | Pure-Ferro MVU core, 6 contracts/TCKs, `.ferro-ds/` compiler, Router | Pending Phase 4 |
| **6** | Native macOS SwiftUI 6 Studio (`FerroDesigner.app`) + Universal Plugin | Pending Phase 5 |
| **7** | Windows/Linux parity hosts, `Helms-AI/marketplace` release & dogfooding | Pending Phase 6 |
