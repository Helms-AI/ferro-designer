import XCTest
@testable import FerroDesignerKit

@MainActor
final class DesignerHandoffTests: XCTestCase {
    private var h: ToolHarness!
    private var checkout: RunFixture!
    private var thread: ToolValue!
    private let page = """
        export function Home() {
          const theme = "dark";
          function toggleTheme() {}
          function explore() {}
          function architecture() {}
          return <main>
            {/* Designer */}
          </main>;
        }

        """
    private let theme = """
        export interface ThemeSwitchProps {
          readonly theme: "dark" | "light";
          readonly onToggle: () => void;
        }
        export function ThemeSwitch({ theme, onToggle }: ThemeSwitchProps) {
          return <button onClick={onToggle} aria-label="Switch theme">{theme}</button>;
        }
        """

    override func setUp() async throws {
        h = try ToolHarness()
        checkout = try RunFixture([
            "src/pages/Home.tsx": page,
            "src/atoms/ThemeSwitch.tsx": theme,
            "src/organisms/HeroSection.tsx": """
                export interface HeroSectionProps {
                  readonly onExploreApplications: () => void;
                  readonly onViewArchitecture: () => void;
                }
                export function HeroSection({
                  onExploreApplications, onViewArchitecture
                }: HeroSectionProps) {
                  return <section><img src="/media/hero.jpg" />
                  <button onClick={onExploreApplications}>Explore</button>
                  <button onClick={onViewArchitecture}>Architecture</button></section>;
                }
                """,
            "public/media/hero.jpg": "asset data"
        ])
        h.store.projects[0].repos = [LinkedRepo(fullName: "demo/web", platformTarget: "web-react", syncPath: "", localPath: checkout.root.path)]
        try h.store.persistence.saveProjects(h.store.projects)
        h.store.setAssistantScopePreference(.activeProject)
        let brief = await h.call(.designerBrief, ["project": "demo", "request_id": "create",
            "outcomes": ["Build the homepage"], "references": ["Hero screenshot"]], origin: .cli)
        thread = try XCTUnwrap(brief.body["thread_id"])
        let update = await h.call(.designerConverse, ["project": "demo", "thread_id": thread,
            "request_id": "next", "message": "Review the hero", "artifact_id": "Home", "revision": "B"], origin: .mcp)
        XCTAssertFalse(update.isError)
        h.store.selectAssistantThread(id: try XCTUnwrap(thread.textValue))
        try h.store.postDesignerFeedback("Preserve the switch", artifactID: "Home", revision: "B")
    }

    override func tearDown() async throws {
        checkout?.cleanUp()
        h?.cleanUp()
    }

    private var placements: ToolValue {
        [["source": "src/atoms/ThemeSwitch.tsx", "bindings": ["theme": "theme", "onToggle": "toggleTheme"]],
         ["source": "src/organisms/HeroSection.tsx", "bindings": ["onExploreApplications": "explore", "onViewArchitecture": "architecture"]]]
    }

    private func call(_ action: String, _ values: [String: ToolValue] = [:]) async throws -> ToolValue {
        let id = try XCTUnwrap(StudioCapabilityCatalog.descriptor(mcpToolName: "designer_handoff")?.id)
        var args: [String: ToolValue] = ["project": "demo", "repo": "demo/web", "action": .string(action)]
        if action == "draft" {
            args.merge(["thread_id": thread, "artifact_id": "Home", "revision": "B", "page": "src/pages/Home.tsx",
                        "placements": placements, "acceptance": ["Switch persists on reload"]]) { _, new in new }
        }
        args.merge(values) { _, new in new }
        return await h.call(id, args, origin: .mcp, live: false).body
    }

