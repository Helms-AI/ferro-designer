import AppKit
import ImageIO
import UniformTypeIdentifiers

/// An image model, reached through the coding harness that is signed in to it.
public enum ForgeImageModel: String, CaseIterable, Codable, Sendable {
    case astra
    case nanoBanana = "nano-banana"

    public var title: String {
        switch self {
        case .astra: return "Astra 6.3"
        case .nanoBanana: return "Nano Banana"
        }
    }

    /// The harness's name for people, its command and its ID in harness detection.
    public var harnessTitle: String { self == .astra ? "Codex" : "Antigravity" }
    var command: String { self == .astra ? "codex" : "agy" }
    public var harnessID: String { self == .astra ? "codex" : "antigravity" }

    public var strengths: String {
        switch self {
        case .astra: return "Crisp edges, lettering, flat marks and cut-outs; 1536 pixels wide"
        case .nanoBanana: return "Materials, light and product photography; keeps a subject alike across pictures"
        }
    }
}

public enum ForgeImageShape: String, CaseIterable, Codable, Sendable {
    case square, landscape, portrait, wide, tall

    var ratio: String {
        switch self {
        case .square: return "1:1"
        case .landscape: return "3:2"
        case .portrait: return "2:3"
        case .wide: return "16:9"
        case .tall: return "9:16"
        }
    }
}

/// The picture of an `image` asset. The file sits beside the asset's record.
public struct ForgeImage: Codable, Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var model: ForgeImageModel
    public var shape: ForgeImageShape
    /// What the picture was made from: asset IDs and file names.
    public var references: [String]
}

public struct ForgeImageRequest: Sendable {
    public var prompt: String
    public var model: ForgeImageModel
    public var shape: ForgeImageShape
    public var references: [URL]

    public init(prompt: String, model: ForgeImageModel, shape: ForgeImageShape, references: [URL] = []) {
        self.prompt = prompt
        self.model = model
        self.shape = shape
        self.references = references
    }
}

public enum ForgeImageError: Error, LocalizedError, Equatable, Sendable {
    case harnessMissing(ForgeImageModel)
    case harnessFailed(String)
    case noPicture(String)
    case notAPicture(String)
    case timeout
    case cannotEncode(String)
    case noGreenBackground
    case noLight
    case badCrop(String, width: Int, height: Int)
    case differentShapes(String, String)

    public var errorDescription: String? {
        switch self {
        case .harnessMissing(let model): return "\(model.title) needs \(model.harnessTitle), which isn't installed"
        case .harnessFailed(let reason): return "the image could not be made: \(reason)"
        case .noPicture(let reply): return "the model finished without a picture" + (reply.isEmpty ? "" : ": \(reply)")
        case .notAPicture(let name): return "\(name) is not a picture that can be read"
        case .timeout: return "the image took too long; try again"
        case .cannotEncode(let format): return "this Mac cannot write \(format) pictures"
        case .badCrop(let crop, let width, let height):
            return "crop '\(crop)' does not fit; give left,top,width,height in pixels inside this \(width) x \(height) picture"
        case .differentShapes(let first, let second):
            return "one picture is \(first) and the other is \(second); compare two versions of one scene, made with forge_asset_refine"
        case .noLight:
            return "the picture is nowhere brighter than the unlit one; give the lit scene as asset and the same scene with its lights off as unlit"
        case .noGreenBackground:
            return "cut_out needs a picture on a flat green background; ask the model for 'one perfectly flat pure green (#00ff00) background with no shadow'"
        }
    }
}

public protocol ImageGenerating: Sendable {
    func isAvailable(_ model: ForgeImageModel) -> Bool
    func generate(_ request: ForgeImageRequest) async throws -> CGImage
}

/// Asks an installed harness to use its own image tool. The harness works in a new, empty folder.
public struct HarnessImageGenerator: ImageGenerating {
    let processRunner: any ProcessRunning
    /// Where Antigravity keeps the pictures of each conversation.
    let agentPicturesURL: URL
    /// How long to wait for a picture that is still being written when the harness ends.
    let settleSeconds: Double
    let timeoutSeconds: TimeInterval

