import XCTest
@testable import FerroDesignerKit

/// In-memory GitHub. File-based checks use the real service with no executables.
private final class FakeGitHub: GitHubServing, @unchecked Sendable {
    private let lock = NSLock()
    private let files = LiveGitHubService(processRunner: OfflineProcessRunner(), searchRoots: [])
    private var _login = "octo"
    private var _cloned: [String] = []
    private var _synced: [String] = []
    private var _failing: Set<String> = []
    private var _cloneFails = false

    var cloned: [String] { lock.withLock { _cloned } }
    var synced: [String] { lock.withLock { _synced } }
    func failSync(_ names: Set<String>) { lock.withLock { _failing = names } }
    func failClones() { lock.withLock { _cloneFails = true } }

    func currentUser() async -> Result<String, GitHubServiceError> { .success(lock.withLock { _login }) }
    func listAuthAccounts() async -> [GitHubAuthAccount] {
        let login = lock.withLock { _login }
        return ["octo", "hubot"].map { GitHubAuthAccount(login: $0, isActive: $0 == login) }
    }
    func switchAuthAccount(login: String) async -> Result<Void, GitHubServiceError> {
        guard ["octo", "hubot"].contains(login) else { return .failure(.commandFailed("no account \(login)")) }
        lock.withLock { _login = login }
        return .success(())
    }
    func listOrgs() async -> Result<[GitHubOrg], GitHubServiceError> { .success([GitHubOrg(login: "acme", canCreateRepos: true, role: "Member")]) }
    func listRepos(owner: String?) async -> Result<[GitHubRepoSummary], GitHubServiceError> {
        let names: [(String, String)] = [("acme", "web"), ("acme", "design-tokens"), ("octo", "site")]
        return .success(names.map { (owner: String, name: String) in
            GitHubRepoSummary(nameWithOwner: "\(owner)/\(name)", owner: owner, defaultBranch: "main", isPrivate: true, description: "\(name) ui", htmlUrl: "", canPush: true)
        })
    }
    func cloneRepo(fullName: String, destinationParent: URL) async -> Result<URL, GitHubServiceError> {
        if lock.withLock({ _cloneFails }) { return .failure(.commandFailed("network down")) }
        lock.withLock { _cloned.append(fullName) }
        let url = destinationParent.appendingPathComponent(String(fullName.split(separator: "/")[1]), isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try? Data("// swift-tools-version:6.0".utf8).write(to: url.appendingPathComponent("Package.swift"))
        return .success(url)
    }
    func createRepo(owner: String, name: String, description: String, isPrivate: Bool, cloneParent: URL?, policy: ProcessPolicy) async -> Result<(repo: GitHubRepoSummary, localURL: URL?), GitHubServiceError> {
        guard policy.allowStorageSync else { return .failure(.policyDenied("Storage Sync is off")) }
        return .success((GitHubRepoSummary(nameWithOwner: "\(owner)/\(name)", owner: owner, defaultBranch: "main", isPrivate: isPrivate, description: description, htmlUrl: "", canPush: true), nil))
    }
    func detectLocalCheckout(for fullName: String) -> URL? { nil }
    func detectRepoStack(at repoURL: URL) -> DetectedRepoStack? { files.detectRepoStack(at: repoURL) }
    func detectPlatformTarget(at repoURL: URL) -> String? { files.detectPlatformTarget(at: repoURL) }
    func inspectRepoDiff(repo: LinkedRepo, exportedContent: String) -> RepoDiffResult { files.inspectRepoDiff(repo: repo, exportedContent: exportedContent) }
    func listOpenPRs(fullName: String) async -> Result<[GitHubPRSummary], GitHubServiceError> {
        .success(fullName == "acme/web" ? [GitHubPRSummary(number: 7, title: "design sync", url: "https://example.test/7")] : [])
    }
    func createSyncPR(repo: LinkedRepo, designSystem: DesignSystemModel, exportedContent: String, policy: ProcessPolicy) async -> Result<GitHubPRSummary, GitHubServiceError> {
        guard policy.allowStorageSync else { return .failure(.policyDenied("Storage Sync is off")) }
        if lock.withLock({ _failing.contains(repo.fullName) }) { return .failure(.commandFailed("remote rejected")) }
        lock.withLock { _synced.append("\(repo.fullName):\(designSystem.id)") }
        return .success(GitHubPRSummary(number: 42, title: "Sync", url: "https://example.test/42"))
    }
}

@MainActor
final class ProjectToolsTests: XCTestCase {
    private var github = FakeGitHub()
    private var h: ToolHarness!

