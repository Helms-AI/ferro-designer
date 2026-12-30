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

- **One Source, Many Targets:** Updating a Design System token, theme, or component calculates exact per-repo deltas across every linked repository (`In Sync`, `N token diffs`, `PR #M Open`).
- **PR-Based Sync (Respects Branch Protection):** Clicking **`Sync Design to Repos`** compiles each repo's target format (`ferro-ui`, `macos-swiftui`, `windows-winui3`, `linux-gtk4`, `web-react`, `ios-android`) and opens a reviewable pull request per repository — never force-pushing or bypassing required CI checks.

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
