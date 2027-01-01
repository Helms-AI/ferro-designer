import Foundation

/// The time of a message as the conversation shows it.
/// A message is saved with its time in UTC (ISO 8601); the person reads it in their own time.
public struct MessageTimeLabel: Sendable {
    public let calendar: Calendar
    public let locale: Locale

    public init(calendar: Calendar = .current, locale: Locale = .current) {
        self.calendar = calendar
        self.locale = locale
    }

    /// The clock time for a message of today, and the day too for an older one.
    /// A saved text that is not a time is shown as it is.
    public func text(for stored: String?, now: Date = Date()) -> String {
        guard let stored, !stored.isEmpty else { return "" }
        guard let date = Self.date(from: stored) else { return stored }
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        if calendar.isDate(date, inSameDayAs: now) {
            return date.formatted(style.hour().minute())
        }
        if calendar.isDate(date, equalTo: now, toGranularity: .year) {
            return date.formatted(style.month(.abbreviated).day().hour().minute())
        }
        return date.formatted(style.year().month(.abbreviated).day().hour().minute())
    }

    /// Reads a saved time, with or without fractions of a second.
    private static func date(from stored: String) -> Date? {
        if let date = try? Date.ISO8601FormatStyle().parse(stored) { return date }
        return try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(stored)
    }
}
