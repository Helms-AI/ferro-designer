import XCTest
@testable import FerroDesignerKit

/// Runs real short shell commands through the store, the way App Designer runs a repository.
@MainActor
final class AppRunPipelineTests: XCTestCase {
    private var h: ToolHarness!
    private var repo: RunFixture!
    private let repoName = "example-org/app"

    override func setUp() async throws {
        h = try ToolHarness()
        repo = try RunFixture(["README.md": "# app"], folders: ["site"])
        h.store.projects[0].repos = [
            LinkedRepo(fullName: repoName, platformTarget: "web-react", syncPath: "", localPath: repo.root.path),
            LinkedRepo(fullName: "example-org/uncloned", platformTarget: "web-react", syncPath: "")
        ]
    }

    override func tearDown() async throws {
        h.store.stopLiveRepoPreviewSync()
        h.cleanUp()
        repo.cleanUp()
    }

    private func save(_ setting: RepoRunSetting) throws {
        try h.store.saveRunSetting(setting, for: repoName)
    }

    /// Waits until the state satisfies `done`, and fails the test when it does not in time.
    @discardableResult
    private func wait(
        _ what: String, seconds: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line,
        until done: (LiveRepoSessionState) -> Bool
    ) async -> LiveRepoSessionState {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if done(h.store.liveRepoState) { return h.store.liveRepoState }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("timed out waiting for \(what); state is \(h.store.liveRepoState), log: \(h.store.liveRepoLogs)", file: file, line: line)
        return h.store.liveRepoState
    }

    private func isRunning(_ state: LiveRepoSessionState) -> Bool {
        if case .running = state { return true }
        return false
    }

    private func isFailed(_ state: LiveRepoSessionState) -> Bool {
        if case .failed = state { return true }
        return false
    }

    // MARK: - Stages

    func testInstallAndBuildFinishBeforeTheAppStarts() async throws {
        try save(RepoRunSetting(
            kind: .webDevServer, folder: "site",
            install: "pwd > installed.txt",
            build: "test -f installed.txt && echo built > built.txt",
            start: "test -f built.txt && echo 'Local: http://127.0.0.1:4999/' && sleep 30"))
        h.store.startLiveRepoPreview(fullName: repoName)
        XCTAssertEqual(h.store.liveRepoState, .installing(command: "pwd > installed.txt"))

        let state = await wait("the page") { self.isRunning($0) }
        guard case .running(let url, let pid, let command) = state else { return }
        XCTAssertEqual(url?.absoluteString, "http://127.0.0.1:4999/")
        XCTAssertNotNil(pid)
        XCTAssertEqual(command, "test -f built.txt && echo 'Local: http://127.0.0.1:4999/' && sleep 30")
        XCTAssertEqual(h.store.liveRepoURL?.absoluteString, "http://127.0.0.1:4999/")
        XCTAssertTrue(repo.exists("site/installed.txt"), "the commands run in the folder of the setting")
        let commands = h.store.liveRepoLogs.filter { $0.hasPrefix("$ ") }
        XCTAssertEqual(commands.count, 3)
        XCTAssertEqual(commands.first, "$ pwd > installed.txt")
        XCTAssertTrue(h.store.isAppPreviewActive)
    }

    func testAFailedBuildNamesTheStageKeepsTheLogAndDoesNotStartTheApp() async throws {
        try save(RepoRunSetting(
            kind: .webDevServer, build: "echo 'error TS2304: Cannot find name'; exit 3", start: "touch started.txt; sleep 30"))
        h.store.startLiveRepoPreview(fullName: repoName)
        XCTAssertEqual(h.store.liveRepoState, .building(command: "echo 'error TS2304: Cannot find name'; exit 3"))

        let state = await wait("the failure") { self.isFailed($0) }
        guard case .failed(let reason) = state else { return }
        XCTAssertTrue(reason.hasPrefix("Build failed."), reason)
        XCTAssertTrue(reason.contains("ended with status 3"), reason)
        XCTAssertEqual(h.store.liveRepoFailedStage, .build)
        XCTAssertTrue(h.store.liveRepoLogs.contains("error TS2304: Cannot find name"), "\(h.store.liveRepoLogs)")
        XCTAssertFalse(repo.exists("started.txt"))
        XCTAssertNil(h.store.liveRepoURL)
        XCTAssertFalse(h.store.isAppPreviewActive)
    }

