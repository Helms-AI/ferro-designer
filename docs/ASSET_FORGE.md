# Asset Forge

Asset Forge shows one generated asset in a full-width viewer. You describe the asset to the Assistant; the screen has no prompt box of its own.

## How it works

1. **Describe it in the Assistant**, for example "A brushed titanium desk lamp with a warm amber glow" or "A minimal geometric logo mark".
2. **A model generates it.** The Router names the provider for 2D and for 3D work (see `CAPABILITY_ROUTER.md`). The app calls the `claude` or `codex` command line tool, or a local Ollama. The instruction carries the tokens of the active design system, and the viewer says which system and which colour mode the asset follows. While the model works, a status line names it and has a **Cancel** button.
3. **The viewer shows the answer.** A model returns one of two kinds:

   | Kind | What the model returns | How it shows |
   | :--- | :--- | :--- |
   | `scene3d` | A list of parts. Each part is a basic shape (`box`, `sphere`, `cylinder`, `cone`, `torus`, `pyramid`, `capsule`, `plane`) with a colour, metalness, roughness, glow, chamfer and opacity | `SceneKit` draws the parts under four lights. Drag to orbit, scroll to zoom. A bar under the viewer sets the view mode, the camera and the turntable |
   | `visual2d` | One SVG | A web view that can load nothing from outside the SVG |

4. **Refine it.** A follow-up prompt, or one of up to three suggestions under the viewer, generates a changed version. Each version is saved as a new asset. Undo takes a generation back.

When no harness is installed, or the answer is neither a scene nor an SVG, generation fails with a message and **Retry**. The app makes no placeholder asset.

## The buttons over the viewer

| Button | What it does |
| :--- | :--- |
| **History (n)** | Lists the generated assets, newest first, each marked `3D` or `2D`. Choosing one shows it |
| **Refine…** | Starts a guided refinement of the asset on show |
| **Promote to System** | Saves the asset into the `assets/` folder of the active design system, for the colour mode on show |
| **Export to Repo…** | Writes the asset into the assets folder of a linked repository's local checkout. It opens no pull request |
| **Export** | Saves a file: SVG for a 2D asset, JSON for a 3D scene |

## The bar under a 3D asset

The bar changes how the asset is shown, not the asset. A 2D asset has no bar.

| Control | What it does |
| :--- | :--- |
| **View: PBR** | Shows each part with its own colour, metalness, roughness, glow and opacity |
| **View: Wireframe** | Shows only the edges of each mesh, in one colour |
| **View: Clay** | Gives every part the same matte colour, so that only the shape shows |
| **View: Normals** | Colours each surface by the way it faces the camera: right is red, up is green, towards you is blue |
| **Camera: Iso, Front, Top** | Moves the camera to that side, far enough to show the whole asset. Press one again to bring back a camera you dragged away |
| **Turntable** | Turns the asset slowly. A new asset starts turning when the model asked for it |

A new asset is shown from the camera the model gave it. The view mode stays as you set it.

## The four controls of a 3D asset

Under the bar, four sliders change the asset itself. The viewer follows a slider while you move it. The change is saved with the asset when you let go. A change made with the arrow keys or VoiceOver is saved a moment after the last step.

| Control | Range | What it does |
| :--- | :--- | :--- |
| **Profile Height** | 50% to 200% | Makes the whole asset lower or taller. Its width and depth stay |
| **Chamfer** | −100% to +100% | Rounds the edges of every `box` part. −100% gives sharp edges, +100% the roundest edge the part allows |
| **Seam Glow** | −100% to +100% | Dims or brightens every part that has a glow colour. −100% turns the glow off |
| **Explode Layers** | 0% to 100% | Moves the parts apart from their common centre, up to 2.5 times as far |

- **A control with nothing to act on shows its reason in place of the slider.** For example, `Seam Glow` says "No part has a glow colour".
- **Reset** returns all four to the asset as the model generated it.
- **Each asset keeps its own values.** History shows an asset with the values you gave it.
- **Exports and promotion use the asset as shown.** `Export`, `Export to Repo…` and `Promote to System` write the scene with your values worked in. History keeps the generated scene, so Reset still works.
- **Undo does not take a slider change back.** Use Reset.

## Not built

- Staged streaming of a 3D object while it is generated.
- A `Split 2D/3D` view.
- A version filmstrip. History is a list.
- Mesh files. A 3D asset is a scene of basic shapes, saved as JSON. The app writes no `.glb` or `.usdz` file and runs no Blender or CadQuery.
- Raster images. A 2D asset is always an SVG.

## Tools

| Tool | What it does |
| :--- | :--- |
| `forge_object_3d` | Generates a 2D or 3D asset and saves it to the history |
| `forge_asset_refine` | Generates a changed version of an asset and saves it as a new asset |
| `forge_refinements_list` | Suggests next steps for an asset |
| `forge_status`, `forge_cancel` | Says whether an asset is being generated; stops the generation |
| `forge_asset_list`, `forge_asset_get`, `forge_asset_select` | Lists the assets, returns one with its SVG or scene, shows one on the screen |
| `forge_viewport_set` | Sets the view mode, the camera side and the turntable of the 3D viewport in the running app |
| `forge_tuning_set` | Sets `profile_height`, `chamfer`, `seam_glow` and `explode_layers` of a 3D asset, or resets them. It saves the values with the asset and names each control the asset gives nothing to act on |
| `forge_asset_attach` | Adds an asset to a design system's bundle |
| `forge_asset_export_repo` | Writes an asset into a linked repository's local checkout |
| `forge_asset_export` | Exports an asset to a file. For a picture, `crop` keeps one part, `cut_out` removes a green background, and `unlit` keeps only the light of a scene as a mask |

Generation from the command line or MCP is off until you turn on local asset generation (see Process-Level Safety Boundaries in `AI_AND_MCP.md`).
