import Foundation

/// Projects, linked repositories and GitHub.
public enum ProjectTools: StudioToolModule {
    public static let tools: [StudioTool] = projectTools + repoTools + recommendationTools + githubTools

    static let platforms = ["ferro-ui", "ios-android", "linux-gtk4", "macos-swiftui", "tailwind-v4", "web-react", "windows-winui3"]
    private static let platformInput = ToolInput.text("Platform: \(platforms.joined(separator: ", "))")

    // MARK: - Projects

    private static let projectTools: [StudioTool] = [
        tool(.projectSelect, "project", "select", "Make a project the active one", writes: true,
             inputs: ["project": ToolInput.text("Project ID")], required: ["project"]) { ctx in
            _ = try ctx.arguments.requiredText("project")
            let project = try ctx.project()
            let deferred = ctx.store.performWhenAssistantIsIdle { $0.selectProject(id: project.id) }
            return [
                "project_id": .string(project.id), "name": .string(project.name),
                "applies_after_reply": .bool(deferred)
            ]
        },
        tool(.projectBindDesignSystem, "project", "bind-system", "Bind a design system to a project", writes: true,
             inputs: ["project": ToolInput.project, "system": ToolInput.text("Design system ID")], required: ["system"]) { ctx in
            _ = try ctx.arguments.requiredText("system")
            let project = try ctx.project()
            let system = try ctx.designSystem()
            ctx.store.bindDesignSystem(system.id, toProject: project.id)
            try requireSaved(ctx.store)
            return ["project_id": .string(project.id), "design_system_id": .string(system.id)]
        },
        tool(.projectDelete, "project", "delete",
             "Delete a project from Ferro Designer. Local clones and GitHub repositories are not deleted", writes: true, confirm: true,
             inputs: ["project": ToolInput.text("Project ID")], required: ["project"]) { ctx in
            _ = try ctx.arguments.requiredText("project")
            let project = try ctx.project()
            ctx.store.deleteProject(id: project.id)
            try requireSaved(ctx.store)
            return ["deleted_project_id": .string(project.id), "active_project_id": .text(ctx.store.activeProject?.id)]
        },
        tool(.projectAudit, "project", "audit", "Scan every cloned repository in a project for design drift",
             inputs: ["project": ToolInput.project]) { ctx in
            let project = try ctx.project()
            _ = try boundSystem(ctx, project)
            let (cloned, skipped) = split(project)
            guard !cloned.isEmpty else { throw StudioToolError.failed("no repository in \(project.id) is cloned; use repo_clone first") }
            let reports = ctx.store.scanAllProjectReposAdherence(projectID: project.id)
            return [
                "project_id": .string(project.id),
                "violation_count": .int(reports.reduce(0) { $0 + $1.violationCount }),
                "repos": .array(reports.map(reportValue)),
                "skipped": .array(skipped)
            ]
        },
        tool(.projectHealDrift, "project", "heal-drift",
             "Build drift fixes for one or every cloned repository in a project and stage them for review. No repository file changes", writes: true,
             inputs: ["project": ToolInput.project, "repo": ToolInput.text("Only this repository (owner/name)")]) { ctx in
            let project = try ctx.project()
            _ = try boundSystem(ctx, project)
            let healed = try heal(ctx, project)
            let names = Set(healed.patches.map { $0.repoFullName.lowercased() })
            let staged = ctx.store.stagedRepoPatches.filter { names.contains($0.repoFullName.lowercased()) }
            return [
                "project_id": .string(project.id),
                "message": .string(healed.message),
                "staged_patches": .array(staged.map { patch in
                    ["id": .string(patch.id), "repo": .string(patch.repoFullName), "file": .string(patch.relativePath), "summary": .string(patch.summary)]
                }),
                "skipped": .array(healed.skipped)
            ]
        },
        tool(.projectSyncDesign, "project", "sync-design",
             "Commit design tokens to a branch and open a GitHub pull request for one, several or all linked repositories", writes: true, confirm: true,
             inputs: ["project": ToolInput.project, "repos": ToolInput.list("Repositories as owner/name (default: all linked)")]) { ctx in
            let project = try ctx.project()
            _ = try boundSystem(ctx, project)
            let names = ctx.arguments.textList("repos") ?? project.repos.map(\.fullName)
            guard !names.isEmpty else { throw StudioToolError.failed("project \(project.id) has no linked repositories") }
            let outcomes = await ctx.store.openBatchSyncPRs(repoFullNames: names, projectID: project.id)
            let succeeded = outcomes.filter(\.succeeded).count
            var output: StudioToolOutput = [
                "ok": .bool(succeeded > 0),
                "project_id": .string(project.id),
                "succeeded": .int(succeeded),
                "failed": .int(outcomes.count - succeeded),
                "repos": .array(outcomes.map { outcome in
                    [
                        "repo": .string(outcome.repoFullName), "ok": .bool(outcome.succeeded),
                        "pr_url": .text(outcome.prURL), "pr_number": outcome.prNumber.map(ToolValue.int) ?? .null, "error": .text(outcome.error)
                    ]
                })
            ]
            if succeeded == 0 { output.fields["error"] = "no pull request was opened; see repos for each reason" }
            return output
        },
        tool(.projectComponentSource, "project", "component-source",
             "List the files the design system's components become in a cloned repository, in the repository's own stack, and what changes in each. Writes nothing",
             inputs: [
                "project": ToolInput.project, "repo": ToolInput.repo,
                "file": ToolInput.text("Path of one listed file, to get its content and its diff")
             ], required: ["repo"]) { ctx in
            let plan = try ctx.store.componentSourcePlan(for: ctx.linkedRepo().fullName, projectID: ctx.project().id)
            var output = componentSource(plan)
            if let path = ctx.arguments.text("file") {
                guard let file = plan.files.first(where: { $0.path == path }) else {
                    throw StudioToolError.notFound(kind: "file", id: path)
                }
                output.fields["file"] = [
                    "path": .string(file.path), "change": .string(file.change.rawValue), "content": .string(file.content), "diff": .string(file.diff)
                ]
            }
            return output
        },
        tool(.projectSiteComponents, "project", "site-components",
             "List the components a cloned repository already has, by tier of atomic design: atoms, molecules, organisms, templates and pages. "
                + "Says when the site does not use atomic design. Writes nothing",
             inputs: ["project": ToolInput.project, "repo": ToolInput.repo], required: ["repo"]) { ctx in
            let repo = try ctx.linkedRepo()
            guard let layout = try ctx.store.siteLayout(for: repo.fullName, projectID: ctx.project().id) else {
                return [
                    "repo": .string(repo.fullName), "atomic_design": false, "tiers": .array([]),
                    "note": .string(
                        "\(repo.fullName) has no two folders named atoms, molecules or organisms, so it does not use atomic design. "
                            + "Its components go in one folder.")
                ]
            }
            let tiers = ComponentTier.allCases.map { tier -> ToolValue in
                [
                    "tier": .string(tier.rawValue), "folder": .string(layout.folder(for: tier)), "has_folder": .bool(layout.folders[tier] != nil),
                    "components": .array(layout.components(in: tier).map {
                        ["name": .string($0.name), "path": .string($0.path), "from_design_system": .bool($0.isFromDesignSystem)]
                    })
                ]
            }
            return ["repo": .string(repo.fullName), "atomic_design": true, "parent": .string(layout.parent), "tiers": .array(tiers)]
        },
        tool(.projectSyncComponents, "project", "sync-components",
             "Commit the design system's components to a branch of a cloned repository, as code in its own stack, and open a GitHub pull request. "
                + "Also writes DESIGN_PLACEMENTS.md, which says where each placed component goes. Does not change a page",
             writes: true, confirm: true, inputs: ["project": ToolInput.project, "repo": ToolInput.repo], required: ["repo"]) { ctx in
            let project = try ctx.project()
            let repo = try ctx.linkedRepo()
            let plan = try ctx.store.componentSourcePlan(for: repo.fullName, projectID: project.id)
            let pr = try await ctx.store.openComponentSourcePR(for: repo.fullName, projectID: project.id).get()
            var output = componentSource(plan)
            output.fields["pr_url"] = .string(pr.url)
            output.fields["pr_number"] = pr.number > 0 ? .int(pr.number) : .null
            return output
        },
        tool(.dsAdoptFromRepo, "project", "adopt-system",
             "Create a design system from a cloned repository's existing styles and optionally bind it to the project", writes: true,
             inputs: [
                "project": ToolInput.project, "repo": ToolInput.repo,
                "bind": ToolInput.flag("Bind the new system to the project (default: true)"),
                "overwrite": ToolInput.flag("Replace a design system that has the same ID (default: false)")
             ], required: ["repo"]) { ctx in
            let project = try ctx.project()
            let repo = try ctx.linkedRepo()
            let bind = try ctx.arguments.bool("bind") ?? true
            let overwrite = try ctx.arguments.bool("overwrite") ?? false
            let extracted = try ctx.store.extractDesignSystemFromRepo(fullName: repo.fullName, projectID: project.id).get()
            let id = extracted.designSystem.id
            if !overwrite, ctx.store.designSystems.contains(where: { $0.id == id }) {
                throw StudioToolError.failed("design system \(id) already exists; pass overwrite=true to replace it")
            }
            ctx.store.adoptExtractedDesignSystem(extracted, bindToActiveProject: bind, projectID: project.id)
            guard ctx.store.persistence.loadDesignSystems().contains(where: { $0.id == id }) else {
                throw StudioToolError.failed("design system \(id) could not be saved")
            }
            try requireSaved(ctx.store)
            return [
                "design_system_id": .string(id), "name": .string(extracted.designSystem.name), "bound": .bool(bind),
                "token_count": .int(extracted.designSystem.tokens.count), "components": .strings(extracted.detectedComponents)
            ]
        }
    ]

