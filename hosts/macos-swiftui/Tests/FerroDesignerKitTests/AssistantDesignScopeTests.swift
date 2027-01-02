import XCTest
@testable import FerroDesignerKit

/// Answers `git` with the outputs it is given, in order, and records each call.
final class ScriptedGitRunner: ProcessRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var outputs: [String]
    private var seen: [[String]] = []

    init(_ outputs: [String]) { self.outputs = outputs }

    var calls: [[String]] { lock.withLock { seen } }

    func resolveExecutable(_ name: String) -> String? { name == "git" ? "/usr/bin/git" : nil }

    func run(executable: String, args: [String], environment: [String: String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
        lock.withLock {
            seen.append(args)
            return ProcessResult(exitCode: 0, stdout: outputs.isEmpty ? "" : outputs.removeFirst(), stderr: "")
        }
    }
}

@MainActor
final class AssistantDesignScopeTests: XCTestCase {
    private var h: ToolHarness!
    private var repoURL: URL!
    private let repoName = "example-org/site"

    override func setUp() async throws {
        try makeHarness()
    }

    override func tearDown() async throws {
        h.store.stopLiveRepoPreviewSync()
        h.cleanUp()
    }

    /// Project "demo" follows Ferro Core and has one cloned repository. A second system, Studio, is the open one.
    private func makeHarness(assistant: ScriptedAssistant = ScriptedAssistant([]), runner: any ProcessRunning = OfflineProcessRunner()) throws {
        h = try ToolHarness(assistantEngine: assistant, processRunner: runner)
        repoURL = h.root.appendingPathComponent("clone", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        h.store.projects[0].repos = [LinkedRepo(fullName: repoName, platformTarget: "web-react", syncPath: "tokens.css", localPath: repoURL.path)]
        var studio = DesignSystemModel.ferroCoreDefault()
        studio.id = "studio"
        studio.name = "Studio"
        _ = try h.store.persistence.saveDesignSystem(studio)
        h.store.designSystems.append(studio)
        h.store.activeDesignSystemID = "studio"
    }

    private func showApplication() {
        h.store.navigate(to: .appDesigner)
        h.store.selectedPreviewRepoFullName = repoName
    }

    private func accent(of id: String) -> String? {
        h.store.designSystems.first { $0.id == id }?.tokens.first { $0.name == "color.accent" }?.value
    }

    // MARK: Scope

    func testAppDesignerOnARepositoryScopesDesignWorkToTheProjectsSystem() {
        showApplication()
        XCTAssertEqual(h.store.assistantDesignScope, AssistantDesignScope(
            systemID: "ferro-core", systemName: "Ferro Core", repositoryName: repoName, repositoryPath: repoURL.path
        ))
        XCTAssertEqual(h.store.assistantDesignSystem?.id, "ferro-core")
    }

    func testThereIsNoScopeOnAnotherScreenOrOnTheSandbox() {
        h.store.navigate(to: .designSystem)
        XCTAssertNil(h.store.assistantDesignScope)
        XCTAssertEqual(h.store.assistantDesignSystem?.id, "studio")
        showApplication()
        h.store.selectedPreviewRepoFullName = nil
        XCTAssertNil(h.store.assistantDesignScope)
    }

    // MARK: Tools

    func testAnAssistantCallWithoutASystemChangesTheProjectsSystem() async {
        showApplication()
        let res = await h.call(.dsUpdateToken, ["name": "color.accent", "dark_value": "#123456"], origin: .assistant, confirmed: true)
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(accent(of: "ferro-core"), "#123456")
        XCTAssertEqual(accent(of: "studio"), "#dc2626")
    }

    func testANewerToolFollowsTheScopeToo() async {
        showApplication()
        let res = await h.call(.designMdApply, ["content": "---\nname: Tiny\ncolors:\n  primary: \"#0f766e\"\n  canvas: \"#ffffff\"\n  ink: \"#111111\"\n---\n"], origin: .assistant)
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["system"], "ferro-core")
        XCTAssertEqual(h.store.designSystems.first { $0.id == "studio" }?.lightTokenOverrides["color.accent"], "#b91c1c")
    }

    func testASystemTheAssistantNamesIsRespected() async {
        showApplication()
        await h.call(.dsUpdateToken, ["system": "studio", "name": "color.accent", "dark_value": "#123456"], origin: .assistant, confirmed: true)
        XCTAssertEqual(accent(of: "studio"), "#123456")
        XCTAssertEqual(accent(of: "ferro-core"), "#dc2626")
    }

    func testOtherCallersAndOtherScreensKeepTheOpenSystem() async {
        showApplication()
        await h.call(.dsUpdateToken, ["name": "color.accent", "dark_value": "#123456"], origin: .cli, confirmed: true)
        XCTAssertEqual(accent(of: "studio"), "#123456")
        XCTAssertEqual(accent(of: "ferro-core"), "#dc2626")
        h.store.navigate(to: .designSystem)
        await h.call(.dsUpdateToken, ["name": "color.accent", "dark_value": "#654321"], origin: .assistant, confirmed: true)
        XCTAssertEqual(accent(of: "studio"), "#654321")
    }

    // MARK: Instruction and harness

    private func context(scope: AssistantDesignScope?, access: AssistantAccessMode = .unrestricted) -> AssistantContext {
        var context = AssistantContext(
            screen: .appDesigner, executionMode: .autoParallel, palette: .resolve(.ferro),
            designSystem: .ferroCoreDefault(), accessMode: access, workingDirectory: URL(fileURLWithPath: "/work/site")
        )
        context.designScope = scope
        return context
    }

    private let scope = AssistantDesignScope(systemID: "ferro-core", systemName: "Ferro Core", repositoryName: "example-org/site", repositoryPath: "/work/site")

