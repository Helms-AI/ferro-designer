import XCTest
@testable import FerroDesignerKit

/// The command line `claude` is asked with for one answer, and the next one to try when an older
/// `claude` refuses an option.
final class ClaudeAnswerCallTests: XCTestCase {
    private let first = ClaudeAnswerCall(modelAlias: "sonnet")

    private func refusal(of option: String) -> String { "error: unknown option '\(option)'\n" }

    // MARK: The first call

    func testTheFirstCallLoadsNothingOfThePersonsSetupAndAsksForPieces() {
        XCTAssertEqual(first.setup, .nothing)
        XCTAssertTrue(first.inPieces)
        XCTAssertEqual(first.arguments, [
            "-p", "--no-session-persistence", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
            "--safe-mode", "--tools", "", "--model", "sonnet"
        ])
    }

    func testEachSetupHasItsOwnOptions() {
        XCTAssertEqual(ClaudeAnswerCall.Setup.nothing.options, ["--safe-mode"])
        XCTAssertEqual(ClaudeAnswerCall.Setup.withoutServers.options, ["--strict-mcp-config", "--disable-slash-commands"])
        XCTAssertEqual(ClaudeAnswerCall.Setup.whole.options, [])
    }

    func testEveryCallIsOneAnswerWithNoToolsAndNoSavedSession() {
        for setup in ClaudeAnswerCall.Setup.allCases {
            for inPieces in [true, false] {
                let arguments = ClaudeAnswerCall(modelAlias: "opus", setup: setup, inPieces: inPieces).arguments
                XCTAssertEqual(Array(arguments.prefix(2)), ["-p", "--no-session-persistence"], "\(setup) \(inPieces)")
                XCTAssertEqual(Array(arguments.suffix(4)), ["--tools", "", "--model", "opus"], "\(setup) \(inPieces)")
            }
        }
    }

    func testACallForOnePieceLeavesOutTheOptionsForPieces() {
        let arguments = ClaudeAnswerCall(modelAlias: "haiku", inPieces: false).arguments

        XCTAssertEqual(arguments, ["-p", "--no-session-persistence", "--safe-mode", "--tools", "", "--model", "haiku"])
    }

    // MARK: A claude that refuses an option

    func testARefusedSafeModeGivesACallWithoutServersAndSkills() throws {
        let next = try XCTUnwrap(first.without(refusedIn: refusal(of: "--safe-mode")))

        XCTAssertEqual(next.setup, .withoutServers)
        XCTAssertTrue(next.inPieces, "the refusal says nothing about pieces")
        XCTAssertEqual(next.arguments, [
            "-p", "--no-session-persistence", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
            "--strict-mcp-config", "--disable-slash-commands", "--tools", "", "--model", "sonnet"
        ])
    }

    func testARefusalOfEitherOptionWithoutServersGivesACallWithTheWholeSetup() throws {
        let withoutServers = ClaudeAnswerCall(modelAlias: "sonnet", setup: .withoutServers)

        for option in ["--strict-mcp-config", "--disable-slash-commands"] {
            let next = try XCTUnwrap(withoutServers.without(refusedIn: refusal(of: option)), option)
            XCTAssertEqual(next.setup, .whole, option)
            XCTAssertTrue(next.inPieces, option)
            XCTAssertEqual(next.arguments, [
                "-p", "--no-session-persistence", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                "--tools", "", "--model", "sonnet"
            ], option)
        }
    }

    func testARefusalOfThePiecesKeepsTheSetup() throws {
        let next = try XCTUnwrap(first.without(refusedIn: refusal(of: "--include-partial-messages")))

        XCTAssertFalse(next.inPieces)
        XCTAssertEqual(next.setup, .nothing, "the refusal says nothing about the setup")
    }

    func testARefusalThatNamesTheStreamFormatGivesACallForOnePiece() throws {
        let next = try XCTUnwrap(first.without(refusedIn: "error: option '--output-format <format>' argument 'stream-json' is invalid"))

        XCTAssertFalse(next.inPieces)
        XCTAssertEqual(next.setup, .nothing)
    }

    func testAClaudeThatKnowsNoneOfTheOptionsIsAskedDownToThePlainCall() throws {
        // Such a claude names one option per run. Whatever the order, the calls end at the plain one.
        let orders: [[String]] = [
            ["--include-partial-messages", "--safe-mode", "--strict-mcp-config"],
            ["--safe-mode", "--strict-mcp-config", "--include-partial-messages"],
            ["--safe-mode", "--include-partial-messages", "--disable-slash-commands"]
        ]
        for order in orders {
            var call = first
            for option in order {
                call = try XCTUnwrap(call.without(refusedIn: refusal(of: option)), "\(order) at \(option)")
            }
            XCTAssertEqual(call.arguments, ["-p", "--no-session-persistence", "--tools", "", "--model", "sonnet"], "\(order)")
            XCTAssertNil(call.without(refusedIn: refusal(of: "--model")), "the plain call has nothing left to leave out")
        }
    }

    // MARK: An error that is no refusal of an option

    func testAnErrorThatNamesNoOptionLeavesNothingOut() {
        for error in ["model overloaded\n", "Not logged in · Please run /login", "connection lost", ""] {
            XCTAssertNil(first.without(refusedIn: error), error)
        }
    }

    func testARefusalOfAnOptionThisCallDoesNotHaveChangesOnlyThePieces() throws {
        // An unknown option that is none of the setup's: the older rule still asks for one piece, once.
        let next = try XCTUnwrap(first.without(refusedIn: refusal(of: "--model")))
        XCTAssertFalse(next.inPieces)
        XCTAssertEqual(next.setup, .nothing)

        XCTAssertNil(next.without(refusedIn: refusal(of: "--model")), "a call is not repeated as it was")
    }

    func testTheStepDownAlwaysEnds() {
        let errors = [refusal(of: "--safe-mode"), refusal(of: "--strict-mcp-config"), refusal(of: "--include-partial-messages"),
                      "error: unknown option", "stream-json", "--safe-mode --strict-mcp-config unknown option"]
        for error in errors {
            var call: ClaudeAnswerCall? = first
            var steps = 0
            while let current = call, steps < 10 {
                call = current.without(refusedIn: error)
                if let call { XCTAssertNotEqual(call, current, "a step must change the call: \(error)") }
                steps += 1
            }
            XCTAssertLessThanOrEqual(steps, 4, "at most three options are left out: \(error)")
        }
    }
}
