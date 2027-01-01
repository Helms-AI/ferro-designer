import AppKit

struct ReviewComparison: Codable, Sendable {
    let provider: String
    let passed: Bool
    let diffPercent: Double
    let changedPixels: Int
    let regions: [ReviewBox]
    let heatmapPath: String?
}

/// Only the released CLIs are used. No provider source, private APIs or full-screen captures.
struct ReviewProviders: Sendable {
    let runner: any ProcessRunning

    private enum Product: String {
        case capture = "ferro-capture"
        case desktop = "ferro-desktop"
        var version: String { self == .capture ? "0.4.1" : "0.220.0" }
        var variable: String { self == .capture ? "FERRO_CAPTURE_BIN" : "FERRO_DESKTOP_BIN" }
    }

    private func binary(_ product: Product) async throws -> String? {
        let candidate = ProcessInfo.processInfo.environment[product.variable] ?? product.rawValue
        let leaf = URL(fileURLWithPath: candidate).lastPathComponent
        guard [product.rawValue, "\(product.rawValue)-macos-arm64"].contains(leaf),
              candidate == product.rawValue || candidate.hasPrefix("/") else {
            throw StudioToolError.failed("Use an absolute path to the released \(product.rawValue) executable.")
        }
        guard let path = runner.resolveExecutable(candidate) else { return nil }
        let result = await runner.run(executable: path, args: ["--version"], timeoutSeconds: 8)
        let manifest = ToolValue(json: result.stdout)
        let version = product == .capture ? manifest?["version"] : manifest?["data"]?["version"]
        guard result.exitCode == 0, version?.textValue == product.version else {
            throw StudioToolError.failed("This review requires \(product.rawValue) \(product.version).")
        }
        return path
    }

    private struct CaptureResult: Decodable {
        let passed: Bool
        let diffPercent: Double
        let changedPixels: Int
        let totalPixels: Int
        let changedRegions: [ReviewBox]
        let heatmapPath: String?
    }

    func compare(original: URL, candidate: URL, threshold: Double) async throws -> ReviewComparison {
        let old = try Data(contentsOf: original)
        let new = try Data(contentsOf: candidate)
        guard let a = NSBitmapImageRep(data: old), let b = NSBitmapImageRep(data: new),
              a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh else {
            throw StudioToolError.failed("Both review images must have the same pixel dimensions.")
        }
        let pixels = a.pixelsWide * a.pixelsHigh
        guard let executable = try await binary(.capture) else {
            let metric = VisualRegressionService.computePixelDiff(
                baselinePNG: old, candidatePNG: new, thresholdPercent: threshold
            )
            guard metric.totalPixels == pixels else { throw StudioToolError.failed("Could not compare these images.") }
            let regions = metric.changedBounds.map { bounds in
                [ReviewBox(x: Double(bounds.minX), y: Double(bounds.minY),
                           width: Double(bounds.maxX - bounds.minX + 1), height: Double(bounds.maxY - bounds.minY + 1))]
            } ?? []
            return ReviewComparison(provider: "designer", passed: metric.passedThreshold, diffPercent: metric.diffPercent,
                                    changedPixels: metric.changedPixels, regions: regions, heatmapPath: nil)
        }
        let heatmap = candidate.deletingPathExtension().appendingPathExtension("heatmap.png")
        let result = await runner.run(executable: executable, args: [
            "capture-assert-visual", "--baseline", original.path, "--path", candidate.path,
            "--max-diff-percent", String(threshold), "--pixel-threshold", "0", "--heatmap-out", heatmap.path, "--json"
        ], timeoutSeconds: 30)
        guard result.exitCode == 0, let envelope = ToolValue(json: result.stdout),
              envelope["ok"] == true, envelope["command"] == "capture-assert-visual",
              let data = try envelope["data"]?.decode(CaptureResult.self), data.totalPixels == pixels,
              (0...100).contains(data.diffPercent), (0...pixels).contains(data.changedPixels) else {
            throw StudioToolError.failed("Ferro Capture did not return a valid comparison.")
        }
        return ReviewComparison(
            provider: Product.capture.rawValue, passed: data.passed, diffPercent: data.diffPercent,
            changedPixels: data.changedPixels, regions: data.changedRegions,
            heatmapPath: data.heatmapPath == heatmap.path && FileManager.default.fileExists(atPath: heatmap.path) ? heatmap.path : nil
        )
    }

