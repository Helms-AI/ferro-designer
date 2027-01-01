import Foundation

public enum PageFrameSpread: String, CaseIterable, Sendable {
    /// Frames from the top of the page to its end.
    case scroll
    /// Frames of the same place, one after the other.
    case time
}

public struct PageCaptureRequest: Sendable {
    public var size = CGSize(width: 1440, height: 900)
    public var position: PageScrollPosition?
    public var frames = 1
    public var spread = PageFrameSpread.scroll
    /// How long a `time` capture lasts.
    public var duration: TimeInterval = 2
    /// How long the page gets to react after a move.
    public var wait: TimeInterval = 0.6
    public var reload = false

    public init() {}
}

private struct PageScrollReport: Decodable { let y: Int; let height: Int; let visible: Int }
private struct PagePoint: Decodable { let x: Double; let y: Double }

public extension StudioStore {
    /// The address a tool may open: the running preview, a path on it, or another page on this Mac.
    func stageURL(page: String?) throws -> URL {
        if let page, let absolute = URL(string: page), absolute.scheme != nil {
            guard !absolute.isFileURL, LocalPreviewURLPolicy.allows(absolute) else {
                throw StudioToolError.invalidArgument(name: "page", reason: "use a path such as /pricing, or an http address on this Mac")
            }
            return absolute
        }
        guard let running = liveRepoURL else {
            throw StudioToolError.failed("no page is running; call app_preview_start, then app_preview_status until it has a url")
        }
        guard let page else { return running }
        guard !running.isFileURL, let target = URL(string: page, relativeTo: running)?.absoluteURL, LocalPreviewURLPolicy.allows(target) else {
            throw StudioToolError.invalidArgument(name: "page", reason: "'\(page)' is not a path on the running page")
        }
        return target
    }

    /// Opens the page off screen and waits for its fonts.
    private func stage(_ page: String?, size: CGSize, reload: Bool) async throws -> any PageStaging {
        let url = try stageURL(page: page)
        let stage = appDesigner.stage
        try await stage.show(url, size: size, reload: reload)
        _ = try await stage.evaluate(PageStageScripts.settle)
        return stage
    }

    /// Looks at the page and returns one image: a single view, or a sheet of frames.
    func capturePage(_ page: String?, _ request: PageCaptureRequest) async throws -> ToolValue {
        _ = try await stage(page, size: request.size, reload: request.reload)
        return try await captureStage(request)
    }

    /// Captures the page that is open now, which a click may have changed.
    func captureStage(_ request: PageCaptureRequest) async throws -> ToolValue {
        let stage = appDesigner.stage
        // One frame gets the full width that a vision model reads; a sheet shares it.
        let width = min(Int(request.size.width), request.frames == 1 ? 1568 : request.frames <= 4 ? 900 : 620)
        var frames: [CaptureFrame] = []
        var pageHeight = 0
        var moves = 0, late = 0

        func move(to position: PageScrollPosition) async throws -> PageScrollReport {
            let report = try Self.decodePageReply(PageScrollReport.self, try await stage.evaluate(PageStageScripts.scroll(to: position)))
            pageHeight = report.height
            if request.wait > 0 {
                let drawn = Int(try await stage.evaluate(PageStageScripts.draw(for: request.wait))) ?? 0
                moves += 1
                if drawn < PageStageScripts.neededFrames(request.wait) { late += 1 }
            }
            return report
        }

        if request.frames > 1, request.spread == .scroll {
            for index in 0..<request.frames {
                let report = try await move(to: .fraction(Double(index) / Double(request.frames - 1)))
                frames.append(CaptureFrame(image: try await stage.capture(width: width), label: "\(index + 1)  y \(report.y)"))
            }
        } else {
            let position = request.position ?? (request.reload ? .pixels(0) : nil)
            let y: Int
            if let position { y = try await move(to: position).y } else {
                let here = try Self.decodePageReply(PageScrollReport.self, try await stage.evaluate(
                    "const r = document.scrollingElement || document.documentElement; return JSON.stringify({ y: Math.round(scrollY), height: r.scrollHeight, visible: innerHeight });"))
                y = here.y
                pageHeight = here.height
            }
            let start = Date()
            for index in 0..<request.frames {
                let due = request.frames > 1 ? request.duration * Double(index) / Double(request.frames - 1) : 0
                let pause = due - Date().timeIntervalSince(start)
                if pause > 0 { try await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000)) }
                let taken = Date().timeIntervalSince(start)
                let label = request.frames > 1 ? "\(index + 1)  \(String(format: "%.2f", taken)) s" : "y \(y)"
                frames.append(CaptureFrame(image: try await stage.capture(width: width), label: label))
            }
        }
        guard let sheet = CaptureSheet.compose(frames) else { throw StudioToolError.failed("the page could not be captured") }
        let file = try ToolImages.save(sheet)
        return [
            "images": [["path": .string(file.path), "width": .int(sheet.width), "height": .int(sheet.height)]],
            "url": .text(stage.url?.absoluteString),
            "viewport": ["width": .int(Int(request.size.width)), "height": .int(Int(request.size.height))],
            "page_height": .int(pageHeight),
            "frames": .strings(frames.map(\.label)),
            "warning": late == 0 ? .null : .string("the page drew too few frames after \(late) of \(moves) moves, so animation may be behind; capture again when the computer is less busy")
        ]
    }

    /// Uses the page that the last capture left open.
    func usePage(_ page: String?, size: CGSize, action: PageAction) async throws {
        let stage = try await stage(page, size: size, reload: false)
        switch action {
        case .pointer(let pointer, let target):
            let point: CGPoint
            switch target {
            case .point(let value): point = value
            case .selector(let selector):
                let found = try Self.decodePageReply(PagePoint.self, try await stage.evaluate(PageStageScripts.center(of: selector)))
                point = CGPoint(x: found.x, y: found.y)
            }
            guard CGRect(origin: .zero, size: size).contains(point) else {
                throw StudioToolError.failed("the point is outside the visible page")
            }
            try await stage.point(pointer, at: point)
        case .type(let text, let selector): _ = try await stage.evaluate(PageStageScripts.type(text, into: selector))
        case .press(let key): _ = try await stage.evaluate(PageStageScripts.press(key))
        }
    }

    /// Errors, speed and weight of the page since it was loaded.
    func diagnosePage(_ page: String?, size: CGSize, reload: Bool) async throws -> ToolValue {
        let stage = try await stage(page, size: size, reload: reload)
        guard let report = ToolValue(json: try await stage.evaluate(PageStageScripts.diagnostics)), case .object = report else {
            throw StudioToolError.failed("the page returned an unreadable report")
        }
        return report
    }

    private static func decodePageReply<T: Decodable>(_ type: T.Type, _ raw: String) throws -> T {
        guard let value = try? JSONDecoder().decode(type, from: Data(raw.utf8)) else {
            throw StudioToolError.failed("the page returned an unreadable answer")
        }
        return value
    }
}

public enum PageAction: Equatable, Sendable {
    public enum Target: Equatable, Sendable {
        case selector(String)
        case point(CGPoint)
    }

    case pointer(PagePointerAction, Target)
    case type(String, selector: String)
    case press(String)
}
