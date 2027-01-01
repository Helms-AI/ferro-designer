# Work with an agent

Share a design brief with your agent and review the work in Designer.

## Ask for something

After you [install the plugin](install), say what you want:

```text
Make a design system called Harbor with a blue accent. Check the contrast, fix what fails, and show me what would change in harbor-web.
```

The agent uses `ds_create`, `ds_update_token`, `ds_contrast_audit`, `ds_contrast_autofix` and `repo_diff_preview`.

## Keep a shared brief

Ask your agent to start a thread with `designer_brief`. In the assistant, open **Brief** to check the outcomes and constraints. **Share feedback** posts to that thread. Pin feedback to a revision when it concerns one specific draft.

Choose **Explore directions** to compare layouts using the same copy. Keep or reject individual regions and record why. **My mix** combines your choices. The board keeps them when you reopen it or change models. **Remember** lets you reuse a choice on this project and design system with Ferro Memories.

## Watch it work

If the app is open, each change shows at once. The MCP Stream panel lists every call, and can pause an agent’s writes.

With the app closed, an agent can still post a note with `designer_converse` and resume the thread with `designer_progress`. Keep Designer open to start, pause, resume or cancel delegated drafts. If **Approve once** appears, check the task, models and limits before deciding.

## Review the evidence

Open **Brief → Review evidence** to compare matching captures or read a staged diff and its suggested tests. **Recheck draft** checks the source and review again. It leaves the checkout untouched. Feedback on a draft gives the agent no permission to apply it.

## Let it look around first

Good first calls are `studio_state_get`, `project_list` and `ds_get`. Pass `sections` to `ds_get` to keep the answer short.

`studio_navigate` opens a screen, so the agent can show you what it did.

## What to check

- A result with `"ok": true` worked.
- A result with `"confirmation_required": true` waits for your yes.
- An unknown name is an error. The tools don’t guess.

To [export](export) a specific design system, give its ID to `export_bundle`.
