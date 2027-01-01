import XCTest
@testable import FerroDesignerKit

/// A `claude` of some age: it refuses the first option it does not know, as the real one does,
/// and answers a call it knows. No model runs.
private final class ClaudeOfSomeAge: ProcessRunning, @unchecked Sendable {
    struct Launch: Equatable {
        let arguments: [String]
        let lineByLine: Bool
    }

    /// Every option a call of the generator can carry.
    static let everyOption: Set<String> = [
        "--no-session-persistence", "--output-format", "--verbose", "--include-partial-messages",
        "--safe-mode", "--strict-mcp-config", "--disable-slash-commands", "--tools", "--model"
    ]

    private let lock = NSLock()
    private var seen: [Launch] = []
    private let known: Set<String>
    private let answer: String
    private let failure: ProcessResult?

    /// - Parameters:
    ///   - unknown: The options this `claude` is too old to know.
    ///   - answer: The answer of a call it knows.
    ///   - failure: How a call it knows ends, when it is to fail.
    init(unknown: Set<String> = [], answer: String, failure: ProcessResult? = nil) {
        known = Self.everyOption.subtracting(unknown)
        self.answer = answer
        self.failure = failure
    }

    var launches: [Launch] { lock.withLock { seen } }

    func resolveExecutable(_ name: String) -> String? { name == "claude" ? "/bin/claude" : nil }

    private func refusal(of arguments: [String]) -> ProcessResult? {
        guard let option = arguments.first(where: { $0.hasPrefix("--") && !known.contains($0) }) else { return nil }
        return ProcessResult(exitCode: 1, stdout: "", stderr: "error: unknown option '\(option)'\n")
    }

    func run(
        executable: String, args: [String], environment: [String: String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval
    ) async -> ProcessResult {
        lock.withLock { seen.append(Launch(arguments: args, lineByLine: false)) }
        if let refused = refusal(of: args) { return refused }
        return failure ?? ProcessResult(exitCode: 0, stdout: answer, stderr: "")
    }

    func runStreaming(
        executable: String, args: [String], environment: [String: String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval,
        onStdoutLine: @escaping @Sendable (String) -> Void
    ) async -> ProcessResult {
        lock.withLock { seen.append(Launch(arguments: args, lineByLine: true)) }
        if let refused = refusal(of: args) { return refused }
        if let failure { return failure }
        var rest = Substring(answer)
        while !rest.isEmpty {
            onStdoutLine(Self.line(["type": "stream_event", "event": ["type": "content_block_delta", "delta": ["type": "text_delta", "text": String(rest.prefix(29))]]]))
            rest = rest.dropFirst(29)
        }
        onStdoutLine(Self.line(["type": "result", "result": answer]))
        return ProcessResult(exitCode: 0, stdout: "", stderr: "")
    }

    private static func line(_ object: [String: Any]) -> String {
        String(decoding: (try? JSONSerialization.data(withJSONObject: object)) ?? Data(), as: UTF8.self)
    }
}

private final class DraftCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var drafts: Int { lock.withLock { count } }

    func add(_ draft: ForgeDraft) { lock.withLock { count += 1 } }
}

/// Asset Forge asks `claude` without the person's own setup, and steps down for a `claude` too old for that.
final class ForgeLeanClaudeCallTests: XCTestCase {
    private let answer = """
    {"kind":"scene3d","title":"Slab","summary":"A slab.","cameraPosition":[3,2,5],"autoRotate":false,
     "scaffold":[{"name":"slab","shape":"box","width":1,"height":0.2,"depth":1,"position":[0,0.1,0]}],
     "geometry":[{"name":"slab","rotationDeg":[0,0,0],"chamfer":0.05}],
     "materials":[{"name":"slab","colorHex":"#112233","metalness":0.2,"roughness":0.6,"emissiveHex":null,"emissiveIntensity":0,"opacity":1}]}
    """

    private let pieces = ["--output-format", "stream-json", "--verbose", "--include-partial-messages"]

    private func generate(with claude: ClaudeOfSomeAge, drafts: DraftCount = DraftCount()) async -> Result<ForgeAsset, ForgeGenerationError> {
        let request = ForgeGenerationRequest(prompt: "a slab", modelID: "claude-sonnet-5-5", providerLabel: "Claude Sonnet", palette: .resolve(.ferro))
        return await LiveHarnessAssetGenerator(processRunner: claude, timeoutSeconds: 5).generate(request, onDraft: drafts.add)
    }