    override func setUp() async throws {
        github = FakeGitHub()
        h = try ToolHarness(githubService: github)
        var second = h.store.designSystems[0]
        second.id = "second"
        second.name = "Second"
        _ = try h.store.persistence.saveDesignSystem(second)
        let web = try checkout("web", source: "const c = '#12ab34';\n")
        let api = try checkout("api", source: "const d = '#ab1234';\n")
        try h.store.persistence.saveProjects([
            GitHubProject(id: "demo", name: "Demo", designSystemId: "ferro-core", repos: [
                LinkedRepo(fullName: "acme/web", platformTarget: "web-react", syncPath: "src/tokens.css", localPath: web.path),
                LinkedRepo(fullName: "acme/remote", platformTarget: "undetected", syncPath: "")
            ]),
            GitHubProject(id: "other", name: "Other", designSystemId: "second", repos: [
                LinkedRepo(fullName: "acme/api", platformTarget: "web-react", syncPath: "src/tokens.css", localPath: api.path)
            ])
        ])
        h.store.loadPersistedState()
        h.store.selectProject(id: "demo")
    }

    override func tearDown() async throws {
        h.store.stopWorkspaceWatcher()
        h.cleanUp()
        h = nil
    }

    private func checkout(_ name: String, source: String) throws -> URL {
        let url = h.root.appendingPathComponent("checkouts/\(name)", isDirectory: true)
        try FileManager.default.createDirectory(at: url.appendingPathComponent("src"), withIntermediateDirectories: true)
        try Data(source.utf8).write(to: url.appendingPathComponent("src/app.tsx"))
        return url
    }

    private func project(_ id: String) -> GitHubProject? { h.store.persistence.loadProjects().first { $0.id == id } }

    private func assertActiveUnchanged(line: UInt = #line) {
        XCTAssertEqual(h.store.activeProjectID, "demo", line: line)
        XCTAssertEqual(h.store.activeDesignSystem?.id, "ferro-core", line: line)
    }

    func testAllProjectToolsAreRegisteredWithConfirmation() {
        XCTAssertEqual(ProjectTools.tools.count, 19)
        let confirmed = Set(ProjectTools.tools.filter(\.descriptor.requiresConfirmation).map(\.descriptor.id))
        XCTAssertEqual(confirmed, [.projectSyncDesign, .githubRepoCreate, .githubAccountSwitch, .projectDelete, .repoUnlink])
    }

    func testSelectBindAndDelete() async throws {
        var res = await h.call(.projectSelect, ["project": "other"])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.activeProjectID, "other")
        res = await h.call(.projectSelect, ["project": "nope"])
        XCTAssertTrue(res.isError)
        await h.call(.projectSelect, ["project": "demo"])

        res = await h.call(.projectBindDesignSystem, ["project": "other", "system": "ferro-core"])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(project("other")?.designSystemId, "ferro-core")
        assertActiveUnchanged()
        res = await h.call(.projectBindDesignSystem, ["system": "nope"])
        XCTAssertTrue(res.isError)

