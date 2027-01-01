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
    private let modelData: @Sendable (URLRequest) async throws -> Data

    public init(
        configRootURL: URL? = nil,
        ollamaBaseURL: URL? = nil,
        probeOllama: Bool = true,
        modelData: (@Sendable (URLRequest) async throws -> Data)? = nil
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
        self.modelData = modelData ?? { request in try await Self.fetchModelData(request) }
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

        var ollamaOnline = false
        if probeOllama {
            // An old registry report cannot make an offline or decision-only model runnable.
            groupsByProvider.removeValue(forKey: "Local (Ollama)")
            if let liveModels = await localChatModels() {
                ollamaOnline = true
                if !liveModels.isEmpty {
                    groupsByProvider["Local (Ollama)"] = DetectedProviderGroup(
                        provider: "Local (Ollama)", harnessName: "Ollama", authSummary: "Local server",
                        models: liveModels)
                }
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

    private struct ModelIndex: Decodable {
        struct Entry: Decodable { let name: String }
        let models: [Entry]
    }

    private struct ModelQuery: Encodable { let model: String }
    private struct ModelProfile: Decodable {
        let capabilities: [String]?
        let remote_host: String?
        let remote_model: String?
    }

    private static func fetchModelData(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    /// An installed decision or embedding model cannot answer a chat request.
    /// Keep the order from the server, independent of the order in which probes finish.
    private func localChatModels() async -> [DetectedModel]? {
        let request = URLRequest(url: ollamaBaseURL.appendingPathComponent("api/tags"), timeoutInterval: 2)
        guard let data = try? await modelData(request),
              let index = try? JSONDecoder().decode(ModelIndex.self, from: data) else { return nil }
        let names = index.models.map(\.name).filter { !$0.isEmpty }
        var models: [DetectedModel] = []
        for offset in stride(from: 0, to: names.count, by: 4) {
            if Task.isCancelled { return nil }
            let batch = names[offset..<min(offset + 4, names.count)]
            let ordered = await withTaskGroup(of: DetectedModel?.self) { group in
                for name in batch { group.addTask { await chatModel(named: name) } }
                var results: [String: DetectedModel] = [:]
                for await model in group {
                    if let model { results[model.id] = model }
                }
                return batch.compactMap { results[$0] }
            }
            models.append(contentsOf: ordered)
        }
        return HarnessDetectorClient.deduplicateModels(models)
    }

    private func chatModel(named name: String) async -> DetectedModel? {
        var request = URLRequest(url: ollamaBaseURL.appendingPathComponent("api/show"), timeoutInterval: 2)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(ModelQuery(model: name))
        guard let data = try? await modelData(request),
              let profile = try? JSONDecoder().decode(ModelProfile.self, from: data) else { return nil }
        let tag: String
        if let capabilities = profile.capabilities {
            guard capabilities.contains("completion") else { return nil }
            tag = capabilities.contains("vision") ? "Vision" : (name.contains("fast") ? "Fast" : "")
        } else {
            tag = "Unverified"
        }
        let local = ["localhost", "127.0.0.1", "::1", "[::1]"].contains(ollamaBaseURL.host ?? "")
            && profile.capabilities?.contains("completion") == true && profile.remote_host == nil
            && profile.remote_model == nil && !name.lowercased().contains("cloud")
        return DetectedModel(id: name, label: name, tag: tag, harnessId: "ollama", resolvedId: name, localCompletion: local)
    }
}

public enum HarnessDetectorClient {
    public struct RegistryHarnessMeta: Equatable, Sendable {
        public let id: String
        public let displayName: String
        public let version: String?
        public let detected: Bool
    }

    /// Providers in name order. Within a provider the newest version comes first,
    /// then the harness's own default, then the name.
    public static func sortAndOrder(_ groups: [DetectedProviderGroup]) -> [DetectedProviderGroup] {
        groups
            .sorted { $0.provider.localizedCaseInsensitiveCompare($1.provider) == .orderedAscending }
            .map { group in
                let sortedModels = group.models.sorted { a, b in
                    let va = versionParts(of: a.label)
                    let vb = versionParts(of: b.label)
                    if va != vb { return vb.lexicographicallyPrecedes(va) }
                    if (a.tag == "Default") != (b.tag == "Default") { return a.tag == "Default" }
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

            // A model is offered only when the Assistant can start the harness that reported it.
            guard let mappedHarness = AssistantHarness(detectionSource: source)?.rawValue else { continue }

            var parsed: [DetectedModel] = []
            for entry in rawModels {
                guard let id = entry["id"] as? String, !id.isEmpty else { continue }
                let resolvedId = (entry["resolvedId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                // The entry stands for the model that runs. A short name such as `opus` becomes an alias of it.
                let effectiveID = resolvedId ?? id
                let label = humanizeModelLabel(effectiveID)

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
                } else if effectiveID.contains("fast") || effectiveID.contains("haiku") {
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
                    defaultEffort: defaultEffort,
                    aliases: id == effectiveID || id == "default" ? [] : [id]
                ))
            }

            best[source] = SnapshotEntry(timestamp: ts, models: deduplicateModels(parsed))
        }

        return best.mapValues(\.models)
    }

    public static func computeRoutes(
        snapshot: HarnessDiscoverySnapshot,
        overrides: [String: String] = [:]
    ) -> [CapabilityRoute] {
        CapabilitySpecialty.allCases.map { spec in
            let chosen = overrides[spec.rawValue].flatMap { $0.isEmpty ? nil : $0 } ?? spec.defaultProviderId
            let draft = CapabilityRoute(
                specialty: spec.rawValue,
                title: spec.title,
                providerId: chosen,
                fallbackChain: spec.defaultFallbackChain,
                availability: "Unavailable"
            )
            let target = CapabilityDispatchResolver.resolveTarget(
                for: spec,
                routes: [draft],
                providerGroups: snapshot.providerGroups,
                selectedModelID: ""
            )
            let availability: String
            if target.model != nil && !target.usedFallback {
                availability = "Ready"
            } else if target.model != nil && target.usedFallback {
                availability = "Fallback"
            } else {
                availability = "Unavailable"
            }
            return CapabilityRoute(
                specialty: spec.rawValue,
                title: spec.title,
                providerId: chosen,
                fallbackChain: spec.defaultFallbackChain,
                availability: availability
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
        if source.hasPrefix("ollama") {
            return ("Local (Ollama)", "Ollama", "Local server")
        }
        return (source, source, "Detected")
    }

    /// One entry per model, in the order given. A repeat hands its short names to the entry that stays.
    static func deduplicateModels(_ models: [DetectedModel]) -> [DetectedModel] {
        var order: [String] = []
        var kept: [String: DetectedModel] = [:]
        for model in models {
            guard let first = kept[model.id] else {
                order.append(model.id)
                kept[model.id] = model
                continue
            }
            let added = model.aliases.filter { !first.aliases.contains($0) }
            guard !added.isEmpty else { continue }
            kept[model.id] = DetectedModel(
                id: first.id,
                label: first.label,
                tag: first.tag,
                harnessId: first.harnessId,
                resolvedId: first.resolvedId,
                effortValues: first.effortValues,
                defaultEffort: first.defaultEffort,
                aliases: first.aliases + added, localCompletion: first.localCompletion
            )
        }
        return order.compactMap { kept[$0] }
    }

    /// `claude-opus-5-6` reads "Claude Opus 5.6" and `gpt-6.3-astra` reads "GPT-6.3 Astra".
    /// A local model keeps its own name.
    private static func humanizeModelLabel(_ id: String) -> String {
        if id.contains(":") { return id }
        let lower = id.lowercased()
        if lower.hasPrefix("gpt-") {
            let words = id.dropFirst(4).split(separator: "-").map(String.init)
            guard let version = words.first else { return id }
            return (["GPT-\(version)"] + words.dropFirst().map(\.capitalized)).joined(separator: " ")
        }
        if lower.hasPrefix("claude-") {
            let parts = id.dropFirst(7).split(separator: "-").map(String.init)
            let isNumber: (String) -> Bool = { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
            let family = parts.filter { !isNumber($0) }.map(\.capitalized)
            // A long number is a release date, which the name leaves out.
            let version = parts.filter { isNumber($0) && $0.count < 6 }.joined(separator: ".")
            return (["Claude"] + family + (version.isEmpty ? [] : [version])).joined(separator: " ")
        }
        return id
    }

    /// The first version in a name as whole numbers, so that 5.10 is newer than 5.9.
    private static func versionParts(of label: String) -> [Int] {
        guard let match = label.range(of: #"\d+(\.\d+)*"#, options: .regularExpression) else { return [] }
        return label[match].split(separator: ".").compactMap { Int($0) }
    }
}
