import Foundation

// MARK: - Live Harness-Generated Asset Models

public enum ForgePrimitiveShape: String, Codable, Equatable, Sendable {
    case box
    case sphere
    case cylinder
    case cone
    case torus
    case pyramid
    case capsule
    case plane
}

public struct ForgeScenePart: Codable, Equatable, Sendable {
    public var name: String
    public var shape: ForgePrimitiveShape
    public var width: Double
    public var height: Double
    public var length: Double
    public var radius: Double
    public var position: [Double]
    public var rotationDeg: [Double]
    public var colorHex: String
    public var metalness: Double
    public var roughness: Double
    public var emissiveHex: String?
    public var emissiveIntensity: Double
    public var chamfer: Double
    public var opacity: Double

    public init(
        name: String = "part",
        shape: ForgePrimitiveShape = .box,
        width: Double = 1.0,
        height: Double = 1.0,
        length: Double = 1.0,
        radius: Double = 0.5,
        position: [Double] = [0, 0, 0],
        rotationDeg: [Double] = [0, 0, 0],
        colorHex: String = "#2a3140",
        metalness: Double = 0.72,
        roughness: Double = 0.28,
        emissiveHex: String? = nil,
        emissiveIntensity: Double = 0.0,
        chamfer: Double = 0.06,
        opacity: Double = 1.0
    ) {
        self.name = name
        self.shape = shape
        self.width = width
        self.height = height
        self.length = length
        self.radius = radius
        self.position = position
        self.rotationDeg = rotationDeg
        self.colorHex = colorHex
        self.metalness = metalness
        self.roughness = roughness
        self.emissiveHex = emissiveHex
        self.emissiveIntensity = emissiveIntensity
        self.chamfer = chamfer
        self.opacity = opacity
    }

    private enum CodingKeys: String, CodingKey {
        case name, shape, width, height, length, radius, position, rotationDeg
        case colorHex, metalness, roughness, emissiveHex, emissiveIntensity, chamfer, opacity
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = (try? c.decode(String.self, forKey: .name)) ?? "part"
        let shapeStr = (try? c.decode(String.self, forKey: .shape))?.lowercased() ?? "box"
        self.shape = ForgePrimitiveShape(rawValue: shapeStr) ?? .box
        self.width = (try? c.decode(Double.self, forKey: .width)) ?? 1.0
        self.height = (try? c.decode(Double.self, forKey: .height)) ?? 1.0
        self.length = (try? c.decode(Double.self, forKey: .length)) ?? 1.0
        self.radius = (try? c.decode(Double.self, forKey: .radius)) ?? 0.5
        self.position = (try? c.decode([Double].self, forKey: .position)) ?? [0, 0, 0]
        self.rotationDeg = (try? c.decode([Double].self, forKey: .rotationDeg)) ?? [0, 0, 0]
        self.colorHex = (try? c.decode(String.self, forKey: .colorHex)) ?? "#2a3140"
        self.metalness = (try? c.decode(Double.self, forKey: .metalness)) ?? 0.72
        self.roughness = (try? c.decode(Double.self, forKey: .roughness)) ?? 0.28
        self.emissiveHex = try? c.decodeIfPresent(String.self, forKey: .emissiveHex)
        self.emissiveIntensity = (try? c.decode(Double.self, forKey: .emissiveIntensity)) ?? 0.0
        self.chamfer = (try? c.decode(Double.self, forKey: .chamfer)) ?? 0.06
        self.opacity = (try? c.decode(Double.self, forKey: .opacity)) ?? 1.0
    }
}

public struct ForgeSceneSpec: Codable, Equatable, Sendable {
    public var cameraPosition: [Double]
    public var autoRotate: Bool
    public var parts: [ForgeScenePart]

    public init(cameraPosition: [Double] = [4.2, 2.8, 4.8], autoRotate: Bool = true, parts: [ForgeScenePart]) {
        self.cameraPosition = cameraPosition
        self.autoRotate = autoRotate
        self.parts = parts
    }

    private enum CodingKeys: String, CodingKey {
        case cameraPosition, autoRotate, parts
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.cameraPosition = (try? c.decode([Double].self, forKey: .cameraPosition)) ?? [4.2, 2.8, 4.8]
        self.autoRotate = (try? c.decode(Bool.self, forKey: .autoRotate)) ?? true
        self.parts = (try? c.decode([ForgeScenePart].self, forKey: .parts)) ?? []
    }
}

