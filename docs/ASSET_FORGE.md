# Asset Forge (`studio-asset-forge`)

The **Asset Forge** is a distraction-free, full-bleed interactive viewer paired directly with the **global AI assistant chat**—zero parameter sidebars, zero preset toolbars, and zero filmstrip clutter.

## How It Works
1. **Describe what you want in chat** (e.g., *"A brushed titanium desk lamp with warm amber glow"* or *"A minimal geometric logo mark for Ferro"*).
2. **The selected installed harness generates the object live** (`Claude Code`, `Codex`, `Ollama`, or local fallback synthesis) using structured JSON output.
3. **The viewer renders the result immediately:**
   - **3D objects (`scene3d`):** Native `SceneKit` multi-part geometry (`box`, `sphere`, `cylinder`, `cone`, `torus`, `pyramid`, `capsule`, `plane`) with PBR materials, studio lighting, drag-to-orbit, and scroll-to-zoom.
   - **2D visuals & mockups (`visual2d`):** Sandboxed `WKWebView` displaying crisp vector SVG/HTML centered on the active theme canvas.
4. **Iterate conversationally:** Follow-up messages refine or replace the displayed object in place, with full `Cmd+Z` / `Shift+Cmd+Z` undo/redo.
