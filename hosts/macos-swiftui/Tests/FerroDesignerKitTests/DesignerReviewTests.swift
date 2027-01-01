import AppKit
import XCTest
@testable import FerroDesignerKit

@MainActor
final class DesignerReviewTests: XCTestCase {
    private func review(_ h: ToolHarness, _ input: [String: ToolValue]) async throws -> ToolValue {
        let descriptor = try XCTUnwrap(StudioCapabilityCatalog.descriptor(mcpToolName: "designer_review"))
        let args: [String: ToolValue] = ["project": "demo", "revision": "r1", "widths": [390]]
        let result = await h.call(descriptor.id, args.merging(input) { _, new in new }, origin: .mcp)
        return result.body
    }

    private func fixture(fixed: Bool) -> String {
        """
        <!doctype html><html lang="en"><head><meta name="viewport" content="width=device-width">
        <title>Applications</title><style>
        html {background:white;color:#111} html[data-theme=dark] {background:#111;color:white}
        h1 {margin:0;height:48px;line-height:48px} #subhead {margin:0;line-height:28px}
        @media (max-width:420px) {#subhead {margin-top:\(fixed ? 0 : -11)px}}
        button,a {min-width:48px;min-height:48px;display:inline-block}
        </style></head><body>
        <button id="light" onclick="theme('light')">Light</button><button id="dark" onclick="theme('dark')">Dark</button>
        <h1 id="hero">Heading</h1><p id="subhead">See the applications</p>
        <button id="explore" onclick="\(fixed ? "apps.focus()" : "this.blur()")">Explore applications</button>
        <main id="apps" tabindex="-1">Applications</main>
        <script>function theme(t){document.documentElement.dataset.theme=t;localStorage.setItem('theme',t)}
        theme(localStorage.getItem('theme') || 'light')</script></body></html>
        """
    }

    func testReviewUsesRealWebKitAtThreeSizesInTwoThemesAndChecksReloadAndFocus() async throws {
        _ = NSApplication.shared
        let h = try ToolHarness()
        defer { h.cleanUp() }
        for fixed in [false, true] {
            let server = try CachingPictureServer(html: fixture(fixed: fixed))
            defer { server.stop() }
            h.store.liveRepoURL = try await server.start()
            let result = try await review(h, [
                "widths": [390, 820, 1440],
                "themes": [
                    ["name": "light", "selector": "#light", "expected": "html[data-theme=light]"],
                    ["name": "dark", "selector": "#dark", "expected": "html[data-theme=dark]"]
                ],
                "steps": [["action": "press", "selector": "#explore", "key": "Enter", "expect_focus": "#apps"]],
                "motion": "reduced"
            ])
            let cases = try XCTUnwrap(result["cases"]?.arrayValue, result.jsonString)
            XCTAssertEqual(cases.count, 6)
            for run in cases {
                XCTAssertEqual(run["theme_persisted"], true)
                XCTAssertEqual(run["input"], "simulated_page")
                let findings = try XCTUnwrap(run["findings"]?.arrayValue)
                let overlap = findings.first { $0["rule"] == "overlap" }
                if run["width"] == 390 && !fixed {
                    XCTAssertEqual(overlap?["overlap_px"], 11)
                } else {
                    XCTAssertNil(overlap)
                }
                XCTAssertEqual(findings.contains { $0["rule"] == "focus" }, !fixed)
                let path = try XCTUnwrap(run["image_path"]?.textValue)
                XCTAssertTrue(FileManager.default.fileExists(atPath: path))
            }
            XCTAssertNil(result["images"], "MCP must not attach images without consent")
        }
    }

    func testAmbiguousTargetsAndNonLocalPagesAreRefused() async throws {
        _ = NSApplication.shared
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let server = try CachingPictureServer(html: fixture(fixed: true))
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let response = try await review(h, ["steps": [["action": "press", "key": "Enter", "selector": "button", "expect_focus": "#apps"]]])
        XCTAssertEqual(response["ok"], false)
        XCTAssertTrue(response["error"]?.textValue?.contains("3") == true, response.jsonString)
        for args: [String: ToolValue] in [
            ["project": "missing"], ["page": "https://example.org"], ["widths": [20]],
            ["steps": [["action": "click", "selector": "#explore"]]], ["baseline": "../../invalid"]
        ] {
            let refused = try await review(h, args)
            XCTAssertEqual(refused["ok"], false, refused.jsonString)
        }
    }

