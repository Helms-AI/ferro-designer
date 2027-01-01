import XCTest
@testable import FerroDesignerKit

@MainActor
final class DesignerJobTests: XCTestCase {
    func testDelegationRequiresTheLiveWorkerAndAnExternalCaller() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let delegate = try XCTUnwrap(StudioCapabilityCatalog.descriptor(mcpToolName: "designer_delegate"))
        XCTAssertEqual(delegate.cliVerb, "designer")
        XCTAssertEqual(delegate.cliSubverb, "delegate")
        XCTAssertTrue(delegate.requiresRunningApp)
        let offline = await h.call(delegate.id, origin: .mcp, live: false)
        XCTAssertTrue(offline.isError)
        XCTAssertTrue(offline.body["error"]?.textValue?.contains("open") == true)
        let recursive = await h.call(delegate.id, origin: .assistant)
        XCTAssertTrue(recursive.isError)
        XCTAssertTrue(recursive.body["error"]?.textValue?.contains("delegate") == true)
    }

    func testTerminalControlsNeverAcceptApprovalEvenWithConfirmation() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let control = try XCTUnwrap(StudioCapabilityCatalog.descriptor(mcpToolName: "designer_control"))
        let denied = await h.call(control.id, ["action": "approve", "job_id": "other"], origin: .mcp, confirmed: true)
        XCTAssertTrue(denied.isError)
        XCTAssertTrue(denied.body["error"]?.textValue?.contains("action") == true)
    }
}

@MainActor
private final class JobThreadFixture: DesignerJobThreads {
    var direction = "Keep the switch"
    var decision = 0
    var revision = 1
    var deleted = false
    var delivered: [String: String] = [:]

    func brief(store: StudioStore, project: String, thread: String) throws -> DesignerJobBrief {
        guard !deleted, project == "demo", thread == "header" else { throw StudioToolError.failed("Missing thread") }
        return DesignerJobBrief(revision: revision, decision: decision, instructions: direction)
    }

    func publish(_ job: DesignerJob, in store: StudioStore) throws {
        guard !deleted else { throw StudioToolError.failed("Missing thread") }
        delivered[job.id] = job.result
    }
}

private actor SlowDesigner: AssistantServing {
    private var continuations: [CheckedContinuation<Result<AssistantReply, AssistantError>, Never>] = []
    private(set) var calls = 0

    func respond(prompt: String, modelID: String, modelLabel: String, context: AssistantContext) async -> Result<AssistantReply, AssistantError> {
        calls += 1
        return await withCheckedContinuation { continuations.append($0) }
    }

    func answer() {
        for continuation in continuations {
            continuation.resume(returning: .success(AssistantReply(text: "Draft", modelLabel: "Test")))
        }
        continuations.removeAll()
    }
}

@MainActor
final class DesignerJobRuntimeTests: XCTestCase {
    private let threads = JobThreadFixture()
    private var h: ToolHarness!
    private let engine = SlowDesigner()

    override func setUp() async throws {
        h = try ToolHarness(assistantEngine: engine)
        prepare(h.store)
    }

    override func tearDown() async throws {
        await engine.answer()
        for _ in 0..<10 { await Task.yield() }
        h.cleanUp()
        h = nil
    }

    private func prepare(_ store: StudioStore) {
        store.designerJobThreads = threads
        store.providerGroups = [
            DetectedProviderGroup(provider: "OpenAI", harnessName: "Codex", authSummary: "", models: [
                DetectedModel(id: "gpt-test", label: "Test", harnessId: "codex")
            ])
        ]
        store.executionMode = .autoParallel
    }

    private func start(_ key: String = "a", approval: Bool = false, extra: [String: ToolValue] = [:]) async throws -> ToolValue {
        let id = try XCTUnwrap(StudioCapabilityID(rawValue: "designer_delegate"))
        let args: [String: ToolValue] = [
            "project": "demo", "thread_id": "header", "request_id": .string(key), "brief_revision": 1,
            "task": "Review the header", "require_approval": .bool(approval)
        ]
        return await h.call(id, args.merging(extra) { _, override in override }, origin: .mcp).body
    }

