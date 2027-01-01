import CoreGraphics
import Foundation

/// A part of a picture, in percent of its width and height, counted from the top left.
public struct PictureArea: Equatable, Sendable {
    public let left: Double
    public let top: Double
    public let width: Double
    public let height: Double
}

/// Finds the parts that change between two versions of one scene.
public enum PictureDifference {
    /// Pictures are compared at this width, which is enough to place a button and quick to read.
    private static let comparedWidth = 800
    /// A channel must change by this much of 255. Models repaint every pixel a little.
    private static let smallestChange = 30
    /// A pixel belongs to an area when it changes at least this share of the strongest change. Glow around an area is weaker.
    private static let shareOfStrongest = 0.45
    /// Smaller areas are specks: this share of all pixels.
    private static let smallestArea = 0.0004

    /// The areas that differ, from left to right.
    public static func areas(_ first: CGImage, _ second: CGImage) throws -> [PictureArea] {
        let shape = Double(first.width) / Double(first.height)
        guard abs(shape - Double(second.width) / Double(second.height)) < 0.01 else {
            throw ForgeImageError.differentShapes("\(first.width) x \(first.height)", "\(second.width) x \(second.height)")
        }
        let width = min(comparedWidth, first.width)
        let height = max(1, Int((Double(width) / shape).rounded()))
        let change = zip(try pixels(first, width, height), try pixels(second, width, height)).map { abs(Int($0) - Int($1)) }
        let strengths = (0..<width * height).map { max(change[$0 * 4], change[$0 * 4 + 1], change[$0 * 4 + 2]) }
        let limit = max(smallestChange, Int(Double(strengths.max() ?? 0) * shareOfStrongest))
        return connected(strengths.map { $0 >= limit }, width, height)
            .sorted { ($0.left, $0.top) < ($1.left, $1.top) }
    }

    /// Groups the marked pixels that touch each other.
    private static func connected(_ marked: [Bool], _ width: Int, _ height: Int) -> [PictureArea] {
        var open = marked
        var found: [PictureArea] = []
        for start in open.indices where open[start] {
            open[start] = false
            var waiting = [start], count = 0
            var left = width, right = 0, top = height, bottom = 0
            while let at = waiting.popLast() {
                let x = at % width, y = at / width
                count += 1
                left = min(left, x); right = max(right, x)
                top = min(top, y); bottom = max(bottom, y)
                for nextY in max(0, y - 1)...min(height - 1, y + 1) {
                    for nextX in max(0, x - 1)...min(width - 1, x + 1) where open[nextY * width + nextX] {
                        open[nextY * width + nextX] = false
                        waiting.append(nextY * width + nextX)
                    }
                }
            }
            guard Double(count) >= Double(width * height) * smallestArea else { continue }
            found.append(PictureArea(
                left: percent(left, width), top: percent(top, height),
                width: percent(right - left + 1, width), height: percent(bottom - top + 1, height)))
        }
        return found
    }

    private static func percent(_ value: Int, _ whole: Int) -> Double { Double(value) / Double(whole) * 100 }

    private static func pixels(_ image: CGImage, _ width: Int, _ height: Int) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { memory -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: memory.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { throw ForgeImageError.cannotEncode("compared") }
        return bytes
    }
}
