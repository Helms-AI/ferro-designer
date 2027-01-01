import Foundation

// MARK: - Canonical Capability Specialties & Dispatch Resolution

public enum CapabilitySpecialty: String, CaseIterable, Codable, Sendable, Identifiable {
    case uiDesignEye = "ui_design_eye"
    case tokenArchitecture = "token_architecture"
    case frontendCodegen = "frontend_codegen"
    case mockup2dImage = "mockup_2d_image"
    case model3dSpatial = "model_3d_spatial"
    case patternReference = "pattern_reference"
    case offlineFastEdit = "offline_fast_edit"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .uiDesignEye: return "UI Design Eye"
        case .tokenArchitecture: return "Token Architecture"
        case .frontendCodegen: return "Frontend Codegen"
        case .mockup2dImage: return "2D Mockups & PBR"
        case .model3dSpatial: return "3D Objects & Shaders"
        case .patternReference: return "Pattern Reference"
        case .offlineFastEdit: return "Offline Fast Edit"
        }
    }

    public var defaultProviderId: String {
        switch self {
        case .uiDesignEye: return "claude"
        case .tokenArchitecture: return "claude"
        case .frontendCodegen: return "claude"
        case .mockup2dImage: return "antigravity"
        case .model3dSpatial: return "codex"
        case .patternReference: return "mobbin"
        case .offlineFastEdit: return "ollama"
        }
    }

    public var defaultFallbackChain: [String] {
        switch self {
        case .uiDesignEye: return ["codex", "ollama"]
        case .tokenArchitecture: return ["codex", "ollama"]
        case .frontendCodegen: return ["codex", "antigravity"]
        case .mockup2dImage: return ["claude", "codex", "ollama"]
        case .model3dSpatial: return ["claude", "ollama"]
        case .patternReference: return ["claude"]
        case .offlineFastEdit: return ["claude", "codex"]
        }
    }
}

public struct ResolvedDispatchTarget: Equatable, Sendable {
    public let specialty: CapabilitySpecialty
    public let route: CapabilityRoute?
    public let providerId: String
    public let model: DetectedModel?
    public let modelID: String
    public let modelLabel: String
    public let usedFallback: Bool

    public init(
        specialty: CapabilitySpecialty,
        route: CapabilityRoute?,
        providerId: String,
        model: DetectedModel?,
        modelID: String,
        modelLabel: String,
        usedFallback: Bool
    ) {
        self.specialty = specialty
        self.route = route
        self.providerId = providerId
        self.model = model
        self.modelID = modelID
        self.modelLabel = modelLabel
        self.usedFallback = usedFallback
    }
}

public enum CapabilityDispatchResolver {
    private static let tokenKeywords: [String] = [
        "token", "palette", "color", "colour", "hex", "theme", "dark mode",
        "light mode", "wcag", "contrast", "typography", "type scale",
        "font scale", "semantic", "primitive", "radius"
    ]

    private static let spatial3DKeywords: [String] = [
        "3d", "shader", "mesh", "sculpture", "spatial", "scene3d", "torus",
        "cylinder", "cone", "pyramid", "capsule", "chamfer", "bevel",
        "metallic", "roughness", "camera angle", "chrome"
    ]

    private static let visual2DKeywords: [String] = [
        "2d", "svg", "icon", "logo", "illustration", "mockup", "poster",
        "diagram", "wireframe", "emblem"
    ]

    private static let codegenKeywords: [String] = [
        "component", "swiftui", "react", "tailwind", "ferro-ui", "css",
        "html", "xaml", "gtk", "patch", "repo", "codegen", "upsert", "refactor"
    ]

    private static let designEyeKeywords: [String] = [
        "audit", "slop", "critique", "hierarchy", "polish", "visual review",
        "ux", "alignment", "clipping", "overlap", "drift"
    ]

    private static let referenceKeywords: [String] = [
        "mobbin", "pattern", "inspiration", "reference", "user flow", "benchmark"
    ]

    private static let offlineKeywords: [String] = [
        "offline", "ollama", "local model", "quick edit", "fast edit"
    ]

