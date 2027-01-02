import XCTest
import AppKit
@testable import FerroDesignerKit

@MainActor
final class BrandToolsTests: XCTestCase {
    private var h: ToolHarness!
    private let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 64 64\"><script>x()</script><path fill=\"#dc2626\" d=\"M8 8h48v48H8z\"/></svg>"

    override func setUp() async throws { h = try ToolHarness() }
    override func tearDown() async throws { h.cleanUp() }

    private func save(_ id: String, role: String = "symbol", ground: String = "any", status: String = "candidate") async -> (isError: Bool, body: ToolValue) {
        await h.call(.brandMarkSave, ["id": .string(id), "title": .string(id.capitalized), "role": .string(role), "ground": .string(ground),
                                      "status": .string(status), "svg": .string(svg), "rationale": "A forged block"])
    }

    func testIdeaAndRulesAreSavedWithTheDesignSystem() async throws {
        let r = await h.call(.brandUpdate, ["name": "Ferro", "line": "Forged, not generated", "idea": "A cut in steel lets the heat out",
                                            "voice": .strings(["Plain", "Exact"]), "rules": .strings(["Never outline the mark"]), "clear_space": 0.25, "minimum_size": 16])
        XCTAssertFalse(r.isError, r.body.jsonString)
        _ = await h.call(.brandUpdate, ["line": "New line"])
        let brand = h.store.brand(for: "ferro-core")
        XCTAssertEqual(brand.name, "Ferro")
        XCTAssertEqual(brand.line, "New line")
        XCTAssertEqual(brand.voice, ["Plain", "Exact"])
        XCTAssertEqual(h.store.persistence.loadBrands()["ferro-core"], brand)
        let missing = await h.call(.brandGet, ["system": "nope"])
        XCTAssertTrue(missing.isError)
    }

    func testChoosingAMarkReplacesTheEarlierChoiceForThatRoleAndGround() async throws {
        for (id, status) in [("first", "chosen"), ("second", "candidate")] {
            let r = await save(id, status: status)
            XCTAssertFalse(r.isError, r.body.jsonString)
        }
        _ = await save("word", role: "wordmark", status: "chosen")
        let r = await h.call(.brandMarkSave, ["id": "second", "status": "chosen"])
        XCTAssertFalse(r.isError, r.body.jsonString)
        let marks = h.store.brand(for: "ferro-core").marks
        XCTAssertEqual(marks.first { $0.id == "first" }?.status, .candidate)
        XCTAssertEqual(marks.first { $0.id == "second" }?.status, .chosen)
        XCTAssertEqual(marks.first { $0.id == "second" }?.rationale, "A forged block", "fields left out keep their value")
        XCTAssertEqual(marks.first { $0.id == "word" }?.status, .chosen)
        XCTAssertFalse(marks[0].svg?.contains("script") ?? true)
    }

    func testProductsOfAFamilyEachHaveTheirOwnChosenMarks() async throws {
        _ = await save("parent", status: "chosen")
        let r = await h.call(.brandMarkSave, ["id": "disk", "title": "Disk", "product": "FerroDisk", "status": "chosen", "svg": .string(svg)])
        XCTAssertFalse(r.isError, r.body.jsonString)
        let brand = h.store.brand(for: "ferro-core")
        XCTAssertEqual(brand.mark(.symbol, on: .dark)?.id, "parent")
        XCTAssertEqual(brand.mark(.symbol, on: .dark, product: "FerroDisk")?.id, "disk")
        XCTAssertEqual(brand.products, ["FerroDisk"])
        XCTAssertTrue(h.store.brandBoardHTML(for: try XCTUnwrap(h.store.activeDesignSystem), focus: nil).contains("<h2>Family"))
        let out = await h.call(.brandExport, ["product": "FerroDisk"])
        let names = (out.body["paths"]?.arrayValue ?? []).compactMap { $0.textValue.map { URL(fileURLWithPath: $0).lastPathComponent } }
        XCTAssertTrue(names.contains("disk.svg") && !names.contains("parent.svg"), "\(names)")
        let unknown = await h.call(.brandExport, ["product": "Nope"])
        XCTAssertTrue(unknown.isError)
    }