    func testAStartCommandThatEndsAtOnceIsAFailedStart() async throws {
        try save(RepoRunSetting(kind: .webDevServer, start: "echo 'sh: vite: command not found'; exit 127"))
        h.store.startLiveRepoPreview(fullName: repoName)
        let state = await wait("the failure") { self.isFailed($0) }
        guard case .failed(let reason) = state else { return }
        XCTAssertTrue(reason.hasPrefix("Start failed."), reason)
        XCTAssertEqual(h.store.liveRepoFailedStage, .start)
        XCTAssertTrue(h.store.liveRepoLogs.contains("sh: vite: command not found"))
    }

    func testAnAppThatDiesWhileRunningClosesItsPage() async throws {
        try save(RepoRunSetting(kind: .webDevServer, start: "echo 'Local: http://127.0.0.1:4998/'; sleep 0.4; exit 9"))
        h.store.startLiveRepoPreview(fullName: repoName)
        await wait("the page") { self.isRunning($0) }
        let state = await wait("the crash") { self.isFailed($0) }
        guard case .failed(let reason) = state else { return }
        XCTAssertTrue(reason.hasPrefix("The app stopped."), reason)
        XCTAssertNil(h.store.liveRepoURL, "a dead server must not leave its page on the stage")
    }

    func testStopDuringInstallEndsTheRunWithoutAFailure() async throws {
        try save(RepoRunSetting(kind: .webDevServer, install: "sleep 30", start: "touch started.txt; sleep 30"))
        h.store.startLiveRepoPreview(fullName: repoName)
        XCTAssertEqual(h.store.liveRepoState, .installing(command: "sleep 30"))
        try await Task.sleep(nanoseconds: 300_000_000)
        h.store.stopAppPreview()
        XCTAssertEqual(h.store.liveRepoState, .stopped)
        try await Task.sleep(nanoseconds: 700_000_000)
        XCTAssertEqual(h.store.liveRepoState, .stopped, "the killed install must not report a failure")
        XCTAssertFalse(repo.exists("started.txt"))
    }

    func testASecondRunReplacesTheFirst() async throws {
        try save(RepoRunSetting(kind: .webDevServer, install: "sleep 30", start: "echo 'Local: http://127.0.0.1:4997/'; sleep 30"))
        h.store.startLiveRepoPreview(fullName: repoName)
        try await Task.sleep(nanoseconds: 200_000_000)
        try save(RepoRunSetting(kind: .webDevServer, start: "echo 'Local: http://127.0.0.1:4996/'; sleep 30"))
        h.store.startLiveRepoPreview(fullName: repoName)
        let state = await wait("the second page") { self.isRunning($0) }
        guard case .running(let url, _, _) = state else { return }
        XCTAssertEqual(url?.absoluteString, "http://127.0.0.1:4996/")
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertTrue(isRunning(h.store.liveRepoState), "the end of the first run must not touch the second")
    }

    func testInstallIsSkippedWhileNodeModulesIsThere() async throws {
        try FileManager.default.createDirectory(at: repo.root.appendingPathComponent("node_modules"), withIntermediateDirectories: true)
        try save(RepoRunSetting(
            kind: .webDevServer, install: "npm install --this-flag-would-fail", start: "echo 'Local: http://127.0.0.1:4995/'; sleep 30"))
        h.store.startLiveRepoPreview(fullName: repoName)
        await wait("the page") { self.isRunning($0) }
        XCTAssertEqual(h.store.liveRepoLogs.first, "Install skipped: node_modules is present.")
        XCTAssertEqual(h.store.liveRepoLogs.filter { $0.hasPrefix("$ ") }.count, 1)
    }

    func testOnlyTheFirstPrintedAddressOpens() async throws {
        try save(RepoRunSetting(
            kind: .webDevServer, start: "echo 'Local: http://localhost:4994/'; sleep 0.3; echo 'GET http://localhost:4994/api/users 200'; sleep 30"))
        h.store.startLiveRepoPreview(fullName: repoName)
        await wait("the page") { self.isRunning($0) }
        try await Task.sleep(nanoseconds: 700_000_000)
        XCTAssertEqual(h.store.liveRepoURL?.absoluteString, "http://localhost:4994/")
    }

    // MARK: - Page

