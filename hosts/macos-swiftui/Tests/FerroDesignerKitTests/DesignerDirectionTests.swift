import XCTest
@testable import FerroDesignerKit

@MainActor
final class DesignerDirectionTests: XCTestCase {
    func testRememberedDirectionUsesPrivateBrandScopeAndCanBeReplacedAndRemoved() async throws {
        guard ProcessInfo.processInfo.environment["FERRO_MEMORIES_BIN"] != nil else {
            throw XCTSkip("Set FERRO_MEMORIES_BIN to test the released local provider.")
        }
        let h = try ToolHarness(processRunner: LiveProcessRunner())
        defer { h.cleanUp() }
        let result = try await invoke(h, "explore", inputs)
        let id = try XCTUnwrap(result["board_id"]?.textValue)
        let board = try XCTUnwrap(h.store.directionBoards.first)
        let option = try XCTUnwrap(board.directions.first)
        let second = try XCTUnwrap(board.directions.last)
        try h.store.chooseDirection(boardID: id, directionID: option.id, region: .hero, reason: "Keep the wide measure")
        XCTAssertTrue(h.store.brandDirectionNotes(projectID: "demo", systemID: board.systemID).isEmpty)
        let promoted = try await h.store.setDirectionMemory(boardID: id, region: .hero, remember: true)
        XCTAssertTrue(promoted.remembers(.hero))
        XCTAssertTrue(h.store.brandDirectionNotes(projectID: "demo", systemID: board.systemID).contains("Keep the wide measure"))
        XCTAssertTrue(h.store.brandDirectionNotes(projectID: "another", systemID: board.systemID).isEmpty)
        XCTAssertTrue(h.store.brandDirectionNotes(projectID: "demo", systemID: "another").isEmpty)
        let changed = try h.store.chooseDirection(boardID: id, directionID: second.id, region: .hero, reason: "Use a compact introduction")
        XCTAssertFalse(changed.remembers(.hero))
        XCTAssertTrue(h.store.brandDirectionNotes(projectID: "demo", systemID: board.systemID).isEmpty)
        _ = try await h.store.setDirectionMemory(boardID: id, region: .hero, remember: true)
        let current = h.store.brandDirectionNotes(projectID: "demo", systemID: board.systemID)
        XCTAssertTrue(current.contains("Use a compact introduction"))
        XCTAssertFalse(current.contains("wide measure"))
        XCTAssertThrowsError(try h.store.forgetDirection(boardID: id, region: .hero))
        let forgotten = try await h.store.setDirectionMemory(boardID: id, region: .hero, remember: false)
        XCTAssertFalse(forgotten.remembers(.hero))
        XCTAssertNoThrow(try h.store.forgetDirection(boardID: id, region: .hero))
    }

    private var inputs: [String: ToolValue] {
        ["project": "demo", "thread_id": "launch", "brief_revision": 1, "request_id": "compare",
         "brief": "Compare ways to introduce a developer tool", "audience": "Mobile developers",
         "headline": "Build a clearer workspace", "body": "Give every project a place.", "action": "Explore tools",
         "directions": 3, "widths": [390, 820, 1440]]
    }

    @discardableResult
    private func invoke(_ h: ToolHarness, _ name: String, _ args: [String: ToolValue]) async throws -> ToolValue {
        let tool = try XCTUnwrap(StudioCapabilityCatalog.descriptor(mcpToolName: "designer_" + name))
        XCTAssertEqual(tool.cliVerb, "designer")
        XCTAssertEqual(tool.cliSubverb, name)
        var arguments = args
        if name == "explore", arguments["thread_id"] == "launch", let project = args["project"] {
            let brief = await h.call(.designerBrief, [
                "project": project, "request_id": "launch", "outcomes": ["Make every workspace easy to find"],
                "constraints": ["Respect reduced motion"]
            ], origin: .mcp)
            arguments["thread_id"] = brief.body["thread_id"]
        }
        return await h.call(tool.id, arguments, origin: .mcp, live: false).body
    }

