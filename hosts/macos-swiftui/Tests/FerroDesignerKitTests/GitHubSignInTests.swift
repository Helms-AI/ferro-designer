import XCTest
import FerroWebConnectorsOAuth
@testable import FerroDesignerKit

/// Answers the two `gh` calls that read the sign-in, and nothing else.
private struct ScriptedGh: ProcessRunning {
    static let signedOutMessage = """
    To get started with GitHub CLI, please run:  gh auth login
    Alternatively, populate the GH_TOKEN environment variable with a GitHub API authentication token.
    """

    let user: ProcessResult
    var status = ProcessResult(exitCode: 1, stdout: "", stderr: "You are not logged into any GitHub hosts.")

    static let signedOut = ScriptedGh(user: ProcessResult(exitCode: 4, stdout: "", stderr: signedOutMessage))

    func resolveExecutable(_ name: String) -> String? { name == "gh" ? "/usr/local/bin/gh" : nil }

    func run(
        executable: String, args: [String], environment: [String: String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval
    ) async -> ProcessResult {
        switch args {
        case ["api", "user"]: return user
        case ["auth", "status"]: return status
        default: return ProcessResult(exitCode: 1, stdout: "", stderr: "not scripted")
        }
    }
}

/// The GitHub sign-in is read from the `gh` tool once and said the same way on every screen.
@MainActor
final class GitHubSignInTests: XCTestCase {
    private static let signedOutNotice =
        "Not signed in to GitHub. Run `gh auth login` in Terminal, then choose Refresh GitHub."

    private func harness(gh: ScriptedGh) throws -> ToolHarness {
        try ToolHarness(githubService: LiveGitHubService(processRunner: gh, searchRoots: []))
    }

    private func gitHubRow(_ store: StudioStore) throws -> ConnectorRow {
        try XCTUnwrap(store.connectorRows().first { $0.id == "github" })
    }

    private func gitHubEntry(_ store: StudioStore) throws -> ConnectorListEntry {
        try XCTUnwrap(store.connectorListEntries().first { $0.id == "github" })
    }

    // MARK: - The value

