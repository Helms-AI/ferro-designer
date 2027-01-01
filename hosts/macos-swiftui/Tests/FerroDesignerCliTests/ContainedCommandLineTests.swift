import XCTest

/// The command line tests start the real program. These tests check that a run cannot reach the
/// tools, the sign-ins or the home folder of the person who runs them.
final class ContainedCommandLineTests: XCTestCase {
    private func throwawayFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ferro-cli-contained-\(UUID().uuidString)", isDirectory: true)
    }

    func testARunGetsAThrowawayHomeSecretsInMemoryAndStandInsFirstOnThePath() throws {
        let home = throwawayFolder()
        defer { try? FileManager.default.removeItem(at: home) }
        let inherited = [
            "HOME": "/Users/someone",
            "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin",
            "GH_TOKEN": "a-token",
            "ANTHROPIC_API_KEY": "a-key",
            "FERRO_DESIGNER_SECRETS": "keychain",
            "FERRO_DESIGNER_CORE_BIN": "/somewhere/ferro-designer-core",
        ]

        let environment = try ContainedCommandLine.environment(home: home, inherited: inherited)

        XCTAssertEqual(environment["HOME"], home.path)
        XCTAssertEqual(environment["CFFIXED_USER_HOME"], home.path)
        XCTAssertEqual(environment["GH_CONFIG_DIR"], home.appendingPathComponent("gh").path)
        XCTAssertEqual(environment["FERRO_DESIGNER_SECRETS"], "memory")
        XCTAssertNil(environment["GH_TOKEN"])
        XCTAssertNil(environment["ANTHROPIC_API_KEY"])
        XCTAssertEqual(environment["FERRO_DESIGNER_CORE_BIN"], "/somewhere/ferro-designer-core", "the rest is inherited")

        let tools = home.appendingPathComponent("stand-ins").path
        XCTAssertEqual(environment["PATH"], "\(tools):/usr/bin:/bin", "a stand-in is found before a real tool")
        for name in ContainedCommandLine.standIns {
            XCTAssertTrue(FileManager.default.isExecutableFile(atPath: "\(tools)/\(name)"), "\(name) needs a stand-in")
        }
    }

    func testClientsIgnoreInheritedStudioAndConnectorRoots() throws {
        let home = throwawayFolder()
        defer { try? FileManager.default.removeItem(at: home) }
        let environment = try ContainedCommandLine.environment(home: home, inherited: [
            "FERRO_DESIGNER_DATA_DIR": "/unrelated/data",
            "FERRO_WEB_CONNECTORS_DIR": "/unrelated/connectors"
        ])
        XCTAssertEqual(environment["FERRO_DESIGNER_DATA_DIR"], home.appendingPathComponent("data").path)
        XCTAssertEqual(environment["FERRO_WEB_CONNECTORS_DIR"], home.appendingPathComponent("connectors").path)
    }

    /// `connector list` asks `gh` who is signed in. A contained run gets the stand-in's answer.
    func testTheProgramFindsNoGitHubSignIn() throws {
        let folder = throwawayFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        let run = try ContainedCommandLine(testCase: Self.self).run([
            "connector", "list", "--json",
            "--connectors-dir", folder.appendingPathComponent("connectors").path,
            "--data-dir", folder.appendingPathComponent("data").path,
        ])

        XCTAssertEqual(run.status, 0, run.output)
        let listed = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(run.output.utf8)) as? [String: Any])
        let providers = try XCTUnwrap(listed["providers"] as? [[String: Any]])
        let gitHub = try XCTUnwrap(providers.first { $0["id"] as? String == "github" })
        XCTAssertEqual(gitHub["state"] as? String, "not_connected")
        XCTAssertEqual((gitHub["accounts"] as? [Any])?.count, 0)
    }

    /// The program answers while it is still being asked. Neither side may wait for the other.
    func testALongInputAndALongAnswerDoNotWaitForEachOther() throws {
        let filler = String(repeating: "x", count: 4_000)
        let requests = [#"{"jsonrpc":"2.0","id":0,"method":"tools/list","params":{}}"#]
            + (1...60).map { #"{"jsonrpc":"2.0","id":\#($0),"method":"ping","params":{"filler":"\#(filler)"}}"# }

        let run = try ContainedCommandLine(testCase: Self.self).run(["mcp"], input: requests.joined(separator: "\n") + "\n")

        XCTAssertEqual(run.status, 0)
        XCTAssertGreaterThan(run.output.utf8.count, 65_536, "the answer must be longer than a pipe holds")
        XCTAssertEqual(run.output.split(separator: "\n").count, requests.count)
    }
}
