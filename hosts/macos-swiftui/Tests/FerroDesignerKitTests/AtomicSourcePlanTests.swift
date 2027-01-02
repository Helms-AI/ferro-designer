import XCTest
@testable import FerroDesignerKit

/// Writing the design system's components into a site that uses atomic design: each component
/// goes in the folder of its tier, and a file the site wrote itself is never replaced.
@MainActor
final class AtomicSourcePlanTests: XCTestCase {
    private var h: ToolHarness!
    private var checkout: URL!

    override func setUp() async throws {
        h = try ToolHarness(githubService: FakeGitHub())
        checkout = h.root.appendingPathComponent("checkouts/site", isDirectory: true)
        try write(#"{"dependencies": {"react": "^19.0.0"}, "devDependencies": {"typescript": "^5.7.2"}}"#, to: "package.json")
        try write("export function StatusTag() { return null; }\n", to: "src/atoms/StatusTag.tsx")
        try write("export function ProjectCard() { return null; }\n", to: "src/molecules/ProjectCard.tsx")
        try write("export function SiteHeader() { return <header />; }\n", to: "src/organisms/SiteHeader.tsx")
        try write("export function HomePage() { return null; }\n", to: "src/pages/HomePage.tsx")
        try link()
    }

    override func tearDown() async throws {
        h.store.stopWorkspaceWatcher()
        h.cleanUp()
        h = nil
    }

    private func write(_ text: String, to path: String) throws {
        let url = checkout.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func component(_ name: String, _ tier: String, property: String? = nil) -> ComponentSpec {
        let root = "fd-" + ComponentNaming.kebabCase(name)
        return ComponentSpec(
            name: name, tierLabel: tier, states: [], collapsePx: 0, roleContract: "",
            definition: ComponentDefinition(
                markup: "<div class=\"\(root)\">\(property.map { "{{\($0)}}" } ?? "")</div>", styles: ".\(root) { margin: 0; }",
                properties: property.map { [ComponentProperty(name: $0, example: "Team")] } ?? []))
    }

    private var components: [ComponentSpec] {
        [
            component("PricingCard", "Molecule", property: "title"),
            component("NoticeBanner", "atom"),
            component("SiteHeader", "Organism"),
            component("Landing", "template"),
            component("Loose", "Core")
        ]
    }

    private func link(placements: [ComponentPlacement] = []) throws {
        var system = h.store.designSystems[0]
        system.components = components
        _ = try h.store.persistence.saveDesignSystem(system)
        try h.store.persistence.saveProjects([
            GitHubProject(id: "demo", name: "Demo", designSystemId: "ferro-core", repos: [
                LinkedRepo(fullName: "acme/site", platformTarget: "web-react", syncPath: "src/tokens.css", localPath: checkout.path,
                           componentPlacements: placements.isEmpty ? nil : placements)
            ])
        ])
        h.store.loadPersistedState()
        h.store.selectProject(id: "demo")
    }

    // MARK: - Where each component goes

    func testTheTargetKnowsTheSiteIsAtomic() throws {
        let target = ComponentSource.target(in: checkout)

        XCTAssertEqual(target.dialect, .reactTypeScript)
        XCTAssertEqual(target.folder, "src/design-system", "The styles and the list of all components go next to the tier folders")
        XCTAssertEqual(target.layout?.parent, "src")
        XCTAssertEqual(target.layout?.components.count, 4)
    }

    func testEachComponentGoesInTheFolderOfItsTier() throws {
        let plan = try h.store.componentSourcePlan(for: "acme/site")

        XCTAssertEqual(plan.files.map(\.path), [
            "src/atoms/NoticeBanner.tsx",
            "src/design-system/Loose.tsx",
            "src/design-system/SiteHeader.tsx",
            "src/design-system/components.css",
            "src/design-system/index.ts",
            "src/design-system/storybook.html",
            "src/molecules/PricingCard.tsx",
            "src/templates/Landing.tsx"
        ])
        XCTAssertEqual(Set(plan.files.map(\.change)), [.added], "The site's own SiteHeader.tsx is not among the files")
        XCTAssertEqual(plan.title, "feat(design): add 5 components from Ferro Core")
    }

    func testAComponentFindsTheStylesFromItsFolder() throws {
        let plan = try h.store.componentSourcePlan(for: "acme/site")
        func content(_ path: String) throws -> String { try XCTUnwrap(plan.files.first { $0.path == path }?.content, path) }

        XCTAssertTrue(try content("src/atoms/NoticeBanner.tsx").contains("import \"../design-system/components.css\";"))
        XCTAssertTrue(try content("src/design-system/SiteHeader.tsx").contains("import \"./components.css\";"))
        XCTAssertEqual(try content("src/design-system/index.ts"), """
        // Written by Ferro Designer from the Ferro Core design system. Change the components there, not here.
        export { PricingCard } from "../molecules/PricingCard";
        export type { PricingCardProps } from "../molecules/PricingCard";
        export { NoticeBanner } from "../atoms/NoticeBanner";
        export { SiteHeader } from "./SiteHeader";
        export { Landing } from "../templates/Landing";
        export { Loose } from "./Loose";

        """)
    }

    func testTheSitesOwnFileIsNeverReplaced() throws {
        let plan = try h.store.componentSourcePlan(for: "acme/site")

        XCTAssertEqual(plan.notes, [
            "SiteHeader goes in src/design-system, because src/organisms/SiteHeader.tsx is the site's own file.",
            "Loose goes in src/design-system, because its tier, Core, is not a tier of atomic design."
        ])
        XCTAssertFalse(plan.files.contains { $0.path == "src/organisms/SiteHeader.tsx" })
    }

    func testAFileTheAppWroteBeforeIsUpdatedInItsTierFolder() throws {
        var plan = try h.store.componentSourcePlan(for: "acme/site")
        for file in plan.files { try write(file.content, to: file.path) }

        plan = try h.store.componentSourcePlan(for: "acme/site")
        XCTAssertTrue(plan.pending.isEmpty, plan.pending.map(\.path).joined(separator: ", "))
        XCTAssertEqual(plan.files.count, 8, "A component the app wrote stays in its tier's folder")
        XCTAssertEqual(plan.notes.count, 2)
    }

    func testTheBriefSaysTheComponentsAreInTheTierFolders() throws {
        try link(placements: [ComponentPlacement(id: "pricing-card-1", component: "PricingCard", anchor: "#plans", position: .last)])
        let brief = try XCTUnwrap(try h.store.componentSourcePlan(for: "acme/site").files.first { $0.path == "DESIGN_PLACEMENTS.md" }?.content)

        XCTAssertTrue(brief.contains(
            "The components of the Ferro Core design system are in the tier folders of `src`, each in the folder of its tier, "
                + "written for React with TypeScript. `src/design-system/index.ts` exports them all."), brief)
    }

    // MARK: - A site that is not React

    func testAPlainSiteGetsTheSameFolders() throws {
        try FileManager.default.removeItem(at: checkout.appendingPathComponent("package.json"))
        let plan = try h.store.componentSourcePlan(for: "acme/site")

        XCTAssertEqual(plan.target.dialect, .html)
        XCTAssertEqual(plan.files.map(\.path), [
            "src/atoms/notice-banner.html", "src/design-system/components.css", "src/design-system/loose.html",
            "src/design-system/site-header.html", "src/design-system/storybook.html", "src/molecules/pricing-card.html", "src/templates/landing.html"
        ])
    }

    // MARK: - A site that is not atomic

    func testASiteWithoutTierFoldersKeepsOneFolder() throws {
        try FileManager.default.removeItem(at: checkout.appendingPathComponent("src/atoms"))
        try FileManager.default.removeItem(at: checkout.appendingPathComponent("src/molecules"))
        let plan = try h.store.componentSourcePlan(for: "acme/site")

        XCTAssertNil(plan.target.layout)
        XCTAssertEqual(plan.notes, [])
        XCTAssertTrue(plan.files.allSatisfy { $0.path.hasPrefix("src/design-system/") }, plan.files.map(\.path).joined(separator: ", "))
    }

    // MARK: - Tools

    func testTheAssistantIsToldToGiveEachComponentATier() {
        let scope = AssistantDesignScope(systemID: "ferro-core", systemName: "Ferro Core", repositoryName: "acme/site", repositoryPath: checkout.path)
        XCTAssertTrue(scope.instruction.contains(
            "Give each component its tier of atomic design: atom, molecule, organism, template or page. "
                + "In a site that has a folder for each tier, the component's code goes in the folder of its tier. "
                + "project_site_components lists what the site already has."), scope.instruction)
    }

    func testTheToolSaysWhereEachComponentGoesAndWhy() async throws {
        let res = await h.call(.projectComponentSource, ["repo": "acme/site"])

        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["atomic_design"]?["parent"], "src")
        XCTAssertEqual(res.body["atomic_design"]?["folders"]?["atom"], "src/atoms")
        XCTAssertEqual(res.body["atomic_design"]?["folders"]?["template"], "src/templates", "A tier the site has no folder for yet")
        XCTAssertEqual(res.body["notes"]?.arrayValue?.first, "SiteHeader goes in src/design-system, because src/organisms/SiteHeader.tsx is the site's own file.")
        XCTAssertEqual(res.body["notes"]?.arrayValue?.count, 2)
    }

    func testAToolListsTheSitesComponentsByTier() async throws {
        let res = await h.call(.projectSiteComponents, ["repo": "acme/site"])

        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["repo"], "acme/site")
        XCTAssertEqual(res.body["atomic_design"], true)
        XCTAssertEqual(res.body["parent"], "src")
        let tiers = try XCTUnwrap(res.body["tiers"]?.arrayValue)
        XCTAssertEqual(tiers.map { $0["tier"]?.textValue }, ["atom", "molecule", "organism", "template", "page"])
        XCTAssertEqual(tiers[0]["folder"], "src/atoms")
        XCTAssertEqual(tiers[0]["has_folder"], true)
        XCTAssertEqual(tiers[0]["components"]?.arrayValue?.first, [
            "name": "StatusTag", "path": "src/atoms/StatusTag.tsx", "from_design_system": false
        ])
        XCTAssertEqual(tiers[3]["folder"], "src/templates")
        XCTAssertEqual(tiers[3]["has_folder"], false, "A new template gets this folder")
        XCTAssertEqual(tiers[3]["components"]?.arrayValue?.count, 0)
        XCTAssertNil(res.body["note"])
    }

