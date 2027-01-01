import XCTest
@testable import FerroDesignerKit

/// The conversation shows a message's time the way a person reads it:
/// in their own time zone, and no longer than it needs to be.
final class MessageTimeLabelTests: XCTestCase {
    /// Six hours behind UTC in winter, so an evening there is the next day in UTC.
    private let chicago: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }()

    private func label(_ locale: String = "en_US") -> MessageTimeLabel {
        MessageTimeLabel(calendar: chicago, locale: Locale(identifier: locale))
    }

    private func instant(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    /// The system puts a narrow no-break space before AM and PM. The tests read it as a space.
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    // 9:54 in the evening of 31 December 2026 in Chicago.
    private let saved = "2027-01-01T03:54:12Z"

    func testAMessageOfTodayShowsTheClockTimeOnly() {
        let text = plain(label().text(for: saved, now: instant("2027-01-01T04:10:00Z")))

        XCTAssertEqual(text, "9:54 PM")
    }

    func testTheTimeIsThePersonsOwnAndNotUTC() {
        let text = plain(label().text(for: saved, now: instant("2027-01-01T04:10:00Z")))

        XCTAssertFalse(text.contains("3:54"), "03:54 is the time in UTC")
        XCTAssertFalse(text.contains("Z"))
        XCTAssertFalse(text.contains("T"))
    }

    func testAMessageOfAnEarlierDayShowsTheDayToo() {
        // The afternoon of 2 January 2027 in Chicago; the message is of 1 January, 9:54 in the evening.
        let text = plain(label().text(for: "2027-01-02T03:54:12Z", now: instant("2027-01-02T21:00:00Z")))

        XCTAssertTrue(text.contains("Jan 1"), text)
        XCTAssertTrue(text.contains("9:54 PM"), text)
        XCTAssertFalse(text.contains("2027"), "the year is the current one, so it is left out: \(text)")
    }

    func testAMessageOfAnotherYearShowsTheYear() {
        let text = plain(label().text(for: saved, now: instant("2027-01-02T21:00:00Z")))

        XCTAssertTrue(text.contains("Dec 31"), text)
        XCTAssertTrue(text.contains("2026"), text)
        XCTAssertTrue(text.contains("9:54 PM"), text)
    }

    func testTheClockFollowsTheLocale() {
        let text = plain(label("de_DE").text(for: saved, now: instant("2027-01-01T04:10:00Z")))

        XCTAssertEqual(text, "21:54")
    }

    func testASavedTimeWithFractionsOfASecondIsRead() {
        let text = plain(label().text(for: "2027-01-01T03:54:12.345Z", now: instant("2027-01-01T04:10:00Z")))

        XCTAssertEqual(text, "9:54 PM")
    }

    func testAMessageWithoutATimeShowsNone() {
        XCTAssertEqual(label().text(for: nil), "")
        XCTAssertEqual(label().text(for: ""), "")
    }

    func testASavedTextThatIsNotATimeIsShownAsItIs() {
        XCTAssertEqual(label().text(for: "10:42 AM"), "10:42 AM")
    }
}