    private struct DesktopState: Decodable {
        struct Frame: Decodable {
            let x: Double
            let y: Double
            let w: Double
            let h: Double
        }

        struct Element: Decodable {
            let role: String
            let frame: Frame?
            let label: String?
            let title: String?
            let focused: Bool?
        }

        let pid: Int
        let windowId: Int
        let windowBounds: ReviewBox
        let elements: [Element]
        let truncated: Bool
        let elementsComplete: Bool
        let uiTreeRevision: Int
        let screenshotScale: Double
        let screenshotFrameValid: Bool
        let screenshotWidth: Int
        let screenshotHeight: Int
    }

    func observeWindow(pid: Int, windowID: Int, folder: ReviewFolder) async throws -> StudioToolOutput {
        func unavailable(_ reason: String) -> StudioToolOutput {
            ["status": "unavailable", "passed": false, "reason": .string(reason), "surface": "native"]
        }
        guard let executable = try await binary(.desktop) else { return unavailable("Ferro Desktop 0.220.0 is unavailable.") }
        let file = folder.url.appendingPathComponent("window.png")
        let request: ToolValue = [
            "pid": .int(pid), "window_id": .int(windowID), "tree_format": "elements",
            "include_screenshot": true, "include_accessibility_tree": true,
            "max_image_dimension": 0, "screenshot_out_file": .string(file.path), "timeout_ms": 5000
        ]
        let result = await runner.run(executable: executable, args: ["call", "get_window_state", request.jsonString], timeoutSeconds: 15)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard result.exitCode == 0,
              let state = try? decoder.decode(DesktopState.self, from: Data(result.stdout.utf8)),
              state.pid == pid, state.windowId == windowID, !state.elements.isEmpty,
              state.screenshotFrameValid, state.screenshotScale > 0,
              let png = try? Data(contentsOf: file), let image = NSBitmapImageRep(data: png),
              state.screenshotWidth == image.pixelsWide, state.screenshotHeight == image.pixelsHigh else {
            return unavailable("Check the selected window and Ferro Desktop's Accessibility and Screen Recording permissions.")
        }
        let complete = !state.truncated && state.elementsComplete
        let scale = state.screenshotScale
        let nodes = state.elements.map { node -> ToolValue in
            // AX frames are screen points. Return bounds in the saved PNG's pixel coordinates.
            let bounds: ToolValue = node.frame.map { frame in
                [
                    "x": .number((frame.x - state.windowBounds.x) * scale),
                    "y": .number((frame.y - state.windowBounds.y) * scale),
                    "width": .number(frame.w * scale), "height": .number(frame.h * scale)
                ]
            } ?? .null
            return [
                "role": .string(node.role), "bounds": bounds,
                "label": .text((node.label ?? node.title).map(SecretRedactor.redact)),
                "focused": node.focused.map(ToolValue.bool) ?? .null
            ]
        }
        let tree = folder.url.appendingPathComponent("accessibility.json")
        try JSONEncoder().encode(nodes).write(to: tree, options: .atomic)
        return [
            "surface": "native", "status": complete ? "observed" : "incomplete",
            "passed": .null, "pid": .int(pid), "window_id": .int(windowID), "image_path": .string(file.path),
            "width": .int(image.pixelsWide), "height": .int(image.pixelsHigh),
            "tree_path": .string(tree.path), "elements": .int(state.elements.count),
            "display_scale": .number(scale), "tree_revision": .int(state.uiTreeRevision), "complete": .bool(complete)
        ]
    }
}
