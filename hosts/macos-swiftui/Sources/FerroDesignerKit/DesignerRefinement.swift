import Foundation

enum DesignerSpecialist: String, CaseIterable, Codable, Sendable {
    case direction, brand, interface, usability, illustration, motion, accessibility, implementation, review

    var route: CapabilitySpecialty {
        switch self {
        case .brand, .accessibility: .tokenArchitecture
        case .implementation, .motion: .frontendCodegen
        case .illustration: .mockup2dImage
        case .direction, .interface, .usability, .review: .uiDesignEye
        }
    }

    var focus: String {
        switch self {
        case .direction: "Make a clear compositional choice and explain the audience it serves."
        case .brand: "Check continuity of the identity, approved marks and their usage."
        case .interface: "Evaluate hierarchy, alignment, contrast and states."
        case .usability: "Trace one complete task and flag friction or missing recovery."
        case .illustration: "Propose art direction, framing, usage rights and fallback art."
        case .motion: "Specify duration, trigger, interruption and a reduced-motion alternative."
        case .accessibility: "Check keyboard order, focus, accessible names, resizing and contrast."
        case .implementation: "Preserve existing state, callbacks and routes. Specify a reversible implementation."
        case .review: "Act as an independent reviewer. State observed risks and what is untested."
        }
    }
}

struct DesignerReviewLimits: Codable, Equatable, Sendable {
    let reviewers: [String]
    let passes: Int
    let calls: Int

    init?(_ args: StudioToolArguments) throws {
        let passes = try args.int("refinement_passes", in: 0...2) ?? 0
        guard args["review_models"] != nil else {
            _ = try args.int("max_calls", in: 1...1)
            guard passes == 0 else { throw StudioToolError.missingArgument("review_models") }
            return nil
        }
        let names = args.textList("review_models") ?? []
        guard (1...2).contains(names.count), Set(names).count == names.count,
              names.allSatisfy({ !$0.isEmpty && $0.count <= 128 && $0 == SecretRedactor.redact($0) }) else {
            throw StudioToolError.invalidArgument(name: "review_models", reason: "choose one or two distinct local chat models")
        }
        guard let budget = try args.int("max_calls", in: (names.count + 1)...9) else {
            throw StudioToolError.missingArgument("max_calls")
        }
        self.reviewers = names
        self.passes = passes
        self.calls = budget
    }

    func validate(lead: AssistantModelRun, groups: [DetectedProviderGroup], director: Bool) throws {
        guard !director else {
            throw StudioToolError.failed("Director mode reviews each step separately. Request a single draft.")
        }
        let models = [lead.modelID] + reviewers
        guard lead.harness == .ollama, Set(models).count == models.count,
              models.allSatisfy({ name in
                  groups.flatMap(\.models).contains { $0.id == name && $0.harnessId == "ollama" && $0.localCompletion == true }
              }) else {
            throw StudioToolError.failed("Choose a local chat lead and different verified local reviewers.")
        }
    }
}

public struct DesignerCritique: Codable, Equatable, Sendable {
    public let reviewer: String
    public let verdict: String
    public let score: Int
    public let evidence: String

    init?(reviewer: String, reply: String) {
        let lines = reply.split(separator: "\n", maxSplits: 1)
        guard lines.count == 2 else { return nil }
        let fields = lines[0].split(separator: " ")
        guard fields.count == 2, ["PASS","REVISE","REGRESSION"].contains(fields[0]),
              let score = Int(fields[1]), (0...100).contains(score) else { return nil }
        let evidence = lines[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !evidence.isEmpty else { return nil }
        self.reviewer = reviewer
        self.verdict = String(fields[0])
        self.score = score
        self.evidence = String(evidence.prefix(2000))
    }
}

public struct DesignerDraftRound: Codable, Equatable, Sendable {
    public let draft: String
    public let critiques: [DesignerCritique]
    var score: Int { critiques.map(\.score).min() ?? 0 }
}

public struct DesignerComparison: Codable, Equatable, Sendable {
    public internal(set) var calls = 1
    public internal(set) var rounds: [DesignerDraftRound] = []
    public internal(set) var reason = "reviewing"
    public internal(set) var best = 0

    public var explanation: String {
        switch reason {
        case "regression": "A reviewer found a regression. The previous draft is retained."
        case "unchanged": "The revision did not improve the lowest score."
        case "repeated": "The lead repeated an earlier draft."
        case "budget": "Another complete review would exceed the call limit."
        case "unverified": "A review was missing or incomplete. Check the draft manually."
        case "disagreement": "The reviewers disagree. A decision is needed."
        case "limit": "The approved revision limit was reached."
        case "passed": "The reviewers recommend this draft."
        case "paused": "Review stopped when control changed."
        default: "Independent reviews are in progress."
        }
    }

    mutating func assess(_ round: DesignerDraftRound, limits: DesignerReviewLimits) {
        rounds.append(round)
        if round.critiques.count != limits.reviewers.count { reason = "unverified"; return }
        let verdicts = Set(round.critiques.map(\.verdict))
        if verdicts.count != 1 { reason = "disagreement"; return }
        if verdicts.contains("REGRESSION") { reason = "regression"; return }
        if rounds.count > 1 {
            if round.score < rounds[best].score { reason = "regression"; return }
            if round.score == rounds[best].score { reason = "unchanged"; return }
            best = rounds.count - 1
        }
        if verdicts.contains("PASS") { reason = "passed" }
        else if rounds.count > limits.passes { reason = "limit" }
        else if calls + limits.reviewers.count + 1 > limits.calls { reason = "budget" }
    }
}
