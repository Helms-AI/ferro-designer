import Foundation

public extension StudioStore {
    /// Opens a pull request with exactly the files in `patch`, and records it on the linked repository.
    func openPatchPR(_ patch: RepoDriftPatch) async -> Result<GitHubPRSummary, GitHubServiceError> {
        guard let system = projectDesignSystem,
              let repo = activeProject?.repos.first(where: { $0.fullName.lowercased() == patch.repoFullName.lowercased() }) else {
            return .failure(.invalidInput("\(patch.repoFullName) is not linked to the active project."))
        }
        let projectID = activeProjectID
        let result = await githubService.createPatchPR(repo: repo, patch: patch, designSystem: system, policy: policy)
        let status: String
        switch result {
        case .success(let pr):
            status = pr.number > 0 ? "PR #\(pr.number)" : "PR Created"
            lastSyncMessage = "Opened PR for \(repo.fullName)"
            log("github", "Opened patch PR for \(repo.fullName): \(pr.url)")
        case .failure(let error):
            status = "Sync blocked"
            lastSyncMessage = error.errorDescription ?? "Patch PR failed."
            log("github_error", lastSyncMessage)
        }
        if let p = projects.firstIndex(where: { $0.id == projectID }),
           let r = projects[p].repos.firstIndex(where: { $0.fullName == repo.fullName }) {
            projects[p].repos[r].syncStatus = status
            if case .success(let pr) = result {
                projects[p].repos[r].openPrUrl = pr.url
                projects[p].repos[r].openPrNumber = pr.number > 0 ? pr.number : nil
                try? persistence.saveProjects(projects)
            }
        }
        return result
    }

    /// Applies one staged patch to its file in the local clone, then removes it from the list.
    /// `git apply` changes nothing when the file no longer matches the patch.
    func applyStagedPatch(id: String) async -> Result<URL, StudioToolError> {
        guard let patch = stagedRepoPatches.first(where: { $0.id == id }) else {
            return .failure(.notFound(kind: "staged patch", id: id))
        }
        let repos = (activeProject.map { [$0] } ?? []) + projects
        guard let localPath = repos.flatMap(\.repos).first(where: {
            $0.fullName.lowercased() == patch.repoFullName.lowercased() && $0.localPath?.isEmpty == false
        })?.localPath else {
            return .failure(.failed("\(patch.repoFullName) has no local clone; link or clone it first"))
        }
        let root = URL(fileURLWithPath: localPath, isDirectory: true).resolvingSymlinksInPath()
        guard let target = try? PathValidator.ensureContained(child: root.appendingPathComponent(patch.relativePath), within: root) else {
            return .failure(.failed("\(patch.relativePath) is outside the repository"))
        }
        guard !patch.patchContent.contains("mode 120000") else {
            return .failure(.failed("this patch creates a symbolic link, which isn't allowed"))
        }
        guard let git = processRunner.resolveExecutable("git") else { return .failure(.failed("git is not installed")) }

        let content = patch.patchContent.hasSuffix("\n") ? patch.patchContent : patch.patchContent + "\n"
        func run(_ options: [String]) async -> ProcessResult {
            await processRunner.run(
                executable: git, args: ["apply", "--whitespace=nowarn"] + options + ["-"],
                stdinData: Data(content.utf8), cwd: root, timeoutSeconds: 30
            )
        }
        let listing = await run(["--numstat", "-z"])
        let paths = listing.stdout.split(separator: "\0").map { String($0.split(separator: "\t", maxSplits: 2).last ?? "") }
        guard listing.exitCode == 0, paths == [patch.relativePath] else {
            return .failure(.failed("this is not a complete patch for \(patch.relativePath); stage it again"))
        }
        let applied = await run([])
        guard applied.exitCode == 0 else {
            log("repo_patch_error", "Could not apply \(patch.relativePath): \(applied.stderr)")
            return .failure(.failed("\(patch.relativePath) has changed since this patch was made; stage it again"))
        }
        dismissStagedPatch(id: id)
        log("repo_patch", "Applied \(patch.relativePath) in \(patch.repoFullName)")
        return .success(target)
    }

    @discardableResult
    func dismissStagedPatch(id: String) -> Bool {
        guard stagedRepoPatches.contains(where: { $0.id == id }) else { return false }
        stagedRepoPatches.removeAll { $0.id == id }
        return true
    }

    func dismissAllStagedPatches() {
        stagedRepoPatches.removeAll()
    }
}
