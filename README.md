# Ferro Designer

Ferro Designer is a macOS app that keeps a design system, syncs it to GitHub repositories by pull request, runs a linked app to show the design on it, and generates 2D and 3D assets. It works with the AI command line tools already on your Mac and needs no API key of its own. It is built on **Ferro** and **Ferro UI**, without Electron.

Version 0.5.0 brings the preview browser into App Designer. Share a design brief with your agent, compare directions, export a portable theme and save 3D models as USDZ or GLB. See the [release downloads](https://github.com/Helms-AI/ferro-designer/releases/tag/v0.5.0) and [known limits](#not-built).

## What the app does

| Screen | What you can do |
| :--- | :--- |
| **Projects** | Bind one design system to many GitHub repositories. Link, clone or create a repository. Review token differences and open a sync pull request |
| **Brand** | Save marks, wordmarks, app icons and character references with the design system. Check them at different sizes on light and dark backgrounds |
| **Knowledge** | Search design lessons and keep a record of the choices you tried |
| **Design System** | Edit a design system in 17 sections, from colours and typography to components, guardrails and microcopy. Tokens have three tiers (primitive, semantic, component) and light and dark values. Check contrast against the system's WCAG and APCA limits, cut a versioned release, and export to 12 formats |
| **App Designer** | Run a linked repository's web app inside the tab. Switch between the site as it is (`Before`) and the site with the project's design system applied (`After`). Inspect elements, place components on a page, and write the components into the repository by pull request |
| **Asset Forge** | Describe a 3D object or a 2D visual to the Assistant. A model returns a scene of basic shapes or an SVG, and the viewer shows it. With `claude`, a 3D asset is built in the viewer while the answer arrives, part by part and stage by stage. Look at a 3D asset as `PBR`, `Wireframe`, `Clay` or `Normals`, from the `Iso`, `Front` or `Top` camera, on a turntable. Step through its four passes, `v1` to `v4`, from the bare scaffold to the finished asset. Change its height, edge rounding, glow and the spread of its parts with four sliders. Refine it with a follow-up prompt, which starts from the pass on show. Keep it in the design system, or export it: a 3D asset as a `.usdz` or `.glb` mesh file |
| **Settings** | **Router**: which installed AI tool handles which kind of work. **Connectors**: sign in to services such as Mobbin. **Storage**: copy a design system to a folder, iCloud Drive or an endpoint. **CLI / MCP & Audit**: safety switches and the audit log |

- **[Create a portable theme](docs/COMMUNITY_THEMES.md)** from the current design system. Review its exact contents, save it locally or send it to a configured registry for review. Editor appearance stays separate from the document.
- **The Assistant is on every screen**, docked at the bottom, left or right. It changes the studio through the same tools you have. Its model menu lists **Auto** and the models of the installed `claude` and `codex` command line tools and of a local Ollama. See `docs/CAPABILITY_ROUTER.md`.
- **Every tool also works from the command line and over MCP.** `ferro-designer capabilities --json` lists them, and `ferro-designer mcp` serves them to an agent over stdio. `plugin/` packages this for Claude Code, Codex, Antigravity and Cursor. See `docs/AI_AND_MCP.md`.
- **GitHub goes through `gh`.** The app uses the account the GitHub command line tool is signed in to. It stores no GitHub token.
- **Other sign-ins are kept in the macOS Keychain.** Secrets are removed from logs and tool results. Network steps for command line and MCP callers are off until you turn them on.

## Not built

- **Windows and Linux apps.** `hosts/windows-winui3` and `hosts/linux-gtk4-wayland` each hold a small window shell with no screens behind it.
- **Showing an app with its own window inside App Designer.** Swift, Xcode and Ferro apps start and stop from the tab, and open in their own window.
- **Asset Forge beyond the viewer.** Only `claude` gives a 3D asset stage by stage: `codex` and Ollama answer in one piece. There is no `Split 2D/3D`. A 3D asset is a scene of basic shapes: its mesh files hold those shapes with one colour each, not a sculpted mesh and no textures.
- **Sign-in to storage services.** Google Drive, Dropbox, OneDrive and Box have no storage provider, and the two endpoint providers send no credentials. See `docs/STORAGE_PROVIDERS.md`.
- **Sign-in to Google Drive, Dropbox, OneDrive, Figma and Canva as connectors**, in a build without registered apps. See `docs/CONNECTORS.md`.
- **Import from Figma, and reading Claude Design online.** A design system comes in from files on this Mac: a Claude Design export, a `.ferro-ds` bundle, a DESIGN.md file or a repository's styles.
- **Pulling a design system from storage.** A sync copies one way.
- **Adaptive widgets** (`docs/GEN_UI.md`), brand decks and a menu bar icon.

## Build and run (macOS)

You need:

- macOS 14 or later on Apple Silicon, with Xcode's Swift toolchain.
- The `ferro` compiler on your `PATH`, or its path in `FERRO_BIN`.
- Checkouts of `ferro-ui` and `ferro-web` beside this repository, at the tags that `siblings` names in `ferro.product.json`. Or give their Swift package folders in `FERRO_UI_SWIFT_PATH` (`ferro-ui/hosts/swift-ferro-ui`) and `FERRO_WEB_SWIFT_PATH` (`ferro-web/hosts/swift`).
- [ferro-kit](https://github.com/Helms-AI/ferro-kit), which builds, tests and packages the app and the plugin.

```sh
ferro-kit build
open dist/ferro-designer/FerroDesigner.app
```

The build is signed for this Mac only. Releases are signed in CI.

To run a second copy beside the normal app, give it a name: `ferro-kit build --name "Designer Scan"`. It has its own data folder and keychain entry.

### Try it without your saved sign-ins

Three variables keep a run away from your real data:

| Variable | Effect |
| :--- | :--- |
| `FERRO_DESIGNER_SECRETS=memory` | Keeps every secret in memory. The run reads nothing from Keychain and writes nothing to it |
| `FERRO_WEB_CONNECTORS_DIR=<folder>` | Keeps connector accounts and added services in that folder |
| `FERRO_DESIGNER_DATA_DIR=<folder>` | Keeps design systems, projects and logs in that folder |

```sh
FERRO_DESIGNER_SECRETS=memory \
FERRO_WEB_CONNECTORS_DIR=/tmp/ferro-designer-try/connectors \
FERRO_DESIGNER_DATA_DIR=/tmp/ferro-designer-try/data \
dist/ferro-designer/FerroDesigner.app/Contents/MacOS/FerroDesigner
```

`FERRO_DESIGNER_BACKGROUND=1` opens the app behind your other windows. Use it for a copy that only an agent works with.

Any value of `FERRO_DESIGNER_SECRETS` other than `keychain` means memory, so a mistyped value never reaches Keychain. The Connectors screen says when secrets are in memory.

The run still uses the command line tools you are signed in to, such as `gh` and `claude`.

## What is in the repository

| Folder | Content |
| :--- | :--- |
| `src/`, `tests/` | The core, written in Ferro: the app's model, seven contracts and their checks. `ferro-designer tck --json` runs the 22 checks |
| `hosts/macos-swiftui/` | The app and the `ferro-designer` command line tool, written in Swift. The app's features are here |
| `hosts/windows-winui3/`, `hosts/linux-gtk4-wayland/` | Window shells. Not an app yet |
| `plugin/` | The plugin `ferro-designer` for AI coding tools: its manifests, the MCP settings and a skill |
| `docs/` | One document for each part of the app. `PLAN.md`, `MOCKUPS.md` and `GEN_UI.md` describe a plan, not the app, and say so at the top |
| `mockups/`, `branding/` | Early concept pictures, a browser prototype, the app icon and the wordmarks |

## Checks

```sh
node .rules/sync.mjs --check
ferro check --json --target macos-arm64 .
ferro test .
swift test --package-path hosts/macos-swiftui
# The same tests in three groups at once, as CI runs them
mkdir -p .build && ferro build .dev -o .build/ferro-designer-dev && .build/ferro-designer-dev test macos
python3 -m unittest hosts/linux-gtk4-wayland/test_linux_host.py
```

`swift test` needs the `ferro-ui` and `ferro-web` checkouts named under Build and run.

The Swift tests keep to throwaway folders. They do not write to your data folder, run your `gh` or open your browser. A test builds its store with `StudioStore.isolated` and starts the command line program with `ContainedCommandLine`; `TestIsolationTests` fails when a test does it another way. On a Mac with saved sign-ins, still run the tests with `FERRO_DESIGNER_SECRETS=memory`.

The interface tests, in `Tests/FerroDesignerKitTests/Interface/`, run the app's own screens in a window that is never shown. They read each screen and press its controls through the accessibility tree of the test process, so they need no permission and put nothing on your screen. They walk the main path of each tab, the Assistant and the Settings screens. They leave menus, file panels and the clipboard alone, because those are the real ones.

## License
MIT © Helms AI
