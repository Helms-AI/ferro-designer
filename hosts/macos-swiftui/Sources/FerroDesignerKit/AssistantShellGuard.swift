import Foundation

/// Keeps the shell of a command-line harness from publishing by itself.
///
/// The app asks the person before a pull request, a sync or a deletion that goes through its
/// tools. A harness also has a shell, and the app cannot ask about a command that runs there.
/// The guard closes the usual ways out of that shell:
///
/// - Every harness starts with a Git configuration that refuses a push to a remote server.
///   Git itself refuses, so the form of the command does not matter.
/// - The Claude harness also refuses the commands in `refusedCommands` by their text.
///
/// It is not a sandbox. A command that is not listed, a remote with its own `pushurl`, or a Git
/// older than 2.32 (which does not read `GIT_CONFIG_GLOBAL`) still depends on the model
/// following its instructions.
public struct AssistantShellGuard: Equatable, Sendable {
    /// Where the Git configuration is written. It is rewritten at each start of a harness.
    public let configurationFile: URL

    public init(configurationFile: URL = AssistantShellGuard.defaultConfigurationFile) {
        self.configurationFile = configurationFile
    }

    /// A file in the person's own temporary folder.
    public static var defaultConfigurationFile: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("ferro-designer-assistant-shell", isDirectory: true)
            .appendingPathComponent("gitconfig")
    }

    // MARK: - Git

    /// The variable that makes Git read one file in place of the person's own files.
    static let gitVariable = "GIT_CONFIG_GLOBAL"

    /// The address scheme a refused push shows in Git's error message. No program serves it.
    static let refusedPushScheme = "ferro-designer-asks-before-a-push"

    /// The starts of the addresses that lead to a remote server. A folder on this Mac has none of them.
    static let remoteAddressPrefixes = ["https://", "http://", "ssh://", "git://", "git@"]

    /// Writes the Git configuration and returns the variables a harness starts with.
    ///
    /// - Parameters:
    ///   - environment: The variables the harness inherits from the app.
    ///   - home: The person's home folder.
    /// - Throws: When the file cannot be written. A harness must not start without it.
    func prepare(
        inheriting environment: [String: String] = ProcessInfo.processInfo.environment,
        home: String = NSHomeDirectory()
    ) throws -> [String: String] {
        let personal = Self.personalGitFiles(environment: environment, home: home, except: configurationFile.path)
        try FileManager.default.createDirectory(at: configurationFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(Self.gitConfiguration(including: personal).utf8).write(to: configurationFile, options: .atomic)
        return [Self.gitVariable: configurationFile.path]
    }

    /// The configuration files Git reads for the person, in the order Git reads them.
    ///
    /// - Parameter guardPath: The guard's own file. An app that was started from a guarded shell
    ///   inherits it as the person's file, and must not include the guard in itself.
    static func personalGitFiles(environment: [String: String], home: String, except guardPath: String) -> [String] {
        if let chosen = environment[gitVariable], !chosen.isEmpty, chosen != guardPath {
            return [chosen]
        }
        let configHome = environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? "\(home)/.config"
        return ["\(configHome)/git/config", "\(home)/.gitconfig"]
    }

    /// The text of the Git configuration: the person's own files first, then the rule that
    /// sends every push to a remote server to an address that does not exist.
    static func gitConfiguration(including personalFiles: [String]) -> String {
        var lines = [
            "# Written by Ferro Designer for the assistant's shell. It is rewritten at each start.",
            "# A push to a remote server fails here: the assistant asks the person through the app instead."
        ]
        if !personalFiles.isEmpty {
            lines.append("[include]")
            lines.append(contentsOf: personalFiles.map { "\tpath = \(quoted($0))" })
        }
        lines.append("[url \"\(refusedPushScheme)://\"]")
        lines.append(contentsOf: remoteAddressPrefixes.map { "\tpushInsteadOf = \($0)" })
        return lines.joined(separator: "\n") + "\n"
    }

    /// A value in double quotes, as Git's configuration format reads it.
    private static func quoted(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    // MARK: - The Claude harness

    /// The commands that publish or delete on GitHub. The app has a tool for each, and that tool asks the person.
    static let refusedCommands = [
        "git push",
        "gh pr create", "gh pr merge", "gh pr close",
        "gh repo create", "gh repo delete",
        "gh release create", "gh release delete"
    ]

    /// Each refused command as the Claude harness writes a rule: alone, and followed by anything.
    static var claudeRules: [String] {
        refusedCommands.flatMap { ["Bash(\($0))", "Bash(\($0):*)"] }
    }

    /// The Claude harness's arguments with the refused commands added to its one list of refused
    /// tools. The harness applies that list in every permission mode.
    ///
    /// - Parameters:
    ///   - arguments: The arguments for the access mode, which may already refuse some tools.
    ///   - accessMode: A read-only harness has no shell, so it gets no rules.
    static func claudeArguments(_ arguments: [String], accessMode: AssistantAccessMode) -> [String] {
        guard accessMode != .readOnly else { return arguments }
        var result = arguments
        if let list = result.firstIndex(of: "--disallowedTools") {
            let end = result[(list + 1)...].firstIndex { $0.hasPrefix("--") } ?? result.endIndex
            result.insert(contentsOf: claudeRules, at: end)
        } else {
            result.append("--disallowedTools")
            result.append(contentsOf: claudeRules)
        }
        return result
    }
}
