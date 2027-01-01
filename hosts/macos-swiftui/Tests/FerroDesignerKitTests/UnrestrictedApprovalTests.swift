import XCTest
@testable import FerroDesignerKit

/// Unrestricted mode runs edits without asking. A pull request, a sync or a deletion still
/// waits for the person, as in every other mode.
final class UnrestrictedApprovalTests: XCTestCase {
    private let target = ResolvedDispatchTarget(
        specialty: .uiDesignEye, route: nil, providerId: "test", model: nil,
        modelID: "test-model", modelLabel: "Test", usedFallback: false
    )

    private let context = AssistantContext(
        screen: .designSystem, executionMode: .autoParallel, palette: .resolve(.ferro), accessMode: .unrestricted
    )

    private let paletteCall = AssistantToolCall(name: "studio_set_palette", arguments: StudioToolArguments(["palette": .string("obsidian")]))
    private let deleteCall = AssistantToolCall(name: "ds_token_delete", arguments: StudioToolArguments(["token": .string("color.accent")]))

    @MainActor
    private func harness(calls: [AssistantToolCall]) throws -> (ToolHarness, ScriptedAssistant) {
        let engine = ScriptedAssistant([
            AssistantReply(text: "Working", modelLabel: "T", toolCalls: calls),
            AssistantReply(text: "Done.", modelLabel: "T")
        ])
        let harness = try ToolHarness(assistantEngine: engine)
        harness.store.assistantConfig.accessMode = .unrestricted
        return (harness, engine)
    }

    @MainActor
    private func hasAccentToken(_ harness: ToolHarness) -> Bool {
        harness.store.activeDesignSystem?.tokens.contains { $0.name == "color.accent" } ?? false
    }