    // MARK: - Linked repositories

    private static let repoTools: [StudioTool] = [
        tool(.repoStatus, "repo", "status", "Show clone, platform, sync and pull request status for linked repositories",
             inputs: [
                "project": ToolInput.project, "repo": ToolInput.text("Only this repository (owner/name)"),
                "check_prs": ToolInput.flag("Ask GitHub for open pull requests (default: false)")
             ]) { ctx in
            let id = try ctx.project().id
            if try ctx.arguments.bool("check_prs") == true { await ctx.store.refreshOpenPRs(projectID: id) }
            let project = try ctx.project()
            let system = try boundSystem(ctx, project)
            let repos = ctx.arguments.text("repo") == nil ? project.repos : [try ctx.linkedRepo()]
            return [
                "project_id": .string(project.id), "design_system_id": .string(system.id),
                "repos": .array(repos.map { statusValue($0, system: system, store: ctx.store) })
            ]
        },
        tool(.repoDiffPreview, "repo", "diff", "Preview the token file change that a sync would make in a cloned repository",
             inputs: ["project": ToolInput.project, "repo": ToolInput.repo], required: ["repo"]) { ctx in
            let system = try boundSystem(ctx, try ctx.project())
            let repo = try ctx.linkedRepo()
            _ = try cloneURL(repo)
            guard !repo.syncPath.isEmpty else { throw StudioToolError.failed("\(repo.fullName) has no sync path; use repo_redetect_stack or repo_update") }
            let diff = ctx.store.pendingSyncDiff(for: repo, designSystem: system)
            let sync = system.tokenFileSync(for: repo)
            let plan = system.syncPullRequestPlan
            return [
                "repo": .string(repo.fullName), "sync_path": .string(repo.syncPath), "has_changes": .bool(diff.hasChanges),
                "changed_lines": .int(diff.changedLines), "summary": .string(diff.summary),
                "layout": .string(sync.layout.rawValue), "effect": .string(sync.effect),
                "changes": .array(sync.changes.map { change in
                    ["name": .string(change.name), "scope": .string(change.scope), "current": .text(change.current), "expected": .string(change.expected)]
                }),
                "repository_only": .array(sync.repositoryOnly.map(ToolValue.string)),
                "pull_request": [
                    "branch": .string(plan.branch), "title": .string(plan.title),
                    "also_writes": .array(plan.companionFiles.map(ToolValue.string))
                ],
                "diff": .string(diff.diffPreview)
            ]
        },
        tool(.repoClone, "repo", "clone",
             "Clone a GitHub repository into a new folder and link it, or link a folder that is already cloned. Never overwrites a folder", writes: true,
             inputs: [
                "project": ToolInput.project, "repo": ToolInput.text("GitHub repository as owner/name"),
                "parent_dir": ToolInput.text("Absolute folder to clone into; a new subfolder is created"),
                "local_path": ToolInput.text("Absolute path of an existing clone to link instead"),
                "platform": platformInput
             ], required: ["repo"]) { ctx in
            let project = try ctx.project()
            let name = try PathValidator.validateRepoFullName(ctx.arguments.requiredText("repo"))
            let platform = try platformArgument(ctx.arguments)
            let shouldClone: Bool
            let folder: URL
            switch (ctx.arguments.text("parent_dir"), ctx.arguments.text("local_path")) {
            case (let parent?, nil):
                folder = try absoluteURL(parent, argument: "parent_dir")
                try requireNewFolder(repo: name, in: folder)
                shouldClone = true
            case (nil, let local?):
                folder = try existingFolder(local, argument: "local_path")
                shouldClone = false
            default:
                throw StudioToolError.failed("pass either parent_dir to clone, or local_path to link an existing clone")
            }
            try await link(name, folder: folder, shouldClone: shouldClone, platform: platform, project: project, store: ctx.store)
            return try linkedOutput(name, projectID: project.id, store: ctx.store, extra: ["cloned": .bool(shouldClone)])
        },
        tool(.repoUpdate, "repo", "update", "Change a linked repository's platform, token file path or local folder", writes: true,
             inputs: [
                "project": ToolInput.project, "repo": ToolInput.repo, "platform": platformInput,
                "sync_path": ToolInput.text("Token file path inside the repository"),
                "local_path": ToolInput.text("Absolute path of the local clone; an empty value clears it")
             ], required: ["repo"]) { ctx in
            let project = try ctx.project()
            let repo = try ctx.linkedRepo()
            var platform = try platformArgument(ctx.arguments)
            var syncPath = ctx.arguments.text("sync_path")
            var localPath = ctx.arguments["local_path"]?.textValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard platform != nil || syncPath != nil || localPath != nil else {
                throw StudioToolError.failed("nothing to change; pass platform, sync_path or local_path")
            }
            if let syncPath, syncPath.hasPrefix("/") || syncPath.split(separator: "/").contains("..") {
                throw StudioToolError.invalidArgument(name: "sync_path", reason: "must be a path inside the repository")
            }
            if let raw = localPath, !raw.isEmpty {
                let folder = try existingFolder(raw, argument: "local_path")
                localPath = folder.path
                if platform == nil, let stack = ctx.store.githubService.detectRepoStack(at: folder) {
                    platform = stack.platformTarget
                    syncPath = syncPath ?? stack.syncPath
                }
            }
            ctx.store.updateLinkedRepo(fullName: repo.fullName, platformTarget: platform, syncPath: syncPath, localPath: localPath, projectID: project.id)
            return try linkedOutput(repo.fullName, projectID: project.id, store: ctx.store)
        },
        tool(.repoRedetectStack, "repo", "redetect", "Detect a cloned repository's platform and token file path again", writes: true,
             inputs: ["project": ToolInput.project, "repo": ToolInput.repo], required: ["repo"]) { ctx in
            let project = try ctx.project()
            let repo = try ctx.linkedRepo()
            _ = try cloneURL(repo)
            ctx.store.redetectLinkedRepoStack(fullName: repo.fullName, projectID: project.id)
            var output = try linkedOutput(repo.fullName, projectID: project.id, store: ctx.store)
            output.fields["detected"] = .bool(output.fields["platform"] != "undetected")
            return output
        },
        tool(.repoUnlink, "repo", "unlink",
             "Remove a repository from a project. The local clone and the GitHub repository are not deleted", writes: true, confirm: true,
             inputs: ["project": ToolInput.project, "repo": ToolInput.repo], required: ["repo"]) { ctx in
            let project = try ctx.project()
            let repo = try ctx.linkedRepo()
            ctx.store.unlinkGitHubRepo(fullName: repo.fullName, projectID: project.id)
            try requireSaved(ctx.store)
            return ["project_id": .string(project.id), "unlinked_repo": .string(repo.fullName), "local_path_kept": .text(repo.localPath)]
        }
    ]

