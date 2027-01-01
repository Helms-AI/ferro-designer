import Foundation

// MARK: - Live Harness-Generated Asset Models

public enum ForgePrimitiveShape: String, Codable, Equatable, Sendable, CaseIterable {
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
    /// How many times as tall the whole asset is drawn as its parts say. 1 is as the parts say.
    public var heightScale: Double = 1

    public init(
        cameraPosition: [Double] = [4.2, 2.8, 4.8], autoRotate: Bool = true, parts: [ForgeScenePart], heightScale: Double = 1
    ) {
        self.cameraPosition = cameraPosition
        self.autoRotate = autoRotate
        self.parts = parts
        self.heightScale = heightScale
    }

    private enum CodingKeys: String, CodingKey {
        case cameraPosition, autoRotate, parts, heightScale
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.cameraPosition = (try? c.decode([Double].self, forKey: .cameraPosition)) ?? [4.2, 2.8, 4.8]
        self.autoRotate = (try? c.decode(Bool.self, forKey: .autoRotate)) ?? true
        self.parts = (try? c.decode([ForgeScenePart].self, forKey: .parts)) ?? []
        self.heightScale = (try? c.decode(Double.self, forKey: .heightScale)) ?? 1
    }

    /// A scene that is not stretched does not say so: its JSON is the same as before the stretch existed.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(cameraPosition, forKey: .cameraPosition)
        try c.encode(autoRotate, forKey: .autoRotate)
        try c.encode(parts, forKey: .parts)
        if heightScale != 1 { try c.encode(heightScale, forKey: .heightScale) }
    }
}

public enum ForgeAssetKind: String, Codable, Equatable, Sendable {
    case scene3d
    case visual2d
    case image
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
    public var image: ForgeImage?
    /// The control values a person set for the 3D scene. `nil` is the scene as generated.
    public var tuning: ForgeSceneTuning?

    public init(
        id: String = UUID().uuidString,
        prompt: String,
        title: String,
        summary: String,
        providerLabel: String,
        kind: ForgeAssetKind,
        scene3d: ForgeSceneSpec? = nil,
        svgOrHtml: String? = nil,
        image: ForgeImage? = nil
    ) {
        self.id = id
        self.prompt = prompt
        self.title = title
        self.summary = summary
        self.providerLabel = providerLabel
        self.kind = kind
        self.scene3d = scene3d
        self.svgOrHtml = svgOrHtml
        self.image = image
    }
}

public struct ForgeAssetPayload: Codable, Sendable {
    public var kind: String?
    public var title: String?
    public var summary: String?
    public var scene3d: ForgeSceneSpec?
    public var svg: String?
}

public enum ForgeGenerationError: Error, LocalizedError, Equatable, Sendable {
    case noHarnessInstalled
    case harnessFailed(String)
    case invalidPayload(String)
    case cancelled
    case timeout

    public var errorDescription: String? {
        switch self {
        case .noHarnessInstalled:
            return "No compatible AI harness found (install claude, codex, or run Ollama locally)."
        case .harnessFailed(let msg):
            return "Harness generation failed: \(msg)"
        case .invalidPayload(let msg):
            return "Harness returned an invalid asset payload: \(msg)"
        case .cancelled:
            return "Asset generation was cancelled."
        case .timeout:
            return "Asset generation timed out."
        }
    }
}

// MARK: - Strict SVG Sanitizer

public enum SVGSanitizer {
    private static let blockedElements = ["script", "iframe", "object", "embed", "foreignObject"]

