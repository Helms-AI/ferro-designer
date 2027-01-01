import Foundation
import XCTest

/// What one run of the command line program gave back.
struct CommandLineRun {
    let status: Int32
    let output: String
}

/// Runs the built `ferro-designer` away from the person who runs the tests.
///
/// The program is the real one, so it would use the person's own tools and accounts. Each run
/// therefore gets a throwaway home folder, keeps secrets in memory, and finds stand-ins for
/// `gh`, `claude` and `codex` that answer "not here". The folder is removed after the run.
struct ContainedCommandLine {
    /// The tools a run must not reach. Each stand-in fails, the way a missing sign-in does.
    static let standIns = ["gh", "claude", "codex"]

    let program: URL

    /// The program SwiftPM built beside the test bundle.
    init(testCase: XCTestCase.Type) {
        program = Bundle(for: testCase).bundleURL.deletingLastPathComponent().appendingPathComponent("ferro-designer")
    }

    /// The launcher in an isolated copy of the plugin.
    init(installedRuntime: URL) {
        program = installedRuntime.appendingPathComponent("ferro-designer")
    }

    /// `input` is written to standard input. Without it, what the program writes to standard
    /// error is part of the output, so a test that parses the output also fails on a warning.
    func run(_ arguments: [String], input: String? = nil) throws -> CommandLineRun {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-cli-home-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let process = Process()
        process.executableURL = program
        process.arguments = arguments
        process.environment = try Self.environment(home: home, inherited: ProcessInfo.processInfo.environment)

        let output = Pipe()
        process.standardOutput = output
        var inputPipe: Pipe?
        if input == nil {
            process.standardError = output
        } else {
            inputPipe = Pipe()
            process.standardInput = inputPipe
        }
        try process.run()
        if let input, let inputPipe {
            // Write beside the reading below. The program answers while it is being asked, and a full pipe stops it.
            let question = inputPipe.fileHandleForWriting
            DispatchQueue.global().async {
                try? question.write(contentsOf: Data(input.utf8))
                try? question.close()
            }
        }
        let written = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return CommandLineRun(status: process.terminationStatus, output: String(decoding: written, as: UTF8.self))
    }

    /// The environment of a run: the inherited one, with the home folder, the secrets and the
    /// search path replaced. The stand-ins come first on the path, so they are found before a real tool.
    static func environment(home: URL, inherited: [String: String]) throws -> [String: String] {
        let tools = home.appendingPathComponent("stand-ins", isDirectory: true)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        for name in standIns {
            let tool = tools.appendingPathComponent(name)
            try Data("#!/bin/sh\necho \"\(name) is not available in a test\" >&2\nexit 1\n".utf8).write(to: tool)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        }

        var environment = inherited
        environment["HOME"] = home.path
        environment["CFFIXED_USER_HOME"] = home.path
        environment["GH_CONFIG_DIR"] = home.appendingPathComponent("gh", isDirectory: true).path
        environment["FERRO_DESIGNER_SECRETS"] = "memory"
        environment["FERRO_DESIGNER_DATA_DIR"] = home.appendingPathComponent("data").path
        environment["FERRO_WEB_CONNECTORS_DIR"] = home.appendingPathComponent("connectors").path
        environment["FERRO_THEME_HOME"] = home.appendingPathComponent("theme").path
        environment["FERRO_THEME_REGISTRY_URL"] = nil
        environment["FERRO_THEME_REGISTRY_TOKEN"] = nil
        environment["PATH"] = "\(tools.path):/usr/bin:/bin"
        for secret in ["GH_TOKEN", "GITHUB_TOKEN", "GH_ENTERPRISE_TOKEN", "ANTHROPIC_API_KEY", "OPENAI_API_KEY"] {
            environment[secret] = nil
        }
        return environment
    }
}