public enum ForgeAssetKind: String, Codable, Equatable, Sendable {
    case scene3d
    case visual2d
}

public struct ForgeAsset: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var prompt: String
    public var title: String
    public var summary: String
    public var providerLabel: String
    public var kind: ForgeAssetKind
    public var scene3d: ForgeSceneSpec?
    public var svgOrHtml: String?

    public init(
        id: String = UUID().uuidString,
        prompt: String,
        title: String,
        summary: String,
        providerLabel: String,
        kind: ForgeAssetKind,
        scene3d: ForgeSceneSpec? = nil,
        svgOrHtml: String? = nil
    ) {
        self.id = id
        self.prompt = prompt
        self.title = title
        self.summary = summary
        self.providerLabel = providerLabel
        self.kind = kind
        self.scene3d = scene3d
        self.svgOrHtml = svgOrHtml
    }

    public static func starterShowcase(palette: ThemePalette) -> ForgeAsset {
        let accent = palette.accent.hexString
        let body = palette.isDark ? "#232a38" : "#cbd5e1"
        let trim = palette.isDark ? "#333d52" : "#94a3b8"
        return ForgeAsset(
            id: "starter-showcase",
            prompt: "Brushed titanium drive enclosure with glowing accent seam",
            title: "Titanium Drive Enclosure",
            summary: "Starter studio object ready to iterate on or replace from chat.",
            providerLabel: "Studio Default",
            kind: .scene3d,
            scene3d: ForgeSceneSpec(
                cameraPosition: [4.0, 2.6, 4.6],
                autoRotate: true,
                parts: [
                    ForgeScenePart(name: "lower_chassis", shape: .box, width: 2.8, height: 0.24, length: 1.9, position: [0, -0.22, 0], colorHex: body, metalness: 0.82, roughness: 0.26, chamfer: 0.08),
                    ForgeScenePart(name: "accent_seam", shape: .box, width: 2.84, height: 0.07, length: 1.94, position: [0, 0, 0], colorHex: accent, metalness: 0.2, roughness: 0.22, emissiveHex: accent, emissiveIntensity: 1.35, chamfer: 0.03),
                    ForgeScenePart(name: "upper_shell", shape: .box, width: 2.76, height: 0.28, length: 1.86, position: [0, 0.22, 0], colorHex: body, metalness: 0.86, roughness: 0.22, chamfer: 0.09),
                    ForgeScenePart(name: "port_collar", shape: .box, width: 0.52, height: 0.14, length: 0.08, position: [0, 0.22, 0.94], colorHex: trim, metalness: 0.9, roughness: 0.18, chamfer: 0.02),
                    ForgeScenePart(name: "status_led", shape: .sphere, radius: 0.045, position: [1.05, 0.23, 0.94], colorHex: accent, metalness: 0.1, roughness: 0.2, emissiveHex: accent, emissiveIntensity: 1.8)
                ]
            )
        )
    }
}

public struct ForgeAssetPayload: Codable, Sendable {
    public var kind: String?
    public var title: String?
    public var summary: String?
    public var scene3d: ForgeSceneSpec?
    public var svg: String?
}

// MARK: - Asset Generator Contract & Live Installed-Harness Runner

public protocol AssetGenerating: Sendable {
    func generate(
        prompt: String,
        modelID: String,
        providerLabel: String,
        palette: ThemePalette,
        currentAsset: ForgeAsset?
    ) async -> ForgeAsset
}

public struct LiveHarnessAssetGenerator: AssetGenerating, Sendable {
    public init() {}

    public func generate(
        prompt: String,
        modelID: String,
        providerLabel: String,
        palette: ThemePalette,
        currentAsset: ForgeAsset?
    ) async -> ForgeAsset {
        let instruction = Self.buildInstruction(prompt: prompt, palette: palette, currentAsset: currentAsset)
        let raw = await Task.detached(priority: .userInitiated) {
            Self.invokeInstalledHarness(modelID: modelID, instruction: instruction)
        }.value

        if let raw,
           let parsed = Self.decodePayload(from: raw, prompt: prompt, providerLabel: providerLabel) {
            return parsed
        }
        return Self.synthesizeFallbackAsset(prompt: prompt, providerLabel: "\(providerLabel) · Local Synth", palette: palette)
    }