    public init(processRunner: any ProcessRunning = LiveProcessRunner(), agentPicturesURL: URL? = nil,
                settleSeconds: Double = 60, timeoutSeconds: TimeInterval = 420) {
        self.processRunner = processRunner
        self.agentPicturesURL = agentPicturesURL ?? URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".gemini/antigravity-cli/brain", isDirectory: true)
        self.settleSeconds = settleSeconds
        self.timeoutSeconds = timeoutSeconds
    }

    public func isAvailable(_ model: ForgeImageModel) -> Bool { processRunner.resolveExecutable(model.command) != nil }

    public func generate(_ request: ForgeImageRequest) async throws -> CGImage {
        guard let command = processRunner.resolveExecutable(request.model.command) else {
            throw ForgeImageError.harnessMissing(request.model)
        }
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("ferro-designer-image-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: folder) }
        var references: [String] = []
        for (index, file) in request.references.enumerated() {
            let name = "reference-\(index + 1).png"
            try PictureFile.write(try PictureFile.read(file), to: folder.appendingPathComponent(name), format: .png)
            references.append(name)
        }
        let instruction = Self.instruction(request, references: references)
        switch request.model {
        case .astra:
            let pictures = references.flatMap { ["-i", folder.appendingPathComponent($0).path] }
            let reply = try await run(command, ["exec", "--skip-git-repo-check", "--ephemeral"] + pictures + ["-s", "workspace-write", "-"],
                                      stdin: instruction, in: folder)
            return try await picture(in: folder, excluding: Set(references), reply: reply)
        case .nanoBanana:
            let output = try await run(command, ["--mode", "accept-edits", "--add-dir", folder.path, "--output-format", "json", "-p", instruction],
                                       stdin: nil, in: folder)
            let reply = ToolValue(json: output)
            // The ID becomes a folder name, so it must be a plain UUID.
            guard let id = reply?["conversation_id"]?.textValue, UUID(uuidString: id) != nil else {
                throw ForgeImageError.noPicture("no conversation was reported")
            }
            return try await picture(in: agentPicturesURL.appendingPathComponent(id, isDirectory: true), excluding: [],
                                     reply: reply?["response"]?.textValue ?? "")
        }
    }

    static func instruction(_ request: ForgeImageRequest, references: [String]) -> String {
        var lines = [
            "Use your built-in image generation tool to make exactly one picture. Do not draw it with code.",
            request.model == .astra ? "Save it as out.png in the current directory." : "Wait until the picture is finished.",
            "Aspect ratio: \(request.shape.ratio)."
        ]
        if !references.isEmpty {
            lines.append("Use these pictures in the current directory as references, and keep their subject recognisable: \(references.joined(separator: ", ")).")
        }
        lines += ["", request.prompt, "", "Then reply with one short sentence."]
        return lines.joined(separator: "\n")
    }

    private func run(_ command: String, _ args: [String], stdin: String?, in folder: URL) async throws -> String {
        let result = await processRunner.run(executable: command, args: args, stdinData: stdin.map { Data($0.utf8) }, cwd: folder, timeoutSeconds: timeoutSeconds)
        try Task.checkCancellation()
        if result.timedOut { throw ForgeImageError.timeout }
        guard result.exitCode == 0 else {
            let reason = SecretRedactor.redact(result.stderr.isEmpty ? result.stdout : result.stderr)
            throw ForgeImageError.harnessFailed(String(reason.trimmingCharacters(in: .whitespacesAndNewlines).suffix(400)))
        }
        return result.stdout
    }

    /// The newest readable picture in `folder`. Waits while there is none, because a harness may end first.
    private func picture(in folder: URL, excluding known: Set<String>, reply: String) async throws -> CGImage {
        let deadline = Date().addingTimeInterval(settleSeconds)
        repeat {
            let files = (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)) ?? []
            let newest = files
                .filter { ["png", "jpg", "jpeg", "webp"].contains($0.pathExtension.lowercased()) && !known.contains($0.lastPathComponent) }
                .sorted { Self.changed($0) > Self.changed($1) }
            for file in newest { if let image = try? PictureFile.read(file) { return image } }
            try await Task.sleep(nanoseconds: 100_000_000)
        } while Date() < deadline
        throw ForgeImageError.noPicture(String(SecretRedactor.redact(reply).suffix(300)))
    }

    private static func changed(_ file: URL) -> Date {
        (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
    }
}