    // MARK: - Recommendations

    private static let recommendationTools: [StudioTool] = [
        tool(.repoRecommendationsList, "repo", "recommendations", "List GitHub repositories that may belong in a project",
             inputs: ["project": ToolInput.project, "refresh": ToolInput.flag("Analyze again instead of using earlier results")]) { ctx in
            let project = try ctx.project()
            let store = ctx.store
            if store.availableRepos.isEmpty { try await loadRepos(store, owner: nil) }
            let refresh = try ctx.arguments.bool("refresh") ?? false
            if refresh || store.repoRecommendationsByProject[project.id] == nil {
                await ctx.ensureHarnesses()
                await store.refreshRepoRecommendations(force: refresh, projectID: project.id)
            }
            let result = store.repoRecommendationsByProject[project.id]
            return [
                "project_id": .string(project.id), "source": .text(result?.source.label), "note": .text(result?.note),
                "recommendations": .array(store.visibleRecommendations(for: project).map { rec in
                    [
                        "repo": .string(rec.fullName), "reason": .string(rec.reason), "confidence": .string(rec.confidence.rawValue),
                        "description": .string(rec.description), "private": .bool(rec.isPrivate),
                        "platform": .text(rec.detectedStack?.platformTarget), "local_path": .text(rec.localCheckoutPath)
                    ]
                }),
                "dismissed": .strings(store.dismissedRepoRecommendationsByProject[project.id] ?? [])
            ]
        },
        tool(.repoRecommendationDismiss, "repo", "dismiss-recommendation", "Hide a recommended repository, or show all hidden ones again", writes: true,
             inputs: [
                "project": ToolInput.project, "repo": ToolInput.text("Repository to hide (owner/name)"),
                "reset": ToolInput.flag("Show every hidden recommendation again")
             ]) { ctx in
            let project = try ctx.project()
            if try ctx.arguments.bool("reset") == true {
                ctx.store.clearDismissedRecommendations(projectID: project.id)
            } else {
                let name = try PathValidator.validateRepoFullName(ctx.arguments.requiredText("repo"))
                ctx.store.dismissRecommendedRepo(name, projectID: project.id)
            }
            return ["project_id": .string(project.id), "dismissed": .strings(ctx.store.dismissedRepoRecommendationsByProject[project.id] ?? [])]
        }
    ]

