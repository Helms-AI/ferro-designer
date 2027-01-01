import XCTest
@testable import FerroDesignerKit

/// The site's own components, by tier, with where the running page shows each: the list a
/// person or the Assistant makes design-system components from.
@MainActor
final class SiteComponentsOnPageTests: XCTestCase {
    private var h: ToolHarness!
    private var checkout: URL!
    private var shownPage: ScriptedPage?
    private let repoName = "example-org/sample"

    private let headerAnchor = "#root > header:nth-of-type(1)"
    private let heroAnchor = "#root > main:nth-of-type(1) > section:nth-of-type(1)"

    /// What the page answers: four of the site's components, in the order it shows them.
    private var seen: String {
        """
        {"page":"/","framework":"react","found":[
          {"name":"SiteHeader","anchor":"\(headerAnchor)","count":1,"elements":1,"evidence":"framework","isReplaced":false},
          {"name":"HeroSection","anchor":"\(heroAnchor)","count":1,"elements":1,"evidence":"framework","isReplaced":false},
          {"name":"HomePage","anchor":"\(heroAnchor)","count":1,"elements":2,"evidence":"framework","isReplaced":false},
          {"name":"StatusTag","anchor":"\(heroAnchor) > span:nth-of-type(1)","count":2,"elements":1,"evidence":"name","isReplaced":false}]}
        """
    }

