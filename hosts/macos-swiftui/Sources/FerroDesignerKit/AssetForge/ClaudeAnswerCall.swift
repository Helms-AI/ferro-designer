import Foundation

/// The command line `claude` is asked with for one answer: no tools, and as little of the person's own
/// setup as this `claude` can leave out.
///
/// A `claude` that is started plainly loads the person's MCP servers, hooks, skills, plugins and
/// `CLAUDE.md` files into every call. An asset needs none of them, and they can make one call many
/// times as large. An older `claude` does not know every option: it names the option it refuses, and
/// `without(refusedIn:)` gives the next call to try.
struct ClaudeAnswerCall: Equatable, Sendable {
    /// How much of the person's own setup a call loads, from nothing to all of it.
    enum Setup: Int, CaseIterable, Sendable {
        /// No MCP servers, hooks, skills, plugins or `CLAUDE.md` files. The sign-in stays.
        case nothing
        /// No MCP servers and no skills. For a `claude` that does not know the option for `nothing`.
        case withoutServers
        /// All of it. For a `claude` that knows neither.
        case whole

        var options: [String] {
            switch self {
            case .nothing: return ["--safe-mode"]
            case .withoutServers: return ["--strict-mcp-config", "--disable-slash-commands"]
            case .whole: return []
            }
        }

        /// The next larger setup. Nil for the whole.
        var larger: Setup? { Setup(rawValue: rawValue + 1) }
    }

    /// The options that make `claude` report its answer in pieces, one line for each.
    private static let optionsForPieces = ["--output-format", "stream-json", "--verbose", "--include-partial-messages"]

    /// What the error of a `claude` holds that does not know the options for pieces.
    private static let signsOfNoPieces = ["unknown option", "include-partial-messages", "stream-json"]

    var modelAlias: String
    var setup: Setup = .nothing
    /// True when the answer is asked for in pieces, as it arrives.
    var inPieces = true

    var arguments: [String] {
        var arguments: [String] = ["-p", "--no-session-persistence"]
        if inPieces { arguments.append(contentsOf: Self.optionsForPieces) }
        arguments.append(contentsOf: setup.options)
        arguments.append(contentsOf: ["--tools", "", "--model", modelAlias])
        return arguments
    }

    /// The call to make after `claude` refused this one with `stderr`. Nil when `stderr` names no option
    /// that this call can leave out: the error is then the person's to see.
    ///
    /// Each step leaves something out, so the calls end after three steps at most.
    func without(refusedIn stderr: String) -> ClaudeAnswerCall? {
        var next = self
        if stderr.contains("unknown option"), setup.options.contains(where: stderr.contains), let larger = setup.larger {
            next.setup = larger
            return next
        }
        if inPieces, Self.signsOfNoPieces.contains(where: stderr.contains) {
            next.inPieces = false
            return next
        }
        return nil
    }
}
