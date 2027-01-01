import XCTest
@testable import FerroDesignerKit

/// Projects: link a repository, then review and open its design sync.
@MainActor
final class ProjectsInterfaceTests: XCTestCase {
    private var github = FakeGitHub()
    private var h: ToolHarness!
    private var studio: HostedStudio!

    override func setUp() async throws {
        github = FakeGitHub()
        h = try ToolHarness(githubService: github)
        h.store.navigate(to: .projects)
    }

    override func tearDown() async throws {
        studio?.close()
        h.store.stopWorkspaceWatcher()
        h.cleanUp()
        studio = nil
        h = nil
    }

    /// Hosts the screens. A test calls it once its project is set up.
    private func host() -> ScreenSurface {
        studio = HostedStudio(store: h.store)
        return studio.screen
    }

    // MARK: - A new project

    func testCreatingTheFirstProjectFromTheSheetOpensIt() async throws {
        try h.store.persistence.saveProjects([])
        h.store.loadPersistedState()
        XCTAssertNil(h.store.activeProject)
        let screen = host()
        XCTAssertFalse(screen.controls().contains("Link Repo…"), "without a project there is nothing to link to")

        try screen.press("New Project")
        let sheet = try await studio.sheet()
        await sheet.expect("Project Name")
        XCTAssertFalse(try sheet.isEnabled("Create Project"), "a project needs a name")
        try sheet.type("Commerce App", into: "e.g. Commerce App")
        _ = await sheet.wait { (try? sheet.isEnabled("Create Project")) == true }
        try sheet.press("Create Project")

        _ = await screen.wait { self.h.store.activeProject != nil }
        XCTAssertEqual(h.store.activeProject?.name, "Commerce App")
        XCTAssertEqual(h.store.activeProject?.designSystemId, "ferro-core", "a new project takes the design system that is open")
        await screen.expect("Commerce App")
        await screen.expect("0 linked repositories")
        XCTAssertTrue(screen.controls().contains("Link Repo…"))
    }

    // MARK: - Linking

    func testLinkingARepositoryFromTheSheetAddsItsRow() async throws {
        let screen = host()
        await screen.expect("No repositories linked yet.")
        try screen.press("Refresh GitHub")
        _ = await screen.wait { !self.h.store.availableRepos.isEmpty }

        try screen.press("Link Repo…")
        let sheet = try await studio.sheet()
        await sheet.expect("acme/web")
        XCTAssertFalse(try sheet.isEnabled("Link Repo"), "nothing is chosen yet")

        try sheet.type("design", into: "Filter repositories…")
        await sheet.expectGone("acme/web")
        try sheet.press(containing: "acme/design-tokens")
        try sheet.press("Link Repo")

        _ = await screen.wait { !self.h.store.showLinkRepoSheet }
        XCTAssertFalse(h.store.showLinkRepoSheet, "the sheet stays open after linking")
        await screen.expect("1 linked repository")
        await screen.expect("acme/design-tokens")
        XCTAssertEqual(h.store.activeProject?.repos.map(\.fullName), ["acme/design-tokens"])
        XCTAssertEqual(github.cloned, [], "a link without \"Clone locally\" clones nothing")
    }

    func testCancelClosesTheLinkSheetAndLinksNothing() async throws {
        let screen = host()
        try screen.press("Link Repo…")
        let sheet = try await studio.sheet()
        await sheet.expect("Link GitHub Repository")
        XCTAssertTrue(h.store.showLinkRepoSheet)

        try sheet.press("Cancel")

        _ = await screen.wait { !self.h.store.showLinkRepoSheet }
        XCTAssertFalse(h.store.showLinkRepoSheet)
        XCTAssertEqual(h.store.activeProject?.repos.count, 0)
    }

    // MARK: - Sync

    /// Links "acme/site" to a checkout whose token file is one value behind the design system.
    private func linkACheckoutThatIsOneValueBehind() throws {
        let system = try XCTUnwrap(h.store.designSystems.first { $0.id == "ferro-core" })
        let values = system.cssTokenValues(lightMode: false)
        let behind = try XCTUnwrap(values.first { $0.name.hasPrefix("--space-") }).name
        let css = ([":root {"] + values.map { "    \($0.name): \($0.name == behind ? "77px" : $0.value);" } + ["}", ""])
            .joined(separator: "\n")
        let checkout = h.root.appendingPathComponent("checkouts/site", isDirectory: true)
        try FileManager.default.createDirectory(at: checkout, withIntermediateDirectories: true)
        try Data(css.utf8).write(to: checkout.appendingPathComponent("tokens.css"))
        try h.store.persistence.saveProjects([
            GitHubProject(id: "demo", name: "Demo", designSystemId: "ferro-core", repos: [
                LinkedRepo(fullName: "acme/site", platformTarget: "web-react", syncPath: "tokens.css", localPath: checkout.path)
            ])
        ])
        h.store.loadPersistedState()
        h.store.selectProject(id: "demo")
    }

    func testTheSyncReviewOpensAPullRequestForARepositoryThatIsBehind() async throws {
        try linkACheckoutThatIsOneValueBehind()
        h.store.setPolicyFlag(storageSync: true)
        let screen = host()
        await screen.expect("1 linked repository")

        try screen.press("Sync Design to Repos…")
        let sheet = try await studio.sheet()
        await sheet.expect("Review Sync")
        await sheet.expect("acme/site")
        XCTAssertEqual(github.synced, [], "the review alone opens nothing")

        try sheet.press("Open Sync PR")

        await sheet.expect("PR #42 opened")
        XCTAssertEqual(github.synced, ["acme/site:ferro-core"])
    }

    func testAReadOnlyPolicyKeepsTheSyncReviewFromOpeningAPullRequest() async throws {
        try linkACheckoutThatIsOneValueBehind()
        let screen = host()

        try screen.press("Sync Design to Repos…")
        let sheet = try await studio.sheet()
        await sheet.expect("Read-only policy is active.")
        XCTAssertFalse(try sheet.isEnabled("Open Sync PR"))

        try sheet.press("Open Sync PR")

        _ = await sheet.wait(timeout: .milliseconds(300)) { !self.github.synced.isEmpty }
        XCTAssertEqual(github.synced, [])
        XCTAssertFalse(sheet.shows("PR #42 opened"))
    }
}
