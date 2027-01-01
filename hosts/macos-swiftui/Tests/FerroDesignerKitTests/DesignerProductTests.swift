import AppKit
import XCTest
@testable import FerroDesignerKit

@MainActor
final class DesignerProductTests: XCTestCase {
    private func choose(_ h: ToolHarness, changed: Bool = false) throws {
        let system = try XCTUnwrap(h.store.designSystems.first?.id)
        let shape = changed ? ##"<path fill="#ff7038" d="M2 2H30V10H10V14H25V22H10V30H2Z"/>"## :
            #"<rect width="32" height="32" fill="royalblue" rx="7"/>"#
        let mark = BrandMark(id: "pilot", title: "Ferro", role: .symbol, ground: .any, status: .chosen,
                             rationale: "Test identity",
                             svg: "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 32 32\" width=\"32\" height=\"32\">" + shape + "</svg>")
        try h.store.saveBrandMark(mark, systemID: system)
    }

    private func call(_ h: ToolHarness, _ args: [String: ToolValue] = [:]) async throws -> ToolValue {
        let tool = try XCTUnwrap(StudioCapabilityCatalog.descriptor(mcpToolName: "designer_product"))
        let defaults: [String: ToolValue] = ["project": "demo", "action": "stage"]
        return await h.call(tool.id, defaults.merging(args) { _, new in new }, origin: .mcp).body
    }

    func testRealFilesAndTwoIndependentDestinationsShareOneBrandRevision() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        try choose(h)
        let stage = try await call(h)
        let root = URL(fileURLWithPath: try XCTUnwrap(stage["folder"]?.textValue, stage.jsonString))
        let id = try XCTUnwrap(stage["stage_id"])
        let same = try await call(h)
        XCTAssertEqual(same["stage_id"], id)
        XCTAssertEqual(stage["verified"], true)
        XCTAssertEqual(stage["destinations"]?.arrayValue?.count, 3)
        for theme in ["light", "dark"] {
            for size in [16, 32, 128] {
                let url = root.appendingPathComponent("icons/\(theme)-\(size).png")
                let image = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: url)))
                XCTAssertEqual(image.pixelsWide, size)
                XCTAssertEqual(image.pixelsHigh, size)
                XCTAssertGreaterThan(image.colorAt(x: size / 2, y: size / 2)?.alphaComponent ?? 0, 0.8)
            }
        }
        for path in ["web/index.html", "web/favicon.png", "web/mark-light.svg", "web/social-dark.png",
                     "native/Welcome.swift", "native/Assets.xcassets/AppIcon.appiconset/Contents.json",
                     "native/Assets.xcassets/Brand.imageset/Contents.json"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path), path)
        }
        let web = try await call(h, ["stage_id": id, "action": "adopt", "destination": "web"])
        XCTAssertEqual(web["verified"], true)
        let deferred = try await call(h, ["stage_id": id, "action": "defer", "destination": "native"])
        let statuses = try XCTUnwrap(deferred["destinations"]?.arrayValue)
        for (destination, status) in [("web","adopted"), ("native","deferred"), ("icons","staged")] {
            XCTAssertEqual(statuses.first { $0["destination"]?.textValue == destination }?["status"]?.textValue, status)
        }
    }

    func testOneMarkChangePropagatesAndAnOutdatedFaviconIsIdentifiedWithoutRepairingIt() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        try choose(h)
        let first = try await call(h)
        let oldID = try XCTUnwrap(first["stage_id"])
        let old = URL(fileURLWithPath: try XCTUnwrap(first["folder"]?.textValue)).appendingPathComponent("web/favicon.png")
        let bytes = try Data(contentsOf: old)
        try choose(h, changed: true)
        let stale = try await call(h, ["action": "verify", "stage_id": oldID])
        XCTAssertEqual(stale["verified"], false)
        let replaced = try await call(h, ["previous_id": oldID])
        XCTAssertNotEqual(first["brand_revision"], replaced["brand_revision"])
        let changed = try XCTUnwrap(replaced["changed"]?.arrayValue?.compactMap(\.textValue))
        for prefix in ["web/", "native/", "icons/"] {
            XCTAssertTrue(changed.contains { $0.hasPrefix(prefix) }, prefix)
        }
        let freshID = try XCTUnwrap(replaced["stage_id"])
        let new = URL(fileURLWithPath: try XCTUnwrap(replaced["folder"]?.textValue)).appendingPathComponent("web/favicon.png")
        XCTAssertNotEqual(try Data(contentsOf: new), bytes)
        try bytes.write(to: new, options: .atomic)
        let drift = try await call(h, ["action": "verify", "stage_id": freshID])
        XCTAssertEqual(drift["verified"], false)
        XCTAssertEqual(drift["drifts"], ["web/favicon.png"])
        let refused = try await call(h, ["action": "adopt", "stage_id": freshID, "destination": "web"])
        XCTAssertEqual(refused["ok"], false)
        XCTAssertEqual(try Data(contentsOf: new), bytes)
        XCTAssertEqual(try Data(contentsOf: old), bytes)
    }

    func testNoMarkUnknownScopeAndInvalidReferencesAreRefused() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let empty = try await call(h)
        XCTAssertEqual(empty["ok"], false)
        try choose(h)
        for bad: [String: ToolValue] in [
            ["project":"other"], ["system":"another"], ["product":"absent"], ["previous_id":"../bad"],
            ["web_handoff_id":"missing"], ["native_repo":"demo/mobile"], ["action":"verify","stage_id":"../bad"],
            ["action":"adopt", "destination":"unknown"]
        ] {
            let response = try await call(h, bad)
            XCTAssertEqual(response["ok"], false, response.jsonString)
        }
    }
}

