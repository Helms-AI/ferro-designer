import XCTest
@testable import FerroDesignerKit

@MainActor
final class ToolFoundationTests: XCTestCase {
    private func reply(_ text: String, _ calls: [AssistantToolCall] = []) -> AssistantReply {
        AssistantReply(text: text, modelLabel: "Test", toolCalls: calls)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(condition(), "timed out")
    }

    func testParsesToolCallsWithoutReplyText() {
        let parsed = LiveAssistantEngine.parseReply(raw: #"{"tool_calls":[{"name":"ds_get","arguments":{"system":"x","n":2}}]}"#, modelLabel: "m")
        XCTAssertEqual(parsed.toolCalls.first?.name, "ds_get")
        XCTAssertEqual(parsed.toolCalls.first?.arguments.text("n"), "2")
    }

    func testAssistantSeesToolResultsBeforeItAnswers() async throws {
        let engine = ScriptedAssistant([
            reply("Looking", [AssistantToolCall(name: "ds_get"), AssistantToolCall(name: "made_up")]),
            reply("Done")
        ])
        let h = try ToolHarness(assistantEngine: engine)
        defer { h.cleanUp() }
        h.store.screen = .designSystem
        h.store.aiInput = "Describe the token palette"
        h.store.submitAssistantPrompt()
        try await waitUntil { !h.store.isAssisting }

        XCTAssertEqual(h.store.messages.last?.text, "Done")
        let first = try XCTUnwrap(engine.contexts.first)
        XCTAssertTrue(first.toolCatalog.contains("ds_get"))
        XCTAssertTrue(LiveAssistantEngine.buildInstruction(prompt: "x", context: first).contains("tool_calls"))
        let exchanges = try XCTUnwrap(engine.contexts.last).toolExchanges
        XCTAssertEqual(exchanges.map(\.isError), [false, true])
        XCTAssertTrue(exchanges[0].result.contains("ferro-core"))
        XCTAssertEqual(h.store.mcpTrafficStore.loadRecent(limit: 5).first?.clientName, "Ferro Assistant")
    }

    func testChangeWaitsForApprovalAndDeclineLeavesStateAlone() async throws {
        for approve in [true, false] {
            let call = AssistantToolCall(name: "studio_set_palette", arguments: StudioToolArguments(["palette": "obsidian"]))
            let engine = ScriptedAssistant([reply("Switching", [call]), reply("Finished")])
            let h = try ToolHarness(assistantEngine: engine)
            defer { h.cleanUp() }
            h.store.assistantConfig.accessMode = .workspace
            h.store.screen = .designSystem
            h.store.aiInput = "Use the obsidian palette"
            h.store.submitAssistantPrompt()
            try await waitUntil { h.store.pendingToolApproval != nil }
            XCTAssertEqual(h.store.paletteID, .ferro)
            h.store.resolveToolApproval(approved: approve)
            try await waitUntil { !h.store.isAssisting }
            XCTAssertEqual(h.store.paletteID, approve ? .obsidian : .ferro)
            XCTAssertEqual(engine.contexts.last?.toolExchanges.first?.isError, !approve)
        }
    }

    func testCancelWhileWaitingForApprovalReleasesTheRequest() async throws {
        let call = AssistantToolCall(name: "studio_set_palette", arguments: StudioToolArguments(["palette": "obsidian"]))
        let h = try ToolHarness(assistantEngine: ScriptedAssistant([reply("Switching", [call])]))
        defer { h.cleanUp() }
        h.store.assistantConfig.accessMode = .workspace
        h.store.screen = .designSystem
        h.store.aiInput = "Use the obsidian palette"
        h.store.submitAssistantPrompt()
        try await waitUntil { h.store.pendingToolApproval != nil }
        h.store.cancelAssistant()
        XCTAssertNil(h.store.pendingToolApproval)
        XCTAssertFalse(h.store.isAssisting)
        XCTAssertEqual(h.store.paletteID, .ferro)
    }

    func testReadOnlyAndPauseBlockWritesByCaller() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        h.store.assistantConfig.accessMode = .readOnly
        h.store.persistSettings()
        var res = await h.call(.studioSetPalette, ["palette": "obsidian"])
        XCTAssertEqual(res.body["policy_denied"], true)
        h.store.assistantConfig.accessMode = .workspace
        h.store.policy.pauseExternalMcpWrites = true
        h.store.persistSettings()
        res = await h.call(.studioSetPalette, ["palette": "obsidian"], origin: .mcp)
        XCTAssertEqual(res.body["policy_denied"], true)
        res = await h.call(.studioSetPalette, ["palette": "obsidian"])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.paletteID, .obsidian)
    }

    func testBridgeReachesTheRunningStoreAndFallsBackWhenClosed() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        h.store.startToolBridge()
        let arguments = StudioToolArguments(["palette": "cobalt", "data_dir": .string(h.root.path)])
        let live = await StudioToolRouter.execute(
            .studioSetPalette, arguments: arguments, origin: .mcp, clientName: "t", allowances: .init(),
            bridge: h.store.coreBridge, headless: IsolatedHeadlessStudio()
        )
        XCTAssertFalse(live.isError, live.json)
        XCTAssertEqual(h.store.paletteID, .cobalt, "the open app must change without waiting for its file watcher")

        h.store.stopToolBridge()
        let request = StudioBridgeRequest(tool: .dsGet, arguments: .init(), origin: .mcp, clientName: "t", allowances: .init())
        XCTAssertNil(StudioBridgeClient.send(request, rootURL: h.root))
        let headless = await StudioToolRouter.execute(
            .dsGet, arguments: StudioToolArguments(["data_dir": .string(h.root.path)]), origin: .mcp, clientName: "t", allowances: .init(),
            bridge: h.store.coreBridge, headless: IsolatedHeadlessStudio()
        )
        XCTAssertFalse(headless.isError, headless.json)
    }

    func testReloadPicksUpSettingsChangedOnDisk() throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        var settings = h.store.persistence.loadSettings()
        settings.activeScreen = .appDesigner
        settings.executionMode = .director
        settings.activePreviewTarget = "Web · React"
        settings.selectedModelID = "model-x"
        settings.designSystemLightModeByID = ["ferro-core": true]
        try h.store.persistence.saveSettings(settings)
        h.store.reloadPersistedStateFromDisk()
        XCTAssertEqual(h.store.screen, .appDesigner)
        XCTAssertEqual(h.store.executionMode, .director)
        XCTAssertEqual(h.store.activePreviewTarget, "Web · React")
        XCTAssertEqual(h.store.selectedModelID, "model-x")
        XCTAssertTrue(h.store.designSystemPreviewLightMode)
    }

    func testForgePromptIntentAndSectionTitles() throws {
        XCTAssertEqual(ForgePromptIntent.classify("A chrome teapot with soft light"), .generate)
        XCTAssertEqual(ForgePromptIntent.classify("Promote this to the system"), .assist)
        XCTAssertEqual(ForgePromptIntent.classify("Is this accessible?"), .assist)
        let h = try ToolHarness()
        defer { h.cleanUp() }
        XCTAssertEqual(h.store.designSystemSectionTitle(for: 13), "Guardrails & A11y")
        XCTAssertEqual(h.store.designSystemSectionTitle(for: 3), "Spacing")
        XCTAssertEqual(h.store.designSystemSectionTitle(for: 7), "Motion")
    }

    func testMcpSchemasAreValidAndNested() throws {
        let definitions = StudioCapabilityCatalog.mcpToolDefinitions()
        XCTAssertTrue(JSONSerialization.isValidJSONObject(definitions))
        for definition in definitions {
            let schema = try XCTUnwrap(definition["inputSchema"] as? [String: Any])
            let properties = try XCTUnwrap(schema["properties"] as? [String: [String: Any]])
            for name in try XCTUnwrap(schema["required"] as? [String]) { XCTAssertNotNil(properties[name]) }
            for property in properties.values where property["type"] as? String == "array" {
                XCTAssertNotNil(property["items"] as? [String: String])
            }
        }
    }

    func testStagedPatchesSurviveReloadAndDismissalIsSaved() throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let patch = StagedRepoPatch(proposalID: "p", repoFullName: "o/r", relativePath: "a.css", summary: "s", patchContent: "diff")
        h.store.stagedRepoPatches.append(patch)
        h.store.reloadPersistedStateFromDisk()
        XCTAssertEqual(h.store.stagedRepoPatches, [patch])
        h.store.stagedRepoPatches.removeAll()
        XCTAssertEqual(h.store.persistence.loadStagedPatches(), [])
    }

    func testUndoReversesOnlyTheLastToolCall() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        h.store.screen = .assetForge
        await h.call(.studioNavigate, ["screen": "designSystem"])
        await h.call(.studioSetPalette, ["palette": "obsidian"])
        XCTAssertEqual(h.store.paletteID, .obsidian)
        await h.call(.studioUndo)
        XCTAssertEqual(h.store.paletteID, .ferro)
        XCTAssertEqual(h.store.screen, .designSystem)
    }

    func testCommandLineValuesMayStartWithDashes() throws {
        let css = try XCTUnwrap(StudioCapabilityCatalog.descriptor(for: .appCssOverride))
        var parsed = StudioToolArguments(commandLine: ["--variable", "--color-accent", "--value", "#fff"], descriptor: css)
        XCTAssertEqual(parsed.flattened, ["variable": "--color-accent", "value": "#fff"])
        parsed = StudioToolArguments(commandLine: ["--variable=--a=b", "--value", "--data-dir", "/x", "--json"], descriptor: css)
        XCTAssertEqual(parsed.flattened, ["variable": "--a=b", "value": "true", "data_dir": "/x", "json": "true"])
    }
}
