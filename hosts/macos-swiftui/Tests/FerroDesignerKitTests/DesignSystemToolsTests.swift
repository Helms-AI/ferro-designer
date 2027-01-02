import XCTest
import AppKit
@testable import FerroDesignerKit

@MainActor
final class DesignSystemToolsTests: XCTestCase {
    private var h: ToolHarness!
    private var system: DesignSystemModel { h.store.designSystems.first { $0.id == "ferro-core" }! }

    override func setUp() async throws { h = try ToolHarness() }
    override func tearDown() async throws { h.cleanUp(); h = nil }

    // MARK: Helpers

    @discardableResult
    private func ok(
        _ id: StudioCapabilityID, _ arguments: [String: ToolValue] = [:], confirmed: Bool = false,
        file: StaticString = #filePath, line: UInt = #line
    ) async -> ToolValue {
        let res = await h.call(id, arguments, confirmed: confirmed)
        XCTAssertFalse(res.isError, res.body.jsonString, file: file, line: line)
        return res.body
    }

    @discardableResult
    private func fails(
        _ id: StudioCapabilityID, _ arguments: [String: ToolValue] = [:], confirmed: Bool = false, _ fragment: String,
        file: StaticString = #filePath, line: UInt = #line
    ) async -> ToolValue {
        let res = await h.call(id, arguments, confirmed: confirmed)
        XCTAssertTrue(res.isError, res.body.jsonString, file: file, line: line)
        let message = res.body["error"]?.textValue ?? ""
        XCTAssertTrue(message.contains(fragment), message, file: file, line: line)
        return res.body
    }

    private func onDisk(_ id: String = "ferro-core") throws -> DesignSystemModel {
        try XCTUnwrap(h.store.persistence.loadDesignSystems().first { $0.id == id })
    }

    private func addSecondSystem() throws {
        var other = DesignSystemModel.ferroCoreDefault()
        other.id = "other"
        other.name = "Other"
        _ = try h.store.persistence.saveDesignSystem(other)
        h.store.designSystems.append(other)
    }

