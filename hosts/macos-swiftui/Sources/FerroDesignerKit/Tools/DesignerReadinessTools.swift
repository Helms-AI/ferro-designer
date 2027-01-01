import Foundation

/// Ferro ACP 0.1.0 returns a final receipt, not a live session handle.
private struct ACPReceipt: Decodable {
    struct Delivery: Decodable {
        let operationId: String
        let rpcIdJson: String
        let method: String
        let status: String
        let rawFrame: String
    }

    struct Frame: Decodable {
        struct Result: Decodable { let stopReason: String }
        let jsonrpc: String
        let id: Int
        let result: Result
        let error: ToolValue?
    }

    struct Observation: Decodable {
        let sessionId: String
        let seq: Int
        let kind: String
        let text: String
    }

    let schemaVersion: Int
    let contractId: String
    let receipt: Delivery
    let combinedText: String
    let observations: [Observation]

    static func check(_ output: String) -> Int? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard output.utf8.count <= 64 * 1024,
              let turn = try? decoder.decode(Self.self, from: Data(output.utf8)),
              turn.schemaVersion == 1, turn.contractId == "@ferro/acp-transport@1",
              !turn.receipt.operationId.isEmpty, turn.receipt.method == "session/prompt",
              turn.receipt.status == "delivered",
              let frame = try? decoder.decode(Frame.self, from: Data(turn.receipt.rawFrame.utf8)),
              frame.jsonrpc == "2.0", frame.error == nil, frame.result.stopReason == "end_turn",
              String(frame.id) == turn.receipt.rpcIdJson,
              let first = turn.observations.first, !first.sessionId.isEmpty,
              turn.observations.count >= 2,
              turn.observations.enumerated().allSatisfy({ index, event in
                  event.seq == index + 1 && event.sessionId == first.sessionId &&
                  event.kind == "agent_message_chunk" && !event.text.isEmpty
              }),
              turn.observations.map(\.text).joined() == turn.combinedText else { return nil }
        return turn.observations.count
    }
}

private struct ACPReadiness: Encodable {
    enum State: String, Encodable {
        case unavailable, unsupported, installed
        case failed = "scripted_failed", verified = "scripted_verified"
    }

    let state: State
    var observations = 0
    let liveSessionVerified = false
    let liveChecksOutstanding = ["initialize", "session/new", "streaming", "session/cancel", "session/request_permission"]

    static func check(runner: any ProcessRunning, scripted: Bool) async throws -> Self {
        let command = ProcessInfo.processInfo.environment["FERRO_ACP_BIN"] ?? "ferro-acp"
        let leaf = URL(fileURLWithPath: command).lastPathComponent
        guard command == "ferro-acp" || (command.hasPrefix("/") && ["ferro-acp", "ferro-acp-macos-arm64"].contains(leaf))
        else { return Self(state: .unsupported) }
        guard let path = runner.resolveExecutable(command) else { return Self(state: .unavailable) }
        try Task.checkCancellation()
        let version = await runner.run(executable: path, args: ["--version"], timeoutSeconds: 5)
        guard !version.timedOut, version.exitCode == 0,
              version.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "ferro-acp 0.1.0 (@ferro/acp-transport@1)"
        else { return Self(state: .unsupported) }
        guard scripted else { return Self(state: .installed) }
        try Task.checkCancellation()
        // Never pass project content or a caller-supplied prompt, harness, mode or working directory.
        let result = await runner.run(executable: path, args: [
            "prompt", "--harness", "opencode", "--text", "Designer readiness", "--mode", "scripted", "--json"
        ], timeoutSeconds: 5)
        guard !result.timedOut, result.exitCode == 0, let count = ACPReceipt.check(result.stdout) else {
            return Self(state: .failed)
        }
        return Self(state: .verified, observations: count)
    }
}

public enum DesignerReadinessTools: StudioToolModule {
    public static let tools: [StudioTool] = [
        StudioTool(StudioCapabilityDescriptor(
            id: .designerReadiness, cliVerb: "designer", cliSubverb: "readiness", category: "projects",
            summary: "Check the optional local ACP CLI and AI Studio integration status. No model call or live session.",
            mutatesDisk: false, inputProperties: [
                "scripted": ToolInput.flag("Verify a fixed offline ACP fixture in the supported release"),
                "project": ToolInput.text("Project owning job_id"),
                "job_id": ToolInput.text("Optional job to reference in a local progress handoff"),
                "thread_id": ToolInput.text("Optional thread assertion for that job")
            ]
        )) { context in
            let args = context.arguments
            var handoff: ToolValue = ["tool": "designer_progress", "required_inputs": ["project", "job_id"]]
            if args["project"] != nil || args["job_id"] != nil || args["thread_id"] != nil {
                _ = try context.project()
                let progress = try DesignerJobTools.progress(context)
                handoff = ["tool": "designer_progress", "arguments": [
                    "project": progress.fields["project"] ?? .null,
                    "thread_id": progress.fields["thread_id"] ?? .null,
                    "job_id": progress.fields["job_id"] ?? .null, "cursor": 0
                ]]
            }
            let check = try await ACPReadiness.check(runner: context.store.processRunner, scripted: args.bool("scripted") ?? false)
            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            let acp = try JSONDecoder().decode(ToolValue.self, from: encoder.encode(check))
            return [
                "route": "direct", "acp": acp,
                "ai_studio": ["state": "prototype_only", "events_sent": 0,
                              "reason": "No verified live AI Studio event provider is connected."],
                "handoff": handoff
            ]
        }
    ]
}
