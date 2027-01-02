import XCTest
@testable import FerroDesignerKit

/// What writing the design system's components into a repository changes, and the pull request
/// that carries it.
@MainActor
final class ComponentSourcePlanTests: XCTestCase {
    private var github = FakeGitHub()
    private var h: ToolHarness!
    private var checkout: URL!

    private let folder = "src/components/design-system"

    override func setUp() async throws {
        github = FakeGitHub()
        h = try ToolHarness(githubService: github)
        checkout = try makeCheckout()
        try link(at: checkout, placements: [
            ComponentPlacement(id: "notice-banner-1", component: "NoticeBanner", anchor: "main > h1", position: .before,
                               values: ["text": "Say \"hi\""], page: "/#/pricing"),
            ComponentPlacement(id: "pricing-card-1", component: "PricingCard", anchor: "#plans", position: .last)
        ])
    }

    override func tearDown() async throws {
        h.store.stopWorkspaceWatcher()
        h.cleanUp()
        h = nil
    }

    // MARK: - Fixtures

    private func write(_ text: String, to path: String, in root: URL) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    /// A React site with TypeScript and a `src/components` folder.
    private func makeCheckout(at root: URL? = nil) throws -> URL {
        let url = root ?? h.root.appendingPathComponent("checkouts/web", isDirectory: true)
        try write(#"{"dependencies": {"react": "^19.0.0"}, "devDependencies": {"typescript": "^5.7.2"}}"#, to: "package.json", in: url)
        try write("{}", to: "tsconfig.json", in: url)
        try write("export const App = () => null;\n", to: "src/components/App.tsx", in: url)
        return url
    }

    private var components: [ComponentSpec] {
        [
            ComponentSpec(
                name: "PricingCard", tierLabel: "Molecule", states: [], collapsePx: 0, roleContract: "",
                definition: ComponentDefinition(
                    markup: "<article class=\"fd-pricing-card\">{{title}}</article>", styles: ".fd-pricing-card { padding: 16px; }",
                    properties: [ComponentProperty(name: "title", example: "Team")])),
            ComponentSpec(
                name: "NoticeBanner", tierLabel: "Molecule", states: [], collapsePx: 0, roleContract: "",
                definition: ComponentDefinition(
                    markup: "<aside class=\"fd-notice-banner\">{{text}}</aside>", styles: ".fd-notice-banner { margin: 0; }",
                    properties: [ComponentProperty(name: "text", example: "Heads up")])),
            ComponentSpec(name: "Sketch", tierLabel: "Atom", states: [], collapsePx: 0, roleContract: "")
        ]
    }

    private func link(at checkout: URL, placements: [ComponentPlacement], components: [ComponentSpec]? = nil) throws {
        var system = h.store.designSystems[0]
        system.components = components ?? self.components
        _ = try h.store.persistence.saveDesignSystem(system)
        try h.store.persistence.saveProjects([
            GitHubProject(id: "demo", name: "Demo", designSystemId: "ferro-core", repos: [
                LinkedRepo(fullName: "acme/web", platformTarget: "web-react", syncPath: "src/tokens.css", localPath: checkout.path,
                           componentPlacements: placements.isEmpty ? nil : placements),
                LinkedRepo(fullName: "acme/remote", platformTarget: "web-react", syncPath: "src/tokens.css")
            ])
        ])
        h.store.loadPersistedState()
        h.store.selectProject(id: "demo")
    }

    // MARK: - The repository's stack

    func testTheCheckoutSaysWhatTheComponentsAreWrittenIn() throws {
        XCTAssertEqual(ComponentSource.target(in: checkout), ComponentSourceTarget(dialect: .reactTypeScript, folder: folder))

        let plain = h.root.appendingPathComponent("checkouts/plain", isDirectory: true)
        try write(#"{"dependencies": {"react": "^18.0.0"}}"#, to: "package.json", in: plain)
        try write("", to: "src/main.jsx", in: plain)
        XCTAssertEqual(ComponentSource.target(in: plain), ComponentSourceTarget(dialect: .reactJavaScript, folder: "src/design-system"))

        let page = h.root.appendingPathComponent("checkouts/page", isDirectory: true)
        try write("<main></main>", to: "index.html", in: page)
        XCTAssertEqual(ComponentSource.target(in: page), ComponentSourceTarget(dialect: .html, folder: "design-system"))

        // The app is in a folder of the repository.
        let mono = h.root.appendingPathComponent("checkouts/mono", isDirectory: true)
        _ = try makeCheckout(at: mono.appendingPathComponent("apps/site", isDirectory: true))
        XCTAssertEqual(
            ComponentSource.target(in: mono, appFolder: "apps/site"),
            ComponentSourceTarget(dialect: .reactTypeScript, folder: "apps/site/src/components/design-system"))
        XCTAssertEqual(ComponentSource.target(in: mono), ComponentSourceTarget(dialect: .html, folder: "design-system"))
    }

    // MARK: - Where the components go

    func testTheBriefSaysWhereEachComponentGoes() throws {
        let plan = try h.store.componentSourcePlan(for: "acme/web")
        XCTAssertEqual(plan.files.first { $0.path == "DESIGN_PLACEMENTS.md" }?.content, """
        # Where the components go

        Ferro Designer wrote this file from the components placed in App Designer. Change the placements there, not here.

        The components of the Ferro Core design system are in `src/components/design-system`, written for React with TypeScript. Each entry names a component, an element of the running page and where the component goes. The element is the first one its CSS selector finds on that page.

        ## /#/pricing

        1. `NoticeBanner` before `main > h1`

           ```tsx
           <NoticeBanner text="Say &quot;hi&quot;" />
           ```

        ## Every page

        1. `PricingCard` at the end of `#plans`

           ```tsx
           <PricingCard />
           ```

        """)
    }

    func testARepositoryWithoutPlacementsGetsNoBrief() throws {
        try link(at: checkout, placements: [])
        XCTAssertFalse(try h.store.componentSourcePlan(for: "acme/web").files.contains { $0.path == "DESIGN_PLACEMENTS.md" })

        // A brief from an earlier pull request must not keep saying what is placed.
        try write("# Where the components go\n\nold\n", to: "DESIGN_PLACEMENTS.md", in: checkout)
        let brief = try XCTUnwrap(try h.store.componentSourcePlan(for: "acme/web").files.first { $0.path == "DESIGN_PLACEMENTS.md" })
        XCTAssertEqual(brief.change, .changed)
        XCTAssertTrue(brief.content.contains("No component is placed."), brief.content)
    }

    // MARK: - What changes

    func testThePlanListsEveryFileAndWhatChangesInIt() throws {
        var plan = try h.store.componentSourcePlan(for: "acme/web")
        XCTAssertEqual(plan.repoFullName, "acme/web")
        XCTAssertEqual(plan.target, ComponentSourceTarget(dialect: .reactTypeScript, folder: folder))
        XCTAssertEqual(plan.components, ["PricingCard", "NoticeBanner"])
        XCTAssertEqual(plan.files.map(\.path), [
            "DESIGN_PLACEMENTS.md", "\(folder)/NoticeBanner.tsx", "\(folder)/PricingCard.tsx", "\(folder)/components.css", "\(folder)/index.ts",
            "\(folder)/storybook.html"
        ])
        XCTAssertEqual(Set(plan.files.map(\.change)), [.added])
        XCTAssertEqual(plan.summary, "6 new files")
        XCTAssertTrue(plan.files[2].diff.contains("+export function PricingCard("), plan.files[2].diff)
        XCTAssertTrue(plan.branch.hasPrefix("design-components/ferro-core-"), plan.branch)
        XCTAssertEqual(plan.title, "feat(design): add 2 components from Ferro Core")

        // The repository has the files, and one of them was changed by hand.
        for file in plan.files { try write(file.content, to: file.path, in: checkout) }
        try write("/* mine */\n", to: "\(folder)/components.css", in: checkout)
        plan = try h.store.componentSourcePlan(for: "acme/web")
        XCTAssertEqual(plan.pending.map(\.path), ["\(folder)/components.css"])
        XCTAssertEqual(plan.pending.first?.change, .changed)
        XCTAssertTrue(plan.pending.first?.diff.contains("-/* mine */") == true)
        XCTAssertEqual(plan.files.first?.diff, "")
        XCTAssertEqual(plan.summary, "1 file changes")
        XCTAssertEqual(plan.title, "feat(design): update components from Ferro Core")

        try write(plan.files[3].content, to: "\(folder)/components.css", in: checkout)
        plan = try h.store.componentSourcePlan(for: "acme/web")
        XCTAssertTrue(plan.pending.isEmpty)
        XCTAssertEqual(plan.summary, "The repository already has these files.")
    }

    func testTheBranchIsNamedAfterWhatItWrites() throws {
        let first = try h.store.componentSourcePlan(for: "acme/web").branch
        XCTAssertEqual(try h.store.componentSourcePlan(for: "acme/web").branch, first)
        var changed = components
        changed[0].definition?.styles = ".fd-pricing-card { padding: 24px; }"
        try link(at: checkout, placements: [], components: changed)
        XCTAssertNotEqual(try h.store.componentSourcePlan(for: "acme/web").branch, first)
    }

    func testThePlanSaysWhyNothingCanBeWritten() throws {
        XCTAssertThrowsError(try h.store.componentSourcePlan(for: "acme/none")) {
            XCTAssertEqual($0.localizedDescription, "acme/none is not linked to Demo.")
        }
        XCTAssertThrowsError(try h.store.componentSourcePlan(for: "acme/remote")) {
            XCTAssertEqual($0.localizedDescription, "acme/remote is not cloned to this Mac. Clone it first.")
        }
        try link(at: checkout, placements: [], components: [components[2]])
        XCTAssertThrowsError(try h.store.componentSourcePlan(for: "acme/web")) {
            XCTAssertEqual(
                $0.localizedDescription, "Ferro Core has no component with markup yet. Give one markup and styles with ds_upsert_component.")
        }
    }

    // MARK: - The pull request

    func testThePullRequestCarriesTheFilesThatChange() async throws {
        let git = try GitFixture()
        defer { git.cleanUp() }
        _ = try makeCheckout(at: git.checkout)
        _ = try git.run("add", "-A")
        _ = try git.run("commit", "-qm", "site")
        _ = try git.run("push", "-q", "origin", "main")
        let service = LiveGitHubService(processRunner: git.runner, searchRoots: [])
        let live = try ToolHarness(githubService: service)
        defer { live.store.stopWorkspaceWatcher(); live.cleanUp() }
        h.store.stopWorkspaceWatcher()
        h.cleanUp()
        h = live
        try link(at: git.checkout, placements: [])
        h.store.policy = ProcessPolicy(readOnlyDefault: false, allowStorageSync: true)
        let plan = try h.store.componentSourcePlan(for: "acme/web")

        let pr = try await h.store.openComponentSourcePR(for: "acme/web").get()

        XCTAssertEqual(pr.number, 7)
        XCTAssertEqual(try git.run("branch", "--show-current"), plan.branch)
        let written = try git.run("diff", "--name-only", "origin/main", "origin/\(plan.branch)").split(separator: "\n").map(String.init)
        XCTAssertEqual(written, [
            "\(folder)/NoticeBanner.tsx", "\(folder)/PricingCard.tsx", "\(folder)/components.css", "\(folder)/index.ts", "\(folder)/storybook.html"
        ])
        XCTAssertEqual(try git.run("log", "-1", "--format=%s", "origin/\(plan.branch)"), "feat(design): add 2 components from Ferro Core")
        XCTAssertTrue(try h.store.componentSourcePlan(for: "acme/web").pending.isEmpty)
    }

    func testNoPullRequestOpensWithoutPermissionOrAChange() async throws {
        var result = await h.store.openComponentSourcePR(for: "acme/web")
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue("\($0.localizedDescription)".contains("Storage Sync"), "\($0)") }
        XCTAssertTrue(github.changeSets.isEmpty)

        h.store.policy = ProcessPolicy(readOnlyDefault: false, allowStorageSync: true)
        for file in try h.store.componentSourcePlan(for: "acme/web").files { try write(file.content, to: file.path, in: checkout) }
        result = await h.store.openComponentSourcePR(for: "acme/web")
        XCTAssertThrowsError(try result.get()) {
            XCTAssertEqual($0.localizedDescription, "acme/web already has these files. There is nothing to open a pull request for.")
        }
        XCTAssertTrue(github.changeSets.isEmpty)
    }

    // MARK: - Tools

    func testTheAssistantIsToldHowTheComponentsReachTheRepository() {
        let scope = AssistantDesignScope(systemID: "ferro-core", systemName: "Ferro Core", repositoryName: "acme/web", repositoryPath: checkout.path)
        XCTAssertTrue(scope.instruction.contains(
            "The repository gets the components through a pull request: project_sync_components writes them as code in its own stack, "
                + "once the person agrees. project_component_source shows what it would write."), scope.instruction)
    }

    func testAToolListsTheFilesAndAnotherOpensThePullRequest() async throws {
        var res = await h.call(.projectComponentSource, ["repo": "acme/web"])
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["stack"], "React with TypeScript")
        XCTAssertEqual(res.body["folder"], .string(folder))
        XCTAssertEqual(res.body["summary"], "6 new files")
        let second = res.body["files"]?.arrayValue?[1]
        XCTAssertEqual(second?["path"], .string("\(folder)/NoticeBanner.tsx"))
        XCTAssertEqual(second?["change"], "added")
        XCTAssertNil(second?["content"])
        XCTAssertNil(res.body["file"])

        res = await h.call(.projectComponentSource, ["repo": "acme/web", "file": .string("\(folder)/index.ts")])
        XCTAssertEqual(res.body["file"]?["content"]?.textValue?.contains("export { PricingCard } from \"./PricingCard\";"), true)
        res = await h.call(.projectComponentSource, ["repo": "acme/web", "file": "src/other.ts"])
        XCTAssertTrue(res.isError)

        h.store.policy = ProcessPolicy(readOnlyDefault: false, allowStorageSync: true)
        h.store.assistantConfig.accessMode = .workspace
        res = await h.call(.projectSyncComponents, ["repo": "acme/web"])
        XCTAssertEqual(res.body["confirmation_required"], true, "a pull request needs the person's yes")
        XCTAssertTrue(github.changeSets.isEmpty)

        res = await h.call(.projectSyncComponents, ["repo": "acme/web"], confirmed: true)
        XCTAssertFalse(res.isError, "\(res.body)")
        XCTAssertEqual(res.body["pr_url"], "https://example.test/44")
        XCTAssertEqual(github.changeSets.map(\.files.count), [6])
        XCTAssertEqual(github.changeSets.first?.title, "feat(design): add 2 components from Ferro Core")
    }
}
