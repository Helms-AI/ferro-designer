import Foundation

/// Where the GitHub sign-in stands. Ferro Designer does all its GitHub work through the `gh`
/// command line tool, so this is what `gh` says. Every screen and tool reads this one value.
public enum GitHubSignIn: Equatable, Sendable {
    /// Nobody has an answer from `gh` yet.
    case checking
    case signedIn(login: String)
    case signedOut
    /// The `gh` tool is not installed.
    case toolMissing
    /// `gh` is installed, and GitHub did not answer it.
    case noAnswer

    /// Turns the last read of `gh` into one state.
    ///
    /// - Parameters:
    ///   - login: the account `gh` named, or an empty string.
    ///   - isChecking: a read is running, or none has run yet.
    ///   - failure: why the last read named no account.
    public static func read(login: String, isChecking: Bool, failure: GitHubServiceError?) -> GitHubSignIn {
        // A known account stays on screen while a refresh runs.
        if !login.isEmpty { return .signedIn(login: login) }
        if isChecking { return .checking }
        switch failure {
        case .cliUnavailable?:
            return .toolMissing
        case .unauthenticated(let said)? where Self.asksForSignIn(said):
            return .signedOut
        case nil:
            return .signedOut
        default:
            // `gh` ran and failed for another reason, such as no network.
            return .noAnswer
        }
    }

    /// True when `gh` itself says that a sign-in is needed. Anything else it prints is a failed call.
    private static func asksForSignIn(_ said: String) -> Bool {
        let text = said.lowercased()
        return ["gh auth login", "bad credentials", "http 401"].contains { text.contains($0) }
    }

    public var login: String? {
        if case .signedIn(let login) = self { return login }
        return nil
    }

    /// A few words for the top bar.
    public var label: String {
        switch self {
        case .checking: return "Checking GitHub…"
        case .signedIn(let login): return "@\(login)"
        case .signedOut: return "GitHub: signed out"
        case .toolMissing: return "GitHub: gh missing"
        case .noAnswer: return "GitHub: no answer"
        }
    }

    /// What is true now, without a closing period.
    public var statement: String {
        switch self {
        case .checking: return "Checking the GitHub sign-in…"
        case .signedIn(let login): return "Signed in to GitHub as @\(login)"
        case .signedOut: return "Not signed in to GitHub"
        case .toolMissing: return "The GitHub command line tool (gh) is not installed"
        case .noAnswer: return "GitHub did not answer"
        }
    }

    /// What the person does about it. The words to type are between backticks; see `InlineCode`.
    public var nextStep: String? {
        switch self {
        case .checking, .signedIn:
            return nil
        case .signedOut:
            return "Run `gh auth login` in Terminal, then choose Refresh GitHub."
        case .toolMissing:
            return "Install it from https://cli.github.com, run `gh auth login` in Terminal, then choose Refresh GitHub."
        case .noAnswer:
            return "Check the network connection, then choose Refresh GitHub. If it still fails, run `gh auth login` in Terminal."
        }
    }

    /// The statement and the next step, for the one place on a screen that asks the person to act.
    /// Nil when there is nothing to do.
    public var notice: String? {
        nextStep.map { "\(statement). \($0)" }
    }

    /// True when GitHub work cannot run until the person does something.
    public var needsAttention: Bool {
        nextStep != nil
    }

    /// The sentence the refused `connector_connect` gives for a service that follows `gh`.
    static func connectRefusal(service name: String) -> String {
        "\(name) signs in through the GitHub command line tool. Run `gh auth login` in Terminal."
    }
}

/// A sentence with the words to type set between backticks, split so a screen can draw those
/// words in the fixed-width font. Nothing else in the sentence is interpreted.
public enum InlineCode {
    public struct Segment: Equatable, Sendable {
        public let text: String
        public let isCode: Bool

        public init(text: String, isCode: Bool) {
            self.text = text
            self.isCode = isCode
        }
    }

    /// The parts of `source` in order, without the backticks. A backtick without a partner is
    /// not a pair, so the whole sentence is then plain words.
    public static func segments(of source: String) -> [Segment] {
        let parts = source.split(separator: "`", omittingEmptySubsequences: false).map(String.init)
        guard parts.count.isMultiple(of: 2) == false else {
            return [Segment(text: source, isCode: false)]
        }
        return parts.enumerated()
            .map { Segment(text: $0.element, isCode: !$0.offset.isMultiple(of: 2)) }
            .filter { !$0.text.isEmpty }
    }

    /// `source` without its backticks, for a place that cannot change the font, such as a menu.
    public static func plain(_ source: String) -> String {
        segments(of: source).map(\.text).joined()
    }
}

public extension ConnectorRecord {
    /// The record of a service that signs in through `gh`, with what `gh` says now.
    /// Every other record is returned as it is.
    func followingGitHub(_ signIn: GitHubSignIn) -> ConnectorRecord {
        guard id == WebConnectorRegistryBridge.gitHubServiceID, self.signIn == .commandLine, !blockedByPolicy else {
            return self
        }
        var copy = self
        if let login = signIn.login {
            copy.status = "Connected · @\(login)"
            copy.isConnected = true
            copy.state = .connected
            copy.signedInAs = "@\(login)"
            copy.signInNote = nil
        } else {
            copy.status = "Not connected"
            copy.isConnected = false
            copy.state = .notConnected
            copy.signedInAs = nil
            copy.signInNote = signIn.notice ?? signIn.statement
        }
        return copy
    }
}

public extension StudioStore {
    /// The GitHub sign-in, as the last read of `gh` left it.
    var githubSignIn: GitHubSignIn {
        GitHubSignIn.read(
            login: githubUser,
            isChecking: isRefreshingGitHub || !hasReadGitHubSignIn,
            failure: githubSignInFailure
        )
    }
}
