import XCTest
@testable import FerroDesignerKit

/// Finds the named harness commands and records how each was started.
final class RecordingHarnessRunner: ProcessRunning, @unchecked Sendable {
    struct Launch: Equatable {
        let executable: String
        let arguments: [String]
        /// The variables added to the ones the harness inherits.
        let environment: [String: String]
    }

    private let lock = NSLock()
    private let installed: Set<String>
    private var seen: [Launch] = []

    init(installed: Set<String>) { self.installed = installed }

    var launches: [Launch] { lock.withLock { seen } }

    func resolveExecutable(_ name: String) -> String? { installed.contains(name) ? "/bin/\(name)" : nil }

    func run(executable: String, args: [String], environment: [String: String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
        lock.withLock { seen.append(Launch(executable: executable, arguments: args, environment: environment)) }
        return ProcessResult(exitCode: 0, stdout: "Done.", stderr: "")
    }
}

/// Reports a fixed set of models.
struct FixedHarnessDiscovery: HarnessDiscovering {
    let groups: [DetectedProviderGroup]

    func discover() async -> HarnessDiscoverySnapshot {
        HarnessDiscoverySnapshot(detectedHarnessIDs: ["claude"], configuredMcpServerNames: [], providerGroups: groups, ollamaReachable: false)
    }
}

@MainActor
final class AssistantModelMenuTests: XCTestCase {
    private let efforts = ["low", "medium", "high", "xhigh", "max"]

    private func context(_ run: AssistantModelRun? = nil) -> AssistantContext {
        var context = AssistantContext(screen: .designSystem, executionMode: .autoParallel, palette: .resolve(.ferro))
        context.modelRun = run
        return context
    }

    private func pair(_ flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    /// Writes one `models-v1` report and returns what discovery makes of it.
    private func discover(source: String, models: String) async throws -> HarnessDiscoverySnapshot {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-models-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("models-v1"), withIntermediateDirectories: true)
        let report = #"{"timestamp": 1, "result": {"source": "\#(source)", "status": "reported", "models": [\#(models)]}}"#
        try Data(report.utf8).write(to: root.appendingPathComponent("models-v1/report.json"))
        return await LiveHarnessDiscoveryService(configRootURL: root, probeOllama: false).discover()
    }

    private let claudeReport = """
    {"id": "default", "resolvedId": "claude-opus-5-6", "effort": {"status": "reported", "values": ["low", "high"]}},
    {"id": "opus", "resolvedId": "claude-opus-5-6", "effort": {"status": "reported", "values": ["low", "high"]}},
    {"id": "fable", "resolvedId": "claude-fable-5-2"},
    {"id": "sonnet", "resolvedId": "claude-sonnet-5-6"},
    {"id": "haiku", "resolvedId": "claude-haiku-5-5"},
    {"id": "claude-opus-5-5", "resolvedId": "claude-opus-5-5"},
    {"id": "claude-fable-5", "resolvedId": "claude-fable-5"},
    {"id": "claude-haiku-4-5-20251001", "resolvedId": "claude-haiku-4-5-20251001"},
    {"id": "claude-opus-4-10", "resolvedId": "claude-opus-4-10"},
    {"id": "claude-opus-4-9", "resolvedId": "claude-opus-4-9"}
    """

    // MARK: What a turn runs

    func testAChosenClaudeModelRunsUnderItsOwnNameAtTheChosenEffort() async throws {
        let model = DetectedModel(id: "claude-opus-4-6", label: "Claude Opus 4.6", harnessId: "claude", effortValues: efforts)
        let run = try XCTUnwrap(AssistantModelRun(model: model, chosenEffort: "high"))
        XCTAssertEqual(run, AssistantModelRun(harness: .claude, modelID: "claude-opus-4-6", effort: "high"))

        let runner = RecordingHarnessRunner(installed: ["claude", "codex"])
        let engine = LiveAssistantEngine(processRunner: runner)
        _ = await engine.respond(prompt: "hi", modelID: model.id, modelLabel: model.label, context: context(run))
        _ = await engine.respondStreaming(prompt: "hi", modelID: model.id, modelLabel: model.label, context: context(run)) { _ in }

        XCTAssertEqual(runner.launches.count, 2)
        for launch in runner.launches {
            XCTAssertEqual(launch.executable, "/bin/claude")
            XCTAssertEqual(pair("--model", in: launch.arguments), "claude-opus-4-6", "not the newest Opus")
            XCTAssertEqual(pair("--effort", in: launch.arguments), "high")
        }
    }

