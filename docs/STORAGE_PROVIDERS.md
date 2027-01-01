# Storage Providers & Sync Specification (`@ferro/storage@1`)

Ferro Designer lets users add, edit, version, sync, and pull any `.ferro-ds/` design system across any configured **`@ferro/storage@1`** backend—mirroring the security and reliability model proven in **FerroCapture**.

## 1. Storage Providers in the macOS App

**Settings -> Storage** and `storage_list_providers` list only the providers that the app has code for.

| Provider ID | What a sync does | Setting |
| :--- | :--- | :--- |
| **`local-vault`** | Saves the `.ferro-ds` bundle in the app's own data folder. Always on, no network | None |
| **`folder`** | Copies the `.ferro-ds` bundle into a folder you choose | `folder` |
| **`icloud`** | Copies the `.ferro-ds` bundle into `FerroDesigner/systems` in iCloud Drive | None |
| **`nextcloud-webdav`** | Uploads `design-system.json` to `<endpoint>/<system>/design-system.json` with an HTTPS `PUT` | `endpoint_url` |
| **`s3-compatible`** | The same `PUT` as `nextcloud-webdav` | `endpoint_url` |

- **The two endpoint providers send no credentials and do not sign the request.** They work only with an endpoint that accepts a `PUT` from anyone who can reach it. Access keys and request signing are not built.
- **To keep a design system in Dropbox, Google Drive, OneDrive or Box,** give the `folder` provider a folder that the service's own sync app keeps.
- Every sync but `local-vault` needs **Storage Sync** (section 4).

### Providers from earlier versions

Earlier versions also listed `git`, `google-drive`, `onedrive`, `dropbox` and `box`. The app never had code to sign in to them or to push to a Git repository. Each could only copy into a folder.

- They are no longer offered.
- One that already holds a folder stays on the list, because that sync works. Its row says **Folder** and shows the path. Clear the folder to take it off the list.
- A folder saved on any other provider works the same way: the sync copies into that folder and does not call the service. The row says **Folder** while the folder is set.

## 2. Security & Secret Storage

- **No storage provider signs in, and none keeps a credential.** Sign-in to a service is the job of the connectors (see `CONNECTORS.md`).
- **An endpoint address carries no credentials.** `storage_configure` refuses an address with a user name, a password or a query string in it, and `storage_list_providers` hides credentials that were typed into the settings sheet.

## 3. Sync Reliability, Conflict Diff & DLQ

- **SHA-256 Digest Verification:** Every sync verifies `receipts/lock.sha256` before and after transfer.
- **EIP Idempotent Receiver + Dead Letter Queue (DLQ):** Failed or interrupted uploads enqueue deterministically into a local DLQ surfaced in **Storage Manager** with honest queue counts (`queued · failed`) and 1-click retry (`storage_dlq_retry`).
- **Conflict Resolution:** When local and remote digests diverge, Ferro Designer shows a side-by-side token/component diff (`ds_diff` / `storage_conflicts`) and never silently overwrites either side.
- **Explicit Consumer Pull:** Consuming repos run `ferro-designer pull --from <provider> --system <id>@<semver> --target <format>` to fetch a verified snapshot locally.

## 4. Process Policy Gate

Outbound cloud/Git pushes from headless MCP callers are **disabled by default** and require explicit `--allow-storage-sync` process opt-in.
