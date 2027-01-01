# Install Ferro Designer

Add the tools to your coding agent, or build the Mac app.

Both are for a Mac with Apple silicon and macOS 14 or later.

## The tools, for Claude Code

```sh
claude plugin marketplace add Helms-AI/ferro-marketplace && claude plugin install ferro-designer@ferro
```

This gives your agent all 183 tools. It doesn’t include the app, so the tools that need an open window return an error.

## The app

The [v0.4.0 release](https://github.com/Helms-AI/ferro-designer/releases/tag/v0.4.0) includes separate Mac app, core and plugin archives with SHA-256 checksums. The Mac app is not notarized by Apple.

To build locally, install [Ferro 0.5.2](https://github.com/Helms-AI/ferro/releases/tag/v0.5.2) and Xcode. Keep the three checkouts side by side so Swift can find Ferro UI and Ferro Web.

```sh
mkdir ferro-src && cd ferro-src
git clone --depth 1 -b v0.4.0 https://github.com/Helms-AI/ferro-designer.git
git clone --depth 1 -b v0.7.3 https://github.com/Helms-AI/ferro-ui.git
git clone --depth 1 -b v0.3.0 https://github.com/Helms-AI/ferro-web.git
FERRO_BIN="$(command -v ferro)" CODESIGN_IDENTITY=- sh ferro-designer/scripts/bundle-macos.sh
open ferro-designer/dist/FerroDesigner.app
```

This builds the app for local use. It also builds the plugin and its command line tools.

## Another agent

The app’s build also leaves the command at `ferro-designer/plugin/runtime/ferro-designer`. Any agent that speaks the Model Context Protocol can start it:

```json
{
  "mcpServers": {
    "ferro-designer": {
      "command": "/path/to/ferro-src/ferro-designer/plugin/runtime/ferro-designer",
      "args": ["mcp"]
    }
  }
}
```

## Check that it works

```sh
ferro-designer/plugin/runtime/ferro-designer --version
```

It prints `ferro-designer 0.4.0`.

## What else it uses

- **`gh`**, the GitHub command, signed in. Only for linked repositories and pull requests.
- **A coding agent or Ollama.** Only for the assistant, Asset Forge and the written part of a critique.
