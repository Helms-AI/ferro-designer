# 3rd-Party OAuth Connectors & Claude Design Import (`@ferro/design-connector@1`)

External design and reference platforms plug into Ferro Designer through the typed, zero-vtable **`@ferro/design-connector@1`** contract.

## 1. Security Model (RFC 7636 PKCE + OS Secret Stores)

- **User-Initiated OAuth 2.0 PKCE (`S256`):** Every connector authenticates through the system browser with PKCE (`S256`) and loopback callback verification. A built-in service never asks for a client ID or a secret (see section 2).
- **OS-Native Secret Storage:** Access and refresh tokens reside exclusively in macOS Keychain, Windows Credential Manager, or Linux Secret Service (`libsecret`). On macOS one Keychain item holds the whole sign-in of one account.
- **Zero Token Leakage:** Connector tokens never appear in AI prompts, logs, receipts, CLI stdout, or MCP responses.
- **Strict Separation from Harness Discovery:** `ferro-harness-detection` continues to **never** read other harnesses' API keys, auth tokens, or `.env` files. Connectors hold only credentials explicitly granted by the user inside Ferro Designer.

## 2. One-Click Sign-In

Under **Settings -> Connectors**, press **Connect** on a service and finish in the browser. The sign-in is saved to Keychain. You type no client ID and no secret.

Connector Network must be on first: the **Connector Network** switch at the top of **Settings -> CLI/MCP**. A command line or MCP caller can allow one call with `--allow-connector-network` instead. The switch is off in a new install. While it is off, every sign-in button is disabled, and a notice at the top of the screen has an **Open Settings** button that leads to the switch.

### What a row shows

Each row has one status, at most one button, and one menu.

| Status | Button | Menu |
| :--- | :--- | :--- |
| Not connected | **Connect** | **More**: Open Website |
| Finish signing in in your browser | **Cancel** | None |
| Connected, with the account name when it has one | None | **Account**: choose the default account, Open Website, Sign Out |
| Sign-in expired | **Reconnect** | **Account**: Open Website, Sign Out |
| Sign-in failed. The reason is under the service name | **Try again** | **More** |
| Not available. The reason this build cannot sign in is under the service name | None | **More** |
| Not offered | None | **More** |
| Uses access keys (S3-Compatible) | None. There is no form for access keys yet | **More** |
| Not connected, with what to run under the service name (GitHub) | None. You sign in with `gh` in Terminal | **More**: Open Website |
| Needs your OAuth client ID (a service you added) | **Edit…** | **More**: Remove Service |
| Turn on Connector Network in Settings | The row's sign-in button, disabled | Unchanged |
| Locked by your organization | None | None |

A token that an older version left for a service you are not signed in to can be removed with **More -> Remove Old Saved Sign-In**.

The sign-in engine is `Helms-AI/ferro-web`. Its catalog says how each built-in service signs in:

| How the service signs in | Services | Works in a development build |
| :--- | :--- | :--- |
| The service's MCP server describes its sign-in and registers the app itself | Mobbin, Linear, Notion, Jira | Yes |
| A Ferro app registered with the service ahead of time | Google Drive, Dropbox, OneDrive, Figma, Canva | No. After you press **Connect**, the row says the sign-in is not set up in this build yet |
| The Claude command line tool runs the sign-in | Claude Design | Yes, when the tool is installed |
| You sign in with the GitHub command line tool (`gh`) in Terminal | GitHub | Yes, when the tool is installed |
| Access keys, not a browser | S3-Compatible | No browser sign-in |

### GitHub follows the `gh` tool

Ferro Designer reaches GitHub only through the GitHub command line tool, `gh`: repositories, clones and pull requests. So the app has one GitHub sign-in, the one `gh` holds, and every screen reads it from the same place.