    func testExploreAndReopenLocalBoardWithFixedContentAndDifferentCompositions() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let receipt = try await invoke(h, "explore", inputs)
        let id = try XCTUnwrap(receipt["board_id"], receipt.jsonString)
        let replay = try await invoke(h, "explore", inputs)
        XCTAssertEqual(receipt, replay)
        let changed = try await invoke(h, "explore", inputs.merging(["body": "Changed"]) { _, value in value })
        XCTAssertEqual(changed["ok"], false)
        let board = try await invoke(h, "board", ["project": "demo", "board_id": id])
        XCTAssertEqual(board["headline"], inputs["headline"])
        XCTAssertTrue(board["brief"]?.textValue?.contains("Respect reduced motion") == true)
        XCTAssertEqual(board["widths"], inputs["widths"])
        let options = try XCTUnwrap(board["directions"]?.arrayValue)
        XCTAssertEqual(options.count, 3)
        for layer in ["composition", "typography", "motion", "interaction", "imagery"] {
            XCTAssertEqual(Set(options.compactMap { $0[layer]?.textValue }).count, 3, layer)
        }
        let other = try await invoke(h, "board", ["project": "different", "board_id": id])
        XCTAssertEqual(other["ok"], false)
        XCTAssertNil(other["headline"])
        XCTAssertTrue(h.store.designTrials.isEmpty)
    }

    func testRefusesUnscopedWorkAndNeverFetchesOrApprovesForATerminal() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let invalid: [[String: ToolValue]] = [
            ["project": "other"], ["thread_id": ""], ["thread_id": "unknown"], ["brief_revision": 0],
            ["brief_revision": 4], ["headline": ""],
            ["directions": 4], ["directions": 1], ["widths": [160]], ["widths": [390, 390]],
            ["approve": true], ["fetch": "https://example.org"], ["system": "other"]
        ]
        for changes in invalid {
            let result = try await invoke(h, "explore", inputs.merging(changes) { _, value in value })
            XCTAssertEqual(result["ok"], false, "\(changes)")
        }
    }
}

extension DesignerDirectionTests {
    func testPreviewUsesSameCopyLockedMarkAndDifferentResponsiveLayoutsWithoutFetchingReferences() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let svg = #"<svg viewBox="0 0 32 32" xmlns="http://www.w3.org/2000/svg"><circle cx="16" cy="16" r="12"/></svg>"#
        var brand = BrandKit(systemID: "ferro-core")
        brand.name = "Atlas"
        brand.marks = [
            BrandMark(id: "logo", title: "Atlas symbol", role: .symbol, ground: .any, status: .chosen, rationale: "", svg: svg),
            BrandMark(id: "pattern", title: "A background", role: .pattern, ground: .any, status: .chosen, rationale: "", svg: svg)
        ]
        try h.store.saveBrand(brand)
        let raw = "<script>alert(42)</script>"
        let changes: [String: ToolValue] = ["body": .string(raw), "references": ["https://example.org/private"]]
        let receipt = try await invoke(h, "explore", inputs.merging(changes) { _, value in value })
        let id = try XCTUnwrap(receipt["board_id"])
        let board = try await invoke(h, "board", ["project": "demo", "board_id": id])
        XCTAssertTrue(board["warnings"]?.jsonString.lowercased().contains("rights") == true)
        let options = try XCTUnwrap(board["directions"]?.arrayValue)
        var variants = Set<String>()
        for option in options {
            let preview = try await invoke(h, "board", [
                "project": "demo", "board_id": id, "direction_id": try XCTUnwrap(option["id"]), "preview": true
            ])
            let html = try XCTUnwrap(preview["html"]?.textValue)
            variants.insert(html)
            XCTAssertTrue(html.contains("Build a clearer workspace"))
            XCTAssertTrue(html.contains("Explore tools"))
            XCTAssertTrue(html.contains("Atlas symbol"))
            XCTAssertTrue(html.contains("data:image/svg+xml;base64,"))
            XCTAssertTrue(html.contains("prefers-reduced-motion"))
            // A background WebKit page can remain at the first animation frame.
            XCTAssertFalse(html.contains("from{opacity:0}"), "The first frame must keep the headline and action visible.")
            XCTAssertTrue(html.contains("min-height:100vh"), "The preview background must fill its frame.")
            XCTAssertTrue(html.contains("&lt;script&gt;"))
            XCTAssertFalse(html.contains("<script>"))
            XCTAssertFalse(html.contains("A background"))
            XCTAssertFalse(html.contains("example.org"))
        }
        XCTAssertEqual(variants.count, 3)
        brand.marks[0].svg = svg.replacingOccurrences(of: "r=\"12\"", with: "r=\"10\"")
        try h.store.saveBrand(brand)
        let stale = try await invoke(h, "board", ["project": "demo", "board_id": id, "preview": true])
        XCTAssertTrue(stale["warnings"]?.jsonString.lowercased().contains("changed") == true)
        XCTAssertFalse(stale["html"]?.textValue?.contains("data:image") == true)
    }

    func testBrokenTokenLinksAndMissingVariantsAreVisibleInTheBoard() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        h.store.designSystems[0].tokens.append(DesignToken(
            tier: .component, name: "nav.color", dtcgType: "color", value: "{color.missing}"))
        let mark = BrandMark(
            id: "light", title: "Day", role: .symbol, ground: .light, status: .chosen,
            rationale: "For light pages", assetID: "missing-picture")
        try h.store.saveBrandMark(mark, systemID: "ferro-core")
        let receipt = try await invoke(h, "explore", inputs)
        let board = try await invoke(h, "board", ["project": "demo", "board_id": try XCTUnwrap(receipt["board_id"])])
        let warnings = try XCTUnwrap(board["warnings"]?.jsonString.lowercased())
        XCTAssertTrue(warnings.contains("nav.color"), warnings)
        XCTAssertTrue(warnings.contains("dark"), warnings)
        XCTAssertTrue(warnings.contains("missing"), warnings)
    }
}

