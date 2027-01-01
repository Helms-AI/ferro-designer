# Asset Forge

Describe an object, and get a 2D drawing or a 3D model in your colors.

## Turn it on

Making assets starts an agent on your Mac, so it is off at first. Turn on local asset generation in Settings, CLI/MCP, or start the command with `--allow-local-3d-tools`.

## Make something

```sh
fd forge --prompt "a steel bollard with a rope around it" --allow-local-3d-tools
```

You need Claude Code, Codex or Ollama. A 3D model is built from simple parts: boxes, balls, cylinders, cones, rings, pyramids and capsules. It suits icons and product shapes, not people or animals.

## Watch a model take shape

With a streaming version of Claude Code, the viewer shows a scaffold, then geometry, materials and finally the editable model. Try a different camera or turn on the turntable while it builds. Cancel returns you to the previous asset. Codex and Ollama show the result when the answer finishes.

Select one of the four passes below a finished model to inspect it. You can adjust height, rounding, glow and the spacing between parts.

## Refine and export

Choose **Refine…** to describe a change. The first version stays in history. **Promote to System** keeps the asset in the design system for the color mode on display.

Choose **Export…** to save a file. For a 3D model, choose USDZ for Quick Look, GLB for the web or Blender, or JSON for Designer’s scene data. Drawings export as SVG or JSON. Pictures export as PNG, JPG or AVIF.

Each mesh file includes the finished model with your slider settings, even when you’re inspecting an earlier pass. Each part has one color and keeps its material. The viewer’s lights, camera and turntable stay behind, so lighting can look different in another app.

An agent can use `forge_asset_export` with `format` set to `usdz` or `glb`. The default for 3D is `json`.

We didn’t test making an asset for these pages.