- The top bar names the account, or says `GitHub: signed out`, `GitHub: gh missing` or `GitHub: no answer`. Its menu says what to do next and has **Refresh GitHub**.
- **Projects** shows one notice with the next step while the sign-in needs you.
- The **GitHub** row under **Settings -> Connectors** says `Connected · @account` or `Not connected`. It has no **Connect** button. To sign in, run `gh auth login` in Terminal, then choose **Refresh GitHub**.
- `connector_list` reports the same state with `sign_in: command_line`, and `github_auth_status` names the account. `connector_connect` on `github` answers `not_offered`.

The sign-in engine's catalog also describes a browser sign-in for GitHub. Ferro Designer does not use it, because nothing in the app would use the token it saves. An entry with the ID `github` that a project adds in `.ferro/connectors.json` keeps the sign-in it names.

### Registered apps are a build setting

Google Drive, Dropbox, OneDrive, Figma and Canva sign in through an app that is registered with the service ahead of time. A build says where the signed list of its registered apps is with two `Info.plist` keys:

| Key | Value |
| :--- | :--- |
| `FerroOAuthAppsURL` | The `https` address of the signed list |
| `FerroOAuthAppsKeys` | A dictionary from key ID to an Ed25519 public key in base64 |

- The list holds public values only: the client ID of each service, and the address of the token broker for a service that demands a client secret. Neither the app nor the list holds a secret.
- The app uses a list only when one of the named keys signed it. A list it has just fetched must also be unexpired.
- The app keeps the last verified list beside the accounts (`oauth-apps.json`), so a sign-in also works offline.
- A build that lacks one of the keys, names an address that is not `https`, or names one invalid key uses no list at all. These five services then say that their sign-in is not set up in this build. They open no page and contact no server.
- A development build (`swift run`) has no `Info.plist`, so it names no list.

### Services you add yourself

A service added with **Add Custom Service** has no app registered ahead of time. It needs your own public OAuth client ID: press **Edit…** on its row, or use `connector_configure`. Only these services show **Edit…**. A client ID saved for a built-in service by an older version is ignored, and an added service cannot take the ID of a built-in one.

### Sign-ins from older versions

Older versions saved one bare access token per service. On start, the app moves each one into the shared sign-in vault and then deletes the old Keychain item. An old item stays in place when its token endpoint is unknown or Keychain refuses the new item. The audit log names the services that moved, never a token.

### Mobbin search

Mobbin search (the reference browser and `mobbin_search`) runs as the Mobbin account you signed in with. It calls Mobbin's own MCP server, which the catalog names, and sends only the access token. The engine renews the token when it runs out. No environment variable is involved.

- Without a sign-in, the search asks Mobbin nothing and says to connect Mobbin first.
- When Mobbin turns the saved sign-in down and it cannot be renewed, the search says the sign-in has expired, and the Connectors row stops showing Mobbin as connected.
- Search covers Web and iOS. Mobbin needs a Pro, Team or Enterprise plan.

### MCP servers of your assistant tools

When one of your assistant tools already has an MCP server for a service (e.g., Figma MCP), the row names that server under the service name. Its status stays **Not connected**, and the count of connected services does not include it. The assistant can use that server. Ferro Designer does not call it itself, so Mobbin search still needs its own sign-in. `connector_list` therefore lists such a service as `not_connected` and names the server in `assistant_mcp_server`.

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
   - **`linked_base`:** Records `origin` metadata (`connector`, `source_id`, `source_name`, `synced_at`, `inheritance_mode: "linked_base"`) in `design-system.json`. To take later changes of the source, export it again and give the path to `ds_upstream_check`. It lists each difference and suggests what to take: the upstream value only where the local one has not changed. `ds_upstream_apply` merges the result. The app does not fetch the newer copy itself.

### Honest OAuth Boundary
Claude Design has no public OAuth app for Ferro Designer. Sign-in runs through the Claude command line tool. When the tool is not installed, the app opens `claude.ai/design` in the browser, and the picker offers local Claude CLI `/design-sync` or direct export bundle import so base seeding always works.

## 5. CLI & MCP Surface

Every tool is the same from the CLI, from MCP and from the Assistant. No tool returns a token.

