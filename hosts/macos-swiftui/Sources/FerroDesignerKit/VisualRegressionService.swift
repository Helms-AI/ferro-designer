import Foundation
import CoreGraphics
import ImageIO

// MARK: - Visual Regression Models & Pure-Swift PNG Pixel Comparator

public struct VisualDiffBounds: Codable, Equatable, Sendable {
    public let minX: Int
    public let minY: Int
    public let maxX: Int
    public let maxY: Int

    public init(minX: Int, minY: Int, maxX: Int, maxY: Int) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }
}

public struct VisualDiffMetric: Codable, Equatable, Sendable {
    public let diffPercent: Double
    public let changedPixels: Int
    public let totalPixels: Int
    public let changedBounds: VisualDiffBounds?
    public let passedThreshold: Bool
    public let thresholdPercent: Double

    public init(
        diffPercent: Double,
        changedPixels: Int,
        totalPixels: Int,
        changedBounds: VisualDiffBounds?,
        passedThreshold: Bool,
        thresholdPercent: Double
    ) {
        self.diffPercent = diffPercent
        self.changedPixels = changedPixels
        self.totalPixels = totalPixels
        self.changedBounds = changedBounds
        self.passedThreshold = passedThreshold
        self.thresholdPercent = thresholdPercent
    }
}

public enum VisualRegressionError: Error, LocalizedError, Equatable, Sendable {
    case invalidSnapshotPath(String)

    public var errorDescription: String? {
        switch self {
        case .invalidSnapshotPath(let detail):
            return "Invalid snapshot path: \(detail)"
        }
    }
}

public enum VisualRegressionService {
    private struct DecodedBitmap {
        let width: Int
        let height: Int
        let pixels: [UInt8]
    }

    /// Compares two PNG images pixel-by-pixel using CoreGraphics RGBA8 decoding (zero external dependencies).
    public static func computePixelDiff(
        baselinePNG: Data,
        candidatePNG: Data,
        thresholdPercent: Double = 2.0
    ) -> VisualDiffMetric {
        guard let base = decodeRGBA8(pngData: baselinePNG),
              let cand = decodeRGBA8(pngData: candidatePNG) else {
            return VisualDiffMetric(
                diffPercent: 100.0,
                changedPixels: 1,
                totalPixels: 1,
                changedBounds: VisualDiffBounds(minX: 0, minY: 0, maxX: 0, maxY: 0),
                passedThreshold: false,
                thresholdPercent: thresholdPercent
            )
        }

        let maxWidth = max(base.width, cand.width)
        let maxHeight = max(base.height, cand.height)
        let totalPixels = max(maxWidth * maxHeight, 1)

        var changedPixels = 0
        var minX = Int.max
        var minY = Int.max
        var maxX = -1
        var maxY = -1

        for y in 0..<maxHeight {
            for x in 0..<maxWidth {
                let inBase = (x < base.width && y < base.height)
                let inCand = (x < cand.width && y < cand.height)
                let differs: Bool
                if inBase && inCand {
                    let bIdx = (y * base.width + x) * 4
                    let cIdx = (y * cand.width + x) * 4
                    differs = base.pixels[bIdx] != cand.pixels[cIdx]
                        || base.pixels[bIdx + 1] != cand.pixels[cIdx + 1]
                        || base.pixels[bIdx + 2] != cand.pixels[cIdx + 2]
                        || base.pixels[bIdx + 3] != cand.pixels[cIdx + 3]
                } else {
                    differs = true
                }
                if differs {
                    changedPixels += 1
                    if x < minX { minX = x }
                    if y < minY { minY = y }
                    if x > maxX { maxX = x }
                    if y > maxY { maxY = y }
                }
            }
        }

        let diffPercent = (Double(changedPixels) / Double(totalPixels)) * 100.0
        let bounds: VisualDiffBounds? = changedPixels > 0
            ? VisualDiffBounds(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
            : nil

        return VisualDiffMetric(
            diffPercent: diffPercent,
            changedPixels: changedPixels,
            totalPixels: totalPixels,
            changedBounds: bounds,
            passedThreshold: diffPercent <= thresholdPercent,
            thresholdPercent: thresholdPercent
        )
    }

    /// Saves a release visual baseline PNG under `<bundleURL>/receipts/snapshots/<version>/<name>.png` with strict containment.
    @discardableResult
    public static func saveReleaseSnapshot(
        pngData: Data,
        version: String,
        name: String,
        bundleURL: URL
    ) throws -> URL {
        let cleanVersion = version.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSafeSegment(cleanVersion), isSafeSegment(cleanName) else {
            throw VisualRegressionError.invalidSnapshotPath("version='\(version)' name='\(name)'")
        }

        let snapshotsRoot = bundleURL
            .appendingPathComponent("receipts", isDirectory: true)
            .appendingPathComponent("snapshots", isDirectory: true)
            .resolvingSymlinksInPath()
            .standardizedFileURL

        let versionDir = snapshotsRoot.appendingPathComponent(cleanVersion, isDirectory: true)
        let fileURL = versionDir.appendingPathComponent("\(cleanName).png")
        let ensured = try PathValidator.ensureContained(child: fileURL, within: snapshotsRoot)

        try FileManager.default.createDirectory(
            at: ensured.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try pngData.write(to: ensured, options: .atomic)
        return ensured
    }

    /// Loads the latest release baseline PNG matching `name`, sorted by descending semver.
    public static func loadLatestBaselineSnapshot(name: String, bundleURL: URL) -> (version: String, data: Data)? {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSafeSegment(cleanName) else { return nil }
        let snapshotsRoot = bundleURL
            .appendingPathComponent("receipts", isDirectory: true)
            .appendingPathComponent("snapshots", isDirectory: true)
            .resolvingSymlinksInPath()
            .standardizedFileURL

        for version in listSnapshotVersions(bundleURL: bundleURL) {
            let candidate = snapshotsRoot
                .appendingPathComponent(version, isDirectory: true)
                .appendingPathComponent("\(cleanName).png")
            guard PathValidator.isContained(child: candidate, within: snapshotsRoot),
                  let data = try? Data(contentsOf: candidate) else { continue }
            return (version: version, data: data)
        }
        return nil
    }

    /// Lists snapshot version directory names under `receipts/snapshots/` sorted by descending semver.
    public static func listSnapshotVersions(bundleURL: URL) -> [String] {
        let snapshotsRoot = bundleURL
            .appendingPathComponent("receipts", isDirectory: true)
            .appendingPathComponent("snapshots", isDirectory: true)
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: snapshotsRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let versions = entries.compactMap { url -> String? in
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            return isDir ? url.lastPathComponent : nil
        }

        return versions.sorted { a, b in
            let pa = a.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).split(separator: ".").compactMap { Int($0) }
            let pb = b.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).split(separator: ".").compactMap { Int($0) }
            for i in 0..<max(pa.count, pb.count) {
                let va = i < pa.count ? pa[i] : 0
                let vb = i < pb.count ? pb[i] : 0
                if va != vb { return va > vb }
            }
            return a > b
        }
    }

    // MARK: - Helpers

    private static func isSafeSegment(_ raw: String) -> Bool {
        guard !raw.isEmpty, !raw.contains(".."), !raw.contains("/"), !raw.contains("\\") else { return false }
        return raw.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_" }
    }

    private static func decodeRGBA8(pngData: Data) -> DecodedBitmap? {
        guard let source = CGImageSourceCreateWithData(pngData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }

        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: height * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return DecodedBitmap(width: width, height: height, pixels: buffer)
    }
}