    func testTheInstructionSendsDesignChangesToTheSystemAndKeepsTheRepositoryUnchanged() {
        let text = LiveAssistantEngine.buildInstruction(prompt: "make it calmer", context: context(scope: scope))
        XCTAssertTrue(text.contains("Design scope: change how example-org/site looks only through the design system Ferro Core (ferro-core)."), text)
        XCTAssertTrue(text.contains("Do not create, edit or delete files in /work/site."), text)
        XCTAssertTrue(text.contains("design_md_library"), text)
        XCTAssertFalse(LiveAssistantEngine.buildInstruction(prompt: "make it calmer", context: context(scope: nil)).contains("Design scope:"))
    }

    func testTheClaudeHarnessMayNotEditTheRepositoryInScope() {
        let launch = AssistantHarnessAccess.claude(for: context(scope: scope))
        XCTAssertTrue(launch.arguments.contains("--dangerously-skip-permissions"))
        let index = try? XCTUnwrap(launch.arguments.firstIndex(of: "--disallowedTools"))
        XCTAssertEqual(index.map { launch.arguments[$0 + 1] }, "Edit(//work/site/**)")
        XCTAssertEqual(launch.workingDirectory?.path, "/work/site")
    }

    func testTheCodexHarnessRunsReadOnlyInScope() {
        let launch = AssistantHarnessAccess.codex(for: context(scope: scope))
        XCTAssertEqual(launch.arguments, ["-s", "read-only"])
        XCTAssertEqual(launch.workingDirectory?.path, "/work/site")
    }

    func testWithoutAScopeEachAccessModeKeepsItsArguments() {
        XCTAssertEqual(AssistantHarnessAccess.claude(for: context(scope: nil)).arguments, ["--dangerously-skip-permissions"])
        XCTAssertEqual(AssistantHarnessAccess.claude(for: context(scope: nil, access: .workspace)).arguments, ["--permission-mode", "acceptEdits"])
        let readOnly = AssistantHarnessAccess.claude(for: context(scope: scope, access: .readOnly))
        // The person's own MCP servers stay out. The model would call those, be refused, and never use the studio's tools.
        XCTAssertEqual(readOnly.arguments, ["--tools", "", "--strict-mcp-config"])
        XCTAssertNil(readOnly.workingDirectory)
        XCTAssertEqual(AssistantHarnessAccess.codex(for: context(scope: nil)).arguments, ["--dangerously-bypass-approvals-and-sandbox"])
        XCTAssertEqual(AssistantHarnessAccess.codex(for: context(scope: nil, access: .workspace)).arguments, ["-s", "workspace-write"])
    }

    // MARK: A turn

    private func waitForTheTurn() async {
        for _ in 0..<200 where h.store.isAssisting { try? await Task.sleep(nanoseconds: 10_000_000) }
    }

    func testAPromptInAppDesignerCarriesTheScopeAndTheProjectsSystem() async throws {
        let assistant = ScriptedAssistant([AssistantReply(text: "Done.", modelLabel: "Test")])
        try makeHarness(assistant: assistant)
        showApplication()
        h.store.aiInput = "make the buttons calmer"
        h.store.submitAssistantPrompt()
        await waitForTheTurn()
        let seen = try XCTUnwrap(assistant.contexts.first)
        XCTAssertEqual(seen.designScope?.systemID, "ferro-core")
        XCTAssertEqual(seen.designSystem?.id, "ferro-core")
    }

    func testATurnThatChangedRepositoryFilesIsReported() async throws {
        let assistant = ScriptedAssistant([AssistantReply(text: "Done.", modelLabel: "Test")])
        // status and numstat before the turn, then after it.
        let git = ScriptedGitRunner(["", "", " M src/App.tsx\n?? src/New.tsx\n", "3\t1\tsrc/App.tsx\n"])
        try makeHarness(assistant: assistant, runner: git)
        showApplication()
        h.store.aiInput = "make the buttons calmer"
        h.store.submitAssistantPrompt()
        await waitForTheTurn()
        let notice = try XCTUnwrap(h.store.messages.last { $0.author == "Ferro Designer" })
        XCTAssertEqual(
            notice.text,
            "This turn changed 2 files in example-org/site: src/App.tsx, src/New.tsx. In App Designer the assistant should change only the design system Ferro Core. Review these files in the repository before you keep them."
        )
        XCTAssertEqual(git.calls.first, ["-C", repoURL.path, "status", "--porcelain"])
    }

    func testATurnThatLeftTheRepositoryAloneAddsNoNotice() async throws {
        let assistant = ScriptedAssistant([AssistantReply(text: "Done.", modelLabel: "Test")])
        let git = ScriptedGitRunner([" M README.md\n", "1\t0\tREADME.md\n", " M README.md\n", "1\t0\tREADME.md\n"])
        try makeHarness(assistant: assistant, runner: git)
        showApplication()
        h.store.aiInput = "make the buttons calmer"
        h.store.submitAssistantPrompt()
        await waitForTheTurn()
        XCTAssertNil(h.store.messages.first { $0.author == "Ferro Designer" })
        XCTAssertEqual(h.store.messages.last?.text, "Done.")
    }

    func testAFileThatWasAlreadyChangedAndChangesAgainIsReported() {
        let before = RepositoryChanges(status: " M src/App.tsx\n", numstat: "3\t1\tsrc/App.tsx\n")
        let after = RepositoryChanges(status: " M src/App.tsx\n", numstat: "9\t4\tsrc/App.tsx\n")
        XCTAssertEqual(after.files(changedSince: before), ["src/App.tsx"])
        XCTAssertEqual(before.files(changedSince: before), [])
    }
}