    func testACurrentClaudeIsAskedOnceWithoutThePersonsSetup() async throws {
        let claude = ClaudeOfSomeAge(answer: answer)
        let drafts = DraftCount()

        let asset = try await generate(with: claude, drafts: drafts).get()

        XCTAssertEqual(asset.title, "Slab")
        XCTAssertEqual(claude.launches, [
            .init(arguments: ["-p", "--no-session-persistence"] + pieces + ["--safe-mode", "--tools", "", "--model", "sonnet"], lineByLine: true)
        ])
        XCTAssertGreaterThan(drafts.drafts, 0, "the asset is built while the answer arrives")
    }

    func testAClaudeThatDoesNotKnowSafeModeIsAskedAgainWithoutServersAndSkills() async throws {
        let claude = ClaudeOfSomeAge(unknown: ["--safe-mode"], answer: answer)
        let drafts = DraftCount()

        let asset = try await generate(with: claude, drafts: drafts).get()

        XCTAssertEqual(asset.title, "Slab")
        XCTAssertEqual(claude.launches, [
            .init(arguments: ["-p", "--no-session-persistence"] + pieces + ["--safe-mode", "--tools", "", "--model", "sonnet"], lineByLine: true),
            .init(
                arguments: ["-p", "--no-session-persistence"] + pieces + ["--strict-mcp-config", "--disable-slash-commands", "--tools", "", "--model", "sonnet"],
                lineByLine: true
            )
        ])
        XCTAssertGreaterThan(drafts.drafts, 0, "the second call still answers in pieces")
    }

    func testAClaudeThatKnowsNoOptionForASmallerSetupStillAnswersInPieces() async throws {
        let claude = ClaudeOfSomeAge(unknown: ["--safe-mode", "--strict-mcp-config", "--disable-slash-commands"], answer: answer)
        let drafts = DraftCount()

        let asset = try await generate(with: claude, drafts: drafts).get()

        XCTAssertEqual(asset.title, "Slab")
        XCTAssertEqual(claude.launches.count, 3)
        XCTAssertEqual(claude.launches.last, .init(arguments: ["-p", "--no-session-persistence"] + pieces + ["--tools", "", "--model", "sonnet"], lineByLine: true))
        XCTAssertGreaterThan(drafts.drafts, 0)
    }

    func testAClaudeThatOnlyLacksThePiecesKeepsTheSmallSetup() async throws {
        let claude = ClaudeOfSomeAge(unknown: ["--include-partial-messages"], answer: answer)
        let drafts = DraftCount()

        let asset = try await generate(with: claude, drafts: drafts).get()

        XCTAssertEqual(asset.title, "Slab")
        XCTAssertEqual(claude.launches.last, .init(arguments: ["-p", "--no-session-persistence", "--safe-mode", "--tools", "", "--model", "sonnet"], lineByLine: false))
        XCTAssertEqual(claude.launches.count, 2)
        XCTAssertEqual(drafts.drafts, 0, "an answer in one piece has no draft")
    }

    func testAnOldClaudeIsAskedDownToThePlainCall() async throws {
        let claude = ClaudeOfSomeAge(
            unknown: ["--include-partial-messages", "--safe-mode", "--strict-mcp-config", "--disable-slash-commands"], answer: answer
        )

        let asset = try await generate(with: claude).get()

        XCTAssertEqual(asset.title, "Slab")
        XCTAssertEqual(claude.launches.last, .init(arguments: ["-p", "--no-session-persistence", "--tools", "", "--model", "sonnet"], lineByLine: false))
        XCTAssertEqual(claude.launches.count, 4, "one call for each option it refuses, then the one it knows")
    }

    func testAnErrorOfACallClaudeKnowsIsNotAskedAgain() async {
        let claude = ClaudeOfSomeAge(answer: answer, failure: ProcessResult(exitCode: 1, stdout: "", stderr: "Not logged in · Please run /login\n"))

        let result = await generate(with: claude)

        XCTAssertEqual(result, .failure(.harnessFailed("Not logged in · Please run /login")))
        XCTAssertEqual(claude.launches.count, 1, "an error that names no option is the person's to see")
    }

    func testAnErrorAfterAStepDownIsTheErrorOfTheLastCall() async {
        let claude = ClaudeOfSomeAge(unknown: ["--safe-mode"], answer: answer, failure: ProcessResult(exitCode: 2, stdout: "", stderr: "model overloaded\n"))

        let result = await generate(with: claude)

        XCTAssertEqual(result, .failure(.harnessFailed("model overloaded")), "the person sees why the run failed, not the refused option")
        XCTAssertEqual(claude.launches.count, 2)
    }
}
