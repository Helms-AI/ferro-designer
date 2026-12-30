import Foundation

// Read-only live discovery over ~/.config/harness-detection/ and local Ollama /api/tags.
// Strict security boundary: NEVER reads API keys, auth tokens, .env files, or MCP env maps.

public struct HarnessDiscoverySnapshot: Equatable, Sendable {
    public let detectedHarnessIDs: [String]
    public let configuredMcpServerNames: [String]
    public let providerGroups: [DetectedProviderGroup]
    public let ollamaReachable: Bool

    public init(
        detectedHarnessIDs: [String] = [],
        configuredMcpServerNames: [String] = [],
        providerGroups: [DetectedProviderGroup] = [],
        ollamaReachable: Bool = false
    ) {
        self.detectedHarnessIDs = detectedHarnessIDs
        self.configuredMcpServerNames = configuredMcpServerNames
        self.providerGroups = providerGroups
        self.ollamaReachable = ollamaReachable
    }
}

public protocol HarnessDiscovering: Sendable {
    func discover() async -> HarnessDiscoverySnapshot
}

public struct LiveHarnessDiscoveryService: HarnessDiscovering, Sendable {
    public let configRootURL: URL
    public let ollamaBaseURL: URL
    public let probeOllama: Bool

    public init(
        configRootURL: URL? = nil,
        ollamaBaseURL: URL? = nil,
        probeOllama: Bool = true
    ) {
        self.configRootURL = configRootURL ?? URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".config/harness-detection", isDirectory: true)
        if let ollamaBaseURL {
            self.ollamaBaseURL = ollamaBaseURL
        } else if let envHost = ProcessInfo.processInfo.environment["OLLAMA_HOST"], !envHost.isEmpty {
            let normalized = envHost.hasPrefix("http://") || envHost.hasPrefix("https://")
                ? envHost : "http://\(envHost)"
            self.ollamaBaseURL = URL(string: normalized) ?? URL(string: "http://127.0.0.1:11434")!
        } else {
            self.ollamaBaseURL = URL(string: "http://127.0.0.1:11434")!
        }
        self.probeOllama = probeOllama
    }

    public func discover() async -> HarnessDiscoverySnapshot {
        let registryURL = configRootURL.appendingPathComponent("registry.json")
        let harnessesDir = configRootURL.appendingPathComponent("harnesses", isDirectory: true)
        let modelsDir = configRootURL.appendingPathComponent("models-v1", isDirectory: true)

        let (detectedIDs, registryMeta) = HarnessDetectorClient.parseRegistry(at: registryURL)
        let mcpNames = HarnessDetectorClient.readConfiguredMcpServerNames(
            for: detectedIDs,
            harnessesDir: harnessesDir
        )
        var groupsByProvider: [String: DetectedProviderGroup] = [:]

        // Load latest reported models-v1 snapshot per source.
        let latestBySource = HarnessDetectorClient.parseLatestModelsBySource(in: modelsDir)
        for (source, models) in latestBySource where !models.isEmpty {
            let mapped = HarnessDetectorClient.mapSourceToProvider(source: source, registryMeta: registryMeta)
            let existing = groupsByProvider[mapped.provider]
            let mergedModels = HarnessDetectorClient.deduplicateModels((existing?.models ?? []) + models)
            groupsByProvider[mapped.provider] = DetectedProviderGroup(
                provider: mapped.provider,
                harnessName: mapped.harnessName,
                authSummary: mapped.authSummary,
                models: mergedModels
            )
        }

        // Live Ollama /api/tags probe (2s timeout).
        var ollamaOnline = false
        if probeOllama {
            let liveModels = await fetchLiveOllamaModels(baseURL: ollamaBaseURL)
            if !liveModels.isEmpty {
                ollamaOnline = true
                let existing = groupsByProvider["Local (Ollama)"]
                let merged = HarnessDetectorClient.deduplicateModels(liveModels + (existing?.models ?? []))
                groupsByProvider["Local (Ollama)"] = DetectedProviderGroup(
                    provider: "Local (Ollama)",
                    harnessName: "Ollama",
                    authSummary: "Local server",
                    models: merged
                )
            }
        }

        var allDetected = Set(detectedIDs)
        if ollamaOnline {
            allDetected.insert("ollama")
        }

        let ordered = HarnessDetectorClient.sortAndOrder(Array(groupsByProvider.values))
        return HarnessDiscoverySnapshot(
            detectedHarnessIDs: allDetected.sorted(),
            configuredMcpServerNames: mcpNames,
            providerGroups: ordered,
            ollamaReachable: ollamaOnline
        )
    }

    private func fetchLiveOllamaModels(baseURL: URL) async -> [DetectedModel] {
        let tagsURL = baseURL.appendingPathComponent("api/tags")
        var req = URLRequest(url: tagsURL, timeoutInterval: 2.0)
        req.httpMethod = "GET"
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let models = json["models"] as? [[String: Any]] else {
                return []
            }
            return models.compactMap { entry in
                guard let name = entry["name"] as? String, !name.isEmpty else { return nil }
                return DetectedModel(
                    id: name,
                    label: name,
                    tag: name.contains("fast") ? "Fast" : "",
                    harnessId: "ollama",
                    resolvedId: name,
                    effortValues: [],
                    defaultEffort: nil
                )
            }
        } catch {
            return []
        }
    }
}

