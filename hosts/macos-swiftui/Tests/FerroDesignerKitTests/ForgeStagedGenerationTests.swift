import XCTest
@testable import FerroDesignerKit

/// A `claude` command that prints scripted lines. No model runs.
private final class ScriptedClaude: ProcessRunning, @unchecked Sendable {
    struct Launch: Equatable {
        let arguments: [String]
        let input: String
        /// True when the generator asked for the lines as they arrive.
        let lineByLine: Bool
    }

    private let lock = NSLock()
    private var seen: [Launch] = []
    private let lines: [String]
    private let lineByLineEnd: ProcessResult
    private let inOnePiece: ProcessResult

    /// - Parameters:
    ///   - lines: What a run that reports line by line prints.
    ///   - lineByLineEnd: How that run ends.
    ///   - inOnePiece: What a run to the end gives.
    init(
        lines: [String] = [],
        lineByLineEnd: ProcessResult = ProcessResult(exitCode: 0, stdout: "", stderr: ""),
        inOnePiece: ProcessResult = ProcessResult(exitCode: 1, stdout: "", stderr: "not scripted")
    ) {
        self.lines = lines
        self.lineByLineEnd = lineByLineEnd
        self.inOnePiece = inOnePiece
    }

    var launches: [Launch] { lock.withLock { seen } }

    func resolveExecutable(_ name: String) -> String? { name == "claude" ? "/bin/claude" : nil }

    func run(
        executable: String, args: [String], environment: [String: String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval
    ) async -> ProcessResult {
        record(args, stdinData, lineByLine: false)
        return inOnePiece
    }

    func runStreaming(
        executable: String, args: [String], environment: [String: String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval,
        onStdoutLine: @escaping @Sendable (String) -> Void
    ) async -> ProcessResult {
        record(args, stdinData, lineByLine: true)
        for line in lines { onStdoutLine(line) }
        return lineByLineEnd
    }

    private func record(_ arguments: [String], _ input: Data?, lineByLine: Bool) {
        let launch = Launch(arguments: arguments, input: String(decoding: input ?? Data(), as: UTF8.self), lineByLine: lineByLine)
        lock.withLock { seen.append(launch) }
    }
}

/// Keeps every draft a generation reports, in order.
private final class DraftLog: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [ForgeDraft] = []

    var drafts: [ForgeDraft] { lock.withLock { kept } }

    func add(_ draft: ForgeDraft) { lock.withLock { kept.append(draft) } }
}

/// Generation in stages: what the model is asked for, and what the generator makes of its answer
/// while the answer arrives and once it is whole.
final class ForgeStagedGenerationTests: XCTestCase {
    private let answer = """
    {"kind":"scene3d","title":"Desk Lamp","summary":"A lamp with a warm glow.","cameraPosition":[3,2,5],"autoRotate":false,
     "scaffold":[
       {"name":"base","shape":"cylinder","height":0.2,"radius":0.8,"position":[0,0.1,0]},
       {"name":"shade","shape":"cone","height":0.6,"radius":0.5,"position":[0.4,2.3,0]}],
     "geometry":[
       {"name":"base","rotationDeg":[0,0,0],"chamfer":0.0},
       {"name":"shade","rotationDeg":[0,0,-30],"chamfer":0.0}],
     "materials":[
       {"name":"base","colorHex":"#20242c","metalness":0.9,"roughness":0.3,"emissiveHex":null,"emissiveIntensity":0,"opacity":1},
       {"name":"shade","colorHex":"#f2a33a","metalness":0.1,"roughness":0.6,"emissiveHex":"#ffb347","emissiveIntensity":0.8,"opacity":0.9}]}
    """

    private var lamp: ForgeSceneSpec {
        ForgeSceneSpec(cameraPosition: [3, 2, 5], autoRotate: false, parts: [
            ForgeScenePart(
                name: "base", shape: .cylinder, height: 0.2, radius: 0.8, position: [0, 0.1, 0], rotationDeg: [0, 0, 0],
                colorHex: "#20242c", metalness: 0.9, roughness: 0.3, emissiveIntensity: 0, chamfer: 0, opacity: 1
            ),
            ForgeScenePart(
                name: "shade", shape: .cone, height: 0.6, radius: 0.5, position: [0.4, 2.3, 0], rotationDeg: [0, 0, -30],
                colorHex: "#f2a33a", metalness: 0.1, roughness: 0.6, emissiveHex: "#ffb347", emissiveIntensity: 0.8, chamfer: 0,
                opacity: 0.9
            )
        ])
    }