    public static func buildInstruction(prompt: String, palette: ThemePalette, currentAsset: ForgeAsset?) -> String {
        var contextBlock = ""
        if let currentAsset {
            contextBlock = "\nCurrent displayed object: title=\"\(currentAsset.title)\", kind=\"\(currentAsset.kind.rawValue)\". Modify or replace it as requested."
        }
        return """
        You are generating an asset for a live interactive design viewer.
        Respond with ONLY a single raw JSON object (no markdown fences, no commentary).
        Use palette accent \(palette.accent.hexString) and background harmony for \(palette.isDark ? "dark" : "light") theme (\(palette.bgCanvas.hexString)).\(contextBlock)

        For 3D objects, hardware, architecture, vehicles, furniture, characters, or spatial scenes, return:
        {"kind":"scene3d","title":"Short Title","summary":"One concise sentence","scene3d":{"cameraPosition":[4.2,2.8,4.8],"autoRotate":true,"parts":[{"name":"body","shape":"box","width":2.0,"height":0.6,"length":1.4,"radius":0.5,"position":[0,0,0],"rotationDeg":[0,0,0],"colorHex":"#2a3140","metalness":0.75,"roughness":0.28,"emissiveHex":null,"emissiveIntensity":0.0,"chamfer":0.08,"opacity":1.0}]}}
        Allowed shapes: box, sphere, cylinder, cone, torus, pyramid, capsule, plane. Include 4 to 16 well-proportioned parts.

        For 2D illustrations, logos, icons, UI mockups, screens, posters, or diagrams, return:
        {"kind":"visual2d","title":"Short Title","summary":"One concise sentence","svg":"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 960 600'>...</svg>"}

        User request: \(prompt)
        """
    }