extension DesignerProductTests {
    func testBothGroundsUseTheirOwnChosenDrawingAndAStagedSymlinkCannotRedirectARead() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        try choose(h)
        let system = try XCTUnwrap(h.store.designSystems.first?.id)
        var mark = try XCTUnwrap(h.store.brand(for: system).marks.first)
        mark.id = "night"
        mark.ground = .dark
        mark.svg = mark.svg?.replacingOccurrences(of: "royalblue", with: "orangered")
        try h.store.saveBrandMark(mark, systemID: system)
        let stage = try await call(h)
        let root = URL(fileURLWithPath: try XCTUnwrap(stage["folder"]?.textValue, stage.jsonString))
        let light = root.appendingPathComponent("icons/light-16.png")
        let dark = root.appendingPathComponent("icons/dark-16.png")
        XCTAssertNotEqual(try Data(contentsOf: light), try Data(contentsOf: dark))
        let other = h.root.appendingPathComponent("other.png")
        try FileManager.default.moveItem(at: dark, to: other)
        try FileManager.default.createSymbolicLink(at: dark, withDestinationURL: other)
        let result = try await call(h, ["action": "verify", "stage_id": try XCTUnwrap(stage["stage_id"])])
        XCTAssertEqual(result["verified"], false)
        XCTAssertEqual(result["drifts"], ["icons/dark-16.png"])
    }

    func testLocalPilotProducesInspectableAssets() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let input = env["FERRO_PRODUCT_FIXTURE_ICON"], let output = env["FERRO_PRODUCT_FIXTURE_EXPORT"] else {
            throw XCTSkip("Supply one approved pilot icon and an unused temporary destination for the export check.")
        }
        let h = try ToolHarness()
        defer { h.cleanUp() }
        let system = try XCTUnwrap(h.store.designSystems.first?.id)
        let image = ForgeAsset(id: "source", prompt: "", title: "Ferro", summary: "", providerLabel: "Ferro Website", kind: .image)
        let file = try XCTUnwrap(h.store.forgeImageURL(image))
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: input), to: file)
        h.store.forgeHistory = [image]
        var brand = BrandKit(systemID: system)
        brand.name = "Ferro"
        brand.marks = [BrandMark(id: "pilot", title: "Ferro", role: .symbol, ground: .any, status: .chosen,
                                 rationale: "Local website build", assetID: image.id)]
        try h.store.saveBrand(brand)
        let before = try await call(h)
        let id = try XCTUnwrap(before["stage_id"], before.jsonString)
        try choose(h, changed: true)
        let after = try await call(h, ["previous_id": id])
        let afterID = try XCTUnwrap(after["stage_id"], after.jsonString)
        let web = try await call(h, ["action":"adopt", "stage_id":afterID, "destination":"web"])
        XCTAssertEqual(web["verified"], true)
        let native = try await call(h, ["action":"defer", "stage_id":afterID, "destination":"native"])
        let root = URL(fileURLWithPath: output)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        for (name, item) in [("original",before), ("staged",native)] {
            let source = URL(fileURLWithPath: try XCTUnwrap(item["folder"]?.textValue))
            try FileManager.default.copyItem(at: source, to: root.appendingPathComponent(name))
            try JSONEncoder().encode(item).write(to: root.appendingPathComponent(name + ".json"))
        }
        let original = URL(fileURLWithPath: try XCTUnwrap(before["folder"]?.textValue))
        let fresh = URL(fileURLWithPath: try XCTUnwrap(native["folder"]?.textValue))
        try Data(contentsOf: original.appendingPathComponent("web/favicon.png"))
            .write(to: fresh.appendingPathComponent("web/favicon.png"), options: .atomic)
        let drift = try await call(h, ["action":"verify", "stage_id":afterID])
        XCTAssertEqual(drift["drifts"], ["web/favicon.png"])
        try JSONEncoder().encode(drift).write(to: root.appendingPathComponent("drift.json"))
    }
}

