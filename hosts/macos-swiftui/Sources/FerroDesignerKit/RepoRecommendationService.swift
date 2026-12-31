import Foundation

// MARK: - AI-Assisted Repository Recommendations

public enum RepoRecommendationConfidence: String, Codable, Equatable, Sendable {
    case high
    case medium
    case suggested

    public var label: String {
        switch self {
        case .high: return "High match"
        case .medium: return "Match"
        case .suggested: return "Suggested"
        }
    }

    public var rank: Int {
        switch self {
        case .high: return 3
        case .medium: return 2
        case .suggested: return 1
        }
    }
}

public enum RepoRecommendationSource: Equatable, Sendable {
    case aiAssisted(modelLabel: String)
    case heuristic

    public var label: String {
        switch self {
        case .aiAssisted(let modelLabel):
            return "AI-assisted via \(modelLabel)"
        case .heuristic:
            return "Smart match"
        }
    }
}

public struct RepoRecommendation: Identifiable, Equatable, Sendable {
    public var id: String { fullName.lowercased() }
    public let fullName: String
    public let owner: String
    public let description: String
    public let reason: String
    public let confidence: RepoRecommendationConfidence
    public let score: Double
    public let localCheckoutPath: String?
    public let detectedStack: DetectedRepoStack?
    public let isPrivate: Bool
    public let updatedAt: String
    public let source: RepoRecommendationSource

    public init(
        fullName: String,
        owner: String,
        description: String,
        reason: String,
        confidence: RepoRecommendationConfidence,
        score: Double,
        localCheckoutPath: String? = nil,
        detectedStack: DetectedRepoStack? = nil,
        isPrivate: Bool = false,
        updatedAt: String = "",
        source: RepoRecommendationSource = .heuristic
    ) {
        self.fullName = fullName
        self.owner = owner
        self.description = description
        self.reason = reason
        self.confidence = confidence
        self.score = score
        self.localCheckoutPath = localCheckoutPath
        self.detectedStack = detectedStack
        self.isPrivate = isPrivate
        self.updatedAt = updatedAt
        self.source = source
    }
}

public struct RepoRecommendationResult: Equatable, Sendable {
    public let projectId: String
    public let recommendations: [RepoRecommendation]
    public let source: RepoRecommendationSource
    public let generatedAt: Date
    public let note: String?

    public init(
        projectId: String,
        recommendations: [RepoRecommendation],
        source: RepoRecommendationSource,
        generatedAt: Date = Date(),
        note: String? = nil
    ) {
        self.projectId = projectId
        self.recommendations = recommendations
        self.source = source
        self.generatedAt = generatedAt
        self.note = note
    }
}

public protocol RepoRecommending: Sendable {
    func recommend(
        project: GitHubProject,
        designSystem: DesignSystemModel?,
        availableRepos: [GitHubRepoSummary],
        githubService: any GitHubServing,
        modelID: String,
        modelLabel: String,
        dismissedFullNames: Set<String>
    ) async -> RepoRecommendationResult
}

public struct LiveRepoRecommendationService: RepoRecommending, Sendable {
    public let assistantEngine: any AssistantServing

    private static let stopWords: Set<String> = [
        "the", "and", "for", "with", "from", "that", "this", "app", "apps",
        "web", "api", "core", "base", "main", "new", "our", "your", "design",
        "system", "theme", "tokens", "repo", "repository", "project", "cross",
        "platform", "native", "built", "interface", "tool", "tools", "code",
        "default", "custom", "light", "dark", "mode"
    ]

    public init(assistantEngine: any AssistantServing = LiveAssistantEngine()) {
        self.assistantEngine = assistantEngine
    }

