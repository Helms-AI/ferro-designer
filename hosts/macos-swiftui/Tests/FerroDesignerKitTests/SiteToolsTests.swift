import XCTest
@testable import FerroDesignerKit

@MainActor
final class SiteToolsTests: XCTestCase {
    private var h: ToolHarness!
    private var clone: URL!

    override func setUp() async throws {
        h = try ToolHarness()
        clone = h.root.appendingPathComponent("clone", isDirectory: true)
        try write("README.md", """
        # Anvil

        [![ci](https://x.test/b.svg)](https://x.test)

        Anvil is a **build tool** for [Ferro](https://x.test).

        ## Features
        - Builds in 40 ms with a warm cache
          on every platform
        - Short
        - [Technical architecture of this project](docs/guide.md)
        - Has a stable plugin interface for teams

        ## Install
        ```sh
        brew install anvil
        # a comment
        ```
        Token: ghp_abcdefghijklmnopqrstuvwxyz123456
        """)
        try write("package.json", "{\n  \"version\": \"2.1.0\",\n  \"description\": \"Fast builds\"\n}")
        try write("CHANGELOG.md", "# Changelog\n\n## [Unreleased]\n- not yet\n\n## [2.1.0]\n### Added\n- Remote cache for teams\n\n## [2.0.0]\n- Old news here")
        try write("docs/guide.md", "# Guide\n\nHow to begin.")
        try write("AGENTS.md", "# Rules\n\nFor agents.")
        try write("node_modules/x/README.md", "# Not ours")
        try write("src/app.css", "a { color: #3366ff; font-family: Inter, sans-serif; }")
        try write("src/main.ts", "export {}")
        h.store.projects[0].repos = [
            LinkedRepo(fullName: "acme/anvil", platformTarget: "web-react", syncPath: "", localPath: clone.path),
            LinkedRepo(fullName: "acme/remote", platformTarget: "web-react", syncPath: "")
        ]
    }

    override func tearDown() async throws { h.cleanUp() }

