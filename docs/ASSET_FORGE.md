# Live-Streaming Asset Forge Architecture (`studio-asset-forge`)

The **Asset Forge** streams 2D concepts, PBR textures, and parametric 3D objects directly into an interactive viewport **as they are being generated**—never blocking behind a blank spinner.

## 1. Four-Stage Progressive Streaming Pipeline

| Stage | Target Latency | Producer | What Appears Live in the Viewer |
| :---: | :---: | :--- | :--- |
| **1. Spatial Scaffold** | `< 1s` | GPT-6.3 Astra | Parametric wireframe + dimensional bounding cage immediately orbitable in 3D |
| **2. Live Geometry** | `2–8s` | Astra 6.3 (Three.js / WebGPU or local Blender / CadQuery) | Solid chamfered meshes hot-swap into the scene without resetting the user's camera orbit |
| **3. Palette-Locked PBR Maps** | Parallel | Nano Banana | Seamless Albedo, Roughness, Metallic, and Normal textures seeded strictly from `.ferro-ds/` tokens |
| **4. Parametric Binding** | Instant | Automatic schema extractor | Tailored live controls (`Profile Height`, `Chamfer / Bevel`, `Seam Glow`, `Explode Layers`, `Turntable`) bound to semantic tokens (e.g., `Seam Color -> --color-accent`) |

## 2. Advanced Viewport Capabilities

- **Render Pass Switcher:** `PBR` | `Wireframe` | `Clay` | `Normals` | **`Split 2D/3D`** (draggable wipe line comparing Nano Banana's 2D concept pass on the left against Astra 6.3's live 3D render on the right).
- **Camera Presets:** `Iso`, `Front`, `Top`, and smooth `Turntable` auto-orbit.
- **Live Pass Filmstrip (`v1`–`v4`):** Every stage snapshots into the bottom strip so users can scrub back, compare, or branch from any intermediate pass.
- **Direct Design System Binding:** Switching the active `@ferro/theme@1` palette immediately updates emissive seams, lighting mood, and 2D backdrop tokens across the 3D scene.

## 3. Seamless Assistant Integration

Sending a prompt from the **global bottom AI bar** while on **Asset Forge** routes directly through the live-streaming forge pipeline (`Nano Banana` for 2D textures/concepts + `GPT-6.3 Astra` for 3D geometry/shaders), updating the live viewport and appending a provenance receipt card in the expandable assistant drawer.