    private func waitForStart() async throws {
        for _ in 0..<300 where await engine.calls == 0 { try await Task.sleep(for: .milliseconds(5)) }
        let count = await engine.calls
        XCTAssertEqual(count, 1)
    }

    func testNonblockingReceiptRetryAndReconnect() async throws {
        let first = try await start()
        let id = try XCTUnwrap(first["job_id"]?.textValue, first.jsonString)
        try await waitForStart()
        let duplicate = try await start()
        XCTAssertEqual(duplicate, first)
        let changed = try await start(extra: ["task": "Other"])
        XCTAssertEqual(changed["ok"], false)
        let observer = StudioStore.isolated(persistence: h.store.persistence)
        observer.loadPersistedState()
        prepare(observer)
        try observer.reconcileDesignerJobs()
        XCTAssertEqual(observer.designerJobs.first?.state, .running)
        await engine.answer()
        for _ in 0..<300 where threads.delivered.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(threads.delivered[id], "Draft")
        let replay = try await start()
        XCTAssertEqual(replay, first)
        let count = await engine.calls
        XCTAssertEqual(count, 1)
        observer.loadPersistedState()
        XCTAssertEqual(observer.designerJobs.first?.result, "Draft")
        XCTAssertEqual(observer.designerJobs.first?.state, .completed)
    }

    func testTwoApprovalsSurviveRestartAndDoNotAffectAnotherJob() async throws {
        _ = try await start("one", approval: true)
        _ = try await start("two", approval: true)
        let other = try await start("three")
        try await waitForStart()
        let restarted = StudioStore.isolated(persistence: h.store.persistence)
        restarted.loadPersistedState()
        prepare(restarted)
        try restarted.reconcileDesignerJobs()
        let decisions = restarted.designerJobs.compactMap(\.pendingApproval)
        XCTAssertEqual(decisions.count, 2)
        let first = try XCTUnwrap(decisions.first)
        let second = try XCTUnwrap(decisions.last)
        try restarted.decideDesignerJob(first, approve: false)
        XCTAssertThrowsError(try restarted.decideDesignerJob(first, approve: true))
        try restarted.controlDesignerJob(id: second.jobID, command: .cancel)
        XCTAssertThrowsError(try restarted.decideDesignerJob(second, approve: true))
        await engine.answer()
        for _ in 0..<300 where threads.delivered.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(threads.delivered.keys.sorted(), [try XCTUnwrap(other["job_id"]?.textValue)])
        restarted.loadPersistedState()
        XCTAssertEqual(restarted.designerJobs.filter { $0.state == .cancelled }.count, 2)
    }


