# Asset Forge

Asset Forge shows one generated asset in a full-width viewer. You describe the asset to the Assistant; the screen has no prompt box of its own.

## How it works

1. **Describe it in the Assistant**, for example "A brushed titanium desk lamp with a warm amber glow" or "A minimal geometric logo mark".
2. **A model generates it.** The Router names the provider for 2D and for 3D work (see `CAPABILITY_ROUTER.md`). The app calls the `claude` or `codex` command line tool, or a local Ollama. The instruction carries the tokens of the active design system, and the viewer says which system and which colour mode the asset follows. While the model works, a status line names it and has a **Cancel** button.
3. **The viewer shows the answer.** A model returns one of two kinds:

   | Kind | What the model returns | How it shows |
   | :--- | :--- | :--- |
   | `scene3d` | The parts of the object in three stages: `scaffold` (the shape, size and place of each part), `geometry` (its turn and chamfer) and `materials` (its colour, metalness, roughness, glow and opacity). Each part is a basic shape (`box`, `sphere`, `cylinder`, `cone`, `torus`, `pyramid`, `capsule`, `plane`) | `SceneKit` draws the parts under four lights. Drag to orbit, scroll to zoom. A bar under the viewer sets the view mode, the camera and the turntable |
   | `visual2d` | One SVG | A web view that can load nothing from outside the SVG |

4. **Refine it.** A follow-up prompt, or one of up to three suggestions under the viewer, generates a changed version. The model gets the asset on show with the prompt: the parts of a 3D scene, or the SVG. It changes what the prompt names and keeps the rest. Each version is saved as a new asset. Undo takes a generation back.

When no harness is installed, or the answer is neither a scene nor an SVG, generation fails with a message and **Retry**. The app makes no placeholder asset.

## A 3D asset is built while the answer arrives

With `claude`, the answer for a 3D asset arrives piece by piece. The viewer shows each part as soon as the answer gives it:

1. **`v1` Spatial Scaffold.** Each part appears in matte grey, at its place and in its size.
2. **`v2` Live Geometry.** Each part takes its turn and its rounded edges.
3. **`v3` PBR Maps.** Each part takes its surface.
4. **`v4` Parametric Binding.** The answer has ended. The asset is saved, and its four controls appear.

- **The strip of passes marks the stage that arrives.** A stage gets its picture when it is complete. You choose a pass once the asset is complete.
- **The bar under the viewer says how far the answer is**, for example `Claude Sonnet · v2 Live Geometry · 3 of 8 parts`, and has the **Cancel** button. Until the first part is there, a line over the viewer names the model, with the same button.
- **View mode, camera and turntable work while the asset is built.** The finished asset keeps the camera you set.
- **The buttons over the viewer wait until the asset is complete.** They act on a finished asset.
- **Until the first part is there, the viewer shows the asset before it.**
- **Cancel, or an answer that is cut off, leaves no asset.** The viewer shows the asset before it again.
- **`codex` and a local Ollama answer in one piece.** The viewer then shows nothing of the new asset until the whole answer is there. So does a `claude` too old to answer in pieces, and every 2D asset.
- **An answer that gives the parts as one list is still read.**

## A call to `claude` leaves your own setup out

Asset Forge asks `claude` for one answer, with no tools. The call loads nothing of your own Claude Code setup: no MCP servers, hooks, skills, plugins or `CLAUDE.md` files. Your sign-in stays.

- **Why.** An asset needs none of the setup, and `claude` sends all of it to the model with every call. On a Mac with many MCP servers, one call went from about 187,000 input tokens to about 5,600, and the first part came after 2 seconds, not 8.
- **How.** The call passes `--safe-mode` to `claude`.
- **An older `claude`** names the option it does not know, and Asset Forge asks again without it. Without `--safe-mode`, the call passes `--strict-mcp-config` and `--disable-slash-commands`, which leave out the MCP servers and the skills. A `claude` that knows none of these gets the plain call, with your whole setup.
- **An error that names no option is not asked again.** You see it with **Retry**.

## The buttons over the viewer

| Button | What it does |
| :--- | :--- |
| **History (n)** | Lists the generated assets, newest first, each marked `3D` or `2D`. Choosing one shows it |
| **Refine…** | Starts a guided refinement of the asset on show |
| **Promote to System** | Saves the asset into the `assets/` folder of the active design system, for the colour mode on show |
| **Export to Repo…** | Writes the asset into the assets folder of a linked repository's local checkout. It opens no pull request |
| **Export…** | Lists the formats the asset has. Choose one, then say where to save the file. A line over the viewer then names the file, or says why none was written |

## The four passes of a 3D asset

Under the viewer, a strip shows the asset at four passes, each with a small picture. Each pass adds to the one before it. Press a pass to see the asset at it. A 2D asset has no strip.

| Pass | What it shows |
| :--- | :--- |
| `v1` **Spatial Scaffold** | Where each part stands and how large it is. Every part is matte grey, not turned, with sharp edges |
| `v2` **Live Geometry** | Adds the turn of each part and its rounded edges |
| `v3` **PBR Maps** | Adds the surface of each part: colour, metal, roughness, glow and see-through. This is the asset as the model generated it |
| `v4` **Parametric Binding** | The asset itself, as the four controls change it |

- **A new asset is shown at `v4`.** So is an asset you choose from History.
- **A pass changes how you look at the asset, not the asset.** Exports and promotion always write the whole asset.
- **The passes of a finished asset are worked out from the asset.** They show the same as the stages it was built in.
- **On a Mac with no graphics device the strip shows the names without pictures.**