    public static func sanitize(_ raw: String) -> String {
        var output = raw
        // Strip paired and self-closing dangerous elements (case-insensitive).
        for tag in blockedElements {
            if let paired = try? NSRegularExpression(
                pattern: "<\(tag)\\b[^>]*>[\\s\\S]*?</\(tag)\\s*>",
                options: [.caseInsensitive]
            ) {
                output = paired.stringByReplacingMatches(
                    in: output,
                    range: NSRange(output.startIndex..<output.endIndex, in: output),
                    withTemplate: ""
                )
            }
            if let selfClosing = try? NSRegularExpression(
                pattern: "<\(tag)\\b[^>]*/?>",
                options: [.caseInsensitive]
            ) {
                output = selfClosing.stringByReplacingMatches(
                    in: output,
                    range: NSRange(output.startIndex..<output.endIndex, in: output),
                    withTemplate: ""
                )
            }
        }
        // Strip inline event handler attributes (on*=...).
        if let onHandler = try? NSRegularExpression(
            pattern: "\\s+on[a-z0-9_-]*\\s*=\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s>]+)",
            options: [.caseInsensitive]
        ) {
            output = onHandler.stringByReplacingMatches(
                in: output,
                range: NSRange(output.startIndex..<output.endIndex, in: output),
                withTemplate: ""
            )
        }
        // Strip javascript: URLs and external http(s):// href/xlink:href attributes.
        if let badHref = try? NSRegularExpression(
            pattern: "\\s+(?:xlink:)?href\\s*=\\s*(?:\"(?:javascript:|https?://)[^\"]*\"|'(?:javascript:|https?://)[^']*')",
            options: [.caseInsensitive]
        ) {
            output = badHref.stringByReplacingMatches(
                in: output,
                range: NSRange(output.startIndex..<output.endIndex, in: output),
                withTemplate: ""
            )
        }
        // Neutralize any remaining javascript: references inside style/attributes.
        if let jsProto = try? NSRegularExpression(pattern: "javascript\\s*:", options: [.caseInsensitive]) {
            output = jsProto.stringByReplacingMatches(
                in: output,
                range: NSRange(output.startIndex..<output.endIndex, in: output),
                withTemplate: "blocked:"
            )
        }
        return output
    }
}

// MARK: - Asset Generator Contract & Live Installed-Harness Runner

/// What a generation is asked for.
public struct ForgeGenerationRequest: Sendable {
    public var prompt: String
    public var modelID: String
    /// The name the asset carries for the model that made it.
    public var providerLabel: String
    public var palette: ThemePalette
    /// The asset a follow-up starts from.
    public var currentAsset: ForgeAsset?
    /// The pass of that asset the follow-up starts from. The last pass is the whole asset.
    public var fromPass: ForgePass
    public var designSystem: DesignSystemModel?
    /// The colour mode the asset is for. Nil follows the palette.
    public var lightMode: Bool?

    public init(
        prompt: String,
        modelID: String,
        providerLabel: String,
        palette: ThemePalette,
        currentAsset: ForgeAsset? = nil,
        fromPass: ForgePass = .binding,
        designSystem: DesignSystemModel? = nil,
        lightMode: Bool? = nil
    ) {
        self.prompt = prompt
        self.modelID = modelID
        self.providerLabel = providerLabel
        self.palette = palette
        self.currentAsset = currentAsset
        self.fromPass = fromPass
        self.designSystem = designSystem
        self.lightMode = lightMode
    }

    /// True when the asset is for the light colour mode.
    public var isLight: Bool { lightMode ?? !palette.isDark }
}

public protocol AssetGenerating: Sendable {
    func generate(
        prompt: String,
        modelID: String,
        providerLabel: String,
        palette: ThemePalette,
        currentAsset: ForgeAsset?
    ) async -> Result<ForgeAsset, ForgeGenerationError>

    func generate(
        prompt: String,
        modelID: String,
        providerLabel: String,
        palette: ThemePalette,
        currentAsset: ForgeAsset?,
        designSystem: DesignSystemModel?,
        lightMode: Bool
    ) async -> Result<ForgeAsset, ForgeGenerationError>

    /// Generates an asset. While the answer for a 3D asset arrives, `onDraft` gets the draft each time the
    /// answer adds to it. A generator whose answer comes in one piece never calls it.
    func generate(
        _ request: ForgeGenerationRequest,
        onDraft: @escaping @Sendable (ForgeDraft) -> Void
    ) async -> Result<ForgeAsset, ForgeGenerationError>
}

public extension AssetGenerating {
    /// For a generator with no draft of its own: the asset comes in one piece.
    func generate(
        _ request: ForgeGenerationRequest,
        onDraft: @escaping @Sendable (ForgeDraft) -> Void
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        await generate(
            prompt: request.prompt,
            modelID: request.modelID,
            providerLabel: request.providerLabel,
            palette: request.palette,
            currentAsset: request.currentAsset,
            designSystem: request.designSystem,
            lightMode: request.isLight
        )
    }

    func generate(
        prompt: String,
        modelID: String,
        providerLabel: String,
        palette: ThemePalette,
        currentAsset: ForgeAsset?,
        designSystem: DesignSystemModel?,
        lightMode: Bool
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        await generate(
            prompt: prompt,
            modelID: modelID,
            providerLabel: providerLabel,
            palette: palette,
            currentAsset: currentAsset
        )
    }
}

