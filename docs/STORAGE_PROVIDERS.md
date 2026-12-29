# Storage Providers & Sync Specification (`@ferro/storage@1`)

Ferro Designer lets users add, edit, version, sync, and pull any `.ferro-ds/` design system across any configured **`@ferro/storage@1`** backend—mirroring the security and reliability model proven in **FerroCapture**.

## 1. Nine Supported v0.1 Storage Backends

| Provider ID | Scope / Protocol | Platform Notes |
| :--- | :--- | :--- |
| **`local-vault`** | Local filesystem vault (default, zero network) | All platforms |
| **`git`** | Git / GitHub Repository (branch/PR-friendly versioned `.ferro-ds/`) | All platforms |
| **`icloud`** | Apple iCloud Drive / container path | macOS native (hidden/unavailable on non-macOS pickers) |
| **`google-drive`** | OAuth 2.0 PKCE (`drive.file` least-privilege scope) | All platforms |
| **`onedrive`** | Microsoft OneDrive OAuth 2.0 PKCE | All platforms |
| **`dropbox`** | Dropbox OAuth 2.0 PKCE | All platforms |
| **`box`** | Box OAuth 2.0 PKCE | All platforms |
| **`nextcloud-webdav`** | WebDAV HTTPS + app password / OAuth | All platforms |
| **`s3-compatible`** | S3 API BYO (Cloudflare R2, MinIO, AWS S3) | All platforms |

## 2. Security & Secret Storage

- **RFC 7636 PKCE (`S256`):** All OAuth cloud backends use system-browser PKCE login plus optional **Custom OAuth Client ID Override**.
- **OS Secret Stores:** Credentials live strictly inside macOS Keychain, Windows Credential Manager, or Linux `libsecret` (displayed honestly as `Protected` with inline explanation, never a fake `Off` switch).
- **Zero Leakage:** Tokens and S3 secret keys never appear in `.ferro-ds/`, logs, receipts, CLI stdout, or MCP responses.

## 3. Sync Reliability, Conflict Diff & DLQ

- **SHA-256 Digest Verification:** Every sync verifies `receipts/lock.sha256` before and after transfer.
- **EIP Idempotent Receiver + Dead Letter Queue (DLQ):** Failed or interrupted uploads enqueue deterministically into a local DLQ surfaced in **Storage Manager** with honest queue counts (`queued · failed`) and 1-click retry (`storage_dlq_retry`).
- **Conflict Resolution:** When local and remote digests diverge, Ferro Designer shows a side-by-side token/component diff (`ds_diff` / `storage_conflicts`) and never silently overwrites either side.
- **Explicit Consumer Pull:** Consuming repos run `ferro-designer pull --from <provider> --system <id>@<semver> --target <format>` to fetch a verified snapshot locally.

## 4. Process Policy Gate

Outbound cloud/Git pushes from headless MCP callers are **disabled by default** and require explicit `--allow-storage-sync` process opt-in.