    private func write(_ path: String, _ text: String) throws {
        let file = clone.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    func testBriefGivesEachStatementItsSource() async throws {
        let r = await h.call(.repoBrief)
        XCTAssertFalse(r.isError, r.body.jsonString)
        let brief = try XCTUnwrap(r.body["briefs"]?.arrayValue?.first).decode(RepoBrief.self)
        XCTAssertEqual(brief.title, "Anvil")
        XCTAssertEqual(brief.version, "2.1.0")
        XCTAssertEqual(brief.summaries, [
            RepoFact(text: "Anvil is a build tool for Ferro.", source: "README.md:5"), RepoFact(text: "Fast builds", source: "package.json:3")
        ])
        XCTAssertEqual(brief.highlights.first, RepoFact(text: "Builds in 40 ms with a warm cache on every platform", source: "README.md:8"))
        XCTAssertEqual(brief.numbers.map(\.source), ["README.md:8"])
        XCTAssertEqual(brief.commands, [RepoFact(text: "brew install anvil", source: "README.md:16")])
        XCTAssertEqual(brief.recentChanges.map(\.text), ["Remote cache for teams"])
        XCTAssertEqual(brief.documents.map(\.path), ["docs/guide.md"])
        XCTAssertEqual(brief.colors.first?.hex.lowercased(), "#3366ff")
        XCTAssertEqual(brief.languages["TypeScript"], 1)
        XCTAssertFalse(r.body.jsonString.contains("ghp_"))
        XCTAssertEqual(r.body["not_cloned"], ["acme/remote"])
    }

    func testBriefKeepsALongClaimWholeAndSkipsLinkLists() async throws {
        let claim = "Packs whole cards into the token budget, " + String(repeating: "never cutting one in half, ", count: 14) + "in 10 ms"
        try write("README.md", "# Anvil\n\n## Features\n- \(claim)\n- [Technical architecture of this project](docs/guide.md)")
        let r = await h.call(.repoBrief, ["repos": ["acme/anvil"]])
        let brief = try XCTUnwrap(r.body["briefs"]?.arrayValue?.first).decode(RepoBrief.self)
        XCTAssertEqual(brief.highlights.map(\.text), [claim])
    }

    /// A misspelled option must not fall back to a wider result without a word.
    func testAnUnknownOptionIsRefusedWithTheRightName() async throws {
        let r = await h.call(.repoBrief, ["repo": "acme/anvil"])
        XCTAssertTrue(r.isError)
        let message = try XCTUnwrap(r.body["error"]?.textValue)
        XCTAssertTrue(message.contains("repo") && message.contains("repos"), message)
    }

    func testBriefNamesARepositoryItCannotRead() async {
        let unknown = await h.call(.repoBrief, ["repos": ["acme/none"]])
        XCTAssertTrue(unknown.isError)
        let remote = await h.call(.repoBrief, ["repos": ["acme/remote"]])
        XCTAssertTrue(remote.body["error"]?.textValue?.contains("repo_clone") == true)
    }

    func testBriefDoesNotFollowLinksOutOfTheCheckout() async throws {
        let secret = h.root.appendingPathComponent("secret.md")
        try Data("# Secret\n\nprivate words".utf8).write(to: secret)
        try FileManager.default.removeItem(at: clone.appendingPathComponent("README.md"))
        try FileManager.default.createSymbolicLink(at: clone.appendingPathComponent("README.md"), withDestinationURL: secret)
        let r = await h.call(.repoBrief, ["repos": ["acme/anvil"]])
        XCTAssertFalse(r.body.jsonString.contains("private words"))
    }

    func testNewSiteCarriesTheBrandAndCanRun() async throws {
        let r = await h.call(.siteCreate, ["name": "Anvil & Co", "starter": "scene"])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertEqual(r.body["repo"], "local/anvil-co")
        let folder = URL(fileURLWithPath: try XCTUnwrap(r.body["folder"]?.textValue))
        func text(_ path: String) throws -> String { try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8) }
        XCTAssertTrue(try text("index.html").contains("<h1>Anvil &amp; Co</h1>"))
        XCTAssertTrue(try text("src/tokens.css").contains("--color-accent:"))
        // A section can take the other color mode with data-theme.
        XCTAssertTrue(try text("src/tokens.css").contains("\n[data-theme=\"dark\"] {") || text("src/tokens.css").contains("\n[data-theme=\"light\"] {"))
        XCTAssertTrue(try text("src/stage.ts").contains("WebGPURenderer"))
        // three.js refreshes the camera only inside its own loop. A frame drawn outside it shows the previous position.
        XCTAssertFalse(try text("src/stage.ts").contains("frame(0)"), "draws outside the renderer's loop")
        XCTAssertTrue(try text("src/stage.ts").contains("else if (due > 0)"), "draws only after a change with reduced motion")
        // Only the repository that carries the product's name is its source.
        XCTAssertTrue(try text("SITE.md").contains("acme/anvil"))
        XCTAssertFalse(try text("SITE.md").contains("acme/remote"))
        XCTAssertTrue(try text("SITE.md").contains("1024 by 768"))
        XCTAssertNotNil(ToolValue(json: try text("package.json"))?["dependencies"]?["three"])
        let site = try XCTUnwrap(h.store.projects[0].repos.last)
        XCTAssertEqual(h.store.runPlan(for: site)?.kind, .webDevServer)
        XCTAssertEqual(try h.store.persistence.loadProjects().first?.repos.last?.fullName, "local/anvil-co")
    }

