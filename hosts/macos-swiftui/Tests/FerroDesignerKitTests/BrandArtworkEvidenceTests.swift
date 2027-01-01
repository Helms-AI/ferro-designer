import AppKit
import XCTest
@testable import FerroDesignerKit

@MainActor
final class BrandArtworkEvidenceTests: XCTestCase {
    private var h: ToolHarness!
    private let drawing = ##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" width="32" height="32"><rect width="32" height="32" rx="4" fill="#0066aa"/></svg>"##
    private var evidence: [String: ToolValue] {
        ["svg": .string(drawing), "status": "chosen", "provenance": "Design team, original drawing",
         "usage_rights": "Owned, public web and native", "material": "Flat ink"]
    }

    override func setUp() async throws { h = try ToolHarness() }
    override func tearDown() async throws { h.cleanUp(); h = nil }

    private func save(_ args: [String: ToolValue], id: String = "day") async -> ToolValue {
        var input = args
        input["id"] = .string(id)
        return await h.call(.brandMarkSave, input, origin: .mcp, live: false).body
    }

    private func stage(_ args: [String: ToolValue] = [:]) async -> ToolValue {
        let base: [String: ToolValue] = ["action": "stage", "project": "demo"]
        return await h.call(.designerProduct, base.merging(args) { _, new in new }, origin: .cli, live: false).body
    }

    func testGeometryAndPaletteLocksAreIndependentAndChangedArtworkNeedsNewEvidence() async throws {
        var initial = evidence
        initial["lock_geometry"] = true
        let saved = await save(initial)
        let revision = try XCTUnwrap(saved["mark"]?["revision"], saved.jsonString)
        let moved = drawing.replacingOccurrences(of: "rx=\"4\"", with: "rx=\"9\"")
        let rejected = await save(["svg": .string(moved)])
        XCTAssertEqual(rejected["ok"], false)
        let recolored = drawing.replacingOccurrences(of: "#0066aa", with: "#cc5511")
        let changed = await save(["svg": .string(recolored)])
        XCTAssertEqual(changed["ok"], true, changed.jsonString)
        XCTAssertEqual(changed["mark"]?["evidence"]?["parent_revision"], revision)
        XCTAssertNil(changed["mark"]?["evidence"]?["usage_rights"])
        let result = await stage()
        XCTAssertEqual(result["rights_recorded"], false)
        let locked = await save(["lock_palette": true, "lock_geometry": false])
        XCTAssertEqual(locked["ok"], true)
        let wrong = await save(["svg": .string(drawing)])
        XCTAssertEqual(wrong["ok"], false)
        let resized = await save(["svg": .string(recolored.replacingOccurrences(of: "rx=\"4\"", with: "rx=\"9\""))])
        XCTAssertEqual(resized["ok"], true, resized.jsonString)
    }

    func testVariantsRequireCurrentParentAndOwnRightsAndRefuseRoleDrift() async throws {
        var initial = evidence
        initial["lock_geometry"] = true
        let day = await save(initial)
        let revision = try XCTUnwrap(day["mark"]?["revision"], day.jsonString)
        var variant: [String: ToolValue] = [
            "parent_mark": "day", "parent_revision": revision, "ground": "dark", "status": "chosen",
            "svg": .string(drawing.replacingOccurrences(of: "#0066aa", with: "#eeeeee"))
        ]
        for change in [["role":"wordmark"], ["product":"Other"], ["parent_revision":"old"], ["svg":"<svg viewBox=\"0 0 2 2\"/>"]] {
            let wrong = await save(variant.merging(change.mapValues(ToolValue.string)) { _, new in new }, id: "night")
            XCTAssertEqual(wrong["ok"], false)
        }
        let missing = await save(variant, id: "night")
        XCTAssertEqual(missing["ok"], true, missing.jsonString)
        let receipt = await stage()
        XCTAssertEqual(receipt["rights_recorded"], false)
        variant = ["provenance":"Original night artwork", "usage_rights":"Public web and native"]
        let licensed = await save(variant, id: "night")
        XCTAssertEqual(licensed["ok"], true)
        let stageWithEvidence = await stage()
        XCTAssertEqual(stageWithEvidence["rights_recorded"], true)
        let id = try XCTUnwrap(stageWithEvidence["stage_id"])
        let revised = await save(["usage_rights":"Internal drafts", "provenance":"New agreement"], id: "night")
        XCTAssertEqual(revised["ok"], true)
        let stale = await stage(["action":"verify", "stage_id":id])
        XCTAssertEqual(stale["verified"], false)
        XCTAssertEqual(stale["rights_recorded"], false)
    }