    func testCatalogReadsTypedSourceAndKeepsDescriptionsSeparate() async throws {
        let result = try await call("catalog", ["sources": ["src/atoms/ThemeSwitch.tsx", "src/organisms/HeroSection.tsx"]])
        let sources = try XCTUnwrap(result["components"]?.arrayValue)
        let control = try XCTUnwrap(sources.first { $0["name"] == "ThemeSwitch" })
        XCTAssertEqual(control["callbacks"], ["onToggle"])
        XCTAssertEqual(control["inputs"]?["theme"], #""dark" | "light""#)
        XCTAssertEqual(sources.first { $0["name"] == "HeroSection" }?["callbacks"], ["onExploreApplications", "onViewArchitecture"])
        XCTAssertEqual(sources.first { $0["name"] == "Button" }?["kind"], "description")
    }

    func testDraftIsImmutableAndRechecksSourceAndReview() async throws {
        let draft = try await call("draft")
        XCTAssertEqual(draft["status"], "proposed", draft.jsonString)
        let id = try XCTUnwrap(draft["draft_id"])
        let diff = try XCTUnwrap(draft["diff"]?.textValue)
        XCTAssertTrue(diff.contains("import { ThemeSwitch } from \"../atoms/ThemeSwitch\";"))
        XCTAssertTrue(diff.contains("onToggle={toggleTheme}"))
        XCTAssertTrue(diff.contains("onExploreApplications={explore}"))
        XCTAssertTrue(diff.contains("onViewArchitecture={architecture}"))
        XCTAssertEqual(draft["assets"]?.arrayValue?.first?["path"], "public/media/hero.jpg")
        XCTAssertEqual(draft["review"]?["feedback"], "Preserve the switch")
        XCTAssertEqual(draft["references"], ["Hero screenshot"])
        XCTAssertEqual(draft["acceptance_status"], "not_run")
        let replay = try await call("draft")
        XCTAssertEqual(replay["draft_id"], id)
        let edited = try await call("draft", ["parent_id": id, "acceptance": ["Tab focus is visible"]])
        XCTAssertNotEqual(edited["draft_id"], id)
        let verified = try await call("verify", ["draft_id": id])
        XCTAssertEqual(verified["diff"], draft["diff"])
        XCTAssertEqual(try String(contentsOf: checkout.root.appendingPathComponent("src/pages/Home.tsx"), encoding: .utf8), page)
        try checkout.write("src/atoms/ThemeSwitch.tsx", theme + "\n// changed")
        let conflict = try await call("verify", ["draft_id": id])
        XCTAssertEqual(conflict["ok"], false)
        XCTAssertNil(conflict["diff"])
        try checkout.write("src/atoms/ThemeSwitch.tsx", theme)
        try h.store.postDesignerFeedback("Move it", artifactID: "Home", revision: "B")
        let revised = try await call("verify", ["draft_id": id])
        XCTAssertEqual(revised["ok"], false)
    }

    func testMissingCallbackAndUnsupportedStackProduceGuidanceOnly() async throws {
        let result = try await call("draft", ["placements": [["source": "src/atoms/ThemeSwitch.tsx",
                                                               "bindings": ["theme": "theme", "onToggle": "unknown"]]]])
        XCTAssertEqual(result["status"], "blocked")
        XCTAssertTrue(result["issues"]?.jsonString.contains("onToggle") == true)
        XCTAssertEqual(result["diff"], "")
        try checkout.write("src/Home.vue", "<main/>")
        let unsupported = try await call("draft", ["page": "src/Home.vue"])
        XCTAssertEqual(unsupported["status"], "guidance")
        XCTAssertEqual(unsupported["diff"], "")
    }

    func testRejectsUnreviewedRevisionAndEscapingOrTamperedInputs() async throws {
        try FileManager.default.createSymbolicLink(at: checkout.root.appendingPathComponent("src/pages/escape.tsx"),
                                                   withDestinationURL: h.root.appendingPathComponent("projects.json"))
        for args: [String: ToolValue] in [["revision": "A"], ["page": "../outside.tsx"], ["page": "src/pages/escape.tsx"],
                                        ["system": "wrong"], ["project": "other"], ["parent_id": "../other"]] {
            let rejected = try await call("draft", args)
            XCTAssertEqual(rejected["ok"], false, rejected.jsonString)
        }
        let draft = try await call("draft")
        let id = try XCTUnwrap(draft["draft_id"]?.textValue)
        let file = h.root.appendingPathComponent("handoffs/\(id).json")
        try Data("{}".utf8).write(to: file)
        let rejected = try await call("verify", ["draft_id": .string(id)])
        XCTAssertEqual(rejected["ok"], false)
    }

    func testSwiftUIProposalUsesSameModuleWithTypedAction() async throws {
        try checkout.write("Sources/App/ThemeSwitch.swift", """
            import SwiftUI
            struct ThemeSwitch: View {
                let onToggle: () -> Void
                var body: some View { Button("Toggle", action: onToggle) }
            }
            """)
        try checkout.write("Sources/App/Home.swift", """
            import SwiftUI
            struct Home: View {
                func toggleTheme() {}
                var body: some View {
                    // Designer
                }
            }
            """)
        let result = try await call("draft", ["page": "Sources/App/Home.swift", "placements": [
            ["source": "Sources/App/ThemeSwitch.swift", "bindings": ["onToggle": "toggleTheme"]]
        ]])
        XCTAssertEqual(result["status"], "proposed", result.jsonString)
        XCTAssertTrue(result["diff"]?.textValue?.contains("ThemeSwitch(onToggle: toggleTheme)") == true)
    }
}

extension DesignerHandoffTests {
    func testReviewAndBoardEvidenceCoverTheFilesAndChoice() async throws {
        let reviewID = UUID().uuidString
        let boardID = UUID().uuidString
        let image = "desktop.png"
        let folder = h.root.appendingPathComponent("reviews/demo/" + reviewID)
        let boardRoot = h.root.appendingPathComponent("designer-directions")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: boardRoot, withIntermediateDirectories: true)
        let png = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="))
        try png.write(to: folder.appendingPathComponent(image))
        let report: ToolValue = [
            "schema_version": 1, "project": "demo", "thread_id": thread,
            "artifact_id": "Home", "revision": "B", "review_id": .string(reviewID), "status": "completed",
            "surface": "web", "passed": true, "cases": [["image_path": .string(folder.appendingPathComponent(image).path)]]
        ]
        try Data(report.jsonString.utf8).write(to: folder.appendingPathComponent("report.json"))
        let lock = try XCTUnwrap(h.store.designSystems.first).computeLockSha256()
        let payload: ToolValue = [
            "schemaVersion": 1, "boards": [[
                "id": .string(boardID), "systemID": "ferro-core", "systemRevision": .string(lock), "revision": 2,
                "request": ["project": "demo", "thread": thread, "revision": 1],
                "decisions": [["directionID": "left", "region": "hero", "reason": "Keep contrast", "rejected": false, "evidence": "hero"]]
            ]]
        ]
        let boardFile = boardRoot.appendingPathComponent("boards.json")
        try Data(payload.jsonString.utf8).write(to: boardFile)
        let evidence: [String: ToolValue] = ["review_id": .string(reviewID), "board_id": .string(boardID)]
        let draft = try await call("draft", evidence)
        XCTAssertEqual(draft["status"], "proposed", draft.jsonString)
        let id = try XCTUnwrap(draft["draft_id"])
        XCTAssertEqual(draft["proof"]?["selections"]?["hero"], "left")
        XCTAssertEqual(draft["proof"]?["images"]?.arrayValue?.count, 1)
        try Data((payload.jsonString.replacingOccurrences(of: "left", with: "right")).utf8).write(to: boardFile)
        let boardConflict = try await call("verify", ["draft_id": id])
        XCTAssertEqual(boardConflict["ok"], false)
        try Data(payload.jsonString.utf8).write(to: boardFile)
        try (png + Data([1])).write(to: folder.appendingPathComponent(image))
        let photoConflict = try await call("verify", ["draft_id": id])
        XCTAssertEqual(photoConflict["ok"], false)
    }

