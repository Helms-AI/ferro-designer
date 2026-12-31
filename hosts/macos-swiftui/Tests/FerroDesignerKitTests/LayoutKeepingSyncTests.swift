import XCTest
@testable import FerroDesignerKit

/// The status, the preview, the pull request and the patches all describe the same change:
/// the system's values written into the repository's own token file.
@MainActor
final class LayoutKeepingSyncTests: XCTestCase {
    private var github = FakeGitHub()
    private var h: ToolHarness!
    private var system = DesignSystemModel.ferroCoreDefault()
    private var checkout = URL(fileURLWithPath: "/")

    private let tokenPath = "src/theme/tokens.css"

    override func setUp() async throws {
        github = FakeGitHub()
        h = try ToolHarness(githubService: github)
        system = try XCTUnwrap(h.store.designSystems.first { $0.id == "ferro-core" })
        checkout = h.root.appendingPathComponent("checkouts/site", isDirectory: true)
        try FileManager.default.createDirectory(at: checkout.appendingPathComponent("src/theme"), withIntermediateDirectories: true)
        try write(handKeptFile(system))
        try h.store.persistence.saveProjects([
            GitHubProject(id: "demo", name: "Demo", designSystemId: "ferro-core", repos: [
                LinkedRepo(fullName: "acme/site", platformTarget: "web-react", syncPath: tokenPath, localPath: checkout.path),
                LinkedRepo(fullName: "acme/docs", platformTarget: "web-react", syncPath: tokenPath, localPath: nil)
            ])
        ])
        h.store.loadPersistedState()
        h.store.setPolicyFlag(storageSync: true)
        h.store.selectProject(id: "demo")
    }

    override func tearDown() async throws {
        h.store.stopWorkspaceWatcher()
        h.cleanUp()
        h = nil
    }

    private func write(_ text: String) throws {
        try Data(text.utf8).write(to: checkout.appendingPathComponent(tokenPath))
    }

    /// The repository's own layout: two blocks under its own selectors, a comment and a plain rule.
    private func handKeptFile(_ ds: DesignSystemModel) -> String {
        let dark = ds.cssTokenValues(lightMode: false).map { "    \($0.name): \($0.value);" }
        let light = ds.cssTokenValues(lightMode: true).map { "    \($0.name): \($0.value);" }
        return (["/* Site tokens */", ":root {"] + dark + ["}", "", "body { margin: 0; }", "", ".light {"] + light + ["}", ""])
            .joined(separator: "\n")
    }

    /// Changes one spacing value in the project's system and returns the declaration before and after.
    private func changeOneSpacingValue() throws -> (before: String, after: String) {
        let index = try XCTUnwrap(system.tokens.firstIndex { $0.name.hasPrefix("space.") && $0.value.hasSuffix("px") })
        let name = "--" + system.tokens[index].name.replacingOccurrences(of: ".", with: "-")
        let before = "\(name): \(system.tokens[index].value);"
        system.tokens[index].value = "77px"
        _ = try h.store.persistence.saveDesignSystem(system)
        h.store.loadPersistedState()
        h.store.selectProject(id: "demo")
        return (before, "\(name): 77px;")
    }

    // MARK: - Status

    func testARepositoryThatKeepsItsOwnLayoutIsInSync() {
        h.store.inspectRepoDiffs()
        XCTAssertEqual(h.store.activeProject?.repos.first?.syncStatus, "In Sync")
    }

    func testTheStatusCountsTheDeclarationsThatDiffer() throws {
        _ = try changeOneSpacingValue()
        h.store.inspectRepoDiffs()
        // One value, declared once in each of the two theme blocks.
        XCTAssertEqual(h.store.activeProject?.repos.first?.syncStatus, "2 diffs")
    }

    func testTheChangesAreListedByName() throws {
        let change = try changeOneSpacingValue()
        let name = String(change.after.split(separator: ":")[0])

        let sync = try XCTUnwrap(h.store.tokenFileSync(for: "acme/site"))

        XCTAssertEqual(sync.changes.map(\.name), [name, name])
        XCTAssertEqual(sync.changes.map(\.scope), [":root", ".light"])
        XCTAssertEqual(sync.changes.map(\.expected), ["77px", "77px"])
    }

