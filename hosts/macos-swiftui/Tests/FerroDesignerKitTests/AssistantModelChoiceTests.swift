import XCTest
@testable import FerroDesignerKit

/// An Asset Forge that never generates.
private struct NoForge: AssetGenerating {
    func generate(prompt: String, modelID: String, providerLabel: String, palette: ThemePalette, currentAsset: ForgeAsset?) async -> Result<ForgeAsset, ForgeGenerationError> {
        .failure(.noHarnessInstalled)
    }
}

/// Who answers a turn: the model the person chose, or the Router's pick while the menu says Auto.
@MainActor
final class AssistantModelChoiceTests: XCTestCase {
    private let efforts = ["low", "high", "xhigh"]

    /// Claude Code and Codex with two models each. The Router sends token work to Claude and 3D work to Codex.
    private func twoProviders() -> [DetectedProviderGroup] {
        [
            DetectedProviderGroup(provider: "Anthropic", harnessName: "Claude Code", authSummary: "", models: [
                DetectedModel(id: "claude-opus-5-6", label: "Claude Opus 5.6", tag: "Default", harnessId: "claude", effortValues: efforts, aliases: ["opus"]),
                DetectedModel(id: "claude-fable-5-2", label: "Claude Fable 5.2", harnessId: "claude", effortValues: efforts, aliases: ["fable"])
            ]),
            DetectedProviderGroup(provider: "OpenAI", harnessName: "Codex", authSummary: "", models: [
                DetectedModel(id: "gpt-6.3-astra", label: "GPT-6.3 Astra", tag: "Default", harnessId: "codex", effortValues: ["low", "high"], defaultEffort: "low"),
                DetectedModel(id: "gpt-6-luna", label: "GPT-6 Luna", harnessId: "codex")
            ])
        ]
    }

    private func harness(_ assistant: ScriptedAssistant = ScriptedAssistant([])) async throws -> ToolHarness {
        let h = try ToolHarness(assistantEngine: assistant, harnessDiscovery: FixedHarnessDiscovery(groups: twoProviders()))
        await h.store.refreshHarnesses()
        h.store.navigate(to: .designSystem)
        return h
    }

    private func replies(_ count: Int) -> ScriptedAssistant {
        ScriptedAssistant((0..<count).map { _ in AssistantReply(text: "Done.", modelLabel: "Test") })
    }

    private func ask(_ prompt: String, in h: ToolHarness) async throws {
        h.store.aiInput = prompt
        h.store.submitAssistantPrompt()
        for _ in 0..<500 where h.store.isAssisting { try await Task.sleep(nanoseconds: 10_000_000) }
    }

    private func model(_ id: String, in h: ToolHarness) throws -> DetectedModel {
        try XCTUnwrap(h.store.providerGroups.model(named: id))
    }

    /// The menu entries that show as chosen.
    private func chosen(in h: ToolHarness) -> [String] {
        let menu: [AssistantModelMenuEntry] = h.store.assistantModelMenu
        return menu.filter { $0.isChosen }.map { $0.id }
    }

    // MARK: What the menu lists

    func testANewInstallLetsTheRouterPick() async throws {
        let h = try await harness()
        defer { h.cleanUp() }

        XCTAssertTrue(h.store.routerPicksModel)
        XCTAssertEqual(h.store.selectedModelID, "", "no model is chosen for the person")
        XCTAssertEqual(h.store.selectedModelDisplay, "Auto")
        XCTAssertEqual(h.store.selectedModelEffortOptions, [], "no model is chosen, so there is no effort to choose")
        XCTAssertEqual(chosen(in: h), [AssistantModelMenu.autoID])
    }

    func testTheMenuListsAutoFirstThenEachProvidersModels() async throws {
        let h = try await harness()
        defer { h.cleanUp() }

        let menu: [AssistantModelMenuEntry] = h.store.assistantModelMenu
        XCTAssertEqual(menu.map { $0.id }, ["auto", "claude-opus-5-6", "claude-fable-5-2", "gpt-6.3-astra", "gpt-6-luna"])
        XCTAssertEqual(menu.map { $0.provider }, ["", "Anthropic", "Anthropic", "OpenAI", "OpenAI"])
        XCTAssertEqual(menu.first?.label, "Auto")
        XCTAssertEqual(menu.first?.detail, "Router picks")
        XCTAssertEqual(menu.dropFirst().first?.label, "Claude Opus 5.6")
        XCTAssertEqual(menu.dropFirst().first?.detail, "Default")

        h.store.chooseModelMenuEntry(id: "gpt-6-luna")
        XCTAssertEqual(chosen(in: h), ["gpt-6-luna"])
        XCTAssertEqual(h.store.selectedModelDisplay, "GPT-6 Luna")
        XCTAssertFalse(h.store.routerPicksModel)

        h.store.chooseModelMenuEntry(id: AssistantModelMenu.autoID)
        XCTAssertEqual(chosen(in: h), ["auto"])

        h.store.chooseModelMenuEntry(id: "no-such-model")
        XCTAssertTrue(h.store.routerPicksModel, "an unknown entry changes nothing")
    }

