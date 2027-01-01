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
            .dsComponentDelete, .assistantThreadDelete, .assistantThreadClear, .connectorDisconnect, .connectorRemoveCustom,
            .storageSync, .storageDlqRetry, .brandMarkDelete, .brandCharacterDelete, .knowledgeDelete, .trialDelete,
            .designerRolloutSet, .designerRolloutRecord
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
            .dsComponentDelete, .assistantThreadDelete, .assistantThreadClear, .connectorDisconnect, .connectorRemoveCustom,
            .brandMarkDelete, .brandCharacterDelete, .knowledgeDelete, .trialDelete,
            .designerRolloutSet, .designerRolloutRecord
        ])
    }

    // MARK: - Removing everything of a kind

    private let dismissAllCall = AssistantToolCall(name: "repo_patch_dismiss", arguments: StudioToolArguments(["all": true]))

    @MainActor
    private func stagePatches(_ ids: [String], in harness: ToolHarness) {
        harness.store.stagedRepoPatches = ids.map {
            StagedRepoPatch(id: $0, proposalID: "p", repoFullName: "o/\($0)", relativePath: "t.css", summary: "s", patchContent: "diff")
        }
    }

    @MainActor
    func testRemovingEverythingOfAKindAsksAndRemovingOneItemDoesNot() throws {
        let (h, _) = try harness(calls: [])
        defer { h.cleanUp() }
        let dispatcher = StudioToolDispatcher(store: h.store, isLiveApp: true)

        for id in [StudioCapabilityID.repoPatchDismiss, .appComponentRemove] {
            XCTAssertTrue(dispatcher.needsApproval(id, arguments: StudioToolArguments(["all": true])), "\(id.rawValue) all=true must ask")
            // The command line sends every value as text.
            XCTAssertTrue(dispatcher.needsApproval(id, arguments: StudioToolArguments(strings: ["all": "true"])), "\(id.rawValue) --all must ask")
            XCTAssertFalse(dispatcher.needsApproval(id, arguments: StudioToolArguments(["all": false])), "\(id.rawValue) all=false is one item")
        }
        XCTAssertFalse(dispatcher.needsApproval(.repoPatchDismiss, arguments: StudioToolArguments(["patch_id": "a"])))
        XCTAssertFalse(dispatcher.needsApproval(.appComponentRemove, arguments: StudioToolArguments(["placement": "card-1"])))
    }

    @MainActor
    func testOnlyTheseToolsAskForEverythingAtOnce() {
        // A tool that removes one item or every item asks only for every item. This list is the
        // reminder to say so in docs/AI_AND_MCP.md.
        let flagged = Dictionary(uniqueKeysWithValues: StudioCapabilityCatalog.allDescriptors
            .filter { !$0.confirmedFlags.isEmpty }.map { ($0.id, $0.confirmedFlags) })
        XCTAssertEqual(flagged, [.repoPatchDismiss: ["all"], .appComponentRemove: ["all"], .designerReview: ["share_images"]])
    }

    @MainActor
    func testEveryToolThatSpeaksOfRemovingIsJudged() {
        // Each of these was read and found to be an edit: it changes one item or one setting,
        // and Undo or the same tool brings the old state back.
        let edits: Set<StudioCapabilityID> = [
            .repoRecommendationDismiss,                  // hides a suggestion; the same tool shows all again
            .dsReferenceRemove,                          // one attached link
            .dsPrinciplesUpdate, .dsZLayersSet, .dsMotionSet, // entries of one list inside the design system
            .appRunSettingSet, .connectorConfigure, .storageConfigure // an empty value clears one setting
        ]
        let words = ["delete", "remove", "clear", "dismiss", "unlink", "disconnect", "sign out"]
        for descriptor in StudioCapabilityCatalog.allDescriptors {
            let text = "\(descriptor.mcpToolName) \(descriptor.summary)".lowercased()
            guard words.contains(where: text.contains) else { continue }
            let asks = descriptor.requiresConfirmation || !descriptor.confirmedFlags.isEmpty
            XCTAssertTrue(
                asks || edits.contains(descriptor.id),
                "\(descriptor.mcpToolName) speaks of removing. Make it ask, or list it here with the reason it is an edit."
            )
            XCTAssertFalse(asks && edits.contains(descriptor.id), "\(descriptor.mcpToolName) asks, so it is not an edit")
        }
    }

    @MainActor
    func testDismissingEveryStagedPatchNeedsTheConfirmationAndDismissingOneDoesNot() async throws {
        let (h, _) = try harness(calls: [])
        defer { h.cleanUp() }
        stagePatches(["a", "b", "c"], in: h)

        let refused = await h.call(.repoPatchDismiss, ["all": true])
        XCTAssertTrue(refused.isError)
        XCTAssertEqual(refused.body["confirmation_required"], true)
        XCTAssertEqual(h.store.stagedRepoPatches.map(\.id), ["a", "b", "c"])

        let one = await h.call(.repoPatchDismiss, ["patch_id": "a"])
        XCTAssertFalse(one.isError, "\(one.body)")
        XCTAssertEqual(h.store.stagedRepoPatches.map(\.id), ["b", "c"])

        let done = await h.call(.repoPatchDismiss, ["all": true], confirmed: true)
        XCTAssertFalse(done.isError, "\(done.body)")
        XCTAssertEqual(h.store.stagedRepoPatches, [])
    }

    @MainActor
    func testRemovingEveryPlacedComponentNeedsTheConfirmation() async throws {
        let (h, _) = try harness(calls: [])
        defer { h.cleanUp() }

        let refused = await h.call(.appComponentRemove, ["all": true])
        XCTAssertEqual(refused.body["confirmation_required"], true)
        // One placement is an edit, so the call gets as far as looking for it.
        let one = await h.call(.appComponentRemove, ["placement": "card-1"])
        XCTAssertNil(one.body["confirmation_required"])
    }

    @MainActor
    func testClearingAConversationNeedsTheConfirmation() async throws {
        let (h, _) = try harness(calls: [])
        defer { h.cleanUp() }

        let refused = await h.call(.assistantThreadClear)
        XCTAssertTrue(refused.isError)
        XCTAssertEqual(refused.body["confirmation_required"], true)

        let confirmed = await h.call(.assistantThreadClear, confirmed: true)
        XCTAssertNil(confirmed.body["confirmation_required"])
    }

    @MainActor
    func testATurnThatDismissesEveryPatchWaitsForThePerson() async throws {
        let (h, engine) = try harness(calls: [paletteCall, dismissAllCall])
        defer { h.cleanUp() }
        stagePatches(["a", "b"], in: h)

        let turn = Task { await h.store.respondUsingTools(engine: engine, prompt: "Start over", target: target, context: context) }
        guard await waitForQuestion(h) else {
            _ = await turn.value
            return XCTFail("the app did not ask before it dismissed every patch")
        }
        XCTAssertEqual(h.store.pendingToolApproval?.calls, [dismissAllCall])
        XCTAssertEqual(h.store.stagedRepoPatches.count, 2)

        h.store.resolveToolApproval(approved: false)
        guard case .success(let reply) = await turn.value else { return XCTFail("the turn failed") }
        XCTAssertEqual(reply.toolTraces.map(\.status), ["succeeded", "denied"])
        XCTAssertEqual(h.store.stagedRepoPatches.count, 2)
    }

    func testCallersAreOfferedTheConfirmArgumentWhereACallCanNeedIt() throws {
        let tools = StudioCapabilityCatalog.mcpToolDefinitions()
        func inputs(_ name: String) throws -> [String: Any] {
            let tool = try XCTUnwrap(tools.first { $0["name"] as? String == name }, name)
            let schema = try XCTUnwrap(tool["inputSchema"] as? [String: Any])
            return try XCTUnwrap(schema["properties"] as? [String: Any])
        }
        for name in ["repo_patch_dismiss", "app_component_remove", "assistant_thread_clear", "ds_token_delete",
                     "designer_rollout_set", "designer_rollout_record"] {
            XCTAssertNotNil(try inputs(name)["confirm"], "\(name) must offer confirm")
        }
        XCTAssertNil(try inputs("ds_reference_remove")["confirm"])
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