    func testCancellationAndSupersessionSuppressLateAnswers() async throws {
        let first = try await start()
        let id = try XCTUnwrap(first["job_id"]?.textValue)
        try await waitForStart()
        try h.store.controlDesignerJob(id: id, command: .cancel)
        await engine.answer()
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(h.store.designerJobs.first?.state, .cancelled)
        XCTAssertTrue(threads.delivered.isEmpty)
        _ = try await start("next")
        for _ in 0..<300 where await engine.calls < 2 { try await Task.sleep(for: .milliseconds(5)) }
        threads.decision += 1
        await engine.answer()
        for _ in 0..<300 where h.store.designerJobs.contains(where: { $0.state == .running }) {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(threads.delivered.isEmpty)
        XCTAssertTrue(h.store.designerJobs.contains(where: { $0.state == .interrupted }))
    }

    func testApprovalCannotBeReusedWhenSavedDirectionChangesWithoutANewBrief() async throws {
        _ = try await start("scope", approval: true)
        let pending = try XCTUnwrap(h.store.designerJobs.first?.pendingApproval)
        threads.direction = "Keep the switch on the left"
        XCTAssertThrowsError(try h.store.decideDesignerJob(pending, approve: true))
        XCTAssertEqual(h.store.designerJobs.first?.state, .interrupted)
        let calls = await engine.calls
        XCTAssertEqual(calls, 0)
    }

    func testApprovalMustMatchCurrentRevisionAndCanOnlyRunOnce() async throws {
        _ = try await start("stale", approval: true)
        let stale = try XCTUnwrap(h.store.designerJobs.first?.pendingApproval)
        threads.decision += 1
        XCTAssertThrowsError(try h.store.decideDesignerJob(stale, approve: true))
        _ = try await start("fresh", approval: true)
        let approval = try XCTUnwrap(h.store.designerJobs.first?.pendingApproval)
        try h.store.decideDesignerJob(approval, approve: true)
        XCTAssertThrowsError(try h.store.decideDesignerJob(approval, approve: true))
        try await waitForStart()
    }

    func testMissingWorkerWrongScopeAndExcessAuthorityAreRefused() async throws {
        for changes: [String: ToolValue] in [
            ["project": "other"], ["brief_revision": 3], ["thread_id": "other"],
            ["allowed_effects": ["publish"]], ["max_calls": 0], ["timeout_seconds": -1]
        ] {
            let denied = try await start(extra: changes)
            XCTAssertEqual(denied["ok"], false)
        }
        h.store.providerGroups = []
        let missing = try await start()
        XCTAssertEqual(missing["ok"], false)
        XCTAssertTrue(h.store.designerJobs.isEmpty)
    }

    func testResumeReleasesTheHeldDraftWithoutChargingASecondCall() async throws {
        let first = try await start()
        let id = try XCTUnwrap(first["job_id"]?.textValue)
        try await waitForStart()
        try h.store.controlDesignerJob(id: id, command: .pause)
        await engine.answer()
        for _ in 0..<40 { await Task.yield() }
        XCTAssertEqual(h.store.designerJobs.first?.state, .paused)
        XCTAssertTrue(threads.delivered.isEmpty)
        try h.store.controlDesignerJob(id: id, command: .resume)
        for _ in 0..<300 where threads.delivered.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(threads.delivered[id], "Draft")
        let count = await engine.calls
        XCTAssertEqual(count, 1)
    }
}

extension DesignerJobRuntimeTests {
    func testTerminalControlsHaveReceiptsAndRespectNativeTakeover() async throws {
        let response = try await start()
        let id = try XCTUnwrap(response["job_id"]?.textValue)
        try await waitForStart()
        func command(_ action: String, _ key: String, project: String = "demo") async -> ToolValue {
            await h.call(.designerControl, [
                "job_id": .string(id), "project": .string(project), "request_id": .string(key),
                "action": .string(action)
            ], origin: .mcp).body
        }
        let wrongScope = await command("pause", "pause", project: "other")
        XCTAssertEqual(wrongScope["ok"], false)
        let paused = await command("pause", "p")
        XCTAssertEqual(paused["state"], "paused")
        let conflicting = await command("cancel", "p")
        XCTAssertEqual(conflicting["ok"], false)
        let resumed = await command("resume", "r")
        XCTAssertEqual(resumed["state"], "running")
        let replayed = await command("pause", "p")
        XCTAssertEqual(replayed, paused)
        XCTAssertEqual(h.store.designerJobs.first?.state, .running)
        try h.store.controlDesignerJob(id: id, command: .takeOver)
        let denied = await command("resume", "r2")
        XCTAssertEqual(denied["ok"], false)
        await engine.answer()
        for _ in 0..<40 { await Task.yield() }
        XCTAssertTrue(threads.delivered.isEmpty)
        XCTAssertEqual(h.store.designerJobs.first?.state, .waitingForInput)
        try h.store.controlDesignerJob(id: id, command: .resume)
        for _ in 0..<300 where threads.delivered.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(threads.delivered[id], "Draft")
    }

    func testAnAbandonedModelCallIsNeverRetried() async throws {
        let receipt = try await start(approval: true)
        let id = try XCTUnwrap(receipt["job_id"]?.textValue)
        try h.store.changeDesignerJob(id) { job in
            job.approved = job.pendingApproval
            job.pendingApproval = nil
            job.startedAt = Date()
            job.record(.running, "Request sent")
        }
        try h.store.reconcileDesignerJobs()
        XCTAssertEqual(h.store.designerJobs.first?.state, .interrupted)
        let replay = try await start(approval: true)
        XCTAssertEqual(receipt, replay)
        let count = await engine.calls
        XCTAssertEqual(count, 0)
    }

