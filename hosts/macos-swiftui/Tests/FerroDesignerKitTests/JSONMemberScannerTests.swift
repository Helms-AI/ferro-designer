import XCTest
@testable import FerroDesignerKit

/// Reading a JSON object while its text still arrives: each member and each list item is reported once,
/// as soon as its last character is there.
final class JSONMemberScannerTests: XCTestCase {
    private let stagedAnswer = """
    {"kind":"scene3d","title":"Desk Lamp","cameraPosition":[4.2, 2.8,4.8],"autoRotate":true,
     "scaffold":[{"name":"base","shape":"cylinder","radius":0.8},{"name":"arm","shape":"box","position":[0,1.2,0]}],
     "geometry":[{"name":"arm","rotationDeg":[0,0,18],"chamfer":0.2}],
     "materials":[]}
    """

    private func events(of text: String) -> [JSONMemberEvent] {
        var scanner = JSONMemberScanner()
        return scanner.read(text)
    }

    func testAMemberIsReportedWhenItsValueIsComplete() {
        XCTAssertEqual(events(of: #"{"title":"Lamp","count":3}"#), [
            .value(key: "title", json: #""Lamp""#), .value(key: "count", json: "3"), .ended
        ])
    }

    func testAValueThatArrivesInPiecesIsReportedOnce() {
        var scanner = JSONMemberScanner()

        XCTAssertEqual(scanner.read(#"{"title":"La"#), [])
        XCTAssertEqual(scanner.read(#"mp","parts":1"#), [.value(key: "title", json: #""Lamp""#)])
        XCTAssertEqual(scanner.read("2"), [])
        XCTAssertEqual(scanner.read("}"), [.value(key: "parts", json: "12"), .ended])
    }

    func testAListReportsEachItemAsSoonAsItCloses() {
        var scanner = JSONMemberScanner()

        XCTAssertEqual(scanner.read(#"{"scaffold":["#), [.listBegan(key: "scaffold")])
        XCTAssertEqual(scanner.read(#"{"name":"base"}"#), [.item(key: "scaffold", json: #"{"name":"base"}"#)])
        XCTAssertEqual(scanner.read(#",{"name":"arm","position":[0,1,0]"#), [])
        XCTAssertEqual(scanner.read("}"), [.item(key: "scaffold", json: #"{"name":"arm","position":[0,1,0]}"#)])
        XCTAssertEqual(scanner.read("]}"), [
            .value(key: "scaffold", json: #"[{"name":"base"},{"name":"arm","position":[0,1,0]}]"#), .ended
        ])
    }

    func testAListOfNumbersReportsEachNumber() {
        XCTAssertEqual(events(of: #"{"cameraPosition":[4.2, 2.8 ,4.8]}"#), [
            .listBegan(key: "cameraPosition"),
            .item(key: "cameraPosition", json: "4.2"), .item(key: "cameraPosition", json: "2.8"),
            .item(key: "cameraPosition", json: "4.8"),
            .value(key: "cameraPosition", json: "[4.2, 2.8 ,4.8]"), .ended
        ])
    }

    func testAnEmptyListBeginsAndEndsWithNoItem() {
        XCTAssertEqual(events(of: #"{"geometry":[ ]}"#), [
            .listBegan(key: "geometry"), .value(key: "geometry", json: "[ ]"), .ended
        ])
    }

    func testBracesCommasAndQuotesInsideATextDoNotEndIt() {
        let svg = #""<svg a=\"b\">{x}[y],: \\</svg>""#

        XCTAssertEqual(events(of: #"{"svg":\#(svg),"done":true}"#), [
            .value(key: "svg", json: svg), .value(key: "done", json: "true"), .ended
        ])
    }

    func testAnObjectInsideAMemberIsOneValueAndItsListsReportNoItem() {
        XCTAssertEqual(events(of: #"{"scene3d":{"parts":[{"name":"a"},{"name":"b"}]},"z":null}"#), [
            .value(key: "scene3d", json: #"{"parts":[{"name":"a"},{"name":"b"}]}"#), .value(key: "z", json: "null"), .ended
        ])
    }

    func testAListInsideAListItemIsPartOfThatItem() {
        XCTAssertEqual(events(of: #"{"rows":[[1,2],[3]]}"#), [
            .listBegan(key: "rows"), .item(key: "rows", json: "[1,2]"), .item(key: "rows", json: "[3]"),
            .value(key: "rows", json: "[[1,2],[3]]"), .ended
        ])
    }

    func testTextAroundTheObjectIsLeftOut() {
        XCTAssertEqual(events(of: "Here it is:\n```json\n{\"a\": 1}\n```\nI hope {this} helps."), [
            .value(key: "a", json: "1"), .ended
        ])
    }

    func testAKeyIsReadAsTheTextItStandsFor() {
        XCTAssertEqual(events(of: #"{"a\"b":1,"gr\u00f6\u00dfe":2}"#), [
            .value(key: #"a"b"#, json: "1"), .value(key: "größe", json: "2"), .ended
        ])
    }

    func testTextOutsideASCIIStaysWhole() {
        var scanner = JSONMemberScanner()
        var found: [JSONMemberEvent] = []
        for character in #"{"title":"Lämpchen ✨ 灯","n":1}"# {
            found += scanner.read(String(character))
        }

        XCTAssertEqual(found, [.value(key: "title", json: #""Lämpchen ✨ 灯""#), .value(key: "n", json: "1"), .ended])
    }

    func testLineBreaksAndSpacesBetweenTheMembersAreLeftOut() {
        XCTAssertEqual(events(of: "{\n  \"a\" : 1 ,\n  \"b\" : [ {\"c\": 2} ]\n}"), [
            .value(key: "a", json: "1"), .listBegan(key: "b"), .item(key: "b", json: #"{"c": 2}"#),
            .value(key: "b", json: #"[ {"c": 2} ]"#), .ended
        ])
    }

    func testEveryWayToCutAnAnswerInTwoGivesTheSameEvents() {
        let whole = events(of: stagedAnswer)
        XCTAssertEqual(whole.last, .ended)
        XCTAssertEqual(whole.filter { if case .item(key: "scaffold", json: _) = $0 { true } else { false } }.count, 2)

        for cut in stagedAnswer.indices {
            var scanner = JSONMemberScanner()
            let inTwo = scanner.read(String(stagedAnswer[..<cut])) + scanner.read(String(stagedAnswer[cut...]))
            XCTAssertEqual(inTwo, whole, "cut before \"\(stagedAnswer[cut...].prefix(12))\"")
        }
    }

    func testAnAnswerThatArrivesOneCharacterAtATimeGivesTheSameEvents() {
        var scanner = JSONMemberScanner()
        var found: [JSONMemberEvent] = []
        for character in stagedAnswer {
            found += scanner.read(String(character))
        }

        XCTAssertEqual(found, events(of: stagedAnswer))
    }

    func testAnItemIsThereBeforeTheListEnds() {
        var scanner = JSONMemberScanner()
        let upToFirstPart = stagedAnswer.range(of: #""radius":0.8}"#)!.upperBound

        let found = scanner.read(String(stagedAnswer[..<upToFirstPart]))

        XCTAssertEqual(found.last, .item(key: "scaffold", json: #"{"name":"base","shape":"cylinder","radius":0.8}"#))
        XCTAssertFalse(found.contains(.ended))
    }

    func testNothingIsReportedAfterTheObjectEnds() {
        var scanner = JSONMemberScanner()
        _ = scanner.read(#"{"a":1}"#)

        XCTAssertEqual(scanner.read(#"{"b":2}"#), [])
        XCTAssertTrue(scanner.hasEnded)
    }

    func testAnAnswerThatStopsEarlyReportsWhatWasComplete() {
        var scanner = JSONMemberScanner()

        XCTAssertEqual(scanner.read(#"{"title":"Lamp","scaffold":[{"name":"base"},{"name":"ar"#), [
            .value(key: "title", json: #""Lamp""#), .listBegan(key: "scaffold"),
            .item(key: "scaffold", json: #"{"name":"base"}"#)
        ])
        XCTAssertFalse(scanner.hasEnded)
    }

    func testMoreClosingBracesThanOpeningOnesDoNotBreakIt() {
        XCTAssertEqual(events(of: #"}]{"a":1}}}"#), [.value(key: "a", json: "1"), .ended])
    }
}
