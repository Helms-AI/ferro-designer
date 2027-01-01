import XCTest
@testable import FerroDesignerKit

/// The Assistant dock: send a prompt, read the reply, apply and undo a proposal.
@MainActor
final class AssistantInterfaceTests: XCTestCase {
    private var h: ToolHarness!
    private var studio: HostedStudio!
    private var screen: ScreenSurface { studio.screen }

    override func tearDown() async throws {
        studio?.close()
        h?.cleanUp()
        studio = nil
        h = nil
    }

    /// Hosts the Projects screen with an Assistant that gives these replies in turn. No model runs.
    private func host(replies: [AssistantReply]) throws -> ScriptedAssistant {
        let assistant = ScriptedAssistant(replies)
        h = try ToolHarness(assistantEngine: assistant)
        h.store.navigate(to: .projects)
        studio = HostedStudio(store: h.store)
        return assistant
    }

    private func accent() -> String? {
        h.store.activeDesignSystem?.tokens.first { $0.name == "color.accent" }?.value
    }

    func testAPromptShowsTheQuestionAndTheReply() async throws {
        let assistant = try host(replies: [AssistantReply(text: "Nothing is linked yet.", modelLabel: "Test")])
        XCTAssertFalse(screen.shows("Nothing is linked yet."))

        try screen.type("What is linked?", into: "Prompt input")
        try screen.press("Send")

        await screen.expect("Nothing is linked yet.")
        await screen.expect("What is linked?")
        XCTAssertEqual(assistant.contexts.count, 1, "one prompt reaches the Assistant once")
        XCTAssertEqual(h.store.messages.map(\.isUser), [true, false])
        XCTAssertEqual(h.store.aiInput, "")
    }

    func testAProposalChangesTheDesignSystemOnlyOnApplyAndUndoTakesItBack() async throws {
        let proposal = DesignProposal(
            id: "warmer", title: "Warmer accent", detail: "Moves the accent to orange.",
            actions: [.updateToken(name: "color.accent", darkValue: "#ff7a00", lightValue: "#c25e00")]
        )
        _ = try host(replies: [AssistantReply(text: "Here is a plan.", modelLabel: "Test", proposal: proposal)])
        // Unrestricted access applies a proposal by itself. Workspace access waits for the person.
        h.store.assistantConfig.accessMode = .workspace
        let original = accent()
        XCTAssertNotEqual(original, "#ff7a00")

        try screen.type("Make the accent warmer", into: "Prompt input")
        try screen.press("Send")

        await screen.expect("Warmer accent")
        XCTAssertEqual(accent(), original, "a proposal changes nothing until it is applied")

        try screen.press("Apply")

        _ = await screen.wait { self.accent() == "#ff7a00" }
        XCTAssertEqual(accent(), "#ff7a00")
        _ = await screen.wait { self.screen.controls().contains("Undo") }
        XCTAssertFalse(screen.controls().contains("Apply"))

        try screen.press("Undo")

        _ = await screen.wait { self.accent() == original }
        XCTAssertEqual(accent(), original)
    }
}
