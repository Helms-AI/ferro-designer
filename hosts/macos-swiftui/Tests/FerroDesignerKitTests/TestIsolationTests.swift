import XCTest
@testable import FerroDesignerKit

/// The tests must stay away from the person who runs them: their data folder, their saved sign-ins,
/// their command line tools, their browser and the network.
///
/// A store or a service built with its defaults uses the live ones. So a test builds a store only
/// through `StudioStore.isolated`, and builds a live service only with the parts it names.
///
/// The first tests read the test sources, because a default is silent: nothing else fails when a
/// test forgets one. The last tests start an isolated store and check what it reaches.
final class TestIsolationTests: XCTestCase {
    // MARK: What a test may not write

    /// The one file that may call `StudioStore.init`.
    private static let storeFactoryFile = "IsolatedStudio.swift"
    /// This file names what is forbidden, so it does not read itself.
    private static let thisFile = "TestIsolationTests.swift"

    /// A live service, and the parts a test must name when it builds one.
    /// The default of each of these parts reaches something of the person.
    private struct LiveService {
        let name: String
        let parts: [String]
        /// One of these must be named too. Empty when there is no such choice.
        var oneOf: [String] = []
        let reach: String
    }

    private static let liveServices: [LiveService] = [
        LiveService(name: "AuditLogger", parts: ["fileURL:"], reach: "writes the audit log in the real data folder"),
        LiveService(name: "DiskPersistenceStore", parts: ["rootURL:"], reach: "reads and writes the real data folder"),
        LiveService(
            name: "WebConnectorRegistryBridge", parts: ["configDirectory:", "mdmPolicyURL:", "vault:"],
            reach: "reads the real connector accounts, the managed policy file and the Keychain"
        ),
        LiveService(
            name: "LiveConnectorService", parts: ["processRunner:", "registry:"], oneOf: ["access:", "urlOpener:"],
            reach: "runs real command line tools, reads the real connector accounts and opens the browser"
        ),
        LiveService(
            name: "MobbinBridgeService", parts: ["registry:"], oneOf: ["transport:", "http:"],
            reach: "reads the real connector accounts and searches Mobbin over the network"
        ),
        LiveService(
            name: "LiveGitHubService", parts: ["processRunner:", "searchRoots:"],
            reach: "runs the real gh and looks for checkouts in the home folder"
        ),
        LiveService(name: "LiveAssistantEngine", parts: ["processRunner:"], reach: "runs a real model"),
        LiveService(name: "LiveHarnessAssetGenerator", parts: ["processRunner:"], reach: "runs a real model"),
        LiveService(
            name: "LiveHarnessDiscoveryService", parts: ["configRootURL:", "probeOllama:"],
            reach: "reads the home folder and asks Ollama"
        ),
        LiveService(name: "LiveRepoRecommendationService", parts: ["assistantEngine:"], reach: "runs a real model"),
        LiveService(
            name: "LiveClaudeDesignDiscoveryService", parts: ["claudeRootURL:", "processRunner:"],
            reach: "reads the home folder and runs the real claude"
        ),
        LiveService(name: "LiveStorageSyncService", parts: ["iCloudRootURL:"], reach: "writes into iCloud Drive"),
    ]

    /// Live parts that no test may build or read at all.
    private static let neverInATest: [String: String] = [
        "WorkspaceURLOpener(": "opens the browser",
        "SecretStorage.process": "uses the Keychain unless a variable is set",
        "PublicDesignMarkdownLibrary()": "fetches from the network",
        "LiveHeadlessStudio(": "builds a store with every live service",
    ]

    // MARK: Reading the test sources

    private struct Source {
        let name: String
        let code: String

        /// "File.swift:12", so a failure says where to look.
        func place(of index: String.Index) -> String {
            "\(name):\(code.utf8[..<index].reduce(into: 1) { line, byte in if byte == 0x0A { line += 1 } })"
        }
    }

    /// One call written in a test source.
    private struct Call {
        let place: String
        /// The text between the parentheses. Nil when the closing one was not found.
        let arguments: String?
        /// The text from the start of the function around the call to the call.
        let lead: String
    }

