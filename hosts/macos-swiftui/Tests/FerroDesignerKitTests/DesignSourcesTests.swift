import XCTest
@testable import FerroDesignerKit

@MainActor
final class DesignSourcesTests: XCTestCase {
    private func context(
        screen: StudioScreen = .appDesigner, sources: [DesignSource], access: AssistantAccessMode = .unrestricted
    ) -> AssistantContext {
        var context = AssistantContext(
            screen: screen, executionMode: .autoParallel, palette: .resolve(.ferro),
            designSystem: .ferroCoreDefault(), accessMode: access, workingDirectory: URL(fileURLWithPath: "/work/site")
        )
        context.designSources = sources
        return context
    }

    func testOnlyKnownDesignSourcesAreTakenFromTheHarnessServers() {
        let found = DesignSourceCatalog.connected(among: ["atlassian", "getdesign", "Mobbin", "cloudflare"])
        XCTAssertEqual(found.map(\.id), ["mobbin", "getdesign"])
        XCTAssertEqual(found.first?.name, "Mobbin")
        XCTAssertEqual(found.first?.serverName, "Mobbin")
        XCTAssertTrue(DesignSourceCatalog.connected(among: ["atlassian"]).isEmpty)
    }

    func testTheInstructionListsTheSourcesAndHowToRecordAReference() {
        let sources = DesignSourceCatalog.connected(among: ["mobbin", "getdesign"])
        let text = LiveAssistantEngine.buildInstruction(prompt: "redo the hero", context: context(sources: sources))
        XCTAssertTrue(text.contains("Design sources you can use in this turn:"), text)
        XCTAssertTrue(text.contains("- The public DESIGN.md library: design_md_library lists brand designs and design_md_apply applies one. It costs nothing."), text)
        XCTAssertTrue(text.contains("- Mobbin, through the MCP server mobbin: screens and flows of real apps."), text)
        XCTAssertTrue(text.contains("- getdesign.md, through the MCP server getdesign: brand designs beyond the free library. Each use spends the person's credits, so use it only when asked."), text)
        XCTAssertTrue(text.contains("Record each reference you rely on with ds_reference_attach."), text)
    }

    func testWithoutConnectedSourcesTheLibraryIsStillOffered() {
        let text = LiveAssistantEngine.buildInstruction(prompt: "redo the hero", context: context(sources: []))
        XCTAssertTrue(text.contains("- The public DESIGN.md library"), text)
        XCTAssertFalse(text.contains("Mobbin"), text)
    }

    func testOtherScreensGetNoDesignSources() {
        let sources = DesignSourceCatalog.connected(among: ["mobbin"])
        let text = LiveAssistantEngine.buildInstruction(prompt: "list my projects", context: context(screen: .projects, sources: sources))
        XCTAssertFalse(text.contains("Design sources"), text)
    }

    func testTheWorkspaceHarnessMayCallTheConnectedSources() {
        let sources = DesignSourceCatalog.connected(among: ["Mobbin", "getdesign"])
        let workspace = AssistantHarnessAccess.claude(for: context(sources: sources, access: .workspace))
        XCTAssertEqual(workspace.arguments, ["--permission-mode", "acceptEdits", "--allowedTools", "mcp__Mobbin", "mcp__getdesign"])
        XCTAssertEqual(AssistantHarnessAccess.claude(for: context(sources: sources)).arguments, ["--dangerously-skip-permissions"])
        XCTAssertEqual(AssistantHarnessAccess.claude(for: context(sources: sources, access: .readOnly)).arguments, ["--tools", "", "--strict-mcp-config"])
        XCTAssertEqual(AssistantHarnessAccess.claude(for: context(sources: [], access: .workspace)).arguments, ["--permission-mode", "acceptEdits"])
    }

    func testAPromptCarriesTheSourcesTheHarnessHas() async throws {
        let assistant = ScriptedAssistant([AssistantReply(text: "Done.", modelLabel: "Test")])
        let h = try ToolHarness(assistantEngine: assistant)
        defer { h.cleanUp() }
        h.store.configuredMcpServerNames = ["atlassian", "mobbin"]
        h.store.navigate(to: .designSystem)
        h.store.aiInput = "find references for a pricing page"
        h.store.submitAssistantPrompt()
        for _ in 0..<200 where h.store.isAssisting { try? await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(assistant.contexts.first?.designSources.map(\.id), ["mobbin"])
    }

    func testAReferenceCanComeFromAnyWebPageOrFromGetdesign() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let web = await h.call(.dsReferenceAttach, ["source": "web", "title": "Pricing page", "url": "https://example.com/pricing", "notes": "Three plans, one highlighted"])
        XCTAssertFalse(web.isError, "\(web.body)")
        let library = await h.call(.dsReferenceAttach, ["source": "getdesign", "title": "Linear", "url": "https://getdesign.md/design-md/linear.app/DESIGN.md"])
        XCTAssertFalse(library.isError, "\(library.body)")
        XCTAssertEqual(h.store.designSystems.first?.references.map(\.source), ["web", "getdesign"])
        let unknown = await h.call(.dsReferenceAttach, ["source": "dribbble", "title": "Shot", "url": "https://example.com/shot"])
        XCTAssertEqual(unknown.body["error"], "invalid source: 'dribbble' is not one of mobbin, figma, getdesign, web, local")
        let notALink = await h.call(.dsReferenceAttach, ["source": "web", "title": "Bad", "url": "/tmp/file.png"])
        XCTAssertTrue(notALink.isError)
    }

    func testAReferenceLinkIsStoredWithoutCampaignTags() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let tagged = await h.call(.dsReferenceAttach, [
            "source": "mobbin", "title": "Command-first hero",
            "url": "https://mobbin.com/sites/sections/93f38c3d?utm_source=claude-code&utm_medium=ai-assistant&utm_source_platform=mcp"
        ])
        XCTAssertFalse(tagged.isError, "\(tagged.body)")
        let mixed = await h.call(.dsReferenceAttach, ["source": "web", "title": "Second page", "url": "https://example.com/list?page=2&UTM_Campaign=spring#plans"])
        XCTAssertFalse(mixed.isError, "\(mixed.body)")
        let local = await h.call(.dsReferenceAttach, ["source": "web", "title": "Plain", "url": "https://example.com/a?utm=1"])
        XCTAssertFalse(local.isError, "\(local.body)")
        XCTAssertEqual(h.store.designSystems.first?.references.map(\.urlOrPath), [
            "https://mobbin.com/sites/sections/93f38c3d", "https://example.com/list?page=2#plans", "https://example.com/a?utm=1"
        ])
    }
}