    func testBudgetExpiresWhileWorkerIgnoresCancellation() async throws {
        let receipt = try await start(extra: ["timeout_seconds": 1])
        let id = try XCTUnwrap(receipt["job_id"]?.textValue)
        try await waitForStart()
        for _ in 0..<300 where h.store.designerJobs.first?.state == .running {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(h.store.designerJobs.first?.state, .failed)
        await engine.answer()
        for _ in 0..<20 { await Task.yield() }
        XCTAssertNil(threads.delivered[id])
    }

    func testDirectorReviewCannotBeSkippedAndChangesInvalidateApproval() async throws {
        h.store.executionMode = .director
        let receipt = try await start(extra: ["require_approval": false])
        XCTAssertEqual(receipt["state"], "waiting_for_approval")
        let decision = try XCTUnwrap(h.store.designerJobs.first?.pendingApproval)
        h.store.providerGroups = []
        XCTAssertThrowsError(try h.store.decideDesignerJob(decision, approve: true))
        XCTAssertEqual(h.store.designerJobs.first?.state, .interrupted)
    }

    func testRejectsUnknownPermissionsAndUnenforceableSpendingLimits() async throws {
        for (index, arguments) in ([
            ["max_paid_calls": 0], ["max_calls": []], ["budget": ["max_usd": 0]],
            ["max_tool_calls": 1], ["require_approval": []], ["allowed_effects": ["draft", [:]]],
            ["system": "unrelated"], ["max_spend_usd": 2], ["timeout_seconds": [:]]
        ] as [[String: ToolValue]]).enumerated() {
            let denied = try await start("unsafe-\(index)", extra: arguments)
            XCTAssertEqual(denied["ok"], false, "\(arguments)")
        }
        XCTAssertTrue(h.store.designerJobs.isEmpty)
    }

    func testReadOnlyJobHarnessCannotUseItsConfiguredAppsOrLocalShell() async throws {
        _ = try await start(approval: true)
        let job = try XCTUnwrap(h.store.designerJobs.first)
        let plan = try h.store.designerDraftPlan(for: job.request)
        XCTAssertEqual(plan.context.accessMode, .readOnly)
        let flags = AssistantHarnessAccess.codex(for: plan.context).arguments
        for flag in ["--ignore-user-config", "--no-subagents", "shell_tool", "apps", "plugins", "computer_use", "image_generation"] {
            XCTAssertTrue(flags.contains(flag), flag)
        }
        XCTAssertTrue(AssistantHarnessAccess.claude(for: plan.context).arguments.contains("--strict-mcp-config"))
    }
}

extension DesignerJobRuntimeTests {
    func testMeteredDraftPassesApprovedSpendingLimitToHarness() async throws {
        h.store.providerGroups = [
            DetectedProviderGroup(provider: "Anthropic", harnessName: "Claude", authSummary: "", models: [
                DetectedModel(id: "claude-test", label: "Claude Test", harnessId: "claude")
            ])
        ]
        let response = try await start(approval: true, extra: ["max_spend_usd": 0.5])
        XCTAssertEqual(response["ok"], true)
        let job = try XCTUnwrap(h.store.designerJobs.first)
        let plan = try h.store.designerDraftPlan(for: job.request)
        let flags = AssistantHarnessAccess.claude(for: plan.context).arguments
        XCTAssertTrue(flags.joined(separator: " ").contains("--max-budget-usd 0.5"))
        XCTAssertTrue(job.pendingApproval?.summary.contains("0.5") == true)
        let changed = try await start(approval: true, extra: ["max_spend_usd": 1.25])
        XCTAssertEqual(changed["ok"], false)
    }
}

extension DesignerJobTests {
    func testJobProgressReconnectAndFinalDraftAreBoundToTheProjectThread() async throws {
        let engine = SlowDesigner()
        let harness = try ToolHarness(assistantEngine: engine)
        defer { harness.cleanUp() }
        let brief = await harness.call(.designerBrief, [
            "project": "demo", "request_id": "start", "outcomes": ["Improve keyboard access"]
        ], origin: .mcp)
        let thread = try XCTUnwrap(brief.body["thread_id"])
        harness.store.providerGroups = [
            DetectedProviderGroup(provider: "OpenAI", harnessName: "Codex", authSummary: "", models: [
                DetectedModel(id: "gpt-test", label: "Test", harnessId: "codex")
            ])
        ]
        let receipt = await harness.call(.designerDelegate, [
            "project": "demo", "thread_id": thread, "brief_revision": 1,
            "task": "Review the header", "request_id": "review", "acceptance_tests": ["Check focus"]
        ], origin: .mcp)
        let id = try XCTUnwrap(receipt.body["job_id"], receipt.body.jsonString)
        for _ in 0..<300 where await engine.calls == 0 { try await Task.sleep(for: .milliseconds(5)) }
        let snapshot = await harness.call(.designerProgress, [
            "project": "demo", "job_id": id, "cursor": 0, "limit": 1
        ], origin: .mcp, live: false)
        XCTAssertEqual(snapshot.body["state"], "running")
        XCTAssertEqual(snapshot.body["has_more"], true)
        XCTAssertEqual(snapshot.body["next_cursor"], 1)
        XCTAssertEqual(snapshot.body["events"]?.arrayValue?.count, 1)
        XCTAssertEqual(snapshot.body["pending_approval"], .null)
        let denied = await harness.call(.designerProgress, [
            "project": "demo", "job_id": id, "thread_id": "different"
        ], origin: .mcp)
        XCTAssertTrue(denied.isError)
        await engine.answer()
        for _ in 0..<300 where harness.store.designerJobs.first?.state != .completed {
            try await Task.sleep(for: .milliseconds(5))
        }
        let final = await harness.call(.designerProgress, [
            "project": "demo", "job_id": id, "cursor": 1
        ], origin: .mcp)
        XCTAssertEqual(final.body["result"], "Draft")
        XCTAssertEqual(final.body["state"], "completed")
        XCTAssertEqual(final.body["events"]?.arrayValue?.first?["cursor"], 2)
        try harness.store.changeDesignerJob(try XCTUnwrap(id.textValue)) { $0.publicationPending = true }
        try harness.store.reconcileDesignerJobs()
        let events = try harness.store.designerThread(projectID: "demo", threadID: XCTUnwrap(thread.textValue)).events
        XCTAssertEqual(events.filter { $0.jobID == id.textValue && $0.message == "Draft" }.count, 1)
    }
}

extension DesignerJobRuntimeTests {
    private func rollout(_ mode: String? = nil, request: String = "change", project: String = "demo",
                         origin: StudioToolOrigin = .cli, confirm: Bool = true, live: Bool = true) async throws -> ToolValue {
        let id = try XCTUnwrap(StudioCapabilityID(rawValue: mode == nil ? "designer_rollout" : "designer_rollout_set"))
        var args: [String: ToolValue] = ["project": .string(project)]
        if let mode {
            args["mode"] = .string(mode)
            args["request_id"] = .string(request)
        }
        return await h.call(id, args, origin: origin, confirmed: confirm, live: live).body
    }