    public func recommend(
        project: GitHubProject,
        designSystem: DesignSystemModel?,
        availableRepos: [GitHubRepoSummary],
        githubService: any GitHubServing,
        modelID: String,
        modelLabel: String,
        dismissedFullNames: Set<String>
    ) async -> RepoRecommendationResult {
        let linkedSet = Set(project.repos.map { $0.fullName.lowercased() })
        let dismissedSet = Set(dismissedFullNames.map { $0.lowercased() })

        let eligible = availableRepos.filter { repo in
            let key = repo.nameWithOwner.lowercased()
            return !repo.isArchived && !linkedSet.contains(key) && !dismissedSet.contains(key)
        }

        guard !eligible.isEmpty else {
            return RepoRecommendationResult(
                projectId: project.id,
                recommendations: [],
                source: .heuristic,
                note: "No unlinked repositories available."
            )
        }

        let scored = Self.preScoreCandidates(
            eligible: eligible,
            project: project,
            designSystem: designSystem,
            githubService: githubService
        )

        let shortlist = Self.buildShortlist(from: scored, maxCount: 40)
        let repoLookup = Dictionary(
            uniqueKeysWithValues: eligible.map { ($0.nameWithOwner.lowercased(), $0) }
        )

        let trimmedModelID = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLabel = modelLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedModelID.isEmpty, !shortlist.isEmpty {
            let effectiveLabel = trimmedLabel.isEmpty ? trimmedModelID : trimmedLabel
            let prompt = Self.buildPrompt(
                project: project,
                designSystem: designSystem,
                shortlist: shortlist
            )
            let context = AssistantContext(
                screen: .projects,
                executionMode: .autoParallel,
                palette: .resolve(.ferro),
                project: project,
                designSystem: designSystem,
                routedSpecialty: .frontendCodegen
            )
            let res = await assistantEngine.respond(
                prompt: prompt,
                modelID: trimmedModelID,
                modelLabel: effectiveLabel,
                context: context
            )
            switch res {
            case .success(let reply):
                let parsed = Self.parseAIResponse(
                    raw: reply.text,
                    allowedRepos: repoLookup,
                    linkedSet: linkedSet,
                    dismissedSet: dismissedSet,
                    githubService: githubService,
                    modelLabel: effectiveLabel
                )
                if !parsed.isEmpty {
                    return RepoRecommendationResult(
                        projectId: project.id,
                        recommendations: parsed,
                        source: .aiAssisted(modelLabel: effectiveLabel),
                        note: nil
                    )
                }
                let fallback = Self.heuristicRecommendations(from: scored)
                return RepoRecommendationResult(
                    projectId: project.id,
                    recommendations: fallback,
                    source: .heuristic,
                    note: "Model response had no valid repository matches — showing smart matches."
                )
            case .failure(let err):
                let fallback = Self.heuristicRecommendations(from: scored)
                return RepoRecommendationResult(
                    projectId: project.id,
                    recommendations: fallback,
                    source: .heuristic,
                    note: "AI ranking unavailable (\(err.localizedDescription)) — showing smart matches."
                )
            }
        }

        let fallback = Self.heuristicRecommendations(from: scored)
        return RepoRecommendationResult(
            projectId: project.id,
            recommendations: fallback,
            source: .heuristic,
            note: trimmedModelID.isEmpty ? "No AI harness selected — showing smart matches." : nil
        )
    }

    // MARK: - Deterministic Pre-Scoring & Shortlisting

    public struct ScoredCandidate: Equatable, Sendable {
        public let repo: GitHubRepoSummary
        public let score: Double
        public let reason: String
        public let localCheckoutPath: String?
        public let detectedStack: DetectedRepoStack?
    }

    public static func preScoreCandidates(
        eligible: [GitHubRepoSummary],
        project: GitHubProject,
        designSystem: DesignSystemModel?,
        githubService: any GitHubServing
    ) -> [ScoredCandidate] {
        let projectKeywords = extractKeywords(from: [project.name, project.id])
        let dsKeywords = extractKeywords(from: [
            designSystem?.name ?? "",
            designSystem?.id ?? "",
            designSystem?.tagline ?? "",
            designSystem?.origin?.sourceName ?? ""
        ])
        let linkedOwners = Set(project.repos.compactMap { repo -> String? in
            let owner = repo.fullName.split(separator: "/").first.map { String($0).lowercased() }
            return (owner?.isEmpty == false) ? owner : nil
        })
        let linkedPrefixes = extractRepoPrefixes(from: project.repos.map(\.fullName))
        let allKeywords = projectKeywords.union(dsKeywords).union(linkedPrefixes)

        let now = Date()
        let isoParser = ISO8601DateFormatter()
        isoParser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoFallback = ISO8601DateFormatter()

        var prelim: [(repo: GitHubRepoSummary, score: Double, reasons: [String])] = []
        prelim.reserveCapacity(eligible.count)

        for repo in eligible {
            let repoName = repo.nameWithOwner.split(separator: "/").last.map { String($0).lowercased() } ?? repo.nameWithOwner.lowercased()
            let repoTokens = tokenize(repoName)
            let descTokens = tokenize(repo.description)
            let ownerLower = repo.owner.lowercased()

            var score = 0.0
            var reasons: [String] = []

            let matchedProjectName = projectKeywords.filter { kw in
                repoName == kw || repoName.hasPrefix("\(kw)-") || repoName.hasPrefix("\(kw)_") || repoTokens.contains(kw)
            }
            if !matchedProjectName.isEmpty {
                let isExactOrPrefix = projectKeywords.contains(where: { repoName == $0 || repoName.hasPrefix("\($0)-") || repoName.hasPrefix("\($0)_") })
                score += isExactOrPrefix ? 0.65 : 0.48
                reasons.append("Matches project '\(project.name)'")
            }

            let matchedDSInName = dsKeywords.filter { kw in
                !projectKeywords.contains(kw) && (repoTokens.contains(kw) || repoName.contains(kw))
            }
            if !matchedDSInName.isEmpty {
                score += 0.35
                if let dsName = designSystem?.name, !dsName.isEmpty {
                    reasons.append("Matches design system '\(dsName)'")
                }
            }

            let descMatches = allKeywords.filter { descTokens.contains($0) }
            if !descMatches.isEmpty {
                score += min(0.32, Double(descMatches.count) * 0.16)
                if reasons.isEmpty {
                    reasons.append("Description references \(descMatches.sorted().prefix(2).joined(separator: ", "))")
                }
            }

            if !linkedOwners.isEmpty && linkedOwners.contains(ownerLower) {
                score += 0.25
                reasons.append("Same owner (\(repo.owner)) as linked repos")
            }

            if !repo.updatedAt.isEmpty,
               let date = isoParser.date(from: repo.updatedAt) ?? isoFallback.date(from: repo.updatedAt) {
                let days = max(0, now.timeIntervalSince(date) / 86_400.0)
                if days <= 14 {
                    score += 0.08
                } else if days <= 60 {
                    score += 0.04
                }
            }

            let reason = reasons.isEmpty
                ? (repo.description.isEmpty ? "Recent repository in \(repo.owner)" : repo.description)
                : reasons.prefix(2).joined(separator: " · ")
            prelim.append((repo: repo, score: score, reasons: [reason]))
        }

        prelim.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.repo.updatedAt != b.repo.updatedAt { return a.repo.updatedAt > b.repo.updatedAt }
            return a.repo.nameWithOwner.localizedCaseInsensitiveCompare(b.repo.nameWithOwner) == .orderedAscending
        }

