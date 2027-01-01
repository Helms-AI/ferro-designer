# Capability Router & Execution Modes

Ferro Designer transparently orchestrates whichever AI harnesses, models, and MCP servers are installed on the user's machine—with zero required API keys and full user control.

## 1. Discovery & Transport Stack

- **Discovery (`Helms-AI/ferro-harness-detection`, `@ferro/harness-discovery@1`):** Reads live installed harnesses, CLIs, desktop apps, MCP server names, and local models from `~/.config/harness-detection/` and live system scans. **Security boundary:** Never reads API keys, auth tokens, `.env` files, or MCP `env` maps.
- **The Assistant's model menu:** The Assistant dock is available on every screen. Its model menu lists **Auto** first, then the models that each installed harness reports. The models stand under their provider's name (`Anthropic`, `Local (Ollama)`, `OpenAI`), providers in alphabetical order and the newest model first. A provider whose models the Assistant cannot run, such as Google, is not listed.
- **Transport (`Helms-AI/ferro-acp`, `@ferro/acp-transport@1`):** Dispatches typed tasks over ACP JSON-RPC 2.0 NDJSON stdio, streaming CLI adapters (`claude`, `codex`), registered MCP tools (e.g., Nano Banana / image generation, Mobbin MCP), or local Ollama `/api/chat`.

### Who answers a prompt: Auto, or the model you choose

- **Auto:** the Router picks. It reads the prompt, decides the kind of work and sends the prompt to the provider that the matrix below names for that kind. In Auto-Parallel mode, a prompt that names several kinds of work gets one reply for each kind. A model the Router picks runs at its harness's default effort. A new install starts on Auto.
- **A model you choose:** that model answers every prompt, once, whatever the kind of work, at the effort you set.
- Each reply names the model that answered.
- Work that has its own kind, such as Asset Forge generation and Visual Critique, stays with the Router's provider for that kind. When the model you chose belongs to that provider, this work uses it too.
- A chosen model that its harness no longer reports gives way to Auto.
- `model_select` takes `model=auto` or a model ID. `studio_state_get` reports `auto` or the chosen model.

## 2. Default Capability Routing Matrix

| Capability Specialty | Default Primary Provider | Fallback Chain | Output Contract |
| :--- | :--- | :--- | :--- |
| **`ui_design_eye`** | Claude (`claude` / ACP) | Local Ollama vision/text -> Static rules only | Critique items + `FERRO_PROPOSAL` patches |
| **`token_architecture`** | Claude (`claude` / ACP) | Codex -> Local Ollama | W3C DTCG JSON + `@ferro/theme@1` `.ferro` |
| **`frontend_codegen`** | Claude (`claude` / ACP) | Codex -> Antigravity | React/Tailwind, HTML/CSS, SwiftUI, `ferro-ui` |
| **`mockup_2d_image`** | Nano Banana (image-gen / Antigravity / Gemini) | Local image model -> Placeholder SVG poster | PNG/WebP/SVG + seed & prompt receipt |
| **`model_3d_spatial`** | GPT-6.3 Astra (OpenAI / Codex) + Blender / CadQuery | Astra procedural Three.js/WebGPU -> Static poster fallback | `.glb`, `.usdz`, or Three.js/WebGPU module |
| **`pattern_reference`** | Mobbin MCP (when installed) | Built-in `ferro-ui` exemplar library | Ranked real-app flow/screen references |
| **`offline_fast_edit`** | Local Ollama (`qwen3.8` / `qwen2.5vl`) | Deterministic local transforms | Fast offline rewrites, copy & contrast fixes |

## 3. Inspectable & Editable Router UI

- Displays every specialty with live availability (`Ready`, `Missing`, `Offline`), active provider selector, reorderable fallback chain, and concise inline reason when a capability is unavailable (never a silent dead button).
- **Per-Element Provenance Attribution:** Every screen section, token group, 2D visual, and 3D object records its generating provider, timestamp, and seed in `.meta.json`, surfaced as quiet supporting text in the inspector (respecting the `<= 1` status + `<= 1` tag badge budget).

## 4. User-Configurable Execution Mode Switch

A segmented switch in the composer toolbar sets the default execution mode (overridable per prompt):

### Auto-Parallel Mode (`auto_parallel`)
1. An EIP **Splitter** decomposes a multi-modal prompt into independent typed subtasks (`token_architecture` / `frontend_codegen` -> Claude, `mockup_2d_image` -> Nano Banana, `model_3d_spatial` -> GPT-6.3 Astra).
2. Subtasks execute **concurrently** with live per-lane streaming progress.
3. An EIP **Aggregator** assembles results onto the live canvas and runs one combined quality-gate sweep (`UiAuditVisitor` + WCAG AA + optional Design Eye).

### Director Mode (`director`)
Runs a gated, sequential 4-stage pipeline where each stage pauses for **Preview / Tweak / Approve** before invoking the next specialist:
1. **Stage 1:** Brief & Tokens (Claude)
2. **Stage 2:** 2D Concepts & Mood (Nano Banana)
3. **Stage 3:** 3D Objects & Shaders (GPT-6.3 Astra + optional Blender/CadQuery)
4. **Stage 4:** Interactive Prototype & Quality Audit (Claude + `UiAuditVisitor` / WCAG AA)

## 5. Multi-Modal 3D Pipeline Details

- **Web-Native Path:** GPT-6.3 Astra generates procedural Three.js / WebGPU components, custom GLSL/WGSL shaders, PBR materials, and lighting rigs directly inside the canvas.
- **Native Mesh Path:** When local **Blender** or **CadQuery** is installed and `--allow-local-3d-tools` is enabled, Astra scripts modeling, renders inspection views, optimizes polycount/topology, and exports editable `.glb` and `.usdz` assets.