    /// Waits until the app asks the person. It gives up after two seconds, so a question that
    /// never comes fails the test instead of hanging it.
    @MainActor
    private func waitForQuestion(_ harness: ToolHarness) async -> Bool {
        for _ in 0..<2000 where harness.store.pendingToolApproval == nil {
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return harness.store.pendingToolApproval != nil
    }

    // MARK: - What asks

    @MainActor
    func testTheStepsThatAskAreTheOnesThatNeedAConfirmationOrSendDataOut() throws {
        let (h, _) = try harness(calls: [])
        defer { h.cleanUp() }
        let dispatcher = StudioToolDispatcher(store: h.store, isLiveApp: true)

        let asks: [StudioCapabilityID] = [
            .projectSyncDesign, .projectSyncComponents, .repoPatchOpenPR, .repoPatchApply, .githubRepoCreate,
            .githubAccountSwitch, .releaseCut, .projectDelete, .repoUnlink, .dsTokenDelete, .dsTypeStyleDelete,
            .dsComponentDelete, .assistantThreadDelete, .connectorDisconnect, .connectorRemoveCustom,
            .storageSync, .storageDlqRetry
        ]
        for id in asks {
            XCTAssertTrue(dispatcher.needsApproval(id), "\(id.rawValue) must ask in Unrestricted mode")
        }

        let runs: [StudioCapabilityID] = [.dsUpdateToken, .dsUpsertComponent, .studioSetPalette, .appComponentPlace, .dsList, .projectComponentSource]
        for id in runs {
            XCTAssertFalse(dispatcher.needsApproval(id), "\(id.rawValue) must run without asking in Unrestricted mode")
        }
    }

    @MainActor
    func testNoOtherToolNeedsAConfirmationUnnoticed() {
        // A new tool that needs a confirmation asks in Unrestricted mode too. This list is the
        // reminder to say so in docs/AI_AND_MCP.md.
        let confirmed = Set(StudioCapabilityCatalog.allDescriptors.filter(\.requiresConfirmation).map(\.id))
        XCTAssertEqual(confirmed, [
            .projectSyncDesign, .projectSyncComponents, .repoPatchOpenPR, .repoPatchApply, .githubRepoCreate,
            .githubAccountSwitch, .releaseCut, .projectDelete, .repoUnlink, .dsTokenDelete, .dsTypeStyleDelete,
            .dsComponentDelete, .assistantThreadDelete, .connectorDisconnect, .connectorRemoveCustom
        ])
    }

    // MARK: - The turn

    @MainActor
    func testADeletionWaitsForThePersonAndAnEditDoesNot() async throws {
        let (h, engine) = try harness(calls: [paletteCall, deleteCall])
        defer { h.cleanUp() }
        XCTAssertTrue(hasAccentToken(h))

        let turn = Task { await h.store.respondUsingTools(engine: engine, prompt: "Tidy up", target: target, context: context) }
        guard await waitForQuestion(h) else {
            _ = await turn.value
            return XCTFail("the app did not ask before the deletion")
        }

        // Only the deletion is put to the person. Nothing has run yet.
        XCTAssertEqual(h.store.pendingToolApproval?.calls, [deleteCall])
        XCTAssertTrue(hasAccentToken(h))

        h.store.resolveToolApproval(approved: true)
        guard case .success(let reply) = await turn.value else { return XCTFail("the turn failed") }
        XCTAssertEqual(reply.toolTraces.map(\.status), ["succeeded", "succeeded"])
        XCTAssertEqual(h.store.paletteID, .obsidian)
        XCTAssertFalse(hasAccentToken(h))
    }

    @MainActor
    func testADeclinedDeletionDoesNotRunAndTheEditStillDoes() async throws {
        let (h, engine) = try harness(calls: [paletteCall, deleteCall])
        defer { h.cleanUp() }

        let turn = Task { await h.store.respondUsingTools(engine: engine, prompt: "Tidy up", target: target, context: context) }
        guard await waitForQuestion(h) else {
            _ = await turn.value
            return XCTFail("the app did not ask before the deletion")
        }
        h.store.resolveToolApproval(approved: false)

        guard case .success(let reply) = await turn.value else { return XCTFail("the turn failed") }
        XCTAssertEqual(reply.toolTraces.map(\.status), ["succeeded", "denied"])
        XCTAssertTrue(reply.toolTraces[1].outputJSON.contains("the person declined"))
        XCTAssertEqual(h.store.paletteID, .obsidian)
        XCTAssertTrue(hasAccentToken(h))
    }

    // Edits that run without asking: testUnrestrictedModeRunsEditsWithoutAsking in SharedAssistantControlsTests.

    // MARK: - The dispatcher

    @MainActor
    func testTheAssistantCannotRunAConfirmedToolWithoutTheConfirmation() async throws {
        let (h, _) = try harness(calls: [])
        defer { h.cleanUp() }
        let dispatcher = StudioToolDispatcher(store: h.store, isLiveApp: true)

        let refused = await dispatcher.execute(.dsTokenDelete, arguments: deleteCall.arguments, origin: .assistant, confirmed: false)
        XCTAssertTrue(refused.isError)
        XCTAssertTrue(refused.json.contains("confirmation_required"))
        XCTAssertTrue(hasAccentToken(h))

        let done = await dispatcher.execute(.dsTokenDelete, arguments: deleteCall.arguments, origin: .assistant, confirmed: true)
        XCTAssertFalse(done.isError, done.json)
        XCTAssertFalse(hasAccentToken(h))
    }

    // MARK: - What the model and the person are told

    func testTheModelIsToldThatTheAppAsksBeforeAnOutwardStep() {
        let block = AssistantToolPrompt.block(catalog: "ds_list", exchanges: [], accessMode: .unrestricted)
        XCTAssertTrue(block.contains("The app asks the person before a pull request, a sync or a deletion"))
        XCTAssertTrue(block.contains("Do not do such a step another way"))
        XCTAssertFalse(block.contains("execute all requested tool calls"))

        let other = AssistantToolPrompt.block(catalog: "ds_list", exchanges: [], accessMode: .workspace)
        XCTAssertFalse(other.contains("Unrestricted mode"))
    }

    func testTheSettingNoLongerPromisesZeroPrompts() {
        let summary = AssistantAccessMode.unrestricted.summary
        XCTAssertFalse(summary.lowercased().contains("zero approval"))
        XCTAssertTrue(summary.contains("Pull requests, syncs and deletions still ask first"))
    }
}