public struct LiveHarnessAssetGenerator: AssetGenerating, Sendable {
    public let processRunner: any ProcessRunning
    public let ollamaBaseURL: URL
    public let timeoutSeconds: TimeInterval

    public init(
        processRunner: any ProcessRunning = LiveProcessRunner(),
        ollamaBaseURL: URL? = nil,
        timeoutSeconds: TimeInterval = 50
    ) {
        self.processRunner = processRunner
        if let ollamaBaseURL {
            self.ollamaBaseURL = ollamaBaseURL
        } else if let envHost = ProcessInfo.processInfo.environment["OLLAMA_HOST"], !envHost.isEmpty {
            let normalized = envHost.hasPrefix("http://") || envHost.hasPrefix("https://")
                ? envHost : "http://\(envHost)"
            self.ollamaBaseURL = URL(string: normalized) ?? URL(string: "http://127.0.0.1:11434")!
        } else {
            self.ollamaBaseURL = URL(string: "http://127.0.0.1:11434")!
        }
        self.timeoutSeconds = timeoutSeconds
    }

    public func generate(
        prompt: String,
        modelID: String,
        providerLabel: String,
        palette: ThemePalette,
        currentAsset: ForgeAsset?
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        await generate(
            prompt: prompt,
            modelID: modelID,
            providerLabel: providerLabel,
            palette: palette,
            currentAsset: currentAsset,
            designSystem: nil,
            lightMode: !palette.isDark
        )
    }

    public func generate(
        prompt: String,
        modelID: String,
        providerLabel: String,
        palette: ThemePalette,
        currentAsset: ForgeAsset?,
        designSystem: DesignSystemModel?,
        lightMode: Bool
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        await generate(
            ForgeGenerationRequest(
                prompt: prompt, modelID: modelID, providerLabel: providerLabel, palette: palette, currentAsset: currentAsset,
                designSystem: designSystem, lightMode: lightMode
            ),
            onDraft: { _ in }
        )
    }

    public func generate(
        _ request: ForgeGenerationRequest,
        onDraft: @escaping @Sendable (ForgeDraft) -> Void
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        if Task.isCancelled { return .failure(.cancelled) }
        let instruction = Self.buildInstruction(
            prompt: request.prompt,
            palette: request.palette,
            currentAsset: request.currentAsset,
            fromPass: request.fromPass,
            designSystem: request.designSystem,
            lightMode: request.isLight
        )
        let drafting = DraftingAnswer(onDraft: onDraft)
        let rawResult = await invokeSelectedHarness(modelID: request.modelID, instruction: instruction) { piece in
            drafting.read(piece)
        }
        if Task.isCancelled { return .failure(.cancelled) }

        switch rawResult {
        case .failure(let err):
            return .failure(err)
        case .success(let raw):
            guard let parsed = Self.decodePayload(from: raw, prompt: request.prompt, providerLabel: request.providerLabel) else {
                return .failure(.invalidPayload("Expected a JSON object with a scaffold of parts, scene3d.parts or a valid <svg>."))
            }
            return .success(parsed)
        }
    }

    /// Reads an answer piece by piece and reports the draft of a 3D asset each time a piece adds to it.
    private final class DraftingAnswer: @unchecked Sendable {
        private let lock = NSLock()
        private var reader = ForgeAnswerReader()
        private let onDraft: @Sendable (ForgeDraft) -> Void

        init(onDraft: @escaping @Sendable (ForgeDraft) -> Void) {
            self.onDraft = onDraft
        }

        func read(_ piece: String) {
            let changed = lock.withLock { () -> ForgeDraft? in
                reader.read(piece) && reader.draft.stage != nil ? reader.draft : nil
            }
            if let changed { onDraft(changed) }
        }
    }

    /// An SVG longer than this many characters is not given to the model with a follow-up.
    static let longestSVGInAnInstruction = 24_000