    func testANamedPageOpensOnceItAnswers() async throws {
        final class Probe: @unchecked Sendable {
            private let lock = NSLock()
            private var calls = 0
            func answer() -> Bool { lock.withLock { calls += 1; return calls >= 3 } }
            var count: Int { lock.withLock { calls } }
        }
        let probe = Probe()
        h.store.pageProbe = { _ in probe.answer() }
        h.store.pageProbeInterval = 20_000_000
        try save(RepoRunSetting(
            kind: .webDevServer, start: "echo 'Local: http://localhost:4993/'; sleep 30", page: "http://localhost:4993/app/dashboard"))
        h.store.startLiveRepoPreview(fullName: repoName)
        let state = await wait("the named page") { self.isRunning($0) }
        guard case .running(let url, _, _) = state else { return }
        XCTAssertEqual(url?.absoluteString, "http://localhost:4993/app/dashboard", "the named page wins over the printed address")
        XCTAssertEqual(probe.count, 3)
    }

    /// A page probe that never finds the page. It answers only after the app has written its
    /// process id, so the failure cannot come before the app is up.
    private func neverAnswering() -> @Sendable (URL) async -> Bool {
        { [repo] _ in
            _ = await repo?.startedPID()
            return false
        }
    }

    func testANamedPageThatNeverAnswersFailsAndStopsTheApp() async throws {
        h.store.pageProbe = neverAnswering()
        h.store.pageProbeInterval = 10_000_000
        h.store.pageProbeAttempts = 2
        try save(RepoRunSetting(kind: .webDevServer, start: "echo $$ > pid.txt; sleep 30", page: "http://localhost:4992/"))
        h.store.startLiveRepoPreview(fullName: repoName)
        let state = await wait("the failure", seconds: 40) { self.isFailed($0) }
        guard case .failed(let reason) = state else { return }
        XCTAssertTrue(reason.contains("http://localhost:4992/"), reason)
        XCTAssertEqual(h.store.liveRepoFailedStage, .start)
        let found = await repo.startedPID()
        XCTAssertNotEqual(kill(try XCTUnwrap(found), 0), 0, "the failure shows only after the app has stopped")
    }

    /// An app can ignore the quit signal. It is then ended by force, and the failure waits for
    /// that. The reason stays the page, not the way the app was ended.
    func testAnAppThatIgnoresTheQuitSignalIsStoppedBeforeTheFailureShows() async throws {
        h.store.pageProbe = neverAnswering()
        h.store.pageProbeInterval = 10_000_000
        h.store.pageProbeAttempts = 2
        try save(RepoRunSetting(kind: .webDevServer, start: "trap '' TERM; echo $$ > pid.txt; sleep 30", page: "http://localhost:4991/"))
        h.store.startLiveRepoPreview(fullName: repoName)
        let state = await wait("the failure", seconds: 40) { self.isFailed($0) }
        guard case .failed(let reason) = state else { return }
        XCTAssertTrue(reason.contains("http://localhost:4991/"), reason)
        let found = await repo.startedPID()
        XCTAssertNotEqual(kill(try XCTUnwrap(found), 0), 0, "the failure shows only after the app has stopped")
    }

    // MARK: - Kinds without a page

    func testANativeAppIsRunningAsSoonAsItStarts() async throws {
        try save(RepoRunSetting(kind: .nativeApp, build: "echo built", start: "echo launched; sleep 30"))
        h.store.startLiveRepoPreview(fullName: repoName)
        let state = await wait("the app") { self.isRunning($0) }
        guard case .running(let url, let pid, _) = state else { return }
        XCTAssertNil(url)
        XCTAssertNotNil(pid)
    }

    func testAStaticPageOpensWithoutAProcess() throws {
        try repo.write("site/index.html", "<html></html>")
        h.store.startLiveRepoPreview(fullName: repoName)
        XCTAssertEqual(h.store.activeRunPlan?.kind, .localHTML)
        guard case .running(let url, let pid, _) = h.store.liveRepoState else { return XCTFail("\(h.store.liveRepoState)") }
        XCTAssertEqual(url?.lastPathComponent, "index.html")
        XCTAssertNil(pid)
    }

    func testARepositoryWithNothingToRunSaysSo() {
        h.store.startLiveRepoPreview(fullName: repoName)
        guard case .failed(let reason) = h.store.liveRepoState else { return XCTFail("\(h.store.liveRepoState)") }
        XCTAssertTrue(reason.contains("Run Setting"), reason)
        XCTAssertFalse(h.store.isAppPreviewActive)
    }

