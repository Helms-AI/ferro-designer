# Known limits

What to check before you use version 0.5.0.

## Streaming in Asset Forge

Live 3D drafts require a version of Claude Code that can stream responses. With Codex or Ollama, [Asset Forge](asset-forge) displays the model when the answer finishes.

USDZ and GLB export the shapes in a 3D scene. They omit textures and animation. Only GLB preserves glow above 1, and the reader must support `KHR_materials_emissive_strength`.

## Review and consent

Reviews stay local by default. With your approval, `share_images` includes the first website screenshot in the tool response. Check it for private details first. Native window captures stay local.

A delegated draft can require an in-app decision. Approval expires after 15 minutes. Cancelling a job discards late replies, but a provider may still charge for work it received.

## Portable themes

The `@ferro/theme-schema@1` format is provisional. Check that the receiving app supports it. Designer can read installed themes. Catalog browsing, downloads and installation belong to the distributor.

Registry access is off by default. With a registry configured, review the destination, license and request in Designer before submitting. Submission sends the theme for review. The registry decides whether to publish it.

## A new system fails its own contrast check

Four of seven dark pairs are below the APCA limit. [Run the fix once](contrast).

## macOS is the one that is ready

The repository has early versions for Windows and Linux. The plugin runs on Macs with Apple silicon only.

## Mac distribution

The app archive has no Apple notarization. You can also [build it from source](install#the-app).

## Long answers

`ds_get` returns the whole system if you don’t pass `sections`.

## Not tried for these pages

Opening a real pull request, making a repository, signing in to other services, cloud storage and making assets. They have tests with stand-ins. Look at the result the first time you use each.

## Licence

The README says MIT. There is no licence file yet.
