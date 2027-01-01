import XCTest
import AppKit
@testable import FerroDesignerKit

/// Stands in for the codex and agy commands: records the call and leaves a picture where the real one would.
private final class FakeImageHarness: ProcessRunning, @unchecked Sendable {
    struct Call: Sendable { let executable: String; let args: [String]; let stdin: String; let inputs: [String] }
    private let lock = NSLock()
    private var recorded: [Call] = []
    let installed: Set<String>
    let agentHome: URL
    let picture: Data?
    let conversation: String

    init(installed: Set<String> = ["codex", "agy"], agentHome: URL, picture: Data?, conversation: String = "0a1b2c3d-0000-4000-8000-0123456789ab") {
        self.installed = installed
        self.agentHome = agentHome
        self.picture = picture
        self.conversation = conversation
    }

    var calls: [Call] { lock.withLock { recorded } }
    func resolveExecutable(_ name: String) -> String? { installed.contains(name) ? "/fake/\(name)" : nil }

    func run(executable: String, args: [String], environment: [String: String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
        let fm = FileManager.default
        let inputs = cwd.flatMap { try? fm.contentsOfDirectory(atPath: $0.path) } ?? []
        let call = Call(executable: executable, args: args, stdin: stdinData.map { String(decoding: $0, as: UTF8.self) } ?? "", inputs: inputs.sorted())
        lock.withLock { recorded.append(call) }
        if executable.hasSuffix("agy") {
            let folder = agentHome.appendingPathComponent(conversation, isDirectory: true)
            if let picture {
                try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
                try? picture.write(to: folder.appendingPathComponent("core_1.jpg"))
            }
            return ProcessResult(exitCode: 0, stdout: "{\"conversation_id\":\"\(conversation)\",\"status\":\"SUCCESS\",\"response\":\"done\"}", stderr: "")
        }
        if let picture, let cwd { try? picture.write(to: cwd.appendingPathComponent("out.png")) }
        return ProcessResult(exitCode: 0, stdout: "out.png", stderr: "")
    }
}

/// Gives back the next picture in a list, whatever it is asked for.
private actor PictureQueue: ImageGenerating {
    private var pictures: [CGImage] = []
    func add(_ picture: CGImage) { pictures.append(picture) }
    nonisolated func isAvailable(_ model: ForgeImageModel) -> Bool { true }
    func generate(_ request: ForgeImageRequest) async throws -> CGImage {
        guard !pictures.isEmpty else { throw ForgeImageError.noPicture("") }
        return pictures.removeFirst()
    }
}

@MainActor
final class ForgeImageTests: XCTestCase {
    private var agentHome: URL!