| Tool | Changes | What it does |
| :--- | :--- | :--- |
| `connector_list` | Nothing | Lists every service with its state, how it signs in, and its accounts |
| `connector_connect` | Opens the browser; saves the sign-in | Starts the browser sign-in, or cancels the open one. Needs the running app |
| `connector_disconnect` | Deletes the saved sign-in | Signs out on this Mac and asks the service to end the session. Asks for confirmation |
| `connector_account_set_default` | Connector settings | Chooses the default account of a service |
| `connector_add_custom` | Connector settings | Adds a service of your own |
| `connector_configure` | Connector settings | Saves the public OAuth client ID and endpoints of a service you added |
| `connector_remove_custom` | Connector settings; deletes its sign-ins | Removes a service you added. Asks for confirmation |
| `connector_discover_oauth` | Nothing | Reads the OAuth endpoints a server publishes |
| `mobbin_search` | Nothing | Searches Mobbin as the signed-in account |

`connector_connect`, `connector_discover_oauth` and `mobbin_search` reach the network. A call from the CLI or MCP needs **Connector Network** turned on in Settings, or `--allow-connector-network` on the call.

### What `connector_list` says about a service

Each entry has a `state`, a `sign_in` and, when there is something to explain, a `reason` in plain words.

| `state` | Meaning |
| :--- | :--- |
| `not_connected` | No sign-in is saved. `connector_connect` can start one |
| `connecting` | The sign-in page is open. The person finishes there |
| `connected` | A sign-in is saved, and Ferro Designer can act as that account |
| `needs_sign_in` | The saved sign-in expired. Connect again |
| `unavailable` | This build cannot sign in to the service. `reason` says why |
| `locked` | Your organization locked the service |

| `sign_in` | Meaning |
| :--- | :--- |
| `one_click` | A browser sign-in, started with `connector_connect` |
| `access_key` | Access keys, not a browser sign-in |
| `command_line` | The person signs in with the service's command line tool in Terminal. Ferro Designer reads that sign-in. Only GitHub, through `gh` |
| `not_offered` | Ferro Designer has no sign-in for the service |

`connected` is only about Ferro Designer's own sign-in. An MCP server of an assistant tool does not count. Its name is in `assistant_mcp_server`, and the state stays `not_connected`.

A `command_line` service is `connected` when its tool is signed in, and nothing saved in Ferro Designer changes that. When it is `not_connected`, `reason` says what the tool answered and what to run. `connector_list` asks the tool itself when nothing has asked it yet, so it agrees with `github_auth_status`.

A service that needs a registered Ferro app (see section 2) lists as `not_connected` until a sign-in is tried. After the engine answers that the sign-in is not set up in this build, the service lists as `unavailable` with that reason. The next sign-in attempt or an app restart clears it.

### What `connector_connect` answers

The answer has a `status` and a `message` in plain words.

| `status` | Meaning |
| :--- | :--- |
| `waiting_for_person` | The sign-in page is open. Read `connector_list` for the result |
| `connected` | The sign-in is saved |
| `cancelled` | The open sign-in was cancelled |
| `failed` | No sign-in. `failure` is the failure code, and `message` says why |

The failure codes are the engine's own (for example `denied`, `timed_out`, `setup_unavailable`, `plan_required`), plus `policy_denied` for a locked service, `connector_network_off`, `sign_in_failed` for any other fault, and `needs_client_id` for a service you added that has no client ID yet. A built-in service never asks for a client ID.

### `connector_configure` is for services you added

`connector_configure` refuses a built-in service and says what to use instead. It refuses a client secret for every service.

### What `connector_disconnect` answers

Each account has an `outcome`:

| `outcome` | Meaning |
| :--- | :--- |
| `revoked` | Signed out on this Mac, and the service ended the session |
| `removed_on_this_mac_only` | Signed out on this Mac. The service was not told, so end the session on its website too |
| `was_not_connected` | There was no sign-in to remove |
| `account_record_not_removed` | The sign-in could not be removed. The tool reports a failure |
