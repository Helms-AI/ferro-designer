# 3rd-Party OAuth Connectors & Claude Design Import (`@ferro/design-connector@1`)

External design and reference platforms plug into Ferro Designer through the typed, zero-vtable **`@ferro/design-connector@1`** contract.

## 1. Security Model (RFC 7636 PKCE + OS Secret Stores)

- **User-Initiated OAuth 2.0 PKCE (`S256`):** Every connector authenticates through the system browser with PKCE (`S256`), loopback callback verification, and optional **Custom OAuth Client ID Override**.
- **OS-Native Secret Storage:** Access and refresh tokens reside exclusively in macOS Keychain, Windows Credential Manager, or Linux Secret Service (`libsecret`).
- **Zero Token Leakage:** Connector tokens never appear in AI prompts, logs, receipts, CLI stdout, or MCP responses.
- **Strict Separation from Harness Discovery:** `ferro-harness-detection` continues to **never** read other harnesses' API keys, auth tokens, or `.env` files. Connectors hold only credentials explicitly granted by the user inside Ferro Designer.

## 2. Dual Transport: Native OAuth + Local MCP Pass-Through

- If an authenticated local MCP server (e.g., Mobbin MCP or Figma MCP) is already installed and signed in on the machine, Ferro Designer can reuse it immediately with **zero double-login**.
- Otherwise, users sign in once under **Settings -> Connectors** using native PKCE OAuth.

## 3. Built-In v0.1 Connectors

| Connector ID | Resources Imported | Auth Transport | Fallback |
| :--- | :--- | :--- | :--- |
| **`claude-design`** | Design systems (tokens, typography, color ramps, component specs, guardrails) | Claude OAuth 2.0 PKCE (with BYO Client ID override) | Local Claude CLI `/design-sync` or Claude Design export bundle import |
| **`figma`** | Variables, color/text/effect Styles, frames, component metadata | Figma OAuth 2.0 PKCE or local Figma MCP | Exported Figma Variables JSON |
| **`mobbin`** | Screens, user flows, sections, saved collections / moodboards | Mobbin OAuth 2.0 PKCE or local Mobbin MCP | Built-in `ferro-ui` exemplar library |

### Future Extensible Connectors
Canva, Linear / Notion (PRD ingest), Storybook / Zeroheight / Supernova, Adobe CC, and Framer / Webflow implement the same `@ferro/design-connector@1` trait and TCK without changing core orchestration code.

## 4. Claude Design System Base Import (`fork` vs. `linked_base`)

Inside **New Design System -> Import from Claude Design**:
1. Authenticate with Claude OAuth (or choose the CLI/export fallback).
2. Browse and select an existing Claude Design system in the visual picker.
3. Choose an inheritance mode:
   - **`fork`:** Independent `.ferro-ds/` copy with no upstream tracking.
   - **`linked_base`:** Records `origin` metadata (`connector`, `source_id`, `source_name`, `synced_at`, `inheritance_mode: "linked_base"`) in `design-system.json` so `connector_sync_diff` / `ds_diff` can preview upstream updates and run an opt-in rebase without overwriting local Ferro overrides.

### Honest OAuth Boundary
Native RFC 7636 PKCE OAuth login and live system selection are used whenever Anthropic OAuth endpoints/scopes are available for the user's account (including BYO Client ID). If public OAuth API access is restricted or unavailable in a given environment, the picker automatically offers local Claude CLI `/design-sync` or direct export bundle import so base seeding always works reliably.

## 5. CLI & MCP Surface

| Tool (1:1 CLI == MCP) | Side Effects | Description |
| :--- | :--- | :--- |
| `connector_list` | `read_only` | List registered connectors and capabilities |
| `connector_auth_status` | `read_only` | Inspect connection status (never returns tokens) |
| `connector_connect` | `network_auth` | Start user-initiated PKCE OAuth or bind local MCP |
| `connector_disconnect` | `local_write` | Revoke/clear connector secret from OS secret store |
| `connector_browse` | `network_read` | Browse design systems, files, or collections |
| `connector_import_base` | `local_write` | Seed a new `.ferro-ds/` (`fork` or `linked_base`) |
| `connector_sync_diff` | `network_read` | Preview upstream delta for a `linked_base` system |

Out-of-process headless MCP calls require explicit `--allow-connector-network` opt-in for outbound connector network access.
