import CoreGraphics
import Foundation

/// The contrast of words against the picture behind them.
enum TextGround {
    /// A line of text on the page, in CSS pixels.
    struct Box: Decodable, Equatable { let x: Double; let y: Double; let width: Double; let height: Double }

    static func luminance(_ red: Double, _ green: Double, _ blue: Double) -> Double {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    private static func span(_ start: Double, _ length: Double, _ scale: Double, limit: Int) -> Range<Int> {
        let from = min(limit, max(0, Int(start * scale)))
        return from..<max(from, min(limit, Int((start + length) * scale)))
    }

    /// The line that is hardest to read, as its place in the list of boxes.
    struct Lowest: Equatable { let ratio: Double; let box: Int }

    /// `ink` is red, green, blue and opacity, from 0 to 1. The lowest 0.5% of each line is left out, as single bright specks do not hide a letter.
    static func lowestContrast(ink: [Double], on picture: CGImage, boxes: [Box], pageWidth: Int) -> Lowest? {
        guard ink.count == 4, pageWidth > 0 else { return nil }
        let width = picture.width, height = picture.height, scale = Double(width) / Double(pageWidth)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var lowest: Lowest?
        for (index, box) in boxes.enumerated() {
            var ratios: [Double] = []
            let columns = span(box.x, box.width, scale, limit: width)
            let rows = span(box.y, box.height, scale, limit: height)
            for y in rows {
                for x in columns {
                    let at = (y * width + x) * 4
                    let ground = (0..<3).map { Double(bytes[at + $0]) / 255 }
                    let seen = (0..<3).map { ink[$0] * ink[3] + ground[$0] * (1 - ink[3]) }
                    let a = luminance(seen[0], seen[1], seen[2]), b = luminance(ground[0], ground[1], ground[2])
                    ratios.append((max(a, b) + 0.05) / (min(a, b) + 0.05))
                }
            }
            guard !ratios.isEmpty else { continue }
            ratios.sort()
            let ratio = ratios[ratios.count / 200]
            if ratio < lowest?.ratio ?? .infinity { lowest = Lowest(ratio: ratio, box: index) }
        }
        return lowest
    }
}
