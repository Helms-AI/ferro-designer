import XCTest
@testable import FerroDesignerKit

/// Design System: open a page from the sidebar, add a token, save the bundle, switch the preview theme.
@MainActor
final class DesignSystemInterfaceTests: XCTestCase {
    private var h: ToolHarness!
    private var studio: HostedStudio!
    private var screen: ScreenSurface { studio.screen }

    /// One entry of the sidebar, and a line that only its page shows.
    private struct Page {
        let entry: String
        let sign: String
    }

    override func setUp() async throws {
        h = try ToolHarness()
        h.store.navigate(to: .designSystem)
        studio = HostedStudio(store: h.store)
    }

    override func tearDown() async throws {
        studio.close()
        h.cleanUp()
        studio = nil
        h = nil
    }

    private func savedTokens() -> [String] {
        h.store.persistence.loadDesignSystems().first { $0.id == "ferro-core" }?.tokens.map(\.name) ?? []
    }

    func testThemeAuthoringIsPrivateUntilReviewed() async throws {
        let before = h.store.activeDesignSystem
        try screen.press("Create theme…")
        let sheet = try await studio.sheet()
        XCTAssertTrue(sheet.controls().contains("Open theme…"))
        XCTAssertFalse(try sheet.isEnabled("Review file"))
        try sheet.type("Midnight", into: "Theme name")
        try sheet.type("midnight", into: "Theme ID")
        _ = await sheet.wait { (try? sheet.isEnabled("Review file")) == true }
        try sheet.press("Review file")
        await sheet.expect("@ferro/theme-schema@1")
        await sheet.expect("@ferro/theme-style@1")
        XCTAssertTrue(sheet.controls().contains("Save both files…"))
        XCTAssertFalse(sheet.controls().contains("Submit for review"))
        XCTAssertEqual(h.store.activeDesignSystem, before)
        try sheet.press("Close")
    }

    func testAStyleValueCanBeSetRefusedAndCleared() async throws {
        try screen.press("Create theme…")
        let sheet = try await studio.sheet()
        // The system sets the medium radius through its own token.
        await sheet.expect("radius_md · 0 to 48 px · From radius.md")
        XCTAssertFalse(sheet.controls().contains("Clear Large radius"))
        try sheet.type("60", into: "Large radius")
        await sheet.expect("The style is left out. The engine says: ")
        await sheet.expect("radius_lg · 0 to 48 px · Set in this draft")
        try sheet.press("Clear Large radius")
        await sheet.expectGone("The style is left out.")
        XCTAssertFalse(sheet.controls().contains("Clear Large radius"))
        try sheet.press("Close")
    }

    func testEachSidebarEntryShowsItsPage() async throws {
        let pages = [
            Page(entry: "Colors", sign: "OKLCH Tonal Generator"),
            Page(entry: "Spacing", sign: "space.1"),
            Page(entry: "Corner radius", sign: "radius.pill")
        ]
        for page in pages {
            XCTAssertFalse(screen.shows(page.sign), "\(page.entry) is already showing, so a press would prove nothing")

            try screen.press(page.entry)

            await screen.expect(page.sign)
        }
    }

    func testAddingATokenListsItAndSavesIt() async throws {
        try screen.press("Spacing")
        await screen.expect("space.1")
        XCTAssertFalse(screen.shows("space.huge"))
        XCTAssertFalse(savedTokens().contains("space.huge"))
        XCTAssertFalse(try screen.isEnabled("Add"), "a token needs a name and a value")

        try screen.type("space.huge", into: "token.name")
        try screen.type("96px", into: "24px")
        _ = await screen.wait { (try? self.screen.isEnabled("Add")) == true }
        try screen.press("Add")

        await screen.expect("space.huge")
        await screen.expect("96px")
        XCTAssertEqual(h.store.activeDesignSystem?.tokens.first { $0.name == "space.huge" }?.value, "96px")
        XCTAssertTrue(savedTokens().contains("space.huge"), "an edit saves the bundle by itself")
    }

    func testSaveBundleWritesTheBundleAndTheFilesPageSaysSo() async throws {
        try screen.press(containing: "Files")
        await screen.expect("Files")
        XCTAssertFalse(screen.shows("Saved ferro-core.ferro-ds"))
        try FileManager.default.removeItem(at: h.store.persistence.bundleDirectoryURL(for: "ferro-core"))
        XCTAssertEqual(savedTokens(), [], "the bundle is gone from the disk")

        try screen.press("Save Bundle")

        await screen.expect("Saved ferro-core.ferro-ds")
        XCTAssertFalse(savedTokens().isEmpty, "Save Bundle wrote the bundle again")
    }

    func testThePreviewThemeChoiceSwitchesTheVariant() async throws {
        XCTAssertTrue(try screen.isOn("Dark"))
        XCTAssertEqual(h.store.designSystemPreviewVariant.label, "Dark")

        try screen.press("Light")

        _ = await screen.wait { self.h.store.designSystemPreviewVariant.label == "Light" }
        XCTAssertEqual(h.store.designSystemPreviewVariant.label, "Light")
        XCTAssertTrue(try screen.isOn("Light"))
        XCTAssertFalse(try screen.isOn("Dark"))
    }
}