    private func sources() throws -> [Source] {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let files = try XCTUnwrap(FileManager.default.enumerator(at: tests, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != Self.thisFile }
        XCTAssertGreaterThan(files.count, 40, "the scan must read both test targets")
        return try files.map { Source(name: $0.lastPathComponent, code: try String(contentsOf: $0, encoding: .utf8)) }
    }

    /// Every call of `callee` in `source`. `(?<![\w.])` keeps `Other.callee(` and longer names out.
    private func calls(of callee: String, in source: Source) throws -> [Call] {
        let code = source.code
        let pattern = try NSRegularExpression(pattern: #"(?<![\w.])"# + NSRegularExpression.escapedPattern(for: callee) + #"\("#)
        return pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap { match in
            guard let opening = Range(match.range, in: code) else { return nil }
            let function = code.range(of: "func ", options: .backwards, range: code.startIndex..<opening.lowerBound)
            return Call(
                place: source.place(of: opening.lowerBound),
                arguments: Self.closingParenthesis(in: code, from: opening.upperBound).map { String(code[opening.upperBound..<$0]) },
                lead: String(code[(function?.lowerBound ?? code.startIndex)..<opening.lowerBound])
            )
        }
    }

    /// The ")" that closes a call whose "(" ends at `start`. Parentheses inside a string do not count.
    private static func closingParenthesis(in code: String, from start: String.Index) -> String.Index? {
        var depth = 1
        var inString = false
        var index = start
        while index < code.endIndex {
            switch (code[index], inString) {
            case ("\\", true): index = code.index(after: index)
            case ("\"", _): inString.toggle()
            case ("(", false): depth += 1
            case (")", false):
                depth -= 1
                if depth == 0 { return index }
            default: break
            }
            guard index < code.endIndex else { return nil }
            index = code.index(after: index)
        }
        return nil
    }

    /// The places where `service` is built without one of its parts, each with what is missing.
    private func builtWithDefaults(_ service: LiveService, in all: [Source]) throws -> [String] {
        try all.flatMap { try calls(of: service.name, in: $0) }.compactMap { (call: Call) -> String? in
            guard let arguments = call.arguments else { return "\(call.place) could not be read" }
            var missing = service.parts.filter { !arguments.contains($0) }
            if !service.oneOf.isEmpty, !service.oneOf.contains(where: { arguments.contains($0) }) {
                missing.append(service.oneOf.joined(separator: " or "))
            }
            return missing.isEmpty ? nil : "\(call.place) needs \(missing.joined(separator: ", "))"
        }
    }

    // MARK: The test sources

    func testOnlyTheIsolatedFactoryBuildsAStore() throws {
        let built = try sources()
            .filter { $0.name != Self.storeFactoryFile }
            .flatMap { try calls(of: "StudioStore", in: $0) }
            .map(\.place)
        XCTAssertEqual(built, [], "Build the store with StudioStore.isolated(persistence:) instead")
    }

    func testATestNamesEachPartOfALiveServiceThatReachesThePerson() throws {
        let all = try sources()
        for service in Self.liveServices {
            XCTAssertEqual(
                try builtWithDefaults(service, in: all), [],
                "\(service.name) with its defaults \(service.reach). Name the parts, or use a double"
            )
        }
    }

    func testNoTestUsesAPartThatIsAlwaysLive() throws {
        let all = try sources()
        for (text, reach) in Self.neverInATest.sorted(by: { $0.key < $1.key }) {
            let used = all.flatMap { source in
                source.code.ranges(of: text).map { source.place(of: $0.lowerBound) }
            }
            XCTAssertEqual(used, [], "\(text) \(reach)")
        }
    }

    /// A tool call that names no data folder goes to the real one, and to the app if it is open.
    func testEveryToolCallFromOutsideNamesItsDataFolder() throws {
        let all = try sources()
        for entry in ["StudioToolRouter.execute", "StudioCommandExecutor.execute"] {
            let unnamed = try all.flatMap { try calls(of: entry, in: $0) }
                .filter { !($0.lead + ($0.arguments ?? "")).contains("data_dir") }
                .map(\.place)
            XCTAssertEqual(unnamed, [], "\(entry) without data_dir uses the real data folder")
        }
    }

    /// A tool call that finds no open app builds a store. In a test that store must be an isolated one.
    func testEveryRoutedToolCallNamesItsHeadlessStudio() throws {
        let unnamed = try sources().flatMap { try calls(of: "StudioToolRouter.execute", in: $0) }
            .filter { $0.arguments?.contains("headless:") != true }
            .map(\.place)
        XCTAssertEqual(unnamed, [], "Pass headless: IsolatedHeadlessStudio()")
    }

    /// The built command line program is the live one. Only the contained runner may start it.
    func testOnlyTheContainedRunnerStartsTheCommandLineProgram() throws {
        let located = try sources()
            .filter { $0.name != "ContainedCommandLine.swift" }
            .flatMap { source in
                source.code.ranges(of: #"appendingPathComponent("ferro-designer")"#).map { source.place(of: $0.lowerBound) }
            }
        XCTAssertEqual(located, [], "Run the program with ContainedCommandLine")
    }

    func testTheScanReadsCallsAsTheyAreWritten() throws {
        let sample = Source(name: "Sample.swift", code: """
        func testOne() {
            let a = StudioStore(persistence: p)
            let b = StudioStore.isolated(persistence: p)
            let c: StudioStore
            let d = AuditLogger()
            let e = AuditLogger(fileURL: url)
        }
        func testTheRunningStudioStore() {
            let arguments = ["data_dir": root.path]
            let f = LiveGitHubService(
                processRunner: Scripted(answer: "a ) in a string \\" and ("),
                searchRoots: [home(for: "x")]
            )
            let g = LiveGitHubService(processRunner: runner)
            let h = LiveConnectorService(processRunner: runner, registry: registry)
            run(StudioToolRouter.execute(.dsGet, arguments: arguments, bridge: bridge))
        }
        """)

        XCTAssertEqual(try calls(of: "StudioStore", in: sample).map(\.place), ["Sample.swift:2"])
        XCTAssertEqual(try builtWithDefaults(Self.liveServices[0], in: [sample]), ["Sample.swift:5 needs fileURL:"])

        let gitHub = try XCTUnwrap(Self.liveServices.first { $0.name == "LiveGitHubService" })
        XCTAssertEqual(try builtWithDefaults(gitHub, in: [sample]), ["Sample.swift:14 needs searchRoots:"])
        let connectors = try XCTUnwrap(Self.liveServices.first { $0.name == "LiveConnectorService" })
        XCTAssertEqual(try builtWithDefaults(connectors, in: [sample]), ["Sample.swift:15 needs access: or urlOpener:"])

        let routed = try XCTUnwrap(try calls(of: "StudioToolRouter.execute", in: sample).first)
        XCTAssertEqual(routed.arguments, ".dsGet, arguments: arguments, bridge: bridge")
        XCTAssertTrue(routed.lead.contains("data_dir"), "the lead starts at the function around the call")
        XCTAssertFalse(routed.lead.contains("testOne"))
    }

    // MARK: What an isolated store reaches

    private func throwawayFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ferro-isolated-\(UUID().uuidString)", isDirectory: true)
    }

    @MainActor
    func testAnIsolatedStoreKeepsEverythingInItsOwnFolder() throws {
        let root = throwawayFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = StudioStore.isolated(persistence: DiskPersistenceStore(rootURL: root))

        XCTAssertEqual(store.auditLogger.fileURL.path, root.appendingPathComponent("audit.jsonl").path)
        XCTAssertTrue(store.webConnectorRegistry.configDirectory.path.hasPrefix(root.path))
        XCTAssertTrue(store.secretStore is InMemorySecretStore)
        XCTAssertFalse(store.urlOpener is WorkspaceURLOpener)
        XCTAssertNil(store.processRunner.resolveExecutable("gh"), "no command line tool may be found")
    }

    /// Starting a store reads the sign-in, the harnesses and the design sources. None of it may leave the folder.
    @MainActor
    func testStartingAnIsolatedStoreFindsNoToolAndNoAccount() async throws {
        let root = throwawayFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let opener = RecordedPageOpener()
        let store = StudioStore.isolated(persistence: DiskPersistenceStore(rootURL: root), urlOpener: opener)
        await store.bootstrap()
        defer { store.stopWorkspaceWatcher() }

        XCTAssertEqual(store.githubUser, "")
        XCTAssertEqual(store.availableRepos.count, 0)
        XCTAssertEqual(store.detectedHarnessIDs, [])
        XCTAssertEqual(store.discoveredClaudeSystems.count, 0)
        XCTAssertEqual(opener.opened, [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("audit.jsonl").path))
    }

    // MARK: The headless path

    /// Hands out isolated stores and records what the router asked for.
    private final class RecordingHeadlessStudio: HeadlessStudioBuilding, @unchecked Sendable {
        struct Request: Equatable {
            let dataFolder: String
            let connectorsFolder: String?
        }

        @MainActor private(set) var requests: [Request] = []

        @MainActor
        func makeStore(coreBridge: FerroCoreBridge, persistence: DiskPersistenceStore, connectorsDirectory: URL?) -> StudioStore {
            requests.append(Request(dataFolder: persistence.rootURL.path, connectorsFolder: connectorsDirectory?.path))
            return IsolatedHeadlessStudio().makeStore(coreBridge: coreBridge, persistence: persistence, connectorsDirectory: connectorsDirectory)
        }
    }

    @MainActor
    func testAToolCallWithNoOpenAppRunsInTheStoreOfTheGivenStudio() async throws {
        let root = throwawayFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let data = root.appendingPathComponent("data", isDirectory: true)
        let connectors = root.appendingPathComponent("connectors", isDirectory: true)
        let studio = RecordingHeadlessStudio()

        let listed = await StudioToolRouter.execute(
            .connectorList, arguments: StudioToolArguments(strings: ["data_dir": data.path, "connectors_dir": connectors.path]),
            origin: .cli, clientName: "test", allowances: StudioToolAllowances(), bridge: FerroCoreBridge(binaryURL: nil), headless: studio
        )
        XCTAssertFalse(listed.isError, listed.json)
        let palette = await StudioToolRouter.execute(
            .studioSetPalette, arguments: StudioToolArguments(strings: ["palette": "cobalt", "data_dir": data.path]),
            origin: .cli, clientName: "test", allowances: StudioToolAllowances(), bridge: FerroCoreBridge(binaryURL: nil), headless: studio
        )
        XCTAssertFalse(palette.isError, palette.json)

        XCTAssertEqual(studio.requests, [
            .init(dataFolder: data.path, connectorsFolder: connectors.path),
            .init(dataFolder: data.path, connectorsFolder: nil),
        ])
        XCTAssertEqual(DiskPersistenceStore(rootURL: data).loadSettings().paletteID, .cobalt, "the call ran in that store")
    }
}