    func testAModelRunsOnTheHarnessThatReportedItWhateverItsName() async throws {
        let model = DetectedModel(id: "codex-mini", label: "codex-mini", harnessId: "codex", effortValues: ["low", "high"], defaultEffort: "low")
        let run = try XCTUnwrap(AssistantModelRun(model: model, chosenEffort: "high"))
        let runner = RecordingHarnessRunner(installed: ["claude", "codex"])
        let engine = LiveAssistantEngine(processRunner: runner)
        _ = await engine.respond(prompt: "hi", modelID: model.id, modelLabel: model.label, context: context(run))

        let launch = try XCTUnwrap(runner.launches.first)
        XCTAssertEqual(launch.executable, "/bin/codex")
        XCTAssertEqual(pair("-m", in: launch.arguments), "codex-mini")
        XCTAssertEqual(pair("--effort", in: launch.arguments), "high")
    }

    func testAModelWhoseHarnessIsMissingFailsInsteadOfRunningOnAnother() async throws {
        let model = DetectedModel(id: "gpt-6.3-astra", label: "GPT-6.3 Astra", harnessId: "codex")
        let run = try XCTUnwrap(AssistantModelRun(model: model))
        let runner = RecordingHarnessRunner(installed: ["claude"])
        let engine = LiveAssistantEngine(processRunner: runner)
        let result = await engine.respond(prompt: "hi", modelID: model.id, modelLabel: model.label, context: context(run))

        XCTAssertEqual(result, .failure(.failed("Codex is not installed, so gpt-6.3-astra cannot run. Choose another model.")))
        XCTAssertEqual(runner.launches, [], "Claude must not answer for a Codex model")
    }

    func testEffortIsPassedOnlyWhenTheModelReportsIt() throws {
        let plain = DetectedModel(id: "claude-haiku-4-5-20251001", label: "Claude Haiku 4.5", harnessId: "claude")
        XCTAssertNil(try XCTUnwrap(AssistantModelRun(model: plain, chosenEffort: "high")).effort)
        XCTAssertEqual(try XCTUnwrap(AssistantModelRun(model: plain, chosenEffort: "high")).commandArguments, ["--model", "claude-haiku-4-5-20251001"])

        let graded = DetectedModel(id: "gpt-6-luna", label: "GPT-6 Luna", harnessId: "codex", effortValues: ["low", "high"], defaultEffort: "low")
        XCTAssertNil(try XCTUnwrap(AssistantModelRun(model: graded, chosenEffort: "ultra")).effort, "an effort the model does not list")
        XCTAssertNil(try XCTUnwrap(AssistantModelRun(model: graded)).effort, "no choice leaves the harness at its default")
        XCTAssertEqual(try XCTUnwrap(AssistantModelRun(model: graded, chosenEffort: "high")).commandArguments, ["-m", "gpt-6-luna", "--effort", "high"])
    }

    func testAModelTheAssistantCannotLaunchHasNoRun() {
        XCTAssertNil(AssistantModelRun(model: DetectedModel(id: "gemini-4-neon", label: "Gemini 4 Neon", harnessId: "gemini-cli")))
        XCTAssertNil(AssistantHarness(harnessID: "gemini-cli"))
        XCTAssertNil(AssistantHarness(detectionSource: "gemini.list-models"))
        XCTAssertEqual(AssistantHarness(detectionSource: "claude.initialize"), .claude)
        XCTAssertEqual(AssistantHarness(detectionSource: "codex.debug.models"), .codex)
        XCTAssertEqual(AssistantHarness(detectionSource: "ollama.tags"), .ollama)
    }