    func testACharacterKeepsWhatIsLeftOutAndIsOnTheBoard() async throws {
        let first = await h.call(.brandCharacterSave, ["name": "Disk", "look": "A ring for a head", "job": "Sorts blocks"])
        XCTAssertFalse(first.isError, first.body.jsonString)
        _ = await h.call(.brandCharacterSave, ["id": "disk", "job": "Finds <old> files"])
        let brand = h.store.brand(for: "ferro-core")
        XCTAssertEqual(brand.characters, [BrandCharacter(id: "disk", name: "Disk", look: "A ring for a head", job: "Finds <old> files")])
        XCTAssertEqual(h.store.persistence.loadBrands()["ferro-core"], brand)
        let board = h.store.brandBoardHTML(for: try XCTUnwrap(h.store.activeDesignSystem), focus: nil)
        XCTAssertTrue(board.contains("<h2>Characters") && board.contains("Finds &lt;old&gt; files"))

        let noLook = await h.call(.brandCharacterSave, ["name": "Nobody"])
        XCTAssertTrue(noLook.isError)
        let noPicture = await h.call(.brandCharacterSave, ["id": "disk", "pictures": .strings(["nope"])])
        XCTAssertTrue(noPicture.isError)
        let refused = await h.call(.brandCharacterDelete, ["id": "disk"], origin: .mcp)
        XCTAssertTrue(refused.isError)
        let done = await h.call(.brandCharacterDelete, ["id": "disk"], origin: .mcp, confirmed: true)
        XCTAssertFalse(done.isError, done.body.jsonString)
        XCTAssertEqual(h.store.brand(for: "ferro-core").characters, [])
    }