    // MARK: - GitHub

    private static let githubTools: [StudioTool] = [
        tool(.githubAuthStatus, "github", "auth-status", "Show the signed-in GitHub account and other available accounts") { ctx in
            let error = await ctx.store.refreshGitHubIdentity()
            return [
                "authenticated": .bool(error == nil), "login": .text(ctx.store.githubUser.isEmpty ? nil : ctx.store.githubUser),
                "accounts": .array(ctx.store.githubAccounts.map { ["login": .string($0.login), "active": .bool($0.isActive)] }),
                "error": .text(error?.errorDescription)
            ]
        },
        tool(.githubAccountSwitch, "github", "switch-account",
             "Switch the active GitHub CLI account. This affects every app that uses gh on this Mac", writes: true, confirm: true,
             inputs: ["login": ToolInput.text("GitHub account name")], required: ["login"]) { ctx in
            let login = try ctx.arguments.requiredText("login")
            await ctx.store.switchGitHubAccount(login: login)
            guard ctx.store.githubUser.lowercased() == login.lowercased() else {
                throw StudioToolError.failed(ctx.store.githubError ?? "GitHub is still signed in as \(ctx.store.githubUser)")
            }
            return ["login": .string(ctx.store.githubUser)]
        },
        tool(.githubReposList, "github", "repos", "List GitHub repositories the signed-in account can use",
             inputs: [
                "owner": ToolInput.text("Only this user or organization"), "query": ToolInput.text("Text in the name or description"),
                "limit": ToolInput.integer("Most repositories to return, 1 to 500 (default: 100)")
             ]) { ctx in
            let owner = ctx.arguments.text("owner")
            let query = ctx.arguments.text("query")?.lowercased()
            let limit = try ctx.arguments.int("limit", in: 1...500) ?? 100
            try await loadRepos(ctx.store, owner: owner)
            let matches = ctx.store.availableRepos.filter { repo in
                (owner == nil || repo.owner.lowercased() == owner?.lowercased())
                    && (query.map { repo.nameWithOwner.lowercased().contains($0) || repo.description.lowercased().contains($0) } ?? true)
            }
            return [
                "total": .int(matches.count),
                "repos": .array(matches.prefix(limit).map { repo in
                    [
                        "repo": .string(repo.nameWithOwner), "description": .string(repo.description), "private": .bool(repo.isPrivate),
                        "archived": .bool(repo.isArchived), "can_push": .bool(repo.canPush), "default_branch": .string(repo.defaultBranch)
                    ]
                })
            ]
        },
        tool(.githubRepoCreate, "github", "create-repo", "Create a GitHub repository, link it to a project and optionally clone it",
             writes: true, confirm: true,
             inputs: [
                "project": ToolInput.project, "owner": ToolInput.text("GitHub user or organization"), "name": ToolInput.text("Repository name"),
                "description": ToolInput.text("Repository description"), "private": ToolInput.flag("Private repository (default: true)"),
                "parent_dir": ToolInput.text("Absolute folder to clone into (default: do not clone)"), "platform": platformInput
             ], required: ["owner", "name"]) { ctx in
            let project = try ctx.project()
            let owner = try ctx.arguments.requiredText("owner")
            let name = try ctx.arguments.requiredText("name")
            let fullName = try PathValidator.validateRepoFullName("\(owner)/\(name)")
            let isPrivate = try ctx.arguments.bool("private") ?? true
            let platform = try platformArgument(ctx.arguments)
            let parent = try ctx.arguments.text("parent_dir").map { try absoluteURL($0, argument: "parent_dir") }
            if let parent { try requireNewFolder(repo: fullName, in: parent) }

            // Clone separately, so a failed clone can't hide that the repository now exists.
            try await ctx.store.createAndLinkGitHubRepo(
                owner: owner, name: name, description: ctx.arguments.text("description") ?? "", isPrivate: isPrivate,
                platformTarget: platform, cloneParent: nil, projectID: project.id
            ).get()
            var cloneError: String?
            if let parent {
                do { try await link(fullName, folder: parent, shouldClone: true, platform: platform, project: project, store: ctx.store) }
                catch { cloneError = SecretRedactor.redact(error.localizedDescription) }
            }
            return try linkedOutput(fullName, projectID: project.id, store: ctx.store, extra: [
                "private": .bool(isPrivate), "url": .string("https://github.com/\(fullName)"), "clone_error": .text(cloneError)
            ])
        }
    ]