    func testThePreviewShowsOnlyTheLinesThatChange() throws {
        let change = try changeOneSpacingValue()

        let diff = try XCTUnwrap(h.store.previewDiff(for: "acme/site"))

        XCTAssertEqual(diff.changedLines, 2)
        let marked = diff.diffPreview.split(separator: "\n").filter { ($0.hasPrefix("-") || $0.hasPrefix("+")) && !$0.hasPrefix("---") && !$0.hasPrefix("+++") }
        XCTAssertEqual(marked.map(String.init), ["-    \(change.before)", "+    \(change.after)", "-    \(change.before)", "+    \(change.after)"])
    }

    func testTheDiffToolReportsWhatTheReviewScreenShows() async throws {
        let change = try changeOneSpacingValue()
        let name = String(change.after.split(separator: ":")[0])
        let plan = system.syncPullRequestPlan

        let res = await h.call(.repoDiffPreview, ["repo": "acme/site"])

        XCTAssertFalse(res.isError)
        XCTAssertEqual(res.body["changed_lines"], 2)
        XCTAssertEqual(res.body["layout"], "kept")
        XCTAssertEqual(res.body["effect"], "2 values change. The rest of the file stays as it is.")
        let changes = try XCTUnwrap(res.body["changes"]?.arrayValue)
        XCTAssertEqual(changes.count, 2)
        XCTAssertEqual(changes.first?["name"], .string(name))
        XCTAssertEqual(changes.first?["scope"], ":root")
        XCTAssertEqual(changes.first?["expected"], "77px")
        XCTAssertEqual(res.body["pull_request"]?["branch"], .string(plan.branch))
        XCTAssertEqual(res.body["pull_request"]?["also_writes"]?.arrayValue, plan.companionFiles.map(ToolValue.string))
    }

    // MARK: - What a sync sends

    func testASyncSendsTheRepositorysOwnLayout() async throws {
        let change = try changeOneSpacingValue()

        await h.store.syncRepo("acme/site")

        XCTAssertEqual(github.syncedContent["acme/site"], handKeptFile(system))
        XCTAssertEqual(
            github.syncedContent["acme/site"],
            try String(contentsOf: checkout.appendingPathComponent(tokenPath), encoding: .utf8)
                .replacingOccurrences(of: change.before, with: change.after)
        )
    }

    func testABatchSyncSendsTheSameContentAsASingleSync() async throws {
        _ = try changeOneSpacingValue()

        _ = await h.store.openBatchSyncPRs(repoFullNames: ["acme/site"])

        XCTAssertEqual(github.syncedContent["acme/site"], handKeptFile(system))
    }

    func testPendingSyncsListOnlyRepositoriesAChangeReaches() throws {
        XCTAssertEqual(h.store.pendingSyncDiffs().map(\.fullName), [], "in sync, or not cloned")
        _ = try changeOneSpacingValue()
        XCTAssertEqual(h.store.pendingSyncDiffs().map(\.fullName), ["acme/site"])
    }

    // MARK: - Patches and scans

    func testADriftPatchKeepsTheTokenFileLayout() throws {
        let change = try changeOneSpacingValue()
        let repo = try XCTUnwrap(h.store.activeProject?.repos.first)
        let report = RepoAdherenceReport(repoFullName: repo.fullName, localPath: checkout.path, scannedFiles: 1, violations: [])

        let patch = RepoDriftPatchBuilder.buildPatch(repo: repo, report: report, designSystem: system)

        XCTAssertEqual(patch.fileReplacements[tokenPath], handKeptFile(system))
        XCTAssertTrue(patch.diffPreview.contains("-    \(change.before)"))
        XCTAssertFalse(patch.diffPreview.contains("-/* Site tokens */"))
    }

    func testACritiqueFixPatchKeepsTheTokenFileLayout() throws {
        _ = try changeOneSpacingValue()
        let repo = try XCTUnwrap(h.store.activeProject?.repos.first)
        let report = VisualCritiqueReport(repoFullName: repo.fullName, annotations: [], deterministicCount: 0, aiModelLabel: "Deterministic")

        let patch = VisualCritiqueService.buildCritiqueFixPatch(report: report, repo: repo, designSystem: system)

        XCTAssertEqual(patch.fileReplacements[tokenPath], handKeptFile(system))
    }