    func testNativeCaptureNeedsOneSpecificWindowAndAnAvailableProvider() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let scoped = try await review(h, ["pid": 22, "window_id": 35])
        XCTAssertEqual(scoped["status"], "unavailable")
        XCTAssertEqual(scoped["passed"], false)
        XCTAssertNil(scoped["image_path"])
        let partial = try await review(h, ["pid": 22])
        XCTAssertEqual(partial["ok"], false)
    }
}

private struct ReviewReleaseRunner: ProcessRunning {
    func resolveExecutable(_ name: String) -> String? { "/test/\(name)" }
    func run(
        executable: String, args: [String], environment: [String: String], stdinData: Data?,
        cwd: URL?, timeoutSeconds: TimeInterval
    ) async -> ProcessResult {
        let json: String
        if args == ["--version"] {
            json = executable.contains("desktop") ? #"{"ok":true,"data":{"version":"0.220.0"}}"# : #"{"version":"0.4.1"}"#
        } else if args.first == "capture-assert-visual", args.contains("--path"), args.contains("--baseline") {
            json = #"{"schema_version":1,"command":"capture-assert-visual","ok":true,"data":{"passed":false,"totalPixels":351000,"changedPixels":400,"diffPercent":0.114,"changedRegions":[{"x":12,"y":27,"width":20,"height":20,"changedPixels":400}]}}"#
        } else {
            json = #"{"ok":false,"error":{"code":"PERMISSION_DENIED","message":"Screen recording permission denied"}}"#
        }
        return ProcessResult(exitCode: 0, stdout: json, stderr: "")
    }
}

extension DesignerReviewTests {
    func testChangedCaptureVerdictIsReadEvenWhenTheCommandSucceeds() async throws {
        _ = NSApplication.shared
        let h = try ToolHarness(processRunner: ReviewReleaseRunner())
        defer { h.cleanUp() }
        let server = try CachingPictureServer(html: fixture(fixed: true))
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let result = try await review(h, [:])
        let id = try XCTUnwrap(result["review_id"])
        let comparison = try await review(h, ["baseline": id, "revision": "r2"])
        let metric = try XCTUnwrap(comparison["cases"]?.arrayValue?.first?["comparison"], comparison.jsonString)
        XCTAssertEqual(metric["passed"], false)
        XCTAssertEqual(metric["provider"], "ferro-capture")
        XCTAssertEqual(metric["regions"]?.arrayValue?.count, 1)
        XCTAssertEqual(comparison["passed"], false)
        let different = try await review(h, ["baseline": id, "widths": [820]])
        XCTAssertEqual(different["ok"], false)
        let denied = try await review(h, ["pid": 22, "window_id": 35])
        XCTAssertEqual(denied["status"], "unavailable")
        XCTAssertEqual(denied["passed"], false)
        XCTAssertTrue(denied["reason"]?.textValue?.lowercased().contains("permission") == true)
    }

    func testRealCaptureComparesTwoLocalRunsWhenExplicitlyConfigured() async throws {
        guard ProcessInfo.processInfo.environment["FERRO_CAPTURE_BIN"] != nil else {
            throw XCTSkip("Run with the released Ferro Capture CLI to compare two images.")
        }
        _ = NSApplication.shared
        let h = try ToolHarness(processRunner: LiveProcessRunner())
        defer { h.cleanUp() }
        let server = try CachingPictureServer(html: fixture(fixed: true))
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let result = try await review(h, [:])
        let id = try XCTUnwrap(result["review_id"])
        let compared = try await review(h, ["baseline": id, "revision": "r2", "max_diff_percent": 1])
        let metric = try XCTUnwrap(compared["cases"]?.arrayValue?.first?["comparison"], compared.jsonString)
        XCTAssertEqual(metric["provider"], "ferro-capture")
        XCTAssertEqual(metric["passed"], true)
    }
}

extension DesignerReviewTests {
    func testKeyboardReviewExercisesWebKitTabTraversalInItsOwnWindow() async throws {
        _ = NSApplication.shared
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let server = try CachingPictureServer(html: """
            <!doctype html><html lang="en"><head><title>Keys</title></head><body>
            <input id="one" aria-label="First"><input id="two" aria-label="Next"></body></html>
            """)
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let result = try await review(h, [
            "input": "webkit_keyboard",
            "steps": [["action": "press", "key": "Tab", "selector": "#one", "expect_focus": "#two"]]
        ])
        let run = try XCTUnwrap(result["cases"]?.arrayValue?.first, result.jsonString)
        XCTAssertEqual(run["input"], "webkit_keyboard")
        XCTAssertEqual(run["steps"]?.arrayValue?.first?["passed"], true, result.jsonString)
    }
}

