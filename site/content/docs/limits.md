# Known limits

What to check before you use version 0.4.0.

## Streaming in Asset Forge

Live 3D drafts require a version of Claude Code that can stream responses. With Codex or Ollama, [Asset Forge](asset-forge) displays the model when the answer finishes.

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