    func testTheListSaysWhenASiteIsNotAtomic() async throws {
        try FileManager.default.removeItem(at: checkout.appendingPathComponent("src/atoms"))
        try FileManager.default.removeItem(at: checkout.appendingPathComponent("src/molecules"))
        let res = await h.call(.projectSiteComponents, ["repo": "acme/site"])

        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["atomic_design"], false)
        XCTAssertEqual(res.body["tiers"]?.arrayValue?.count, 0)
        XCTAssertEqual(
            res.body["note"],
            "acme/site has no two folders named atoms, molecules or organisms, so it does not use atomic design. Its components go in one folder.")
    }

    func testTheListNeedsAClone() async throws {
        try h.store.persistence.saveProjects([
            GitHubProject(id: "demo", name: "Demo", designSystemId: "ferro-core", repos: [
                LinkedRepo(fullName: "acme/site", platformTarget: "web-react", syncPath: "src/tokens.css")
            ])
        ])
        h.store.loadPersistedState()
        h.store.selectProject(id: "demo")

        let res = await h.call(.projectSiteComponents, ["repo": "acme/site"])
        XCTAssertTrue(res.isError)
        XCTAssertEqual(res.body["error"], "acme/site is not cloned to this Mac. Clone it first.")
    }

    func testTheToolSaysWhenASiteIsNotAtomic() async throws {
        try FileManager.default.removeItem(at: checkout.appendingPathComponent("src/atoms"))
        try FileManager.default.removeItem(at: checkout.appendingPathComponent("src/molecules"))
        let res = await h.call(.projectComponentSource, ["repo": "acme/site"])

        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertNil(res.body["atomic_design"])
        XCTAssertEqual(res.body["notes"]?.arrayValue?.count, 0)
    }
}
