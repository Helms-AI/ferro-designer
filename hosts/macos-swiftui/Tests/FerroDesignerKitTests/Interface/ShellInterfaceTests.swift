import XCTest
@testable import FerroDesignerKit

/// The top bar takes a person to each of the four tabs and opens the MCP Stream.
@MainActor
final class ShellInterfaceTests: XCTestCase {
    private var h: ToolHarness!
    private var studio: HostedStudio!

    /// One tab of the top bar, and a line that only its screen shows.
    private struct Tab {
        let button: String
        let screen: StudioScreen
        let sign: String
    }

    override func setUp() async throws {
        h = try ToolHarness()
        studio = HostedStudio(store: h.store)
    }

    override func tearDown() async throws {
        studio.close()
        h.cleanUp()
        studio = nil
        h = nil
    }

    func testEachTabButtonShowsItsScreen() async throws {
        let tabs = [
            Tab(button: "Projects", screen: .projects, sign: "LINKED REPOSITORIES"),
            Tab(button: "Design System", screen: .designSystem, sign: "THEME PREVIEW"),
            Tab(button: "App Designer", screen: .appDesigner, sign: "Design System Sandbox"),
            Tab(button: "Asset Forge", screen: .assetForge, sign: "Ready to generate")
        ]
        for tab in tabs {
            XCTAssertNotEqual(h.store.screen, tab.screen, "\(tab.button) is already showing, so a press would prove nothing")

            try studio.screen.press(tab.button)

            await studio.screen.expect(tab.sign)
            XCTAssertEqual(h.store.screen, tab.screen)
            for other in tabs where other.button != tab.button {
                XCTAssertFalse(studio.screen.shows(other.sign), "\(tab.button) also shows the screen of \(other.button)")
            }
        }
    }

    func testTheStreamButtonOpensAndClosesTheMCPStream() async throws {
        XCTAssertFalse(studio.screen.shows("Watching for CLI & MCP activity"))

        try studio.screen.press("MCP Stream")
        await studio.screen.expect("Watching for CLI & MCP activity")
        XCTAssertTrue(h.store.mcpStreamButton.isOpen)

        try studio.screen.press("Hide the MCP Stream")
        await studio.screen.expectGone("Watching for CLI & MCP activity")
        XCTAssertFalse(h.store.mcpStreamButton.isOpen)
    }

    func testEveryScreenKeepsTheTopBarAndTheAssistant() async throws {
        for screen in StudioScreen.allCases {
            h.store.navigate(to: screen)
            await studio.screen.expect(screen == .assetForge ? "Describe an object to generate…" : "Ask anything…")

            let controls = studio.screen.controls()
            for button in ["Projects", "Design System", "App Designer", "Asset Forge", "MCP Stream", "Send"] {
                XCTAssertTrue(controls.contains(button), "\(screen) has no \(button) button")
            }
        }
    }
}
