import XCTest
import JavaScriptCore
@testable import FerroDesignerKit

@MainActor
final class AppDesignerToolsTests: XCTestCase {
    private var h: ToolHarness!
    private var repoURL: URL!
    private let repoName = "example-org/sample"

    override func setUp() async throws {
        h = try ToolHarness()
        repoURL = h.root.appendingPathComponent("clone", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try "<html><body style=\"color:#777777\">Hi</body></html>".write(
            to: repoURL.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        h.store.projects[0].repos = [
            LinkedRepo(fullName: repoName, platformTarget: "web-react", syncPath: "tokens.css", localPath: repoURL.path),
            LinkedRepo(fullName: "example-org/uncloned", platformTarget: "web-react", syncPath: "")
        ]
        h.store.appDesigner.surfaceTimeout = 0.2
    }

    override func tearDown() async throws {
        h.store.stopLiveRepoPreviewSync()
        h.cleanUp()
    }

    private func showPage(_ surface: FakePreviewSurface) {
        h.store.navigate(to: .appDesigner)
        h.store.selectedPreviewRepoFullName = repoName
        h.store.liveRepoURL = URL(string: "http://localhost:5173/")
        h.store.liveRepoState = .running(url: h.store.liveRepoURL, pid: nil, command: "npm run dev")
        h.store.appDesigner.surface = surface
    }

    private func message(_ body: ToolValue) -> String { body["error"]?.textValue ?? "" }

    // MARK: - Live override in the Inspect tab

    /// Picking an element fills the override fields. Only an edit by the person changes the page.
    func testPickingAnElementFillsTheOverrideButLeavesThePageAlone() throws {
        let surface = FakePreviewSurface()
        showPage(surface)
        try h.store.recordInspectedElement("""
        {"selector":"#buy","tag":"button","text":"Buy","computedColorHex":"#112233","computedBackgroundHex":"#445566","computedRadiusPx":4,"computedPadding":"8px"}
        """)
        XCTAssertEqual(h.store.appDesigner.overrideDraft.value, "#112233")
        XCTAssertTrue(surface.scripts.isEmpty)
    }

    func testEditingTheOverrideValueShowsItOnThePage() async throws {
        let surface = FakePreviewSurface()
        surface.replies = ["--color-accent": "#ff0000"]
        showPage(surface)
        _ = await h.store.editOverrideValue("#ff0000")?.value
        XCTAssertEqual(h.store.appDesigner.overrideDraft.value, "#ff0000")
        XCTAssertEqual(surface.scripts.count, 1)
        XCTAssertTrue(surface.scripts.first?.contains("--color-accent") ?? false)
    }

    func testAnOverrideThePageCannotTakeStaysInTheField() async throws {
        let surface = FakePreviewSurface()
        showPage(surface)
        XCTAssertNil(h.store.editOverrideValue("   "), "an empty value is not sent")
        h.store.appDesigner.overrideDraft.variable = "color-accent"
        XCTAssertNil(h.store.editOverrideValue("#ff0000"), "only a CSS variable can be changed on the page")
        XCTAssertEqual(h.store.appDesigner.overrideDraft.value, "#ff0000")
        h.store.appDesigner.overrideDraft.variable = "--color-accent"
        h.store.liveRepoURL = nil
        XCTAssertNil(h.store.editOverrideValue("#00ff00"), "no page is showing")
        XCTAssertTrue(surface.scripts.isEmpty)
    }


    private func metricsJSON() throws -> String {
        let metric = DOMElementMetric(
            selector: "#buy", tag: "button", text: "Buy", xPct: 10, yPct: 10, widthPx: 12, heightPx: 12,
            colorHex: "#777777", bgHex: "#777777", fontSizePx: 14, borderRadiusPx: 0, isClipped: false, role: "button")
        return String(decoding: try JSONEncoder().encode([metric]), as: UTF8.self)
    }

    func testAllTwentyToolsAreRegisteredAndNeedTheApp() async {
        let ids: Set<StudioCapabilityID> = [
            .appSourceSelect, .appPreviewStart, .appPreviewStop, .appPreviewStatus, .appRunSettingSet, .appViewportSet, .appPreviewOptionsSet,
            .appSnapshot, .appDomProbe, .appCritiqueRun, .appCritiqueFix, .appInspectElement, .appCssOverride, .appInspectorSet, .appDesignPreviewSet,
            .appComponentPlace, .appComponentRemove, .appComponentPlacements, .appComponentFromElement, .appSiteComponents
        ]
        XCTAssertEqual(Set(AppDesignerTools.tools.map(\.descriptor.id)), ids)
        XCTAssertTrue(AppDesignerTools.tools.allSatisfy(\.descriptor.requiresRunningApp))
        let headless = await h.call(.appPreviewStatus, live: false)
        XCTAssertTrue(headless.isError)
    }

    func testSelectSourceAcceptsClonedReposOnly() async {
        var res = await h.call(.appSourceSelect, ["source": "example-org/uncloned"])
        XCTAssertTrue(res.isError)
        XCTAssertTrue(message(res.body).contains("not cloned"))
        res = await h.call(.appSourceSelect, ["source": "example-org/none"])
        XCTAssertTrue(res.isError)
        res = await h.call(.appSourceSelect, ["source": "Example-Org/Sample"])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.appPreviewRepo?.fullName, repoName)
        XCTAssertEqual(h.store.activeRunPlan?.kind, .localHTML)
        res = await h.call(.appSourceSelect, ["source": "sandbox"])
        XCTAssertFalse(res.isError)
        XCTAssertNil(h.store.appPreviewRepo)
    }

    /// A glance at another tab must not end the work of a tool that is using the page.
    func testAPreviewThatAToolStartedOutlivesATabSwitch() async {
        let started = await h.call(.appPreviewStart, ["repo": .string(repoName)])
        XCTAssertFalse(started.isError, message(started.body))
        h.store.navigate(to: .projects)
        XCTAssertTrue(h.store.isAppPreviewActive)
        let stopped = await h.call(.appPreviewStop)
        XCTAssertFalse(stopped.isError, message(stopped.body))

        h.store.navigate(to: .appDesigner)
        h.store.startLiveRepoPreview(fullName: repoName)
        XCTAssertTrue(h.store.isAppPreviewActive)
        h.store.navigate(to: .projects)
        XCTAssertFalse(h.store.isAppPreviewActive, "a preview that a person started still ends with the tab")
    }

    func testACopyForToolsCanOpenBehindOtherWindows() {
        XCTAssertTrue(StudioLaunch.comesToFront(environment: [:]))
        XCTAssertTrue(StudioLaunch.comesToFront(environment: ["FERRO_DESIGNER_BACKGROUND": "0"]))
        XCTAssertFalse(StudioLaunch.comesToFront(environment: ["FERRO_DESIGNER_BACKGROUND": "1"]))
    }

    func testPreviewStartStatusAndStop() async {
        // A project opens on its cloned repository, so "no source" now means the sandbox was chosen.
        var res = await h.call(.appSourceSelect, ["source": "sandbox"])
        XCTAssertFalse(res.isError)
        res = await h.call(.appPreviewStart)
        XCTAssertTrue(res.isError, "no source selected")
        res = await h.call(.appPreviewStart, ["repo": .string(repoName)])
        XCTAssertFalse(res.isError, message(res.body))
        XCTAssertEqual(res.body["state"], "running")
        XCTAssertEqual(h.store.screen, .appDesigner)
        res = await h.call(.appPreviewStatus)
        XCTAssertTrue(res.body["url"]?.textValue?.hasSuffix("index.html") == true)
        XCTAssertEqual(res.body["page_loaded"], false)
        res = await h.call(.appPreviewStop)
        XCTAssertFalse(res.isError)
        res = await h.call(.appPreviewStop)
        XCTAssertTrue(res.isError, "nothing is running")
    }

    func testPreviewStartFailsForSourceOnlyRepo() async throws {
        try FileManager.default.removeItem(at: repoURL.appendingPathComponent("index.html"))
        let res = await h.call(.appPreviewStart, ["repo": .string(repoName)])
        XCTAssertTrue(res.isError)
        XCTAssertTrue(message(res.body).contains("no runnable"))
    }

    func testViewportAndOptionsValidateInput() async {
        var res = await h.call(.appViewportSet, ["width": 820])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.appDesigner.viewport, .split820)
        res = await h.call(.appViewportSet, ["width": 500])
        XCTAssertTrue(res.isError)
        res = await h.call(.appPreviewOptionsSet, ["target": "web · react", "light_mode": true])
        XCTAssertFalse(res.isError)
        XCTAssertEqual(h.store.persistence.loadSettings().activePreviewTarget, "Web · React")
        XCTAssertTrue(h.store.designSystemPreviewLightMode)
        XCTAssertEqual(h.store.persistence.loadSettings().designSystemLightModeByID["ferro-core"], true)
        res = await h.call(.appPreviewOptionsSet, ["target": "Amiga", "light_mode": false])
        XCTAssertTrue(res.isError)
        XCTAssertTrue(h.store.designSystemPreviewLightMode, "a rejected call must change nothing")
        res = await h.call(.appPreviewOptionsSet)
        XCTAssertTrue(res.isError)
    }