    func testABrandSavedBeforeCharactersStillLoads() throws {
        let old = Data(#"{"systemID":"ferro","name":"Ferro","line":"","idea":"","voice":["Plain"],"rules":[],"clearSpace":0.25,"minimumSize":16,"marks":[]}"#.utf8)
        let brand = try JSONDecoder().decode(BrandKit.self, from: old)
        XCTAssertEqual(brand.voice, ["Plain"])
        XCTAssertEqual(brand.characters, [])
    }

    func testAMarkNeedsADrawingAndDeletingNeedsApproval() async throws {
        let empty = await h.call(.brandMarkSave, ["title": "Nothing"])
        XCTAssertTrue(empty.isError)
        let notSVG = await h.call(.brandMarkSave, ["title": "Text", "svg": "hello"])
        XCTAssertTrue(notSVG.isError)
        _ = await save("one")
        let refused = await h.call(.brandMarkDelete, ["id": "one"], origin: .mcp)
        XCTAssertTrue(refused.isError)
        let done = await h.call(.brandMarkDelete, ["id": "one"], origin: .mcp, confirmed: true)
        XCTAssertFalse(done.isError, done.body.jsonString)
        XCTAssertTrue(h.store.brand(for: "ferro-core").marks.isEmpty)
    }

    func testAFocusedBoardShowsThePartnerForTheOtherGround() throws {
        func mark(_ id: String, _ ground: BrandGround, _ status: BrandMarkStatus = .chosen, product: String = "Ferro UI") -> BrandMark {
            BrandMark(id: id, title: id, role: .symbol, ground: ground, status: status, rationale: "", svg: "<svg xmlns=\"http://www.w3.org/2000/svg\"><title>\(id)</title></svg>", assetID: nil, product: product)
        }
        var brand = h.store.brand(for: "ferro-core")
        brand.marks = [mark("other", .dark, product: "Ferro"), mark("draft", .dark, .candidate), mark("ui-light", .light), mark("ui-dark", .dark)]
        let system = try XCTUnwrap(h.store.activeDesignSystem)
        func lead(_ focus: String) throws -> [String] {
            let html = BrandBoard.html(brand: brand, system: system, focus: focus)
            let pair = try XCTUnwrap(html.components(separatedBy: "<section class=\"pair\">").dropFirst().first?.components(separatedBy: "</section>").first)
            return pair.components(separatedBy: "alt=\"").dropFirst().compactMap { $0.components(separatedBy: "\"").first }
        }
        XCTAssertEqual(try lead("ui-light"), ["ui-light", "ui-dark"])
        XCTAssertEqual(try lead("ui-dark"), ["ui-light", "ui-dark"])
        XCTAssertEqual(try lead("draft"), ["ui-light", "draft"], "the focused mark itself is always shown")
        XCTAssertEqual(try lead("other"), ["other", "other"], "a mark with no partner is shown on both")
    }

    func testBoardShowsMarksOnBothGroundsAndEscapesText() async throws {
        _ = await save("one", status: "chosen")
        _ = await h.call(.brandUpdate, ["name": "<b>Ferro</b>"])
        let html = BrandBoard.html(brand: h.store.brand(for: "ferro-core"), system: try XCTUnwrap(h.store.activeDesignSystem), focus: nil)
        XCTAssertTrue(html.contains("&lt;b&gt;Ferro"))
        XCTAssertFalse(html.contains("<b>Ferro"))
        XCTAssertTrue(html.contains("ground-light"))
        XCTAssertTrue(html.contains("ground-dark"))
        XCTAssertTrue(html.contains("default-src 'none'"))
        let r = await h.call(.brandBoard)
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertEqual(ToolImages.attachments(in: r.body.jsonString).count, 1)
    }

    func testExportWritesMarksAndIconsOnlyIntoAllowedFolders() async throws {
        let none = await h.call(.brandExport)
        XCTAssertTrue(none.isError, "nothing is chosen yet")
        _ = await save("one", status: "chosen")
        let r = await h.call(.brandExport)
        XCTAssertFalse(r.isError, r.body.jsonString)
        let names = Set((r.body["paths"]?.arrayValue ?? []).compactMap { $0.textValue.map { URL(fileURLWithPath: $0).lastPathComponent } })
        XCTAssertTrue(names.isSuperset(of: ["one.svg", "favicon.svg", "favicon-32.png", "apple-touch-icon.png", "icon-512.png", "AppIcon.icns"]), "\(names)")
        let outside = await h.call(.brandExport, ["path": "/usr/local/brand"])
        XCTAssertTrue(outside.isError)
    }

    func testNavigationOpensEachAreaAndItem() async throws {
        _ = await save("one")
        let brand = await h.call(.studioNavigate, ["screen": "brand", "item": "one"])
        XCTAssertFalse(brand.isError, brand.body.jsonString)
        XCTAssertEqual(h.store.screen, .brand)
        XCTAssertEqual(h.store.brandFocus, "one")
        let lesson = try XCTUnwrap(h.store.designLessons.first)
        let knowledge = await h.call(.studioNavigate, ["screen": "knowledge", "item": .string(lesson.id)])
        XCTAssertFalse(knowledge.isError, knowledge.body.jsonString)
        XCTAssertEqual(h.store.knowledgeFocus, lesson.id)
        let snake = await h.call(.studioNavigate, ["screen": "app_designer"])
        XCTAssertFalse(snake.isError, snake.body.jsonString)
        let unknown = await h.call(.studioNavigate, ["screen": "brand", "item": "nope"])
        XCTAssertTrue(unknown.isError)
        XCTAssertEqual(h.store.screen, .appDesigner, "a failed call changes nothing")
        let state = await h.call(.studioStateGet)
        XCTAssertEqual(state.body["screen"], "appDesigner")
    }
}

@MainActor
final class KnowledgeToolsTests: XCTestCase {
    private var h: ToolHarness!
    override func setUp() async throws { h = try ToolHarness() }
    override func tearDown() async throws { h.cleanUp() }

