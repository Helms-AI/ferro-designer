import Foundation

/// One decision that gives a page its character.
public enum DesignAxis: String, CaseIterable, Codable, Sendable {
    case layout, medium, motion, type, palette, interaction

    /// Known choices. A trial may name others, and they join the list.
    public var options: [String] {
        switch self {
        case .layout:
            return ["full-stage", "split-pinned", "horizontal-track", "editorial-columns", "index-first", "modular-grid", "single-artifact", "long-document", "workbench", "map"]
        case .medium:
            return ["live-3d", "photograph", "pixel-tool", "type-only", "cutaway-drawing", "generated-video", "shader-surface", "real-interface", "particles", "code-as-image", "characters"]
        case .motion:
            return ["scroll-camera", "crossfade-states", "travelling-object", "dissolve", "depth-layers", "self-drawing-lines", "page-transition", "physics", "assemble", "still"]
        case .type:
            return ["oversized-headline", "type-as-image", "small-and-quiet", "variable-weight", "mono-led", "text-on-path", "stacked-full-width"]
        case .palette:
            return ["day-to-night", "dark-steel", "light-paper", "one-hot-accent", "full-crimson", "heat-gradient", "ink-only"]
        case .interaction:
            return ["scrub", "use-the-product", "drag-objects", "pointer-light", "live-editor", "choose-a-path", "play", "compare", "keyboard", "none"]
        }
    }
}

public enum TrialVerdict: String, CaseIterable, Codable, Sendable {
    case planned, good, neutral, bad

    public var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

/// A combination of choices, where it was tried, and how it turned out.
public struct DesignTrial: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    /// What it was tried on.
    public var subject: String
    public var choices: [String: String]
    public var verdict: TrialVerdict
    /// What was seen, one entry for each look.
    public var notes: [String]
    /// Pages that gave the idea.
    public var sources: [String]

    public func choice(_ axis: DesignAxis) -> String? { choices[axis.rawValue] }
}

public struct TrialTally: Codable, Hashable, Sendable {
    public var axis: DesignAxis
    public var option: String
    public var good = 0
    public var neutral = 0
    public var bad = 0
    public var planned = 0

    public var total: Int { good + neutral + bad + planned }
    /// Every judged trial failed.
    var failed: Bool { bad > 0 && good + neutral == 0 }

    mutating func count(_ verdict: TrialVerdict) {
        switch verdict {
        case .good: good += 1
        case .neutral: neutral += 1
        case .bad: bad += 1
        case .planned: planned += 1
        }
    }
}

extension StudioStore {
    /// Every known or used choice, with its results.
    public var trialTallies: [TrialTally] {
        DesignAxis.allCases.flatMap { axis -> [TrialTally] in
            let used = designTrials.compactMap { $0.choice(axis) }
            var options = axis.options
            for option in used where !options.contains(option) { options.append(option) }
            return options.map { option in
                var tally = TrialTally(axis: axis, option: option)
                for trial in designTrials where trial.choice(axis) == option { tally.count(trial.verdict) }
                return tally
            }
        }
    }

    /// Combinations that were not tried, with the least-used choices first. Choices that only failed are left out.
    /// The same seed and history give the same answer.
    public func suggestTrials(count: Int, fixed: [DesignAxis: String] = [:], seed: Int = 0) -> [[String: String]] {
        var uses: [String: Int] = [:]
        let tallies = trialTallies.filter { !$0.failed }
        for tally in tallies { uses["\(tally.axis.rawValue)/\(tally.option)"] = tally.total }
        var taken = Set(designTrials.map(\.choices))
        var found: [[String: String]] = []
        for attempt in 0..<(count * 8) where found.count < count {
            var choices: [String: String] = [:]
            for axis in DesignAxis.allCases {
                if let option = fixed[axis] { choices[axis.rawValue] = option; continue }
                let best = tallies.filter { $0.axis == axis }.map(\.option).min { a, b in
                    let left = uses["\(axis.rawValue)/\(a)"] ?? 0, right = uses["\(axis.rawValue)/\(b)"] ?? 0
                    return left != right ? left < right : Self.order(a, seed: seed, attempt: attempt) < Self.order(b, seed: seed, attempt: attempt)
                }
                choices[axis.rawValue] = best
            }
            for (axis, option) in choices { uses["\(axis)/\(option)", default: 0] += 1 }
            if taken.insert(choices).inserted { found.append(choices) }
        }
        return found
    }

    /// A fixed shuffle. `Hasher` would change with each launch.
    private static func order(_ option: String, seed: Int, attempt: Int) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in "\(seed)/\(attempt)/\(option)".utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        hash ^= hash >> 33
        return hash &* 0xff51_afd7_ed55_8ccd
    }

    func saveTrials(_ change: (inout [DesignTrial]) -> Void) throws {
        var all = persistence.loadDesignTrials()
        change(&all)
        try persistence.saveDesignTrials(all)
        designTrials = all
    }
}