    override func setUp() async throws {
        agentHome = FileManager.default.temporaryDirectory.appendingPathComponent("agent-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: agentHome) }

    private func png(_ width: Int = 60, _ height: Int = 40) throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.8, green: 0.1, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage())).representation(using: .png, properties: [:]))
    }

    private func harness(_ runner: FakeImageHarness) throws -> ToolHarness {
        try ToolHarness(imageGenerator: HarnessImageGenerator(processRunner: runner, agentPicturesURL: agentHome, settleSeconds: 0.2))
    }

    func testACharacterBringsItsLookAndPicturesToEveryScene() async throws {
        let runner = FakeImageHarness(agentHome: agentHome, picture: try png())
        let h = try harness(runner)
        defer { h.cleanUp() }
        _ = await h.call(.forgeImageGenerate, ["prompt": "a sheet of the whole crew", "model": "astra"])
        let sheet = try XCTUnwrap(h.store.forgeHistory.first?.id)
        _ = await h.call(.brandUpdate, ["character_style": "Small steel figures with two upright lights for eyes"])
        let saved = await h.call(.brandCharacterSave, ["name": "Disk", "look": "A steel ring with one red wedge for a head", "job": "Sorts blocks",
                                                       "product": "FerroDisk", "pictures": .strings([sheet])])
        XCTAssertFalse(saved.isError, saved.body.jsonString)

        let scene = await h.call(.forgeImageGenerate, ["prompt": "It lifts one block", "model": "astra", "characters": .strings(["disk"])])
        XCTAssertFalse(scene.isError, scene.body.jsonString)
        let call = try XCTUnwrap(runner.calls.last)
        for words in ["Small steel figures with two upright lights for eyes", "Disk: A steel ring with one red wedge for a head", "It lifts one block"] {
            XCTAssertTrue(call.stdin.contains(words) || call.args.joined().contains(words), words)
        }
        XCTAssertFalse(call.inputs.isEmpty, "the character's picture goes along")
        XCTAssertEqual(h.store.forgeHistory.first?.image?.references, [sheet])

        let count = runner.calls.count
        let unknown = await h.call(.forgeImageGenerate, ["prompt": "x", "characters": .strings(["nobody"])])
        XCTAssertTrue(unknown.isError)
        XCTAssertEqual(runner.calls.count, count, "nothing is made for a character that isn't there")
    }

    func testACharacterBringsTheChosenLogoOfItsProduct() async throws {
        let runner = FakeImageHarness(agentHome: agentHome, picture: try png())
        let h = try harness(runner)
        defer { h.cleanUp() }
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 64 64\"><path fill=\"#dc2626\" d=\"M8 8h48v48H8z\"/></svg>"
        _ = await h.call(.brandMarkSave, ["id": "disk-mark", "title": "FerroDisk", "product": "FerroDisk", "status": "chosen", "svg": .string(svg)])
        _ = await h.call(.brandCharacterSave, ["name": "Disk", "look": "A steel ring", "job": "Sorts blocks", "product": "FerroDisk"])
        let scene = await h.call(.forgeImageGenerate, ["prompt": "It waves", "model": "astra", "characters": .strings(["disk"])])
        XCTAssertFalse(scene.isError, scene.body.jsonString)
        let call = try XCTUnwrap(runner.calls.last)
        XCTAssertEqual(call.inputs, ["reference-1.png"], "the logo goes along, although the character has no picture yet")
        XCTAssertTrue((call.stdin + call.args.joined()).contains("Reference picture 1 is the exact logo of FerroDisk"))
        XCTAssertEqual(h.store.forgeHistory.first?.image?.references, ["disk-mark"])
    }

    func testAstraPictureIsSavedWithItsSourceAndReturnedAsAPicture() async throws {
        let runner = FakeImageHarness(agentHome: agentHome, picture: try png())
        let h = try harness(runner)
        defer { h.cleanUp() }
        let r = await h.call(.forgeImageGenerate, ["prompt": "a steel core", "title": "Steel core", "model": "astra", "shape": "wide"])
        XCTAssertFalse(r.isError, r.body.jsonString)
        let asset = try XCTUnwrap(h.store.forgeHistory.first)
        XCTAssertEqual(asset.kind, .image)
        XCTAssertEqual(asset.title, "Steel core")
        XCTAssertEqual(asset.image?.width, 60)
        XCTAssertEqual(asset.image?.model, .astra)
        XCTAssertEqual(h.store.currentForgeAsset?.id, asset.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(h.store.forgeImageURL(asset)).path))
        XCTAssertEqual(ToolImages.attachments(in: r.body.jsonString).count, 1)
        XCTAssertEqual(h.store.persistence.loadForgeHistory().first?.image, asset.image)

        let call = try XCTUnwrap(runner.calls.first)
        XCTAssertTrue(call.executable.hasSuffix("codex"))
        XCTAssertTrue(call.stdin.contains("a steel core"))
        XCTAssertTrue(call.stdin.contains("16:9"))
        XCTAssertTrue(call.args.contains("workspace-write"))
        XCTAssertFalse(call.args.contains { $0.contains("dangerously") })
    }

    func testBrandColoursAreAddedUnlessTurnedOff() async throws {
        let runner = FakeImageHarness(agentHome: agentHome, picture: try png())
        let h = try harness(runner)
        defer { h.cleanUp() }
        let accent = try XCTUnwrap(h.store.activeDesignSystem).resolvedTokenValue(named: "color.accent", lightMode: false, fallback: "none")
        _ = await h.call(.forgeImageGenerate, ["prompt": "a core", "model": "astra"])
        _ = await h.call(.forgeImageGenerate, ["prompt": "a core", "model": "astra", "use_brand": false])
        XCTAssertTrue(runner.calls[0].stdin.contains(accent), runner.calls[0].stdin)
        XCTAssertFalse(runner.calls[1].stdin.contains(accent))
    }

    func testNanoBananaPictureIsCollectedFromItsConversation() async throws {
        let runner = FakeImageHarness(agentHome: agentHome, picture: try png(90, 60))
        let h = try harness(runner)
        defer { h.cleanUp() }
        let r = await h.call(.forgeImageGenerate, ["prompt": "a core", "model": "nano-banana"])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertEqual(h.store.forgeHistory.first?.image?.width, 90)
        XCTAssertTrue(try XCTUnwrap(runner.calls.first).args.contains("accept-edits"))
    }

    func testAConversationNameCannotPointOutsideTheAgentFolder() async throws {
        let runner = FakeImageHarness(agentHome: agentHome, picture: try png(), conversation: "../elsewhere")
        let h = try harness(runner)
        defer { h.cleanUp(); try? FileManager.default.removeItem(at: agentHome.deletingLastPathComponent().appendingPathComponent("elsewhere")) }
        let r = await h.call(.forgeImageGenerate, ["prompt": "a core", "model": "nano-banana"])
        XCTAssertTrue(r.isError)
        XCTAssertTrue(h.store.forgeHistory.isEmpty)
    }

    func testReferencesAreCopiedInAndRefiningAPictureUsesItAsOne() async throws {
        let runner = FakeImageHarness(agentHome: agentHome, picture: try png())
        let h = try harness(runner)
        defer { h.cleanUp() }
        _ = await h.call(.forgeImageGenerate, ["prompt": "a core", "title": "Core", "model": "astra"])
        let first = try XCTUnwrap(h.store.forgeHistory.first)
        let r = await h.call(.forgeAssetRefine, ["asset": .string(first.id), "prompt": "warmer light"])
        XCTAssertFalse(r.isError, r.body.jsonString)
        XCTAssertEqual(runner.calls[1].inputs, ["reference-1.png"])
        XCTAssertEqual(h.store.forgeHistory.first?.image?.references, [first.id])
        XCTAssertEqual(h.store.forgeHistory.count, 2)

        let notes = h.root.appendingPathComponent("notes.txt")
        try Data("private".utf8).write(to: notes)
        let refused = await h.call(.forgeImageGenerate, ["prompt": "x", "references": .strings([notes.path])])
        XCTAssertTrue(refused.isError, "only pictures may be sent")
        XCTAssertEqual(runner.calls.count, 2)
    }

    func testMissingHarnessAndMissingPictureSayWhatHappened() async throws {
        let none = try harness(FakeImageHarness(installed: [], agentHome: agentHome, picture: nil))
        defer { none.cleanUp() }
        let a = await none.call(.forgeImageGenerate, ["prompt": "x", "model": "astra"])
        XCTAssertTrue(a.isError)
        XCTAssertTrue(a.body.jsonString.contains("Codex"), a.body.jsonString)
        let models = await none.call(.forgeImageModels)
        XCTAssertEqual(models.body["models"]?.arrayValue?.compactMap { $0["available"] }, [.bool(false), .bool(false)])

        let empty = try harness(FakeImageHarness(agentHome: agentHome, picture: nil))
        defer { empty.cleanUp() }
        let b = await empty.call(.forgeImageGenerate, ["prompt": "x", "model": "astra"])
        XCTAssertTrue(b.isError)
        XCTAssertTrue(empty.store.forgeHistory.isEmpty)
    }

    /// A steel block on flat green becomes a block on nothing, with no green left on its edges.
    func testExportCutsTheSubjectFromAGreenBackground() async throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 200, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
        context.setFillColor(CGColor(srgbRed: 0.4, green: 0.4, blue: 0.4, alpha: 1))
        context.fill(CGRect(x: 50, y: 30, width: 100, height: 60))
        let source = NSMutableData()
        let target = try XCTUnwrap(CGImageDestinationCreateWithData(source, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(target, try XCTUnwrap(context.makeImage()), nil)
        CGImageDestinationFinalize(target)

        let h = try harness(FakeImageHarness(agentHome: agentHome, picture: source as Data))
        defer { h.cleanUp() }
        _ = await h.call(.forgeImageGenerate, ["prompt": "a block", "title": "Block", "model": "astra"])
        let out = await h.call(.forgeAssetExport, ["cut_out": true])
        XCTAssertFalse(out.isError, out.body.jsonString)
        let image = try PictureFile.read(URL(fileURLWithPath: try XCTUnwrap(out.body["paths"]?.arrayValue?.first?.textValue)))
        XCTAssertEqual([image.width, image.height], [100, 60], "the empty space around the subject is cut away")
        // Drawn into a known colour space, because a bitmap's own colour reader converts through the display's.
        var pixel = [UInt8](repeating: 0, count: 4)
        let one = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        one.draw(image, in: CGRect(x: -50, y: -30, width: 100, height: 60))
        XCTAssertEqual(pixel[3], 255)
        for channel in 0..<3 { XCTAssertEqual(Double(pixel[channel]), 102, accuracy: 3, "\(pixel)") }

        let flat = await h.call(.forgeAssetExport, ["cut_out": true, "format": "jpg"])
        XCTAssertTrue(flat.isError, "a JPEG has no transparency")
    }

    func testCutOutNeedsAGreenBackground() async throws {
        let h = try harness(FakeImageHarness(agentHome: agentHome, picture: try png(200, 100)))
        defer { h.cleanUp() }
        _ = await h.call(.forgeImageGenerate, ["prompt": "a core", "title": "Core", "model": "astra"])
        let out = await h.call(.forgeAssetExport, ["cut_out": true])
        XCTAssertTrue(out.isError)
        XCTAssertTrue(out.body.jsonString.contains("#00ff00"), out.body.jsonString)
    }

    /// Layers of one scene line up on a page only when each is cut from the same place.
    func testExportCropsAPartOfThePicture() async throws {
        let h = try harness(FakeImageHarness(agentHome: agentHome, picture: try png(400, 200)))
        defer { h.cleanUp() }
        _ = await h.call(.forgeImageGenerate, ["prompt": "a core", "title": "Core", "model": "astra"])
        let out = await h.call(.forgeAssetExport, ["crop": "100, 20, 200, 120", "width": 100])
        XCTAssertFalse(out.isError, out.body.jsonString)
        let image = try PictureFile.read(URL(fileURLWithPath: try XCTUnwrap(out.body["paths"]?.arrayValue?.first?.textValue)))
        XCTAssertEqual([image.width, image.height], [100, 60])

        for crop in ["300,0,200,100", "0,0,0,10", "1,2,3", "left", "-5,0,50,50"] {
            let refused = await h.call(.forgeAssetExport, ["crop": .string(crop), "overwrite": true])
            XCTAssertTrue(refused.isError, crop)
            XCTAssertTrue(refused.body.jsonString.contains("400 x 200"), refused.body.jsonString)
        }
    }

    /// A page can give the light of a scene any colour when it has the light alone, as a mask.
    func testExportKeepsOnlyTheLightOfAScene() async throws {
        let pictures = PictureQueue()
        let h = try ToolHarness(imageGenerator: pictures)
        defer { h.cleanUp() }
        /// A dark wall with a lamp, and a weaker glow beside it.
        func scene(lamp: CGFloat, glow: CGFloat, width: Int = 400) throws -> CGImage {
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            for (grey, area) in [(0.2, CGRect(x: 0, y: 0, width: width, height: 200)), (lamp, CGRect(x: 0, y: 0, width: 100, height: 200)),
                                 (glow, CGRect(x: 100, y: 0, width: 100, height: 200))] {
                context.setFillColor(CGColor(srgbRed: grey, green: grey, blue: grey, alpha: 1))
                context.fill(area)
            }
            return try XCTUnwrap(context.makeImage())
        }
        func asset(_ title: String, _ picture: CGImage) async throws -> String {
            await pictures.add(picture)
            _ = await h.call(.forgeImageGenerate, ["prompt": .string(title), "title": .string(title)])
            return try XCTUnwrap(h.store.forgeHistory.first).id
        }
        let off = try await asset("off", try scene(lamp: 0.2, glow: 0.2))
        let on = try await asset("on", try scene(lamp: 1, glow: 0.5))

        let out = await h.call(.forgeAssetExport, ["asset": .string(on), "unlit": .string(off), "crop": "50,0,300,200"])
        XCTAssertFalse(out.isError, out.body.jsonString)
        let image = try PictureFile.read(URL(fileURLWithPath: try XCTUnwrap(out.body["paths"]?.arrayValue?.first?.textValue)))
        XCTAssertEqual([image.width, image.height], [300, 200], "both pictures are cropped alike")
        func pixel(x: Int) throws -> [UInt8] {
            var pixel = [UInt8](repeating: 0, count: 4)
            let one = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            one.draw(image, in: CGRect(x: -x, y: -100, width: 300, height: 200))
            return pixel
        }
        XCTAssertEqual(try pixel(x: 20), [255, 255, 255, 255], "the lamp is solid")
        let glow = try pixel(x: 100)
        XCTAssertTrue((60...160).contains(glow[3]), "a weak glow is partly clear: \(glow)")
        XCTAssertEqual(try pixel(x: 250)[3], 0, "the unchanged wall is clear")

        let dark = await h.call(.forgeAssetExport, ["asset": .string(off), "unlit": .string(on), "overwrite": true])
        XCTAssertTrue(dark.isError, "the two pictures are the wrong way round")
        let flat = await h.call(.forgeAssetExport, ["asset": .string(on), "unlit": .string(off), "format": "jpg"])
        XCTAssertTrue(flat.isError, "a JPEG has no transparency")
        let both = await h.call(.forgeAssetExport, ["asset": .string(on), "unlit": .string(off), "cut_out": true, "overwrite": true])
        XCTAssertTrue(both.isError, "a picture has either a cut-out or a light mask")
        let missing = await h.call(.forgeAssetExport, ["asset": .string(on), "unlit": "nothing", "overwrite": true])
        XCTAssertTrue(missing.isError)
        let square = try await asset("square", try scene(lamp: 0.2, glow: 0.2, width: 200))
        let refused = await h.call(.forgeAssetExport, ["asset": .string(on), "unlit": .string(square), "overwrite": true])
        XCTAssertTrue(refused.body.jsonString.contains("200 x 200"), refused.body.jsonString)
    }

    /// Two lamps glow in the second picture. A page needs their places to put buttons on them.
    func testCompareSaysWhereTwoPicturesDiffer() async throws {
        let pictures = PictureQueue()
        let h = try ToolHarness(imageGenerator: pictures)
        defer { h.cleanUp() }
        func asset(_ title: String, _ picture: CGImage) async throws -> String {
            await pictures.add(picture)
            _ = await h.call(.forgeImageGenerate, ["prompt": .string(title), "title": .string(title)])
            return try XCTUnwrap(h.store.forgeHistory.first).id
        }
        func scene(lit: [CGRect], width: Int = 400, height: Int = 200) throws -> CGImage {
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(srgbRed: 0.3, green: 0.3, blue: 0.3, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setFillColor(CGColor(srgbRed: 1, green: 0.2, blue: 0.1, alpha: 1))
            lit.forEach { context.fill($0) }
            return try XCTUnwrap(context.makeImage())
        }
        let cold = try await asset("cold", try scene(lit: []))
        // Core Graphics counts up from the bottom, so the second lamp is near the top of the picture.
        let hot = try await asset("hot", try scene(lit: [CGRect(x: 240, y: 140, width: 40, height: 40), CGRect(x: 40, y: 20, width: 80, height: 60)]))

        let r = await h.call(.forgeAssetCompare, ["asset": .string(cold), "with": .string(hot)])
        XCTAssertFalse(r.isError, r.body.jsonString)
        let areas = r.body["areas"]?.arrayValue ?? []
        XCTAssertEqual(areas.count, 2, r.body.jsonString)
        func number(_ value: ToolValue?) -> Double { if case .number(let found)? = value { found } else { -1 } }
        let expected: [[String: Double]] = [["left": 10, "top": 60, "width": 20, "height": 30], ["left": 60, "top": 10, "width": 10, "height": 20]]
        for (area, wanted) in zip(areas, expected) {
            for (key, value) in wanted { XCTAssertEqual(number(area[key]), value, accuracy: 0.6, "\(key) \(r.body.jsonString)") }
        }

        let same = await h.call(.forgeAssetCompare, ["asset": .string(cold), "with": .string(cold)])
        XCTAssertEqual(same.body["areas"]?.arrayValue?.count, 0, same.body.jsonString)
        let square = try await asset("square", try scene(lit: [], width: 200, height: 200))
        let refused = await h.call(.forgeAssetCompare, ["asset": .string(cold), "with": .string(square)])
        XCTAssertTrue(refused.isError, "pictures of another shape can't line up")
        XCTAssertTrue(refused.body.jsonString.contains("400 x 200"), refused.body.jsonString)
    }

    func testPictureExportsToSizeAndJoinsTheDesignSystem() async throws {
        let h = try harness(FakeImageHarness(agentHome: agentHome, picture: try png(400, 200)))
        defer { h.cleanUp() }
        _ = await h.call(.forgeImageGenerate, ["prompt": "a core", "title": "Core", "model": "astra"])
        let out = await h.call(.forgeAssetExport, ["format": "jpg", "width": 200])
        XCTAssertFalse(out.isError, out.body.jsonString)
        let path = try XCTUnwrap(out.body["paths"]?.arrayValue?.first?.textValue)
        XCTAssertTrue(path.hasSuffix("core.jpg"))
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil))
        XCTAssertEqual(CGImageSourceCreateImageAtIndex(source, 0, nil)?.width, 200)
        let svg = await h.call(.forgeAssetExport, ["format": "svg"])
        XCTAssertTrue(svg.isError)

        let joined = await h.call(.forgeAssetAttach, ["variant": "dark"])
        XCTAssertFalse(joined.isError, joined.body.jsonString)
        let entry = try XCTUnwrap(h.store.activeDesignSystem?.assets.first { $0.id == "core-dark" })
        XCTAssertEqual(entry.mimeType, "image/png")
        let file = h.store.persistence.bundleDirectoryURL(for: "ferro-core").appendingPathComponent(entry.relativePath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }
}
