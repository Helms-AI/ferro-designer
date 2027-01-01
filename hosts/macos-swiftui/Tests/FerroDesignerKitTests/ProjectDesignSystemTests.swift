import XCTest
@testable import FerroDesignerKit

/// A project's own design system decides what its repositories are compared with and synced to,
/// whichever system is open in the title bar.
@MainActor
final class ProjectDesignSystemTests: XCTestCase {
    private var github = FakeGitHub()
    private var h: ToolHarness!
    private var webSystem = DesignSystemModel.ferroCoreDefault()

    private let tokenPath = "src/tokens.css"

    override func setUp() async throws {
        github = FakeGitHub()
        h = try ToolHarness(githubService: github)
        webSystem = DesignSystemModel.ferroCoreDefault()
        webSystem.id = "web"
        webSystem.name = "Web System"
        webSystem.tokens.append(DesignToken(tier: .primitive, name: "color.web.only", dtcgType: "color", value: "#00aa55"))
        _ = try h.store.persistence.saveDesignSystem(webSystem)
        let site = try checkout("site", tokens: "/* stale */\n")
        let loose = try checkout("loose", tokens: "/* stale */\n")
        try h.store.persistence.saveProjects([
            GitHubProject(id: "site", name: "Site", designSystemId: "web", repos: [
                LinkedRepo(fullName: "acme/site", platformTarget: "web-react", syncPath: tokenPath, localPath: site.path)
            ]),
            GitHubProject(id: "loose", name: "Loose", designSystemId: "", repos: [
                LinkedRepo(fullName: "acme/loose", platformTarget: "web-react", syncPath: tokenPath, localPath: loose.path)
            ]),
            GitHubProject(id: "orphan", name: "Orphan", designSystemId: "deleted-system", repos: [])
        ])
        h.store.loadPersistedState()
        h.store.setPolicyFlag(storageSync: true)
        // The state from the report: the project follows one system while another is open.
        h.store.selectProject(id: "site")
        h.store.selectDesignSystem(id: "ferro-core")
    }

    override func tearDown() async throws {
        h.store.stopWorkspaceWatcher()
        h.cleanUp()
        h = nil
    }

    private func checkout(_ name: String, tokens: String) throws -> URL {
        let url = h.root.appendingPathComponent("checkouts/\(name)", isDirectory: true)
        try FileManager.default.createDirectory(at: url.appendingPathComponent("src"), withIntermediateDirectories: true)
        try Data(tokens.utf8).write(to: url.appendingPathComponent(tokenPath))
        return url
    }

    private var webExport: String { webSystem.exportTarget("web-react") }
    /// What a sync writes: the checkout's file, with the project's system added to it.
    private var webSync: String { "/* stale */\n\n" + webExport }

    func testTheTwoSystemsExportDifferentTokens() throws {
        let core = try XCTUnwrap(h.store.designSystems.first { $0.id == "ferro-core" })
        XCTAssertNotEqual(core.exportTarget("web-react"), webExport)
    }

    // MARK: - Which system a project uses

    func testTheActiveProjectUsesItsOwnSystemWhileAnotherIsOpen() {
        XCTAssertEqual(h.store.activeDesignSystem?.id, "ferro-core")
        XCTAssertEqual(h.store.designSystem(forProject: nil)?.id, "web")
        XCTAssertEqual(h.store.projectDesignSystem?.id, "web")
    }

    func testAProjectWithoutASystemUsesTheOpenOne() {
        h.store.selectProject(id: "loose")
        h.store.selectDesignSystem(id: "web")
        XCTAssertEqual(h.store.projectDesignSystem?.id, "web")
        h.store.selectDesignSystem(id: "ferro-core")
        XCTAssertEqual(h.store.projectDesignSystem?.id, "ferro-core")
    }

    func testAProjectWhoseSystemWasDeletedHasNoSystem() {
        h.store.selectProject(id: "orphan")
        XCTAssertNil(h.store.projectDesignSystem, "another system must not stand in silently")
        XCTAssertNil(h.store.designSystem(forProject: "orphan"))
    }

    // MARK: - What the project's screens compare and send

    func testTheDiffComparesTheRepositoryWithTheProjectSystem() {
        _ = h.store.previewDiff(for: "acme/site")
        XCTAssertEqual(github.compared["acme/site"], webSync)
    }

