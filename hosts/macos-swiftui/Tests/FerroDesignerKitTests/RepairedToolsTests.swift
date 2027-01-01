import XCTest
@testable import FerroDesignerKit

private struct FixedAssetGenerator: AssetGenerating {
    final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [(modelID: String, system: String?, current: String?)] = []
        var calls: [(modelID: String, system: String?, current: String?)] { lock.withLock { entries } }
        func add(_ modelID: String, _ system: String?, _ current: String?) { lock.withLock { entries.append((modelID, system, current)) } }
    }

    let log = Log()
    var failure: ForgeGenerationError?

    func generate(prompt: String, modelID: String, providerLabel: String, palette: ThemePalette, currentAsset: ForgeAsset?) async -> Result<ForgeAsset, ForgeGenerationError> {
        await generate(prompt: prompt, modelID: modelID, providerLabel: providerLabel, palette: palette, currentAsset: currentAsset, designSystem: nil, lightMode: false)
    }

    func generate(prompt: String, modelID: String, providerLabel: String, palette: ThemePalette, currentAsset: ForgeAsset?, designSystem: DesignSystemModel?, lightMode: Bool) async -> Result<ForgeAsset, ForgeGenerationError> {
        log.add(modelID, designSystem?.id, currentAsset?.prompt)
        if let failure { return .failure(failure) }
        return .success(ForgeAsset(prompt: prompt, title: "Asset", summary: "Made", providerLabel: providerLabel, kind: .visual2d, svgOrHtml: "<svg></svg>"))
    }
}

/// A headless call from another process on the same data directory, with offline services.
@MainActor
func externalToolCall(_ id: StudioCapabilityID, _ arguments: [String: String], root: URL) async -> StudioCommandResult {
    let store = StudioStore(
        coreBridge: FerroCoreBridge(binaryURL: nil),
        secretStore: InMemorySecretStore(),
        auditLogger: AuditLogger(fileURL: root.appendingPathComponent("audit.jsonl")),
        persistence: DiskPersistenceStore(rootURL: root),
        harnessDiscovery: OfflineHarnessDiscovery(),
        assistantEngine: ScriptedAssistant([AssistantReply(text: "Reply", modelLabel: "Test")]),
        githubService: LiveGitHubService(processRunner: OfflineProcessRunner()),
        processRunner: OfflineProcessRunner()
    )
    store.loadPersistedState()
    return await StudioToolDispatcher(store: store, isLiveApp: false)
        .execute(id, arguments: StudioToolArguments(strings: arguments), origin: .mcp)
}

@MainActor
final class RepairedToolsTests: XCTestCase {
    // MARK: Unknown IDs

