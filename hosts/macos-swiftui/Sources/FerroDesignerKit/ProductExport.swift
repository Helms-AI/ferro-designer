import AppKit

enum ProductDestination: String, CaseIterable, Codable, Sendable { case web, native, icons }

struct ProductAsset: Codable, Sendable {
    let path: String
    let destination: ProductDestination
    let digest: String
    let width: Int?
    let height: Int?
}

@MainActor
struct ProductExport {
    let identity: ProductIdentity
    let board: ProductBoard?

    struct File {
        let asset: ProductAsset
        let bytes: Data

        init(_ destination: ProductDestination, _ path: String, _ data: Data, width: Int? = nil, height: Int? = nil) {
            asset = ProductAsset(path: destination.rawValue + "/" + path, destination: destination,
                                 digest: HandoffFile.hash(data), width: width, height: height)
            bytes = data
        }
    }

    private struct Catalog: Encodable {
        struct Entry: Encodable {
            struct Appearance: Encodable {
                let appearance = "luminosity"
                let value = "dark"
            }
            let filename: String
            let idiom: String
            let size: String?
            let scale: String
            var appearances: [Appearance]?
        }
        struct Info: Encodable {
            let version = 1
            let author = "Ferro Designer"
        }
        let info = Info()
        let images: [Entry]?
    }