    func testWhatGhSaidBecomesOneState() {
        func read(login: String = "", checking: Bool = false, _ failure: GitHubServiceError? = nil) -> GitHubSignIn {
            GitHubSignIn.read(login: login, isChecking: checking, failure: failure)
        }
        XCTAssertEqual(read(login: "octo"), .signedIn(login: "octo"))
        XCTAssertEqual(read(login: "octo", checking: true), .signedIn(login: "octo"), "a known account stays during a refresh")
        XCTAssertEqual(read(checking: true), .checking)
        XCTAssertEqual(read(checking: true, .cliUnavailable("gh")), .checking)
        XCTAssertEqual(read(.cliUnavailable("gh")), .toolMissing)
        XCTAssertEqual(read(.unauthenticated(ScriptedGh.signedOutMessage)), .signedOut)
        XCTAssertEqual(read(.unauthenticated("gh: Bad credentials (HTTP 401)")), .signedOut)
        XCTAssertEqual(
            read(.unauthenticated(#"Get "https://api.github.com/user": dial tcp: connect: connection refused"#)),
            .noAnswer
        )
        XCTAssertEqual(read(.unauthenticated("error connecting to api.github.com")), .noAnswer)
        XCTAssertEqual(read(.commandFailed("Unable to parse GitHub user response.")), .noAnswer)
        XCTAssertEqual(read(), .signedOut)
    }

    func testEachStateHasOneLabelOneStatementAndItsNextStep() {
        let states: [GitHubSignIn] = [.checking, .signedIn(login: "octo"), .signedOut, .toolMissing, .noAnswer]
        XCTAssertEqual(states.map(\.label), [
            "Checking GitHub…", "@octo", "GitHub: signed out", "GitHub: gh missing", "GitHub: no answer",
        ])
        XCTAssertEqual(states.map(\.statement), [
            "Checking the GitHub sign-in…",
            "Signed in to GitHub as @octo",
            "Not signed in to GitHub",
            "The GitHub command line tool (gh) is not installed",
            "GitHub did not answer",
        ])
        XCTAssertEqual(states.map(\.nextStep), [
            nil,
            nil,
            "Run `gh auth login` in Terminal, then choose Refresh GitHub.",
            "Install it from https://cli.github.com, run `gh auth login` in Terminal, then choose Refresh GitHub.",
            "Check the network connection, then choose Refresh GitHub. If it still fails, run `gh auth login` in Terminal.",
        ])
        XCTAssertEqual(states.map(\.needsAttention), [false, false, true, true, true])
        XCTAssertEqual(states.map(\.login), [nil, "octo", nil, nil, nil])
    }

    func testTheNoticeIsTheStatementAndTheNextStep() {
        XCTAssertNil(GitHubSignIn.checking.notice)
        XCTAssertNil(GitHubSignIn.signedIn(login: "octo").notice)
        XCTAssertEqual(GitHubSignIn.signedOut.notice, Self.signedOutNotice)
        for state in [GitHubSignIn.signedOut, .toolMissing, .noAnswer] {
            XCTAssertEqual(state.notice, "\(state.statement). \(state.nextStep ?? "")", "\(state)")
        }
    }

    // MARK: - Words to type

    func testASentenceSplitsIntoWordsAndWordsToType() {
        XCTAssertEqual(InlineCode.segments(of: "Run `gh auth login` in Terminal."), [
            InlineCode.Segment(text: "Run ", isCode: false),
            InlineCode.Segment(text: "gh auth login", isCode: true),
            InlineCode.Segment(text: " in Terminal.", isCode: false),
        ])
        XCTAssertEqual(InlineCode.segments(of: "`gh` is missing"), [
            InlineCode.Segment(text: "gh", isCode: true),
            InlineCode.Segment(text: " is missing", isCode: false),
        ])
        XCTAssertEqual(InlineCode.segments(of: "No code here"), [InlineCode.Segment(text: "No code here", isCode: false)])
        XCTAssertEqual(
            InlineCode.segments(of: "One ` alone"), [InlineCode.Segment(text: "One ` alone", isCode: false)],
            "a single backtick is not a pair, so nothing is code"
        )
        XCTAssertEqual(InlineCode.segments(of: ""), [])
        XCTAssertEqual(InlineCode.plain("Run `gh auth login` in Terminal."), "Run gh auth login in Terminal.")
        XCTAssertEqual(InlineCode.plain("One ` alone"), "One ` alone")
    }

    // MARK: - The store

    func testTheStoreSaysCheckingUntilGhWasAsked() throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        XCTAssertEqual(h.store.githubSignIn, .checking)
        XCTAssertEqual(try gitHubRow(h.store).note, "Checking the GitHub sign-in…")
    }

    func testTheStoreReadsTheSignInFromGh() async throws {
        let signedIn = try ToolHarness(githubService: FakeGitHub())
        defer { signedIn.cleanUp() }
        await signedIn.store.refreshGitHub()
        XCTAssertEqual(signedIn.store.githubSignIn, .signedIn(login: "octo"))

        let signedOut = try harness(gh: .signedOut)
        defer { signedOut.cleanUp() }
        await signedOut.store.refreshGitHub()
        XCTAssertEqual(signedOut.store.githubSignIn, .signedOut)
        XCTAssertNil(signedOut.store.githubError, "the sign-in is said once, by the sign-in notice")

        let missing = try ToolHarness()
        defer { missing.cleanUp() }
        await missing.store.refreshGitHub()
        XCTAssertEqual(missing.store.githubSignIn, .toolMissing)
        XCTAssertNil(missing.store.githubError)
    }

    func testTheIdentityReadOfTheToolsSetsTheSameState() async throws {
        let h = try harness(gh: .signedOut)
        defer { h.cleanUp() }
        let res = await h.call(.githubAuthStatus)
        XCTAssertEqual(res.body["authenticated"], .bool(false))
        XCTAssertEqual(h.store.githubSignIn, .signedOut)
    }

    func testAnAccountSwitchThatFailsStillSaysWhy() async throws {
        let h = try ToolHarness(githubService: FakeGitHub())
        defer { h.cleanUp() }
        await h.store.refreshGitHub()
        await h.store.switchGitHubAccount(login: "stranger")
        XCTAssertEqual(h.store.githubError, "no account stranger")
        XCTAssertEqual(h.store.githubSignIn, .signedIn(login: "octo"))
    }

    // MARK: - The Connectors screen and connector_list

    func testTheGitHubServiceSignsInThroughItsCommandLineTool() throws {
        XCTAssertEqual(ConnectorSignInOffer.commandLine.rawValue, "command_line")
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        let offers = Dictionary(
            uniqueKeysWithValues: f.registry.loadProviderSpecs().map { ($0.id, WebConnectorRegistryBridge.signInOffer(for: $0)) }
        )
        XCTAssertEqual(offers["github"], .commandLine)
        XCTAssertEqual(offers.filter { $0.value == .commandLine }.map(\.key), ["github"])
        XCTAssertEqual(offers["claude-design"], .oneClick)
        XCTAssertEqual(offers["mobbin"], .oneClick)
    }

    func testNothingSavedForGitHubDecidesItsRow() throws {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        XCTAssertTrue(f.secrets.save(account: "connector.github", secret: "old-token"))
        let record = try XCTUnwrap(
            f.registry.buildConnectorRecords(secretStore: f.secrets, configuredMcpServers: ["github"], claudeAuth: nil)
                .first { $0.id == "github" }
        )
        XCTAssertEqual(record.signIn, .commandLine)
        XCTAssertEqual(record.state, .notConnected)
        XCTAssertEqual(record.status, "Not connected")
        XCTAssertFalse(record.isConnected)
        XCTAssertEqual(record.mcpSource, "github", "the assistant's MCP server is still named")
    }

    func testTheGitHubRowFollowsGhWhenSignedIn() async throws {
        let h = try ToolHarness(githubService: FakeGitHub())
        defer { h.cleanUp() }
        await h.store.refreshGitHub()

        let row = try gitHubRow(h.store)
        XCTAssertEqual(row.state, .connected)
        XCTAssertEqual(row.status, "Connected · @octo")
        XCTAssertEqual(row.tone, .success)
        XCTAssertNil(row.note)
        XCTAssertNil(row.action)

        let entry = try gitHubEntry(h.store)
        XCTAssertEqual(entry.state, .connected)
        XCTAssertEqual(entry.signIn, .commandLine)
        XCTAssertNil(entry.reason)
    }

    func testTheGitHubRowFollowsGhWhenSignedOut() async throws {
        let h = try harness(gh: .signedOut)
        defer { h.cleanUp() }
        await h.store.refreshGitHub()

        let row = try gitHubRow(h.store)
        XCTAssertEqual(row.state, .notConnected)
        XCTAssertEqual(row.status, "Not connected")
        XCTAssertEqual(row.note, Self.signedOutNotice)
        XCTAssertEqual(row.tone, .neutral)
        XCTAssertNil(row.action, "Ferro Designer has no button that signs in to gh")
        XCTAssertFalse(row.actionIsBlocked)

        let entry = try gitHubEntry(h.store)
        XCTAssertEqual(entry.state, .notConnected)
        XCTAssertEqual(entry.reason, Self.signedOutNotice)
    }

    func testTheRowChangesWhenTheAccountChanges() async throws {
        let h = try ToolHarness(githubService: FakeGitHub())
        defer { h.cleanUp() }
        await h.store.refreshGitHub()
        await h.store.switchGitHubAccount(login: "hubot")
        XCTAssertEqual(try gitHubRow(h.store).status, "Connected · @hubot")
        h.store.refreshConnectorsAndStorage()
        XCTAssertEqual(try gitHubRow(h.store).status, "Connected · @hubot", "a connector refresh keeps the gh sign-in")
    }

    func testASavedGitHubAccountDoesNotDecideTheRowButCanStillBeSignedOut() {
        let saved = ConnectorAccountSummary(
            accountHandleID: "acct_github_default_1", providerID: "github", label: "default",
            isDefault: true, status: "Connected", authSource: "oauth"
        )
        let record = ConnectorRecord(
            id: "github", name: "GitHub", authLabel: "OAuth", status: "Not connected", isConnected: false,
            resourcesSummary: "Repositories, issues & pull requests", category: "code_hosting",
            categoryDisplayName: "Code Hosting", portalURL: "https://github.com", accounts: [saved],
            state: .notConnected, signIn: .commandLine
        )
        let signedOut = ConnectorRow(record: record.followingGitHub(.signedOut), lastFailure: .lockedByOrganization)
        XCTAssertEqual(signedOut.status, "Not connected")
        XCTAssertEqual(signedOut.note, Self.signedOutNotice, "a failure kept for another kind of sign-in is not shown")
        XCTAssertNil(signedOut.action)
        XCTAssertTrue(signedOut.menu.contains(.signOutAll(severalAccounts: false)))

        let signedIn = record.followingGitHub(.signedIn(login: "octo"))
        XCTAssertEqual(signedIn.state, .connected)
        XCTAssertTrue(signedIn.isConnected)
        XCTAssertEqual(signedIn.signedInAs, "@octo")
        XCTAssertEqual(signedIn.followingGitHub(.noAnswer).state, .notConnected, "the row follows each new read")
        XCTAssertNil(signedIn.followingGitHub(.noAnswer).signedInAs)
    }

    func testOnlyTheGitHubRowFollowsGh() {
        let linear = ConnectorRecord(
            id: "linear", name: "Linear", authLabel: "OAuth", status: "Not connected", isConnected: false,
            resourcesSummary: "Issues", state: .notConnected, signIn: .oneClick
        )
        XCTAssertEqual(linear.followingGitHub(.signedIn(login: "octo")), linear)
        let added = ConnectorRecord(
            id: "github", name: "GitHub Enterprise", authLabel: "OAuth", status: "Not connected", isConnected: false,
            resourcesSummary: "Repositories", sourceLayer: "project_override", state: .notConnected, signIn: .oneClick
        )
        XCTAssertEqual(added.followingGitHub(.signedIn(login: "octo")), added, "a project's own entry keeps its own sign-in")
    }

    func testConnectorListAgreesWithTheRowAndWithTheAuthStatusTool() async throws {
        let h = try ToolHarness(githubService: FakeGitHub())
        defer { h.cleanUp() }
        // Nothing asked gh yet: the tool reads the sign-in itself, also outside the open app.
        let res = await h.call(.connectorList, live: false)
        XCTAssertFalse(res.isError, "\(res.body)")
        let entry = try XCTUnwrap(res.body["providers"]?.arrayValue?.first { $0["id"] == "github" })
        XCTAssertEqual(entry["sign_in"], "command_line")
        XCTAssertEqual(entry["state"], "connected")
        let status = await h.call(.githubAuthStatus)
        XCTAssertEqual(status.body["authenticated"], .bool(true))

        let out = try harness(gh: .signedOut)
        defer { out.cleanUp() }
        let listed = await out.call(.connectorList, live: false)
        let signedOut = try XCTUnwrap(listed.body["providers"]?.arrayValue?.first { $0["id"] == "github" })
        XCTAssertEqual(signedOut["state"], "not_connected")
        XCTAssertEqual(signedOut["reason"], .string(Self.signedOutNotice))
    }

    func testConnectingGitHubPointsToGhAndOpensNoSignInPage() async throws {
        let f = ConnectorFixture()
        defer { f.cleanUp() }
        let access = StubConnectorAccess()
        let connectors = LiveConnectorService(processRunner: OfflineProcessRunner(), registry: f.registry, access: access)
        let allowed = ProcessPolicy(
            readOnlyDefault: false, allowStorageSync: false, allowConnectorNetwork: true, allowLocal3dTools: false
        )
        let result = await connectors.authenticate(
            connectorId: "github", config: nil, policy: allowed, secretStore: f.secrets,
            urlOpener: SignInPageOpener(approves: false)
        )
        XCTAssertEqual(result, .failure(.signInFailed(
            code: SignInFailure.notOffered.code,
            message: "GitHub signs in through the GitHub command line tool. Run `gh auth login` in Terminal."
        )))
        XCTAssertEqual(access.requested, [])
    }

    // MARK: - The app says it once

    func testTheAppTakesEveryGitHubSignInWordFromTheKit() throws {
        let app = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FerroDesigner", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: app, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty)
        var sources: [String: String] = [:]
        for file in files {
            sources[file.lastPathComponent] = try String(contentsOf: file, encoding: .utf8)
        }

        for (name, source) in sources {
            for words in ["gh auth login", "signed out", "Not signed in", "Sign in via", "Signed in as"] {
                XCTAssertFalse(source.contains(words), "\(name) writes \"\(words)\" itself")
            }
        }
        let bar = try XCTUnwrap(sources["StudioTopBar.swift"])
        XCTAssertTrue(bar.contains("store.githubSignIn"))
        XCTAssertFalse(bar.contains("Open Projects"), "the Projects tab in the same bar already goes there")

        // The notice with the next step is drawn by one view, once on Projects and once in the Link Repo sheet.
        let uses = sources.mapValues { $0.components(separatedBy: "GitHubSignInNotice(").count - 1 }.filter { $0.value > 0 }
        XCTAssertEqual(uses, ["WorkspaceViews.swift": 1, "StudioShellView.swift": 1])
        let projects = try XCTUnwrap(sources["WorkspaceViews.swift"])
        XCTAssertFalse(projects.contains("store.githubUser"), "Projects reads the sign-in as one value")
    }
}