    func testWithoutAModelThereIsNoMenu() throws {
        let none: [AssistantModelMenuEntry] = []
        XCTAssertEqual(AssistantModelMenu.entries(groups: [], chosenModelID: ""), none)

        let h = try ToolHarness()
        defer { h.cleanUp() }
        XCTAssertEqual(h.store.assistantModelMenu, none)
        XCTAssertEqual(h.store.selectedModelDisplay, "No harness", "Auto is not offered when nothing can answer")
    }

    // MARK: Who answers

    func testAChosenModelAnswersAPromptTheRouterWouldSendElsewhere() async throws {
        let assistant = replies(1)
        let h = try await harness(assistant)
        defer { h.cleanUp() }
        h.store.selectModel(try model("gpt-6-luna", in: h))

        // Token work is the Router's case for Claude.
        try await ask("make the accent token warmer", in: h)

        let runs: [AssistantModelRun?] = assistant.contexts.map { $0.modelRun }
        XCTAssertEqual(runs, [AssistantModelRun(harness: .codex, modelID: "gpt-6-luna", effort: nil)])
        XCTAssertEqual(h.store.messages.last?.author, "GPT-6 Luna", "the reply names the model that answered")
    }

    func testWithAutoTheRouterPicksByTheKindOfWork() async throws {
        let assistant = replies(2)
        let h = try await harness(assistant)
        defer { h.cleanUp() }

        try await ask("make the accent token warmer", in: h)
        XCTAssertEqual(assistant.contexts.last?.modelRun, AssistantModelRun(harness: .claude, modelID: "claude-opus-5-6", effort: nil))
        XCTAssertEqual(h.store.messages.last?.author, "Claude Opus 5.6", "the reply names the model that answered")

        try await ask("sculpt a chrome torus mesh", in: h)
        XCTAssertEqual(assistant.contexts.last?.modelRun, AssistantModelRun(harness: .codex, modelID: "gpt-6.3-astra", effort: nil))
        XCTAssertEqual(h.store.messages.last?.author, "GPT-6.3 Astra")
    }

    func testAChosenModelAnswersOnceWhenAPromptNamesSeveralKindsOfWork() async throws {
        let prompt = "audit the color token and refactor the component"
        XCTAssertEqual(
            CapabilityDispatchResolver.classify(prompt: prompt, screen: .designSystem),
            [.uiDesignEye, .tokenArchitecture, .frontendCodegen]
        )

        let assistant = replies(3)
        let h = try await harness(assistant)
        defer { h.cleanUp() }
        h.store.selectModel(try model("claude-fable-5-2", in: h))
        h.store.setModelEffort("xhigh")

        try await ask(prompt, in: h)

        let runs: [AssistantModelRun?] = assistant.contexts.map { $0.modelRun }
        XCTAssertEqual(
            runs,
            [AssistantModelRun(harness: .claude, modelID: "claude-fable-5-2", effort: "xhigh")],
            "one model does not answer the same prompt three times"
        )
        XCTAssertEqual(h.store.messages.filter { !$0.isUser }.count, 1)
    }

    func testAfterAutoIsChosenNoModelIsPreferred() async throws {
        let assistant = replies(1)
        let h = try await harness(assistant)
        defer { h.cleanUp() }
        h.store.selectModel(try model("claude-fable-5-2", in: h))
        h.store.setModelEffort("xhigh")
        XCTAssertEqual(h.store.selectedModelEffortOptions, efforts)

        h.store.letRouterPickModel()

        XCTAssertEqual(h.store.selectedModelEffortOptions, [])
        XCTAssertEqual(h.store.aiEffort, "")
        XCTAssertEqual(h.store.resolvedDispatchTarget(for: .tokenArchitecture).modelID, "claude-opus-5-6", "the provider's first model, not the one chosen before")
        try await ask("make the accent token warmer", in: h)
        XCTAssertEqual(assistant.contexts.last?.modelRun, AssistantModelRun(harness: .claude, modelID: "claude-opus-5-6", effort: nil))
    }