extension DesignerDirectionTests {
    func testNativePinsAndReasonsSurviveReopenAndAreNotGlobalLessons() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        try await invoke(h, "explore", inputs)
        let source = try XCTUnwrap(h.store.directionBoards.first)
        let first = source.directions[0].id
        let second = source.directions[1].id
        let third = source.directions[2].id
        try h.store.chooseDirection(boardID: source.id, directionID: first, region: .hero, reason: "Room for the demo")
        try h.store.chooseDirection(boardID: source.id, directionID: second, region: .navigation, reason: "Readable at 390 px")
        try h.store.chooseDirection(boardID: source.id, directionID: third, region: .hero, reason: "Too dense", reject: true)
        let reopened = StudioStore.isolated(persistence: h.store.persistence)
        reopened.loadPersistedState()
        let board = try XCTUnwrap(reopened.directionBoards.first)
        XCTAssertEqual(board.directions, source.directions)
        XCTAssertEqual(board.selection(for: .hero), first)
        XCTAssertEqual(board.selection(for: .navigation), second)
        XCTAssertEqual(board.decisions.last?.reason, "Too dense")
        XCTAssertTrue(board.decisions.allSatisfy { !$0.evidence.isEmpty })
        XCTAssertEqual(reopened.savedLessons, [])
        let revised = try reopened.chooseDirection(boardID: source.id, directionID: second, region: .hero, reason: "Less scrolling")
        XCTAssertEqual(revised.decisions.last?.supersedes, board.decisions.first?.id)
        XCTAssertEqual(revised.selection(for: .hero), second)
        let cleared = try reopened.forgetDirection(boardID: source.id, region: .hero)
        XCTAssertNil(cleared.selection(for: .hero))
        XCTAssertEqual(cleared.selection(for: .navigation), second)
        XCTAssertFalse(cleared.decisions.contains { $0.region == .hero })
        XCTAssertThrowsError(try reopened.chooseDirection(
            boardID: source.id, directionID: second, region: .hero, reason: "", reject: true))
        XCTAssertThrowsError(try reopened.chooseDirection(
            boardID: source.id, directionID: first, region: .motion, reason: "Expired", expiresAt: .distantPast))
        XCTAssertThrowsError(try reopened.chooseDirection(
            boardID: source.id, directionID: "foreign", region: .hero, reason: "Wrong board"))
        let mixed = try await invoke(h, "board", ["project": "demo", "board_id": .string(board.id), "preview": true])
        XCTAssertTrue(mixed["html"]?.textValue?.contains("data-navigation=\"editorial\"") == true)
    }
}