    func testBuiltInLessonsAreCompleteAndDistinct() {
        let lessons = DesignLesson.builtIn
        XCTAssertGreaterThan(lessons.count, 15)
        XCTAssertEqual(Set(lessons.map(\.id)).count, lessons.count)
        for lesson in lessons {
            XCTAssertFalse(lesson.lesson.isEmpty || lesson.why.isEmpty || lesson.surfaces.isEmpty, lesson.id)
            XCTAssertEqual(lesson.id, PathValidator.slugify(lesson.id))
        }
        XCTAssertEqual(Set(lessons.map(\.kind)), Set(DesignLessonKind.allCases))
    }

    func testSaveSearchChangeAndDelete() async throws {
        let saved = await h.call(.knowledgeSave, [
            "title": "Zirconium shimmer", "kind": "technique", "surfaces": .strings(["web"]), "lesson": "Blend two zirconium ramps",
            "why": "One ramp bands", "how": "mix(a, b, t)", "evidence": .strings(["Banding went away at 1440"])
        ])
        XCTAssertFalse(saved.isError, saved.body.jsonString)
        let found = await h.call(.knowledgeSearch, ["query": "zirconium"])
        XCTAssertEqual(found.body["lessons"]?.arrayValue?.first?["id"], "zirconium-shimmer")
        let none = await h.call(.knowledgeSearch, ["query": "zirconium", "surface": "mobile"])
        XCTAssertEqual(none.body["lessons"]?.arrayValue?.count, 0)

        _ = await h.call(.knowledgeSave, ["id": "zirconium-shimmer", "evidence": .strings(["Also fine at 390"])])
        let lesson = try XCTUnwrap(h.store.designLessons.first { $0.id == "zirconium-shimmer" })
        XCTAssertEqual(lesson.evidence.count, 2, "evidence adds up")
        XCTAssertEqual(lesson.why, "One ramp bands")
        XCTAssertEqual(h.store.persistence.loadDesignLessons(), [lesson])

        let refused = await h.call(.knowledgeDelete, ["id": "zirconium-shimmer"], origin: .mcp)
        XCTAssertTrue(refused.isError)
        _ = await h.call(.knowledgeDelete, ["id": "zirconium-shimmer"], origin: .mcp, confirmed: true)
        XCTAssertNil(h.store.designLessons.first { $0.id == "zirconium-shimmer" })
    }

    func testLessonsCoverReviewAndSearchScreens() throws {
        for id in ["show-what-leaves", "report-the-real-outcome", "say-why-it-was-found", "nothing-is-an-answer"] {
            let lesson = try XCTUnwrap(DesignLesson.builtIn.first { $0.id == id }, id)
            XCTAssertTrue(lesson.surfaces.contains(.desktop), id)
        }
    }

    func testLessonsCoverWorkThatRunsUnattended() async throws {
        for id in ["automatic-removal-has-a-way-back", "off-means-off", "count-days-not-runs", "sentences-agree"] {
            let lesson = try XCTUnwrap(DesignLesson.builtIn.first { $0.id == id }, id)
            XCTAssertTrue(lesson.surfaces.contains(.desktop), id)
        }
        XCTAssertEqual(h.store.findLessons(query: "what should an automatic cleanup show").first?.id, "automatic-removal-has-a-way-back")
    }

    func testLessonsCoverScreensForRules() async throws {
        for id in ["a-rule-on-screen-must-act", "rules-read-as-sentences", "an-edit-keeps-what-it-hides", "draw-your-own-placeholder"] {
            let lesson = try XCTUnwrap(DesignLesson.builtIn.first { $0.id == id }, id)
            XCTAssertTrue(lesson.surfaces.contains(.desktop), id)
        }
        XCTAssertEqual(h.store.findLessons(query: "how do I show privacy rules in plain words").first?.id, "rules-read-as-sentences")
        XCTAssertEqual(h.store.findLessons(query: "the placeholder in a text field is too dim").first?.id, "draw-your-own-placeholder")
    }