    public static func decodePayload(from raw: String, prompt: String, providerLabel: String) -> ForgeAsset? {
        guard let jsonString = extractOutermostJSONObject(from: raw),
              let data = jsonString.data(using: .utf8),
              let payload = try? JSONDecoder().decode(ForgeAssetPayload.self, from: data) else {
            return nil
        }

        let title = (payload.title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? String(prompt.prefix(40))
        let summary = (payload.summary?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? "Generated live from your prompt."
        let kindStr = (payload.kind ?? "").lowercased()

        if kindStr == "visual2d" || (payload.svg?.contains("<svg") == true && (payload.scene3d?.parts.isEmpty ?? true)) {
            guard let svg = payload.svg, svg.contains("<svg") else { return nil }
            return ForgeAsset(
                prompt: prompt,
                title: title,
                summary: summary,
                providerLabel: providerLabel,
                kind: .visual2d,
                scene3d: nil,
                svgOrHtml: svg
            )
        }

        guard let spec = payload.scene3d, !spec.parts.isEmpty else { return nil }
        return ForgeAsset(
            prompt: prompt,
            title: title,
            summary: summary,
            providerLabel: providerLabel,
            kind: .scene3d,
            scene3d: spec,
            svgOrHtml: nil
        )
    }

    public static func extractOutermostJSONObject(from text: String) -> String? {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            let lines = cleaned.split(separator: "\n", omittingEmptySubsequences: false)
            if lines.count >= 2 {
                cleaned = lines.dropFirst().joined(separator: "\n")
                if let endFence = cleaned.range(of: "```", options: .backwards) {
                    cleaned = String(cleaned[..<endFence.lowerBound])
                }
            }
        }
        guard let first = cleaned.firstIndex(of: "{"),
              let last = cleaned.lastIndex(of: "}"),
              first <= last else {
            return nil
        }
        return String(cleaned[first...last])
    }

    public static func synthesizeFallbackAsset(prompt: String, providerLabel: String, palette: ThemePalette) -> ForgeAsset {
        let lower = prompt.lowercased()
        let accent = palette.accent.hexString
        let metal = palette.isDark ? "#283040" : "#cbd5e1"
        let darkTrim = palette.isDark ? "#171c26" : "#64748b"
        let title = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let shortTitle = title.isEmpty ? "Generated Object" : String(title.prefix(36))

        let wants2D = ["logo", "icon", "svg", "poster", "banner", "ui ", "mockup", "screen", "card", "dashboard", "landing"].contains { lower.contains($0) }
        if wants2D {
            let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 960 600">
              <defs>
                <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
                  <stop offset="0%" stop-color="\(palette.bgCanvas.hexString)"/>
                  <stop offset="100%" stop-color="\(palette.bgElevated.hexString)"/>
                </linearGradient>
                <linearGradient id="acc" x1="0" y1="0" x2="1" y2="1">
                  <stop offset="0%" stop-color="\(accent)"/>
                  <stop offset="100%" stop-color="#f97316"/>
                </linearGradient>
              </defs>
              <rect width="960" height="600" fill="url(#bg)"/>
              <rect x="140" y="96" width="680" height="408" rx="22" fill="\(palette.bgSurface.hexString)" stroke="\(palette.borderSubtle.hexString)" stroke-width="2"/>
              <circle cx="480" cy="272" r="96" fill="none" stroke="url(#acc)" stroke-width="8"/>
              <path d="M432 320 C442 230, 502 220, 528 220" fill="none" stroke="\(palette.textPrimary.hexString)" stroke-width="8" stroke-linecap="round"/>
              <circle cx="528" cy="220" r="10" fill="\(accent)"/>
              <text x="480" y="422" text-anchor="middle" font-family="-apple-system,sans-serif" font-size="26" font-weight="700" fill="\(palette.textPrimary.hexString)">\(escapeXML(shortTitle))</text>
              <text x="480" y="454" text-anchor="middle" font-family="ui-monospace,monospace" font-size="13" fill="\(palette.textSecondary.hexString)">\(escapeXML(providerLabel))</text>
            </svg>
            """
            return ForgeAsset(prompt: prompt, title: shortTitle, summary: "2D vector visual rendered in the live viewer.", providerLabel: providerLabel, kind: .visual2d, svgOrHtml: svg)
        }

        if lower.contains("lamp") || lower.contains("light") || lower.contains("desk") {
            return ForgeAsset(
                prompt: prompt, title: shortTitle,
                summary: "Architectural 3D lamp with weighted base, articulated arm, and warm emissive diffuser.",
                providerLabel: providerLabel, kind: .scene3d,
                scene3d: ForgeSceneSpec(cameraPosition: [4.0, 2.8, 4.6], autoRotate: true, parts: [
                    ForgeScenePart(name: "base", shape: .cylinder, height: 0.16, radius: 0.85, position: [0, -1.1, 0], colorHex: metal, metalness: 0.88, roughness: 0.24),
                    ForgeScenePart(name: "lower_arm", shape: .cylinder, height: 1.5, radius: 0.06, position: [-0.25, -0.35, 0], rotationDeg: [0, 0, -16], colorHex: metal, metalness: 0.9, roughness: 0.2),
                    ForgeScenePart(name: "upper_arm", shape: .cylinder, height: 1.2, radius: 0.055, position: [0.15, 0.72, 0], rotationDeg: [0, 0, 32], colorHex: metal, metalness: 0.9, roughness: 0.2),
                    ForgeScenePart(name: "joint", shape: .sphere, radius: 0.11, position: [-0.46, 0.35, 0], colorHex: accent, metalness: 0.4, roughness: 0.3, emissiveHex: accent, emissiveIntensity: 0.5),
                    ForgeScenePart(name: "shade", shape: .cone, height: 0.55, radius: 0.48, position: [0.62, 1.05, 0], rotationDeg: [0, 0, 12], colorHex: darkTrim, metalness: 0.7, roughness: 0.35),
                    ForgeScenePart(name: "bulb", shape: .sphere, radius: 0.18, position: [0.58, 0.84, 0], colorHex: "#fef3c7", metalness: 0.0, roughness: 0.1, emissiveHex: "#fbbf24", emissiveIntensity: 1.8)
                ])
            )
        }

        if lower.contains("chair") || lower.contains("seat") || lower.contains("sofa") {
            return ForgeAsset(
                prompt: prompt, title: shortTitle,
                summary: "Sculpted modern lounge chair with angled steel legs and cushioned shell.",
                providerLabel: providerLabel, kind: .scene3d,
                scene3d: ForgeSceneSpec(cameraPosition: [4.0, 2.4, 4.4], autoRotate: true, parts: [
                    ForgeScenePart(name: "seat", shape: .box, width: 1.6, height: 0.22, length: 1.5, position: [0, -0.1, 0], colorHex: metal, metalness: 0.2, roughness: 0.78, chamfer: 0.1),
                    ForgeScenePart(name: "back", shape: .box, width: 1.6, height: 1.35, length: 0.2, position: [0, 0.62, -0.68], rotationDeg: [-14, 0, 0], colorHex: metal, metalness: 0.2, roughness: 0.78, chamfer: 0.1),
                    ForgeScenePart(name: "accent_cushion", shape: .box, width: 1.25, height: 0.16, length: 0.9, position: [0, 0.08, 0.12], colorHex: accent, metalness: 0.1, roughness: 0.85, chamfer: 0.07),
                    ForgeScenePart(name: "leg_fl", shape: .cylinder, height: 1.0, radius: 0.06, position: [-0.62, -0.65, 0.55], rotationDeg: [10, 0, 8], colorHex: darkTrim, metalness: 0.85, roughness: 0.25),
                    ForgeScenePart(name: "leg_fr", shape: .cylinder, height: 1.0, radius: 0.06, position: [0.62, -0.65, 0.55], rotationDeg: [10, 0, -8], colorHex: darkTrim, metalness: 0.85, roughness: 0.25),
                    ForgeScenePart(name: "leg_bl", shape: .cylinder, height: 1.0, radius: 0.06, position: [-0.62, -0.65, -0.52], rotationDeg: [-12, 0, 8], colorHex: darkTrim, metalness: 0.85, roughness: 0.25),
                    ForgeScenePart(name: "leg_br", shape: .cylinder, height: 1.0, radius: 0.06, position: [0.62, -0.65, -0.52], rotationDeg: [-12, 0, -8], colorHex: darkTrim, metalness: 0.85, roughness: 0.25)
                ])
            )
        }

        if lower.contains("rocket") || lower.contains("ship") || lower.contains("drone") || lower.contains("plane") {
            return ForgeAsset(
                prompt: prompt, title: shortTitle,
                summary: "Sleek aerospace craft with sculpted fuselage, orbital fins, and glowing thruster ring.",
                providerLabel: providerLabel, kind: .scene3d,
                scene3d: ForgeSceneSpec(cameraPosition: [4.2, 2.2, 4.6], autoRotate: true, parts: [
                    ForgeScenePart(name: "fuselage", shape: .capsule, height: 2.6, radius: 0.44, position: [0, 0.1, 0], colorHex: metal, metalness: 0.88, roughness: 0.2),
                    ForgeScenePart(name: "nose", shape: .cone, height: 0.9, radius: 0.44, position: [0, 1.5, 0], colorHex: accent, metalness: 0.5, roughness: 0.28),
                    ForgeScenePart(name: "collar", shape: .torus, radius: 0.48, position: [0, 0.95, 0], colorHex: accent, metalness: 0.3, roughness: 0.2, emissiveHex: accent, emissiveIntensity: 1.2),
                    ForgeScenePart(name: "fin_l", shape: .box, width: 0.1, height: 0.85, length: 0.8, position: [-0.58, -0.82, 0], rotationDeg: [0, 0, -18], colorHex: darkTrim, metalness: 0.82, roughness: 0.26, chamfer: 0.03),
                    ForgeScenePart(name: "fin_r", shape: .box, width: 0.1, height: 0.85, length: 0.8, position: [0.58, -0.82, 0], rotationDeg: [0, 0, 18], colorHex: darkTrim, metalness: 0.82, roughness: 0.26, chamfer: 0.03),
                    ForgeScenePart(name: "thruster", shape: .cylinder, height: 0.35, radius: 0.28, position: [0, -1.25, 0], colorHex: accent, metalness: 0.1, roughness: 0.15, emissiveHex: "#f97316", emissiveIntensity: 2.0)
                ])
            )
        }

        // Default multi-part geometric sculpture harmonized to active theme
        return ForgeAsset(
            prompt: prompt, title: shortTitle,
            summary: "Composed 3D object built from your prompt in the active design palette.",
            providerLabel: providerLabel, kind: .scene3d,
            scene3d: ForgeSceneSpec(cameraPosition: [4.2, 2.8, 4.8], autoRotate: true, parts: [
                ForgeScenePart(name: "plinth", shape: .cylinder, height: 0.22, radius: 1.35, position: [0, -1.0, 0], colorHex: darkTrim, metalness: 0.85, roughness: 0.28),
                ForgeScenePart(name: "core_shell", shape: .box, width: 1.5, height: 1.5, length: 1.5, position: [0, 0.0, 0], rotationDeg: [12, 22, 0], colorHex: metal, metalness: 0.86, roughness: 0.22, chamfer: 0.16),
                ForgeScenePart(name: "orbit_ring", shape: .torus, radius: 1.25, position: [0, 0.05, 0], rotationDeg: [68, 18, 0], colorHex: accent, metalness: 0.35, roughness: 0.22, emissiveHex: accent, emissiveIntensity: 1.4),
                ForgeScenePart(name: "crown", shape: .sphere, radius: 0.32, position: [0, 1.08, 0], colorHex: accent, metalness: 0.5, roughness: 0.18, emissiveHex: accent, emissiveIntensity: 1.1)
            ])
        )
    }

    // MARK: - Local Installed-Harness Execution

    private static func invokeInstalledHarness(modelID: String, instruction: String) -> String? {
        let lower = modelID.lowercased()
        if lower.hasPrefix("claude") {
            return runClaude(modelID: modelID, instruction: instruction)
                ?? runCodex(modelID: "gpt-6.3-astra", instruction: instruction)
                ?? runOllama(modelID: "qwen3.8-fast:latest", instruction: instruction)
        }
        if lower.hasPrefix("gpt") {
            return runCodex(modelID: modelID, instruction: instruction)
                ?? runClaude(modelID: "claude-sonnet", instruction: instruction)
                ?? runOllama(modelID: "qwen3.8-fast:latest", instruction: instruction)
        }
        if lower.contains(":") || lower.hasPrefix("qwen") {
            return runOllama(modelID: modelID, instruction: instruction)
                ?? runClaude(modelID: "claude-sonnet", instruction: instruction)
        }
        return runClaude(modelID: "claude-opus", instruction: instruction)
            ?? runCodex(modelID: "gpt-6.3-astra", instruction: instruction)
            ?? runOllama(modelID: "qwen3.8-fast:latest", instruction: instruction)
    }

    private static func findExecutable(_ candidates: [String]) -> String? {
        let fm = FileManager.default
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    private static func runClaude(modelID: String, instruction: String) -> String? {
        guard let bin = findExecutable([
            "\(NSHomeDirectory())/.local/bin/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude"
        ]) else { return nil }

        let alias: String
        if modelID.contains("opus") { alias = "opus" }
        else if modelID.contains("haiku") { alias = "haiku" }
        else if modelID.contains("fable") { alias = "fable" }
        else { alias = "sonnet" }

        return runProcessWithTimeout(
            executable: bin,
            args: ["-p", "--no-session-persistence", "--tools", "", "--model", alias, instruction],
            timeoutSeconds: 45
        )
    }

    private static func runCodex(modelID: String, instruction: String) -> String? {
        guard let bin = findExecutable([
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex"
        ]) else { return nil }

        let outFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("ferro-designer-forge-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: outFile) }

        _ = runProcessWithTimeout(
            executable: bin,
            args: ["exec", "--skip-git-repo-check", "--ephemeral", "-s", "read-only", "-m", modelID, "-o", outFile.path, instruction],
            timeoutSeconds: 45
        )
        guard let data = try? Data(contentsOf: outFile),
              let txt = String(data: data, encoding: .utf8),
              !txt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return txt
    }

    private static func runOllama(modelID: String, instruction: String) -> String? {
        guard let url = URL(string: "http://127.0.0.1:11434/api/chat") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 45)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "model": modelID,
            "stream": false,
            "messages": [["role": "user", "content": instruction]]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        req.httpBody = data

        final class ResponseBox: @unchecked Sendable { var data: Data? }
        let box = ResponseBox()
        let sem = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: req) { respData, _, _ in
            box.data = respData
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 45)

        guard let respData = box.data,
              let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
              let message = json["message"] as? [String: Any],
              let content = message["content"] as? String else {
            return nil
        }
        return content
    }

    private static func runProcessWithTimeout(executable: String, args: [String], timeoutSeconds: TimeInterval) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = Pipe()
        proc.standardInput = Pipe()

        let sem = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in sem.signal() }
        do {
            try proc.run()
        } catch {
            return nil
        }
        if sem.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            proc.terminate()
            return nil
        }
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        guard proc.terminationStatus == 0, !data.isEmpty else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    private static func escapeXML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
