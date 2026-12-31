# GitHub Authentication, Organizations & Multi-Repo Projects

**Ferro Designer** treats **Projects** as the primary organizing unit tying one managed **`.ferro-ds/` Design System** to **many GitHub repositories** across desktop, web, mobile, and Ferro UI targets.

## 1. Direct GitHub Authentication

- **User-Initiated OAuth / Device Flow:** Users sign in with GitHub directly inside Ferro Designer (system browser or device code).
- **OS-Native Secret Storage:** OAuth tokens live exclusively inside macOS Keychain, Windows Credential Manager, or Linux Secret Service (`libsecret`). Tokens never appear in prompts, logs, receipts, CLI stdout, or MCP responses.
- **Instant Organization & Repository Access:** Immediately upon login, Ferro Designer queries the user's accessible GitHub organizations, repositories, and org/repo creation permissions (showing `Admin` / `Can create repos` vs. `Read-only`).
- **Permission-Gated Repo Creation:** Users can create new repositories inside their personal account or any organization where they have creation rights directly from the Project view (`+ Create Repo`).
- **Anytime Repo Linking + Local Clone Prompt:** From **`Projects ▾ -> Link GitHub Repo…`** (or inside any Project), users can link any accessible GitHub repository at any time. If the repository is **not yet cloned locally**, Ferro Designer prompts for the clone destination (defaulting to `~/GitHub/<org>/<repo>`), clones it, records the local path, and attaches it to the active Project.

## 2. Project Schema (`project.json`)

```json
{
  "schema_version": 1,
  "id": "ferro-suite",
  "name": "Ferro Suite",
  "design_system_ref": {
    "id": "ferro-core",
    "version": "1.2.0",
    "storage": "git"
  },
  "repos": [
    {
      "full_name": "Helms-AI/ferro-capture",
      "platform_target": "macos-swiftui",
      "sync_path": "hosts/macos-swiftui/Sources/DesignTokens.swift",
      "sync_mode": "pr"
    },
    {
      "full_name": "Helms-AI/ferro-ui",
      "platform_target": "ferro-ui",
      "sync_path": "src/ui/themes.ferro",
      "sync_mode": "pr"
    }
  ]
}
```

## 3. Multi-Repo Design System Synchronization

- **One source, many targets:** Each linked repository is compared with the project's design system by token name. The status counts the lines a sync would change (`In Sync`, `2 diffs`, `PR #7`). The same values in another layout, order or letter case are not a difference.
- **The repository's file keeps its layout:** In a CSS or SCSS token file, a sync replaces the values that differ where they stand and adds missing tokens to each theme block. Comments, order, selectors and the repository's own declarations stay. A stylesheet with no token block gets the system's tokens added at its end. A repository with no token file gets the export for its target (`ferro-ui`, `macos-swiftui`, `windows-winui3`, `linux-gtk4`, `web-react`, `ios-android`). Other formats are replaced by that export.
- **Review before every sync:** **`Sync Design to Repos…`** and a row's **`Review Sync…`** open a review first. It lists what changes, and names the branch (`design-sync/<system>-v<version>`) and the two files written beside the token file (`DESIGN_AGENT.md`, `llms.txt`). Pull requests open only for the repositories left checked, after **`Open Sync PR`**. Nothing is force-pushed, and required CI checks are not bypassed. The local checkout stays on the sync branch.
- **A failed sync leaves the checkout as it was:** If the commit or the push fails, the written files, the new branch and the branch switch are undone. A sync does not start when the working tree has uncommitted changes, or when the base branch holds another version of the token file.
- **Deleting a project asks first.** The question says what is kept: the repositories, their local checkouts and the design system.

## 4. 1:1 CLI == stdio MCP Surface

| Tool | Side Effects | Description |
| :--- | :--- | :--- |
| `github_auth_status` | `read_only` | Signed-in user & accessible org count (never returns tokens) |
| `github_orgs_list` | `network_read` | List organizations and `can_create_repo` flags |
| `github_repos_list` | `network_read` | List accessible repos across orgs |
| `github_repo_create` | `network_write` | Create a new repo in an allowed org/account |
| `github_repo_clone_and_link` | `local_write` | Clone an uncloned GitHub repo to chosen path and link to a Project |
| `project_list` | `read_only` | List local/synced Projects and bound design systems |
| `project_create` | `local_write` | Create a new Project bound to a Design System |
| `project_add_repo` | `local_write` | Attach a GitHub repo and platform target to a Project |
| `project_sync_design` | `network_write` | Open design-sync PRs across linked repos |