    // MARK: - Helpers

    private static func tool(
        _ id: StudioCapabilityID, _ verb: String, _ subverb: String, _ summary: String,
        writes: Bool = false, confirm: Bool = false,
        inputs: [String: [String: String]] = [:], required: [String] = [],
        handler: @escaping StudioTool.Handler
    ) -> StudioTool {
        StudioTool(StudioCapabilityDescriptor(
            id: id, cliVerb: verb, cliSubverb: subverb, category: verb == "repo" ? "repos" : "projects", summary: summary,
            mutatesDisk: writes, inputProperties: inputs, requiredInputs: required, requiresConfirmation: confirm
        )) { ctx in
            // Store methods start the file watcher; a store loaded for one call must not keep it running.
            defer { if !ctx.isLiveApp { ctx.store.stopWorkspaceWatcher() } }
            return try await handler(ctx)
        }
    }

    private static func componentSource(_ plan: ComponentSourcePlan) -> StudioToolOutput {
        var output: StudioToolOutput = [
            "repo": .string(plan.repoFullName), "design_system": .string(plan.systemName),
            "stack": .string(plan.target.dialect.label), "folder": .string(plan.target.folder),
            "components": .strings(plan.components), "summary": .string(plan.summary),
            "files": .array(plan.files.map { ["path": .string($0.path), "change": .string($0.change.rawValue)] }),
            "notes": .strings(plan.notes),
            "pull_request": ["branch": .string(plan.branch), "title": .string(plan.title)]
        ]
        // Only a site with tier folders has this. Each component goes in the folder of its tier.
        if let layout = plan.target.layout {
            output.fields["atomic_design"] = [
                "parent": .string(layout.parent),
                "folders": .object(Dictionary(uniqueKeysWithValues: ComponentTier.allCases.map { ($0.rawValue, ToolValue.string(layout.folder(for: $0))) }))
            ]
        }
        return output
    }