        h.store.assistantConfig.accessMode = .workspace
        res = await h.call(.projectDelete, ["project": "other"])
        XCTAssertEqual(res.body["confirmation_required"], true)
        XCTAssertNotNil(project("other"))
        let folder = try XCTUnwrap(project("other")?.repos.first?.localPath)
        res = await h.call(.projectDelete, [:], confirmed: true)
        XCTAssertTrue(res.isError, "delete must name its project")
        res = await h.call(.projectDelete, ["project": "other"], confirmed: true)
        XCTAssertFalse(res.isError)
        XCTAssertNil(project("other"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder))
        assertActiveUnchanged()
    }

    func testAuditAndStatusForANonActiveProject() async throws {
        var res = await h.call(.projectAudit, ["project": "other"])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(res.body["repos"]?.arrayValue?.first?["repo"], "acme/api")
        XCTAssertNotEqual(res.body["violation_count"], 0)
        res = await h.call(.projectAudit)
        XCTAssertEqual(res.body["skipped"]?.arrayValue?.first?["repo"], "acme/remote")

        res = await h.call(.repoStatus, ["repo": "acme/web", "check_prs": true])
        XCTAssertEqual(res.body["repos"]?.arrayValue?.first?["open_pr_number"], 7)
        res = await h.call(.repoStatus, ["project": "other"])
        XCTAssertEqual(res.body["repos"]?.arrayValue?.count, 1)
        res = await h.call(.repoDiffPreview, ["project": "other", "repo": "acme/api"])
        XCTAssertEqual(res.body["has_changes"], true)
        res = await h.call(.repoDiffPreview, ["repo": "acme/remote"])
        XCTAssertTrue(res.isError)
        assertActiveUnchanged()
    }

    func testHealStagesOnePatchPerFileAndDoesNotDuplicate() async throws {
        let mine = StagedRepoPatch(proposalID: "p", repoFullName: "acme/web", relativePath: "src/app.tsx", summary: "mine", patchContent: "x")
        h.store.stagedRepoPatches = [mine]
        XCTAssertEqual(h.store.healAllProjectDrift().count, 1)
        let first = h.store.persistence.loadStagedPatches()
        XCTAssertTrue(first.contains(mine), "a patch from elsewhere must survive")
        XCTAssertTrue(first.contains { $0.relativePath == "src/tokens.css" && $0.patchContent.contains("+++ b/src/tokens.css") })
        XCTAssertFalse(first.contains { $0.patchContent.contains("more changed lines") }, "staged patches must be complete")

        let res = await h.call(.projectHealDrift)
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.stagedRepoPatches.count, first.count)
        XCTAssertEqual(Set(h.store.stagedRepoPatches.map(\.relativePath)), Set(first.map(\.relativePath)))