    func testAModelNoHarnessReportedIsPlacedByItsName() async {
        XCTAssertEqual(AssistantModelRun.inferred(modelID: "gpt-6.3-astra").harness, .codex)
        XCTAssertEqual(AssistantModelRun.inferred(modelID: "qwen2.5:7b").harness, .ollama)
        XCTAssertEqual(AssistantModelRun.inferred(modelID: "claude-opus-5-5").harness, .claude)
        XCTAssertEqual(AssistantModelRun.inferred(modelID: "").harness, .claude)

        // With no model at all the first installed harness answers, as before.
        let runner = RecordingHarnessRunner(installed: ["claude"])
        _ = await LiveAssistantEngine(processRunner: runner).respond(prompt: "hi", modelID: "", modelLabel: "", context: context())
        XCTAssertEqual(pair("--model", in: runner.launches.first?.arguments ?? []), "sonnet")
        XCTAssertNil(pair("--effort", in: runner.launches.first?.arguments ?? []))

        let codexOnly = RecordingHarnessRunner(installed: ["codex"])
        _ = await LiveAssistantEngine(processRunner: codexOnly).respond(prompt: "hi", modelID: "", modelLabel: "", context: context())
        XCTAssertEqual(codexOnly.launches.first?.executable, "/bin/codex")

        let none = RecordingHarnessRunner(installed: [])
        let result = await LiveAssistantEngine(processRunner: none).respond(prompt: "hi", modelID: "", modelLabel: "", context: context())
        XCTAssertEqual(result, .failure(.noHarnessInstalled))
    }

    // MARK: What the menu lists

    func testTheMenuListsEachModelOnceNewestFirstUnderAReadableName() async throws {
        let snapshot = try await discover(source: "claude.initialize", models: claudeReport)
        let models = try XCTUnwrap(snapshot.providerGroups.first { $0.provider == "Anthropic" }).models

        XCTAssertEqual(models.map(\.label), [
            "Claude Opus 5.6", "Claude Sonnet 5.6", "Claude Haiku 5.5", "Claude Opus 5.5", "Claude Fable 5.2",
            "Claude Fable 5", "Claude Opus 4.10", "Claude Opus 4.9", "Claude Haiku 4.5"
        ])
        XCTAssertEqual(models.map(\.id), [
            "claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5", "claude-opus-5-5", "claude-fable-5-2",
            "claude-fable-5", "claude-opus-4-10", "claude-opus-4-9", "claude-haiku-4-5-20251001"
        ], "each entry is the model that runs")
        XCTAssertEqual(models[0].tag, "Default")
        XCTAssertEqual(models[0].aliases, ["opus"])
        XCTAssertEqual(models[0].effortValues, ["low", "high"])
        XCTAssertEqual(models[4].aliases, ["fable"])
        XCTAssertEqual(models[2].tag, "Fast")
    }

    func testOtherProvidersAreAlsoNewestFirst() async throws {
        let snapshot = try await discover(source: "codex.debug.models", models: """
        {"id": "gpt-5.6-luna"}, {"id": "gpt-6-sol"}, {"id": "gpt-6.10-astra"}, {"id": "gpt-6.9-astra"}, {"id": "gpt-6-astra"}
        """)
        XCTAssertEqual(snapshot.providerGroups.first?.models.map(\.label), [
            "GPT-6.10 Astra", "GPT-6.9 Astra", "GPT-6 Astra", "GPT-6 Sol", "GPT-5.6 Luna"
        ])
    }

