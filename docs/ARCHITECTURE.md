# Technical Architecture

Ferro Designer is a macOS app written in Swift, with a small core written in Ferro. It uses no Electron and no garbage-collected runtime.

## 1. The Programs

| Program | Role | Source |
| :--- | :--- | :--- |
| **`ferro`** | The Ferro compiler. Not part of this repository | `Helms-AI/ferro` |
| **`ferro-designer-core`** | The core: the app's model, seven contracts with their checks, the palette audit and the help manifest | `src/` (Ferro) |
| **`FerroDesigner.app`** | The app | `hosts/macos-swiftui/Sources/FerroDesigner` (SwiftUI) |
| **`ferro-designer`** | The command line tool and the stdio MCP server | `hosts/macos-swiftui/Sources/FerroDesignerCli` (Swift) |

**Most features are in Swift.** The library `FerroDesignerKit` holds the studio's state, every tool and the services behind them: GitHub, sync, run, import, export, the Assistant. The app and the command line tool both use it. The core is about 2,400 lines of Ferro. The app asks it for the status, the contract checks, the audit of the built-in palettes and the help manifest, and tells it which screen and palette are on show.

Windows and Linux are **not built**. `hosts/windows-winui3` and `hosts/linux-gtk4-wayland` each hold a window with four navigation buttons, an empty stage and a prompt row, a bridge that starts the core, and a list of storage names. They have no screens, no sign-in and no secret store.

## 2. How the Parts Talk

```text
FerroDesigner.app (SwiftUI)            ferro-designer (CLI, stdio MCP)
        │                                       │
        └──────────── FerroDesignerKit ─────────┘
                      state, tools, services
                        │              │
      Unix socket, one per data folder │
      (the CLI sends a call to the     │ JSON lines over stdio
       open app)                       │
                               ferro-designer-core (Ferro)
```

- **One tool catalog.** `StudioCapabilityCatalog` declares every tool once. The Assistant, the command line and MCP call the same tools (see `AI_AND_MCP.md`).
- **The open app answers for its data folder.** A call from the command line or MCP goes to the app over a Unix socket when the app is open, so the change shows at once. When the app is closed, the tool loads the saved data, runs and saves.
- **Data is files on this Mac.** The data folder is `~/Library/Application Support/FerroDesigner`, or the folder in `FERRO_DESIGNER_DATA_DIR`. It holds the design systems as `.ferro-ds` bundles, `projects.json`, `settings.json`, the Asset Forge history, the retry list of failed syncs and the audit log `audit.jsonl`.
- **Sign-ins are in Keychain**, through the sign-in engine of `Helms-AI/ferro-web` (see `CONNECTORS.md`).

## 3. What Draws the Window

- **Every screen is SwiftUI**, with controls and the Assistant panel from Ferro UI's Swift package.
- **Three embedded views:**
  - `WKWebView` shows the page of the app that App Designer runs.
  - `WKWebView` shows a 2D asset. It can load nothing from outside the SVG.
  - `SceneKit` shows a 3D asset. `FerroDesignerKit` builds the scene (`ForgeSceneRig`), so that a test can draw it off screen.
- **Not built:** a renderer for native Ferro UI apps inside the tab, Three.js or WebGPU scenes, and `RealityKit` previews of mesh files.

## 4. The Core's Contracts

The core defines seven contracts as Ferro traits, each with a set of checks. `ferro-designer tck --json` runs all 22 checks.

| Contract ID | What the core holds for it | Checks |
| :--- | :--- | :---: |
| **`@ferro/design-studio@1`** | Four studio records: design system, app designer, asset forge, decks and brand | 3 |
| **`@ferro/ai-capability@1`** | Five provider records and a router over them | 4 |
| **`@ferro/design-connector@1`** | Three connector records | 3 |
| **`@ferro/storage@1`** | A local vault provider and a retry list | 3 |
| **`@ferro/design-exporter@1`** | One exporter for the core's export targets | 3 |
| **`@ferro/design-gate@1`** | A static audit gate and a WCAG contrast gate | 2 |
| **`@ferro/gen-ui@1`** | A validator for widget definitions | 4 |

- **The app's services are Swift types of their own.** They are not providers of these contracts, and the app loads no plugin through them.
- **The core's records name more than the app has.** The core lists a decks studio and providers for image and mesh generation. The app has neither. The other documents say what the app has.

## 5. Patterns in the Code

- **One catalog of commands.** Each tool is a value with a name, its inputs and a handler. The same value serves the Assistant, the command line and MCP.
- **Snapshots for undo.** The studio saves a snapshot before a change. Undo and redo restore one.
- **A router by content.** The Router reads the prompt and sends it to the provider for that kind of work (see `CAPABILITY_ROUTER.md`).
- **A log beside every call.** Each tool call is appended to `audit.jsonl` with its secrets removed.
- **A list for failed deliveries.** A storage sync that fails waits on a saved list until it is retried (see `STORAGE_PROVIDERS.md`).
- **Services behind protocols.** Process runs, GitHub, detection and sign-in each stand behind a Swift protocol, so tests replace them with fakes.

## 6. Repository Layout

```text
ferro-designer/
├── VERSION, CHANGELOG.md, README.md
├── package.ferro, package.lock    # the core's package and its pinned dependencies
├── plugger.lock.example
├── .github/workflows/ferro.yml    # CI
├── src/                           # the core (Ferro)
├── tests/                         # the core's tests (Ferro)
├── hosts/
│   ├── macos-swiftui/             # the app and the command line tool (Swift)
│   ├── windows-winui3/            # a window shell; not an app
│   └── linux-gtk4-wayland/        # a window shell; not an app
├── plugin/                        # the plugin for AI coding tools
├── ferro.product.json             # what ferro-kit builds, tests and releases
├── docs/                          # these documents
├── branding/                      # app icon, wordmarks, icon concepts
└── mockups/                       # early concept pictures and a browser prototype
```
