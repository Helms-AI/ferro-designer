# Install Ferro Designer

Add the tools to your coding agent, or build the Mac app.

Both are for a Mac with Apple silicon and macOS 14 or later.

## The tools, for Claude Code

```sh
claude plugin marketplace add Helms-AI/ferro-marketplace && claude plugin install ferro-designer@ferro
```

This gives your agent all 147 tools. It doesn’t include the app, so the tools that need an open window return an error.

## The app

There is no ready-made download. You need [Ferro](https://github.com/Helms-AI/ferro) and Xcode. Then one line gets the source and builds the app:

```sh
mkdir ferro-src && cd ferro-src && git clone --depth 1 -b v0.3.0 https://github.com/Helms-AI/ferro-designer.git && git clone --depth 1 -b v0.3.0 https://github.com/Helms-AI/ferro-web.git && FERRO_BIN="$(command -v ferro)" sh ferro-designer/scripts/bundle-macos.sh
```

Then open it:

```sh
open ferro-designer/dist/FerroDesigner.app
```

`ferro-web` has to sit beside `ferro-designer`, because the app uses it for sign-ins. The script signs the app with your own developer certificate if you have one.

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

It prints `ferro-designer 0.3.0`.

## What else it uses

- **`gh`**, the GitHub command, signed in. Only for linked repositories and pull requests.
- **A coding agent or Ollama.** Only for the assistant, Asset Forge and the written part of a critique.
