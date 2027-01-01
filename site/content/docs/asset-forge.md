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

## Then

- **Change it:** say what should be different. The first version stays in the history.
- **Keep it:** attach it to the design system, with a light and a dark version.
- **Use it:** export SVG for 2D, or JSON for 3D, to a file or a linked repository.

We didn’t test making an asset for these pages.