    func testDataCannotStandInForAnActionAndOnlySourceDeclarationsAreBindings() async throws {
        try checkout.write("src/pages/Home.tsx", "// function missing() {}\n" + page)
        for binding in ["theme", "missing", "danger();"] {
            let result = try await call("draft", ["placements": [["source": "src/atoms/ThemeSwitch.tsx",
                                     "bindings": ["theme": "theme", "onToggle": .string(binding)]]]])
            XCTAssertEqual(result["status"], "blocked", binding)
            XCTAssertEqual(result["diff"], "")
        }
    }

    func testVerifyingChecksPageAssetAndSystem() async throws {
        let draft = try await call("draft")
        let id = try XCTUnwrap(draft["draft_id"])
        for (path, text) in [("src/pages/Home.tsx", page), ("public/media/hero.jpg", "asset data")] {
            try checkout.write(path, text + "\n")
            let response = try await call("verify", ["draft_id": id])
            XCTAssertEqual(response["ok"], false)
            try checkout.write(path, text)
        }
        h.store.designSystems[0].tokens[0].value = "#df00df"
        let changed = try await call("verify", ["draft_id": id])
        XCTAssertEqual(changed["ok"], false)
    }
}

extension DesignerHandoffTests {
    func testUnsupportedComponentSuppliesManualGuidanceAndDoesNotReadOutsideTheCheckout() async throws {
        try checkout.write("src/pages/Home.vue", "<main/>")
        try checkout.write("src/atoms/Switch.vue", "<button>Theme</button>")
        let draft = try await call("draft", ["page": "src/pages/Home.vue", "placements": [
            ["source": "src/atoms/Switch.vue", "bindings": [:]]
        ]])
        XCTAssertEqual(draft["status"], "guidance")
        XCTAssertEqual(draft["diff"], "")
        XCTAssertEqual(draft["components"]?.arrayValue?.first?["kind"], "unsupported")
        let invalid = try await call("draft", ["placements": [["source": "../Switch.vue", "bindings": [:]]]])
        XCTAssertEqual(invalid["ok"], false)
    }
}