    func testDrainingFinishesTheAcceptedJobButRefusesNewWorkAndRetainsTheReceipt() async throws {
        let old = try await start()
        let id = try XCTUnwrap(old["job_id"]?.textValue)
        try await waitForStart()
        let drain = try await rollout("drain")
        XCTAssertEqual(drain["mode"], "drain")
        XCTAssertEqual(drain["unfinished"], 1)
        let retry = try await start()
        XCTAssertEqual(retry, old)
        let denied = try await start("second")
        XCTAssertEqual(denied["ok"], false)
        XCTAssertTrue(denied["error"]?.textValue?.contains("drain") == true)
        await engine.answer()
        for _ in 0..<300 where threads.delivered.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(threads.delivered[id], "Draft")
        let status = try await rollout(live: false)
        XCTAssertEqual(status["unfinished"], 0)
        XCTAssertEqual(status["accepting_jobs"], false)
        XCTAssertEqual(status["metrics"]?["unique_jobs"], 1)
        XCTAssertEqual(status["metrics"]?["replayed_jobs"], 1)
        XCTAssertEqual(status["metrics"]?["duplicate_dispatches"], 0)
        XCTAssertEqual(status["metrics"]?["cost_per_accepted_revision_usd"], .null)
        XCTAssertNotNil(status["metrics"]?["median_seconds_to_draft"]?.textValue)
        XCTAssertFalse(status.jsonString.contains("Review the header"))
        let observer = StudioStore.isolated(persistence: h.store.persistence)
        observer.loadPersistedState()
        prepare(observer)

        let next = DesignerJobRequest(
            project: "demo", thread: "header", caller: "CLI", requestID: "offline",
            task: "Draft", revision: 1, acceptance: [], requiresApproval: false, timeout: 60, maxSpendUSD: nil)
        XCTAssertThrowsError(try observer.delegateDesignerJob(next)) { error in
            XCTAssertTrue(error.localizedDescription.contains("drain"))
        }
    }