    func testUnknownSystemFailsInsteadOfUsingAnotherSystem() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let repo = h.root.path
        let calls: [(StudioCapabilityID, [String: ToolValue])] = [
            (.dsGet, [:]), (.dsUpsertComponent, ["name": "X"]), (.releaseCut, [:]),
            (.auditRepo, ["repo_path": .string(repo)]), (.designCritiqueDiff, ["repo_path": .string(repo)]),
            (.repoHealDrift, ["repo_path": .string(repo)]), (.designSuggestCopy, ["text": "Hi"]),
            (.designScaffoldPattern, ["pattern": .string(PagePatternSpec.builtIns[0].id), "repo_path": .string(repo)]),
            (.assistantAsk, ["prompt": "Hi"]), (.projectCreate, ["name": "New"])
        ]
        for (id, arguments) in calls {
            var arguments = arguments
            arguments["system"] = "missing"
            let res = await h.call(id, arguments, origin: .mcp, confirmed: true)
            XCTAssertTrue(res.isError, id.rawValue)
            XCTAssertEqual(res.body["error"], "design system not found: missing", id.rawValue)
        }
        XCTAssertEqual(h.store.projects.map(\.id), ["demo"])
        let parity = await h.call(.componentParity, ["project": "missing"])
        XCTAssertTrue(parity.isError)
    }

    // MARK: Design system

    func testDsGetReturnsContentAndCanNarrowIt() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let all = await h.call(.dsGet)
        let system = try XCTUnwrap(h.store.activeDesignSystem)
        XCTAssertEqual(all.body["tokens_count"], .int(system.tokens.count))
        XCTAssertEqual(all.body["design_system"]?["tokens"]?.arrayValue?.count, system.tokens.count)
        XCTAssertEqual(all.body["design_system"]?["typeScale"]?.arrayValue?.count, system.typeScale.count)
        XCTAssertNotNil(all.body["design_system"]?["guardrails"])
        let some = await h.call(.dsGet, ["sections": ["guardrails"]])
        XCTAssertNotNil(some.body["design_system"]?["guardrails"])
        XCTAssertNil(some.body["design_system"]?["tokens"])
        let bad = await h.call(.dsGet, ["sections": ["nope"]])
        XCTAssertTrue(bad.isError)
    }

    func testUpsertComponentKeepsOmittedValues() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let made = await h.call(.dsUpsertComponent, [
            "name": "Chip", "tier": "atom", "role": "status", "states": ["default", "busy"], "group": "Feedback",
            "summary": "A chip", "collapse_px": 200, "ferro_ui_control_id": "ferro.chip"
        ])
        XCTAssertFalse(made.isError)
        XCTAssertEqual(made.body["created"], true)
        let edited = await h.call(.dsUpsertComponent, ["name": "chip", "summary": "Short"])
        XCTAssertFalse(edited.isError)
        let saved = try XCTUnwrap(h.store.persistence.loadDesignSystems().first?.components.filter { $0.name == "Chip" })
        XCTAssertEqual(saved, [ComponentSpec(
            name: "Chip", tierLabel: "atom", states: ["default", "busy"], collapsePx: 200, roleContract: "status",
            group: "Feedback", summary: "Short", ferroUIControlId: "ferro.chip"
        )])
    }

    // MARK: Asset Forge

    func testForgeSavesHistoryAndUsesSystemAndCurrentAsset() async throws {
        let generator = FixedAssetGenerator()
        let h = try ToolHarness(assetGenerator: generator)
        defer { h.cleanUp() }
        let first = await h.call(.forgeObject3d, ["prompt": "A lamp", "model_id": "m1"])
        XCTAssertFalse(first.isError)
        XCTAssertEqual(first.body["title"], "Asset")
        _ = await h.call(.forgeObject3d, ["prompt": "A taller lamp"])
        XCTAssertEqual(h.store.persistence.loadForgeHistory().count, 2)
        XCTAssertEqual(h.store.currentForgeAsset?.prompt, "A taller lamp")
        XCTAssertEqual(generator.log.calls.first?.modelID, "m1")
        XCTAssertEqual(generator.log.calls.map(\.system), ["ferro-core", "ferro-core"])
        XCTAssertEqual(generator.log.calls.map(\.current), [nil, "A lamp"])
    }

    func testForgeReportsFailureAndHonorsGate() async throws {
        let h = try ToolHarness(assetGenerator: FixedAssetGenerator(failure: .noHarnessInstalled))
        defer { h.cleanUp() }
        let failed = await h.call(.forgeObject3d, ["prompt": "A lamp"])
        XCTAssertTrue(failed.isError)
        XCTAssertTrue(h.store.forgeHistory.isEmpty)
        let denied = await h.call(.forgeObject3d, ["prompt": "A lamp"], origin: .mcp)
        XCTAssertEqual(denied.body["policy_denied"], true)
    }

    // MARK: Assistant

    func testAssistantAskReturnsAndSavesTheModelReply() async throws {
        let engine = ScriptedAssistant([
            AssistantReply(text: "", modelLabel: "T", toolCalls: [
                AssistantToolCall(name: "ds_get"),
                AssistantToolCall(name: "assistant_ask", arguments: StudioToolArguments(["prompt": "again"])),
                AssistantToolCall(name: "studio_set_palette", arguments: StudioToolArguments(["palette": "obsidian"]))
            ]),
            AssistantReply(text: "Use 8px", modelLabel: "T")
        ])
        let h = try ToolHarness(assistantEngine: engine)
        defer { h.cleanUp() }
        let res = await h.call(.assistantAsk, ["prompt": "Which spacing?", "scope": "global"], origin: .mcp, live: false)
        XCTAssertFalse(res.isError)
        XCTAssertEqual(res.body["summary"], "Use 8px")
        let last = try XCTUnwrap(engine.contexts.last)
        XCTAssertEqual(last.toolExchanges.map(\.isError), [false, true, true])
        XCTAssertEqual(last.accessMode, .readOnly)
        XCTAssertFalse(last.toolCatalog.contains("studio_set_palette"))
        XCTAssertEqual(h.store.paletteID, .ferro)
        XCTAssertNil(h.store.pendingToolApproval)
        let thread = try XCTUnwrap(h.store.conversationStore.loadArchive(for: .global).threads.first)
        XCTAssertEqual(thread.messages.map(\.text), ["Which spacing?", "Use 8px"])
    }

    func testAssistantAskFailsWithoutAModelAndCannotCallItself() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let failed = await h.call(.assistantAsk, ["prompt": "Hi"], origin: .cli)
        XCTAssertTrue(failed.isError)
        let nested = await h.call(.assistantAsk, ["prompt": "Hi"])
        XCTAssertTrue(nested.isError)
    }

    // MARK: Wizard

    func testWizardRunsFromStartToApply() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let started = await h.call(.wizardStart, ["flow": "creativeDirection", "goal": "Calm studio"])
        XCTAssertFalse(started.isError)
        let id = try XCTUnwrap(started.body["session_id"])
        XCTAssertNotNil(started.body["step"]?["question"]?.textValue)
        let option = try XCTUnwrap(started.body["step"]?["options"]?.arrayValue?.first?["id"])
        XCTAssertNil(h.store.activeWizardSession, "a tool must not open a sheet over the approval card")

        let badOption = await h.call(.wizardStep, ["session_id": id, "option_id": "nope"])
        XCTAssertTrue(badOption.isError)
        let stepped = await h.call(.wizardStep, ["session_id": id, "option_id": option])
        XCTAssertEqual(stepped.body["step_index"], 1)
        let controls = try XCTUnwrap(stepped.body["step"]?["controls"]?.arrayValue)
        XCTAssertTrue(controls.contains { $0["key"] == "radiusPx" }, "\(controls)")

        let set = await h.call(.wizardControlSet, ["session_id": id, "key": "radiusPx", "value": 0])
        XCTAssertEqual(set.body["draft"]?["control_values"]?["radiusPx"], "0")
        let badKey = await h.call(.wizardControlSet, ["session_id": id, "key": "nope", "value": "1"])
        XCTAssertTrue(badKey.isError)
        let badValue = await h.call(.wizardControlSet, ["session_id": id, "key": "radiusPx", "value": "wide"])
        XCTAssertTrue(badValue.isError)

        let withControls = await h.call(.wizardStep, ["session_id": id, "controls": ["radiusPx": "0"]])
        XCTAssertEqual(withControls.body["step_index"], 2)
        let back = await h.call(.wizardBack, ["session_id": id])
        XCTAssertEqual(back.body["step_index"], 1)
        let read = await h.call(.wizardGet, ["session_id": id])
        XCTAssertEqual(read.body["step_index"], 1)

        let applied = await h.call(.wizardApply, ["session_id": id])
        XCTAssertEqual(applied.body["applied"], true)
        XCTAssertEqual(h.store.activeDesignSystem?.prefersSquareGeometry, true)
        XCTAssertEqual(h.store.persistence.loadWizardSessions().first?.applied, true)
    }

    func testWizardApplyCreatesTheProjectAndEmblem() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let session = await h.store.startWizard(
            flow: .newProjectOnboarding, goal: "Shop",
            initialDraft: WizardAccumulatedDraft(designSystem: h.store.activeDesignSystem, emblemSVG: "<svg></svg>", projectName: "Shop")
        )
        h.store.dismissWizard()
        let res = await h.call(.wizardApply, ["session_id": .string(session.id)])
        XCTAssertFalse(res.isError)
        XCTAssertTrue(h.store.projects.contains { $0.name == "Shop" })
        let emblem = h.store.persistence.bundleDirectoryURL(for: "ferro-core").appendingPathComponent("assets/wizard-emblem.svg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: emblem.path))
    }

    func testWizardRejectsUnknownFlowSessionAndBackAtStart() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let flow = await h.call(.wizardStart, ["flow": "nope"])
        XCTAssertTrue(flow.isError)
        let missing = await h.call(.wizardStep, ["session_id": "nope"])
        XCTAssertTrue(missing.isError)
        let started = await h.call(.wizardStart)
        let back = await h.call(.wizardBack, ["session_id": try XCTUnwrap(started.body["session_id"])])
        XCTAssertTrue(back.isError)
    }

    func testHealingDriftHasNoWizard() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let refused = await h.call(.wizardStart, ["flow": "healAppDrift"])
        XCTAssertTrue(refused.isError)
        XCTAssertEqual(refused.body["error"]?.textValue?.contains("project_heal_drift"), true, "the refusal names the tool that heals drift")
        XCTAssertTrue(h.store.wizardSessions.isEmpty, "a refused flow starts no session")

        XCTAssertFalse(WizardFlowKind.startable.contains(.healAppDrift))
        XCTAssertEqual(WizardFlowKind.startable.count, WizardFlowKind.allCases.count - 1)
        let offered = try XCTUnwrap(StudioCapabilityCatalog.descriptor(for: .wizardStart)?.inputProperties["flow"]?["description"])
        XCTAssertFalse(offered.contains("healAppDrift"), offered)
        XCTAssertTrue(offered.contains("refineCraftDomain"), offered)

        // A session saved before this change still decodes.
        let saved = try JSONDecoder().decode(WizardFlowKind.self, from: Data("\"healAppDrift\"".utf8))
        XCTAssertEqual(saved, .healAppDrift)
    }

    // MARK: Release

    func testReleaseCutSyncsStorageAndNeedsConfirmation() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        h.store.assistantConfig.accessMode = .workspace
        let before = try XCTUnwrap(h.store.activeDesignSystem?.version)
        let asked = await h.call(.releaseCut, ["bump": "minor"])
        XCTAssertEqual(asked.body["confirmation_required"], true)
        let bad = await h.call(.releaseCut, ["bump": "huge"], confirmed: true)
        XCTAssertTrue(bad.isError)
        XCTAssertEqual(h.store.activeDesignSystem?.version, before)
        let res = await h.call(.releaseCut, ["bump": "minor"], confirmed: true)
        XCTAssertEqual(res.body["version"], .string(ReleaseManagerService.bumpVersion(before, by: .minor)))
        let storage = try XCTUnwrap(res.body["storage"]?.arrayValue)
        XCTAssertTrue(storage.contains { $0["provider"] == "local-vault" && $0["ok"] == true }, "\(storage)")
        XCTAssertEqual(h.store.releasesForActiveSystem.count, 1)
    }

    func testReleaseCutOfAnotherSystemLeavesTheActiveOneAlone() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        var other = DesignSystemModel.ferroCoreDefault()
        other.id = "other"
        _ = try h.store.persistence.saveDesignSystem(other)
        h.store.reloadPersistedStateFromDisk()
        let before = h.store.activeDesignSystem?.version
        let res = await h.call(.releaseCut, ["system": "other"], confirmed: true)
        XCTAssertEqual(res.body["design_system_id"], "other")
        XCTAssertEqual(h.store.activeDesignSystem?.version, before)
        let withRepos = await h.call(.releaseCut, ["system": "other", "sync_repos": true], confirmed: true)
        XCTAssertTrue(withRepos.isError)
    }

    // MARK: Staged patches and paths

    func testListAndDismissStagedPatches() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        h.store.stagedRepoPatches = ["a", "b", "c"].map {
            StagedRepoPatch(id: $0, proposalID: "p", repoFullName: "o/\($0)", relativePath: "t.css", summary: "s", patchContent: "diff")
        }
        let list = await h.call(.repoPatchList, ["repo": "O/B"])
        XCTAssertEqual(list.body["patches"]?.arrayValue?.compactMap { $0["id"]?.textValue }, ["b"])
        let one = await h.call(.repoPatchDismiss, ["patch_id": "b"])
        XCTAssertFalse(one.isError)
        XCTAssertEqual(h.store.persistence.loadStagedPatches().map(\.id), ["a", "c"])
        let missing = await h.call(.repoPatchDismiss, ["patch_id": "b"])
        XCTAssertTrue(missing.isError)
        let neither = await h.call(.repoPatchDismiss)
        XCTAssertTrue(neither.isError)
        // Dismissing every patch needs the person's agreement: UnrestrictedApprovalTests.
        _ = await h.call(.repoPatchDismiss, ["all": true], confirmed: true)
        XCTAssertTrue(h.store.stagedRepoPatches.isEmpty)
    }

    func testPathContainmentAcrossPrivateTmpAndEscapes() throws {
        let fm = FileManager.default
        let name = "ferro-paths-\(UUID().uuidString)"
        let root = URL(fileURLWithPath: "/private/tmp/\(name)/root", isDirectory: true)
        defer { try? fm.removeItem(atPath: "/private/tmp/\(name)") }
        try fm.createDirectory(at: root.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try fm.createDirectory(atPath: "/private/tmp/\(name)/outside/deep", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: root.path + "/link", withDestinationPath: "/private/tmp/\(name)/outside/deep")
        try fm.createSymbolicLink(atPath: root.path + "/dangling", withDestinationPath: "/private/tmp/\(name)/nowhere")

        func inside(_ path: String) -> Bool { PathValidator.isContained(child: URL(fileURLWithPath: path), within: root) }
        XCTAssertTrue(inside(root.path + "/new/file.css"))
        XCTAssertTrue(inside("/tmp/\(name)/root/new/file.css"))
        XCTAssertTrue(inside(root.path + "/sub"))
        XCTAssertFalse(inside(root.path + "/../outside/x"))
        XCTAssertFalse(inside(root.path + "/new/../../outside/x"))
        XCTAssertFalse(inside(root.path + "/link/x"))
        XCTAssertFalse(inside(root.path + "/link/../x"))
        XCTAssertFalse(inside(root.path + "/dangling"))
        XCTAssertFalse(inside(root.path))
        XCTAssertFalse(inside("/private/tmp/\(name)/root-other/x"))
    }

    // MARK: Patch pull requests

    func testOpenPatchPRPublishesOnlyTheShownPatch() async throws {
        let git = try GitFixture()
        defer { git.cleanUp() }
        let h = try ToolHarness(githubService: LiveGitHubService(processRunner: git.runner, searchRoots: []))
        defer { h.cleanUp() }
        let repo = LinkedRepo(fullName: "o/r", platformTarget: "web-react", syncPath: "tokens.css", localPath: git.checkout.path)
        h.store.projects[0].repos = [repo]
        let patch = RepoDriftPatch(
            repoFullName: "o/r", syncPath: "tokens.css", patchedFiles: ["app.css"], violationCount: 1,
            diffPreview: "diff", fileReplacements: ["app.css": "a { color: var(--accent); }\n"]
        )
        let denied = await h.store.openPatchPR(patch)
        XCTAssertThrowsError(try denied.get())

        h.store.policy = ProcessPolicy(readOnlyDefault: false, allowStorageSync: true)
        let pr = try await h.store.openPatchPR(patch).get()
        XCTAssertEqual(pr.number, 7)
        XCTAssertEqual(h.store.projects[0].repos[0].openPrNumber, 7)
        XCTAssertEqual(try git.run("diff", "--name-only", "origin/main", "HEAD"), "app.css")
        XCTAssertEqual(try git.run("show", "HEAD:app.css"), "a { color: var(--accent); }")
    }

    func testPatchPRToolNeedsConfirmationAndOpensTheDriftPatch() async throws {
        let git = try GitFixture()
        defer { git.cleanUp() }
        let h = try ToolHarness(githubService: LiveGitHubService(processRunner: git.runner, searchRoots: []))
        defer { h.cleanUp() }
        h.store.projects[0].repos = [LinkedRepo(fullName: "o/r", platformTarget: "web-react", syncPath: "tokens.css", localPath: git.checkout.path)]
        h.store.policy = ProcessPolicy(readOnlyDefault: false, allowStorageSync: true)
        h.store.assistantConfig.accessMode = .workspace
        var res = await h.call(.repoPatchOpenPR, ["repo": "o/r"])
        XCTAssertEqual(res.body["confirmation_required"], true)
        res = await h.call(.repoPatchOpenPR, ["repo": "o/r", "source": "critique"], confirmed: true)
        XCTAssertTrue(res.isError, "there is no critique yet")
        res = await h.call(.repoPatchOpenPR, ["repo": "o/r"], confirmed: true)
        XCTAssertFalse(res.isError, res.body.jsonString)
        XCTAssertEqual(res.body["pr_number"], 7)
        let changed = try git.run("diff", "--name-only", "origin/main", "HEAD").split(separator: "\n").map(String.init)
        XCTAssertEqual(res.body["files"]?.arrayValue?.compactMap(\.textValue).sorted(), changed.sorted())
    }

    func testApplyingAStagedPatchChangesOnlyItsFile() async throws {
        let git = try GitFixture()
        defer { git.cleanUp() }
        let h = try ToolHarness(processRunner: git.runner)
        defer { h.cleanUp() }
        h.store.projects[0].repos = [LinkedRepo(fullName: "o/r", platformTarget: "web-react", syncPath: "tokens.css", localPath: git.checkout.path)]
        func stage(_ path: String, _ diff: String, repo: String = "o/r") -> String {
            let patch = StagedRepoPatch(proposalID: "p", repoFullName: repo, relativePath: path, summary: "s", patchContent: diff)
            h.store.stagedRepoPatches.append(patch)
            return patch.id
        }
        func file(_ path: String) -> String? { try? String(contentsOf: git.checkout.appendingPathComponent(path), encoding: .utf8) }
        let original = "a { color: red; }\n"

        let edit = stage("app.css", UnifiedDiff.make(path: "app.css", old: original, new: "a { color: blue; }\n"))
        let create = stage("src/new.css", UnifiedDiff.make(path: "src/new.css", old: "", new: "b {}\n"))
        h.store.assistantConfig.accessMode = .workspace
        var res = await h.call(.repoPatchApply, ["patch_id": .string(edit)])
        XCTAssertEqual(res.body["confirmation_required"], true)
        XCTAssertEqual(file("app.css"), original)
        for id in [edit, create] {
            res = await h.call(.repoPatchApply, ["patch_id": .string(id)], confirmed: true)
            XCTAssertFalse(res.isError, res.body.jsonString)
        }
        XCTAssertEqual(file("app.css"), "a { color: blue; }\n")
        XCTAssertEqual(file("src/new.css"), "b {}\n")
        XCTAssertTrue(h.store.stagedRepoPatches.isEmpty, "an applied patch leaves the list")

        let refused = [
            stage("app.css", UnifiedDiff.make(path: "app.css", old: original, new: "stale\n")),
            stage("app.css", UnifiedDiff.make(path: "other.css", old: "", new: "x\n")),
            stage("../out.css", UnifiedDiff.make(path: "../out.css", old: "", new: "x\n")),
            stage("link", "diff --git a/link b/link\nnew file mode 120000\n--- /dev/null\n+++ b/link\n@@ -0,0 +1 @@\n+/etc/hosts\n\\ No newline at end of file"),
            stage("app.css", "@@ nonsense"),
            stage("app.css", UnifiedDiff.make(path: "app.css", old: "", new: "x\n"), repo: "not/linked")
        ]
        for id in refused {
            res = await h.call(.repoPatchApply, ["patch_id": .string(id)], confirmed: true)
            XCTAssertTrue(res.isError, res.body.jsonString)
        }
        XCTAssertEqual(h.store.stagedRepoPatches.map(\.id), refused, "a refused patch stays staged")
        XCTAssertEqual(file("app.css"), "a { color: blue; }\n")
        XCTAssertEqual(try git.run("status", "--porcelain", "-uall"), "M app.css\n?? src/new.css")
        XCTAssertFalse(FileManager.default.fileExists(atPath: git.root.appendingPathComponent("out.css").path))
    }

    func testOpenPatchPRRefusesToOverwriteNewerUpstreamWork() async throws {
        let git = try GitFixture()
        defer { git.cleanUp() }
        // The checkout is one commit behind origin/main in the patched file.
        try Data("a { color: blue; }\n".utf8).write(to: git.checkout.appendingPathComponent("app.css"))
        _ = try git.run("commit", "-qam", "newer")
        _ = try git.run("push", "-q", "origin", "main")
        _ = try git.run("reset", "-q", "--hard", "HEAD~1")

        let patch = RepoDriftPatch(
            repoFullName: "o/r", syncPath: "tokens.css", patchedFiles: ["app.css"], violationCount: 1,
            diffPreview: "diff", fileReplacements: ["app.css": "a { color: var(--accent); }\n"]
        )
        let result = await LiveGitHubService(processRunner: git.runner, searchRoots: []).createPatchPR(
            repo: LinkedRepo(fullName: "o/r", platformTarget: "web-react", syncPath: "tokens.css", localPath: git.checkout.path),
            patch: patch, designSystem: .ferroCoreDefault(), policy: ProcessPolicy(readOnlyDefault: false, allowStorageSync: true)
        )
        XCTAssertThrowsError(try result.get())
        XCTAssertEqual(try git.run("branch", "--show-current"), "main")
        XCTAssertEqual(try git.run("status", "--porcelain"), "")
        XCTAssertFalse(try git.run("branch", "-r").contains("design-fix"))
    }

    // MARK: export_bundle

    /// A changed color must reach every export. Most of them used to hold Ferro's own colors instead.
    func testEveryExportHoldsTheChosenSystem() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var system = DesignSystemModel.ferroCoreDefault()
        system.id = "harbor"
        system.name = "Harbor"
        for index in system.tokens.indices {
            if system.tokens[index].name == "color.accent" { system.tokens[index].value = "#0ea5e9" }
            if system.tokens[index].name == "color.canvas" { system.tokens[index].value = "#102a3c" }
        }
        _ = try DiskPersistenceStore(rootURL: root).saveDesignSystem(system)
        func export(_ target: String) throws -> (isError: Bool, body: [String: Any]) {
            let result = StudioCommandExecutor.execute(
                capabilityID: .exportBundle, arguments: ["system": "harbor", "target": target, "data_dir": root.path],
                bridge: FerroCoreBridge(binaryURL: nil), allowStorage: false, allowConnector: false, allowLocal3d: false)
            return (result.isError, try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(result.json.utf8)) as? [String: Any]))
        }

        for target in ["ferro-ui", "dtcg-json", "dtcg-2025", "web-css", "llms-txt", "tailwind-v4", "react-ts", "swiftui", "three-3d"] {
            let (isError, body) = try export(target)
            XCTAssertFalse(isError, "\(target): \(body)")
            XCTAssertEqual(body["design_system_id"] as? String, "harbor", target)
            XCTAssertTrue((body["content"] as? String ?? "").lowercased().contains("0ea5e9"), "\(target) lost the accent color: \(body)")
        }
        XCTAssertTrue((try export("html-pdf").body["content"] as? String ?? "").contains("#102a3c"))
        for target in ["design-agent-md", "widget-catalog"] {
            XCTAssertTrue((try export(target).body["content"] as? String ?? "").lowercased().contains("harbor"), target)
        }

        let unknown = try export("figma")
        XCTAssertTrue(unknown.isError)
        XCTAssertTrue((unknown.body["error"] as? String ?? "").contains("swiftui"), "the answer names the formats that exist")
    }
}
