# Work with an agent

Your agent gets the same controls as you.

## Ask for something

After you [install the plugin](install), say what you want:

```text
Make a design system called Harbor with a blue accent. Check the contrast, fix what fails, and show me what would change in harbor-web.
```

The agent uses `ds_create`, `ds_update_token`, `ds_contrast_audit`, `ds_contrast_autofix` and `repo_diff_preview`.

## Watch it work

If the app is open, each change shows at once. The MCP Stream panel lists every call, and can pause an agent’s writes.

If the app is closed, the tools read and write the same files. Only the ones that need a window fail: App Designer, undo and a few more.

## Let it look around first

Good first calls are `studio_state_get`, `project_list` and `ds_get`. Pass `sections` to `ds_get` to keep the answer short.

`studio_navigate` opens a screen, so the agent can show you what it did.

## What to check

- A result with `"ok": true` worked.
- A result with `"confirmation_required": true` waits for your yes.
- An unknown name is an error. The tools don’t guess.

To [export](export) a specific design system, give its ID to `export_bundle`.