public enum PictureFormat: String, CaseIterable, Sendable {
    case png, jpg, avif

    init?(fileExtension: String) {
        let name = fileExtension.lowercased()
        self.init(rawValue: name == "jpeg" ? "jpg" : name)
    }

    var type: UTType? {
        switch self {
        case .png: return .png
        case .jpg: return .jpeg
        case .avif: return UTType("public.avif")
        }
    }
}

public enum PictureFile {
    static let maxPixels = 64_000_000

    /// The data is read first, so the picture stays usable after its file is deleted.
    public static func read(_ file: URL) throws -> CGImage {
        guard let data = try? Data(contentsOf: file), let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width * height <= maxPixels,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw ForgeImageError.notAPicture(file.lastPathComponent) }
        return image
    }

    /// Writes `image`, made smaller when it is wider than `width`. Only the pixels are kept, not the source's metadata.
    public static func write(_ image: CGImage, to file: URL, format: PictureFormat, width: Int? = nil) throws {
        let sized = width.flatMap { $0 < image.width ? scaled(image, width: $0) : nil } ?? image
        let data = NSMutableData()
        guard let type = format.type, let target = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            throw ForgeImageError.cannotEncode(format.rawValue)
        }
        CGImageDestinationAddImage(target, sized, [kCGImageDestinationLossyCompressionQuality: format == .avif ? 0.62 : 0.84] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw ForgeImageError.cannotEncode(format.rawValue) }
        try (data as Data).write(to: file, options: .atomic)
    }

    /// Cuts out the part named by `crop`: left, top, width and height in the picture's own pixels.
    public static func cropped(_ image: CGImage, to crop: String) throws -> CGImage {
        let numbers = crop.split(separator: ",", omittingEmptySubsequences: false).map { Int($0.trimmingCharacters(in: .whitespaces)) }
        let whole = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard numbers.count == 4, let left = numbers[0], let top = numbers[1], let width = numbers[2], let height = numbers[3],
              width > 0, height > 0, whole.contains(CGRect(x: left, y: top, width: width, height: height)),
              let part = image.cropping(to: CGRect(x: left, y: top, width: width, height: height)) else {
            throw ForgeImageError.badCrop(crop, width: image.width, height: image.height)
        }
        return part
    }

    /// Takes the subject off a flat green background, and trims the empty space around it.
    public static func cutOut(_ image: CGImage) throws -> CGImage {
        let width = image.width, height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let memory = context.data else { throw ForgeImageError.cannotEncode("transparent") }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = memory.bindMemory(to: UInt8.self, capacity: width * height * 4)
        /// How much greener a pixel is than a neutral one. Steel is about 0, and the background about 255.
        func excess(_ at: Int) -> Int { Int(pixels[at + 1]) - max(Int(pixels[at]), Int(pixels[at + 2])) }
        let corners = [0, width - 1, (height - 1) * width, height * width - 1]
        guard corners.filter({ excess($0 * 4) > 120 }).count >= 3 else { throw ForgeImageError.noGreenBackground }

        var left = width, right = -1, top = height, bottom = -1
        for y in 0..<height {
            for x in 0..<width {
                let at = (y * width + x) * 4
                let green = excess(at)
                let alpha = min(255, max(0, 255 - (green - 18) * 255 / 170))
                // The green that the background reflects on the subject goes as well.
                if green > 0 { pixels[at + 1] = max(pixels[at], pixels[at + 2]) }
                for channel in 0..<3 { pixels[at + channel] = UInt8(Int(pixels[at + channel]) * alpha / 255) }
                pixels[at + 3] = UInt8(alpha)
                guard alpha > 40 else { continue }
                left = min(left, x); right = max(right, x)
                top = min(top, y); bottom = max(bottom, y)
            }
        }
        guard right >= left, bottom >= top,
              let cut = context.makeImage()?.cropping(to: CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)) else {
            throw ForgeImageError.noGreenBackground
        }
        return cut
    }

    public static func scaled(_ image: CGImage, width: Int) -> CGImage? {
        let height = max(1, Int((Double(image.height) * Double(width) / Double(image.width)).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