    @MainActor
    private static func boundSystem(_ ctx: StudioToolContext, _ project: GitHubProject) throws -> DesignSystemModel {
        guard let system = ctx.store.designSystem(forProject: project.id) else {
            throw StudioToolError.notFound(kind: "design system", id: project.designSystemId)
        }
        return system
    }

    /// Store methods ignore write errors, so compare with the disk. Sync status is recomputed, not saved.
    @MainActor
    private static func requireSaved(_ store: StudioStore) throws {
        func comparable(_ projects: [GitHubProject]) -> [GitHubProject] {
            projects.map { project in
                var project = project
                for index in project.repos.indices { project.repos[index].syncStatus = "" }
                return project
            }
        }
        guard comparable(store.persistence.loadProjects()) == comparable(store.projects) else {
            throw StudioToolError.failed("the change could not be saved to projects.json")
        }
    }

    @MainActor
    private static func link(
        _ name: String, folder: URL, shouldClone: Bool, platform: String?, project: GitHubProject, store: StudioStore
    ) async throws {
        if store.project(project.id)?.repos.contains(where: { $0.fullName.lowercased() == name.lowercased() }) == true {
            try await store.attachOrCloneExistingLinkedRepo(fullName: name, folder: folder, shouldClone: shouldClone, projectID: project.id).get()
            if let platform {
                store.updateLinkedRepo(fullName: name, platformTarget: platform, syncPath: nil, localPath: nil, projectID: project.id)
            }
        } else if shouldClone {
            try await store.cloneAndLinkRepo(fullName: name, platformTarget: platform, cloneParent: folder, projectID: project.id).get()
        } else {
            store.linkGitHubRepo(fullName: name, platformTarget: platform, cloneDestination: folder.path, projectID: project.id)
        }
    }

