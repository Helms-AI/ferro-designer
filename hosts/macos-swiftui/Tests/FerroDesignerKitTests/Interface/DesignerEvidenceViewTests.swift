import XCTest
@testable import FerroDesignerKit

@MainActor
final class DesignerEvidenceViewTests: XCTestCase {
    func testMissingOrUnsafeCapturesKeepTheReportWithoutShowingUnrelatedFiles() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        h.store.workspaceLayout.assistantDockEdge = .right
        h.store.aiDrawerOpen = true
        h.store.setAssistantScopePreference(.activeProject)
        let host = HostedStudio(store: h.store, width: 1250, height: 830)
        defer { host.close() }
        let result = await h.call(.designerBrief, ["project": "demo", "request_id": "create",
            "outcomes": ["Check the native window"]], origin: .cli)
        let thread = try XCTUnwrap(result.body["thread_id"])
        h.store.selectAssistantThread(id: try XCTUnwrap(thread.textValue))
        await host.screen.expect("Design brief")
        try host.screen.press("Design brief")
        let sheet = try await host.sheet()
        try sheet.press("Review evidence")
        await sheet.expect("No evidence in this thread")
        try sheet.press("Back to brief")
        let outside = h.root.appendingPathComponent("unrelated.png")
        let data = try XCTUnwrap(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+Xm1EAAAAASUVORK5CYII="))
        try data.write(to: outside)
        for revision in ["Wrong project", "Unscoped", "Escaped", "Symlink"] {
            let folder = try ReviewFolder(root: h.root, project: "demo", baselineID: nil)
            try folder.prepare()
            let local = folder.url.appendingPathComponent("window.png")
            try FileManager.default.createSymbolicLink(at: local, withDestinationURL: outside)
            _ = try folder.save([
                "project": revision == "Wrong project" ? "private" : "demo",
                "thread_id": revision == "Unscoped" ? .null : thread, "surface": "native",
                "artifact_id": "Window", "revision": .string(revision), "status": "observed",
                "width": 1, "height": 1, "elements": 3, "display_scale": 1,
                "image_path": .string(revision == "Escaped" ? outside.path : local.path)
            ])
        }
        try sheet.press("Review evidence")
        await sheet.expect("Window · Symlink")
        XCTAssertFalse(sheet.shows("Unscoped"))
        XCTAssertFalse(sheet.shows("Wrong project"))
        for revision in ["Escaped", "Symlink"] {
            try sheet.press("Review Window · \(revision)")
            await sheet.expect("Capture unavailable")
            XCTAssertFalse(sheet.shows("Compare captures"))
            XCTAssertFalse(sheet.shows("unrelated.png"))
        }
    }