    func testAChosenModelIsStillPreferredForOtherWorkOfItsProvider() async throws {
        let h = try await harness()
        defer { h.cleanUp() }
        h.store.selectModel(try model("claude-fable-5-2", in: h))

        XCTAssertEqual(h.store.resolvedDispatchTarget(for: .tokenArchitecture).modelID, "claude-fable-5-2")
        XCTAssertEqual(h.store.resolvedDispatchTarget(for: .model3dSpatial).modelID, "gpt-6.3-astra", "3D work stays with the Router's provider")
    }

    func testAQuestionAskedThroughTheToolGoesToTheChosenModel() async throws {
        let assistant = replies(2)
        let h = try await harness(assistant)
        defer { h.cleanUp() }
        let question: [String: ToolValue] = ["prompt": "Which token sets the accent?", "scope": "global"]

        h.store.selectModel(try model("gpt-6-luna", in: h))
        var result = await h.call(.assistantAsk, question, origin: .mcp, live: false)
        XCTAssertFalse(result.isError, "\(result.body)")
        XCTAssertEqual(assistant.contexts.last?.modelRun, AssistantModelRun(harness: .codex, modelID: "gpt-6-luna", effort: nil))

        h.store.letRouterPickModel()
        result = await h.call(.assistantAsk, question, origin: .mcp, live: false)
        XCTAssertFalse(result.isError, "\(result.body)")
        XCTAssertEqual(assistant.contexts.last?.modelRun, AssistantModelRun(harness: .claude, modelID: "claude-opus-5-6", effort: nil))
    }

    func testTheRouterScreenSaysWhenAChosenModelAnswersInstead() async throws {
        let h = try await harness()
        defer { h.cleanUp() }
        XCTAssertNil(h.store.chosenModelRoutingNote, "with Auto the routes apply to every prompt")

        h.store.selectModel(try model("gpt-6-luna", in: h))
        XCTAssertEqual(
            h.store.chosenModelRoutingNote,
            "GPT-6 Luna is chosen in the Assistant and answers every prompt. These routes still apply to other work, such as Asset Forge and Visual Critique."
        )
    }

    func testTheForgeNamesTheModelItGeneratesWith() async throws {
        let h = try ToolHarness(assetGenerator: NoForge(), harnessDiscovery: FixedHarnessDiscovery(groups: twoProviders()))
        defer { h.cleanUp() }
        await h.store.refreshHarnesses()
        XCTAssertTrue(h.store.routerPicksModel)

        let generation = h.store.performForgeAssetGeneration(prompt: "Create a 3D chrome torus", recordUndoSnapshot: false)

        XCTAssertEqual(h.store.activeForgeModelLabel, "GPT-6.3 Astra", "the model the Router picked for 3D work, not \"Auto\"")
        _ = await generation.value
    }

    // MARK: What is saved

    func testTheChoiceIsSaved() async throws {
        let h = try await harness()
        defer { h.cleanUp() }

        h.store.selectModel(try model("gpt-6.3-astra", in: h))
        XCTAssertEqual(h.store.persistence.loadSettings().selectedModelID, "gpt-6.3-astra")
        XCTAssertEqual(h.store.persistence.loadSettings().aiEffort, "low")

        h.store.letRouterPickModel()
        XCTAssertNil(h.store.persistence.loadSettings().selectedModelID, "no saved model means the Router picks")
        XCTAssertNil(h.store.persistence.loadSettings().aiEffort)
    }

    func testAModelSavedByAnEarlierVersionStaysChosen() async throws {
        let h = try await harness()
        defer { h.cleanUp() }
        try h.store.persistence.saveSettings(AppSettings(selectedModelID: "fable", aiEffort: "xhigh"))
        h.store.loadPersistedState()
        await h.store.refreshHarnesses()

        XCTAssertFalse(h.store.routerPicksModel, "the menu showed this model, so it keeps answering")
        XCTAssertEqual(h.store.selectedModelID, "claude-fable-5-2")
        XCTAssertEqual(h.store.selectedModelDisplay, "Claude Fable 5.2")
        XCTAssertEqual(h.store.aiEffort, "xhigh")
    }