    @MainActor
    private static func linkedOutput(
        _ name: String, projectID: String, store: StudioStore, extra: [String: ToolValue] = [:]
    ) throws -> StudioToolOutput {
        guard let repo = store.project(projectID)?.repos.first(where: { $0.fullName.lowercased() == name.lowercased() }) else {
            throw StudioToolError.failed("\(name) could not be linked to \(projectID)")
        }
        try requireSaved(store)
        let fields: [String: ToolValue] = [
            "project_id": .string(projectID), "repo": .string(repo.fullName), "platform": .string(repo.platformTarget),
            "sync_path": .string(repo.syncPath), "local_path": .text(repo.localPath), "status": .string(repo.syncStatus)
        ]
        return StudioToolOutput(fields.merging(extra) { _, new in new })
    }

    @MainActor
    private static func statusValue(_ repo: LinkedRepo, system: DesignSystemModel, store: StudioStore) -> ToolValue {
        let diff = store.pendingSyncDiff(for: repo, designSystem: system)
        let report = store.adherenceReportsByRepo[repo.fullName]
        return [
            "repo": .string(repo.fullName), "cloned": .bool(repo.localPath?.isEmpty == false), "local_path": .text(repo.localPath),
            "platform": .string(repo.platformTarget), "sync_path": .string(repo.syncPath), "status": .string(diff.summary),
            "has_changes": .bool(diff.hasChanges), "changed_lines": .int(diff.changedLines), "default_branch": .text(repo.defaultBranch),
            "open_pr_number": repo.openPrNumber.map(ToolValue.int) ?? .null, "open_pr_url": .text(repo.openPrUrl),
            "last_scan_violations": report.map { .int($0.violationCount) } ?? .null
        ]
    }

