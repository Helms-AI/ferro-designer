import XCTest
@testable import FerroDesignerKit

/// A harness has its own shell. The app cannot ask the person about a command that runs there,
/// so the shell refuses the commands that publish: a push, a pull request, a repository, a release.
final class AssistantShellGuardTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-shell-guard-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private var shellGuard: AssistantShellGuard {
        AssistantShellGuard(configurationFile: folder.appendingPathComponent("guard/gitconfig"))
    }

    private func context(
        _ harness: AssistantHarness = .claude,
        access: AssistantAccessMode = .unrestricted,
        scope: AssistantDesignScope? = nil
    ) -> AssistantContext {
        var context = AssistantContext(screen: .designSystem, executionMode: .autoParallel, palette: .resolve(.ferro), accessMode: access)
        context.modelRun = AssistantModelRun(harness: harness, modelID: harness == .codex ? "gpt-test" : "claude-test")
        context.designScope = scope
        return context
    }

    /// The values that follow `flag`, up to the next option.
    private func values(of flag: String, in arguments: [String]) -> [String] {
        guard let index = arguments.firstIndex(of: flag) else { return [] }
        return Array(arguments[(index + 1)...].prefix { !$0.hasPrefix("--") })
    }

    private func launches(_ context: AssistantContext) async -> [RecordingHarnessRunner.Launch] {
        let runner = RecordingHarnessRunner(installed: ["claude", "codex"])
        let engine = LiveAssistantEngine(processRunner: runner, shellGuard: shellGuard)
        _ = await engine.respond(prompt: "hi", modelID: "m", modelLabel: "M", context: context)
        _ = await engine.respondStreaming(prompt: "hi", modelID: "m", modelLabel: "M", context: context) { _ in }
        return runner.launches
    }

    // MARK: - The Claude harness refuses the commands that publish

    func testTheClaudeShellRefusesAPushAPullRequestARepositoryAndARelease() async {
        for access in [AssistantAccessMode.unrestricted, .workspace] {
            let started = await launches(context(access: access))
            XCTAssertEqual(started.count, 2)
            for launch in started {
                let refused = values(of: "--disallowedTools", in: launch.arguments)
                for command in ["git push", "gh pr create", "gh pr merge", "gh pr close", "gh repo create", "gh repo delete", "gh release create", "gh release delete"] {
                    XCTAssertTrue(refused.contains("Bash(\(command))"), "\(command) alone must be refused with \(access.rawValue) access")
                    XCTAssertTrue(refused.contains("Bash(\(command):*)"), "\(command) with arguments must be refused with \(access.rawValue) access")
                }
                // The model and its effort still follow the list.
                XCTAssertEqual(values(of: "--model", in: launch.arguments), ["claude-test"])
            }
        }
    }

    func testTheRefusedCommandsJoinTheEditBanOfADesignScopeInOneList() async {
        let scope = AssistantDesignScope(systemID: "ferro-core", systemName: "Ferro Core", repositoryName: "example-org/site", repositoryPath: "/work/site")
        for launch in await launches(context(scope: scope)) {
            // A second list could replace the first one, and the edit ban with it.
            XCTAssertEqual(launch.arguments.filter { $0 == "--disallowedTools" }.count, 1)
            let refused = values(of: "--disallowedTools", in: launch.arguments)
            XCTAssertEqual(refused.first, "Edit(//work/site/**)")
            XCTAssertTrue(refused.contains("Bash(git push:*)"))
        }
    }

    func testAReadOnlyHarnessHasNoShellSoNothingIsAdded() async {
        for launch in await launches(context(access: .readOnly)) {
            XCTAssertFalse(launch.arguments.contains("--disallowedTools"))
            XCTAssertEqual(values(of: "--tools", in: launch.arguments), [""])
        }
    }

    // MARK: - Every harness starts with a Git that refuses to push

    func testEveryHarnessStartsWithTheGitConfigurationThatRefusesPushes() async throws {
        let file = shellGuard.configurationFile.path
        for harness in [AssistantHarness.claude, .codex] {
            let started = await launches(context(harness))
            XCTAssertEqual(started.count, 2)
            for launch in started {
                XCTAssertEqual(launch.environment["GIT_CONFIG_GLOBAL"], file, "\(harness.rawValue)")
            }
        }
        let text = try String(contentsOfFile: file, encoding: .utf8)
        XCTAssertTrue(text.contains("[url \"ferro-designer-asks-before-a-push://\"]"), text)
        XCTAssertTrue(text.contains("pushInsteadOf = https://"), text)
    }

    func testAHarnessDoesNotStartWhenTheGuardCannotBeWritten() async throws {
        // A file where the guard's folder should be.
        let blocker = folder.appendingPathComponent("blocker")
        try Data("x".utf8).write(to: blocker)
        let runner = RecordingHarnessRunner(installed: ["claude", "codex"])
        let engine = LiveAssistantEngine(
            processRunner: runner, shellGuard: AssistantShellGuard(configurationFile: blocker.appendingPathComponent("gitconfig"))
        )

        for harness in [AssistantHarness.claude, .codex] {
            let result = await engine.respond(prompt: "hi", modelID: "m", modelLabel: "M", context: context(harness))
            guard case .failure(.failed(let message)) = result else { return XCTFail("\(harness.rawValue) started without the guard") }
            XCTAssertTrue(message.contains("could not set up the assistant's shell"), message)
        }
        XCTAssertEqual(runner.launches, [])
    }

    // MARK: - The Git configuration

    func testTheConfigurationKeepsThePersonsSettingsAndRewritesEveryRemotePushAddress() {
        let text = AssistantShellGuard.gitConfiguration(including: ["/Users/sam/.config/git/config", "/Users/sam/.gitconfig"])
        XCTAssertEqual(text, """
        # Written by Ferro Designer for the assistant's shell. It is rewritten at each start.
        # A push to a remote server fails here: the assistant asks the person through the app instead.
        [include]
        \tpath = "/Users/sam/.config/git/config"
        \tpath = "/Users/sam/.gitconfig"
        [url "ferro-designer-asks-before-a-push://"]
        \tpushInsteadOf = https://
        \tpushInsteadOf = http://
        \tpushInsteadOf = ssh://
        \tpushInsteadOf = git://
        \tpushInsteadOf = git@

        """)
    }

    func testAPathWithAQuoteOrABackslashIsEscaped() {
        let text = AssistantShellGuard.gitConfiguration(including: [#"/Users/sam "the" one/a\b"#])
        XCTAssertTrue(text.contains(#"path = "/Users/sam \"the\" one/a\\b""#), text)
    }

    func testThePersonsFilesAreTheOnesGitWouldRead() {
        let guardPath = "/tmp/guard/gitconfig"
        func files(_ environment: [String: String]) -> [String] {
            AssistantShellGuard.personalGitFiles(environment: environment, home: "/Users/sam", except: guardPath)
        }
        XCTAssertEqual(files([:]), ["/Users/sam/.config/git/config", "/Users/sam/.gitconfig"])
        XCTAssertEqual(files(["XDG_CONFIG_HOME": "/Users/sam/cfg"]), ["/Users/sam/cfg/git/config", "/Users/sam/.gitconfig"])
        // The person's own choice of file replaces both, as it does in Git.
        XCTAssertEqual(files(["GIT_CONFIG_GLOBAL": "/Users/sam/work.gitconfig"]), ["/Users/sam/work.gitconfig"])
        // An app that was itself started from a guarded shell must not include the guard in itself.
        XCTAssertEqual(files(["GIT_CONFIG_GLOBAL": guardPath]), ["/Users/sam/.config/git/config", "/Users/sam/.gitconfig"])
        XCTAssertEqual(files(["GIT_CONFIG_GLOBAL": ""]), ["/Users/sam/.config/git/config", "/Users/sam/.gitconfig"])
    }

    // MARK: - Real Git

    /// Runs the real Git with the guard. Nothing here reaches a network: a refused push fails
    /// before Git connects, and the only push that succeeds goes to a folder.
    func testRealGitRefusesAPushToAServerAndStillPushesToAFolder() async throws {
        let runner = LiveProcessRunner()
        guard let git = runner.resolveExecutable("git") else { throw XCTSkip("git is not installed") }

        let home = folder.appendingPathComponent("home", isDirectory: true)
        let repo = folder.appendingPathComponent("repo", isDirectory: true)
        let bare = folder.appendingPathComponent("bare.git", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data("[user]\n\tname = Sam Example\n\temail = sam@example.invalid\n".utf8).write(to: home.appendingPathComponent(".gitconfig"))

        var environment = try shellGuard.prepare(inheriting: [:], home: home.path)
        environment["HOME"] = home.path
        environment["GIT_CONFIG_NOSYSTEM"] = "1"
        environment["GIT_TERMINAL_PROMPT"] = "0"

        @discardableResult
        func run(_ arguments: [String], in directory: URL) async -> ProcessResult {
            await runner.run(executable: git, args: arguments, environment: environment, stdinData: nil, cwd: directory, timeoutSeconds: 30)
        }

        let created = await run(["init", "-q", "-b", "main", repo.path], in: folder)
        XCTAssertEqual(created.exitCode, 0, created.stderr)
        await run(["init", "-q", "--bare", bare.path], in: folder)
        // The person's own settings still count: the commit needs the name from their file.
        let committed = await run(["commit", "-q", "--allow-empty", "-m", "one"], in: repo)
        XCTAssertEqual(committed.exitCode, 0, committed.stderr)
        await run(["remote", "add", "origin", "https://example.invalid/o/r.git"], in: repo)
        await run(["remote", "add", "over-ssh", "git@example.invalid:o/r.git"], in: repo)
        await run(["remote", "add", "folder", bare.path], in: repo)

        for remote in ["origin", "over-ssh"] {
            let pushed = await run(["push", remote, "main"], in: repo)
            XCTAssertNotEqual(pushed.exitCode, 0, "a push to \(remote) must be refused")
            XCTAssertTrue(pushed.stderr.contains("ferro-designer-asks-before-a-push"), pushed.stderr)
        }
        // The form a rule on the command's text would miss.
        let elsewhere = await run(["-C", repo.path, "push", "origin", "main"], in: folder)
        XCTAssertNotEqual(elsewhere.exitCode, 0)

        // Reading is unchanged, and so is a push that stays on this Mac.
        let fetchAddress = await run(["remote", "get-url", "origin"], in: repo)
        XCTAssertEqual(fetchAddress.stdout.trimmingCharacters(in: .whitespacesAndNewlines), "https://example.invalid/o/r.git")
        let local = await run(["push", "-q", "folder", "main"], in: repo)
        XCTAssertEqual(local.exitCode, 0, local.stderr)
    }

    func testAStartedProgramGetsTheAddedVariablesAndKeepsTheInheritedOnes() async {
        let runner = LiveProcessRunner()
        let plain = await runner.run(
            executable: "/usr/bin/env", args: [], environment: ["FERRO_SHELL_GUARD_TEST": "on"], stdinData: nil, cwd: nil, timeoutSeconds: 10
        )
        XCTAssertTrue(plain.stdout.contains("FERRO_SHELL_GUARD_TEST=on"))
        XCTAssertTrue(plain.stdout.contains("PATH="), "the inherited variables must stay")

        let lines = LineBox()
        _ = await runner.runStreaming(
            executable: "/usr/bin/env", args: [], environment: ["FERRO_SHELL_GUARD_TEST": "on"], stdinData: nil, cwd: nil, timeoutSeconds: 10
        ) { lines.add($0) }
        XCTAssertTrue(lines.all.contains("FERRO_SHELL_GUARD_TEST=on"))
    }

    // MARK: - What the model is told

    func testTheModelIsToldThatTheShellRefusesAPush() {
        let block = AssistantToolPrompt.block(catalog: "ds_list", exchanges: [], accessMode: .unrestricted)
        XCTAssertTrue(block.contains("The shell refuses a push and a pull request"), block)
    }
}

private final class LineBox: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func add(_ line: String) { lock.withLock { lines.append(line) } }
    var all: [String] { lock.withLock { lines } }
}