extension DesignerProductTests {
    func testApprovedDirectionPinsExpireOnLaterDecisions() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        try choose(h)
        let brief = await h.call(.designerBrief, [
            "project": "demo", "request_id": "pilot", "outcomes": ["Help visitors find the apps"]
        ], origin: .mcp)
        let comparison = await h.call(.designerExplore, [
            "project": "demo", "thread_id": try XCTUnwrap(brief.body["thread_id"]),
            "request_id": "product", "brief_revision": 1, "directions": 2,
            "brief": "Compare first screens", "audience": "Visitors", "headline": "Explore the developer tools",
            "body": "One place for all apps", "action": "Explore applications"
        ], origin: .mcp)
        let id = try XCTUnwrap(comparison.body["board_id"]?.textValue, comparison.body.jsonString)
        let board = try h.store.directionBoard(id: id, projectID: "demo")
        let missing = try await call(h, ["board_id": .string(id), "board_revision": 1])
        XCTAssertEqual(missing["ok"], false)
        let approved = try h.store.chooseDirection(boardID: id, directionID: board.directions[0].id, region: .hero, reason: "Clearer entry")
        let staged = try await call(h, ["board_id": .string(id), "board_revision": .int(approved.revision)])
        XCTAssertEqual(staged["board_id"]?.textValue, id)
        XCTAssertEqual(staged["verified"], true, staged.jsonString)
        let folder = URL(fileURLWithPath: try XCTUnwrap(staged["folder"]?.textValue))
        for path in ["native/Welcome.swift", "web/index.html"] {
            XCTAssertTrue(try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8).contains(board.headline))
        }
        _ = try h.store.chooseDirection(boardID: id, directionID: board.directions[1].id, region: .hero, reason: "Reads better")
        let result = try await call(h, ["action":"verify", "stage_id":try XCTUnwrap(staged["stage_id"])])
        XCTAssertEqual(result["verified"], false)
        XCTAssertEqual(result["drifts"], ["board_revision"])
    }
}