public enum HarnessDetectorClient {
    public struct RegistryHarnessMeta: Equatable, Sendable {
        public let id: String
        public let displayName: String
        public let version: String?
        public let detected: Bool
    }

    public static func sortAndOrder(_ groups: [DetectedProviderGroup]) -> [DetectedProviderGroup] {
        groups
            .sorted { $0.provider.localizedCaseInsensitiveCompare($1.provider) == .orderedAscending }
            .map { group in
                let sortedModels = group.models.sorted { a, b in
                    let va = extractVersionKey(a.label)
                    let vb = extractVersionKey(b.label)
                    if va != vb { return va > vb }
                    if a.tag == "Latest" && b.tag != "Latest" { return true }
                    if b.tag == "Latest" && a.tag != "Latest" { return false }
                    return a.label.localizedCaseInsensitiveCompare(b.label) == .orderedAscending
                }
                return DetectedProviderGroup(
                    provider: group.provider,
                    harnessName: group.harnessName,
                    authSummary: group.authSummary,
                    models: sortedModels
                )
            }
    }

    public static func detectInstalledHarnessIDs(registryURL: URL? = nil) -> [String] {
        let url = registryURL ?? URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".config/harness-detection/registry.json")
        return parseRegistry(at: url).0
    }

    public static func parseRegistry(at url: URL) -> ([String], [String: RegistryHarnessMeta]) {
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ([], [:])
        }

        var ids = Set<String>()
        if let detectedArr = json["detectedIds"] as? [String] {
            for id in detectedArr where !id.isEmpty {
                ids.insert(id)
            }
        }

        var metaByID: [String: RegistryHarnessMeta] = [:]
        // Real harness-detection schema stores "harnesses" as a dictionary keyed by id.
        if let dict = json["harnesses"] as? [String: [String: Any]] {
            for (key, entry) in dict {
                let id = (entry["id"] as? String) ?? key
                let detected = (entry["detected"] as? Bool) ?? ids.contains(id)
                let display = (entry["displayName"] as? String) ?? id
                let version = entry["version"] as? String
                metaByID[id] = RegistryHarnessMeta(id: id, displayName: display, version: version, detected: detected)
                if detected {
                    ids.insert(id)
                }
            }
        }

        return (ids.sorted(), metaByID)
    }

    public static func readConfiguredMcpServerNames(for harnessIDs: [String], harnessesDir: URL) -> [String] {
        var names = Set<String>()
        for id in harnessIDs {
            // Only read server names list — never touch env, secrets, tokens, or command args.
            guard let safeID = try? PathValidator.validateSlug(id) else { continue }
            let url = harnessesDir.appendingPathComponent("\(safeID).json")
            guard let data = try? Data(contentsOf: url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let servers = json["configuredMcpServers"] as? [String] else {
                continue
            }
            for s in servers where !s.isEmpty {
                names.insert(s)
            }
        }
        return names.sorted()
    }

    public static func parseLatestModelsBySource(in modelsDir: URL) -> [String: [DetectedModel]] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: modelsDir, includingPropertiesForKeys: nil) else {
            return [:]
        }

        struct SnapshotEntry {
            let timestamp: Double
            let models: [DetectedModel]
        }

        var best: [String: SnapshotEntry] = [:]
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let result = json["result"] as? [String: Any],
                  let status = result["status"] as? String, status == "reported",
                  let source = result["source"] as? String,
                  let rawModels = result["models"] as? [[String: Any]] else {
                continue
            }
            let ts: Double
            if let num = json["timestamp"] as? Double {
                ts = num
            } else if let intNum = json["timestamp"] as? Int {
                ts = Double(intNum)
            } else {
                ts = 0
            }

            if let prev = best[source], prev.timestamp >= ts {
                continue
            }

            let harnessId = harnessID(forSource: source)
            // Skip harnesses we cannot execute directly when they duplicate primary providers.
            guard let mappedHarness = harnessId else { continue }

            var parsed: [DetectedModel] = []
            for entry in rawModels {
                guard let id = entry["id"] as? String, !id.isEmpty else { continue }
                let resolvedId = entry["resolvedId"] as? String
                let effectiveID = (id == "default" && resolvedId != nil) ? resolvedId! : id
                let label = humanizeModelLabel(effectiveID, resolvedId: resolvedId)

                var effortValues: [String] = []
                var defaultEffort: String? = nil
                if let effort = entry["effort"] as? [String: Any],
                   (effort["status"] as? String) == "reported" {
                    effortValues = (effort["values"] as? [String]) ?? []
                    defaultEffort = effort["default"] as? String
                }

                let tag: String
                if id == "default" {
                    tag = "Default"
                } else if id.contains("fast") || id.contains("haiku") {
                    tag = "Fast"
                } else {
                    tag = ""
                }

                parsed.append(DetectedModel(
                    id: effectiveID,
                    label: label,
                    tag: tag,
                    harnessId: mappedHarness,
                    resolvedId: resolvedId,
                    effortValues: effortValues,
                    defaultEffort: defaultEffort
                ))
            }

            best[source] = SnapshotEntry(timestamp: ts, models: parsed)
        }

        return best.mapValues(\.models)
    }

    public static func computeRoutes(
        snapshot: HarnessDiscoverySnapshot,
        overrides: [String: String] = [:]
    ) -> [CapabilityRoute] {
        let detected = Set(snapshot.detectedHarnessIDs)
        let mcp = Set(snapshot.configuredMcpServerNames.map { $0.lowercased() })

        func status(primary: String, fallbacks: [String]) -> String {
            if detected.contains(primary) || mcp.contains(primary.lowercased()) {
                return "Ready"
            }
            if fallbacks.contains(where: { detected.contains($0) || mcp.contains($0.lowercased()) }) {
                return "Fallback"
            }
            return "Unavailable"
        }

        let specs: [(String, String, String, [String])] = [
            ("ui_design_eye", "UI Design Eye", "claude", ["codex", "ollama"]),
            ("token_architecture", "Token Architecture", "claude", ["codex", "ollama"]),
            ("frontend_codegen", "Frontend Codegen", "claude", ["codex", "antigravity"]),
            ("mockup_2d_image", "2D Mockups & PBR", "antigravity", ["claude", "codex", "ollama"]),
            ("model_3d_spatial", "3D Objects & Shaders", "codex", ["claude", "ollama"]),
            ("pattern_reference", "Pattern Reference", "mobbin", ["claude"]),
            ("offline_fast_edit", "Offline Fast Edit", "ollama", ["claude", "codex"])
        ]

        return specs.map { (specialty, title, defaultProvider, fallbacks) in
            let chosen = overrides[specialty].flatMap { $0.isEmpty ? nil : $0 } ?? defaultProvider
            return CapabilityRoute(
                specialty: specialty,
                title: title,
                providerId: chosen,
                fallbackChain: fallbacks,
                availability: status(primary: chosen, fallbacks: fallbacks)
            )
        }
    }

    static func mapSourceToProvider(
        source: String,
        registryMeta: [String: RegistryHarnessMeta]
    ) -> (provider: String, harnessName: String, authSummary: String) {
        if source.hasPrefix("claude") {
            let ver = registryMeta["claude"]?.version.map { "v\($0)" } ?? "CLI login"
            return ("Anthropic", "Claude Code", "CLI · \(ver)")
        }
        if source.hasPrefix("codex") {
            let ver = registryMeta["codex"]?.version.map { "v\($0)" } ?? "CLI login"
            return ("OpenAI", "Codex", "CLI · \(ver)")
        }
        if source.hasPrefix("gemini") {
            return ("Google", "Gemini CLI", "CLI login")
        }
        if source.hasPrefix("ollama") {
            return ("Local (Ollama)", "Ollama", "Local server")
        }
        return (source, source, "Detected")
    }

    private static func harnessID(forSource source: String) -> String? {
        if source.hasPrefix("claude") { return "claude" }
        if source.hasPrefix("codex") { return "codex" }
        if source.hasPrefix("gemini") { return "gemini-cli" }
        if source.hasPrefix("ollama") { return "ollama" }
        return nil
    }

    static func deduplicateModels(_ models: [DetectedModel]) -> [DetectedModel] {
        var seen = Set<String>()
        var out: [DetectedModel] = []
        for m in models where !seen.contains(m.id) {
            seen.insert(m.id)
            out.append(m)
        }
        return out
    }

    private static func humanizeModelLabel(_ id: String, resolvedId: String?) -> String {
        if id.contains(":") { return id }
        let base = resolvedId ?? id
        if base.lowercased().hasPrefix("gpt-") {
            return base.replacingOccurrences(of: "gpt-", with: "GPT-")
                .replacingOccurrences(of: "-astra", with: " Astra")
                .replacingOccurrences(of: "-sol", with: " Sol")
                .replacingOccurrences(of: "-terra", with: " Terra")
        }
        if base.lowercased().hasPrefix("claude-") {
            let parts = base.split(separator: "-").map { $0.capitalized }
            return parts.joined(separator: " ")
        }
        return base
    }

    private static func extractVersionKey(_ label: String) -> Double {
        let pattern = #"(\d+(?:\.\d+)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: label, range: NSRange(label.startIndex..<label.endIndex, in: label)),
              let range = Range(match.range(at: 1), in: label),
              let num = Double(label[range]) else {
            return -1.0
        }
        return num
    }
}
