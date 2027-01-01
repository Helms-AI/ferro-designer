import XCTest
@testable import FerroDesignerKit

/// Making a component from an element of the running page: the design system gets the
/// component, After shows it in the element's place, and the repository stays as it is.
@MainActor
final class ElementComponentStoreTests: XCTestCase {
    /// A page that answers the first question it knows, in the order given. The capture script
    /// names the preview's stylesheet too, so the order decides which answer it gets.
    private final class ScriptedPage: AppPreviewSurface {
        var isPageLoaded = true
        var renderedSize: CGSize? = CGSize(width: 1200, height: 800)
        var replies: [(marker: String, answer: String)] = []
        private(set) var scripts: [String] = []

        func evaluate(_ script: String) async throws -> String {
            scripts.append(script)
            return replies.first { script.contains($0.marker) }?.answer ?? "ok"
        }

        func capturePNG() async -> Data? { nil }
    }

    private var h: ToolHarness!
    private var shownPage: ScriptedPage?
    private let repoName = "example-org/sample"

    /// `section[h2 "Plans"]` with one rule for each.
    private let heroCapture = #"""
    {"page":"/","count":2,
     "root":{"tag":"section","index":0,"attributes":[],"children":[
        {"tag":"h2","index":1,"attributes":[],"children":[{"text":"Plans"}]}]},
     "rules":[{"elements":[0],"state":"","context":[],"declarations":[{"name":"padding","value":"24px","important":false}]},
              {"elements":[1],"state":":hover","context":[],"declarations":[{"name":"font-size","value":"32px","important":false}]}],
     "skipped":{"sheets":1,"ancestorStates":0}}
    """#

    override func setUp() async throws {
        h = try ToolHarness()
        let repoURL = h.root.appendingPathComponent("clone", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        h.store.projects[0].repos = [
            LinkedRepo(fullName: repoName, platformTarget: "web-react", syncPath: "tokens.css", localPath: repoURL.path)
        ]
        h.store.appDesigner.surfaceTimeout = 0.2
    }

    override func tearDown() async throws {
        h.store.stopLiveRepoPreviewSync()
        h.cleanUp()
    }

    @discardableResult
    private func showPage(capture: String? = nil) -> ScriptedPage {
        let surface = ScriptedPage()
        surface.replies = [
            (ElementCaptureBridge.captureMarker, capture ?? heroCapture),
            (ComponentPlacementBridge.anchorCheckMarker, #"{"matches":1,"page":"/"}"#),
            (DesignPreviewBridge.styleElementID, #"{"light":false,"changes":[],"placements":[{"id":"hero-1","placed":true,"reason":""}],"page":"/"}"#)
        ]
        shownPage = surface
        h.store.navigate(to: .appDesigner)
        h.store.selectedPreviewRepoFullName = repoName
        h.store.liveRepoURL = URL(string: "http://localhost:5173/")
        h.store.liveRepoState = .running(url: h.store.liveRepoURL, pid: nil, command: "npm run dev")
        h.store.appDesigner.surface = surface
        return surface
    }

    private func message(_ body: ToolValue) -> String { body["error"]?.textValue ?? "\(body)" }

    private var hero: ComponentSpec? { h.store.projectDesignSystem?.components.first { $0.name == "Hero" } }

    // MARK: - The tool

    func testAnElementBecomesAComponentShownInItsPlace() async throws {
        let surface = showPage()
        let res = await h.call(.appComponentFromElement, ["name": "Hero", "anchor": "#hero"])

        XCTAssertFalse(res.isError, message(res.body))
        XCTAssertEqual(res.body["component"]?.textValue, "Hero")
        XCTAssertEqual(res.body["root_class"]?.textValue, "fd-hero")
        XCTAssertEqual(res.body["tier"]?.textValue, "organism", "A section is an organism unless the caller says otherwise")
        XCTAssertEqual(res.body["elements"], .int(2))
        XCTAssertEqual(res.body["properties"], .strings(["title"]))
        XCTAssertEqual(res.body["notes"], .strings(["1 stylesheet of another site could not be read. Its rules are missing."]))
        XCTAssertEqual(res.body["placement"]?["id"]?.textValue, "hero-1")
        XCTAssertEqual(res.body["placement"]?["position"]?.textValue, "replace")
        XCTAssertEqual(res.body["placed"], .bool(true))

        let spec = try XCTUnwrap(hero)
        XCTAssertEqual(spec.tierLabel, "organism")
        XCTAssertEqual(spec.states, ["default", "hover"])
        XCTAssertEqual(spec.summary, "Made from a <section> of / in \(repoName).")
        XCTAssertEqual(spec.definition?.markup, #"<section class="fd-hero"><h2 class="fd-hero__title">{{title}}</h2></section>"#)
        XCTAssertEqual(spec.definition?.styles, ".fd-hero {\n  padding: 24px;\n}\n.fd-hero__title:hover {\n  font-size: 32px;\n}\n")
        XCTAssertEqual(spec.definition?.properties, [ComponentProperty(name: "title", example: "Plans")])

        XCTAssertEqual(h.store.componentPlacements, [
            ComponentPlacement(id: "hero-1", component: "Hero", anchor: "#hero", position: .replace, page: "/")
        ])
        XCTAssertEqual(h.store.appDesigner.previewSide, .after)
        let script = try XCTUnwrap(surface.scripts.first { $0.contains(ElementCaptureBridge.captureMarker) })
        XCTAssertTrue(script.contains(LiveInspectBridge.jsString("#hero")))
        XCTAssertTrue(script.contains("--color-accent"), "The page is told which variables the design system has")
    }

    func testTheComponentIsStoredOnDisk() async throws {
        showPage()
        await h.call(.appComponentFromElement, ["name": "Hero", "anchor": "#hero"])

        let saved = h.store.persistence.loadDesignSystems().first { $0.id == "ferro-core" }
        XCTAssertNotNil(saved?.components.first { $0.name == "Hero" }?.definition)
    }

    func testTheElementCanStayWithTheComponentSavedBesideIt() async throws {
        let surface = showPage()
        let res = await h.call(.appComponentFromElement, ["name": "Hero", "anchor": "#hero", "tier": "molecule", "replace": false])

        XCTAssertFalse(res.isError, message(res.body))
        XCTAssertEqual(res.body["tier"]?.textValue, "molecule")
        XCTAssertEqual(res.body["placement"], .null)
        XCTAssertNotNil(hero)
        XCTAssertTrue(h.store.componentPlacements.isEmpty)
        XCTAssertFalse(surface.scripts.contains { $0.contains(ComponentPlacementBridge.anchorCheckMarker) })
    }

    func testTheAnchorDefaultsToTheElementThePersonPicked() async throws {
        let surface = showPage()
        try h.store.recordInspectedElement(##"{"selector":"section.hero","tag":"section","text":"Plans","path":"#main > section:nth-of-type(1)"}"##)
        let res = await h.call(.appComponentFromElement, ["name": "Hero"])

        XCTAssertFalse(res.isError, message(res.body))
        XCTAssertEqual(h.store.componentPlacements.first?.anchor, "#main > section:nth-of-type(1)")
        XCTAssertTrue(surface.scripts.contains { $0.contains(ElementCaptureBridge.captureMarker) && $0.contains("nth-of-type(1)") })
    }

    func testWithoutAnAnchorOrAPickItSaysWhatToDo() async {
        showPage()
        let res = await h.call(.appComponentFromElement, ["name": "Hero"])

        XCTAssertTrue(res.isError)
        XCTAssertEqual(message(res.body), "Pass anchor, or let the person pick an element with Inspect first.")
        XCTAssertNil(hero)
    }

    func testANameInUseIsRefusedBeforeThePageIsAsked() async {
        let surface = showPage()
        await h.call(.dsUpsertComponent, ["name": "hero"])
        let res = await h.call(.appComponentFromElement, ["name": "Hero", "anchor": "#hero"])

        XCTAssertTrue(res.isError)
        XCTAssertEqual(message(res.body), "hero is already a component of Ferro Core. Choose another name.")
        XCTAssertFalse(surface.scripts.contains { $0.contains(ElementCaptureBridge.captureMarker) })
    }

    func testANameMustStartWithALetter() async {
        showPage()
        let res = await h.call(.appComponentFromElement, ["name": "2 Up", "anchor": "#hero"])

        XCTAssertTrue(res.isError)
        XCTAssertTrue(message(res.body).contains("A component name starts with a letter"), message(res.body))
    }

    func testWhatThePageRefusesIsSaidInFull() async {
        showPage(capture: #"{"error":"no element matches this selector"}"#)
        var res = await h.call(.appComponentFromElement, ["name": "Hero", "anchor": "#gone"])
        XCTAssertTrue(res.isError)
        XCTAssertEqual(message(res.body), "No element on the page matches #gone. Find a selector with app_dom_probe.")
        XCTAssertNil(hero)

        showPage(capture: #"{"error":"this element has more than 150 elements inside it; pick a smaller part"}"#)
        res = await h.call(.appComponentFromElement, ["name": "Hero", "anchor": "main"])
        XCTAssertEqual(message(res.body), "Hero was not made: this element has more than 150 elements inside it; pick a smaller part.")
    }

    func testAnAnswerThatIsNotACaptureIsRefused() async {
        showPage(capture: "ok")
        let res = await h.call(.appComponentFromElement, ["name": "Hero", "anchor": "#hero"])

        XCTAssertTrue(res.isError)
        XCTAssertNil(hero)
    }

    func testItNeedsARunningPage() async {
        h.store.navigate(to: .appDesigner)
        h.store.selectedPreviewRepoFullName = repoName
        let res = await h.call(.appComponentFromElement, ["name": "Hero", "anchor": "#hero"])

        XCTAssertTrue(res.isError)
        XCTAssertNil(hero)
    }

    // MARK: - By hand, in the inspector

    func testTheInspectorOffersANameAndATierForThePickedElement() throws {
        showPage()
        XCTAssertNil(h.store.componentInspector.draft)
        try h.store.recordInspectedElement(##"{"selector":"section.hero","tag":"section","text":"Plans","path":"#hero"}"##)

        XCTAssertEqual(h.store.componentInspector.draft, ComponentInspectorModel.Draft(name: "Hero", tier: .organism))
    }

    func testTheOfferedNameIsNotOneTheSystemHas() async throws {
        showPage()
        await h.call(.dsUpsertComponent, ["name": "Hero"])
        try h.store.recordInspectedElement(##"{"selector":"section.hero","tag":"section","text":"Plans","path":"#hero"}"##)

        XCTAssertEqual(h.store.componentInspector.draft?.name, "Hero2")
    }

    func testAPlacedComponentIsNotOfferedAsASource() throws {
        showPage()
        try h.store.recordInspectedElement(#"{"selector":"section.fd-hero","tag":"section","text":"Plans","path":""}"#)

        XCTAssertNil(h.store.componentInspector.draft)
    }

    func testThePersonMakesAComponentFromThePickedElement() async throws {
        let surface = showPage()
        try h.store.recordInspectedElement(##"{"selector":"section.hero","tag":"section","text":"Plans","path":"#hero"}"##)
        let result = try await h.store.makeComponentFromPickedElement(named: "Hero", tier: .organism, replacingElement: true)

        XCTAssertEqual(result.component.name, "Hero")
        XCTAssertEqual(result.placement?.placement.anchor, "#hero")
        XCTAssertEqual(h.store.componentInspector.placeable.map(\.name), ["Hero"])
        XCTAssertEqual(h.store.componentInspector.placed.map(\.component), ["Hero"])
        XCTAssertNil(h.store.inspectedElement, "The element is hidden now, so it is no longer the pick")
        XCTAssertEqual(surface.scripts.last, LiveInspectBridge.clearSelectionScript, "Its outline goes with it")
    }

    func testAnElementThatStaysIsStillThePick() async throws {
        let surface = showPage()
        try h.store.recordInspectedElement(##"{"selector":"section.hero","tag":"section","text":"Plans","path":"#hero"}"##)
        try await h.store.makeComponentFromPickedElement(named: "Hero", tier: .organism, replacingElement: false)

        XCTAssertEqual(h.store.pickedElementAnchor, "#hero")
        XCTAssertFalse(surface.scripts.contains(LiveInspectBridge.clearSelectionScript))
        XCTAssertEqual(h.store.componentInspector.draft?.name, "Hero2", "The next component from it needs another name")
    }

    func testTheTabSaysHowToMakeAComponentWhileNothingIsPicked() throws {
        XCTAssertEqual(h.store.componentInspector.makingHint, "Run the app, then pick an element with Inspect.")

        showPage()
        XCTAssertEqual(h.store.componentInspector.makingHint, "Pick an element with Inspect. A component is made from it.")
        h.store.setLiveInspectMode(true)
        XCTAssertEqual(h.store.componentInspector.makingHint, "Click an element in the page. A component is made from it.")

        try h.store.recordInspectedElement(#"{"selector":"section.fd-hero","tag":"section","text":"Plans","path":""}"#)
        XCTAssertEqual(
            h.store.componentInspector.makingHint, "Pick an element of the page itself. A placed component is a component already.")
        try h.store.recordInspectedElement(##"{"selector":"section.hero","tag":"section","text":"Plans","path":"#hero"}"##)
        XCTAssertNil(h.store.componentInspector.makingHint)
    }

    func testMakingByHandNeedsAPick() async {
        showPage()
        do {
            _ = try await h.store.makeComponentFromPickedElement(named: "Hero", tier: .organism, replacingElement: true)
            XCTFail("Expected a refusal")
        } catch {
            XCTAssertEqual(error.localizedDescription, ComponentInspectorModel.pickFirstToMake)
        }
    }

    // MARK: - What the Assistant is told

    func testTheAssistantIsToldItCanMakeAComponentFromAnElement() throws {
        showPage()
        let scope = try XCTUnwrap(h.store.assistantDesignScope)
        XCTAssertTrue(scope.instruction.contains(
            "To turn a part of the page into a component, call app_component_from_element with a name and the element's selector."))
    }
}
