import AppKit

/// One captured moment and the words printed above it.
public struct CaptureFrame {
    public let image: CGImage
    public let label: String

    public init(image: CGImage, label: String) {
        self.image = image
        self.label = label
    }
}

/// Puts captured frames in one image, in reading order.
public enum CaptureSheet {
    static let gap = 12
    static let labelHeight = 26

    /// The columns that bring the sheet closest to a square with few empty places, so that each frame stays large.
    static func columns(count: Int, frame: CGSize) -> Int {
        guard count > 1, frame.width > 0, frame.height > 0 else { return 1 }
        return (1...count).min { first, second in
            func stretch(_ columns: Int) -> Double {
                let rows = (count + columns - 1) / columns
                let empty = Double(columns * rows - count) / Double(count)
                let shape: Double = Double(columns) * Double(frame.width) / (Double(rows) * Double(frame.height))
                return abs(Foundation.log(shape)) + empty
            }
            return stretch(first) < stretch(second)
        } ?? 1
    }

    public static func compose(_ frames: [CaptureFrame]) -> CGImage? {
        guard let first = frames.first?.image else { return nil }
        guard frames.count > 1 else { return first }
        if frames.contains(where: { $0.image.width != first.width || $0.image.height != first.height }) { return composeMixed(frames) }
        let columns = columns(count: frames.count, frame: CGSize(width: first.width, height: first.height))
        let rows = (frames.count + columns - 1) / columns
        let cell = CGSize(width: first.width + gap, height: first.height + gap + labelHeight)
        let size = CGSize(width: Int(cell.width) * columns + gap, height: Int(cell.height) * rows + gap)
        guard let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 0.13, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.white
        ]
        for (index, frame) in frames.enumerated() {
            let x = Double(gap + (index % columns) * Int(cell.width))
            let top = Double(Int(size.height) - gap - (index / columns) * Int(cell.height))
            (frame.label as NSString).draw(at: NSPoint(x: x, y: top - Double(labelHeight) + 5), withAttributes: style)
            context.draw(frame.image, in: CGRect(
                x: x, y: top - Double(labelHeight + first.height), width: Double(first.width), height: Double(first.height)))
        }
        return context.makeImage()
    }
}

extension CaptureSheet {
    static let mixedWidth = 1824

    /// Where pictures of different sizes go: in rows from the left, each with its label above. Counted from the top.
    static func places(for sizes: [CGSize]) -> [CGRect] {
        var x = Double(gap), y = Double(gap), row = 0.0
        return sizes.map { size in
            if x > Double(gap), x + Double(size.width) + Double(gap) > Double(mixedWidth) {
                x = Double(gap)
                y += row
                row = 0
            }
            defer {
                x += Double(size.width) + Double(gap)
                row = max(row, Double(size.height) + Double(gap + labelHeight))
            }
            return CGRect(x: x, y: y + Double(labelHeight), width: Double(size.width), height: Double(size.height))
        }
    }

    private static func composeMixed(_ frames: [CaptureFrame]) -> CGImage? {
        let places = places(for: frames.map { CGSize(width: $0.image.width, height: $0.image.height) })
        let width = Int(places.map(\.maxX).max() ?? 0) + gap, height = Int(places.map(\.maxY).max() ?? 0) + gap
        return StudioStore.draw(CGSize(width: width, height: height)) { _ in
            guard let canvas = NSGraphicsContext.current?.cgContext else { return }
            canvas.setFillColor(CGColor(gray: 0.13, alpha: 1))
            canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
            for (frame, place) in zip(frames, places) {
                let bottom = Double(height) - Double(place.maxY)
                canvas.draw(frame.image, in: CGRect(x: Double(place.minX), y: bottom, width: Double(place.width), height: Double(place.height)))
                (frame.label as NSString).draw(at: NSPoint(x: Double(place.minX), y: bottom + Double(place.height) + 5), withAttributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.white
                ])
            }
        }
    }
}

/// Images that a tool result names. MCP clients receive them as pictures, not only as paths.
public enum ToolImages {
    public static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-designer-captures", isDirectory: true)
    static let maxBytes = 5 * 1024 * 1024

    static func save(_ image: CGImage) throws -> URL {
        guard let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.86]) else {
            throw StudioToolError.failed("the image could not be encoded")
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = folder.appendingPathComponent("\(UUID().uuidString).jpg")
        try jpeg.write(to: file, options: .atomic)
        return file
    }

    /// The pictures in a result as base64. Only files in `folder` are read, so a result
    /// that repeats text from a page cannot name another file.
    public static func attachments(in resultJSON: String) -> [(mimeType: String, base64: String)] {
        guard let images = ToolValue(json: resultJSON)?["images"]?.arrayValue else { return [] }
        return images.compactMap { item in
            guard let path = item["path"]?.textValue else { return nil }
            let file = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
            let home = folder.resolvingSymlinksInPath().standardizedFileURL
            guard file.deletingLastPathComponent().path == home.path, file.pathExtension == "jpg",
                  let data = try? Data(contentsOf: file), data.count <= maxBytes else { return nil }
            return ("image/jpeg", data.base64EncodedString())
        }
    }
}