        // Enrich top 30 candidates with local checkout & runtime stack detection.
        var results: [ScoredCandidate] = []
        results.reserveCapacity(prelim.count)
        for (idx, item) in prelim.enumerated() {
            var localPath: String? = nil
            var stack: DetectedRepoStack? = nil
            var adjustedScore = item.score
            var finalReason = item.reasons.first ?? ""
            if idx < 30, let localURL = githubService.detectLocalCheckout(for: item.repo.nameWithOwner) {
                localPath = localURL.path
                stack = githubService.detectRepoStack(at: localURL)
                if adjustedScore > 0 {
                    adjustedScore += 0.12
                }
                if let stack, !finalReason.localizedCaseInsensitiveContains(stack.displayName) {
                    finalReason += " · Local \(stack.displayName)"
                }
            }
            results.append(ScoredCandidate(
                repo: item.repo,
                score: min(1.0, adjustedScore),
                reason: finalReason,
                localCheckoutPath: localPath,
                detectedStack: stack
            ))
        }

        return results.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.repo.updatedAt != b.repo.updatedAt { return a.repo.updatedAt > b.repo.updatedAt }
            return a.repo.nameWithOwner.localizedCaseInsensitiveCompare(b.repo.nameWithOwner) == .orderedAscending
        }
    }

    private static func buildShortlist(from scored: [ScoredCandidate], maxCount: Int) -> [ScoredCandidate] {
        guard scored.count > maxCount else { return scored }
        let topHits = Array(scored.prefix(28))
        var seen = Set(topHits.map { $0.repo.nameWithOwner.lowercased() })
        let recentRemainder = scored
            .dropFirst(28)
            .sorted { $0.repo.updatedAt > $1.repo.updatedAt }
        var combined = topHits
        for item in recentRemainder where combined.count < maxCount {
            let key = item.repo.nameWithOwner.lowercased()
            if seen.insert(key).inserted {
                combined.append(item)
            }
        }
        return combined
    }

    private static func heuristicRecommendations(from scored: [ScoredCandidate]) -> [RepoRecommendation] {
        scored
            .filter { $0.score >= 0.25 }
            .prefix(8)
            .map { item in
                let conf: RepoRecommendationConfidence
                if item.score >= 0.65 {
                    conf = .high
                } else if item.score >= 0.40 {
                    conf = .medium
                } else {
                    conf = .suggested
                }
                return RepoRecommendation(
                    fullName: item.repo.nameWithOwner,
                    owner: item.repo.owner,
                    description: item.repo.description,
                    reason: item.reason,
                    confidence: conf,
                    score: item.score,
                    localCheckoutPath: item.localCheckoutPath,
                    detectedStack: item.detectedStack,
                    isPrivate: item.repo.isPrivate,
                    updatedAt: item.repo.updatedAt,
                    source: .heuristic
                )
            }
    }

    // MARK: - AI Ranking Prompt & Strict Response Validation

    public static func buildPrompt(
        project: GitHubProject,
        designSystem: DesignSystemModel?,
        shortlist: [ScoredCandidate]
    ) -> String {
        let dsSummary = designSystem.map { ds in
            let tag = ds.tagline.isEmpty ? "" : " — \(ds.tagline)"
            return "\(ds.name) (\(ds.id))\(tag)"
        } ?? "none"
        let linkedSummary = project.repos.isEmpty
            ? "none"
            : project.repos.map(\.fullName).joined(separator: ", ")

        let lines = shortlist.enumerated().map { idx, item in
            let desc = item.repo.description.isEmpty ? "no description" : String(item.repo.description.prefix(120))
            let localTag = item.detectedStack.map { " [local:\($0.displayName)]" } ?? (item.localCheckoutPath != nil ? " [local]" : "")
            return "\(idx + 1). \(item.repo.nameWithOwner)\(localTag) — \(desc)"
        }.joined(separator: "\n")

        return """
        Rank up to 8 GitHub repositories from the candidate list below that belong in the user's design project and would benefit from sharing its design system.

        Project: \(project.name) (id: \(project.id))
        Bound design system: \(dsSummary)
        Already linked repos: \(linkedSummary)

        Candidate repositories (ONLY pick exact fullName values from this list):
        \(lines)

        Respond with ONLY a single JSON object (no markdown fences, no extra prose):
        {"recommendations":[{"fullName":"owner/repo","confidence":"high","reason":"Concise reason under 90 chars"}]}
        Valid confidence values: "high", "medium", "suggested".
        """
    }

    private struct RawRecommendationPayload: Decodable {
        let recommendations: [RawRecommendationEntry]?
    }

    private struct RawRecommendationEntry: Decodable {
        let fullName: String?
        let confidence: String?
        let reason: String?
    }

    public static func parseAIResponse(
        raw: String,
        allowedRepos: [String: GitHubRepoSummary],
        linkedSet: Set<String>,
        dismissedSet: Set<String>,
        githubService: any GitHubServing,
        modelLabel: String
    ) -> [RepoRecommendation] {
        guard let jsonString = LiveHarnessAssetGenerator.extractOutermostJSONObject(from: raw),
              let data = jsonString.data(using: .utf8),
              let payload = try? JSONDecoder().decode(RawRecommendationPayload.self, from: data),
              let entries = payload.recommendations else {
            return []
        }

        var seen = Set<String>()
        var results: [RepoRecommendation] = []
        for entry in entries {
            guard let rawName = entry.fullName?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawName.isEmpty else { continue }
            let key = rawName.lowercased()
            // Drop hallucinated, archived, linked, dismissed, or duplicate entries.
            guard let repo = allowedRepos[key],
                  !repo.isArchived,
                  !linkedSet.contains(key),
                  !dismissedSet.contains(key),
                  seen.insert(key).inserted else {
                continue
            }

            let conf = RepoRecommendationConfidence(rawValue: (entry.confidence ?? "").lowercased()) ?? .suggested
            let reasonText = (entry.reason?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
                $0.isEmpty ? nil : String($0.prefix(120))
            } ?? "Recommended for this project"
            let localURL = githubService.detectLocalCheckout(for: repo.nameWithOwner)
            let stack = localURL.flatMap { githubService.detectRepoStack(at: $0) }
            let score: Double = conf == .high ? 0.92 : (conf == .medium ? 0.68 : 0.45)

            results.append(RepoRecommendation(
                fullName: repo.nameWithOwner,
                owner: repo.owner,
                description: repo.description,
                reason: reasonText,
                confidence: conf,
                score: score,
                localCheckoutPath: localURL?.path,
                detectedStack: stack,
                isPrivate: repo.isPrivate,
                updatedAt: repo.updatedAt,
                source: .aiAssisted(modelLabel: modelLabel)
            ))
            if results.count >= 10 { break }
        }
        return results
    }

    // MARK: - Tokenization Helpers

    private static func extractKeywords(from inputs: [String]) -> Set<String> {
        var out = Set<String>()
        for input in inputs {
            for tok in tokenize(input) where tok.count >= 3 && !stopWords.contains(tok) {
                out.insert(tok)
            }
        }
        return out
    }

    private static func extractRepoPrefixes(from fullNames: [String]) -> Set<String> {
        var out = Set<String>()
        for full in fullNames {
            let repoName = full.split(separator: "/").last.map(String.init) ?? full
            if let first = tokenize(repoName).first, first.count >= 3, !stopWords.contains(first) {
                out.insert(first)
            }
        }
        return out
    }

    private static func tokenize(_ text: String) -> [String] {
        text.lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { $0.count >= 2 }
    }
}