    func testAnUnclonedRepositoryCannotRun() {
        h.store.startLiveRepoPreview(fullName: "example-org/uncloned")
        XCTAssertEqual(h.store.liveRepoState, .failed("Repository is not cloned locally."))
    }

    // MARK: - Setting and source are remembered

    func testAppDesignerOpensOnTheProjectsClonedRepository() {
        XCTAssertEqual(h.store.appPreviewRepo?.fullName, repoName)
        XCTAssertEqual(h.store.selectedPreviewRepoFullName, repoName)
    }

    func testAProjectWithoutAClonedRepositoryOpensOnTheSandbox() {
        h.store.projects[0].repos = [LinkedRepo(fullName: "example-org/uncloned", platformTarget: "web-react", syncPath: "")]
        XCTAssertNil(h.store.appPreviewRepo)
    }

    func testTheChosenSourceIsRememberedWithTheProject() throws {
        let second = try RunFixture(["index.html": "<html></html>"])
        defer { second.cleanUp() }
        h.store.projects[0].repos.append(
            LinkedRepo(fullName: "example-org/second", platformTarget: "web-react", syncPath: "", localPath: second.root.path))

        try h.store.selectAppPreviewSource("example-org/second")
        XCTAssertEqual(h.store.persistence.loadProjects().first?.previewSource, "example-org/second")
        XCTAssertEqual(h.store.appPreviewRepo?.fullName, "example-org/second")

        try h.store.selectAppPreviewSource(nil)
        XCTAssertNil(h.store.appPreviewRepo, "choosing the sandbox is a choice too")
        XCTAssertEqual(h.store.persistence.loadProjects().first?.previewSource, GitHubProject.sandboxPreviewSource)
    }

    func testARememberedRepositoryThatIsGoneFallsBackToTheFirstClone() {
        h.store.projects[0].previewSource = "example-org/removed"
        XCTAssertEqual(h.store.appPreviewRepo?.fullName, repoName)
    }

    func testASavedSettingIsUsedAndRemembered() throws {
        try repo.write("site/package.json", RunFixture.package(scripts: ["dev": "vite"]))
        XCTAssertEqual(h.store.activeRunPlan?.setting.start, "npm run dev")
        XCTAssertEqual(h.store.activeRunPlan?.isSaved, false)

        let saved = try h.store.saveRunSetting(
            RepoRunSetting(kind: .webDevServer, folder: " site ", install: "pnpm install", start: "pnpm run dev --port 4100"), for: repoName)
        XCTAssertEqual(saved.folder, "site")
        XCTAssertEqual(h.store.activeRunPlan?.setting, saved)
        XCTAssertEqual(h.store.activeRunPlan?.isSaved, true)
        XCTAssertEqual(h.store.persistence.loadProjects().first?.repos.first?.runSetting, saved)
        XCTAssertEqual(h.store.runCandidates(for: h.store.projects[0].repos[0]).first?.setting.start, "npm run dev", "detection is still offered")

        try h.store.resetRunSetting(for: repoName)
        XCTAssertEqual(h.store.activeRunPlan?.setting.start, "npm run dev")
        XCTAssertNil(h.store.persistence.loadProjects().first?.repos.first?.runSetting)
    }

    func testASettingThatCannotRunIsNotSaved() {
        XCTAssertThrowsError(try h.store.saveRunSetting(RepoRunSetting(kind: .webDevServer, folder: "../x", start: "npm run dev"), for: repoName)) {
            XCTAssertEqual($0 as? RunSettingProblem, .folderOutsideCheckout)
        }
        XCTAssertNil(h.store.projects[0].repos[0].runSetting)
        XCTAssertThrowsError(try h.store.saveRunSetting(RepoRunSetting(kind: .webDevServer, start: "npm run dev"), for: "example-org/uncloned"))
        XCTAssertThrowsError(try h.store.saveRunSetting(RepoRunSetting(kind: .webDevServer, start: "npm run dev"), for: "example-org/none"))
    }

    func testSavingASettingStopsTheRunningPreview() async throws {
        try save(RepoRunSetting(kind: .webDevServer, start: "echo 'Local: http://127.0.0.1:4991/'; sleep 30"))
        h.store.startLiveRepoPreview(fullName: repoName)
        await wait("the page") { self.isRunning($0) }
        try save(RepoRunSetting(kind: .webDevServer, start: "echo 'Local: http://127.0.0.1:4990/'; sleep 30"))
        XCTAssertEqual(h.store.liveRepoState, .stopped)
        XCTAssertNil(h.store.liveRepoURL)
    }