    /// What the model is told about the asset a follow-up starts from, at the pass it starts from.
    ///
    /// A 3D asset is given with its scene in the stages the model answers in, as far as the pass holds it.
    /// The last pass gives the asset as its controls changed it, the passes before it the asset as generated.
    /// A 2D asset is given with its SVG. A pass means nothing for it.
    static func refinementContext(of asset: ForgeAsset, from pass: ForgePass) -> String {
        let named = "Current displayed object: title=\"\(asset.title)\", kind=\"\(asset.kind.rawValue)\"."
        let keep = "Change it as the request says, and keep every part the request does not name as it is. "
            + "When the request asks for another object, replace it."

        if let scene = asset.scene(at: pass), !scene.parts.isEmpty {
            var lines: [String]
            switch pass {
            case .scaffold:
                lines = [
                    "\(named) The person works from its pass \(pass.version) \(pass.title): "
                        + "the scene below gives only the shape, size and position of each part.",
                    "Keep them unless the request changes them, and give the geometry and the materials anew."
                ]
            case .geometry:
                lines = [
                    "\(named) The person works from its pass \(pass.version) \(pass.title): "
                        + "the scene below gives the shape, size, position, rotation and chamfer of each part.",
                    "Keep them unless the request changes them, and give the materials anew."
                ]
            case .materials, .binding:
                lines = ["\(named) \(keep)", "Its scene, in the stages you answer in:"]
            }
            lines.append(scene.stagedJSON(upTo: pass))
            if scene.heightScale != 1 {
                lines.append(
                    "\"heightScale\" is how many times as tall the whole asset is drawn as its parts say. "
                        + "Repeat it in your answer, before \"scaffold\", unless the request changes the height of the asset."
                )
            }
            return lines.joined(separator: "\n")
        }

        if asset.kind == .visual2d, let svg = asset.svgOrHtml, !svg.isEmpty {
            guard svg.count <= longestSVGInAnInstruction else {
                return "\(named) Its SVG is too long to give here. Draw it anew as the request says."
            }
            return ["\(named) \(keep)", "Its SVG:", svg].joined(separator: "\n")
        }

        return "\(named) Modify or replace it as requested."
    }