        await h.call(.projectHealDrift, ["project": "other"])
        let gone = LinkedRepo(fullName: "acme/gone", platformTarget: "web-react", syncPath: "src/t.css", localPath: "/nope/missing")
        h.store.projects[0].repos.append(gone)
        h.store.healAllProjectDrift()
        XCTAssertFalse(h.store.stagedRepoPatches.contains { $0.repoFullName == "acme/gone" }, "a missing clone has nothing to patch")
        XCTAssertTrue(h.store.stagedRepoPatches.contains { $0.repoFullName == "acme/api" })
        assertActiveUnchanged()
    }

    func testSyncReportsEachRepo() async throws {
        var res = await h.call(.projectSyncDesign, ["project": "other"], confirmed: true)
        XCTAssertTrue(res.isError)
        h.store.setPolicyFlag(storageSync: true)
        res = await h.call(.projectSyncDesign, ["project": "other"], confirmed: true)
        XCTAssertFalse(res.isError)
        XCTAssertEqual(github.synced, ["acme/api:second"])
        XCTAssertEqual(project("other")?.repos.first?.openPrNumber, 42)
        assertActiveUnchanged()

        github.failSync(["acme/remote"])
        res = await h.call(.projectSyncDesign, confirmed: true)
        XCTAssertFalse(res.isError)
        XCTAssertEqual(res.body["succeeded"], 1)
        XCTAssertEqual(res.body["failed"], 1)
        github.failSync(["acme/remote", "acme/web"])
        res = await h.call(.projectSyncDesign, ["repos": ["acme/web", "acme/remote"]], confirmed: true)
        XCTAssertTrue(res.isError)
        res = await h.call(.projectSyncDesign, ["repos": ["acme/unknown"]], confirmed: true)
        XCTAssertTrue(res.isError)
    }

    func testCloneLinksAndNeverReusesAnExistingFolder() async throws {
        let parent = h.root.appendingPathComponent("clones", isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        var res = await h.call(.repoClone, ["project": "other", "repo": "acme/design-tokens", "parent_dir": .string(parent.path)])
        XCTAssertFalse(res.isError, "\(res.body)")
        let linked = try XCTUnwrap(project("other")?.repos.first { $0.fullName == "acme/design-tokens" })
        XCTAssertEqual(linked.platformTarget, "macos-swiftui")
        XCTAssertNotNil(linked.localPath)
        XCTAssertFalse(project("demo")?.repos.contains { $0.fullName == "acme/design-tokens" } ?? true)

        res = await h.call(.repoClone, ["repo": "acme/design-tokens", "parent_dir": .string(parent.path)])
        XCTAssertTrue(res.isError)
        XCTAssertEqual(github.cloned, ["acme/design-tokens"])
        res = await h.call(.repoClone, ["repo": "acme/remote", "local_path": .string(parent.appendingPathComponent("design-tokens").path)])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(project("demo")?.repos.first { $0.fullName == "acme/remote" }?.platformTarget, "macos-swiftui")
        res = await h.call(.repoClone, ["repo": "acme/remote"])
        XCTAssertTrue(res.isError)
        res = await h.call(.repoClone, ["repo": "acme/remote", "local_path": "/nope/missing"])
        XCTAssertTrue(res.isError)
        assertActiveUnchanged()
    }

    func testUpdateRedetectAndUnlink() async throws {
        var res = await h.call(.repoUpdate, ["project": "other", "repo": "acme/api", "sync_path": "styles/t.css"])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(project("other")?.repos.first?.syncPath, "styles/t.css")
        for bad: [String: ToolValue] in [[:], ["sync_path": "../x.css"], ["platform": "cobol"], ["local_path": "/nope/missing"]] {
            res = await h.call(.repoUpdate, bad.merging(["repo": "acme/web"]) { a, _ in a })
            XCTAssertTrue(res.isError)
        }
        let folder = try XCTUnwrap(project("other")?.repos.first?.localPath)
        try Data().write(to: URL(fileURLWithPath: folder).appendingPathComponent("Package.swift"))
        res = await h.call(.repoRedetectStack, ["project": "other", "repo": "acme/api"])
        XCTAssertEqual(res.body["platform"], "macos-swiftui")
        res = await h.call(.repoRedetectStack, ["repo": "acme/remote"])
        XCTAssertTrue(res.isError)

        res = await h.call(.repoUnlink, ["project": "other", "repo": "acme/api"], confirmed: true)
        XCTAssertFalse(res.isError)
        XCTAssertEqual(project("other")?.repos, [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder))
        res = await h.call(.repoUnlink, ["project": "other", "repo": "acme/api"], confirmed: true)
        XCTAssertTrue(res.isError)
        assertActiveUnchanged()
    }

    func testRecommendationsListDismissAndReset() async throws {
        var res = await h.call(.repoRecommendationsList, ["project": "other"])
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertNotNil(res.body["recommendations"]?.arrayValue)
        res = await h.call(.repoRecommendationDismiss, ["project": "other", "repo": "octo/site"])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.persistence.loadSettings().dismissedRepoRecommendationsByProject["other"], ["octo/site"])
        res = await h.call(.repoRecommendationsList, ["project": "other"])
        XCTAssertFalse(res.body["recommendations"]?.arrayValue?.contains { $0["repo"] == "octo/site" } ?? true)
        res = await h.call(.repoRecommendationDismiss, ["project": "other", "reset": true])
        XCTAssertFalse(res.isError)
        XCTAssertNil(h.store.dismissedRepoRecommendationsByProject["other"])
        res = await h.call(.repoRecommendationDismiss)
        XCTAssertTrue(res.isError)
        assertActiveUnchanged()
    }

    func testAdoptFromRepoBindsOnlyTheNamedProject() async throws {
        var res = await h.call(.dsAdoptFromRepo, ["project": "other", "repo": "acme/api"])
        XCTAssertFalse(res.isError, "\(res.body)")
        let id = try XCTUnwrap(res.body["design_system_id"]?.textValue)
        XCTAssertEqual(project("other")?.designSystemId, id)
        XCTAssertTrue(h.store.persistence.loadDesignSystems().contains { $0.id == id })
        assertActiveUnchanged()
        res = await h.call(.dsAdoptFromRepo, ["project": "other", "repo": "acme/api"])
        XCTAssertTrue(res.isError, "must not replace a system without overwrite")
        res = await h.call(.dsAdoptFromRepo, ["repo": "acme/web", "bind": false])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(project("demo")?.designSystemId, "ferro-core")
        res = await h.call(.dsAdoptFromRepo, ["repo": "acme/remote"])
        XCTAssertTrue(res.isError)
    }

    func testGitHubAccountReposAndCreate() async throws {
        var res = await h.call(.githubAuthStatus)
        XCTAssertEqual(res.body["login"], "octo")
        XCTAssertEqual(res.body["accounts"]?.arrayValue?.count, 2)
        res = await h.call(.githubAccountSwitch, ["login": "hubot"], confirmed: true)
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.githubUser, "hubot")
        res = await h.call(.githubAccountSwitch, ["login": "stranger"], confirmed: true)
        XCTAssertTrue(res.isError)

        res = await h.call(.githubReposList, ["owner": "acme", "query": "token"])
        XCTAssertEqual(res.body["repos"]?.arrayValue?.map { $0["repo"] }, ["acme/design-tokens"])
        XCTAssertEqual(res.body["total"], 1)

        let create: [String: ToolValue] = ["project": "other", "owner": "acme", "name": "fresh", "parent_dir": .string(h.root.path)]
        res = await h.call(.githubRepoCreate, create, confirmed: true)
        XCTAssertTrue(res.isError)
        h.store.setPolicyFlag(storageSync: true)
        github.failClones()
        res = await h.call(.githubRepoCreate, create, confirmed: true)
        XCTAssertFalse(res.isError, "the repository exists even though the clone failed")
        XCTAssertEqual(res.body["private"], true)
        XCTAssertNotNil(res.body["clone_error"]?.textValue)
        XCTAssertTrue(project("other")?.repos.contains { $0.fullName == "acme/fresh" } ?? false)
        assertActiveUnchanged()
    }

    func testUnavailableGitHubIsReported() async throws {
        let offline = try ToolHarness()
        defer { offline.cleanUp() }
        let status = await offline.call(.githubAuthStatus)
        XCTAssertEqual(status.body["authenticated"], false)
        XCTAssertNotNil(status.body["error"]?.textValue)
        let list = await offline.call(.githubReposList)
        XCTAssertTrue(list.isError)
    }

    func testSelectingAProjectMidReplyWaitsForTheReply() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        h.store.projects.append(GitHubProject(id: "other", name: "Other", designSystemId: "ferro-core", repos: []))
        h.store.isAssisting = true
        let result = await h.call(.projectSelect, ["project": "other"])
        XCTAssertEqual(result.body["applies_after_reply"], true)
        XCTAssertNotEqual(h.store.activeProject?.id, "other")
        h.store.isAssisting = false
        for _ in 0..<200 where h.store.activeProject?.id != "other" { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(h.store.activeProject?.id, "other")
    }
}