extension DesignerReviewTests {
    /// Optional local acceptance run. Keep the evidence in a separate, explicitly supplied demo folder.
    func testProjectReviewFixture() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let url = env["FERRO_REVIEW_FIXTURE_URL"].flatMap(URL.init(string:)),
              let fixture = env["FERRO_REVIEW_FIXTURE_DATA"], let revision = env["FERRO_REVIEW_FIXTURE_REVISION"] else {
            throw XCTSkip("Supply a local Ferro Website build and a dedicated review data folder.")
        }
        _ = NSApplication.shared
        let persistence = DiskPersistenceStore(rootURL: URL(fileURLWithPath: fixture))
        let projectID = "ferro-website"
        if persistence.loadProjects().isEmpty {
            try persistence.saveProjects([GitHubProject(id: projectID, name: "Ferro Website", designSystemId: "", repos: [])])
        }
        let store = StudioStore.isolated(persistence: persistence, processRunner: LiveProcessRunner())
        store.loadPersistedState()
        store.liveRepoURL = url
        let dispatcher = StudioToolDispatcher(store: store, isLiveApp: true)
        var args: StudioToolArguments = .init([
            "project": .string(projectID), "revision": .string(revision),
            "widths": [390, 820, 1440], "input": "webkit_keyboard", "motion": "reduced",
            "themes": [
                ["name": "light", "selector": ".site-header .icon-btn", "expected": "html[data-theme=light]"],
                ["name": "dark", "selector": ".site-header .icon-btn", "expected": "html[data-theme=dark]"]
            ],
            "steps": [["action": "press", "selector": ".hero-actions .btn-primary", "key": "Enter", "expect_focus": "#applications-heading"]]
        ])
        if let baseline = env["FERRO_REVIEW_FIXTURE_BASELINE"] { args["baseline"] = .string(baseline) }
        let result = await dispatcher.execute(.designerReview, arguments: args, origin: .mcp)
        XCTAssertFalse(result.isError, String(result.json.prefix(350)))
        let report = try XCTUnwrap(ToolValue(json: result.json))
        let cases = try XCTUnwrap(report["cases"]?.arrayValue)
        XCTAssertEqual(cases.count, 6)
        let corrected = env["FERRO_REVIEW_FIXTURE_BASELINE"] != nil
        for run in cases {
            XCTAssertEqual(run["theme_persisted"], true)
            let findings = try XCTUnwrap(run["findings"]?.arrayValue)
            XCTAssertEqual(findings.contains { $0["rule"] == "focus" }, !corrected)
            if run["width"] == 390 {
                let obscured = findings.first { $0["rule"] == "sticky_overlap" }
                if corrected { XCTAssertNil(obscured) }
                else { XCTAssertEqual(Double(obscured?["overlap_px"]?.textValue ?? "") ?? 0, 11, accuracy: 0.5) }
            }
        }
    }
}

extension DesignerReviewTests {
    func testCaptureIdentifiesOnlyUnavailableImagesInViewAndKeepsSourcesPrivate() async throws {
        _ = NSApplication.shared
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let server = try CachingPictureServer(html: """
            <!doctype html><html lang="en"><head><title>Pictures</title></head>
            <body><img id="art" src="data:image/png,invalid-content" width="120" height="90" alt="Example">
            <img hidden src="data:image/png,off" alt="">
            <div style="height:1600px"></div><img src="data:image/png,below" width="64" height="64" alt="Logo">
            </body></html>
            """)
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let report = try await review(h, [:])
        let findings = try XCTUnwrap(report["cases"]?.arrayValue?.first?["findings"]?.arrayValue, report.jsonString)
        let missing = findings.filter { $0["rule"] == "image_unavailable" }
        XCTAssertEqual(missing.count, 1)
        XCTAssertEqual(missing.first?["target"], "#art")
        XCTAssertFalse(missing.contains { $0.jsonString.contains("invalid-content") })
    }

    func testKeyboardEvidenceDistinguishesAnOffscreenDestinationFromFailedFocus() async throws {
        _ = NSApplication.shared
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let server = try CachingPictureServer(html: """
            <!doctype html><html lang="en"><head><title>Still here</title></head>
            <body><button id="open">Open</button><main style="margin-top:1400px" id="target">Destination</main></body></html>
            """)
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let report = try await review(h, [
            "input":"webkit_keyboard",
            "steps":[["action":"press", "selector":"#open", "key":"Enter", "expect_focus":"#target"]]
        ])
        let step = try XCTUnwrap(report["cases"]?.arrayValue?.first?["steps"]?.arrayValue?.first, report.jsonString)
        XCTAssertEqual(step["passed"], false)
        XCTAssertTrue(step["actual"]?.textValue?.contains("did not settle in view") == true)
    }

