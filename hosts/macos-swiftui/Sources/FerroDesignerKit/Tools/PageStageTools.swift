import Foundation

/// Looking at the running page and using it, without the App Designer window.
public enum PageStageTools: StudioToolModule {
    private enum Action: String, CaseIterable { case click, hover, drag, type, press }
    private enum Motion: String, CaseIterable { case full, reduced }

    private static func target(_ arguments: StudioToolArguments, prefix: String = "") throws -> PageAction.Target {
        if let selector = arguments.text("\(prefix)selector") { return .selector(selector) }
        guard let x = try arguments.double("\(prefix)x"), let y = try arguments.double("\(prefix)y") else {
            throw StudioToolError.missingArgument("\(prefix)selector, or \(prefix)x and \(prefix)y")
        }
        return .point(CGPoint(x: x, y: y))
    }

    private static let pageInput = ToolInput.text("A path such as /pricing, or a full address on this Mac (default: the page that is open now, or the front page)")
    private static let sizeInputs = [
        "width": ToolInput.integer("Page width in pixels, 320 to 2560 (default: as the page is now, or 1440)"),
        "height": ToolInput.integer("Page height in pixels, 320 to 2560 (default: as the page is now, or 900)"),
        "motion": ToolInput.text("full (default), or reduced to see what a visitor gets who asked for reduced motion")
    ]

    public static let tools: [StudioTool] = [
        tool(.appCapture, "capture", "See the running page. Returns a picture at any size and scroll position, or a sheet of frames down the page or over time, for scroll effects and animation. The page stays open between calls", inputs: [
            "page": pageInput,
            "scroll": ToolInput.text("top, bottom, a percentage such as 50%, or pixels. Without it the page stays where it is"),
            "selector": ToolInput.text("CSS selector to bring to the middle of the picture, instead of scroll"),
            "sizes": ToolInput.list("Window sizes to put side by side on one sheet, such as 1440x900 and 390x844. Up to 8, instead of width, height and frames"),
            "frames": ToolInput.integer("Pictures on the sheet, 1 to 12 (default: 1)"),
            "across": ToolInput.text("scroll for frames from top to bottom (default), or time for frames of the same place"),
            "seconds": ToolInput.number("Length of a time sheet, 0.1 to 20 (default: 2)"),
            "wait": ToolInput.number("Seconds to let the page react after a move, 0 to 10 (default: 0.6)"),
            "reload": ToolInput.flag("True to load the page again first, for an opening animation or changed files")
        ].merging(sizeInputs) { first, _ in first }) { ctx in
            let arguments = ctx.arguments
            var request = PageCaptureRequest()
            request.size = try size(ctx)
            request.calm = try calm(arguments)
            if let scroll = arguments.text("scroll") {
                guard let position = PageScrollPosition(scroll) else {
                    throw StudioToolError.invalidArgument(name: "scroll", reason: "use top, bottom, a percentage such as 50%, or pixels")
                }
                request.position = position
            }
            if let selector = arguments.text("selector") {
                guard request.position == nil else { throw StudioToolError.invalidArgument(name: "selector", reason: "pass selector or scroll, not both") }
                request.position = .selector(selector)
            }
            request.frames = try arguments.int("frames", in: 1...12) ?? 1
            request.spread = try arguments.choice("across", PageFrameSpread.self) ?? .scroll
            if request.position != nil, request.frames > 1, request.spread == .scroll {
                throw StudioToolError.invalidArgument(name: "across", reason: "a sheet down the page starts at the top; use across=time with scroll or selector")
            }
            request.duration = try arguments.double("seconds", in: 0.1...20) ?? 2
            request.wait = try arguments.double("wait", in: 0...10) ?? 0.6
            request.reload = try arguments.bool("reload") ?? false
            if let names = arguments.textList("sizes"), !names.isEmpty {
                guard request.frames == 1 else { throw StudioToolError.invalidArgument(name: "sizes", reason: "pass sizes or frames, not both") }
                return output(try await ctx.store.capturePage(arguments.text("page"), sizes: try windowSizes(names), request))
            }
            return output(try await ctx.store.capturePage(arguments.text("page"), request))
        },
        tool(.appInteract, "interact", "Use the running page: click, hover, drag, type or press a key, then see the result as a picture", inputs: [
            "action": ToolInput.text("click, hover, drag, type or press"),
            "selector": ToolInput.text("CSS selector of the element. Required for type"),
            "x": ToolInput.number("Pixels from the left of the picture's page area, with y, instead of selector"),
            "y": ToolInput.number("Pixels from the top"),
            "to_selector": ToolInput.text("For drag: CSS selector of the element to drop on"),
            "to_x": ToolInput.number("For drag: where to let go, with to_y, instead of to_selector"),
            "to_y": ToolInput.number("Pixels from the top"),
            "text": ToolInput.text("Text for type. It replaces what the field holds"),
            "key": ToolInput.text("Key name for press, such as Enter, Space, Escape, End or ArrowDown. It goes to the selector, or to the element with focus. Sliders, choices, buttons and links react as they do in a browser"),
            "page": pageInput,
            "frames": ToolInput.integer("Pictures of the result over time, 1 to 12 (default: 1)"),
            "seconds": ToolInput.number("Time the pictures cover, 0.1 to 20 (default: 1)"),
            "wait": ToolInput.number("Seconds before a single picture, 0 to 10 (default: 0.6)")
        ].merging(sizeInputs) { first, _ in first }, required: ["action"]) { ctx in
            let arguments = ctx.arguments
            guard let kind = try arguments.choice("action", Action.self) else { throw StudioToolError.missingArgument("action") }
            let action: PageAction
            switch kind {
            case .click, .hover: action = .pointer(kind == .click ? .click : .hover, try target(arguments))
            case .drag: action = .drag(from: try target(arguments), to: try target(arguments, prefix: "to_"))
            case .type:
                guard let text = arguments["text"]?.textValue else { throw StudioToolError.missingArgument("text") }
                action = .type(text, selector: try arguments.requiredText("selector"))
            case .press: action = .press(try arguments.requiredText("key"), selector: arguments.text("selector"))
            }
            var request = PageCaptureRequest()
            request.size = try size(ctx)
            request.calm = try calm(arguments)
            request.frames = try arguments.int("frames", in: 1...12) ?? 1
            request.spread = .time
            request.duration = try arguments.double("seconds", in: 0.1...20) ?? 1
            let wait = try arguments.double("wait", in: 0...10) ?? 0.6
            let page = arguments.text("page")
            try await ctx.store.usePage(page, size: request.size, calm: request.calm, action: action)
            // Several frames film what the action starts, so they begin at once.
            request.wait = request.frames == 1 ? wait : 0
            return output(try await ctx.store.captureStage(request))
        },
        tool(.appDiagnostics, "diagnostics", "Report the running page's console, network and GPU errors, frame rate, load time, weight, and layout problems", inputs: [
            "page": pageInput,
            "reload": ToolInput.flag("True to load the page again first")
        ].merging(sizeInputs) { first, _ in first }) { ctx in
            output(try await ctx.store.diagnosePage(
                ctx.arguments.text("page"), size: try size(ctx), reload: try ctx.arguments.bool("reload") ?? false, calm: try calm(ctx.arguments)))
        },
        tool(.appAccessibility, "accessibility", "Check the running page against WCAG 2.2 AA and AAA: measured text contrast, names, target sizes, field edges and structure. Text over a picture is measured from the picture itself. Run it at each width and in each state of the page", inputs: [
            "page": pageInput,
            "reload": ToolInput.flag("True to load the page again first"),
            "each": ToolInput.text("CSS selector of the choices to try one by one, such as the radio buttons of a theme switch. Returns a report for each, and then puts the first choice back"),
            "wait": ToolInput.number("Seconds after each choice, 0 to 10 (default: 1)")
        ].merging(sizeInputs) { first, _ in first }) { ctx in
            let arguments = ctx.arguments, page = arguments.text("page")
            let size = try size(ctx), reload = try arguments.bool("reload") ?? false, calm = try calm(arguments)
            let wait = try arguments.double("wait", in: 0...10) ?? 1
            guard let each = arguments.text("each") else {
                return output(try await ctx.store.auditPage(page, size: size, reload: reload, calm: calm))
            }
            return output(try await ctx.store.auditPage(page, size: size, reload: reload, calm: calm, each: each, wait: wait))
        }
    ]

