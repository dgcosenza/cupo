import Foundation
import CupoCore

/// When the allowances of a Copilot plan renew, and the length of the period that ends at that renewal.
///
/// The renewal is the instant of `quota_reset_date_utc`, or else the day of `quota_reset_date`. A day with no time is
/// midnight UTC. The period is the calendar month (UTC) that ends at the renewal, so its length is 28 to 31 days.
struct GitHubCopilotReset: Equatable {
    /// The renewal instant, or `nil` when the answer names no date that can be read.
    let resetsAt: Date?
    /// The length in seconds of the calendar month that ends at `resetsAt`, or `nil` without a renewal instant.
    let duration: TimeInterval?

    /// The renewal of the answer `document`.
    init(document: JSONValue) {
        let instant = FlexibleDateParser.date(from: document["quota_reset_date_utc"])
            ?? GitHubCopilotReset.dateOrDay(document["quota_reset_date"])
        resetsAt = instant
        duration = instant.flatMap(GitHubCopilotReset.monthLength(endingAt:))
    }

    /// The Gregorian calendar in UTC: every renewal of a Copilot plan is an instant in UTC.
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    /// The instant of `value` when it carries a time, or midnight UTC of `value` when it is only a day such as `2026-11-01`.
    /// A day is read by the instant parser with `T00:00:00Z` added. That parser rejects a day that does not exist, such as
    /// `2026-02-30`, whereas a calendar would carry it into March and name a renewal the service never sent.
    private static func dateOrDay(_ value: JSONValue) -> Date? {
        if let instant = FlexibleDateParser.date(from: value) {
            return instant
        }
        guard let text = value.nonBlankText else {
            return nil
        }
        return FlexibleDateParser.parse(text + "T00:00:00Z")
    }

    /// The length of the calendar month that ends at `end`: the span from the same instant one month earlier, in UTC.
    private static func monthLength(endingAt end: Date) -> TimeInterval? {
        guard let start = utcCalendar.date(byAdding: .month, value: -1, to: end) else {
            return nil
        }
        return end.timeIntervalSince(start)
    }
}
