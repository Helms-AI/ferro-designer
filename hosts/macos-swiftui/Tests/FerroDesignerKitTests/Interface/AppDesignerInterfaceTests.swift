import XCTest
@testable import FerroDesignerKit

/// App Designer: preview the design system in the sandbox, and run a repository's page.
@MainActor
final class AppDesignerInterfaceTests: XCTestCase {
    private var h: ToolHarness!
    private var repo: RunFixture!
    private var studio: HostedStudio!
    private let repoName = "example-org/app"

    override func setUp() async throws {
        h = try ToolHarness()
        repo = try RunFixture(["site/index.html": "<html><body><h1>Hello</h1></body></html>"])
        h.store.navigate(to: .appDesigner)
    }

    override func tearDown() async throws {
        studio?.close()
        h.store.stopAppPreview()
        h.store.stopLiveRepoPreviewSync()
        h.cleanUp()
        repo.cleanUp()
        studio = nil
        h = nil
    }

    private func host() -> ScreenSurface {
        studio = HostedStudio(store: h.store)
        return studio.screen
    }

    func testTheSandboxThemeAndDensityChoicesReachTheDesignSystem() async throws {
        let screen = host()
        await screen.expect("Design System Sandbox")
        XCTAssertFalse(h.store.designSystemPreviewLightMode)
        XCTAssertEqual(h.store.projectDesignSystem?.densityProfile, .default)

        try screen.press("Light")
        try screen.press("Compact")

        _ = await screen.wait { self.h.store.projectDesignSystem?.densityProfile == .compact }
        XCTAssertTrue(h.store.designSystemPreviewLightMode)
        XCTAssertEqual(h.store.projectDesignSystem?.densityProfile, .compact)
        XCTAssertTrue(try screen.isOn("Light"))
        XCTAssertTrue(try screen.isOn("Compact"))
    }

    func testRunOpensARepositorysPageAndStopEndsIt() async throws {
        // A project with one cloned repository opens App Designer on that repository.
        h.store.projects[0].repos = [
            LinkedRepo(fullName: repoName, platformTarget: "web-react", syncPath: "", localPath: repo.root.path)
        ]
        let screen = host()
        await screen.expect(repoName)
        await screen.expect("Opens index.html from site/")
        XCTAssertFalse(h.store.isAppPreviewActive)
        XCTAssertFalse(screen.controls().contains("Stop"))

        try screen.press("Play")

        _ = await screen.wait { self.h.store.isAppPreviewActive }
        guard case .running(let url, let pid, _) = h.store.liveRepoState else { return XCTFail("\(h.store.liveRepoState)") }
        XCTAssertEqual(url?.lastPathComponent, "index.html")
        XCTAssertNil(pid, "a static page needs no process")
        _ = await screen.wait { screen.controls().contains("Stop") }
        XCTAssertTrue(screen.controls().contains("Stop"))
        XCTAssertFalse(screen.controls().contains("Play"))

        try screen.press("Stop")

        _ = await screen.wait { !self.h.store.isAppPreviewActive }
        XCTAssertFalse(h.store.isAppPreviewActive)
        _ = await screen.wait { screen.controls().contains("Play") }
        XCTAssertTrue(screen.controls().contains("Play"))
        XCTAssertFalse(screen.controls().contains("Stop"))
    }
}
