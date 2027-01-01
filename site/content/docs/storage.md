# Where things are kept

In plain files on your Mac.

## The data folder

`~/Library/Application Support/FerroDesigner/` holds:

| File | What is in it |
|---|---|
| `systems/` | One `.ferro-ds` folder for each design system |
| `projects.json` | Projects and their repositories |
| `staged-patches.json` | Patches that wait for you |
| `conversations/` | What you said to the assistant |
| `audit.jsonl` | Each call, with secrets removed |
| `settings.json` | Your settings |

To try things without touching it, choose another folder:

```sh
FERRO_DESIGNER_DATA_DIR=/tmp/try-designer ferro-designer/plugin/runtime/ferro-designer ds list
```

## Inside a design system

| File | What is in it |
|---|---|
| `design-system.json` | Everything |
| `tokens.dtcg.json` | The tokens in the W3C format |
| `tokens.dtcg-2025.json` | The same, in the 2025 format |
| `llms.txt`, `DESIGN_AGENT.md` | For AI agents |
| `receipts/lock.sha256` | A checksum of the content |
| `receipts/releases.json` | Past releases |

## Sign-ins

Tokens for other services are in Keychain, never in these folders. For GitHub, Ferro Designer uses the sign-in of `gh`.

## Copies in the cloud

The local vault is always on. Git, iCloud Drive, Google Drive, OneDrive, Dropbox, Box, WebDAV and S3 can be set up in Settings, Storage. We didn’t test those for these pages.