    func testWebToolsExplainWhyThePageIsUnavailable() async {
        h.store.selectedPreviewRepoFullName = nil
        var res = await h.call(.appSnapshot)
        XCTAssertTrue(message(res.body).contains("app_source_select"))
        h.store.selectedPreviewRepoFullName = repoName
        res = await h.call(.appDomProbe)
        XCTAssertTrue(message(res.body).contains("app_preview_start"))
        h.store.liveRepoURL = URL(string: "http://localhost:5173/")
        res = await h.call(.appSnapshot)
        XCTAssertTrue(res.isError)
        XCTAssertEqual(h.store.screen, .appDesigner, "the tool opens App Designer so the page can load")
        XCTAssertTrue(message(res.body).contains("did not load"))
        let surface = FakePreviewSurface()
        h.store.appDesigner.surface = surface
        h.store.liveRepoURL = URL(string: "https://example.com/")
        res = await h.call(.appSnapshot)
        XCTAssertTrue(message(res.body).contains("local"))
        XCTAssertTrue(surface.scripts.isEmpty)
    }

    func testSnapshotWritesPNG() async throws {
        let surface = FakePreviewSurface()
        showPage(surface)
        var res = await h.call(.appSnapshot)
        let path = try XCTUnwrap(res.body["path"]?.textValue)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: path)), surface.png)
        try FileManager.default.removeItem(atPath: path)
        surface.png = nil
        res = await h.call(.appSnapshot)
        XCTAssertTrue(res.isError)
    }

    func testProbeReturnsElementsAndRejectsGarbage() async throws {
        let surface = FakePreviewSurface()
        surface.replies = ["scrollWidth": try metricsJSON()]
        showPage(surface)
        var res = await h.call(.appDomProbe)
        XCTAssertEqual(res.body["elements"]?.arrayValue?.first?["selector"], "#buy")
        surface.replies = ["scrollWidth": "nope"]
        res = await h.call(.appDomProbe)
        XCTAssertTrue(res.isError)
    }

    func testCritiqueThenInspectorSelectionThenFixStagesPatchPerFile() async throws {
        let surface = FakePreviewSurface()
        surface.replies = ["scrollWidth": try metricsJSON()]
        showPage(surface)
        var res = await h.call(.appCritiqueFix)
        XCTAssertTrue(res.isError, "no critique yet")

        res = await h.call(.appCritiqueRun)
        XCTAssertFalse(res.isError, message(res.body))
        let findings = try XCTUnwrap(res.body["findings"]?.arrayValue)
        XCTAssertFalse(findings.isEmpty)
        XCTAssertEqual(h.store.appDesigner.inspectorTab, .critique)

        h.store.appDesigner.inspectorTab = .drift
        res = await h.call(.appInspectorSet, ["finding": .int(findings.count), "pins": false])
        XCTAssertFalse(res.isError, message(res.body))
        XCTAssertEqual(h.store.appDesigner.selectedAnnotationID, findings.last?["id"]?.textValue)
        XCTAssertEqual(h.store.appDesigner.inspectorTab, .critique)
        XCTAssertFalse(h.store.appDesigner.showsCritiquePins)
        res = await h.call(.appInspectorSet, ["finding": 999])
        XCTAssertTrue(res.isError)
        res = await h.call(.appInspectorSet)
        XCTAssertTrue(res.isError)

        for _ in 0..<2 {
            res = await h.call(.appCritiqueFix)
            XCTAssertFalse(res.isError, message(res.body))
        }
        let staged = h.store.stagedRepoPatches
        XCTAssertEqual(Set(staged.map(\.relativePath)).count, staged.count, "a repeat replaces the earlier patch")
        let tokens = try XCTUnwrap(staged.first { $0.relativePath == "tokens.css" })
        XCTAssertTrue(tokens.patchContent.contains("+++ b/tokens.css"))
        XCTAssertEqual(res.body["patches"]?.arrayValue?.count, staged.count)
    }

    func testInspectElementResolvesTokensAndReportsMissingElement() async {
        let surface = FakePreviewSurface()
        surface.replies = ["querySelector": ##"{"selector":"#buy","tag":"button","text":"Buy","computedColorHex":"#123456","computedBackgroundHex":"","computedRadiusPx":3,"computedPadding":"0px"}"##]
        showPage(surface)
        var res = await h.call(.appInspectElement, ["selector": "#buy"])
        XCTAssertFalse(res.isError, message(res.body))
        XCTAssertEqual(h.store.inspectedElement?.selector, "#buy")
        XCTAssertEqual(h.store.appDesigner.inspectorTab, .inspect)
        surface.replies = ["querySelector": #"{"error":"no element matches this selector"}"#]
        res = await h.call(.appInspectElement, ["selector": "#gone"])
        XCTAssertTrue(message(res.body).contains("no element matches"))
    }

    func testCssOverrideChecksNameAndConfirmsTheValue() async {
        let surface = FakePreviewSurface()
        surface.replies = ["setProperty": "rgb(1, 2, 3)"]
        showPage(surface)
        var res = await h.call(.appCssOverride, ["variable": "--accent", "value": "rgb(1, 2, 3)"])
        XCTAssertFalse(res.isError, message(res.body))
        res = await h.call(.appCssOverride, ["variable": "--accent", "value": "red; }"])
        XCTAssertTrue(res.isError, "the page kept another value")
        let sent = surface.scripts.count
        for name in ["accent", "--a'b", "--"] {
            res = await h.call(.appCssOverride, ["variable": .string(name), "value": "red"])
            XCTAssertTrue(res.isError)
        }
        XCTAssertEqual(surface.scripts.count, sent)
    }

    func testScriptsKeepHostileTextInsideStrings() throws {
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript("""
        var pwned = false, seen = null, stored = {};
        var window = {getComputedStyle: function() { return {}; }};
        var document = {
          querySelector: function(s) { seen = s; return null; },
          documentElement: {style: {
            setProperty: function(k, v) { stored[k] = v; },
            getPropertyValue: function(k) { return stored[k]; }
          }}
        };
        """)
        let hostile = "a\"'); pwned = true;//\\\n\u{2028}</script>"
        let echoed = context.evaluateScript(LiveInspectBridge.cssOverrideScript(varName: "--x", value: hostile))
        XCTAssertEqual(echoed?.toString(), hostile)
        let reply = context.evaluateScript(LiveInspectBridge.inspectElementScript(selector: hostile))
        XCTAssertTrue(reply?.toString().contains("error") == true)
        XCTAssertEqual(context.objectForKeyedSubscript("seen")?.toString(), hostile)
        XCTAssertEqual(context.objectForKeyedSubscript("pwned")?.toBool(), false)
        XCTAssertNil(context.exception)
    }
}