    public static func buildInstruction(
        prompt: String,
        palette: ThemePalette,
        currentAsset: ForgeAsset?,
        fromPass: ForgePass = .binding,
        designSystem: DesignSystemModel? = nil,
        lightMode: Bool? = nil
    ) -> String {
        var contextBlock = ""
        if let currentAsset {
            contextBlock = "\n" + refinementContext(of: currentAsset, from: fromPass)
        }

        let isLight = lightMode ?? !palette.isDark
        var designSystemBlock = ""
        if let ds = designSystem {
            var lines: [String] = [
                "",
                "Active Design System Conditioning: \(ds.name) v\(ds.version) (Active mode: \(isLight ? "Light" : "Dark"))"
            ]

            // Full Dark + Light color token pairs
            var colorLines: [String] = []
            for tok in ds.tokens {
                let darkVal = ds.resolvedTokenValue(named: tok.name, lightMode: false, fallback: "")
                let lightVal = ds.resolvedTokenValue(named: tok.name, lightMode: true, fallback: "")
                let isColor = tok.dtcgType == "color" || darkVal.hasPrefix("#") || lightVal.hasPrefix("#")
                if isColor {
                    if !lightVal.isEmpty && lightVal != darkVal {
                        colorLines.append("  - \(tok.name): dark=\(darkVal), light=\(lightVal)")
                    } else {
                        colorLines.append("  - \(tok.name): \(darkVal)")
                    }
                }
            }
            if !colorLines.isEmpty {
                lines.append("Color tokens (use exact system hex values):")
                lines.append(contentsOf: colorLines.prefix(48))
            }

            // Corner radius / geometry grammar
            if ds.prefersSquareGeometry {
                lines.append("Geometry grammar: STRICT SQUARE GEOMETRY — use chamfer: 0.0 (crisp rectilinear edges, 0px border-radius, rx=\"0\" in SVG).")
            } else {
                let radiusPairs = ds.tokens
                    .filter { $0.dtcgType == "radius" || $0.name.lowercased().contains("radius") }
                    .prefix(12)
                    .map { "\($0.name)=\($0.value)" }
                let radiusSummary = radiusPairs.isEmpty ? "moderate rounded edges" : radiusPairs.joined(separator: ", ")
                lines.append("Geometry grammar: rounded corners matching system radius tokens (\(radiusSummary)).")
            }

            // Typography families
            var fonts: [String] = []
            for (role, family) in ds.fontFamilies.sorted(by: { $0.key < $1.key }) where !family.isEmpty {
                fonts.append("\(role): \(family)")
            }
            if fonts.isEmpty {
                let uniqueFamilies = Array(Set(ds.typeScale.map(\.family))).sorted()
                fonts = uniqueFamilies
            }
            if !fonts.isEmpty {
                lines.append("Typography families: \(fonts.joined(separator: ", ")).")
            }

            // Voice & principles
            let guidance = (ds.voiceGuidelines + ds.principles).prefix(8)
            if !guidance.isEmpty {
                lines.append("Voice & design principles:")
                for rule in guidance {
                    lines.append("  - \(rule)")
                }
            }

            // Existing brand marks & assets
            if !ds.assets.isEmpty {
                let assetList = ds.assets.prefix(12).map { "\($0.name) [\($0.category)] (\($0.relativePath))" }.joined(separator: ", ")
                lines.append("Existing brand marks & assets (harmonize silhouette and stroke weight): \(assetList).")
            }

            // Iconography rules
            let iconGrids = ds.iconography.gridSizesPx.map { "\($0)px" }.joined(separator: "/")
            lines.append("Iconography rules: stroke-width \(ds.iconography.strokeWidthPx)px, stroke-linecap \(ds.iconography.lineCap), stroke-linejoin \(ds.iconography.lineJoin), grid sizes \(iconGrids), optical padding \(ds.iconography.opticalPaddingPx)px, corner radius \(ds.iconography.cornerRadiusPx)px.")

            designSystemBlock = lines.joined(separator: "\n") + "\n"
        }

        return """
        You are generating an asset for a live interactive design viewer.
        Respond with ONLY a single raw JSON object (no markdown fences, no commentary).
        Use palette accent \(palette.accent.hexString) and background harmony for \(isLight ? "light" : "dark") theme (\(palette.bgCanvas.hexString)).\(contextBlock)\(designSystemBlock)

        For 3D objects, hardware, architecture, vehicles, furniture, characters, or spatial scenes, return the object in three stages, with the keys in this order:
        {"kind":"scene3d","title":"Short Title","summary":"One concise sentence","cameraPosition":[4.2,2.8,4.8],"autoRotate":true,"scaffold":[{"name":"body","shape":"box","width":2.0,"height":0.6,"length":1.4,"radius":0.5,"position":[0,0,0]}],"geometry":[{"name":"body","rotationDeg":[0,0,0],"chamfer":0.08}],"materials":[{"name":"body","colorHex":"#2a3140","metalness":0.75,"roughness":0.28,"emissiveHex":null,"emissiveIntensity":0.0,"opacity":1.0}]}
        "scaffold" lists every part with its shape, size and position. "geometry" and "materials" each name every part of "scaffold" once, in the same order: "geometry" gives the rotation and chamfer of the part, "materials" its surface.
        Allowed shapes: box, sphere, cylinder, cone, torus, pyramid, capsule, plane. Include 4 to 16 well-proportioned parts.

        For 2D illustrations, logos, icons, UI mockups, screens, posters, or diagrams, return:
        {"kind":"visual2d","title":"Short Title","summary":"One concise sentence","svg":"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 960 600'>...</svg>"}

        User request: \(prompt)
        """
    }