    func testKeyboardEvidenceWaitsForTheDestinationAfterADelayedScroll() async throws {
        _ = NSApplication.shared
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let server = try CachingPictureServer(html: """
            <!doctype html><html lang="en"><head><title>Navigation</title>
            <style>body,h2 {margin:0} header {position:sticky;top:0;height:59px;background:white}
            main {height:1550px} section {height:1200px;padding-top:48px}</style></head>
            <body><header>Menu</header><main>
            <button id="open" onclick="setTimeout(() => document.querySelector('section').scrollIntoView(), 2200)">Open</button>
            </main><section><h2 id="target">Destination</h2></section></body></html>
            """)
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let report = try await review(h, [
            "input":"webkit_keyboard",
            "steps":[["action":"press", "selector":"#open", "key":"Enter", "expect_focus":"#target"]]
        ])
        let findings = try XCTUnwrap(report["cases"]?.arrayValue?.first?["findings"]?.arrayValue, report.jsonString)
        XCTAssertTrue(findings.contains { $0["rule"] == "focus" })
        XCTAssertEqual(findings.first { $0["rule"] == "sticky_overlap" }?["overlap_px"], 11)
    }

    func testStickyHeaderObscuresElevenPixelsAndTheSameSwitchSelectsBothThemes() async throws {
        _ = NSApplication.shared
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let server = try CachingPictureServer(html: """
            <!doctype html><html lang="en"><head><title>Sticky</title><style>
            body, h2 { margin:0 } header { position:sticky; top:0; background:white; height:59px; z-index:10 }
            #start {height:600px} #next{height:1200px;padding-top:48px}
            </style></head><body><header><button id="toggle" onclick="toggle()">Switch</button></header>
            <div id="start"><button id="go" onclick="document.querySelector('#next').scrollIntoView()">Go</button></div>
            <section id="next"><h2 id="title">Title</h2></section>
            <script>let root=document.documentElement;root.dataset.theme=localStorage.getItem('t')||'dark';
            function toggle(){root.dataset.theme=root.dataset.theme==='dark'?'light':'dark';localStorage.setItem('t',root.dataset.theme)}
            </script></body></html>
            """)
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let result = try await review(h, [
            "artifact_id": "home", "thread_id": "shared",
            "themes": [
                ["name": "light", "selector": "#toggle", "expected": "html[data-theme=light]"],
                ["name": "dark", "selector": "#toggle", "expected": "html[data-theme=dark]"]
            ],
            "steps": [["action": "press", "key": "Enter", "selector": "#go", "expected": "#title"]]
        ])
        XCTAssertEqual(result["artifact_id"], "home")
        XCTAssertEqual(result["thread_id"], "shared")
        for run in try XCTUnwrap(result["cases"]?.arrayValue, result.jsonString) {
            XCTAssertEqual(run["theme_persisted"], true)
            let finding = run["findings"]?.arrayValue?.first { $0["rule"] == "sticky_overlap" }
            XCTAssertEqual(finding?["overlap_px"], 11)
        }
    }
}

extension DesignerReviewTests {
    /// A clean evidence frame has to be captured before the contrast sampler temporarily hides text.
    func testRealKeyActivatesScrollAndEvidenceKeepsVisibleText() async throws {
        _ = NSApplication.shared
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let server = try CachingPictureServer(html: """
            <!doctype html><html lang="en"><head><title>Evidence</title>
            <style>* { margin:0 } #action {height:60px} #start {height:1400px}
            #destination {height:1300px;background:linear-gradient(white,white);color:black}
            h1 {font-size:60px}</style></head><body>
            <section id="start"><button id="action" onclick="document.querySelector('#destination').scrollIntoView()">Explore</button></section>
            <div id="destination"><h1 id="title">TEST</h1></div></body></html>
            """)
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let report = try await review(h, [
            "input": "webkit_keyboard", "steps": [["action": "press", "selector": "#action", "key": "Enter", "expect_focus": "#title"]]
        ])
        let shot = try XCTUnwrap(report["cases"]?.arrayValue?.first?["image_path"]?.textValue, report.jsonString)
        let image = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: URL(fileURLWithPath: shot))))
        let dark = (0..<70).reduce(0) { sum, row in
            sum + (0..<165).filter { x in
                (image.colorAt(x: x, y: row)?.usingColorSpace(.sRGB)?.redComponent ?? 1) < 0.15
            }.count
        }
        XCTAssertGreaterThan(dark, 600, "Expected black heading text after the keyboard action")
    }
}