    func testLessonsCoverSettingsAndConnections() async throws {
        for id in ["remove-a-setting-without-effect", "list-what-connecting-changes", "measure-at-real-size"] {
            let lesson = try XCTUnwrap(DesignLesson.builtIn.first { $0.id == id }, id)
            XCTAssertTrue(lesson.surfaces.contains(.desktop), id)
        }
        XCTAssertEqual(h.store.findLessons(query: "a setting that has no effect").first?.id, "remove-a-setting-without-effect")
        XCTAssertEqual(h.store.findLessons(query: "what should a connect button tell people about their files").first?.id, "list-what-connecting-changes")
    }

    func testLessonsCoverPermissionsToDelete() async throws {
        for id in ["permission-beside-its-consequences", "allowed-but-not-running", "a-check-must-be-able-to-fail",
                   "measure-again-when-data-is-ready", "prove-the-sandbox-first"] {
            let lesson = try XCTUnwrap(DesignLesson.builtIn.first { $0.id == id }, id)
            XCTAssertTrue(lesson.surfaces.contains(.desktop), id)
        }
        XCTAssertEqual(h.store.findLessons(query: "where do I ask for permission to delete").first?.id, "permission-beside-its-consequences")
        XCTAssertEqual(h.store.findLessons(query: "how do I test an app that deletes files").first?.id, "prove-the-sandbox-first")
    }

    func testLessonsCoverActionsOnAChangingList() async throws {
        for id in ["act-only-on-a-choice", "a-mode-keeps-its-promise", "nothing-precious-preselected", "a-cut-list-says-so",
                   "show-only-what-was-measured", "a-rehearsal-is-not-a-result"] {
            let lesson = try XCTUnwrap(DesignLesson.builtIn.first { $0.id == id }, id)
            XCTAssertTrue(lesson.surfaces.contains(.desktop), id)
        }
        XCTAssertEqual(h.store.findLessons(query: "a button acts on the selected row of a live list").first?.id, "act-only-on-a-choice")
        XCTAssertEqual(h.store.findLessons(query: "which items may be ticked before someone looks").first?.id, "nothing-precious-preselected")
    }

    func testLessonsCoverMapsOfAProject() async throws {
        for id in ["map-what-people-know", "show-the-gaps", "a-person-outranks-a-machine"] {
            let lesson = try XCTUnwrap(DesignLesson.builtIn.first { $0.id == id }, id)
            XCTAssertTrue(lesson.surfaces.contains(.desktop), id)
        }
        XCTAssertEqual(h.store.findLessons(query: "should I draw a 3D graph of connected nodes").first?.id, "map-what-people-know")
    }

    func testAPlainQuestionFindsTheLessonThatSharesMostOfItsWords() async throws {
        for (title, lesson) in [("Zirconium shimmer", "Blend two zirconium ramps in the shader"), ("Zirconium error panels", "Show an error beside its zirconium field")] {
            _ = await h.call(.knowledgeSave, ["title": .string(title), "kind": "good", "surfaces": .strings(["web"]), "lesson": .string(lesson), "why": "Seen"])
        }
        func ids(_ query: String) -> [String] { h.store.findLessons(query: query).map(\.id) }
        XCTAssertEqual(ids("How do I show errors in a zirconium field?").first, "zirconium-error-panels")
        XCTAssertEqual(Set(ids("zirconium")), ["zirconium-shimmer", "zirconium-error-panels"])
        XCTAssertEqual(ids("blending zirconium ramp").first, "zirconium-shimmer")
        XCTAssertEqual(ids("zzyzx"), [])
        XCTAssertEqual(ids("the"), [], "a word without a subject finds nothing")
        XCTAssertEqual(ids("").count, h.store.designLessons.count)
    }

    func testAnEditedBuiltInLessonReplacesTheOriginal() async throws {
        let original = try XCTUnwrap(DesignLesson.builtIn.first)
        _ = await h.call(.knowledgeSave, ["id": .string(original.id), "lesson": "Changed"])
        let same = h.store.designLessons.filter { $0.id == original.id }
        XCTAssertEqual(same.map(\.lesson), ["Changed"])
        let incomplete = await h.call(.knowledgeSave, ["title": "No lesson"])
        XCTAssertTrue(incomplete.isError)
    }
}