## A follow-up starts from the pass on show

Choose a pass, then send a follow-up prompt. The new asset starts from what that pass holds. At a pass before `v4`, a line under the viewer says what the follow-up keeps.

| Pass on show | What the model gets | What the model builds anew |
| :--- | :--- | :--- |
| `v1` | The shape, size and place of each part | Turn, edges and surfaces |
| `v2` | As `v1`, with the turn and the edges of each part | Surfaces |
| `v3` | The asset as generated | Nothing. It changes what the prompt names |
| `v4` | The asset as the four controls changed it | Nothing. It changes what the prompt names |

- **The asset you started from stays as it was.** The follow-up is saved as a new asset, shown at `v4`.
- **A stretch in height is passed on.** When **Profile Height** has stretched the asset, the model is told so and asked to keep the stretch. The control of the new asset starts at the middle again.
- **A 2D asset has no passes.** A follow-up gets its SVG. An SVG of more than 24,000 characters is too long to send: the model then draws the asset anew.
- **The model can still replace the asset.** A prompt for another object gives another object.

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

- **The controls act on `v4`.** At an earlier pass the bar says so in their place.
- **A control with nothing to act on shows its reason in place of the slider.** For example, `Seam Glow` says "No part has a glow colour".
- **Reset** returns all four to the asset as the model generated it.
- **Each asset keeps its own values.** History shows an asset with the values you gave it.
- **Exports and promotion use the asset as shown.** `Export…`, `Export to Repo…` and `Promote to System` write the scene with your values worked in. History keeps the generated scene, so Reset still works.
- **Undo does not take a slider change back.** Use Reset.

## The files an asset exports to

**Export…** and the tool `forge_asset_export` write one file. The formats depend on the kind of asset.

| Asset | Format | What it is for |
| :--- | :--- | :--- |
| 3D | `.usdz` | Quick Look, AR Quick Look and Apple apps |
| 3D | `.glb` | The web, Blender and game engines. The file is glTF 2.0 |
| 3D and 2D | `.json` | The asset as Ferro Designer reads it |
| 2D | `.svg` | A drawing for the web and for print |
| Picture | `.png`, `.jpg`, `.avif` | A picture. `.png` and `.avif` can be see-through |

## A mesh file holds the 3D asset as the viewer shows it

A `.usdz` or `.glb` file holds one mesh for each part of the scene.

- **The four controls are worked in**: the height, the rounded edges, the glow and the distance between the parts. The file holds the asset at `v4`, whatever pass is on show.
- **Each part keeps its name, its place and its turn**, and the asset its title. A name in a `.usdz` file has only letters without accents, digits and `_`: the file holds every other character as `_`, and it numbers the second of two parts with one name.
- **Each part keeps its surface**: colour, metalness, roughness, see-through and glow. The file holds colours in linear light, as both formats ask.
- **The camera, the lights and the turntable are not in the file.** The program that opens the file lights the asset itself, so the asset can look brighter or darker there.
- **A mesh has no texture.** Each part has one colour.
- **A glow stronger than 1 is kept in full only in a `.glb` file**, and only a reader that knows `KHR_materials_emissive_strength` shows it. Another reader shows the glow at 1. A `.usdz` file holds the glow as bright as its colour allows.
- **A 2D asset and a picture have no mesh.** The tool then names the formats the asset has.

## Not built

- An answer in pieces from `codex` or Ollama. Only `claude` builds a 3D asset in the viewer while it answers.
- A `Split 2D/3D` view.
- Sculpted meshes and textures. A 3D asset is a scene of basic shapes, and a mesh file holds those shapes. The app runs no Blender or CadQuery.
- Raster images. A 2D asset is always an SVG.

## Tools

| Tool | What it does |
| :--- | :--- |
| `forge_object_3d` | Generates a 2D or 3D asset and saves it to the history |
| `forge_asset_refine` | Generates a changed version of an asset and saves it as a new asset. The 3D asset on show is changed from the pass on show, any other 3D asset and an SVG from its whole. The answer names the pass as `from_pass`. A picture is changed by the image model that made it, and its answer names no pass |
| `forge_refinements_list` | Suggests next steps for an asset |
| `forge_status`, `forge_cancel` | Says whether an asset is being generated, and the stage and the number of parts of a 3D asset that is being built; stops the generation |
| `forge_asset_list`, `forge_asset_get`, `forge_asset_select` | Lists the assets, returns one with its SVG or scene, shows one on the screen |
| `forge_viewport_set` | Sets the view mode, the camera side, the turntable and the pass (`scaffold`, `geometry`, `materials` or `binding`) of the 3D viewport in the running app |
| `forge_tuning_set` | Sets `profile_height`, `chamfer`, `seam_glow` and `explode_layers` of a 3D asset, or resets them. It saves the values with the asset and names each control the asset gives nothing to act on |
| `forge_asset_attach` | Adds an asset to a design system's bundle |
| `forge_asset_export_repo` | Writes an asset into a linked repository's local checkout |
| `forge_asset_export` | Exports an asset to a file. `format` is `usdz`, `glb` or `json` for a 3D asset, `svg` or `json` for a 2D asset, and `png`, `jpg` or `avif` for a picture. For a picture, `crop` keeps one part, `cut_out` removes a green background, and `unlit` keeps only the light of a scene as a mask |

Generation from the command line or MCP is off until you turn on local asset generation (see Process-Level Safety Boundaries in `AI_AND_MCP.md`).
