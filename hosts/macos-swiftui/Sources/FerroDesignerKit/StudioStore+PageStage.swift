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
    /// True for a visitor who asked for reduced motion.
    public var calm = false

    public init() {}
}

private struct PageScrollReport: Decodable { let y: Int; let height: Int; let visible: Int }
private struct PagePoint: Decodable { let x: Double; let y: Double }
private struct PageWords: Decodable {
    let mark: Int
    let ink: [Double]
    let large: Bool
    let boxes: [TextGround.Box]
    /// The words in each box.
    let texts: [String]
}

public extension StudioStore {
    /// The address a tool may open: a path on the running preview, or another page on this Mac.
    /// Without a page it is the one that is open now, or the front page of the preview.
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
        guard let page else {
            guard let open = appDesigner.stage.url, Self.site(of: open) == Self.site(of: running) else { return running }
            return open
        }
        guard !running.isFileURL, let target = URL(string: page, relativeTo: running)?.absoluteURL, LocalPreviewURLPolicy.allows(target) else {
            throw StudioToolError.invalidArgument(name: "page", reason: "'\(page)' is not a path on the running page")
        }
        return target
    }

    private static func site(of url: URL) -> String { "\(url.scheme ?? "")://\(url.host ?? ""):\(url.port ?? 0)" }

    /// Opens the page off screen and waits for its fonts.
    private func stage(_ page: String?, size: CGSize, reload: Bool, calm: Bool = false) async throws -> any PageStaging {
        let url = try stageURL(page: page)
        let stage = appDesigner.stage
        if stage.reducesMotion != calm { stage.reducesMotion = calm }
        let resized = stage.size != size
        try await stage.show(url, size: size, reload: reload)
        if resized { _ = try await stage.evaluate(PageStageScripts.sized(to: size)) }
        _ = try await stage.evaluate(PageStageScripts.settle)
        return stage
    }

    /// Looks at the page and returns one image: a single view, or a sheet of frames.
    func capturePage(_ page: String?, _ request: PageCaptureRequest) async throws -> ToolValue {
        try await reading(page, size: request.size, reload: request.reload, calm: request.calm) { _ in try await captureStage(request) }
    }

    /// The same place at several window sizes, on one sheet.
    func capturePage(_ page: String?, sizes: [CGSize], _ request: PageCaptureRequest) async throws -> ToolValue {
        var frames: [CaptureFrame] = []
        for (index, size) in sizes.enumerated() {
            // Landscape windows share a width and portrait ones a height, so that words stay readable.
            let scale = size.width > size.height ? min(1, 900 / Double(size.width)) : min(1, 760 / Double(size.height))
            var taken: CaptureFrame?
            _ = try await reading(page, size: size, reload: request.reload && index == 0, calm: request.calm) { stage in
                let report = try Self.decodePageReply(PageScrollReport.self, try await stage.evaluate(PageStageScripts.scroll(to: request.position ?? .pixels(0))))
                if request.wait > 0 { _ = try await stage.evaluate(PageStageScripts.draw(for: request.wait)) }
                taken = CaptureFrame(
                    image: try await stage.capture(width: Int(Double(size.width) * scale)),
                    label: "\(Int(size.width))x\(Int(size.height))  y \(report.y)")
                return .null
            }
            if let taken { frames.append(taken) }
        }
        guard let sheet = CaptureSheet.compose(frames) else { throw StudioToolError.failed("the page could not be captured") }
        let file = try ToolImages.save(sheet)
        return [
            "images": [["path": .string(file.path), "width": .int(sheet.width), "height": .int(sheet.height)]],
            "url": .text(appDesigner.stage.url?.absoluteString),
            "frames": .strings(frames.map(\.label))
        ]
    }

    /// Opens the page and reads it. A page that loads again meanwhile, as a development server makes it do, is read once more.
    private func reading(
        _ page: String?, size: CGSize, reload: Bool, calm: Bool, _ read: @MainActor (any PageStaging) async throws -> ToolValue
    ) async throws -> ToolValue {
        do {
            return try await read(try await stage(page, size: size, reload: reload, calm: calm))
        } catch is PageReloadedError {
            return try await read(try await stage(page, size: size, reload: true, calm: calm))
        }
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
            try await settle()
            return report
        }

        func settle() async throws {
            guard request.wait > 0 else { return }
            let drawn = Int(try await stage.evaluate(PageStageScripts.draw(for: request.wait))) ?? 0
            moves += 1
            if drawn < PageStageScripts.neededFrames(request.wait) { late += 1 }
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
                // The page may still be reacting to a new size or a click.
                try await settle()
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
    func usePage(_ page: String?, size: CGSize, calm: Bool = false, action: PageAction) async throws {
        let stage = try await stage(page, size: size, reload: false, calm: calm)
        switch action {
        case .pointer(let pointer, let target): try await stage.point(pointer, at: try await visiblePoint(target, on: stage, size: size))
        case .drag(let start, let end):
            // The far end is found first, because finding an element can scroll the page.
            _ = try await visiblePoint(end, on: stage, size: size)
            let from = try await visiblePoint(start, on: stage, size: size)
            try await stage.drag(from: from, to: try await visiblePoint(end, on: stage, size: size))
        case .type(let text, let selector): _ = try await stage.evaluate(PageStageScripts.type(text, into: selector))
        case .press(let key, let selector): _ = try await stage.evaluate(PageStageScripts.press(key, on: selector))
        }
    }

    private func visiblePoint(_ target: PageAction.Target, on stage: any PageStaging, size: CGSize) async throws -> CGPoint {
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
        return point
    }

    /// Errors, speed and weight of the page since it was loaded.
    func diagnosePage(_ page: String?, size: CGSize, reload: Bool, calm: Bool = false) async throws -> ToolValue {
        try await reading(page, size: size, reload: reload, calm: calm) { stage in
            guard let report = ToolValue(json: try await stage.evaluate(PageStageScripts.diagnostics)), case .object = report else {
                throw StudioToolError.failed("the page returned an unreadable report")
            }
            return Self.naming(size, in: report)
        }
    }

    /// Says which size a report is about.
    private static func naming(_ size: CGSize, in report: ToolValue) -> ToolValue {
        guard case .object(var fields) = report else { return report }
        fields["viewport"] = ["width": .number(size.width), "height": .number(size.height)]
        return .object(fields)
    }

    /// Contrast, names, sizes and structure, for WCAG AA and AAA.
    func auditPage(_ page: String?, size: CGSize, reload: Bool, calm: Bool = false) async throws -> ToolValue {
        try await reading(page, size: size, reload: reload, calm: calm) { stage in
            guard let report = ToolValue(json: try await stage.evaluate(PageStageScripts.accessibility)), case .object(let fields) = report else {
                throw StudioToolError.failed("the page returned an unreadable report")
            }
            return Self.naming(size, in: .object(try await measureTextOverPictures(fields, on: stage, width: Int(size.width))))
        }
    }

    /// Chooses each matching element in turn and audits the page in that state. Puts the first choice back.
    func auditPage(_ page: String?, size: CGSize, reload: Bool, calm: Bool = false, each selector: String, wait: TimeInterval) async throws -> ToolValue {
        let stage = try await stage(page, size: size, reload: reload, calm: calm)
        let choices = try Self.decodePageReply(PageChoices.self, try await stage.evaluate(PageStageScripts.choices(selector)))
        guard !choices.names.isEmpty else { throw StudioToolError.failed("no element matches each") }
        guard choices.names.count <= PageChoices.most else {
            throw StudioToolError.failed("each matches \(choices.names.count) elements; the most is \(PageChoices.most)")
        }
        func choose(_ index: Int) async throws {
            _ = try await stage.evaluate(PageStageScripts.choose(index, of: selector))
            _ = try await stage.evaluate(PageStageScripts.draw(for: wait))
        }
        var states: [ToolValue] = []
        for (index, name) in choices.names.enumerated() {
            try await choose(index)
            guard case .object(var report) = try await auditPage(nil, size: size, reload: false, calm: calm) else { continue }
            report["state"] = .string(name)
            states.append(.object(report))
        }
        if choices.chosen >= 0 { try await choose(choices.chosen) }
        return [
            "aa": .bool(states.allSatisfy { $0["aa"] == true }),
            "aaa": .bool(states.allSatisfy { $0["aaa"] == true }),
            "states": .array(states)
        ]
    }

    /// The words that are hardest to read among alike ones over a picture.
    private struct HardestWords {
        let ratio: Double
        let large: Bool
        let text: String?
    }

    /// Hides the words, looks at what is behind them, and works out the lowest contrast of each mark.
    /// One photograph serves all marks that are in view together.
    private func lowestContrasts(of marks: [Int], on stage: any PageStaging, width: Int) async throws -> [Int: HardestWords] {
        var left = marks, found: [Int: HardestWords] = [:]
        while !left.isEmpty {
            let inView = try Self.decodePageReply([PageWords].self, try await stage.evaluate(PageStageScripts.showGround(of: left)))
            guard !inView.isEmpty else { throw StudioToolError.failed("the page returned an unreadable answer") }
            let picture = try await stage.capture(width: width)
            _ = try await stage.evaluate(PageStageScripts.showWords)
            for words in inView {
                guard let lowest = TextGround.lowestContrast(ink: words.ink, on: picture, boxes: words.boxes, pageWidth: width) else { continue }
                found[words.mark] = HardestWords(ratio: lowest.ratio, large: words.large, text: words.texts.indices.contains(lowest.box) ? words.texts[lowest.box] : nil)
            }
            let read = Set(inView.map(\.mark))
            left.removeAll { read.contains($0) }
        }
        return found
    }

    private static func marks(of item: ToolValue) -> [Int] {
        item["marks"]?.arrayValue?.compactMap { if case .number(let mark) = $0 { Int(mark) } else { nil } } ?? []
    }

    /// Replaces "not measured" by the contrast of the words with the picture behind them.
    private func measureTextOverPictures(_ fields: [String: ToolValue], on stage: any PageStaging, width: Int) async throws -> [String: ToolValue] {
        var fields = fields
        var left: [ToolValue] = [], measured: [ToolValue] = []
        var aa = fields["aa_issues"]?.arrayValue ?? [], aaa = fields["aaa_issues"]?.arrayValue ?? []
        let items = fields["check_by_eye"]?.arrayValue ?? []
        let contrasts = try await lowestContrasts(of: items.flatMap(Self.marks), on: stage, width: width)
        for item in items {
            guard case .object(var entry) = item, entry.removeValue(forKey: "marks") != nil else {
                left.append(item)
                continue
            }
            let worst = Self.marks(of: item).compactMap { contrasts[$0] }.min { $0.ratio < $1.ratio }
            guard let worst else {
                left.append(.object(entry))
                continue
            }
            entry["found"] = .string(ContrastLevel.ratioText(worst.ratio, decimals: 2))
            if let text = worst.text { entry["text"] = .string(text) }
            entry["needed"] = .string(worst.large ? "AA 3, AAA 4.5" : "AA 4.5, AAA 7")
            measured.append(.object(entry))
            entry["rule"] = "text contrast over a picture"
            if worst.ratio < (worst.large ? 3 : 4.5) { aa.append(.object(entry)) } else if worst.ratio < (worst.large ? 4.5 : 7) { aaa.append(.object(entry)) }
        }
        fields["aa_issues"] = .array(aa)
        fields["aaa_issues"] = .array(aaa)
        fields["aa"] = .bool(aa.isEmpty)
        fields["aaa"] = .bool(aa.isEmpty && aaa.isEmpty)
        fields["measured_over_pictures"] = .array(measured)
        fields["check_by_eye"] = .array(left)
        return fields
    }

    private static func decodePageReply<T: Decodable>(_ type: T.Type, _ raw: String) throws -> T {
        guard let value = try? JSONDecoder().decode(type, from: Data(raw.utf8)) else {
            throw StudioToolError.failed("the page returned an unreadable answer")
        }
        return value
    }
}

/// The elements that change the state of a page, such as a choice of themes.
struct PageChoices: Decodable {
    static let most = 24
    let names: [String]
    /// -1 when none is chosen.
    let chosen: Int
}

public enum PageAction: Equatable, Sendable {
    public enum Target: Equatable, Sendable {
        case selector(String)
        case point(CGPoint)
    }

    case pointer(PagePointerAction, Target)
    case drag(from: Target, to: Target)
    case type(String, selector: String)
    case press(String, selector: String?)
}