    public static func classify(prompt: String, screen: StudioScreen) -> [CapabilitySpecialty] {
        let lower = prompt.lowercased()
        let matchesToken = containsAny(lower, keywords: tokenKeywords) || containsHexColor(lower)
        let matches3D = containsAny(lower, keywords: spatial3DKeywords)
        let matches2D = containsAny(lower, keywords: visual2DKeywords)
        let matchesCodegen = containsAny(lower, keywords: codegenKeywords) || containsWord(lower, word: "pr")
        let matchesDesignEye = containsAny(lower, keywords: designEyeKeywords)
        let matchesRef = containsAny(lower, keywords: referenceKeywords)
        let matchesOffline = containsAny(lower, keywords: offlineKeywords)

        if screen == .assetForge {
            var forgeOrder: [CapabilitySpecialty] = []
            if matches2D && !matches3D {
                forgeOrder.append(.mockup2dImage)
            } else if matches3D && !matches2D {
                forgeOrder.append(.model3dSpatial)
            } else if matches3D && matches2D {
                let first3D = firstMatchIndex(in: lower, keywords: spatial3DKeywords) ?? Int.max
                let first2D = firstMatchIndex(in: lower, keywords: visual2DKeywords) ?? Int.max
                if first2D < first3D {
                    forgeOrder.append(contentsOf: [.mockup2dImage, .model3dSpatial])
                } else {
                    forgeOrder.append(contentsOf: [.model3dSpatial, .mockup2dImage])
                }
            } else {
                forgeOrder.append(.model3dSpatial)
            }
            return forgeOrder
        }

        var ordered: [CapabilitySpecialty] = []
        if matchesDesignEye { ordered.append(.uiDesignEye) }
        if matchesToken { ordered.append(.tokenArchitecture) }
        if matchesCodegen { ordered.append(.frontendCodegen) }
        if matches3D { ordered.append(.model3dSpatial) }
        if matches2D { ordered.append(.mockup2dImage) }
        if matchesRef { ordered.append(.patternReference) }
        if matchesOffline { ordered.append(.offlineFastEdit) }

        if ordered.isEmpty {
            return [defaultSpecialty(for: screen)]
        }
        return ordered
    }

    public static func resolveTarget(
        for specialty: CapabilitySpecialty,
        routes: [CapabilityRoute],
        providerGroups: [DetectedProviderGroup],
        selectedModelID: String
    ) -> ResolvedDispatchTarget {
        let route = routes.first(where: { $0.specialty == specialty.rawValue })
        let primaryProviderId = (route?.providerId).flatMap { $0.isEmpty ? nil : $0 } ?? specialty.defaultProviderId
        let fallbackChain = route?.fallbackChain ?? specialty.defaultFallbackChain

        if let model = findModel(for: primaryProviderId, in: providerGroups, preferredModelID: selectedModelID) {
            return ResolvedDispatchTarget(
                specialty: specialty,
                route: route,
                providerId: primaryProviderId,
                model: model,
                modelID: model.id,
                modelLabel: model.label,
                usedFallback: false
            )
        }

        for fallbackId in fallbackChain where fallbackId.lowercased() != primaryProviderId.lowercased() {
            if let model = findModel(for: fallbackId, in: providerGroups, preferredModelID: selectedModelID) {
                return ResolvedDispatchTarget(
                    specialty: specialty,
                    route: route,
                    providerId: fallbackId,
                    model: model,
                    modelID: model.id,
                    modelLabel: model.label,
                    usedFallback: true
                )
            }
        }

        if !selectedModelID.isEmpty, let selected = findExactModel(id: selectedModelID, in: providerGroups) {
            return ResolvedDispatchTarget(
                specialty: specialty,
                route: route,
                providerId: selected.harnessId,
                model: selected,
                modelID: selected.id,
                modelLabel: selected.label,
                usedFallback: true
            )
        }

        if let anyModel = providerGroups.first?.models.first {
            return ResolvedDispatchTarget(
                specialty: specialty,
                route: route,
                providerId: anyModel.harnessId,
                model: anyModel,
                modelID: anyModel.id,
                modelLabel: anyModel.label,
                usedFallback: true
            )
        }

        if !selectedModelID.isEmpty {
            return ResolvedDispatchTarget(
                specialty: specialty,
                route: route,
                providerId: primaryProviderId,
                model: nil,
                modelID: selectedModelID,
                modelLabel: selectedModelID,
                usedFallback: true
            )
        }

        return ResolvedDispatchTarget(
            specialty: specialty,
            route: route,
            providerId: primaryProviderId,
            model: nil,
            modelID: "",
            modelLabel: "Unavailable",
            usedFallback: false
        )
    }