extension DesignerProductTests {
    func testExportCompilesWithSwiftUIAndTheMacAssetCatalogCompiler() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        try choose(h)
        let stage = try await call(h)
        let native = URL(fileURLWithPath: try XCTUnwrap(stage["folder"]?.textValue)).appendingPathComponent("native")
        let runner = LiveProcessRunner()
        let code = await runner.run(executable: "/usr/bin/xcrun", args: [
            "swiftc", "-typecheck", "-swift-version", "6", native.appendingPathComponent("Welcome.swift").path
        ], timeoutSeconds: 40)
        XCTAssertEqual(code.exitCode, 0, code.stderr)
        let compiled = h.root.appendingPathComponent("output")
        try FileManager.default.createDirectory(at: compiled, withIntermediateDirectories: true)
        let assets = await runner.run(executable: "/usr/bin/xcrun", args: [
            "actool", native.appendingPathComponent("Assets.xcassets").path,
            "--compile", compiled.path, "--platform", "macosx", "--minimum-deployment-target", "14.0",
            "--app-icon", "AppIcon", "--output-partial-info-plist", compiled.appendingPathComponent("icons.plist").path
        ], timeoutSeconds: 40)
        XCTAssertEqual(assets.exitCode, 0, assets.stderr)
        for path in ["Assets.car", "AppIcon.icns"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: compiled.appendingPathComponent(path).path))
        }
    }
}

extension DesignerProductTests {
    func testExportedSiteLoadsItsOwnArtworkAndTransfersKeyboardFocus() async throws {
        _ = NSApplication.shared
        let h = try ToolHarness()
        defer { h.cleanUp() }
        try choose(h)
        let stage = try await call(h)
        let path = URL(fileURLWithPath: try XCTUnwrap(stage["folder"]?.textValue)).appendingPathComponent("web/index.html")
        let page = WebPageStage()
        defer { page.close() }
        for width in [390, 820] {
            try await page.show(path, size: CGSize(width: width, height: 500), reload: true)
            let state = try await page.evaluate("""
                const image = document.querySelector("img");
                await image.decode();
                document.querySelector("button").focus();
                return image.naturalWidth > 0 && document.documentElement.scrollWidth <= innerWidth ? 'ready' : 'failed';
                """)
            XCTAssertEqual(state, "ready")
            try page.sendReviewKey("Enter")
            let title = try await page.evaluate("""
                await new Promise(done => setTimeout(done, 100));
                return document.activeElement.textContent;
                """)
            XCTAssertEqual(title, "Native applications")
        }
    }
}

extension DesignerProductTests {
    func testAssetAuditIsOptInCountsRealFilesAndSeparatesMissingFromChanged() async throws {
        let h = try ToolHarness()
        defer { h.cleanUp() }
        try choose(h)
        let stage = try await call(h)
        let id = try XCTUnwrap(stage["stage_id"])
        let folder = URL(fileURLWithPath: try XCTUnwrap(stage["folder"]?.textValue))
        XCTAssertNil(stage["asset_audit"])
        let args: [String: ToolValue] = ["stage_id": id, "action": "verify", "asset_audit": true]
        let check = try await call(h, args)
        let audit = try XCTUnwrap(check["asset_audit"], check.jsonString)
        XCTAssertEqual(check["verified"], true)
        XCTAssertEqual(audit["disk"]?["status"], "unavailable")
        XCTAssertEqual(audit["missing"], [])
        let groups = try XCTUnwrap(audit["duplicates"]?.arrayValue)
        XCTAssertTrue(groups.contains { group in
            let paths = group.arrayValue ?? []
            return paths.contains("web/favicon.png") && paths.contains("icons/light-32.png")
        })
        let sizes = try XCTUnwrap(audit["files"]?.arrayValue)
        XCTAssertEqual(sizes.count, stage["files"]?.arrayValue?.count)
        let total = try sizes.reduce(0) { bytes, row in
            bytes + (try Data(contentsOf: folder.appendingPathComponent(XCTUnwrap(row["path"]?.textValue))).count)
        }
        XCTAssertEqual(audit["total_bytes"], .int(total))
        let missing = folder.appendingPathComponent("icons/light-16.png")
        try FileManager.default.removeItem(at: missing)
        try Data("changed".utf8).write(to: folder.appendingPathComponent("web/favicon.png"))
        let broken = try await call(h, args)
        XCTAssertEqual(broken["verified"], false)
        XCTAssertEqual(broken["asset_audit"]?["missing"], ["icons/light-16.png"])
        XCTAssertEqual(broken["asset_audit"]?["disk"]?["status"], "skipped")
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
        let refused = try await call(h, ["action": "stage", "asset_audit": true])
        XCTAssertEqual(refused["ok"], false)
    }

