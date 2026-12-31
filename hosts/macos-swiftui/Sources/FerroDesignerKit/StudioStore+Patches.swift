import Foundation

public extension StudioStore {
    /// Opens a pull request with exactly the files in `patch`, and records it on the linked repository.
    func openPatchPR(_ patch: RepoDriftPatch) async -> Result<GitHubPRSummary, GitHubServiceError> {
        guard let system = activeDesignSystem,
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