extension DesignerHandoffTests {
    func testProductStagePinsTheWebsiteDraftChecksItsSurfaceAndNeverWritesTheProject() async throws {
        let mark = BrandMark(id: "symbol", title: "Symbol", role: .symbol, ground: .any, status: .chosen, rationale: "",
                             svg: #"<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32"><rect width="32" height="32" fill="navy"/></svg>"#)
        try h.store.saveBrandMark(mark, systemID: "ferro-core")
        let draft = try await call("draft")
        let id = try XCTUnwrap(draft["draft_id"])
        let tool = try XCTUnwrap(StudioCapabilityCatalog.descriptor(mcpToolName: "designer_product")?.id)
        let mismatch = await h.call(tool, ["action": "stage", "project": "demo", "native_repo": "demo/web", "native_handoff_id": id])
        XCTAssertTrue(mismatch.isError)
        let stage = await h.call(tool, ["action": "stage", "project": "demo", "web_repo": "demo/web", "web_handoff_id": id])
        XCTAssertEqual(stage.body["verified"], true, stage.body.jsonString)
        let file = checkout.root.appendingPathComponent("src/pages/Home.tsx")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), page)
        try (page + "// edited").write(to: file, atomically: true, encoding: .utf8)
        let verify = await h.call(tool, ["action": "verify", "project": "demo", "stage_id": try XCTUnwrap(stage.body["stage_id"])])
        XCTAssertEqual(verify.body["verified"], false)
        XCTAssertEqual(verify.body["drifts"], ["web_handoff"])
    }
}