    private static func reportValue(_ report: RepoAdherenceReport) -> ToolValue {
        let shown = 50
        return [
            "repo": .string(report.repoFullName), "scanned_files": .int(report.scannedFiles), "violation_count": .int(report.violationCount),
            "baseline_count": .int(report.baselineCount), "delta": .int(report.delta), "violations_truncated": .bool(report.violations.count > shown),
            "violations": .array(report.violations.prefix(shown).map { item in
                [
                    "location": .string(item.location), "category": .string(item.category.rawValue), "severity": .string(item.severity.rawValue),
                    "found": .string(item.foundValue), "suggested_token": .text(item.suggestedToken), "message": .string(item.message)
                ]
            })
        ]
    }

    /// What a heal run staged: the patches built, the repositories left out and one sentence for the person.
    private struct HealOutcome {
        let patches: [RepoDriftPatch]
        let skipped: [ToolValue]
        let message: String
    }

    /// Heals the named `repo`, or every cloned repository of the project when none is named.
    @MainActor
    private static func heal(_ ctx: StudioToolContext, _ project: GitHubProject) throws -> HealOutcome {
        if ctx.arguments.text("repo") != nil {
            let repo = try ctx.linkedRepo()
            _ = try cloneURL(repo)
            let patch = ctx.store.healRepoDrift(fullName: repo.fullName, projectID: project.id)
            return HealOutcome(
                patches: patch.map { [$0] } ?? [], skipped: [],
                message: StudioStore.healSummary(forRepository: repo.fullName, patch: patch)
            )
        }
        let (cloned, skipped) = split(project)
        guard !cloned.isEmpty else { throw StudioToolError.failed("no repository in \(project.id) is cloned; use repo_clone first") }
        let patches = ctx.store.healAllProjectDrift(projectID: project.id)
        return HealOutcome(patches: patches, skipped: skipped, message: StudioStore.healSummary(for: patches))
    }

    private static func split(_ project: GitHubProject) -> (cloned: [LinkedRepo], skipped: [ToolValue]) {
        var cloned: [LinkedRepo] = []
        var skipped: [ToolValue] = []
        for repo in project.repos {
            do {
                _ = try cloneURL(repo)
                cloned.append(repo)
            } catch {
                skipped.append(["repo": .string(repo.fullName), "reason": .string(error.localizedDescription)])
            }
        }
        return (cloned, skipped)
    }

    private static func cloneURL(_ repo: LinkedRepo) throws -> URL {
        guard let path = repo.localPath, !path.isEmpty else {
            throw StudioToolError.failed("\(repo.fullName) is not cloned; use repo_clone first")
        }
        return try existingFolder(path, argument: "local_path")
    }

    private static func platformArgument(_ arguments: StudioToolArguments) throws -> String? {
        guard let raw = arguments.text("platform")?.lowercased() else { return nil }
        guard platforms.contains(raw) else {
            throw StudioToolError.invalidArgument(name: "platform", reason: "'\(raw)' is not one of \(platforms.joined(separator: ", "))")
        }
        return raw
    }

    private static func absoluteURL(_ raw: String, argument: String) throws -> URL {
        let path = (raw as NSString).expandingTildeInPath
        guard path.hasPrefix("/") else { throw StudioToolError.invalidArgument(name: argument, reason: "must be an absolute path") }
        return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
    }

    private static func existingFolder(_ raw: String, argument: String) throws -> URL {
        let url = try absoluteURL(raw, argument: argument)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw StudioToolError.invalidArgument(name: argument, reason: "folder does not exist: \(url.path)")
        }
        return url
    }

    private static func requireNewFolder(repo: String, in parent: URL) throws {
        let target = parent.appendingPathComponent(repo.split(separator: "/").last.map(String.init) ?? repo, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: target.path) else {
            throw StudioToolError.failed("\(target.path) already exists; use repo_clone with local_path to link it, or choose another folder")
        }
    }

    @MainActor
    private static func loadRepos(_ store: StudioStore, owner: String?) async throws {
        store.githubError = nil
        await store.loadRepos(owner: owner)
        if let error = store.githubError { throw StudioToolError.failed(error) }
    }
}