    func testStopBlocksUnpublishedLegacyResultsOnNextLaunch() async throws {
        _ = try await start(approval: true)
        let first = try XCTUnwrap(h.store.designerJobs.first)
        try h.store.changeDesignerJob(first.id) { job in
            job.result = "Unpublished"
            job.publicationPending = true
            job.end(.completed, "Draft ready.")
        }
        let status = try await rollout()
        XCTAssertEqual(status["unfinished"], 1)
        XCTAssertEqual(status["metrics"]?["publication_pending"], 1)
        let stopped = try await rollout("stop", live: false)
        XCTAssertEqual(stopped["unfinished"], 0)
        let observer = StudioStore.isolated(persistence: h.store.persistence)
        observer.loadPersistedState()
        prepare(observer)
        try observer.reconcileDesignerJobs()
        XCTAssertTrue(threads.delivered.isEmpty)
        XCTAssertEqual(observer.designerJobs.first?.state, .cancelled)
        XCTAssertNil(observer.designerJobs.first?.result)
    }

    func testStopCancelsRunningAndPendingWorkDiscardsLateAnswersAndDoesNotReopenOnReplay() async throws {
        _ = try await start()
        try await waitForStart()
        _ = try await start("second", approval: true)
        let approval = try XCTUnwrap(h.store.designerJobs.compactMap(\.pendingApproval).first)
        let stopped = try await rollout("stop", request: "shutdown")
        XCTAssertEqual(stopped["mode"], "stop")
        XCTAssertEqual(stopped["unfinished"], 0)
        XCTAssertEqual(stopped["metrics"]?["cancelled"], 2)
        XCTAssertThrowsError(try h.store.decideDesignerJob(approval, approve: true))
        let denied = try await start("third")
        XCTAssertEqual(denied["ok"], false)
        await engine.answer()
        for _ in 0..<200 where !h.store.designerJobWorkers.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(threads.delivered.isEmpty)
        XCTAssertTrue(try h.store.designerJobLedger.read().allSatisfy { $0.state == .cancelled && $0.result == nil })
        let opened = try await rollout("open", request: "restart")
        XCTAssertEqual(opened["mode"], "open")
        let retry = try await rollout("stop", request: "shutdown")
        XCTAssertEqual(retry["mode"], "open")
        XCTAssertEqual(retry["replayed"], true)
        let conflict = try await rollout("drain", request: "shutdown")
        XCTAssertEqual(conflict["ok"], false)
        let accepted = try await start("third", approval: true)
        XCTAssertEqual(accepted["ok"], true)
    }

    func testRolloutIsProjectScopedConfirmedAndUnavailableToTheAssistant() async throws {
        h.store.projects.append(GitHubProject(id: "other", name: "Other", designSystemId: "ferro-core", repos: []))
        let wrongProject = try await rollout("stop", project: "missing")
        XCTAssertEqual(wrongProject["ok"], false)
        let unconfirmed = try await rollout("stop", confirm: false)
        XCTAssertEqual(unconfirmed["confirmation_required"], true)
        let recursive = try await rollout("stop", origin: .assistant)
        XCTAssertEqual(recursive["ok"], false)
        let closed = try await rollout("stop", project: "other", live: false)
        XCTAssertEqual(closed["mode"], "stop")
        let own = try await rollout()
        XCTAssertEqual(own["mode"], "open")
        let accepted = try await start(approval: true)
        XCTAssertEqual(accepted["ok"], true)
        let other = try await rollout(project: "other")
        XCTAssertEqual(other["metrics"]?["unique_jobs"], 0)
    }
}

extension DesignerJobRuntimeTests {
    private func recordPilot(
        _ id: String, _ fields: [String: ToolValue], origin: StudioToolOrigin = .cli, confirm: Bool = true
    ) async throws -> ToolValue {
        let tool = try XCTUnwrap(StudioCapabilityID(rawValue: "designer_rollout_record"))
        let inputs: [String: ToolValue] = ["project": "demo", "request_id": .string(id)]
        return await h.call(tool, inputs.merging(fields) { _, value in value }, origin: origin, confirmed: confirm, live: false).body
    }