extension DesignerReviewTests {
    func testObserveSpecificNativeFixture() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let pid = env["FERRO_REVIEW_NATIVE_PID"].flatMap(Int.init),
              let window = env["FERRO_REVIEW_NATIVE_WINDOW"].flatMap(Int.init),
              let fixture = env["FERRO_REVIEW_FIXTURE_DATA"] else {
            throw XCTSkip("Set the PID and window number of an isolated native fixture.")
        }
        let persistence = DiskPersistenceStore(rootURL: URL(fileURLWithPath: fixture))
        let projectID = "ferro-website"
        if persistence.loadProjects().isEmpty {
            try persistence.saveProjects([GitHubProject(id: projectID, name: "Ferro Website", designSystemId: "", repos: [])])
        }
        let store = StudioStore.isolated(persistence: persistence, processRunner: LiveProcessRunner())
        store.loadPersistedState()
        let dispatcher = StudioToolDispatcher(store: store, isLiveApp: true)
        let observed = await dispatcher.execute(.designerReview, arguments: .init([
            "project": .string(projectID), "revision": "native-fixture",
            "pid": .int(pid), "window_id": .int(window)
        ]), origin: .mcp)
        let result = try XCTUnwrap(ToolValue(json: observed.json))
        XCTAssertEqual(result["status"], "observed", observed.json)
        XCTAssertEqual(result["pid"], .int(pid))
        XCTAssertEqual(result["window_id"], .int(window))
        XCTAssertNotNil(result["display_scale"])
        let file = try XCTUnwrap(result["tree_path"]?.textValue)
        let tree = try JSONDecoder().decode([ToolValue].self, from: Data(contentsOf: URL(fileURLWithPath: file)))
        XCTAssertEqual(tree.first?["role"], "AXWindow")
        XCTAssertEqual(tree.first?["bounds"]?["x"], 0)
        XCTAssertEqual(tree.first?["bounds"]?["width"], result["width"])
        XCTAssertTrue(tree.contains { $0["role"] == "AXButton" })
    }
}

extension DesignerReviewTests {
    func testOnlyAnApprovedWebReviewAttachesAPicture() async throws {
        _ = NSApplication.shared
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let server = try CachingPictureServer(html: fixture(fixed: true))
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let args: [String: ToolValue] = ["project": "demo", "revision": "r1", "widths": [390], "share_images": true]
        let refused = await h.call(.designerReview, args, origin: .mcp)
        XCTAssertEqual(refused.body["confirmation_required"], true)
        XCTAssertNil(refused.body["images"])
        let approved = await h.call(.designerReview, args, origin: .mcp, confirmed: true)
        let image = try XCTUnwrap(approved.body["images"]?.arrayValue?.first?["path"]?.textValue)
        XCTAssertTrue(FileManager.default.fileExists(atPath: image))
        let native = await h.call(.designerReview, ["project": "demo", "revision": "r1", "share_images": true,
                                                    "pid": 35, "window_id": 35], origin: .mcp, confirmed: true)
        XCTAssertTrue(native.isError)
        XCTAssertNil(native.body["images"])
    }

    func testOffscreenOutcomeIsNotVisibleAndKeyboardTargetsAreUnique() async throws {
        _ = NSApplication.shared
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let server = try CachingPictureServer(html: """
        <!doctype html><html><head><title>Outcome</title></head><body>
        <header><button>Open</button></header>
        <main><button>Close</button><div style="height:1800px"></div><h1 id="end">End</h1></main>
        </body></html>
        """)
        defer { server.stop() }
        h.store.liveRepoURL = try await server.start()
        let report = try await review(h, [
            "steps": [["action": "click", "selector": "header button", "expected": "#end"]]
        ])
        let run = try XCTUnwrap(report["cases"]?.arrayValue?.first)
        XCTAssertEqual(run["steps"]?.arrayValue?.first?["passed"], false)
        let targets = try XCTUnwrap(run["keyboard_order"]?.arrayValue)
        XCTAssertEqual(targets.count, 2)
        XCTAssertNotEqual(targets.first, targets.last)
    }
}
