# Storage Providers & Sync Specification (`@ferro/storage@1`)

Ferro Designer saves each design system as a `.ferro-ds/` bundle and syncs it to the **`@ferro/storage@1`** providers below.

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

## 3. What a Sync Writes, and the Retry List

A sync copies one way: from this Mac to the provider.

- **A sync replaces the copy at the destination.** It does not read that copy first, so a change made only there is lost. A check for conflicts is not built. To compare before a sync, give the path of the other copy to `ds_upstream_check`.
- **A bundle sync writes a digest.** `local-vault`, `folder` and `icloud` write `receipts/lock.sha256` with the bundle: the SHA-256 digest of the design system. The app checks it when it loads its saved systems, and does not load a bundle whose content does not match. `ds_import` reads a bundle folder without checking it. The two endpoint providers upload `design-system.json` alone, without the digest, and nothing is checked after the transfer.
- **A failed sync waits for a retry.** It goes on a list that is saved on this Mac. **Settings -> Storage** shows the count, and each entry with its provider, its error and its number of attempts. **Retry Queued** and `storage_dlq_retry` run the waiting syncs again.
- **Pulling is not built.** No command fetches a design system from a provider. To use a synced bundle on another Mac, import its folder with `ds_import`.

## 4. The Storage Sync Setting

Every sync but `local-vault` needs **Storage Sync**, which is off in a new install. Turn it on in **Settings -> CLI / MCP & Audit**. A command line or MCP caller can pass `--allow-storage-sync` for one process instead. No provider pushes to a Git repository; a design system reaches a repository through a sync pull request (see `PROJECTS_AND_GITHUB.md`).