    func testBoardPinsBothSourcesAndWithholdsStaleRightsEvenIfDrawingIsUnchanged() async throws {
        let partial = await save(["svg": .string(drawing), "usage_rights": "Owned"])
        XCTAssertEqual(partial["ok"], false)
        let original = await save(evidence)
        XCTAssertEqual(original["ok"], true)
        let brief = await h.call(.designerBrief, ["project": "demo", "request_id": "draft", "outcomes": ["Launch"]], origin: .cli)
        let comparison = await h.call(.designerExplore, [
            "project": "demo", "thread_id": try XCTUnwrap(brief.body["thread_id"]), "brief_revision": 1,
            "request_id": "ideas", "brief":"Plan", "headline":"New", "body":"Tools", "action":"Try"
        ], origin: .cli)
        let id = try XCTUnwrap(comparison.body["board_id"])
        let args: [String: ToolValue] = ["project":"demo","board_id":id,"preview":true]
        let board = await h.call(.designerBoard, args, origin: .mcp)
        XCTAssertEqual(board.body["rights_recorded"], true)
        let marks = try XCTUnwrap(board.body["marks"]?.arrayValue)
        XCTAssertEqual(marks.count, 2)
        XCTAssertEqual(marks.first?["evidence"]?["material"], "Flat ink")
        let other = StudioStore.isolated(persistence: h.store.persistence)
        other.loadPersistedState()
        let changed = await StudioToolDispatcher(store: other, isLiveApp: false).execute(
            .brandMarkSave,
            arguments: StudioToolArguments(["id":"day", "provenance":"Legal archive", "usage_rights":"Internal use"]),
            origin: .cli)
        XCTAssertFalse(changed.isError, changed.json)
        let stale = await h.call(.designerBoard, args, origin: .mcp)
        XCTAssertEqual(stale.body["rights_recorded"], false)
        XCTAssertFalse(stale.body["html"]?.textValue?.contains("data:image") == true)
    }
}

extension BrandArtworkEvidenceTests {
    func testReplacingAProtectedForgePictureInvalidatesTheStageAndPreventsExport() async throws {
        let picture = ForgeAsset(id: "drawing", prompt: "", title: "Mark", summary: "", providerLabel: "Local", kind: .image)
        let path = try XCTUnwrap(h.store.forgeImageURL(picture))
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        func paint(_ color: NSColor) throws {
            let image = try XCTUnwrap(StudioStore.draw(CGSize(width: 32, height: 32)) { size in
                color.setFill()
                NSBezierPath(rect: CGRect(origin: .zero, size: size)).fill()
            })
            try PictureFile.write(image, to: path, format: .png)
        }
        try paint(.blue)
        h.store.forgeHistory = [picture]
        var input = evidence
        input["svg"] = nil
        input["asset"] = "drawing"
        input["lock_palette"] = true
        let saved = await save(input)
        XCTAssertEqual(saved["ok"], true, saved.jsonString)
        let first = await stage()
        XCTAssertEqual(first["rights_recorded"], true)
        try paint(.red)
        let checked = await stage(["action": "verify", "stage_id": try XCTUnwrap(first["stage_id"])])
        XCTAssertEqual(checked["rights_recorded"], false)
        XCTAssertEqual(checked["verified"], false)
        let exported = await h.call(.brandExport, origin: .mcp)
        XCTAssertTrue(exported.isError)
        XCTAssertTrue(exported.body["error"]?.textValue?.contains("drawing") == true)
    }
}
