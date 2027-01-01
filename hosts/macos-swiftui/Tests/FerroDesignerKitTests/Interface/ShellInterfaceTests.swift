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

    // MARK: - Reading order

    /// Something VoiceOver comes to on its way through the window.
    private enum Stop: CustomStringConvertible {
        /// A group with this name: VoiceOver says the name, then reads what the group holds.
        case region(String)
        /// The first line with these words.
        case line(String)
        /// The button with this label.
        case button(String)

        var description: String {
            switch self {
            case .region(let name): "the region \(name)"
            case .line(let words): "the line \"\(words)\""
            case .button(let label): "the button \(label)"
            }
        }

        func isAt(_ element: ScreenElement) -> Bool {
            switch self {
            case .region(let name): Self.regionRoles.contains(element.role) && element.label == name
            case .line(let words): !Self.regionRoles.contains(element.role) && element.words.contains(words)
            case .button(let label): element.role == "AXButton" && element.label == label
            }
        }

        /// A page that is one scrolling area takes the region's name itself.
        private static let regionRoles: Set<String> = ["AXGroup", "AXScrollArea"]
    }

    /// The first stop that VoiceOver does not come to after the stop before it. Nil when it comes
    /// to every stop, in this order. Each stop is looked for behind the one before it, so a page
    /// with a `Send` button of its own does not stand in for the Assistant's.
    private func firstStopNotRead(of stops: [Stop]) -> Int? {
        let read = studio.screen.elements()
        var next = read.startIndex
        for (number, stop) in stops.enumerated() {
            guard let place = read[next...].firstIndex(where: stop.isAt) else { return number }
            next = place + 1
        }
        return nil
    }

    /// Fails unless VoiceOver comes to every stop, in this order.
    private func assertRead(_ stops: [Stop], on page: String, file: StaticString = #filePath, line: UInt = #line) async {
        _ = await studio.screen.wait { self.firstStopNotRead(of: stops) == nil }
        guard let lost = firstStopNotRead(of: stops) else { return }
        let before = lost > 0 ? " after \(stops[lost - 1])" : ""
        let named = studio.screen.elements().filter { element in
            if case .region(let name) = stops[lost] { return element.label == name }
            return false
        }
        XCTFail(
            "\(page): VoiceOver does not come to \(stops[lost])\(before). With that name: \(named.map(\.role))", file: file, line: line
        )
    }

    private static let assistant: [Stop] = [.region("Assistant"), .button("Send")]

    /// The Asset Forge page shows its bars only under a 3D asset.
    private func showA3DAsset() {
        h.store.currentForgeAsset = ForgeAsset(
            prompt: "a slab", title: "Slab", summary: "A slab", providerLabel: "Test", kind: .scene3d,
            scene3d: ForgeSceneSpec(autoRotate: false, parts: [
                ForgeScenePart(name: "slab", shape: .box, width: 2.0, height: 0.5, length: 1.0, colorHex: "#d01010")
            ])
        )
    }

    /// The four tabs, each with a line that only its screen shows.
    private static let pages: [(screen: StudioScreen, sign: String)] = [
        (.projects, "LINKED REPOSITORIES"), (.designSystem, "THEME PREVIEW"),
        (.appDesigner, "Design System Sandbox"), (.assetForge, "Turntable")
    ]

    /// VoiceOver goes through a window by the place of its lines. The page and the Assistant stand
    /// side by side, so each is a region of its own: else a row of the page is read, then the row of
    /// the Assistant at the same height.
    func testThePageAndTheAssistantAreRegionsReadOneAfterTheOther() async throws {
        showA3DAsset()
        for edge in [AssistantDockEdge.right, .left, .bottom] {
            studio.close()
            h.store.workspaceLayout.assistantDockEdge = edge
            studio = HostedStudio(store: h.store, width: 820, height: 760)
            for page in Self.pages {
                h.store.navigate(to: page.screen)
                await studio.screen.expect(page.sign)
                let ofThePage: [Stop] = [.region(page.screen.title), .line(page.sign)]

                // An Assistant at the left is read before the page.
                await assertRead(
                    edge == .left ? Self.assistant + ofThePage : ofThePage + Self.assistant,
                    on: "\(page.screen.title) with the Assistant at the \(edge)"
                )
            }
        }
    }

    func testTheMCPStreamIsARegionReadBetweenThePageAndTheAssistant() async throws {
        showA3DAsset()
        studio.close()
        h.store.workspaceLayout.assistantDockEdge = .right
        studio = HostedStudio(store: h.store)
        for page in Self.pages {
            h.store.navigate(to: page.screen)
            await studio.screen.expect(page.sign)
            // A change of page can close the drawer.
            if !h.store.mcpStreamButton.isOpen { try studio.screen.press("MCP Stream") }
            await studio.screen.expect("Watching for CLI & MCP activity")

            await assertRead(
                [.region(page.screen.title), .line(page.sign), .region("MCP Stream"), .line("Watching for CLI & MCP activity")]
                    + Self.assistant,
                on: page.screen.title
            )
        }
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
