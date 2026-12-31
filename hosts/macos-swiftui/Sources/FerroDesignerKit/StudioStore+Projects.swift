import Foundation

/// Project lookups and operations that work on any project, not only the active one.
extension StudioStore {
    /// The project with this ID, or the active project when nil.
    func project(_ id: String?) -> GitHubProject? {
        guard let id else { return activeProject }
        return projects.first { $0.id == id }
    }

    func projectIndex(_ id: String?) -> Int? {
        let target = id ?? activeProjectID
        return projects.firstIndex { $0.id == target }
    }

    func isActiveProject(_ id: String?) -> Bool {
        id == nil || id == activeProject?.id
    }

    /// The system a named project is bound to; the open system when no project is named or bound.
    func designSystem(forProject id: String?) -> DesignSystemModel? {
        guard let id, let bound = project(id)?.designSystemId, !bound.isEmpty else { return activeDesignSystem }
        return designSystems.first { $0.id == bound }
    }

    /// The change a sync would make to the repository's token file.
    func pendingSyncDiff(for repo: LinkedRepo, designSystem: DesignSystemModel) -> RepoDiffResult {
        let content = repo.syncPath.isEmpty
            ? designSystem.exportTarget(repo.platformTarget)
            : designSystem.expectedTokenFileContent(platformTarget: repo.platformTarget, syncPath: repo.syncPath)
        return githubService.inspectRepoDiff(repo: repo, exportedContent: content)
    }

    /// Stages one complete patch per file. An earlier heal patch for the same file is replaced;
    /// patches staged from elsewhere are kept.
    func stageHealPatch(_ patch: RepoDriftPatch, for repo: LinkedRepo) {
        guard let localPath = repo.localPath else { return }
        let root = URL(fileURLWithPath: localPath, isDirectory: true)
        var staged = stagedRepoPatches
        for path in patch.patchedFiles {
            guard let updated = patch.fileReplacements[path] else { continue }
            let current = (try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)) ?? ""
            let content = RepoDriftPatchBuilder.unifiedDiff(path: path, old: current, new: updated, maxLines: .max)
            let origin = "heal:\(repo.fullName.lowercased()):\(path)"
            if staged.contains(where: {
                $0.repoFullName.lowercased() == repo.fullName.lowercased() && $0.relativePath == path && $0.patchContent == content
            }) { continue }
            staged.removeAll { $0.proposalID == origin }
            staged.append(StagedRepoPatch(
                proposalID: origin,
                repoFullName: repo.fullName,
                relativePath: path,
                summary: "Fix design drift in \(path)",
                patchContent: content
            ))
        }
        stagedRepoPatches = staged
    }

    public static func healSummary(for patches: [RepoDriftPatch]) -> String {
        guard !patches.isEmpty else { return "No drift patches needed across linked repositories." }
        let files = patches.reduce(0) { $0 + $1.patchedFiles.count }
        return "Staged \(files) file patch\(files == 1 ? "" : "es") from \(patches.count) repositor\(patches.count == 1 ? "y" : "ies"). Open Staged in the assistant to review."
    }

    /// Recommendations for a project without linked or dismissed repositories.
    func visibleRecommendations(for project: GitHubProject) -> [RepoRecommendation] {
        let hidden = Set((project.repos.map(\.fullName) + (dismissedRepoRecommendationsByProject[project.id] ?? [])).map { $0.lowercased() })
        return (repoRecommendationsByProject[project.id]?.recommendations ?? []).filter { !hidden.contains($0.fullName.lowercased()) }
    }

    /// Reads the signed-in GitHub account without loading repositories.
    func refreshGitHubIdentity() async -> GitHubServiceError? {
        githubAccounts = await githubService.listAuthAccounts()
        switch await githubService.currentUser() {
        case .success(let login):
            githubUser = login
            return nil
        case .failure(let error):
            githubUser = ""
            return error
        }
    }
}