    /// An app screen is a window to work in, so it starts without the parts of a marketing page.
    func testAnAppScreenStartsAsAWindowNotAPage() async throws {
        let r = await h.call(.siteCreate, ["name": "Anvil & Co", "starter": "app"])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertEqual(r.body["starter"], "app")
        let folder = URL(fileURLWithPath: try XCTUnwrap(r.body["folder"]?.textValue))
        func text(_ path: String) throws -> String { try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8) }
        func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: folder.appendingPathComponent(path).path) }

        for path in ["src/motion.ts", "src/stage.ts", "src/install.ts", "docs-pages.ts", "content/docs/nav.json"] { XCTAssertFalse(exists(path), path) }
        let page = try text("index.html")
        for part in ["<h1", "aria-label=\"Items\"", "aria-label=\"Details\"", "role=\"status\""] { XCTAssertTrue(page.contains(part), part) }
        XCTAssertFalse(page.contains("href=\"docs/\""), "links to documentation that does not exist")
        let main = try text("src/main.ts")
        XCTAssertFalse(main.contains("startMotion") || main.contains("startInstall"), main)
        XCTAssertFalse(try text("vite.config.ts").contains("docs-pages"))
        XCTAssertFalse(try text("tsconfig.json").contains("docs-pages"))
        XCTAssertTrue(try text("src/app.css").contains("@media (max-width:"), "the two panes need a narrow layout")
        XCTAssertTrue(try text("src/tokens.css").contains("--color-accent:"))

        let notes = try text("SITE.md")
        for needed in ["one question", "empty", "1180", "real window"] { XCTAssertTrue(notes.contains(needed), needed) }
        XCTAssertFalse(notes.contains("installation line"), "asks an app screen for website content")
        XCTAssertEqual(h.store.runPlan(for: try XCTUnwrap(h.store.projects[0].repos.last))?.kind, .webDevServer)
    }

    func testAnUnknownStarterNamesTheRealOnes() async throws {
        let r = await h.call(.siteCreate, ["name": "Anvil", "starter": "poster"])
        XCTAssertTrue(r.isError)
        let message = try XCTUnwrap(r.body["error"]?.textValue)
        for kind in SiteStarterKind.allCases { XCTAssertTrue(message.contains(kind.rawValue), message) }
    }

    private func mark(_ name: String, _ role: BrandMarkRole, _ ground: BrandGround, product: String? = nil, status: BrandMarkStatus = .chosen) -> BrandMark {
        BrandMark(id: name, title: name, role: role, ground: ground, status: status, rationale: "", svg: "<svg id=\"\(name)\"/>", product: product)
    }

    func testNewSiteStartsWithTheBrandsOwnMarks() async throws {
        var brand = BrandKit(systemID: "")
        brand.name = "Acme"
        brand.marks = [
            mark("family-icon", .appIcon, .any), mark("family-dark", .symbol, .dark),
            mark("draft-icon", .appIcon, .any, product: "AnvilPro", status: .candidate),
            mark("anvil-icon", .appIcon, .any, product: "AnvilPro"), mark("anvil-dark", .symbol, .dark, product: "AnvilPro")
        ]
        for system in h.store.designSystems { h.store.brands[system.id] = brand }
        func folder(_ name: String) async throws -> URL {
            let r = await h.call(.siteCreate, ["name": .string(name)])
            return URL(fileURLWithPath: try XCTUnwrap(r.body["folder"]?.textValue))
        }
        func text(_ path: String, _ folder: URL) throws -> String { try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8) }

        // "Anvil Pro" is the product that the brand calls "AnvilPro".
        let product = try await folder("Anvil Pro")
        XCTAssertTrue(try text("public/favicon.svg", product).contains("anvil-icon"))
        XCTAssertTrue(try text("public/brand/symbol-dark.svg", product).contains("anvil-dark"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: product.appendingPathComponent("public/brand/symbol-light.svg").path))
        XCTAssertFalse(try text("SITE.md", product).contains("no logo"))

        let family = try await folder("Acme")
        XCTAssertTrue(try text("public/favicon.svg", family).contains("family-icon"))

        // Another product must not wear the family's own mark without anyone noticing.
        let other = try await folder("Bellows")
        XCTAssertFalse(try text("public/favicon.svg", other).contains("family-icon"))
        XCTAssertTrue(try text("SITE.md", other).contains("has no logo for Bellows"))
    }

    func testDocumentationCanLinkToAFileOfTheSite() throws {
        let builder = try XCTUnwrap(SiteStarter.docsFiles["docs-pages.ts"])
        XCTAssertTrue(builder.contains("existsSync(join(folder, '../../public', page))"))
    }

    /// Runs one TypeScript file with Node.js, and returns what it prints.
    private func runNode(_ script: String, in folder: URL) throws -> String {
        let node = ["/opt/homebrew/bin/node", "/usr/local/bin/node"].first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let node else { throw XCTSkip("Node.js is not installed") }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: node)
        process.arguments = ["--experimental-strip-types", "--no-warnings", script]
        process.currentDirectoryURL = folder
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let said = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return said
    }

    func testThePageGetsOnlyTheMotionValuesThatItsStylesRead() throws {
        let site = FileManager.default.temporaryDirectory.appendingPathComponent("motion-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: site) }
        try FileManager.default.createDirectory(at: site, withIntermediateDirectories: true)
        try #"{"type":"module"}"#.write(to: site.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
        try SiteStarter.motion.write(to: site.appendingPathComponent("motion.ts"), atomically: true, encoding: .utf8)
        // A page just large enough for the script: it keeps each value that the script writes to the root.
        try #"""
        const written: string[] = [], heard: Record<string, (event: unknown) => void> = {};
        const page = globalThis as unknown as Record<string, unknown>;
        Object.assign(page, {
          matchMedia: () => ({ matches: false }), innerHeight: 100, innerWidth: 100, scrollY: 0,
          requestAnimationFrame: (run: () => void) => { run(); return 1; },
          addEventListener: (name: string, run: (event: unknown) => void) => { heard[name] = run; },
          ResizeObserver: class { observe(): void {} }, IntersectionObserver: class { observe(): void {} },
          document: {
            body: {}, querySelectorAll: () => [], querySelector: () => null,
            styleSheets: [{ cssRules: [{ cssText: '.sky { opacity: var(--scroll); }' }] }, { get cssRules() { throw new Error('another site'); } }],
            documentElement: { scrollHeight: 1100, style: { setProperty: (name: string, value: string) => { written.push(`${name}=${value}`); } } }
          }
        });
        const { startMotion, motion } = await import('./motion.ts');
        startMotion();
        page['scrollY'] = 500; heard['scroll']?.({});
        heard['scroll']?.({});
        heard['pointermove']?.({ clientX: 75, clientY: 50 });
        console.log(written.join(' '), 'pointer', motion.pointerX);
        """#.write(to: site.appendingPathComponent("run.ts"), atomically: true, encoding: .utf8)

        XCTAssertEqual(try runNode("run.ts", in: site), "--scroll=0.0000 --scroll=0.5000 pointer 0.5\n")
    }

    func testEveryFaultyDocumentationPageIsNamedAtOnce() throws {
        let site = FileManager.default.temporaryDirectory.appendingPathComponent("docs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: site) }
        func put(_ path: String, _ text: String) throws {
            let file = site.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        try put("docs-pages.ts", XCTUnwrap(SiteStarter.docsFiles["docs-pages.ts"]))
        // A small stand-in for the Markdown package. It reads only links, which is all that this check needs.
        try put("node_modules/marked/package.json", #"{"name":"marked","type":"module","main":"index.js"}"#)
        try put("node_modules/marked/index.js", #"""
        export class Marked {
          constructor({ renderer }) { this.renderer = renderer; }
          parse(text) {
            const self = { parser: { parseInline: tokens => tokens[0].text } };
            return text.replace(/\[([^\]]+)\]\(([^)]+)\)/g, (_, words, href) => this.renderer.link.call(self, { href, tokens: [{ text: words }] }));
          }
        }
        """#)
        try put("package.json", #"{"type":"module"}"#)
        try put("content/docs/nav.json", #"[{"title":"Start","pages":["good","short","bare","linked","absent"]}]"#)
        try put("content/docs/good.md", "# Good\n\nA page that is fine.\n\nText.\n")
        try put("content/docs/short.md", "# Short\n\n## No summary line\n")
        try put("content/docs/bare.md", "No title here.\n")
        try put("content/docs/linked.md", "# Linked\n\nTwo bad links.\n\n[One](nowhere) and [two](lost#part).\n")
        try put("content/docs/spare.md", "# Spare\n\nNot in the list.\n")
        try put("run.ts", "import { writeDocs } from './docs-pages.ts';\ntry { writeDocs(process.cwd(), 'Site'); console.log('no error'); } catch (error) { console.log((error as Error).message); }\n")

        let said = try runNode("run.ts", in: site)

        for part in ["spare.md", "short.md must start with", "bare.md must start with", "linked.md links to \"nowhere\"", "linked.md links to \"lost#part\"", "absent.md"] {
            XCTAssertTrue(said.contains(part), "\(part) is missing from: \(said)")
        }
        XCTAssertFalse(said.contains("good.md"), said)
    }

    func testAHeadingNeverTakesTheNameOfAPartOfThePage() throws {
        let site = FileManager.default.temporaryDirectory.appendingPathComponent("docs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: site) }
        func put(_ path: String, _ text: String) throws {
            let file = site.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        try put("docs-pages.ts", XCTUnwrap(SiteStarter.docsFiles["docs-pages.ts"]))
        // A small stand-in for the Markdown package. It reads only second-level headings.
        try put("node_modules/marked/package.json", #"{"name":"marked","type":"module","main":"index.js"}"#)
        try put("node_modules/marked/index.js", #"""
        export class Marked {
          constructor({ renderer }) { this.renderer = renderer; }
          parse(text) {
            const self = { parser: { parseInline: tokens => tokens[0].text } };
            return text.replace(/^## (.+)$/gm, (_, words) => this.renderer.heading.call(self, { tokens: [{ text: words }], depth: 2 }));
          }
        }
        """#)
        try put("package.json", #"{"type":"module"}"#)
        try put("content/docs/nav.json", #"[{"title":"Start","pages":["vault"]}]"#)
        try put("content/docs/vault.md", "# Vault\n\nFind a picture.\n\n## Search\n\n## Results\n\n## Content\n")
        try put("run.ts", "import { writeDocs } from './docs-pages.ts';\nwriteDocs(process.cwd(), 'Site');\nconsole.log('written');\n")

        XCTAssertTrue(try runNode("run.ts", in: site).contains("written"))

        let page = try String(contentsOf: site.appendingPathComponent("docs/vault/index.html"), encoding: .utf8)
        let ids = page.matches(of: /\sid="([^"]+)"/).map { String($0.1) }
        XCTAssertTrue(ids.contains("search-2"), ids.joined(separator: " "))
        XCTAssertEqual(ids.count, Set(ids).count, ids.joined(separator: " "))
    }

    func testNewSiteHasDocumentation() async throws {
        let r = await h.call(.siteCreate, ["name": "Anvil"])
        let folder = URL(fileURLWithPath: try XCTUnwrap(r.body["folder"]?.textValue))
        func text(_ path: String) throws -> String { try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8) }
        XCTAssertTrue(try text("content/docs/install.md").hasPrefix("# Install\n\nHow to get Anvil"))
        XCTAssertTrue(try text("content/docs/nav.json").contains("\"install\""))
        XCTAssertTrue(try text("docs-pages.ts").contains("export function writeDocs"))
        XCTAssertTrue(try text("vite.config.ts").contains("writeDocs(root, site)"))
        XCTAssertTrue(try text("src/docs.css").contains("--color-text-primary"))
        XCTAssertTrue(try text("src/docs.css").contains(".code { position: relative; padding-right: 96px;"), "the copy button has its own space")
        XCTAssertTrue(try text("src/docs.css").contains(".docs main img { max-width: 100%; height: auto; }"))
        XCTAssertFalse(try text("src/docs.css").contains(".docs-search label { position: absolute"), "the search box keeps its visible label on phones")
        XCTAssertTrue(try text("src/docs.css").contains("main :is(td, li) > a:only-child { display: inline-flex; align-items: center; min-height: 44px"), "a link that stands alone is easy to hit")
        XCTAssertTrue(try text("index.html").contains("name=\"application-name\" content=\"Anvil\""))
        XCTAssertNotNil(ToolValue(json: try text("package.json"))?["devDependencies"]?["marked"])
    }

    /// A tiny transition on everything can leave inherited colours behind in Chrome, such as black text on black.
    func testReducedMotionSwitchesTransitionsOff() throws {
        let starter = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/FerroDesignerKit/SiteStarter.swift").standardizedFileURL, encoding: .utf8)
        XCTAssertTrue(starter.contains("transition: none !important"))
        XCTAssertFalse(starter.contains("transition-duration: 0.01ms"))
    }

    func testNewSiteNeverReplacesAnything() async throws {
        let parent = h.root.appendingPathComponent("mine", isDirectory: true)
        let taken = parent.appendingPathComponent("anvil", isDirectory: true)
        try FileManager.default.createDirectory(at: taken, withIntermediateDirectories: true)
        let r = await h.call(.siteCreate, ["name": "Anvil", "parent_dir": .string(parent.path)])
        XCTAssertTrue(r.isError)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: taken.path), [])
        XCTAssertEqual(h.store.projects[0].repos.count, 2)
        for name in ["../..", "!!!"] {
            let bad = await h.call(.siteCreate, ["name": .string(name)])
            XCTAssertTrue(bad.isError, name)
        }
    }

    /// A page called "Ferro" makes a link of 42 pixels, and AAA asks for 44.
    func testLinksToPagesWithShortNamesAreWideEnough() {
        let css = SiteStarter.docsFiles["src/docs.css"] ?? ""
        for rule in [".docs-list dt a {", ".docs-step a {"] {
            let body = css.components(separatedBy: rule).dropFirst().first?.prefix { $0 != "}" } ?? ""
            XCTAssertTrue(body.contains("min-width: 44px"), rule)
        }
    }
}