    func testRepositoryStatusComparesWithTheProjectSystem() {
        h.store.inspectRepoDiffs()
        XCTAssertEqual(github.compared["acme/site"], webSync)
        h.store.recomputeMultiRepoRippleNow()
        XCTAssertEqual(github.compared["acme/site"], webSync)
    }

    func testSyncSendsTheProjectSystem() async {
        await h.store.syncRepo("acme/site")
        XCTAssertEqual(github.synced, ["acme/site:web"])
    }

    func testTheDriftPatchWritesTheProjectSystemTokens() throws {
        let patch = try XCTUnwrap(h.store.previewDriftPatch(for: "acme/site"))
        XCTAssertEqual(patch.fileReplacements[tokenPath], webSync)
    }

    func testAPatchPullRequestCarriesTheProjectSystem() async throws {
        let patch = try XCTUnwrap(h.store.previewDriftPatch(for: "acme/site"))
        _ = await h.store.openPatchPR(patch)
        XCTAssertEqual(github.patched, ["acme/site:web"])
    }

    func testEditsToAnotherSystemDoNotRippleIntoTheProject() {
        // Ferro Core is open, but this project's repositories follow Web System.
        h.store.recomputeMultiRepoRippleNow()
        XCTAssertEqual(h.store.rippleSummary.affectedCount, 0)
        h.store.selectDesignSystem(id: "web")
        h.store.recomputeMultiRepoRippleNow()
        XCTAssertEqual(h.store.rippleSummary.affectedRepos.map(\.fullName), ["acme/site"])
    }

    func testALiveTokenOverrideEditsTheProjectSystem() throws {
        h.store.commitLiveTokenOverride(tokenName: "color.web.only", value: "#112233", lightMode: false)
        let web = try XCTUnwrap(h.store.designSystems.first { $0.id == "web" })
        let core = try XCTUnwrap(h.store.designSystems.first { $0.id == "ferro-core" })
        XCTAssertEqual(web.tokens.first { $0.name == "color.web.only" }?.value, "#112233")
        XCTAssertNil(core.tokens.first { $0.name == "color.web.only" }, "the open system must stay as it was")
    }

    // MARK: - The title bar

    func testSelectingAProjectOpensItsSystem() {
        h.store.selectProject(id: "loose")
        XCTAssertEqual(h.store.activeDesignSystem?.id, "ferro-core", "a project without a system leaves the open one")
        h.store.selectProject(id: "site")
        XCTAssertEqual(h.store.activeDesignSystem?.id, "web")
        h.store.selectDesignSystem(id: "ferro-core")
        h.store.selectProject(id: "orphan")
        XCTAssertEqual(h.store.activeDesignSystem?.id, "ferro-core", "a deleted system cannot be opened")
    }

    func testOpeningAnotherSystemIsReported() {
        XCTAssertEqual(
            h.store.projectSystemAlignment,
            .differs(ProjectSystemMismatch(projectName: "Site", systemID: "web", systemName: "Web System", openSystemName: "Ferro Core"))
        )
        h.store.selectDesignSystem(id: "web")
        XCTAssertEqual(h.store.projectSystemAlignment, .aligned)
    }

    func testAProjectWithoutASystemFollowsTheOpenOne() {
        h.store.selectProject(id: "loose")
        XCTAssertEqual(h.store.projectSystemAlignment, .followsOpenSystem)
        XCTAssertNil(h.store.projectSystemAlignment.notice)
    }

    func testTheNoticeNamesBothSystemsOnlyWhenTheyDiffer() {
        XCTAssertEqual(h.store.projectSystemAlignment.notice, "Site follows Web System. Ferro Core is open.")
        h.store.selectDesignSystem(id: "web")
        XCTAssertNil(h.store.projectSystemAlignment.notice)
        h.store.selectProject(id: "orphan")
        XCTAssertEqual(h.store.projectSystemAlignment.notice, "Orphan's design system was deleted. Choose another in Projects.")
    }

    func testADeletedSystemIsReportedAsMissing() {
        h.store.selectProject(id: "orphan")
        XCTAssertEqual(h.store.projectSystemAlignment, .missing(projectName: "Orphan", systemID: "deleted-system"))
    }
}
