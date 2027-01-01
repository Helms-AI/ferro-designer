import XCTest
@testable import FerroDesignerKit

/// The Settings screens. The Settings menu is a real menu, so each test opens its screen through the store.
@MainActor
final class SettingsInterfaceTests: XCTestCase {
    private var h: ToolHarness!
    private var studio: HostedStudio!
    private var screen: ScreenSurface { studio.screen }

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

    private func open(_ settings: StudioScreen, showing sign: String) async {
        h.store.navigate(to: settings)
        await screen.expect(sign)
    }

    func testTheRouterChoiceChangesTheExecutionMode() async throws {
        await open(.router, showing: "Capability Router")
        XCTAssertEqual(h.store.executionMode, .autoParallel)
        XCTAssertTrue(try screen.isOn("Auto-Parallel"))

        try screen.press("Director")

        _ = await screen.wait { self.h.store.executionMode == .director }
        XCTAssertEqual(h.store.executionMode, .director)
        XCTAssertTrue(try screen.isOn("Director"))
    }

    func testTurningOnConnectorNetworkLiftsTheNoticeOnConnectors() async throws {
        let notice = "Connector Network is off, so no service can sign in."
        await open(.connectors, showing: notice)

        await open(.cliMcp, showing: "CLI / MCP & Audit")
        XCTAssertFalse(try screen.isOn("Connector Network"))
        try screen.press("Connector Network")
        _ = await screen.wait { self.h.store.policy.allowConnectorNetwork }
        XCTAssertTrue(h.store.policy.allowConnectorNetwork)
        XCTAssertFalse(h.store.policy.readOnlyDefault)
        XCTAssertTrue(try screen.isOn("Connector Network"))

        await open(.connectors, showing: "Connectors")
        await screen.expectGone(notice)
    }

    func testTheAccessModeChoiceShowsInTheAssistantDock() async throws {
        await open(.cliMcp, showing: "CLI / MCP & Audit")
        await screen.expect("Execution access: Unrestricted.")

        try screen.press("Read-Only")

        _ = await screen.wait { self.h.store.assistantConfig.accessMode == .readOnly }
        XCTAssertEqual(h.store.assistantConfig.accessMode, .readOnly)
        await screen.expect("Execution access: Read-Only.")
        await screen.expectGone("Execution access: Unrestricted.")
    }

    func testSyncingTheLocalVaultSavesTheBundleAndSaysSo() async throws {
        await open(.storage, showing: "Storage Providers")
        XCTAssertFalse(screen.shows("Saved ferro-core.ferro-ds"))
        XCTAssertFalse(try screen.isEnabled("Sync", after: "iCloud Drive"), "a provider that is not connected cannot sync")

        try screen.press("Sync", after: "Local Vault")

        await screen.expect("Saved ferro-core.ferro-ds")
        XCTAssertTrue(h.store.deadLetterQueue.isEmpty, "a sync that worked queues no retry")
    }
}
