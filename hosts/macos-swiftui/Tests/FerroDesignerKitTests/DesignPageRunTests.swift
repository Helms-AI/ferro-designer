import XCTest
@testable import FerroDesignerKit

/// "Design this page": the assistant is told which page is on show and the order of the work,
/// and one command starts the run.
@MainActor
final class DesignPageRunTests: XCTestCase {
    private var h: ToolHarness!
    private var engine: ScriptedAssistant!
    private let repoName = "example-org/site"

    override func setUp() async throws {
        engine = ScriptedAssistant([AssistantReply(text: "On it.", modelLabel: "T")])
        h = try ToolHarness(assistantEngine: engine)
        let clone = h.root.appendingPathComponent("clone", isDirectory: true)
        try FileManager.default.createDirectory(at: clone, withIntermediateDirectories: true)
        h.store.projects[0].repos = [LinkedRepo(fullName: repoName, platformTarget: "web-react", syncPath: "tokens.css", localPath: clone.path)]
    }

    override func tearDown() async throws {
        h.store.stopLiveRepoPreviewSync()
        h.cleanUp()
    }

    /// App Designer on the repository. With `page`, the app runs and shows that page.
    private func showApplication(page: String? = nil) {
        h.store.navigate(to: .appDesigner)
        h.store.selectedPreviewRepoFullName = repoName
        guard let page else { return }
        h.store.liveRepoURL = URL(string: "http://localhost:5173/")
        h.store.liveRepoState = .running(url: h.store.liveRepoURL, pid: nil, command: "npm run dev")
        h.store.appDesigner.previewReport = DesignPreviewReport(
            side: .after, systemName: "Ferro Core", systemVersion: "1.0.0", pageIsLight: false,
            propertyCount: 0, changes: [], skippedPropertyNames: [], page: page
        )
    }

    private func waitForTheTurn() async throws {
        for _ in 0..<300 where h.store.isAssisting {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private var notices: [String] {
        h.store.messages.filter { !$0.isUser && $0.author == "Ferro Designer" }.map(\.text)
    }

    // MARK: - What the assistant is told

    func testTheScopeNamesThePageOnShowAndItsWidth() throws {
        showApplication(page: "/pricing")
        h.store.appDesigner.viewport = .split820
        let scope = try XCTUnwrap(h.store.assistantDesignScope)
        XCTAssertEqual(scope.page, "/pricing")
        XCTAssertEqual(scope.viewportWidth, 820)
        XCTAssertTrue(scope.instruction.contains("The page on show is /pricing, laid out 820 px wide."))
    }

    func testAStoppedAppHasNoPageAndTheInstructionSaysSo() throws {
        showApplication()
        let scope = try XCTUnwrap(h.store.assistantDesignScope)
        XCTAssertNil(scope.page)
        XCTAssertNil(scope.viewportWidth)
        XCTAssertFalse(scope.instruction.contains("The page on show is"))
        XCTAssertTrue(scope.instruction.contains("The app does not run. Start it with app_preview_start before you look at a page."))
    }

    func testTheInstructionGivesTheOrderOfWorkForAPage() throws {
        showApplication(page: "/")
        let text = try XCTUnwrap(h.store.assistantDesignScope).instruction
        let steps = [
            "When the person asks you to design or improve the page, work in this order:",
            "1. Look first:",
            "2. Say what the page lacks",
            "3. Reuse a component",
            "4. Place each one",
            "5. Look again:",
            "6. End with"
        ]
        var searchFrom = text.startIndex
        for step in steps {
            let found = try XCTUnwrap(text.range(of: step, range: searchFrom..<text.endIndex), "missing or out of order: \(step)")
            searchFrom = found.upperBound
        }
        XCTAssertTrue(text.contains("at most three changes"))
        XCTAssertTrue(text.contains("do not call it unasked"))
    }

    func testEveryToolTheInstructionNamesExists() throws {
        showApplication(page: "/")
        let text = try XCTUnwrap(h.store.assistantDesignScope).instruction
        let tools = Set(StudioCapabilityCatalog.allDescriptors.map(\.mcpToolName))
        // Words with an underscore are tool names, apart from the arguments named here.
        let arguments: Set<String> = ["every_page"]
        let named = Set(text.matches(of: /\b[a-z]+(?:_[a-z0-9]+)+\b/).map { String($0.output) }).subtracting(arguments)
        XCTAssertFalse(named.isEmpty)
        XCTAssertEqual(named.subtracting(tools), [], "the instruction names tools that do not exist")
        for tool in ["app_snapshot", "app_dom_probe", "ds_get", "ds_upsert_component", "app_component_place", "app_component_placements", "project_sync_components"] {
            XCTAssertTrue(named.contains(tool), "\(tool) is part of the order of work")
        }
    }

    // MARK: - The command

    func testDesignPageStartsARunOnTheRunningPage() async throws {
        showApplication(page: "/pricing")
        h.store.handleAssistantSlashCommand("/design-page")
        try await waitForTheTurn()

        XCTAssertEqual(h.store.messages.first { $0.isUser }?.text, "Design this page with the components of Ferro Core.")
        XCTAssertEqual(engine.contexts.count, 1)
        XCTAssertEqual(engine.contexts.first?.designScope?.page, "/pricing")
        XCTAssertTrue(h.store.aiDrawerOpen)
        XCTAssertEqual(h.store.appDesigner.dockPanel, .assistant)
        XCTAssertEqual(notices, [])
    }

    func testDesignPageAsksForARunningAppFirst() async throws {
        showApplication()
        h.store.handleAssistantSlashCommand("/design-page")
        try await waitForTheTurn()

        XCTAssertEqual(notices, ["Run the app first. The assistant designs the page that is on show."])
        XCTAssertNil(h.store.messages.first { $0.isUser })
        XCTAssertEqual(engine.contexts.count, 0)
        XCTAssertEqual(h.store.aiInput, "")
    }

    func testDesignPageNeedsAppDesignerOnARepository() async throws {
        h.store.navigate(to: .designSystem)
        h.store.handleAssistantSlashCommand("/design-page")
        try await waitForTheTurn()

        XCTAssertEqual(notices, ["Open App Designer on a repository of the project first. The assistant designs the page that is on show."])
        XCTAssertEqual(engine.contexts.count, 0)
    }

    func testHelpListsTheCommand() {
        h.store.handleAssistantSlashCommand("/help")
        XCTAssertTrue(notices.last?.contains("`/design-page` — Design the page on show with the design system's components") ?? false)
    }

    func testTheCommandIsInTheListTheComposerOffers() {
        XCTAssertTrue(StudioStore.assistantSlashCommands.map(\.command).contains("/design-page"))
        XCTAssertEqual(
            StudioStore.assistantSlashCommands.first { $0.command == "/design-page" }?.summary,
            "Design the page on show with its components"
        )
    }
}