    func testAScanJudgesTheTokenFileByName() throws {
        let repo = try XCTUnwrap(h.store.activeProject?.repos.first)
        func drift() -> Int {
            DesignAdherenceScanner.scan(
                repo: repo, designSystem: system,
                expectedSyncedContent: system.expectedTokenFileContent(platformTarget: repo.platformTarget, syncPath: repo.syncPath)
            ).violations.filter { $0.category == .tokenFileDrift }.count
        }
        XCTAssertEqual(drift(), 0, "the same values in another layout are not drift")
        _ = try changeOneSpacingValue()
        XCTAssertEqual(drift(), 1)
    }
}

/// The token file is built from the checkout, so a pull request must not land on a base branch
/// that holds another version of it.
final class SyncPullRequestTests: XCTestCase {
    private let policy = ProcessPolicy(readOnlyDefault: false, allowStorageSync: true)

    func testTheDiffCountsOnlyTheLinesThatChange() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-diff-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let lines = (1...40).map { "  --space-\($0): \($0)px;" }
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: root.appendingPathComponent("tokens.css"))
        let repo = LinkedRepo(fullName: "o/r", platformTarget: "web-react", syncPath: "tokens.css", localPath: root.path)
        let service = LiveGitHubService(processRunner: OfflineProcessRunner(), searchRoots: [])

        // One line added at the top moves every other line down by one.
        let added = service.inspectRepoDiff(repo: repo, exportedContent: (["  --space-0: 0px;"] + lines).joined(separator: "\n") + "\n")
        XCTAssertEqual(added.changedLines, 1)
        XCTAssertEqual(added.summary, "1 diff")

        var edited = lines
        edited[9] = "  --space-10: 12px;"
        edited[19] = "  --space-20: 24px;"
        let changed = service.inspectRepoDiff(repo: repo, exportedContent: edited.joined(separator: "\n") + "\n")
        XCTAssertEqual(changed.changedLines, 2)
        XCTAssertTrue(changed.diffPreview.contains("-  --space-10: 10px;\n+  --space-10: 12px;"))
        XCTAssertFalse(changed.diffPreview.contains("--space-30"), "unchanged lines far from a change stay out of the preview")
    }

    func testASyncPullRequestCarriesTheFileItWasGiven() async throws {
        let git = try GitFixture()
        defer { git.cleanUp() }
        let content = "a { color: var(--accent); }\n"

        let result = await LiveGitHubService(processRunner: git.runner, searchRoots: []).createSyncPR(
            repo: LinkedRepo(fullName: "o/r", platformTarget: "web-react", syncPath: "app.css", localPath: git.checkout.path),
            designSystem: .ferroCoreDefault(), exportedContent: content, policy: policy
        )

        _ = try result.get()
        let branch = try git.run("branch", "--show-current")
        XCTAssertTrue(branch.hasPrefix("design-sync/"))
        XCTAssertEqual(try git.run("show", "origin/\(branch):app.css"), content.trimmingCharacters(in: .newlines))
    }

    func testThePlanNamesTheBranchAndEveryFileThePullRequestWrites() async throws {
        let git = try GitFixture()
        defer { git.cleanUp() }
        let system = DesignSystemModel.ferroCoreDefault()
        let plan = system.syncPullRequestPlan

        _ = try await LiveGitHubService(processRunner: git.runner, searchRoots: []).createSyncPR(
            repo: LinkedRepo(fullName: "o/r", platformTarget: "web-react", syncPath: "app.css", localPath: git.checkout.path),
            designSystem: system, exportedContent: "a { color: var(--accent); }\n", policy: policy
        ).get()

        XCTAssertEqual(try git.run("branch", "--show-current"), plan.branch)
        XCTAssertEqual(try git.run("log", "-1", "--format=%s"), plan.title)
        let written = try git.run("show", "--name-only", "--format=", "HEAD").split(separator: "\n").map(String.init)
        XCTAssertEqual(written.sorted(), (["app.css"] + plan.companionFiles).sorted())
        XCTAssertEqual(plan.companionFiles, ["DESIGN_AGENT.md", "llms.txt"])
    }

    /// The state a failed attempt must leave: the branch, the files and the branch list as they were.
    private func assertUntouched(_ git: GitFixture, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(try git.run("branch", "--show-current"), "main", file: file, line: line)
        XCTAssertEqual(try git.run("status", "--porcelain"), "", file: file, line: line)
        XCTAssertEqual(try git.run("branch", "--list", "design-sync/*"), "", file: file, line: line)
        XCTAssertEqual(
            try String(contentsOf: git.checkout.appendingPathComponent("app.css"), encoding: .utf8), "a { color: red; }\n",
            file: file, line: line
        )
        for name in DesignSystemModel.ferroCoreDefault().syncPullRequestPlan.companionFiles {
            XCTAssertFalse(FileManager.default.fileExists(atPath: git.checkout.appendingPathComponent(name).path), name, file: file, line: line)
        }
    }

    private func sync(_ git: GitFixture) async -> Result<GitHubPRSummary, GitHubServiceError> {
        await LiveGitHubService(processRunner: git.runner, searchRoots: []).createSyncPR(
            repo: LinkedRepo(fullName: "o/r", platformTarget: "web-react", syncPath: "app.css", localPath: git.checkout.path),
            designSystem: .ferroCoreDefault(), exportedContent: "a { color: var(--accent); }\n", policy: policy
        )
    }

    func testAFailedPushLeavesTheCheckoutAsItWas() async throws {
        let git = try GitFixture()
        defer { git.cleanUp() }
        // The remote can be read from the last fetch, but no longer reached.
        _ = try git.run("remote", "set-url", "origin", git.root.appendingPathComponent("gone.git").path)

        let result = await sync(git)

        XCTAssertThrowsError(try result.get())
        try assertUntouched(git)
    }

    func testACommitThatAHookRejectsLeavesNoFilesBehind() async throws {
        let git = try GitFixture()
        defer { git.cleanUp() }
        let hooks = git.root.appendingPathComponent("hooks", isDirectory: true)
        try FileManager.default.createDirectory(at: hooks, withIntermediateDirectories: true)
        let hook = hooks.appendingPathComponent("pre-commit")
        try Data("#!/bin/sh\nexit 1\n".utf8).write(to: hook)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path)
        _ = try git.run("config", "core.hooksPath", hooks.path)

        let result = await sync(git)

        XCTAssertThrowsError(try result.get())
        try assertUntouched(git)
    }

    func testAnAttemptFromAnotherBranchReturnsToThatBranch() async throws {
        let git = try GitFixture()
        defer { git.cleanUp() }
        _ = try git.run("checkout", "-q", "-b", "feature")
        _ = try git.run("remote", "set-url", "origin", git.root.appendingPathComponent("gone.git").path)

        let result = await sync(git)

        XCTAssertThrowsError(try result.get())
        XCTAssertEqual(try git.run("branch", "--show-current"), "feature")
        XCTAssertEqual(try git.run("status", "--porcelain"), "")
    }

    func testASyncRefusesToOverwriteANewerTokenFileUpstream() async throws {
        let git = try GitFixture()
        defer { git.cleanUp() }
        // The checkout is one commit behind origin/main in the token file.
        try Data("a { color: blue; }\n".utf8).write(to: git.checkout.appendingPathComponent("app.css"))
        _ = try git.run("commit", "-qam", "newer")
        _ = try git.run("push", "-q", "origin", "main")
        _ = try git.run("reset", "-q", "--hard", "HEAD~1")

        let result = await LiveGitHubService(processRunner: git.runner, searchRoots: []).createSyncPR(
            repo: LinkedRepo(fullName: "o/r", platformTarget: "web-react", syncPath: "app.css", localPath: git.checkout.path),
            designSystem: .ferroCoreDefault(), exportedContent: "a { color: var(--accent); }\n", policy: policy
        )

        XCTAssertThrowsError(try result.get())
        XCTAssertEqual(try git.run("branch", "--show-current"), "main")
        XCTAssertEqual(try git.run("status", "--porcelain"), "")
        XCTAssertFalse(try git.run("branch", "-r").contains("design-sync"))
    }
}