    private let capture = #"""
    {"page":"/","count":1,"root":{"tag":"header","index":0,"attributes":[],"children":[{"text":"Ferro"}]},
     "rules":[{"elements":[0],"state":"","context":[],"declarations":[{"name":"padding","value":"8px","important":false}]}],
     "skipped":{"sheets":0,"ancestorStates":0}}
    """#

    override func setUp() async throws {
        h = try ToolHarness()
        checkout = h.root.appendingPathComponent("clone", isDirectory: true)
        try write("src/atoms/StatusTag.tsx")
        try write("src/molecules/ProjectCard.tsx")
        try write("src/molecules/PricingCard.tsx", "// Written by Ferro Designer from the Ferro Core design system. Change the component there, not here.\n")
        try write("src/organisms/SiteHeader.tsx")
        try write("src/organisms/HeroSection.tsx")
        try write("src/pages/HomePage.tsx")
        h.store.projects[0].repos = [
            LinkedRepo(fullName: repoName, platformTarget: "web-react", syncPath: "tokens.css", localPath: checkout.path)
        ]
        h.store.appDesigner.surfaceTimeout = 0.2
    }

    override func tearDown() async throws {
        h.store.stopLiveRepoPreviewSync()
        h.cleanUp()
    }

    private func write(_ path: String, _ text: String = "export {};\n") throws {
        let url = checkout.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    @discardableResult
    private func showPage(seen answer: String? = nil) -> ScriptedPage {
        let surface = ScriptedPage()
        surface.replies = [
            (SiteComponentSightingsBridge.marker, answer ?? seen),
            (ElementCaptureBridge.captureMarker, capture),
            (ComponentPlacementBridge.anchorCheckMarker, #"{"matches":1,"page":"/"}"#),
            (DesignPreviewBridge.styleElementID, """
            {"light":false,"changes":[],"page":"/","placements":[
              {"id":"site-header-1","placed":true,"reason":""},{"id":"status-tag-1","placed":true,"reason":""}]}
            """)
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

    private func pick(_ path: String, tag: String = "header") throws {
        try h.store.recordInspectedElement(#"{"selector":"\#(tag).top","tag":"\#(tag)","text":"Ferro","path":"\#(path)"}"#)
    }

    // MARK: - The tool

    func testTheToolListsTheSitesComponentsWithWhereThePageShowsThem() async throws {
        let surface = showPage()
        let res = await h.call(.appSiteComponents, [:])

        XCTAssertFalse(res.isError, message(res.body))
        XCTAssertEqual(res.body["page"], "/")
        XCTAssertEqual(res.body["framework"], "react")
        XCTAssertEqual(res.body["atomic_design"], true)
        let tiers = try XCTUnwrap(res.body["tiers"]?.arrayValue)
        XCTAssertEqual(tiers.map { $0["tier"]?.textValue }, ["atom", "molecule", "organism", "template", "page"])

        let tag = tiers[0]["components"]?.arrayValue?.first
        XCTAssertEqual(tag?["name"], "StatusTag")
        XCTAssertEqual(tag?["path"], "src/atoms/StatusTag.tsx")
        XCTAssertEqual(tag?["on_page"], .int(2))
        XCTAssertEqual(tag?["anchor"], .string("\(heroAnchor) > span:nth-of-type(1)"))
        XCTAssertEqual(tag?["found_by"], "name")

        let molecules = try XCTUnwrap(tiers[1]["components"]?.arrayValue)
        XCTAssertEqual(molecules.map { $0["name"]?.textValue }, ["ProjectCard"], "A file the app wrote is not the site's own")
        XCTAssertEqual(molecules[0]["on_page"], .int(0))
        XCTAssertNil(molecules[0]["anchor"])

        XCTAssertEqual(tiers[2]["components"]?.arrayValue?.map { $0["name"]?.textValue }, ["HeroSection", "SiteHeader"])
        let page = tiers[4]["components"]?.arrayValue?.first
        XCTAssertEqual(page?["elements"], .int(2), "A page draws several elements side by side")

        let script = try XCTUnwrap(surface.scripts.first { $0.contains(SiteComponentSightingsBridge.marker) })
        XCTAssertTrue(script.contains(#""ProjectCard""#), "Every one of the site's own is looked for")
        XCTAssertFalse(script.contains(#""PricingCard""#))
    }

    func testAComponentTheDesignSystemAlreadyHasSaysSo() async throws {
        showPage()
        _ = try await h.store.makeComponent(fromElement: headerAnchor, named: "SiteHeader", tier: .organism)
        let res = await h.call(.appSiteComponents, [:])

        let organisms = try XCTUnwrap(res.body["tiers"]?.arrayValue?[2]["components"]?.arrayValue)
        XCTAssertEqual(organisms[1]["name"], "SiteHeader")
        XCTAssertEqual(organisms[1]["in_design_system"], true)
        XCTAssertEqual(organisms[0]["in_design_system"], false)
    }

    func testASiteWithoutTierFoldersSaysSo() async throws {
        let surface = showPage()
        try FileManager.default.removeItem(at: checkout.appendingPathComponent("src/atoms"))
        try FileManager.default.removeItem(at: checkout.appendingPathComponent("src/molecules"))
        let res = await h.call(.appSiteComponents, [:])

        XCTAssertFalse(res.isError, message(res.body))
        XCTAssertEqual(res.body["atomic_design"], false)
        XCTAssertEqual(res.body["tiers"]?.arrayValue?.count, 0)
        XCTAssertEqual(
            res.body["note"],
            .string("\(repoName) has no two folders named atoms, molecules or organisms, so it does not use atomic design. "
                + "Pick an element with Inspect to make a component from it."))
        XCTAssertFalse(surface.scripts.contains { $0.contains(SiteComponentSightingsBridge.marker) }, "The page is not asked")
    }

    func testTheToolNeedsARunningPage() async throws {
        h.store.navigate(to: .appDesigner)
        h.store.selectedPreviewRepoFullName = repoName
        let res = await h.call(.appSiteComponents, [:])

        XCTAssertTrue(res.isError)
    }

    // MARK: - Making one a component of the design system

    func testASiteComponentBecomesAComponentOfItsTier() async throws {
        showPage()
        let result = try await h.store.makeComponent(fromSiteComponent: "SiteHeader")

        XCTAssertEqual(result.component.name, "SiteHeader")
        XCTAssertEqual(result.component.tierLabel, "organism", "The tier of the folder the site keeps it in")
        XCTAssertEqual(h.store.componentPlacements.first?.anchor, headerAnchor)
        XCTAssertEqual(h.store.componentPlacements.first?.position, .replace)
        XCTAssertNotNil(h.store.projectDesignSystem?.components.first { $0.name == "SiteHeader" }?.definition)
    }

    /// The page shows it in many places with different words. Taking one of them away would
    /// leave the page half changed.
    func testAComponentShownSeveralTimesIsSavedAndStaysOnThePage() async throws {
        showPage()
        let result = try await h.store.makeComponent(fromSiteComponent: "StatusTag")

        XCTAssertEqual(result.component.tierLabel, "atom")
        XCTAssertNil(result.placement)
        XCTAssertTrue(h.store.componentPlacements.isEmpty)
    }

    func testACallerCanStillPutItInTheFirstOnesPlace() async throws {
        showPage()
        _ = try await h.store.makeComponent(fromSiteComponent: "StatusTag", replacingElement: true)

        XCTAssertEqual(h.store.componentPlacements.map(\.component), ["StatusTag"])
        XCTAssertEqual(h.store.componentPlacements.first?.anchor, "\(heroAnchor) > span:nth-of-type(1)")
    }

    func testTheElementCanStay() async throws {
        showPage()
        _ = try await h.store.makeComponent(fromSiteComponent: "SiteHeader", replacingElement: false)

        XCTAssertTrue(h.store.componentPlacements.isEmpty)
    }

    func testAComponentThatIsNotOneElementIsRefused() async throws {
        showPage()
        func refusal(_ name: String) async -> String {
            do {
                _ = try await h.store.makeComponent(fromSiteComponent: name)
                return "made"
            } catch {
                return error.localizedDescription
            }
        }

        let page = await refusal("HomePage")
        XCTAssertEqual(page, "HomePage draws 2 elements side by side on this page, so no one element is all of it. Pick one of them with Inspect.")
        let absent = await refusal("ProjectCard")
        XCTAssertEqual(absent, "ProjectCard is not on this page. Open a page of the site that shows it.")
        let unknown = await refusal("Nothing")
        XCTAssertEqual(unknown, "\(repoName) has no component named Nothing in its tier folders.")
    }

    // MARK: - The inspector

    func testTheInspectorListsThisPagesComponentsByTier() async throws {
        showPage()
        XCTAssertEqual(h.store.componentInspector.siteTiers, [], "Nothing before the page is read")
        await h.store.refreshSiteComponents()

        let tiers = h.store.componentInspector.siteTiers
        XCTAssertEqual(tiers.map(\.title), ["Atoms", "Organisms", "Pages"], "A tier with nothing on this page is left out")
        XCTAssertEqual(tiers[0].rows, [
            ComponentInspectorModel.SiteRow(name: "StatusTag", detail: "2 on this page", canMake: true)
        ])
        XCTAssertEqual(tiers[1].rows.map(\.name), ["HeroSection", "SiteHeader"])
        XCTAssertEqual(tiers[1].rows[0].detail, "On this page")
        XCTAssertEqual(tiers[2].rows, [
            ComponentInspectorModel.SiteRow(name: "HomePage", detail: "Draws 2 elements side by side", canMake: false)
        ])
        XCTAssertEqual(h.store.componentInspector.siteNote, "1 more of the site's components is not on this page.")
        XCTAssertEqual(h.store.componentInspector.status, "No component has markup yet. Make one from the site's components below.")
    }

    func testAComponentAlreadyMadeCannotBeMadeAgain() async throws {
        showPage()
        _ = try await h.store.makeComponent(fromSiteComponent: "SiteHeader")
        await h.store.refreshSiteComponents()

        let header = h.store.componentInspector.siteTiers[1].rows[1]
        XCTAssertEqual(header, ComponentInspectorModel.SiteRow(name: "SiteHeader", detail: "In the design system", canMake: false))
    }

    func testAnotherPageDoesNotShowThisPagesList() async throws {
        showPage()
        await h.store.refreshSiteComponents()
        XCTAssertFalse(h.store.componentInspector.siteTiers.isEmpty)

        h.store.appDesigner.siteComponents = nil
        XCTAssertEqual(h.store.componentInspector.siteTiers, [])
        XCTAssertNil(h.store.componentInspector.siteNote)
    }

    func testAPickedRootProposesTheSitesOwnNameAndTier() async throws {
        showPage()
        await h.store.refreshSiteComponents()

        try pick(headerAnchor)
        XCTAssertEqual(h.store.componentInspector.draft, ComponentInspectorModel.Draft(name: "SiteHeader", tier: .organism))

        // Two of the site's components start at the same element. The one that is a single element wins.
        try pick(heroAnchor, tag: "section")
        XCTAssertEqual(h.store.componentInspector.draft, ComponentInspectorModel.Draft(name: "HeroSection", tier: .organism))

        try pick("\(headerAnchor) > div:nth-of-type(1)", tag: "div")
        XCTAssertEqual(h.store.componentInspector.draft?.tier, .molecule, "A part of a component gets the usual proposal")
        XCTAssertNotEqual(h.store.componentInspector.draft?.name, "SiteHeader")
    }

    // MARK: - What the Assistant is told

    func testTheAssistantIsToldHowToFindTheSitesComponents() throws {
        showPage()
        let scope = try XCTUnwrap(h.store.assistantDesignScope)
        XCTAssertTrue(scope.instruction.contains(
            "app_site_components lists the site's own components by tier and says where this page shows each. "
                + "To make one a component of the design system, call app_component_from_element with its name, its tier and its anchor."),
            scope.instruction)
    }

    func testTheAssistantIsToldAboutTheStorybook() throws {
        showPage()
        let scope = try XCTUnwrap(h.store.assistantDesignScope)
        XCTAssertTrue(scope.instruction.contains(
            "ds_storybook lists every component that has markup, by tier; pass html=false for the list alone. "
                + "The person sees the same page under Storybook in the Components tab."),
            scope.instruction)
    }
}
