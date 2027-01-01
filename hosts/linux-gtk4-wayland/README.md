# Ferro Designer — Linux GTK4 Shell (`linux-gtk4-wayland`)

**Not an app yet.** This folder holds the start of a Linux host. The macOS app in `hosts/macos-swiftui` is the only Ferro Designer you can use.

## What is here

| File | Content |
| :--- | :--- |
| `ferro_designer_gtk4.py` | A GTK4 window with four navigation buttons, a label where the stage will be, and a prompt row. No screen is drawn behind the buttons |
| `ferro_core_bridge.py` | Starts `ferro-designer-core` and exchanges JSON lines with it. Also reads the list of installed harnesses |
| `storage_and_connectors.py` | A list of eight storage names, a PKCE verifier and challenge pair, a filter that removes secrets from text, and a saved retry list |
| `test_linux_host.py` | Five unit tests for the two helper files |
| `meson.build` | The build description |

## Not built

- The screens: Projects, Design System, App Designer, Asset Forge and Settings.
- The Assistant. The prompt row sends nothing to a model.
- A `WebKitGTK` stage.
- Sign-in, and a secret store through `libsecret`.
- Storage sync. The eight storage names have no code behind them.
- A socket for the command line tool and MCP.

## Run the tests

```sh
python3 -m unittest hosts/linux-gtk4-wayland/test_linux_host.py
```

The tests need no GTK. One of them runs only when a built `ferro-designer-core` is present.