    private var request: ForgeGenerationRequest {
        ForgeGenerationRequest(prompt: "a desk lamp", modelID: "claude-sonnet-5-5", providerLabel: "Claude Sonnet", palette: .resolve(.ferro))
    }

    /// One line of `claude`'s stream that carries the next piece of the answer.
    private func piece(_ text: String) throws -> String {
        try event(["type": "content_block_delta", "delta": ["type": "text_delta", "text": text]])
    }

    /// One line of `claude`'s stream that carries an event of the model's own stream.
    private func event(_ event: [String: Any]) throws -> String {
        try line(["type": "stream_event", "event": event])
    }

    /// The line of `claude`'s stream that ends the run and carries the whole answer.
    private func end(_ text: String) throws -> String {
        try line(["type": "result", "result": text])
    }

    private func line(_ object: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    /// The answer as `claude` streams it: in pieces of `size` characters, then the line that ends the run.
    private func stream(_ text: String, inPiecesOf size: Int = 23, withEnd: Bool = true) throws -> [String] {
        var lines: [String] = []
        var rest = Substring(text)
        while !rest.isEmpty {
            lines.append(try piece(String(rest.prefix(size))))
            rest = rest.dropFirst(size)
        }
        return withEnd ? lines + [try end(text)] : lines
    }

    private func generate(
        with claude: ScriptedClaude, log: DraftLog = DraftLog()
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        await LiveHarnessAssetGenerator(processRunner: claude, timeoutSeconds: 5).generate(request, onDraft: log.add)
    }

    // MARK: What the model is asked for

    func testTheInstructionAsksForTheThreeStagesInOrder() throws {
        let instruction = LiveHarnessAssetGenerator.buildInstruction(prompt: "a desk lamp", palette: .resolve(.ferro), currentAsset: nil)

        let scaffold = try XCTUnwrap(instruction.range(of: #""scaffold":["#))
        let geometry = try XCTUnwrap(instruction.range(of: #""geometry":["#))
        let materials = try XCTUnwrap(instruction.range(of: #""materials":["#))
        XCTAssertLessThan(scaffold.lowerBound, geometry.lowerBound)
        XCTAssertLessThan(geometry.lowerBound, materials.lowerBound)
        XCTAssertTrue(instruction.contains("in this order"), "the model must be told that the order of the keys matters")
    }

    func testTheInstructionStillAsksForA2DAssetAsOneSVG() {
        let instruction = LiveHarnessAssetGenerator.buildInstruction(prompt: "a logo", palette: .resolve(.ferro), currentAsset: nil)

        XCTAssertTrue(instruction.contains(#""kind":"visual2d""#))
        XCTAssertTrue(instruction.contains(#""svg":"#))
    }

    func testTheExampleInTheInstructionIsAnAnswerTheGeneratorCanRead() throws {
        let instruction = LiveHarnessAssetGenerator.buildInstruction(prompt: "a desk lamp", palette: .resolve(.ferro), currentAsset: nil)
        let example = try XCTUnwrap(instruction.split(separator: "\n").first { $0.contains(#""scaffold":["#) })

        let asset = try XCTUnwrap(LiveHarnessAssetGenerator.decodePayload(from: String(example), prompt: "p", providerLabel: "l"))

        XCTAssertEqual(asset.kind, .scene3d)
        XCTAssertEqual(asset.scene3d?.parts.count, 1)
    }

    // MARK: An answer that is whole

    func testAnAnswerInStagesGivesTheWholeScene() throws {
        let asset = try XCTUnwrap(LiveHarnessAssetGenerator.decodePayload(from: answer, prompt: "a desk lamp", providerLabel: "Claude Sonnet"))

        XCTAssertEqual(asset.kind, .scene3d)
        XCTAssertEqual(asset.title, "Desk Lamp")
        XCTAssertEqual(asset.summary, "A lamp with a warm glow.")
        XCTAssertEqual(asset.prompt, "a desk lamp")
        XCTAssertEqual(asset.providerLabel, "Claude Sonnet")
        XCTAssertEqual(asset.scene3d, lamp)
        XCTAssertNil(asset.svgOrHtml)
    }

    func testAnAnswerInStagesInsideACodeFenceIsRead() throws {
        let asset = try XCTUnwrap(LiveHarnessAssetGenerator.decodePayload(from: "```json\n\(answer)\n```", prompt: "p", providerLabel: "l"))

        XCTAssertEqual(asset.scene3d, lamp)
    }

    func testAnAnswerInStagesWithNoNameGetsTheUsualNameAndSummary() throws {
        let bare = #"{"scaffold":[{"name":"slab","shape":"box"}],"geometry":[],"materials":[]}"#

        let asset = try XCTUnwrap(LiveHarnessAssetGenerator.decodePayload(from: bare, prompt: "a slab of stone", providerLabel: "l"))

        XCTAssertEqual(asset.title, "a slab of stone")
        XCTAssertEqual(asset.summary, "Generated live from your prompt.")
        XCTAssertEqual(asset.scene3d?.parts, [ForgeScenePart(name: "slab", shape: .box)])
    }

    func testAnAnswerInStagesWithNoPartIsNotAnAsset() {
        let empty = #"{"kind":"scene3d","title":"Nothing","scaffold":[],"geometry":[],"materials":[]}"#

        XCTAssertNil(LiveHarnessAssetGenerator.decodePayload(from: empty, prompt: "p", providerLabel: "l"))
    }

    func testASceneInOnePieceIsStillRead() throws {
        let onePiece = ##"{"kind":"scene3d","title":"Slab","summary":"A slab.","scene3d":{"autoRotate":false,"parts":[{"name":"slab","shape":"box","colorHex":"#112233"}]}}"##

        let asset = try XCTUnwrap(LiveHarnessAssetGenerator.decodePayload(from: onePiece, prompt: "p", providerLabel: "l"))

        XCTAssertEqual(asset.scene3d, ForgeSceneSpec(autoRotate: false, parts: [ForgeScenePart(name: "slab", shape: .box, colorHex: "#112233")]))
    }

    // MARK: An answer that arrives in pieces

    func testClaudeIsAskedToReportItsAnswerAsItArrives() async throws {
        let claude = ScriptedClaude(lines: try stream(answer))

        _ = await generate(with: claude)

        let launch = try XCTUnwrap(claude.launches.first)
        XCTAssertEqual(claude.launches.count, 1)
        XCTAssertTrue(launch.lineByLine)
        XCTAssertEqual(launch.arguments, [
            "-p", "--no-session-persistence", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
            "--safe-mode", "--tools", "", "--model", "sonnet"
        ])
        XCTAssertTrue(launch.input.contains("User request: a desk lamp"))
    }

    func testAFollowUpTellsClaudeTheAssetAtThePassItStartsFrom() async throws {
        let claude = ScriptedClaude(lines: try stream(answer))
        let before = ForgeAsset(id: "lamp", prompt: "a lamp", title: "Old Lamp", summary: "s", providerLabel: "t", kind: .scene3d, scene3d: lamp)
        var followUp = request
        followUp.prompt = "make the shade blue"
        followUp.currentAsset = before
        followUp.fromPass = .geometry

        _ = await LiveHarnessAssetGenerator(processRunner: claude, timeoutSeconds: 5).generate(followUp) { _ in }

        let input = try XCTUnwrap(claude.launches.first).input
        XCTAssertTrue(input.contains(LiveHarnessAssetGenerator.refinementContext(of: before, from: .geometry)), input)
        XCTAssertTrue(input.contains("pass v2 Live Geometry"), input)
        XCTAssertTrue(input.contains("User request: make the shade blue"))
    }

    func testTheAssetIsTheWholeAnswer() async throws {
        let result = await generate(with: ScriptedClaude(lines: try stream(answer)))

        let asset = try result.get()
        XCTAssertEqual(asset.title, "Desk Lamp")
        XCTAssertEqual(asset.scene3d, lamp)
        XCTAssertEqual(asset.providerLabel, "Claude Sonnet")
    }

    func testTheDraftGrowsStageByStageWhileTheAnswerArrives() async throws {
        let log = DraftLog()

        _ = await generate(with: ScriptedClaude(lines: try stream(answer)), log: log)

        let drafts = log.drafts
        var stages: [ForgePass] = []
        for stage in drafts.compactMap(\.stage) where stages.last != stage { stages.append(stage) }
        XCTAssertEqual(stages, [.scaffold, .geometry, .materials])
        XCTAssertEqual(drafts.map(\.parts.count), drafts.map(\.parts.count).sorted(), "no part goes away again")
        XCTAssertEqual(drafts.first?.progress, "v1 Spatial Scaffold")
        XCTAssertTrue(drafts.contains { $0.progress == "v1 Spatial Scaffold · 1 part" })
        XCTAssertTrue(drafts.contains { $0.progress == "v2 Live Geometry · 1 of 2 parts" })
        XCTAssertTrue(drafts.contains { $0.progress == "v3 PBR Maps · 1 of 2 parts" })
        XCTAssertEqual(drafts.last?.wholeScene, lamp)
        XCTAssertEqual(drafts.last?.isComplete, true)
    }

    func testADraftIsReportedOnlyWhenItChanged() async throws {
        let log = DraftLog()

        _ = await generate(with: ScriptedClaude(lines: try stream(answer, inPiecesOf: 3)), log: log)

        let drafts = log.drafts
        XCTAssertGreaterThan(drafts.count, 5)
        for (earlier, later) in zip(drafts, drafts.dropFirst()) {
            XCTAssertNotEqual(earlier, later)
        }
    }

    /// The kinds of line a real `claude` printed around the pieces of its answer, in the order it printed them.
    func testTheOtherLinesOfARealStreamChangeNeitherTheDraftsNorTheAsset() async throws {
        let thought: [String: Any] = ["type": "thinking", "thinking": "", "signature": "c2ln"]
        let before = [
            try line(["type": "system", "subtype": "hook_started", "hook_name": "SessionStart:startup"]),
            try line(["type": "system", "subtype": "hook_response", "hook_name": "SessionStart:startup", "exit_code": 0]),
            try line(["type": "system", "subtype": "init", "model": "claude-sonnet-5-6", "tools": ["mcp__notes__search"]]),
            try line(["type": "system", "subtype": "status", "status": "requesting"]),
            try event(["type": "message_start", "message": ["role": "assistant", "content": [String]()]]),
            try event(["type": "content_block_start", "index": 0, "content_block": ["type": "thinking", "thinking": "", "signature": ""]]),
            try line(["type": "system", "subtype": "thinking_tokens", "estimated_tokens": 50]),
            try event(["type": "content_block_delta", "index": 0, "delta": ["type": "thinking_delta", "thinking": "", "estimated_tokens": 50]]),
            try event(["type": "content_block_delta", "index": 0, "delta": ["type": "signature_delta", "signature": "c2ln"]]),
            try line(["type": "assistant", "message": ["role": "assistant", "content": [thought]]]),
            try event(["type": "content_block_stop", "index": 0]),
            try event(["type": "content_block_start", "index": 1, "content_block": ["type": "text", "text": ""]])
        ]
        let after = [
            try line(["type": "assistant", "message": ["role": "assistant", "content": [["type": "text", "text": answer]]]]),
            try event(["type": "content_block_stop", "index": 1]),
            try event(["type": "message_delta", "delta": ["stop_reason": "end_turn"], "usage": ["output_tokens": 2360]]),
            try event(["type": "message_stop"]),
            try line(["type": "rate_limit_event", "rate_limit_info": ["status": "allowed"]])
        ]
        let pieces = try stream(answer, withEnd: false)
        let plain = DraftLog()
        let real = DraftLog()

        _ = await generate(with: ScriptedClaude(lines: pieces + [try end(answer)]), log: plain)
        let result = await generate(with: ScriptedClaude(lines: before + pieces + after + [try end(answer)]), log: real)

        XCTAssertEqual(real.drafts, plain.drafts)
        XCTAssertEqual(try result.get().scene3d, lamp)
    }

    func testAnAnswerWhosePiecesAreNotFollowedByAnEndLineIsStillTheAsset() async throws {
        let result = await generate(with: ScriptedClaude(lines: try stream(answer, withEnd: false)))

        XCTAssertEqual(try result.get().scene3d, lamp)
    }

    func testA2DAnswerReportsNoDraft() async throws {
        let mark = #"{"kind":"visual2d","title":"Mark","summary":"A mark.","svg":"<svg xmlns='http://www.w3.org/2000/svg'><circle r='4'/></svg>"}"#
        let log = DraftLog()

        let result = await generate(with: ScriptedClaude(lines: try stream(mark)), log: log)

        XCTAssertEqual(try result.get().kind, .visual2d)
        XCTAssertEqual(log.drafts, [])
    }

    // MARK: An answer in one piece

    func testAnAnswerThatComesOnlyWithTheEndLineReportsNoDraft() async throws {
        let log = DraftLog()

        let result = await generate(with: ScriptedClaude(lines: [try end(answer)]), log: log)

        XCTAssertEqual(try result.get().scene3d, lamp)
        XCTAssertEqual(log.drafts, [], "an asset that is whole at once has no draft to show")
    }

    func testAClaudeThatCannotReportLineByLineIsAskedAgainForOnePiece() async throws {
        let old = ScriptedClaude(
            lineByLineEnd: ProcessResult(exitCode: 1, stdout: "", stderr: "error: unknown option '--include-partial-messages'"),
            inOnePiece: ProcessResult(exitCode: 0, stdout: answer, stderr: "")
        )
        let log = DraftLog()

        let result = await generate(with: old, log: log)

        XCTAssertEqual(try result.get().scene3d, lamp)
        XCTAssertEqual(old.launches.map(\.lineByLine), [true, false])
        XCTAssertEqual(old.launches.last?.arguments, ["-p", "--no-session-persistence", "--safe-mode", "--tools", "", "--model", "sonnet"])
        XCTAssertEqual(log.drafts, [])
    }

    // MARK: A run that fails

    func testARunThatFailsGivesItsErrorText() async {
        let broken = ScriptedClaude(lineByLineEnd: ProcessResult(exitCode: 2, stdout: "", stderr: "model overloaded\n"))

        let result = await generate(with: broken)

        XCTAssertEqual(result, .failure(.harnessFailed("model overloaded")))
        XCTAssertEqual(broken.launches.count, 1, "a failed run is not started again")
    }

    func testARunThatFailsAfterItGavePiecesGivesItsErrorTextNotAHalfAnswer() async throws {
        let cutOff = String(answer.prefix(answer.count / 2))
        let broken = ScriptedClaude(
            lines: try stream(cutOff, withEnd: false),
            lineByLineEnd: ProcessResult(exitCode: 1, stdout: "", stderr: "connection lost\n")
        )

        let result = await generate(with: broken)

        XCTAssertEqual(result, .failure(.harnessFailed("connection lost")), "the person must learn why the run stopped")
        XCTAssertEqual(broken.launches.count, 1, "a failed run is not started again")
    }

    func testARunThatTakesTooLongIsATimeout() async {
        let slow = ScriptedClaude(lineByLineEnd: ProcessResult(exitCode: 15, stdout: "", stderr: "", timedOut: true))

        let result = await generate(with: slow)

        XCTAssertEqual(result, .failure(.timeout))
    }

    func testARunThatPrintsNothingIsAnInvalidAnswer() async {
        let result = await generate(with: ScriptedClaude())

        XCTAssertEqual(result, .failure(.invalidPayload("claude returned empty output.")))
    }

    func testAnAnswerThatIsNoAssetIsAnInvalidAnswerAfterItsDraft() async throws {
        let cutOff = String(answer.prefix(answer.count / 2))

        let result = await generate(with: ScriptedClaude(lines: try stream(cutOff)))

        guard case .failure(.invalidPayload) = result else {
            return XCTFail("an answer that stops half way is not an asset, got \(result)")
        }
    }

    // MARK: A generator with no draft of its own

    func testAGeneratorThatOnlyAnswersInOnePieceReportsNoDraft() async throws {
        struct OnePiece: AssetGenerating {
            func generate(
                prompt: String, modelID: String, providerLabel: String, palette: ThemePalette, currentAsset: ForgeAsset?
            ) async -> Result<ForgeAsset, ForgeGenerationError> {
                .success(ForgeAsset(prompt: prompt, title: "Slab", summary: modelID, providerLabel: providerLabel, kind: .scene3d))
            }
        }
        let log = DraftLog()

        let asset = try await OnePiece().generate(request, onDraft: log.add).get()

        XCTAssertEqual(asset.prompt, "a desk lamp")
        XCTAssertEqual(asset.summary, "claude-sonnet-5-5")
        XCTAssertEqual(asset.providerLabel, "Claude Sonnet")
        XCTAssertEqual(log.drafts, [])
    }
}