    /// Links a temporary checkout to the demo project.
    private func linkRepo() throws -> URL {
        let url = h.root.appendingPathComponent("checkout", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        h.store.projects[0].repos = [LinkedRepo(fullName: "acme/web", platformTarget: "web-react", syncPath: "tokens.css", localPath: url.path)]
        return url
    }

    private func png(_ color: NSColor) throws -> Data {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(color.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }

    // MARK: Registration and targeting

    func testRegistersEveryDesignSystemToolWithUniqueCommands() {
        let expected: [StudioCapabilityID] = [
            .dsList, .dsFilesList, .dsPrinciplesUpdate, .dsImportSources, .dsImport, .dsTokenDelete, .dsTonalRampApply,
            .dsThemeTwinsDerive, .dsContrastAudit, .dsContrastAutofix, .dsTypeStyleUpsert, .dsTypeStyleDelete, .dsDensitySet,
            .dsLayoutGridSet, .dsZLayersSet, .dsInteractionStatesSet, .dsGuardrailsSet, .dsMotionSet, .dsMicrocopyRulesSet,
            .dsIconographySet, .dsDatavizSet, .dsDatavizRegenerate, .dsComponentDelete, .componentScaffold, .patternList,
            .patternWrite, .dsAssetAdd, .dsReferenceAttach, .dsReferenceRemove, .dsDirectionsExplore, .dsDirectionsApply,
            .dsUpstreamCheck, .dsUpstreamApply, .releasePreview, .releaseHistory, .dsVisualRegression,
            .designMdLibrary, .designMdPlan, .designMdApply, .dsStorybook
        ]
        XCTAssertEqual(expected.count, 40)
        XCTAssertEqual(Set(DesignSystemTools.tools.map(\.descriptor.id)), Set(expected))
        let commands = StudioCapabilityCatalog.allDescriptors.map { "\($0.cliVerb) \($0.cliSubverb ?? "")" }
        XCTAssertEqual(commands.count, Set(commands).count)
    }

    func testEveryToolRejectsAnUnknownSystem() async {
        for tool in DesignSystemTools.tools where tool.descriptor.inputProperties["system"] != nil {
            let res = await h.call(tool.descriptor.id, ["system": "nope"], confirmed: true)
            XCTAssertTrue(res.isError, tool.descriptor.id.rawValue)
            XCTAssertEqual(res.body["error"], "design system not found: nope", tool.descriptor.id.rawValue)
        }
    }

    func testEditsANonActiveSystemWithoutSwitchingAndUndoRestoresIt() async throws {
        try addSecondSystem()
        let active = system
        let before = try onDisk("other")
        await ok(.dsDensitySet, ["system": "other", "profile": "compact"])
        XCTAssertEqual(h.store.activeDesignSystemID, "ferro-core")
        XCTAssertEqual(system, active)
        XCTAssertEqual(try onDisk("other").densityProfile, .compact)
        h.store.undo()
        XCTAssertEqual(h.store.activeDesignSystemID, "ferro-core")
        XCTAssertEqual(try onDisk("other"), before)
        h.store.redo()
        XCTAssertEqual(try onDisk("other").densityProfile, .compact)
    }

    func testEveryEditorTargetsTheNamedSystem() async throws {
        try addSecondSystem()
        let active = system
        let token = try XCTUnwrap(active.tokens.first).name
        let role = try XCTUnwrap(active.typeScale.first).role
        let component = try XCTUnwrap(active.components.first).name
        let calls: [(StudioCapabilityID, [String: ToolValue])] = [
            (.dsPrinciplesUpdate, ["add": ["Be brief"]]),
            (.dsTokenDelete, ["token": .string(token)]),
            (.dsTonalRampApply, ["seed": "#aa3366", "prefix": "rose"]),
            (.dsThemeTwinsDerive, ["brand": "#aa3366"]),
            (.dsTypeStyleUpsert, ["role": "new-role", "size_px": 20]),
            (.dsTypeStyleDelete, ["role": .string(role)]),
            (.dsLayoutGridSet, ["gutter_px": 30]),
            (.dsZLayersSet, ["layers": [["name": "tooltip", "value": 600]]]),
            (.dsInteractionStatesSet, ["hover_opacity": 0.75]),
            (.dsGuardrailsSet, ["min_wcag_contrast": 7]),
            (.dsMotionSet, ["reduced_motion_max_ms": 90]),
            (.dsMicrocopyRulesSet, ["forbid_exclamation_marks": false]),
            (.dsIconographySet, ["stroke_width_px": 2]),
            (.dsDatavizSet, ["axis_opacity": 0.6]),
            (.dsComponentDelete, ["component": .string(component)]),
            (.dsReferenceAttach, ["source": "figma", "title": "Flow", "url": "https://figma.com/x"])
        ]
        for (id, arguments) in calls {
            let before = try onDisk("other")
            let body = await ok(id, arguments.merging(["system": "other"]) { $1 }, confirmed: true)
            XCTAssertEqual(body["changed"], true, id.rawValue)
            XCTAssertNotEqual(try onDisk("other"), before, id.rawValue)
        }
        XCTAssertEqual(system, active)
        XCTAssertEqual(h.store.activeDesignSystemID, "ferro-core")
    }

    func testAFailedSaveIsReportedAndRolledBack() async throws {
        let before = system
        let systems = h.root.appendingPathComponent("systems")
        try FileManager.default.removeItem(at: systems)
        try Data().write(to: systems)
        let res = await h.call(.dsDensitySet, ["profile": "compact"])
        XCTAssertTrue(res.isError)
        XCTAssertEqual(system, before)
    }

    // MARK: Lists

    func testListsSystemsAndFiles() async throws {
        try addSecondSystem()
        let systems = await ok(.dsList)["systems"]?.arrayValue ?? []
        XCTAssertEqual(systems.first { $0["id"] == "ferro-core" }?["active"], true)
        XCTAssertEqual(systems.first { $0["id"] == "other" }?["active"], false)
        let files = await ok(.dsFilesList)["files"]?.arrayValue ?? []
        XCTAssertTrue(files.contains { $0["path"] == "design-system.json" })
    }

    // MARK: Rules, tokens and color

    func testPrinciplesAddRemoveAndReplace() async throws {
        await ok(.dsPrinciplesUpdate, ["principles": ["One", "Two"]])
        await ok(.dsPrinciplesUpdate, ["add": ["Three, with a comma"], "remove": ["One"]])
        XCTAssertEqual(try onDisk().principles, ["Two", "Three, with a comma"])
        await fails(.dsPrinciplesUpdate, ["remove": ["Missing"]], "Missing")
        await fails(.dsPrinciplesUpdate, [:], "at least one")
    }

    func testTokenDeleteNeedsConfirmationAndClearsOverrides() async throws {
        h.store.assistantConfig.accessMode = .workspace
        h.store.persistSettings()
        await ok(.dsUpdateToken, ["name": "color.accent", "dark_value": "#112233", "light_value": "#445566"])
        let body = await fails(.dsTokenDelete, ["token": "color.accent"], "confirm")
        XCTAssertEqual(body["confirmation_required"], true)
        await ok(.dsTokenDelete, ["token": "color.accent"], confirmed: true)
        let saved = try onDisk()
        XCTAssertFalse(saved.tokens.contains { $0.name == "color.accent" })
        XCTAssertNil(saved.lightTokenOverrides["color.accent"])
        XCTAssertNil(saved.darkTokenOverrides["color.accent"])
        await fails(.dsTokenDelete, ["token": "color.accent"], confirmed: true, "not found")
    }

    func testTonalRampAndThemeTwins() async throws {
        await fails(.dsTonalRampApply, ["seed": "teal"], "hex")
        await ok(.dsTonalRampApply, ["seed": "#0ea5e9", "prefix": "sky"])
        XCTAssertGreaterThanOrEqual(try onDisk().tokens.filter { $0.name.hasPrefix("palette.sky.") }.count, 11)
        await ok(.dsThemeTwinsDerive, ["brand": "#aa3366"])
        XCTAssertFalse(try onDisk().lightTokenOverrides.isEmpty)
        await fails(.dsThemeTwinsDerive, ["brand": "#aa3366", "neutral": "12"], "hex")
    }

    func testContrastAuditAndAutofix() async throws {
        await ok(.dsUpdateToken, ["name": "color.text.primary", "dark_value": "#10131a"])
        let dark = await ok(.dsContrastAudit, ["mode": "dark"])
        XCTAssertGreaterThan(Int(dark["failing"]?.textValue ?? "") ?? 0, 0)
        let fixed = await ok(.dsContrastAutofix, ["mode": "dark"])
        XCTAssertEqual(fixed["changed"], true)
        XCTAssertNotEqual(try onDisk().resolvedColorHex(named: "color.text.primary", lightMode: false, fallback: ""), "#10131a")
        await fails(.dsContrastAudit, ["mode": "sepia"], "sepia")
    }

    // MARK: Type and layout

    func testTypeStyleUpsertKeepsOtherFieldsAndDelete() async throws {
        await ok(.dsTypeStyleUpsert, ["role": "hero", "family": "Georgia", "size_px": 48, "weight": 700, "fluid_min_px": 28, "fluid_max_px": 48])
        await ok(.dsTypeStyleUpsert, ["role": "hero", "size_px": 52])
        let hero = try XCTUnwrap(onDisk().typeScale.first { $0.role == "hero" })
        XCTAssertEqual([hero.family, "\(hero.sizePx)", "\(hero.weight)"], ["Georgia", "52", "700"])
        XCTAssertTrue(hero.fluidClamp.hasPrefix("clamp("))
        await fails(.dsTypeStyleUpsert, ["role": "hero", "weight": 5000], "weight")
        await fails(.dsTypeStyleUpsert, ["role": "hero", "fluid_min_px": 20], "fluid_max_px")
        await ok(.dsTypeStyleDelete, ["role": "hero"], confirmed: true)
        await fails(.dsTypeStyleDelete, ["role": "hero"], confirmed: true, "not found")
    }

    func testDensityAndGridChangeOnlyWhatIsGiven() async throws {
        await fails(.dsDensitySet, ["profile": "huge"], "compact")
        await ok(.dsDensitySet, ["profile": "comfortable"])
        let again = await ok(.dsDensitySet, ["profile": "comfortable"])
        XCTAssertEqual(again["changed"], false)
        let before = system.layoutGrid
        await ok(.dsLayoutGridSet, ["gutter_px": 24])
        var expected = before
        expected.gutterPx = 24
        XCTAssertEqual(try onDisk().layoutGrid, expected)
        await ok(.dsLayoutGridSet, ["breakpoints": [["name": "Phone", "min_width_px": 0, "columns": 4, "gutter_px": 12]]])
        XCTAssertEqual(try onDisk().layoutGrid.breakpoints.map(\.name), ["Phone"])
        await fails(.dsLayoutGridSet, ["base_unit_px": 99], "base_unit_px")
        await fails(.dsLayoutGridSet, ["breakpoints": [["name": "Phone"]]], "breakpoints")
        await fails(.dsLayoutGridSet, [:], "at least one")
    }

    func testZLayersUpsertAndRemove() async throws {
        await ok(.dsZLayersSet, ["layers": [["name": "tooltip", "value": 600, "usage": "Hints"], ["name": "modal", "value": 450]], "remove": ["toast"]])
        let layers = try onDisk().zIndexLayers
        XCTAssertEqual(layers.first { $0.name == "tooltip" }?.value, 600)
        XCTAssertEqual(layers.first { $0.name == "modal" }?.value, 450)
        XCTAssertEqual(layers.first { $0.name == "modal" }?.usage, "Blocking sheets and confirmation dialogs")
        XCTAssertFalse(layers.contains { $0.name == "toast" })
        XCTAssertEqual(layers.map(\.value), layers.map(\.value).sorted())
        await fails(.dsZLayersSet, ["remove": ["ghost"]], "ghost")
    }

    // MARK: Behavior

    func testInteractionStatesAndGuardrails() async throws {
        await ok(.dsInteractionStatesSet, ["focus_ring_color": "#ff8800", "skeleton_shimmer_ms": 900])
        XCTAssertEqual(try onDisk().interactionStates.focusRingColor, "#ff8800")
        XCTAssertEqual(try onDisk().interactionStates.hoverOpacity, 0.88)
        await fails(.dsInteractionStatesSet, ["active_scale": 3], "active_scale")
        await ok(.dsGuardrailsSet, ["max_badges_per_row": 1, "single_primary_cta": false])
        XCTAssertEqual(try onDisk().guardrails.maxBadgesPerRow, 1)
        XCTAssertFalse(try onDisk().guardrails.singlePrimaryCtaPerSurface)
        XCTAssertEqual(try onDisk().guardrails.minWcagContrast, 4.5)
        await fails(.dsGuardrailsSet, ["single_primary_cta": "maybe"], "single_primary_cta")
    }

    func testMotionMergesRecipesByID() async throws {
        await ok(.dsMotionSet, [
            "springs": [["id": "snappy", "stiffness": 500]],
            "choreographies": [["id": "card-pop", "name": "Card Pop", "enter_ms": 200, "exit_ms": 120]],
            "remove_springs": ["tactile"], "reduced_motion": "instant"
        ])
        let motion = try onDisk().motionStudio
        XCTAssertEqual(motion.springs.first { $0.id == "snappy" }?.stiffness, 500)
        XCTAssertEqual(motion.springs.first { $0.id == "snappy" }?.damping, 32)
        XCTAssertNil(motion.springs.first { $0.id == "tactile" })
        XCTAssertEqual(motion.choreographies.first { $0.id == "card-pop" }?.enterDurationMs, 200)
        XCTAssertEqual(motion.reducedMotion.strategy, "instant")
        await fails(.dsMotionSet, ["springs": [["id": "new"]]], "stiffness")
        await fails(.dsMotionSet, ["reduced_motion": "none"], "opacity-fade")
    }

    func testMicrocopyIconographyAndDataViz() async throws {
        await ok(.dsMicrocopyRulesSet, ["cta_templates": ["Save <Object>"], "error_next_step": "Say what to do", "examples": [["id": "x", "do": "Save", "dont": "Submit"]]])
        let copy = try onDisk().microcopyRules
        XCTAssertEqual(copy.ctaTemplates, ["Save <Object>"])
        XCTAssertEqual(copy.errorFormula.nextStep, "Say what to do")
        XCTAssertEqual(copy.examples.first { $0.id == "x" }?.doText, "Save")
        XCTAssertTrue(copy.examples.contains { $0.id == "cta-verb" })

        await ok(.dsIconographySet, ["line_cap": "square", "grid_sizes_px": [16, 24]])
        XCTAssertEqual(try onDisk().iconography.lineCap, "square")
        XCTAssertEqual(try onDisk().iconography.gridSizesPx, [16, 24])
        await fails(.dsIconographySet, ["line_join": "wavy"], "miter")

        await ok(.dsDatavizSet, ["axis_opacity": 0.5, "use_tabular_nums": false])
        await ok(.dsUpdateToken, ["name": "color.accent", "dark_value": "#aa3366"])
        await ok(.dsDatavizRegenerate, ["mode": "dark"])
        let viz = try onDisk().dataViz
        XCTAssertEqual(viz.categoricalHexes, DataVizService.generatePalettes(brandHex: "#aa3366", isDark: true).categoricalHexes)
        XCTAssertEqual(viz.axisOpacity, 0.5)
        XCTAssertFalse(viz.useTabularNums)
    }

    // MARK: Components, patterns and files

    func testComponentDelete() async throws {
        let name = try XCTUnwrap(system.components.first).name
        await ok(.dsComponentDelete, ["component": .string(name)], confirmed: true)
        XCTAssertFalse(try onDisk().components.contains { $0.name == name })
        await fails(.dsComponentDelete, ["component": .string(name)], confirmed: true, "not found")
    }

    func testComponentScaffoldPreviewsThenWritesWithoutOverwriting() async throws {
        let repo = try linkRepo()
        let name = try XCTUnwrap(system.components.first).name
        let args: [String: ToolValue] = ["repo": "acme/web", "component": .string(name)]
        let preview = await ok(.componentScaffold, args)
        XCTAssertEqual(preview["written"], false)
        let file = repo.appendingPathComponent(try XCTUnwrap(preview["path"]?.textValue))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        await ok(.componentScaffold, args.merging(["write": true]) { $1 })
        try Data("mine".utf8).write(to: file)
        await fails(.componentScaffold, args.merging(["write": true]) { $1 }, "already exists")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "mine")
        await ok(.componentScaffold, args.merging(["write": true, "overwrite": true]) { $1 })
        XCTAssertNotEqual(try String(contentsOf: file, encoding: .utf8), "mine")
        await fails(.componentScaffold, ["repo": "acme/none", "component": .string(name)], "not found")
    }

    func testPatternListAndWrite() async throws {
        let repo = try linkRepo()
        let patterns = await ok(.patternList)
        XCTAssertEqual(patterns["patterns"]?.arrayValue?.count, PagePatternSpec.builtIns.count)
        let args: [String: ToolValue] = ["repo": "acme/web", "pattern": "settings-form"]
        let preview = await ok(.patternWrite, args)
        XCTAssertEqual(preview["written"], false)
        let file = repo.appendingPathComponent(try XCTUnwrap(preview["path"]?.textValue))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        await ok(.patternWrite, args.merging(["write": true]) { $1 })
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        await fails(.patternWrite, args.merging(["write": true]) { $1 }, "already exists")
        await fails(.patternWrite, ["repo": "acme/web", "pattern": "nope"], "settings-form")
    }

    func testAssetAddCopiesTheFileAndRejectsBadInput() async throws {
        let source = h.root.appendingPathComponent("Mark.svg")
        try Data("<svg xmlns='http://www.w3.org/2000/svg'/>".utf8).write(to: source)
        await ok(.dsAssetAdd, ["path": .string(source.path), "category": "brand"])
        let asset = try XCTUnwrap(onDisk().assets.first { $0.name == "Mark.svg" })
        XCTAssertEqual(asset.category, "brand")
        let bundle = h.store.persistence.bundleDirectoryURL(for: "ferro-core")
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundle.appendingPathComponent(asset.relativePath).path))
        await fails(.dsAssetAdd, ["path": .string(source.path)], "already")
        await ok(.dsAssetAdd, ["path": .string(source.path), "replace": true])
        await fails(.dsAssetAdd, ["path": "/no/such.svg"], "not found")
        let text = h.root.appendingPathComponent("notes.txt")
        try Data("x".utf8).write(to: text)
        await fails(.dsAssetAdd, ["path": .string(text.path)], "svg")
    }

    func testReferences() async throws {
        let body = await ok(.dsReferenceAttach, ["source": "mobbin", "title": "Flow", "url": "https://mobbin.com/a", "notes": "Dense"])
        let id = try XCTUnwrap(body["reference"]?["id"]?.textValue)
        XCTAssertEqual(try onDisk().references.map(\.id), [id])
        await fails(.dsReferenceAttach, ["source": "mobbin", "title": "Flow", "url": "ftp://x"], "url")
        await fails(.dsReferenceAttach, ["source": "mobbin", "title": "F", "url": "https://x.y", "scope": "component:Ghost"], "Ghost")
        await ok(.dsReferenceRemove, ["reference": .string(id)])
        XCTAssertTrue(try onDisk().references.isEmpty)
        await fails(.dsReferenceRemove, ["reference": .string(id)], "not found")
    }

    // MARK: Import

    func testImportFromContentAndBundle() async throws {
        let css = ":root { --color-accent: #ff0000; --color-canvas: #ffffff; --color-surface: #fafafa; --space-1: 4px; }"
        let body = await ok(.dsImport, ["content": .string(css), "name": "Pasted"])
        XCTAssertEqual(body["system"], "pasted")
        XCTAssertEqual(h.store.activeDesignSystemID, "pasted")
        await fails(.dsImport, ["content": .string(css), "name": "Pasted"], "already exists")
        await ok(.dsImport, ["content": .string(css), "name": "Pasted", "replace": true])

        let bundle = h.root.appendingPathComponent("in.ferro-ds")
        var model = DesignSystemModel.ferroCoreDefault()
        model.id = "shipped"
        _ = try model.saveBundle(to: bundle)
        await ok(.dsImport, ["path": .string(bundle.path)])
        XCTAssertEqual(try onDisk("shipped").origin?.inheritanceMode, .fork)
        await fails(.dsImport, ["path": "https://example.com/x.zip"], "download")
        await fails(.dsImport, ["path": "/no/such"], "not found")
        await fails(.dsImport, [:], "exactly one")
    }

    func testImportSourcesAndDiscoveredImport() async throws {
        let empty = await ok(.dsImportSources)
        XCTAssertEqual(empty["sources"], [])
        let repo = try linkRepo()
        var model = DesignSystemModel.ferroCoreDefault()
        model.id = "found"
        model.name = "Found"
        _ = try model.saveBundle(to: repo)
        let sources = await ok(.dsImportSources)["sources"]?.arrayValue ?? []
        let id = try XCTUnwrap(sources.first?["id"])
        let body = await ok(.dsImport, ["source": id, "name": "Found Copy"])
        XCTAssertEqual(body["system"], "found-copy")
        await fails(.dsImport, ["source": "ghost"], "not found")
    }

    // MARK: Directions, upstream and releases

    func testDirectionsExploreThenApplyChosenLayers() async throws {
        await fails(.dsDirectionsApply, ["candidate": "1", "layers": ["colors"]], "ds_directions_explore")
        let body = await ok(.dsDirectionsExplore, ["brief": "Calm clinical dashboard"])
        XCTAssertEqual(body["candidates"]?.arrayValue?.count, 3)
        let before = system
        await ok(.dsDirectionsApply, ["candidate": "2", "layers": ["typography", "brand_mark"]])
        let candidate = try XCTUnwrap(h.store.latestArtDirectionResult?.candidates[1])
        XCTAssertEqual(try onDisk().typeScale, candidate.designSystem.typeScale)
        XCTAssertEqual(try onDisk().tokens, before.tokens)
        let emblem = h.store.persistence.bundleDirectoryURL(for: "ferro-core").appendingPathComponent("assets/art-direction-emblem.svg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: emblem.path))
        await fails(.dsDirectionsApply, ["candidate": "9", "layers": ["colors"]], "9")
        await fails(.dsDirectionsApply, ["candidate": "1", "layers": ["sound"]], "sound")
    }

    func testUpstreamCheckAndSelectiveApply() async throws {
        try addSecondSystem()
        var upstream = try onDisk("other")
        let kept = upstream.tokens[0].name
        let taken = upstream.tokens[1].name
        upstream.tokens[0].value = "upstream-a"
        upstream.tokens[1].value = "upstream-b"
        let file = h.root.appendingPathComponent("upstream.json")
        try JSONEncoder().encode(upstream).write(to: file)
        let args: [String: ToolValue] = ["system": "other", "source": .string(file.path)]
        let report = await ok(.dsUpstreamCheck, args)
        XCTAssertEqual(report["tokens"]?.arrayValue?.count, 2)
        XCTAssertNil(h.store.latestUpstreamDriftReport, "the open system's drift sheet must not show another system")
        await ok(.dsUpstreamApply, args.merging(["tokens": .object([kept: "keep_local", taken: "take_upstream"])]) { $1 })
        let saved = try onDisk("other")
        XCTAssertNotEqual(saved.tokens[0].value, "upstream-a")
        XCTAssertEqual(saved.tokens[1].value, "upstream-b")
        await fails(.dsUpstreamApply, args.merging(["tokens": ["ghost": "keep_local"]]) { $1 }, "ghost")
        await fails(.dsUpstreamCheck, ["source": "/no/such.json"], "not found")
    }

    func testUpstreamWithDuplicateTokenNamesDoesNotCrash() async throws {
        var upstream = system
        upstream.tokens.append(upstream.tokens[0])
        let file = h.root.appendingPathComponent("dupes.json")
        try JSONEncoder().encode(upstream).write(to: file)
        await ok(.dsUpstreamCheck, ["source": .string(file.path)])
    }

    func testReleasePreviewAndHistory() async throws {
        let preview = await ok(.releasePreview, ["bump": "minor"])
        XCTAssertEqual(preview["version"], .string(ReleaseManagerService.bumpVersion(system.version, by: .minor)))
        XCTAssertEqual(try onDisk().version, preview["previous_version"]?.textValue)
        let none = await ok(.releaseHistory)
        XCTAssertEqual(none["releases"], [])
        let release = DesignSystemRelease(version: "9.9.9", previousVersion: "9.9.8", lockSha256: "abc", changelogLines: ["x"], storageResults: [], syncedRepos: [])
        try ReleaseManagerService.saveReleases([release], bundleURL: h.store.persistence.bundleDirectoryURL(for: "ferro-core"))
        let history = await ok(.releaseHistory)
        XCTAssertEqual(history["releases"]?.arrayValue?.first?["version"], "9.9.9")
    }

    func testVisualRegressionSavesAndCompares() async throws {
        await fails(.dsVisualRegression, ["action": "compare"], "window")
        var image = try png(.red)
        h.store.specimenRenderer = { _, _ in image }
        await fails(.dsVisualRegression, ["action": "compare"], "baseline")
        await ok(.dsVisualRegression, ["action": "save_baseline"])
        let same = await ok(.dsVisualRegression, ["action": "compare"])
        XCTAssertEqual(same["passed"], true)
        image = try png(.blue)
        let changed = await ok(.dsVisualRegression, ["action": "compare"])
        XCTAssertEqual(changed["passed"], false)
        await fails(.dsVisualRegression, ["action": "save_baseline"], "replace")
        let headless = await h.call(.dsVisualRegression, ["action": "compare"], live: false)
        XCTAssertTrue(headless.isError)
    }
}
