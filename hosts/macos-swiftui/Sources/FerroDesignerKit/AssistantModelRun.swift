import Foundation

/// A program the Assistant can start to run a model.
///
/// A harness that is not listed here cannot answer a turn, so its models are not offered.
public enum AssistantHarness: String, CaseIterable, Equatable, Sendable {
    case claude
    case codex
    case ollama

    /// The harness with this detection id, or nil when the Assistant cannot start it.
    public init?(harnessID: String) {
        self.init(rawValue: harnessID.lowercased())
    }

    /// The harness behind a model report such as `claude.initialize`.
    public init?(detectionSource: String) {
        guard let match = Self.allCases.first(where: { detectionSource.hasPrefix($0.rawValue) }) else { return nil }
        self = match
    }

    /// The name a person knows the harness by.
    public var displayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .ollama: return "Ollama"
        }
    }

    /// The command that starts the harness. Ollama answers over HTTP and has none.
    public var executableName: String? {
        switch self {
        case .claude: return "claude"
        case .codex: return "codex"
        case .ollama: return nil
        }
    }
}

/// What one turn runs: the harness, the model as that harness names it, and the effort to ask for.
public struct AssistantModelRun: Equatable, Sendable {
    public let harness: AssistantHarness
    public let modelID: String
    /// Nil leaves the harness at its own default.
    public let effort: String?

    public init(harness: AssistantHarness, modelID: String, effort: String? = nil) {
        self.harness = harness
        self.modelID = modelID
        self.effort = effort
    }

    /// The run for a model a harness reported. Nil when the Assistant cannot start that harness.
    /// The chosen effort counts only when the model lists it.
    public init?(model: DetectedModel, chosenEffort: String = "") {
        guard let harness = AssistantHarness(harnessID: model.harnessId) else { return nil }
        self.init(
            harness: harness,
            modelID: model.id,
            effort: model.effortValues.contains(chosenEffort) ? chosenEffort : nil
        )
    }

    /// The run for a model that no harness reported, placed by its name.
    public static func inferred(modelID: String) -> AssistantModelRun {
        let name = modelID.lowercased()
        let harness: AssistantHarness
        if name.contains(":") || ["qwen", "llama", "mistral"].contains(where: name.hasPrefix) {
            harness = .ollama
        } else if ["gpt", "o1", "o3", "o4"].contains(where: name.hasPrefix) {
            harness = .codex
        } else {
            harness = .claude
        }
        return AssistantModelRun(harness: harness, modelID: modelID)
    }

    /// The arguments that name the model and the effort to the harness's command.
    public var commandArguments: [String] {
        let effortArguments = effort.map { ["--effort", $0] } ?? []
        switch harness {
        case .claude:
            return ["--model", Self.claudeModelName(for: modelID)] + effortArguments
        case .codex:
            return (modelID.isEmpty ? [] : ["-m", modelID]) + effortArguments
        case .ollama:
            return []
        }
    }

    /// A word for an effort level, such as "Extra high" for `xhigh`.
    public static func effortLabel(_ effort: String) -> String {
        switch effort.lowercased() {
        case "xhigh": return "Extra high"
        default: return effort.prefix(1).uppercased() + effort.dropFirst().lowercased()
        }
    }

    private static let claudeShortNames = ["opus", "sonnet", "haiku", "fable"]

    /// Claude's own names pass through unchanged. Any other name falls back to a Claude family.
    private static func claudeModelName(for modelID: String) -> String {
        let name = modelID.lowercased()
        if name.hasPrefix("claude-") || claudeShortNames.contains(name) { return modelID }
        return claudeShortNames.first { $0 != "sonnet" && name.contains($0) } ?? "sonnet"
    }
}

public extension ResolvedDispatchTarget {
    /// What this target runs, at the harness's own effort.
    var modelRun: AssistantModelRun? {
        model.flatMap { AssistantModelRun(model: $0) }
    }
}