    private static func defaultSpecialty(for screen: StudioScreen) -> CapabilitySpecialty {
        switch screen {
        case .projects: return .frontendCodegen
        case .designSystem: return .tokenArchitecture
        case .appDesigner: return .uiDesignEye
        case .assetForge: return .model3dSpatial
        case .brand: return .mockup2dImage
        case .knowledge: return .uiDesignEye
        case .router: return .uiDesignEye
        case .connectors: return .patternReference
        case .storage: return .offlineFastEdit
        case .cliMcp: return .frontendCodegen
        }
    }

    private static func findExactModel(id: String, in groups: [DetectedProviderGroup]) -> DetectedModel? {
        for group in groups {
            if let model = group.models.first(where: { $0.id == id }) {
                return model
            }
        }
        return nil
    }

    private static func findModel(
        for providerId: String,
        in groups: [DetectedProviderGroup],
        preferredModelID: String
    ) -> DetectedModel? {
        let lower = providerId.lowercased()
        if let exact = findExactModel(id: providerId, in: groups) {
            return exact
        }
        var matchingModels: [DetectedModel] = []
        for group in groups {
            let groupMatches = providerMatches(providerId: lower, group: group)
            for model in group.models {
                if groupMatches || modelMatchesProvider(providerId: lower, model: model) {
                    matchingModels.append(model)
                }
            }
        }
        if !preferredModelID.isEmpty, let preferred = matchingModels.first(where: { $0.id == preferredModelID }) {
            return preferred
        }
        return matchingModels.first
    }

    private static func providerMatches(providerId: String, group: DetectedProviderGroup) -> Bool {
        let gp = group.provider.lowercased()
        let gh = group.harnessName.lowercased()
        switch providerId {
        case "claude", "anthropic":
            return gp.contains("anthropic") || gh.contains("claude")
        case "codex", "openai":
            return gp.contains("openai") || gh.contains("codex")
        case "ollama", "local":
            return gp.contains("ollama") || gh.contains("ollama")
        case "gemini", "gemini-cli", "google":
            return gp.contains("google") || gh.contains("gemini")
        case "antigravity":
            return gp.contains("antigravity") || gh.contains("antigravity")
        default:
            return gp.contains(providerId) || gh.contains(providerId)
        }
    }

    private static func modelMatchesProvider(providerId: String, model: DetectedModel) -> Bool {
        let mh = model.harnessId.lowercased()
        if mh == providerId { return true }
        switch providerId {
        case "anthropic": return mh == "claude"
        case "openai": return mh == "codex"
        case "local": return mh == "ollama"
        case "gemini", "google": return mh == "gemini-cli"
        default: return false
        }
    }

    private static func containsAny(_ text: String, keywords: [String]) -> Bool {
        keywords.contains { kw in
            if kw.contains(" ") || kw.contains("-") {
                return text.contains(kw)
            }
            return containsWord(text, word: kw)
        }
    }

    private static func containsWord(_ text: String, word: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: word)
        guard let regex = try? NSRegularExpression(pattern: "\\b\(escaped)\\b", options: [.caseInsensitive]) else {
            return text.contains(word)
        }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)) != nil
    }

    private static func containsHexColor(_ text: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: "#[0-9a-f]{3,8}\\b", options: [.caseInsensitive]) else {
            return false
        }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)) != nil
    }

    private static func firstMatchIndex(in text: String, keywords: [String]) -> Int? {
        var best: Int? = nil
        for kw in keywords {
            if let range = text.range(of: kw) {
                let offset = text.distance(from: text.startIndex, to: range.lowerBound)
                if best == nil || offset < best! {
                    best = offset
                }
            }
        }
        return best
    }
}