    func testDiskOnlyReceivesAnIntactStageAndNoAddedLinksOrOtherFiles() async throws {
        let h = try ToolHarness(processRunner: DiskFixture())
        defer { h.cleanUp() }
        try choose(h)
        let stage = try await call(h)
        let id = try XCTUnwrap(stage["stage_id"])
        let folder = URL(fileURLWithPath: try XCTUnwrap(stage["folder"]?.textValue))
        let args: [String: ToolValue] = ["stage_id": id, "action": "verify", "asset_audit": true]
        let check = try await call(h, args)
        XCTAssertEqual(check["asset_audit"]?["disk"]?["status"], "complete", check.jsonString)
        XCTAssertEqual(check["asset_audit"]?["disk"]?["stage_bytes"], 12345)
        let extra = folder.appendingPathComponent("extra")
        try FileManager.default.createSymbolicLink(at: extra, withDestinationURL: h.root)
        let refused = try await call(h, args)
        XCTAssertEqual(refused["asset_audit"]?["disk"]?["status"], "skipped")
        try FileManager.default.removeItem(at: extra)
        try Data("unexpected".utf8).write(to: extra)
        let other = try await call(h, args)
        XCTAssertEqual(other["asset_audit"]?["disk"]?["status"], "skipped")
    }

    func testDiskRefusesAStageReplacedByALinkDuringVersionCheck() async throws {
        let h = try ToolHarness(processRunner: DiskFixture(replaceStage: true))
        defer { h.cleanUp() }
        try choose(h)
        let stage = try await call(h)
        let id = try XCTUnwrap(stage["stage_id"])
        let result = try await call(h, ["stage_id": id, "action": "verify", "asset_audit": true])
        XCTAssertEqual(result["asset_audit"]?["disk"]?["status"], "skipped")
        XCTAssertEqual(result["verified"], false)
    }
}

private struct DiskFixture: ProcessRunning {
    var replaceStage = false
    func resolveExecutable(_ name: String) -> String? {
        name == "/Applications/FerroDisk.app/Contents/Resources/ferrodisk-mcp" ? name : nil
    }

    func run(executable: String, args: [String], environment: [String: String], stdinData: Data?,
             cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
        let invalid = ProcessResult(exitCode: 1, stdout: "", stderr: "")
        guard let cwd, cwd.lastPathComponent.count == 64, let stdinData else { return invalid }
        let messages = String(decoding: stdinData, as: UTF8.self).split(separator: "\n").compactMap { ToolValue(json: String($0)) }
        guard messages.first?["method"] == "initialize" else { return invalid }
        if replaceStage, messages.count == 1 {
            let destination = cwd.deletingLastPathComponent().appendingPathComponent("moved")
            do {
                try FileManager.default.moveItem(at: cwd, to: destination)
                try FileManager.default.createSymbolicLink(at: cwd, withDestinationURL: destination)
            } catch { return invalid }
        }
        let version: ToolValue = ["jsonrpc":"2.0","id":1,"result":["serverInfo":["name":"ferrodisk-mcp","version":"0.4.0"]]]
        var lines = [version.jsonString]
        if messages.count > 1 {
            guard messages.count == 4, messages[1]["method"] == "notifications/initialized" else { return invalid }
            for (index, name) in ["ferro_drill_directory", "ferro_find_duplicates"].enumerated() {
                let request = messages[index + 2]
                guard request["params"]?["name"] == .string(name),
                      request["params"]?["arguments"]?["path"] == .string(cwd.path) else { return invalid }
                let payload: ToolValue = [
                    "read_only": true, "source": "live_scan", "root_path": .string(cwd.path), "partial": false,
                    "total_bytes": 12345, "skipped_count": 0, "min_kb": 1, "cluster_count": 0, "clusters": []
                ]
                let reply: ToolValue = ["jsonrpc":"2.0","id":.int(index + 2),
                    "result":["content":[["type":"text","text":.string(payload.jsonString)]]]]
                lines.append(reply.jsonString)
            }
        }
        return ProcessResult(exitCode: 0, stdout: lines.joined(separator: "\n"), stderr: "")
    }
}