    func testThePlanFollowsFilesAddedAfterItWasFirstRead() throws {
        XCTAssertEqual(h.store.activeRunPlan?.kind, .sourceOnly)
        try repo.write("package.json", RunFixture.package(scripts: ["dev": "vite"]))
        XCTAssertEqual(h.store.activeRunPlan?.kind, .sourceOnly, "the plan is not read again on every look")
        try h.store.selectAppPreviewSource(repoName)
        XCTAssertEqual(h.store.activeRunPlan?.kind, .webDevServer)
    }

    // MARK: - Tools

    func testStatusReportsTheRunPlanAndItsCandidates() async throws {
        try repo.write("site/package.json", RunFixture.package(scripts: ["dev": "vite"]))
        try repo.write("mockups/index.html", "<html></html>")
        let res = await h.call(.appPreviewStatus)
        XCTAssertFalse(res.isError)
        XCTAssertEqual(res.body["source"], .string(repoName))
        XCTAssertEqual(res.body["run"]?["kind"], "web_dev_server")
        XCTAssertEqual(res.body["run"]?["folder"], "site")
        XCTAssertEqual(res.body["run"]?["install"], "npm install")
        XCTAssertEqual(res.body["run"]?["start"], "npm run dev")
        XCTAssertEqual(res.body["run"]?["saved"], false)
        XCTAssertEqual(res.body["run_candidates"]?.arrayValue?.count, 2)
        XCTAssertEqual(res.body["command"], "npm run dev")
    }

    func testTheRunSettingToolChangesOnlyWhatItIsGiven() async throws {
        try repo.write("site/package.json", RunFixture.package(scripts: ["dev": "vite"]))
        var res = await h.call(.appRunSettingSet, ["start": "npm run dev -- --port 4100", "page": "http://localhost:4100/"])
        XCTAssertFalse(res.isError, res.body["error"]?.textValue ?? "")
        XCTAssertEqual(res.body["run"]?["saved"], true)
        XCTAssertEqual(res.body["run"]?["folder"], "site")
        XCTAssertEqual(res.body["run"]?["install"], "npm install")
        XCTAssertEqual(res.body["run"]?["start"], "npm run dev -- --port 4100")
        XCTAssertEqual(res.body["run"]?["page"], "http://localhost:4100/")

        res = await h.call(.appRunSettingSet, ["install": ""])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(res.body["run"]?["install"], "", "an empty text clears the field")
        XCTAssertEqual(res.body["run"]?["start"], "npm run dev -- --port 4100")

        res = await h.call(.appRunSettingSet, ["reset": true])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(res.body["run"]?["saved"], false)
        XCTAssertEqual(res.body["run"]?["start"], "npm run dev")
    }

    func testTheRunSettingToolRefusesWhatCannotRun() async throws {
        var res = await h.call(.appRunSettingSet)
        XCTAssertTrue(res.isError, "nothing to change")
        res = await h.call(.appRunSettingSet, ["folder": "../elsewhere", "start": "npm run dev", "kind": "web_dev_server"])
        XCTAssertTrue(res.isError)
        XCTAssertTrue(res.body["error"]?.textValue?.contains("inside the repository") == true, res.body["error"]?.textValue ?? "")
        res = await h.call(.appRunSettingSet, ["kind": "source_only", "start": "x"])
        XCTAssertTrue(res.isError)
        res = await h.call(.appRunSettingSet, ["reset": true, "start": "npm run dev"])
        XCTAssertTrue(res.isError, "reset goes alone")
        res = await h.call(.appRunSettingSet, ["repo": "example-org/uncloned", "start": "npm run dev"])
        XCTAssertTrue(res.isError)
        XCTAssertNil(h.store.projects[0].repos[0].runSetting)
    }

    func testStartReportsTheStagesThroughTheTool() async throws {
        try save(RepoRunSetting(kind: .webDevServer, build: "echo 'no such module'; exit 2", start: "sleep 30"))
        let res = await h.call(.appPreviewStart)
        XCTAssertTrue(res.isError)
        let message = res.body["error"]?.textValue ?? ""
        XCTAssertTrue(message.contains("Build failed."), message)
        XCTAssertTrue(message.contains("no such module"), message)
        let status = await h.call(.appPreviewStatus)
        XCTAssertEqual(status.body["state"], "failed")
    }
}
