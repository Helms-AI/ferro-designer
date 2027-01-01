# 3rd-Party OAuth Connectors & Claude Design Import (`@ferro/design-connector@1`)

External design and reference platforms plug into Ferro Designer through the typed, zero-vtable **`@ferro/design-connector@1`** contract.

## 1. Security Model (RFC 7636 PKCE + OS Secret Stores)

- **User-Initiated OAuth 2.0 PKCE (`S256`):** Every connector authenticates through the system browser with PKCE (`S256`) and loopback callback verification. A built-in service never asks for a client ID or a secret (see section 2).
- **OS-Native Secret Storage:** Access and refresh tokens reside exclusively in macOS Keychain, Windows Credential Manager, or Linux Secret Service (`libsecret`). On macOS one Keychain item holds the whole sign-in of one account.
- **Zero Token Leakage:** Connector tokens never appear in AI prompts, logs, receipts, CLI stdout, or MCP responses.
- **Strict Separation from Harness Discovery:** `ferro-harness-detection` continues to **never** read other harnesses' API keys, auth tokens, or `.env` files. Connectors hold only credentials explicitly granted by the user inside Ferro Designer.

## 2. One-Click Sign-In

Under **Settings -> Connectors**, press **Sign in** on a service and finish in the browser. The sign-in is saved to Keychain. You type no client ID and no secret.

The sign-in engine is `Helms-AI/ferro-web`. Its catalog says how each built-in service signs in:

| How the service signs in | Services | Works in a development build |
| :--- | :--- | :--- |
| The service's MCP server describes its sign-in and registers the app itself | Mobbin, Linear, Notion, Jira | Yes |
| A Ferro app registered with the service ahead of time | Google Drive, Dropbox, OneDrive, GitHub, Figma, Canva | No. The row says the sign-in is not set up in this build yet |
| The Claude command line tool runs the sign-in | Claude Design | Yes, when the tool is installed |
| Access keys, not a browser | S3-Compatible | No browser sign-in |

### Services you add yourself

A service added with **Add Custom Service** has no app registered ahead of time. It needs your own public OAuth client ID: press **Configure** on its row, or use `connector_configure`. Only these services show **Configure**. A client ID saved for a built-in service by an older version is ignored, and an added service cannot take the ID of a built-in one.

### Sign-ins from older versions

Older versions saved one bare access token per service. On start, the app moves each one into the shared sign-in vault and then deletes the old Keychain item. An old item stays in place when its token endpoint is unknown or Keychain refuses the new item. The audit log names the services that moved, never a token.

### Mobbin search

Mobbin search (the reference browser and `mobbin_search`) runs as the Mobbin account you signed in with. It calls Mobbin's own MCP server, which the catalog names, and sends only the access token. The engine renews the token when it runs out. No environment variable is involved.

- Without a sign-in, the search asks Mobbin nothing and says to connect Mobbin first.
- When Mobbin turns the saved sign-in down and it cannot be renewed, the search says the sign-in has expired, and the Connectors row stops showing Mobbin as connected.
- Search covers Web and iOS. Mobbin needs a Pro, Team or Enterprise plan.

### MCP servers of your assistant tools

When one of your assistant tools already has an MCP server for a service (e.g., Figma MCP), the row shows `Connected · MCP`. The assistant can use that server. Ferro Designer does not call it itself, so Mobbin search still needs its own sign-in.

## 3. Built-In v0.1 Connectors

| Connector ID | Resources Imported | Auth Transport | Fallback |
| :--- | :--- | :--- | :--- |
| **`claude-design`** | Design systems (tokens, typography, color ramps, component specs, guardrails) | Claude command line tool sign-in (`claude auth login`) | Local Claude CLI `/design-sync` or Claude Design export bundle import |
| **`figma`** | Variables, color/text/effect Styles, frames, component metadata | One-click sign-in (needs the registered Ferro app) or local Figma MCP | Exported Figma Variables JSON |
| **`mobbin`** | Screens, user flows, sections, saved collections / moodboards | One-click sign-in through Mobbin's MCP server | Built-in `ferro-ui` exemplar library |

### Future Extensible Connectors
Canva, Linear / Notion (PRD ingest), Storybook / Zeroheight / Supernova, Adobe CC, and Framer / Webflow implement the same `@ferro/design-connector@1` trait and TCK without changing core orchestration code.

## 4. Claude Design System Base Import (`fork` vs. `linked_base`)

Inside **New Design System -> Import from Claude Design**:
1. Sign in with the Claude command line tool (or choose the export fallback).
2. Browse and select an existing Claude Design system in the visual picker.
3. Choose an inheritance mode:
   - **`fork`:** Independent `.ferro-ds/` copy with no upstream tracking.
   - **`linked_base`:** Records `origin` metadata (`connector`, `source_id`, `source_name`, `synced_at`, `inheritance_mode: "linked_base"`) in `design-system.json` so `connector_sync_diff` / `ds_diff` can preview upstream updates and run an opt-in rebase without overwriting local Ferro overrides.

### Honest OAuth Boundary
Claude Design has no public OAuth app for Ferro Designer. Sign-in runs through the Claude command line tool. When the tool is not installed, the app opens `claude.ai/design` in the browser, and the picker offers local Claude CLI `/design-sync` or direct export bundle import so base seeding always works.

## 5. CLI & MCP Surface

| Tool (1:1 CLI == MCP) | Side Effects | Description |
| :--- | :--- | :--- |
| `connector_list` | `read_only` | List registered connectors and capabilities |
| `connector_auth_status` | `read_only` | Inspect connection status (never returns tokens) |
| `connector_connect` | `network_auth` | Start the browser sign-in; the person finishes it in the browser |
| `connector_configure` | `local_write` | Save the public OAuth client ID and endpoints of a service you added yourself |
| `connector_disconnect` | `local_write` | Revoke/clear connector secret from OS secret store |
| `connector_browse` | `network_read` | Browse design systems, files, or collections |
| `connector_import_base` | `local_write` | Seed a new `.ferro-ds/` (`fork` or `linked_base`) |
| `connector_sync_diff` | `network_read` | Preview upstream delta for a `linked_base` system |

Out-of-process headless MCP calls require explicit `--allow-connector-network` opt-in for outbound connector network access.