    func testPilotObservationsRemainScopedReplaySafelyAndSeparateMeasuredFromUnknown() async throws {
        let empty = try await rollout()
        XCTAssertEqual(empty["metrics"]?["pilot_samples"], 0)
        XCTAssertEqual(empty["metrics"]?["false_visual_alarms"], .null)
        let sample: [String: ToolValue] = [
            "cost_usd": 3, "accepted_revisions": 0, "duplicate_effects": 0, "wrong_project_writes": 0,
            "interrupted_jobs_recovered": 1, "false_visual_alarms": 2, "seconds_to_first_useful_recommendation": 9.5
        ]
        let first = try await recordPilot("initial", sample)
        XCTAssertEqual(first["metrics"]?["cost_per_accepted_revision_usd"], .null)
        XCTAssertEqual(first["mode"], "open")
        let replay = try await recordPilot("initial", sample)
        XCTAssertEqual(replay["replayed"], true)
        let changed = try await recordPilot("initial", ["false_visual_alarms": 3])
        XCTAssertEqual(changed["ok"], false)
        let second = try await recordPilot("next", [
            "cost_usd": 5, "accepted_revisions": 2, "seconds_to_first_useful_recommendation": 12.5
        ])
        XCTAssertEqual(second["ok"], true)
        let status = try await rollout(origin: .mcp)
        let metrics = try XCTUnwrap(status["metrics"])
        XCTAssertEqual(metrics["pilot_samples"], 2)
        XCTAssertEqual(metrics["unique_jobs"], 0)
        XCTAssertEqual(metrics["wrong_project_writes"], 0)
        XCTAssertEqual(metrics["interrupted_jobs_recovered"], 1)
        XCTAssertEqual(metrics["false_visual_alarms"], 2)
        XCTAssertEqual(metrics["duplicate_effects"], 0)
        XCTAssertEqual(metrics["median_seconds_to_first_useful_recommendation"], 11)
        XCTAssertEqual(metrics["cost_per_accepted_revision_usd"], 4)
        h.store.projects.append(GitHubProject(id: "other", name: "Other", designSystemId: "ferro-core", repos: []))
        let other = try await rollout(project: "other")
        XCTAssertEqual(other["metrics"]?["pilot_samples"], 0)
        XCTAssertEqual(other["metrics"]?["duplicate_effects"], .null)
    }

    func testPilotObservationsRequireExplicitConsentAndValidatedNumbers() async throws {
        let missing = try await recordPilot("initial", ["wrong_project_writes": 0], confirm: false)
        XCTAssertEqual(missing["confirmation_required"], true)
        let denied = try await recordPilot("initial", ["wrong_project_writes": 0], origin: .assistant)
        XCTAssertEqual(denied["ok"], false)
        let invalid: [[String: ToolValue]] = [
            [:], ["cost_usd": 5], ["accepted_revisions": 1], ["wrong_project_writes": -1], ["duplicate_effects": 0.5],
            ["false_visual_alarms": "invalid"], ["seconds_to_first_useful_recommendation": "NaN"]
        ]
        for input in invalid {
            let refused = try await recordPilot("initial", input)
            XCTAssertEqual(refused["ok"], false)
        }
        let status = try await rollout()
        XCTAssertEqual(status["metrics"]?["pilot_samples"], 0)
    }
}

extension DesignerJobRuntimeTests {
    private func expiredRequest() async throws -> (id: String, receipt: ToolValue, expiry: Date) {
        let original = try await start("expiry", approval: true)
        let id = try XCTUnwrap(original["job_id"]?.textValue)
        let live = try XCTUnwrap(h.store.designerJobs.first { $0.id == id })
        let approval = try XCTUnwrap(live.pendingApproval)
        let deadline = try XCTUnwrap(live.checkpoints.last?.timestamp)
        try h.store.changeDesignerJob(id) { job in
            job.pendingApproval = DesignerJobApproval(id: approval.id, jobID: id, summary: approval.summary,
                                                       expiresAt: deadline, scope: approval.scope, request: approval.request)
        }
        return (id, original, deadline)
    }