extension DesignerDirectionTests {
    func testSelectedLayersAndReasonsStayInTheirProjectEvenWithTheSameThreadName() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let another = DesignSystemModel.blank(id: "cerulean", name: "Cerulean")
        let other = GitHubProject(id: "notes", name: "Notes", designSystemId: another.id, repos: [])
        h.store.projects.append(other)
        h.store.designSystems.append(another)
        let first = try await invoke(h, "explore", inputs)
        let id = try XCTUnwrap(first["board_id"]?.textValue)
        let board = try h.store.directionBoard(id: id, projectID: "demo")
        try h.store.chooseDirection(
            boardID: id, directionID: board.directions[0].id, region: .navigation, reason: "Keep the first brand quiet")
        let second = try await invoke(h, "explore", inputs.merging(["project": "notes"]) { _, value in value })
        let secondID = try XCTUnwrap(second["board_id"]?.textValue)
        XCTAssertNotEqual(secondID, id)
        let clean = try h.store.directionBoard(id: secondID, projectID: "notes")
        XCTAssertNil(clean.selection(for: .navigation))
        XCTAssertTrue(clean.decisions.isEmpty)
        XCTAssertEqual(clean.brandName, "Cerulean")
        h.store.projects[0].designSystemId = another.id
        XCTAssertThrowsError(try h.store.directionBoard(id: id, projectID: "demo"))
        XCTAssertThrowsError(try h.store.chooseDirection(
            boardID: id, directionID: board.directions[0].id, region: .navigation, reason: "Stale system"))
    }

    func testARejectionWithdrawsThatPinAndStaleEditsNeverOverwriteNewerChoices() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let receipt = try await invoke(h, "explore", inputs)
        let id = try XCTUnwrap(receipt["board_id"]?.textValue)
        let board = try h.store.directionBoard(id: id, projectID: "demo")
        let other = StudioStore.isolated(persistence: h.store.persistence)
        other.loadPersistedState()
        try h.store.chooseDirection(
            boardID: id, directionID: board.directions[0].id, region: .hero, reason: "Compact and clear")
        XCTAssertThrowsError(try other.chooseDirection(
            boardID: id, directionID: board.directions[1].id, region: .hero, reason: "Stale change"))
        let revised = try h.store.chooseDirection(
            boardID: id, directionID: board.directions[0].id, region: .hero, reason: "Does not fit on phones", reject: true)
        XCTAssertNil(revised.selection(for: .hero))
        XCTAssertEqual(revised.decisions.last?.supersedes, revised.decisions.first?.id)
    }
}

extension DesignerDirectionTests {
    func testReloadShowsLocalBoardsAndAMixExcludesARejectedDefault() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let observer = StudioStore.isolated(persistence: h.store.persistence)
        observer.loadPersistedState()
        try await invoke(h, "explore", inputs)
        let board = try XCTUnwrap(h.store.directionBoards.first)
        try h.store.chooseDirection(
            boardID: board.id, directionID: board.directions[0].id, region: .hero, reason: "Too dense", reject: true)
        let mix = try h.store.directionHTML(boardID: board.id, directionID: nil)
        XCTAssertTrue(mix.contains("data-hero=\"editorial\""))
        let original = try h.store.directionHTML(boardID: board.id, directionID: board.directions[0].id)
        XCTAssertTrue(original.contains("data-hero=\"index\""))
        observer.reloadPersistedStateFromDisk()
        XCTAssertEqual(observer.directionBoards.first?.revision, 2)
    }
}

extension DesignerDirectionTests {
    func testARevisedBriefPreventsOldBoardsFromApprovingNewWork() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        try await invoke(h, "explore", inputs)
        let board = try XCTUnwrap(h.store.directionBoards.first)
        let revision = await h.call(.designerBrief, [
            "project": "demo", "thread_id": .string(board.threadID), "request_id": "new-brief",
            "outcomes": ["Build a different landing page"]
        ], origin: .mcp)
        XCTAssertFalse(revision.isError, revision.body.jsonString)
        XCTAssertThrowsError(try h.store.chooseDirection(
            boardID: board.id, directionID: board.directions[1].id, region: .hero, reason: "Outdated"))
        do {
            _ = try await h.store.exploreDirections(
                projectID: "demo", threadID: board.threadID, briefRevision: 1, brief: "Old brief",
                headline: "Old", body: "Outdated", action: "Explore")
            XCTFail("Stale native briefs cannot create a new comparison.")
        } catch { XCTAssertFalse(error.localizedDescription.isEmpty) }
        let old = try h.store.directionBoard(id: board.id, projectID: "demo")
        XCTAssertTrue(old.warnings.joined().lowercased().contains("brief"))
    }
}