    func testGeminiIsNotOffered() async throws {
        let snapshot = try await discover(source: "gemini.list-models", models: #"{"id": "gemini-4-neon"}"#)
        XCTAssertEqual(snapshot.providerGroups, [], "no harness of the Assistant's can run a Gemini model")
        XCTAssertFalse(StudioStore.routableProviderIDs.contains { $0.contains("gemini") })
    }

    func testEffortLevelsReadAsWords() {
        XCTAssertEqual(["low", "medium", "high", "xhigh", "max", "none", "persistent"].map(AssistantModelRun.effortLabel), [
            "Low", "Medium", "High", "Extra high", "Max", "None", "Persistent"
        ])
    }

    // MARK: What the store chooses

    private func anthropic() -> [DetectedProviderGroup] {
        [DetectedProviderGroup(provider: "Anthropic", harnessName: "Claude Code", authSummary: "", models: [
            DetectedModel(id: "claude-opus-5-6", label: "Claude Opus 5.6", tag: "Default", harnessId: "claude", effortValues: efforts, aliases: ["opus"]),
            DetectedModel(id: "claude-fable-5-2", label: "Claude Fable 5.2", harnessId: "claude", effortValues: efforts, aliases: ["fable"]),
            DetectedModel(id: "claude-haiku-4-5-20251001", label: "Claude Haiku 4.5", tag: "Fast", harnessId: "claude")
        ])]
    }

    func testASavedShortNameStillSelectsItsModel() async throws {
        let h = try ToolHarness(harnessDiscovery: FixedHarnessDiscovery(groups: anthropic()))
        defer { h.cleanUp() }
        h.store.selectedModelID = "fable"
        h.store.aiEffort = "max"
        await h.store.refreshHarnesses()

        XCTAssertEqual(h.store.selectedModelID, "claude-fable-5-2", "the short name becomes the model it stood for")
        XCTAssertEqual(h.store.selectedModelDisplay, "Claude Fable 5.2")
        XCTAssertEqual(h.store.aiEffort, "max", "the chosen effort stays")

        let result = await h.call(.modelSelect, ["model": "opus", "effort": "high"])
        XCTAssertFalse(result.isError)
        XCTAssertEqual(h.store.selectedModelID, "claude-opus-5-6")
    }

    func testTheTurnCarriesTheChosenModelAndEffortToTheEngine() async throws {
        let assistant = ScriptedAssistant([AssistantReply(text: "Done.", modelLabel: "Test")])
        let h = try ToolHarness(assistantEngine: assistant, harnessDiscovery: FixedHarnessDiscovery(groups: anthropic()))
        defer { h.cleanUp() }
        await h.store.refreshHarnesses()
        h.store.selectModel(try XCTUnwrap(h.store.providerGroups.first?.models[1]))
        h.store.setModelEffort("xhigh")
        h.store.navigate(to: .designSystem)
        h.store.aiInput = "make the accent warmer"
        h.store.submitAssistantPrompt()
        for _ in 0..<500 where h.store.isAssisting { try await Task.sleep(nanoseconds: 10_000_000) }

        XCTAssertEqual(
            assistant.contexts.first?.modelRun,
            AssistantModelRun(harness: .claude, modelID: "claude-fable-5-2", effort: "xhigh")
        )
    }

    func testARoutedModelThatIsNotTheChosenOneKeepsItsOwnEffort() async throws {
        let h = try ToolHarness(harnessDiscovery: FixedHarnessDiscovery(groups: anthropic()))
        defer { h.cleanUp() }
        await h.store.refreshHarnesses()
        h.store.selectModel(try XCTUnwrap(h.store.providerGroups.first?.models[1]))
        h.store.setModelEffort("xhigh")

        let other = ResolvedDispatchTarget(
            specialty: .uiDesignEye, route: nil, providerId: "claude", model: h.store.providerGroups[0].models[0],
            modelID: "claude-opus-5-6", modelLabel: "Claude Opus 5.6", usedFallback: false
        )
        XCTAssertEqual(h.store.modelRun(for: other), AssistantModelRun(harness: .claude, modelID: "claude-opus-5-6", effort: nil))
        XCTAssertEqual(other.modelRun, AssistantModelRun(harness: .claude, modelID: "claude-opus-5-6", effort: nil))
    }

    // MARK: What the composer shows

    func testTheComposerShowsEffortLevelsAsWords() throws {
        let adapter = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FerroDesigner/FerroUIAdapter.swift"), encoding: .utf8)
        XCTAssertTrue(adapter.contains("AssistantModelRun.effortLabel(eff)"))
        XCTAssertFalse(adapter.contains("eff.capitalized"), "xhigh must not read as Xhigh")
    }
}
