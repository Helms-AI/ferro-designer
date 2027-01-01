# What needs your approval

Reading is free. Changes outside the studio need a yes.

## Always asks

- applying a patch to your copy of a repository
- opening a pull request or making a repository
- deleting or unlinking something
- cutting a release
- switching the GitHub account

An agent gets this answer until you agree:

```json
{
  "confirmation_required": true,
  "error": "release_cut needs confirmation: ask the person, then repeat the call with confirm=true",
  "ok": false
}
```

**This relies on the agent.** An agent can send `confirm=true` without asking you. To be sure, keep the three switches below off, or pause writes in the MCP Stream panel.

## Off until you turn them on

| Switch in Settings, CLI/MCP | What it allows |
|---|---|
| Storage Sync | Pull requests, new repositories and cloud storage |
| Connector network | Sign-ins to other services |
| Local asset generation | Starting an agent to make assets |

No tool can change these switches.

## The built-in assistant

It asks before each change unless auto-apply is on. Its access starts as **Unrestricted**, which means that the model also has its own shell on your Mac. Choose **Read-Only** to turn that off.

## What is written down

Each call is added to `audit.jsonl` in the data folder, with secrets removed.
