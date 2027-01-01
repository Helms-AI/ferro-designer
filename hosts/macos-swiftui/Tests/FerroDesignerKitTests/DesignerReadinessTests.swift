import XCTest
@testable import FerroDesignerKit

private struct ACPCheckRunner: ProcessRunning {
    let receipt: String?
    var version = "ferro-acp 0.1.0 (@ferro/acp-transport@1)"
    func resolveExecutable(_ name: String) -> String? { receipt == nil ? nil : "/test/ferro-acp" }

    func run(executable: String, args: [String], environment: [String: String], stdinData: Data?,
             cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
        if args == ["--version"] { return ProcessResult(exitCode: 0, stdout: version, stderr: "") }
        XCTAssertEqual(args, ["prompt","--harness","opencode","--text","Designer readiness","--mode","scripted","--json"])
        XCTAssertNil(stdinData)
        return ProcessResult(exitCode: 0, stdout: receipt ?? "", stderr: "")
    }
}

@MainActor
final class DesignerReadinessTests: XCTestCase {
    private let receipt = #"""
    {"schema_version":1,"contract_id":"@ferro/acp-transport@1","receipt":{"operation_id":"cli-op-1","rpc_id_json":"3","method":"session/prompt","status":"delivered","raw_frame":"{\"jsonrpc\":\"2.0\",\"id\":3,\"result\":{\"stopReason\":\"end_turn\"}}"},"combined_text":"private fixture","observations":[{"session_id":"test","seq":1,"kind":"agent_message_chunk","text":"private "},{"session_id":"test","seq":2,"kind":"agent_message_chunk","text":"fixture"}]}
    """#

    private func check(_ runner: any ProcessRunning, args: [String: ToolValue] = ["scripted":true]) async throws -> ToolValue {
        let tool = try XCTUnwrap(StudioCapabilityCatalog.descriptor(mcpToolName: "designer_readiness"))
        XCTAssertEqual(tool.cliSubverb, "readiness")
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let store = StudioStore.isolated(persistence: h.store.persistence, processRunner: runner)
        store.loadPersistedState()
        let dispatcher = StudioToolDispatcher(store: store, isLiveApp: false)
        let result = await dispatcher.execute(tool.id, arguments: .init(args), origin: .mcp)
        return try XCTUnwrap(ToolValue(json: result.json))
    }

    func testAbsentOrUnsupportedPartnerLeavesDirectRouteAndNoLiveProvider() async throws {
        let missing = try await check(ACPCheckRunner(receipt:nil))
        XCTAssertEqual(missing["acp"]?["state"], "unavailable")
        XCTAssertEqual(missing["route"], "direct")
        XCTAssertEqual(missing["ai_studio"]?["state"], "prototype_only")
        XCTAssertEqual(missing["ai_studio"]?["events_sent"], 0)
        XCTAssertEqual(missing["handoff"]?["tool"], "designer_progress")
        let unsupported = try await check(ACPCheckRunner(receipt: receipt, version: "ferro-acp 5"))
        XCTAssertEqual(unsupported["acp"]?["state"], "unsupported")
        let unprobed = try await check(ACPCheckRunner(receipt:receipt), args: [:])
        XCTAssertEqual(unprobed["acp"]?["state"], "installed")
        let wrong = try await check(ACPCheckRunner(receipt:nil), args: ["project":"demo","job_id":"missing"])
        XCTAssertEqual(wrong["ok"], false)
    }

    func testReceiptConfirmsOnlyOrderedScriptedChunksAndRpcCorrelation() async throws {
        let scripted = try await check(ACPCheckRunner(receipt: receipt))
        XCTAssertEqual(scripted["acp"]?["state"], "scripted_verified", scripted.jsonString)
        XCTAssertEqual(scripted["acp"]?["observations"], 2)
        XCTAssertEqual(scripted["acp"]?["live_session_verified"], false)
        XCTAssertFalse(scripted.jsonString.contains("private fixture"))
        for (word, replacement) in [("end_turn","cancelled"),("delivered","failed"),("cli-op-1",""),
                                    (#""seq":2"#,#""seq":4"#),("private fixture","mixed"),
                                    (#""rpc_id_json":"3""#,#""rpc_id_json":"2""#),
                                    (#""session_id":"test","seq":2"#,#""session_id":"other","seq":2"#)] {
            let result = try await check(ACPCheckRunner(receipt: receipt.replacingOccurrences(of: word, with: replacement)))
            XCTAssertEqual(result["acp"]?["state"], "scripted_failed", word)
            XCTAssertEqual(result["route"], "direct")
        }
    }

    func testReleasedScriptedCLIIfConfigured() async throws {
        guard ProcessInfo.processInfo.environment["FERRO_ACP_BIN"] != nil else { throw XCTSkip("Supply released ACP CLI.") }
        let result = try await check(LiveProcessRunner())
        XCTAssertEqual(result["acp"]?["state"], "scripted_verified", result.jsonString)
        XCTAssertEqual(result["acp"]?["live_session_verified"], false)
    }
}

extension DesignerReadinessTests {
    func testProgressHandoffIsScopedReproducibleAndExcludesContent() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let tool = try XCTUnwrap(StudioCapabilityCatalog.descriptor(mcpToolName: "designer_readiness"))
        let request = DesignerJobRequest(project: "demo", thread: "thread", caller: "mcp", requestID: "local",
                                         task: "private task", revision: 1, acceptance: [], requiresApproval: true,
                                         timeout: 30, maxSpendUSD: 0)
        let scope = DesignerJobScope(systemID: "ferro-core", systemVersion: "1", decision: 1,
                                     model: "local", harness: "local", directorReview: true)
        var job = DesignerJob(id: UUID().uuidString, request: request, scope: scope)
        job.record(.queued, "private message")
        _ = try h.store.designerJobLedger.update { $0.append(job) }
        let args: [String: ToolValue] = ["project": "demo", "job_id": .string(job.id)]
        let result = await h.call(tool.id, args, origin: .mcp, live: false)
        XCTAssertFalse(result.body.jsonString.contains("private"))
        guard case .object(let next)? = result.body["handoff"]?["arguments"] else {
            return XCTFail(result.body.jsonString)
        }
        let progress = await h.call(.designerProgress, next, origin: .mcp, live: false)
        XCTAssertEqual(progress.body["job_id"], .string(job.id))
        XCTAssertEqual(progress.body["next_cursor"], 1)
        let other = await h.call(tool.id, args.merging(["thread_id": "other"]) { _, value in value }, origin: .mcp)
        XCTAssertTrue(other.isError)
    }
}