    private static func calm(_ arguments: StudioToolArguments) throws -> Bool { try arguments.choice("motion", Motion.self) == .reduced }

    private static func windowSizes(_ names: [String]) throws -> [CGSize] {
        let sizes = names.compactMap { name -> CGSize? in
            let sides = name.lowercased().split(separator: "x").compactMap { Int($0) }
            guard sides.count == 2, sides.allSatisfy((320...2560).contains) else { return nil }
            return CGSize(width: sides[0], height: sides[1])
        }
        guard sizes.count == names.count, sizes.count <= 8 else {
            throw StudioToolError.invalidArgument(name: "sizes", reason: "use up to 8 sizes such as 1440x900, each side from 320 to 2560")
        }
        return sizes
    }

    /// Without a size, the page keeps the one it has.
    @MainActor
    private static func size(_ ctx: StudioToolContext) throws -> CGSize {
        let arguments = ctx.arguments
        if arguments["width"] == nil, arguments["height"] == nil, let now = ctx.store.appDesigner.stage.size { return now }
        return CGSize(width: try arguments.int("width", in: 320...2560) ?? 1440, height: try arguments.int("height", in: 320...2560) ?? 900)
    }

    private static func output(_ value: ToolValue) -> StudioToolOutput {
        guard case .object(let fields) = value else { return [:] }
        return StudioToolOutput(fields)
    }

    private static func tool(
        _ id: StudioCapabilityID, _ subverb: String, _ summary: String,
        inputs: [String: [String: String]], required: [String] = [], handler: @escaping StudioTool.Handler
    ) -> StudioTool {
        StudioTool(
            StudioCapabilityDescriptor(
                id: id, cliVerb: "app", cliSubverb: subverb, category: "app_designer", summary: summary,
                mutatesDisk: false, inputProperties: inputs, requiredInputs: required, requiresRunningApp: true),
            handler: handler)
    }
}