    func testSettingsWithoutAModelLoadAsAuto() async throws {
        let h = try await harness()
        defer { h.cleanUp() }
        h.store.selectModel(try model("claude-fable-5-2", in: h))

        try h.store.persistence.saveSettings(AppSettings())
        h.store.loadPersistedState()

        XCTAssertTrue(h.store.routerPicksModel)
        XCTAssertEqual(h.store.aiEffort, "")
    }

    func testAChosenModelThatIsNoLongerReportedGivesWayToTheRouter() async throws {
        let h = try await harness()
        defer { h.cleanUp() }
        try h.store.persistence.saveSettings(AppSettings(selectedModelID: "claude-opus-3", aiEffort: "high"))
        h.store.loadPersistedState()
        XCTAssertFalse(h.store.routerPicksModel)

        await h.store.refreshHarnesses()

        XCTAssertTrue(h.store.routerPicksModel, "a model that is gone cannot answer, and no other model was chosen")
        XCTAssertEqual(h.store.selectedModelDisplay, "Auto")
        XCTAssertEqual(h.store.aiEffort, "")
    }

    func testAChosenModelStaysChosenWhileNoHarnessReports() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        try h.store.persistence.saveSettings(AppSettings(selectedModelID: "claude-fable-5-2", aiEffort: "high"))
        h.store.loadPersistedState()

        await h.store.refreshHarnesses()

        XCTAssertEqual(h.store.selectedModelID, "claude-fable-5-2", "one failed probe does not undo the person's choice")
        XCTAssertEqual(h.store.aiEffort, "high")
    }

    func testTheOpenAppFollowsAChoiceSavedByAnotherProcess() async throws {
        let h = try await harness()
        defer { h.cleanUp() }

        var settings = h.store.persistence.loadSettings()
        settings.selectedModelID = "gpt-6-luna"
        try h.store.persistence.saveSettings(settings)
        h.store.reloadPersistedStateFromDisk()
        XCTAssertEqual(h.store.selectedModelDisplay, "GPT-6 Luna")

        settings.selectedModelID = nil
        try h.store.persistence.saveSettings(settings)
        h.store.reloadPersistedStateFromDisk()
        XCTAssertTrue(h.store.routerPicksModel, "Auto chosen in the command line reaches the open app")
    }

    // MARK: The tools

    func testTheModelToolTakesAuto() async throws {
        let h = try await harness()
        defer { h.cleanUp() }

        var result = await h.call(.modelSelect, ["model": "fable", "effort": "high"])
        XCTAssertFalse(result.isError)
        XCTAssertFalse(h.store.routerPicksModel)
        XCTAssertEqual(result.body["model"]?.textValue, "claude-fable-5-2")
        var state = await h.call(.studioStateGet)
        XCTAssertEqual(state.body["model"]?.textValue, "claude-fable-5-2")
        XCTAssertEqual(state.body["effort"]?.textValue, "high")

        result = await h.call(.modelSelect, ["model": "auto"])
        XCTAssertFalse(result.isError)
        XCTAssertTrue(h.store.routerPicksModel)
        XCTAssertEqual(result.body["model"]?.textValue, "auto")
        XCTAssertEqual(result.body["label"]?.textValue, "Auto")
        XCTAssertEqual(result.body["effort"], ToolValue.null)
        XCTAssertNil(h.store.persistence.loadSettings().selectedModelID)
        state = await h.call(.studioStateGet)
        XCTAssertEqual(state.body["model"]?.textValue, "auto")
        XCTAssertEqual(state.body["effort"], ToolValue.null)
    }

    func testAutoTakesNoEffort() async throws {
        let h = try await harness()
        defer { h.cleanUp() }

        let rejected: [[String: ToolValue]] = [["effort": "high"], ["model": "auto", "effort": "high"]]
        for arguments in rejected {
            let result = await h.call(.modelSelect, arguments)
            XCTAssertTrue(result.isError, "\(arguments)")
            XCTAssertTrue(result.body["error"]?.textValue?.contains("choose a model") ?? false, "\(result.body)")
        }
        XCTAssertTrue(h.store.routerPicksModel, "a rejected call changes nothing")
        XCTAssertEqual(h.store.aiEffort, "")
    }

    func testWithoutAHarnessTheStateToolReportsNoModel() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }

        let state = await h.call(.studioStateGet)
        XCTAssertEqual(state.body["model"], ToolValue.null, "Auto is not reported when nothing can answer")
    }
}