    public static func decodePayload(from raw: String, prompt: String, providerLabel: String) -> ForgeAsset? {
        if let staged = decodeStagedScene(from: raw, prompt: prompt, providerLabel: providerLabel) {
            return staged
        }
        guard let jsonString = extractOutermostJSONObject(from: raw),
              let data = jsonString.data(using: .utf8),
              let payload = try? JSONDecoder().decode(ForgeAssetPayload.self, from: data) else {
            return nil
        }

        let title = assetTitle(payload.title, for: prompt)
        let summary = assetSummary(payload.summary)
        let kindStr = (payload.kind ?? "").lowercased()

        if kindStr == "visual2d" || (payload.svg?.contains("<svg") == true && (payload.scene3d?.parts.isEmpty ?? true)) {
            guard let svg = payload.svg, svg.lowercased().contains("<svg") else { return nil }
            let cleanSVG = SVGSanitizer.sanitize(svg)
            guard cleanSVG.lowercased().contains("<svg") else { return nil }
            return ForgeAsset(
                prompt: prompt,
                title: title,
                summary: summary,
                providerLabel: providerLabel,
                kind: .visual2d,
                scene3d: nil,
                svgOrHtml: cleanSVG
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

    /// The asset of an answer that gives a 3D scene in stages and is whole. Nil for any other answer.
    private static func decodeStagedScene(from raw: String, prompt: String, providerLabel: String) -> ForgeAsset? {
        var reader = ForgeAnswerReader()
        reader.read(raw)
        guard reader.draft.isComplete, let scene = reader.draft.wholeScene else { return nil }
        return ForgeAsset(
            prompt: prompt,
            title: assetTitle(reader.draft.title, for: prompt),
            summary: assetSummary(reader.draft.summary),
            providerLabel: providerLabel,
            kind: .scene3d,
            scene3d: scene,
            svgOrHtml: nil
        )
    }

    /// The title the answer gave, or the start of the prompt when it gave none.
    private static func assetTitle(_ given: String?, for prompt: String) -> String {
        (given?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? String(prompt.prefix(40))
    }

    /// The summary the answer gave, or the usual line when it gave none.
    private static func assetSummary(_ given: String?) -> String {
        (given?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? "Generated live from your prompt."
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

    // MARK: - Installed Harness Invocation (stdin-piped, zero CLI prompt injection)

    /// Asks the harness of the model for an answer. `onText` gets each piece of the answer as it arrives,
    /// from a harness that reports its answer in pieces. Today that is `claude`.
    private func invokeSelectedHarness(
        modelID: String, instruction: String, onText: @escaping @Sendable (String) -> Void
    ) async -> Result<String, ForgeGenerationError> {
        let lower = modelID.lowercased()
        let isOllamaModel = lower.contains(":") || lower.hasPrefix("qwen") || lower.hasPrefix("llama") || lower.hasPrefix("mistral")
        let isCodexModel = lower.hasPrefix("gpt") || lower.hasPrefix("o1") || lower.hasPrefix("o3") || lower.hasPrefix("o4")
        let isClaudeModel = lower.hasPrefix("claude") || lower == "opus" || lower == "sonnet" || lower == "haiku" || lower == "fable"

        if isOllamaModel {
            return await runOllama(modelID: modelID, instruction: instruction)
        }
        if isCodexModel {
            if processRunner.resolveExecutable("codex") != nil {
                return await runCodex(modelID: modelID, instruction: instruction)
            }
        }
        if isClaudeModel || modelID.isEmpty {
            if processRunner.resolveExecutable("claude") != nil {
                return await runClaude(modelID: modelID, instruction: instruction, onText: onText)
            }
        }
        // Fallback strictly across actually installed real harnesses; never synthesize fake assets.
        if processRunner.resolveExecutable("claude") != nil {
            return await runClaude(modelID: modelID, instruction: instruction, onText: onText)
        }
        if processRunner.resolveExecutable("codex") != nil {
            return await runCodex(modelID: modelID.isEmpty ? "gpt-6.3-astra" : modelID, instruction: instruction)
        }
        return .failure(.noHarnessInstalled)
    }

    /// The text `claude` has printed so far: its pieces, and the whole answer once a line carries it.
    private final class HeardAnswer: @unchecked Sendable {
        private let lock = NSLock()
        private var pieces = ""
        private var whole: String?

        func add(_ piece: String) { lock.withLock { pieces.append(piece) } }

        func end(with answer: String) { lock.withLock { whole = answer } }

        /// The whole answer, or else the pieces put together. Nil when `claude` printed no text.
        var answer: String? {
            let (pieces, whole) = lock.withLock { (self.pieces, self.whole) }
            for text in [whole, pieces] {
                if let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty { return trimmed }
            }
            return nil
        }
    }

    private func runClaude(
        modelID: String, instruction: String, onText: @escaping @Sendable (String) -> Void
    ) async -> Result<String, ForgeGenerationError> {
        guard let bin = processRunner.resolveExecutable("claude") else {
            return .failure(.noHarnessInstalled)
        }
        let alias: String
        let lower = modelID.lowercased()
        if lower.contains("opus") { alias = "opus" }
        else if lower.contains("haiku") { alias = "haiku" }
        else if lower.contains("fable") { alias = "fable" }
        else { alias = "sonnet" }

        // The first call loads nothing of the person's own setup and asks for the answer in pieces.
        // An older `claude` names an option it does not know, and is asked again without it.
        var call = ClaudeAnswerCall(modelAlias: alias)
        while true {
            let run = await ask(bin, call, instruction: instruction, onText: onText)
            if run.result.timedOut { return .failure(.timeout) }
            // The pieces of a run that failed are no answer: the person gets the run's own error.
            if run.result.exitCode == 0, let answer = run.answer { return .success(answer) }
            guard run.result.exitCode != 0, let smaller = call.without(refusedIn: run.result.stderr) else {
                return .failure(Self.failure(ofClaude: run.result))
            }
            call = smaller
        }
    }

    /// One run of `claude`: how it ended, and its answer when it printed one.
    private struct ClaudeRun {
        let result: ProcessResult
        let answer: String?
    }

    /// Runs `claude` once as `call` says. `onText` gets each piece of an answer that is asked for in pieces.
    private func ask(
        _ bin: String, _ call: ClaudeAnswerCall, instruction: String, onText: @escaping @Sendable (String) -> Void
    ) async -> ClaudeRun {
        guard call.inPieces else {
            let result = await processRunner.run(
                executable: bin, args: call.arguments, stdinData: Data(instruction.utf8), cwd: nil, timeoutSeconds: timeoutSeconds
            )
            let out = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            return ClaudeRun(result: result, answer: out.isEmpty ? nil : out)
        }
        let heard = HeardAnswer()
        let result = await processRunner.runStreaming(
            executable: bin, args: call.arguments, stdinData: Data(instruction.utf8), cwd: nil, timeoutSeconds: timeoutSeconds
        ) { line in
            let parsed = HarnessStreamLineParser.parseClaudeStreamJSONLine(line)
            if !parsed.textDelta.isEmpty {
                heard.add(parsed.textDelta)
                onText(parsed.textDelta)
            }
            if let answer = parsed.finalText, !answer.isEmpty { heard.end(with: answer) }
        }
        return ClaudeRun(result: result, answer: heard.answer)
    }

    /// Why a run of `claude` gave no answer: its own error when it failed, or else that it printed nothing.
    private static func failure(ofClaude result: ProcessResult) -> ForgeGenerationError {
        guard result.exitCode == 0 else {
            let err = SecretRedactor.redact(result.stderr.isEmpty ? "claude exited with code \(result.exitCode)" : result.stderr)
            return .harnessFailed(err.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return .invalidPayload("claude returned empty output.")
    }

    private func runCodex(modelID: String, instruction: String) async -> Result<String, ForgeGenerationError> {
        guard let bin = processRunner.resolveExecutable("codex") else {
            return .failure(.noHarnessInstalled)
        }
        let outFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("ferro-designer-forge-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: outFile) }

        var args = ["exec", "--skip-git-repo-check", "--ephemeral", "-s", "read-only"]
        if !modelID.isEmpty {
            args.append(contentsOf: ["-m", modelID])
        }
        args.append(contentsOf: ["-o", outFile.path, "-"])

        let result = await processRunner.run(
            executable: bin,
            args: args,
            stdinData: Data(instruction.utf8),
            cwd: nil,
            timeoutSeconds: timeoutSeconds
        )
        if result.timedOut { return .failure(.timeout) }
        if let data = try? Data(contentsOf: outFile) {
            let txt = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !txt.isEmpty { return .success(txt) }
        }
        guard result.exitCode == 0 else {
            let err = SecretRedactor.redact(result.stderr.isEmpty ? "codex exited with code \(result.exitCode)" : result.stderr)
            return .failure(.harnessFailed(err.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        let stdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stdout.isEmpty else {
            return .failure(.invalidPayload("codex returned empty output."))
        }
        return .success(stdout)
    }

    private func runOllama(modelID: String, instruction: String) async -> Result<String, ForgeGenerationError> {
        let chatURL = ollamaBaseURL.appendingPathComponent("api/chat")
        var req = URLRequest(url: chatURL, timeoutInterval: timeoutSeconds)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "model": modelID,
            "stream": false,
            "messages": [["role": "user", "content": instruction]]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body) else {
            return .failure(.harnessFailed("Failed to encode Ollama request."))
        }
        req.httpBody = data

        do {
            let (respData, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return .failure(.harnessFailed("Ollama HTTP \(http.statusCode)"))
            }
            guard let json = try JSONSerialization.jsonObject(with: respData) as? [String: Any],
                  let message = json["message"] as? [String: Any],
                  let content = message["content"] as? String,
                  !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .failure(.invalidPayload("Ollama returned empty message content."))
            }
            return .success(content)
        } catch is CancellationError {
            return .failure(.cancelled)
        } catch {
            return .failure(.harnessFailed(SecretRedactor.redact(error.localizedDescription)))
        }
    }
}