    func files() throws -> [File] {
        var result: [File] = []
        let catalog = "Assets.xcassets/"
        let imageSet = catalog + "Brand.imageset/"
        let appIcon = catalog + "AppIcon.appiconset/"
        func addCatalog(_ path: String, entries: [Catalog.Entry]? = nil) throws {
            let data = try ToolValue(encoding: Catalog(images: entries)).jsonString
            result.append(File(.native, path + "Contents.json", Data(data.utf8)))
        }
        try addCatalog(catalog)
        var symbols: [Catalog.Entry] = []
        for (name, drawing) in [("light", identity.light), ("dark", identity.dark)] {
            let suffix = drawing.vector ? ".svg" : ".png"
            result.append(File(.web, "mark-" + name + suffix, drawing.source))
            for size in [16, 32, 128] {
                let bytes = try render(drawing, width: size)
                result.append(File(.icons, "\(name)-\(size).png", bytes, width: size, height: size))
                if size == 32 && name == "light" {
                    result.append(File(.web, "favicon.png", bytes, width: size, height: size))
                }
            }
            for scale in [1, 2] {
                let size = 128 * scale
                let bytes = try render(drawing, width: size)
                let file = "\(name)-\(scale)x.png"
                result.append(File(.web, "hero-" + file, bytes, width: size, height: size))
                result.append(File(.native, imageSet + file, bytes, width: size, height: size))
                symbols.append(Catalog.Entry(filename: file, idiom: "universal", size: nil, scale: "\(scale)x",
                                             appearances: name == "dark" ? [.init()] : nil))
            }
            let social = try render(drawing, width: 1200, height: 630)
            result.append(File(.web, "social-\(name).png", social, width: 1200, height: 630))
        }
        try addCatalog(imageSet, entries: symbols)
        var icons: [Catalog.Entry] = []
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let pixels = points * scale
                let name = "icon-\(points)-\(scale)x.png"
                let bytes = try render(identity.light, width: pixels)
                result.append(File(.native, appIcon + name, bytes, width: pixels, height: pixels))
                icons.append(Catalog.Entry(filename: name, idiom: "mac", size: "\(points)x\(points)", scale: "\(scale)x"))
            }
        }
        try addCatalog(appIcon, entries: icons)
        result.append(File(.web, "index.html", Data(website.utf8)))
        result.append(File(.native, "Welcome.swift", Data(welcome.utf8)))
        return result
    }

    private func render(_ drawing: ProductIdentity.Drawing, width: Int, height: Int? = nil) throws -> Data {
        let target = CGSize(width: width, height: height ?? width)
        let rendered = StudioStore.draw(target) { size in
            let frame = CGRect(origin: .zero, size: size)
            let image = drawing.image
            let edge = height == nil ? size.width : 256
            let scale = edge / max(image.size.width, image.size.height)
            let w = image.size.width * scale, h = image.size.height * scale
            var center = frame.midX
            if height != nil {
                Self.color(drawing.theme.canvas).setFill()
                NSBezierPath(rect: frame).fill()
                center = 240
                let name = identity.revision.name as NSString
                let font = NSFont.systemFont(ofSize: 88, weight: .semibold)
                let desired = name.size(withAttributes: [.font: font]).width
                let fit = NSFont.systemFont(ofSize: 88 * min(1, 720 / max(1, desired)), weight: .semibold)
                let textHeight = name.size(withAttributes: [.font: fit]).height
                name.draw(at: CGPoint(x: 406, y: frame.midY - textHeight / 2),
                          withAttributes: [.font: fit, .foregroundColor: Self.color(drawing.theme.ink)])
            }
            image.draw(in: CGRect(x: center - w / 2, y: frame.midY - h / 2, width: w, height: h))
        }
        guard let rendered, rendered.width == width, rendered.height == (height ?? width),
              let encoded = NSBitmapImageRep(cgImage: rendered).representation(using: .png, properties: [:]) else {
            throw StudioToolError.failed("Could not render the brand at \(width) pixels.")
        }
        return encoded
    }

    private static func color(_ hex: String) -> NSColor {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        return NSColor(srgbRed: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
                       blue: CGFloat(value & 255) / 255, alpha: 1)
    }

    private var website: String {
        let revision = identity.revision
        let name = (board?.headline ?? revision.name).replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        return """
        <!doctype html><html lang="en"><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <title>\(name)</title><link rel="icon" href="favicon.png">
        <style>
        :root {color-scheme: light dark}
        body {margin:0;color:light-dark(\(revision.light.ink),\(revision.dark.ink));background:light-dark(\(revision.light.canvas),\(revision.dark.canvas));font:18px/1.5 system-ui}
        main {min-height:100vh;padding:24px;box-sizing:border-box;display:grid;place-content:center;justify-items:center;text-align:center}
        h1 {font-size:clamp(36px,8vw,72px);line-height:1.1;margin:24px 0;letter-spacing:-.04em;overflow-wrap:anywhere}
        button {font:inherit;color:inherit;background:none;border:1px solid currentColor;border-radius:6px;padding:9px 20px}
        :focus-visible {outline:3px solid currentColor;outline-offset:5px}
        </style>
        <main><picture><source media="(prefers-color-scheme:dark)" srcset="hero-dark-1x.png 1x, hero-dark-2x.png 2x">
        <img alt="" width="128" height="128" src="hero-light-1x.png" srcset="hero-light-2x.png 2x"></picture>
        <h1 tabindex="-1">\(name)</h1><button>Explore applications</button></main>
        <script>
        const title=document.querySelector('h1'), action=document.querySelector('button'), initial=title.textContent;
        action.addEventListener('click',()=>{
          const home=action.textContent==='Explore applications';
          title.textContent=home?'Native applications':initial;
          action.textContent=home?'Back':'Explore applications';
          title.focus();
        });
        </script></html>
        """
    }

    private var welcome: String {
        """
        import SwiftUI

        struct ProductWelcome: View {
            @State private var showingApplications = false
            @AccessibilityFocusState private var headingFocused: Bool

            var body: some View {
                GeometryReader { proxy in
                    let compact = proxy.size.width < 520 || proxy.size.height < 380
                    VStack(spacing: compact ? 16 : 24) {
                        Image("Brand").resizable().scaledToFit().frame(width: compact ? 72 : 128, height: compact ? 72 : 128)
                            .accessibilityHidden(true)
                        Text(showingApplications ? "Native applications" : \(String(reflecting: board?.headline ?? identity.revision.name)))
                            .font(compact ? .title : .largeTitle).fontWeight(.semibold)
                            .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                            .accessibilityFocused($headingFocused)
                        Button(showingApplications ? "Back" : "Explore applications") {
                            showingApplications.toggle()
                            headingFocused = true
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        """
    }
}