    func testExpiredApprovalProgressIsReadOnlyStableAndCannotDispatch() async throws {
        let (id, original, _) = try await expiredRequest()
        let file = h.root.appendingPathComponent("designer-jobs/index.json")
        let bytes = try Data(contentsOf: file)
        let args: [String: ToolValue] = ["project":"demo", "job_id":.string(id), "cursor":1]
        let result = await h.call(.designerProgress, args, origin: .cli, live: false).body
        XCTAssertEqual(result["state"], "interrupted")
        XCTAssertTrue(result["message"]?.textValue?.contains("expired") == true)
        XCTAssertEqual(result["pending_approval"], .null)
        XCTAssertEqual(result["events"]?.arrayValue?.count, 1)
        XCTAssertEqual(result["next_cursor"], 2)
        let same = await h.call(.designerProgress, args, origin: .mcp).body
        XCTAssertEqual(result, same)
        let resumed = await h.call(.designerProgress, args.merging(["cursor":2]) { _, new in new }, origin: .cli).body
        XCTAssertEqual(resumed["events"], [])
        XCTAssertEqual(try Data(contentsOf: file), bytes, "Progress is a read-only tool")
        XCTAssertThrowsError(try h.store.controlDesignerJob(id: id, command: .pause))
        let replay = try await start("expiry", approval: true)
        XCTAssertEqual(replay, original)
        let saved = try JSONDecoder().decode(DesignerJobLedger.Records.self, from: Data(contentsOf: file))
        XCTAssertEqual(saved.jobs.first?.state, .interrupted)
        XCTAssertEqual(saved.jobs.first?.checkpoints.count, 2)
        let after = await h.call(.designerProgress, args, origin: .mcp).body
        XCTAssertEqual(after, result)
        let calls = await engine.calls
        XCTAssertEqual(calls, 0)
    }

    func testExpiredApprovalOnReloadLeavesOtherApprovalsAlone() async throws {
        _ = try await start("other", approval: true)
        let (id, _, deadline) = try await expiredRequest()
        let displayed = try XCTUnwrap(h.store.designerJobs.first { $0.id == id })
        XCTAssertEqual(displayed.resolvingApproval(at: deadline.addingTimeInterval(-1)).state, .waitingForApproval)
        let expired = displayed.resolvingApproval(at: deadline)
        XCTAssertEqual(expired.state, .interrupted)
        XCTAssertNil(expired.pendingApproval)
        XCTAssertEqual(expired.checkpoints.last?.timestamp, deadline)
        XCTAssertEqual(expired.resolvingApproval(at: deadline.addingTimeInterval(1)), expired)
        let restarted = StudioStore.isolated(persistence: h.store.persistence)
        restarted.loadPersistedState()
        prepare(restarted)
        let restored = try XCTUnwrap(restarted.designerJobs.first { $0.id == id })
        XCTAssertEqual(restored.state, .interrupted)
        XCTAssertNil(restored.pendingApproval)
        XCTAssertTrue(restored.message.contains("expired"))
        XCTAssertEqual(restarted.designerJobs.compactMap(\.pendingApproval).count, 1)
        try restarted.reconcileDesignerJobs()
        try restarted.reconcileDesignerJobs()
        let saved = try JSONDecoder().decode(DesignerJobLedger.Records.self,
                                             from: Data(contentsOf: h.root.appendingPathComponent("designer-jobs/index.json")))
        XCTAssertEqual(saved.jobs.first { $0.id == id }, restored)
        XCTAssertEqual(saved.jobs.compactMap(\.pendingApproval).count, 1)
        let calls = await engine.calls
        XCTAssertEqual(calls, 0)
    }
}
