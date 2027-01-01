# Capability Router & Execution Modes

Ferro Designer works with the AI tools that are installed on the Mac. It needs no API key of its own, and it stores none.

## 1. Discovery and How a Model Is Called

- **Discovery:** The app reads the list that `Helms-AI/ferro-harness-detection` keeps in `~/.config/harness-detection/`: the installed harnesses, their models and the names of their MCP servers. It asks a local Ollama for its models at `http://127.0.0.1:11434`, or at the address in `OLLAMA_HOST`. It reads names only: no API key, no token and no `.env` file.
- **The Assistant's model menu:** The Assistant dock is available on every screen. Its model menu lists **Auto** first, then the models that each installed harness reports. The models stand under their provider's name (`Anthropic`, `Local (Ollama)`, `OpenAI`), providers in alphabetical order and the newest model first. A provider whose models the Assistant cannot run, such as Google, is not listed.
- **Three ways to call a model:** the `claude` command line tool, the `codex` command line tool, and the chat address of a local Ollama. Nothing else runs a model. Other harnesses that discovery finds, such as Antigravity or Cursor, show on the Router screen as detected, and no prompt goes to them.

### Who answers a prompt: Auto, or the model you choose

- **Auto:** the Router picks. It reads the prompt, decides the kind of work and sends the prompt to the provider that the matrix below names for that kind. In Auto-Parallel mode, a prompt that names several kinds of work gets one reply for each kind. A model the Router picks runs at its harness's default effort. A new install starts on Auto.
- **A model you choose:** that model answers every prompt, once, whatever the kind of work, at the effort you set.
- Each reply names the model that answered.
- Work that has its own kind, such as Asset Forge generation and Visual Critique, stays with the Router's provider for that kind. When the model you chose belongs to that provider, this work uses it too.
- A chosen model that its harness no longer reports gives way to Auto.
- `model_select` takes `model=auto` or a model ID. `studio_state_get` reports `auto` or the chosen model.

## 2. Default Routing Matrix

The Router decides the kind of work from words in the prompt and from the screen you are on. "shader" or "mesh" means 3D work, for example, and "contrast" or "palette" means token work.

| Kind of work | Default provider | Fallback, in order |
| :--- | :--- | :--- |
| `ui_design_eye` | `claude` | `codex`, `ollama` |
| `token_architecture` | `claude` | `codex`, `ollama` |
| `frontend_codegen` | `claude` | `codex`, `antigravity` |
| `mockup_2d_image` | `antigravity` | `claude`, `codex`, `ollama` |
| `model_3d_spatial` | `codex` | `claude`, `ollama` |
| `pattern_reference` | `mobbin` | `claude` |
| `offline_fast_edit` | `ollama` | `claude`, `codex` |

- **A provider that reports no model is skipped.** The Router takes the first provider of the row that reports one. `mobbin` reports none, so pattern references go to `claude` when it is installed.
- **The app can start only `claude`, `codex` and Ollama.** `antigravity` stands first in the 2D row, and the app cannot start it. Give that row a provider the app can start, with `router_set_override` or on the Router screen.
- **Every kind of work gets the same kind of answer:** text, and calls to the studio's tools. 2D work produces an SVG and 3D work a scene of basic shapes (see `ASSET_FORGE.md`). No provider produces a raster image or a mesh file.

## 3. The Router Screen

**Settings -> Router** shows:

- The harnesses that discovery found, with **Refresh**.
- The model the Assistant uses, with a note when a chosen model overrides Auto, and **Use Auto**.
- One row for each kind of work: its provider, its fallback chain and the model it resolves to. A row with no model the app can run says `Unavailable`.

`router_get` lists the detected harnesses. `router_set_override` changes the provider of one kind of work, and `router_set_mode` changes the execution mode.

**Not built:** a record of the provider, time and seed for each token group or screen section (`.meta.json`), and a fallback chain you can reorder on the screen. A reply and a generated asset name the model that made them.

## 4. Execution Modes

The mode chip in the Assistant's composer and **Settings -> Router** set the mode.

| Mode | What it changes |
| :--- | :--- |
| **Auto-Parallel** (`auto_parallel`) | On Auto, a prompt that names several kinds of work goes to each kind's provider at the same time, and you get one reply for each. A proposal in a reply is applied at once when access is `Unrestricted` or auto-apply is on |
| **Director** (`director`) | One provider answers. A proposal in a reply always waits for **Apply**. With `Workspace` access, each change the Assistant makes through a tool waits for your approval, also when auto-apply is on |

`AI_AND_MCP.md` says under What needs approval which steps wait in every mode.

**Not built:** the four fixed Director stages of the plan (brief, 2D concepts, 3D objects, prototype), and one combined quality check over the replies of a parallel run.

## 5. 3D Work

A 3D asset is a scene of basic shapes that a model describes in JSON. `ASSET_FORGE.md` says what the viewer does with it.

**Not built:** Three.js or WebGPU scenes, shaders, and mesh files made with Blender or CadQuery. The switch `--allow-local-3d-tools` lets command line and MCP callers generate assets. It starts no 3D program.