    func testCompareSavedReviewsAndRecheckStagedSourceInTheBrief() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let page = """
        export function Home() {
          const theme = "dark";
          function toggleTheme() {}
          return <main>
            {/* Designer */}
          </main>;
        }

        """
        let source = """
        export interface ThemeSwitchProps {
          readonly theme: "dark" | "light";
          readonly onToggle: () => void;
        }
        export function ThemeSwitch({ theme, onToggle }: ThemeSwitchProps) {
          return <button onClick={onToggle} aria-label="Switch theme">{theme}</button>;
        }
        """
        let checkout = try RunFixture(["src/pages/Home.tsx": page, "src/atoms/ThemeSwitch.tsx": source])
        defer { checkout.cleanUp() }
        h.store.projects[0].repos = [LinkedRepo(fullName: "demo/web", platformTarget: "web-react", syncPath: "", localPath: checkout.root.path)]
        try h.store.persistence.saveProjects(h.store.projects)
        h.store.workspaceLayout.assistantDockEdge = .right
        h.store.aiDrawerOpen = true
        h.store.setAssistantScopePreference(.activeProject)
        let host = HostedStudio(store: h.store, width: 1250, height: 830)
        defer { host.close() }
        let brief = await h.call(.designerBrief, ["project": "demo", "request_id": "create",
            "outcomes": ["Design a homepage"]], origin: .cli)
        let thread = try XCTUnwrap(brief.body["thread_id"])
        let update = await h.call(.designerConverse, ["project": "demo", "thread_id": thread,
            "request_id": "next", "message": "Review home", "artifact_id": "Home", "revision": "B"], origin: .mcp)
        XCTAssertFalse(update.isError)
        h.store.selectAssistantThread(id: try XCTUnwrap(thread.textValue))
        try h.store.postDesignerFeedback("Preserve the switch", artifactID: "Home", revision: "B")
        let draft = await h.call(.designerHandoff, ["project": "demo", "repo": "demo/web", "action": "draft",
            "thread_id": thread, "artifact_id": "Home", "revision": "B", "page": "src/pages/Home.tsx",
            "placements": [["source": "src/atoms/ThemeSwitch.tsx", "bindings": ["theme": "theme", "onToggle": "toggleTheme"]]],
            "acceptance": ["Switch persists on reload"]], origin: .mcp, live: false)
        XCTAssertEqual(draft.body["status"], "proposed", draft.body.jsonString)
        let server = try CachingPictureServer(html: """
            <!doctype html><html lang="en"><title>Home</title>
            <style>body{background:white;color:black;font:16px system-ui}</style><h1>Meet the team</h1>
            """)
        h.store.liveRepoURL = try await server.start()
        var baseline: ToolValue?
        for revision in ["Reduced motion", "A", "B", "Other thread"] {
            let result = await h.call(.designerReview, ["project": "demo", "revision": .string(revision), "widths": [390],
                "motion": revision == "Reduced motion" ? "reduced" : "full",
                "thread_id": revision == "Other thread" ? "elsewhere" : thread, "artifact_id": "Home"], origin: .mcp)
            XCTAssertEqual(result.body["status"], "completed", result.body.jsonString)
            if revision == "A" { baseline = result.body["review_id"] }
            if revision == "B" {
                let url = URL(fileURLWithPath: try XCTUnwrap(result.body["report_path"]?.textValue))
                var saved = try JSONDecoder().decode([String: ToolValue].self, from: Data(contentsOf: url))
                guard case .object(var item) = saved["cases"]?.arrayValue?.first else {
                    return XCTFail("Missing saved screen")
                }
                item["comparison"] = ["provider": "Ferro Capture", "passed": true, "diff_percent": 0,
                                      "changed_pixels": 0, "regions": []]
                saved["cases"] = [.object(item)]
                saved["baseline"] = try XCTUnwrap(baseline)
                try JSONEncoder().encode(saved).write(to: url, options: .atomic)
            }
        }
        server.stop()

        await host.screen.expect("Design brief")
        try host.screen.press("Design brief")
        let sheet = try await host.sheet()
        await sheet.expect("Review evidence")
        try sheet.press("Review evidence")
        await sheet.expect("Home · B")
        XCTAssertFalse(sheet.shows("Other thread"))
        try sheet.press("Review Home · Reduced motion")
        await sheet.expect("No matching capture")
        XCTAssertFalse(sheet.shows("Compare captures"))
        try sheet.press("Review Home · B")
        await sheet.expect("Compare captures")
        await sheet.expect("Change from the original baseline")
        try sheet.press("Compare captures")
        await sheet.expect("No pixels changed")
        XCTAssertFalse(sheet.shows("Change from the original baseline"))
        try sheet.press("Show one")
        await sheet.expect("Change from the original baseline")
        try sheet.press("Draft Home · B")
        await sheet.expect("ThemeSwitch")
        await sheet.expect("Switch persists on reload")
        try sheet.press("Recheck draft")
        await sheet.expect("Source and review match this draft.")
        try checkout.write("src/atoms/ThemeSwitch.tsx", source + "\n// edited")
        try sheet.press("Recheck draft")
        await sheet.expect("Review a new draft")
        XCTAssertEqual(try String(contentsOf: checkout.root.appendingPathComponent("src/pages/Home.tsx"), encoding: .utf8), page)
        try sheet.press("Back to brief")
        await sheet.expect("Explore directions")
        let id = try XCTUnwrap(draft.body["draft_id"]?.textValue)
        let file = h.root.appendingPathComponent("handoffs/\(id).json")
        let saved = try String(contentsOf: file, encoding: .utf8)
        try saved.replacingOccurrences(of: "Switch persists", with: "Changed").write(to: file, atomically: true, encoding: .utf8)
        try sheet.press("Review evidence")
        await sheet.expect("Review Home · A")
        XCTAssertFalse(sheet.shows("Draft Home · B"))
    }
}
