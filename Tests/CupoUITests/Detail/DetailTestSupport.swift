import Foundation
import CupoCore

/// The clock, calendar and fixtures that the detail tests share. The time zone and calendar are pinned, so no expected
/// text depends on the machine that runs the tests.
enum DetailTestSupport {
    /// Buenos Aires time: UTC-3 all year round, so every expected clock time is stable.
    static let timeZone = TimeZone(identifier: "America/Argentina/Buenos_Aires") ?? .gmt

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }()

    /// A moment in the pinned time zone, built from its calendar parts.
    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0) -> Date {
        let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        guard let date = calendar.date(from: parts) else {
            preconditionFailure("The test date \(year)-\(month)-\(day) does not exist.")
        }
        return date
    }

    /// Sunday 11 October 2026, 15:00 in Buenos Aires: the reading time of most tests.
    static let now = date(2026, 10, 11, 15, 0)

    /// A window of a given used share, reset time and length.
    static func window(
        id: String = "five_hour",
        kind: WindowKind = .fiveHour,
        title: String = "5-hour window",
        group: String? = nil,
        used: Double,
        resetsAt: Date? = nil,
        duration: TimeInterval? = 18_000,
        disabled: Bool = false
    ) -> QuotaWindow {
        QuotaWindow(
            id: id,
            kind: kind,
            title: title,
            group: group,
            usedFraction: used,
            resetsAt: resetsAt,
            duration: duration,
            isDisabled: disabled
        )
    }

    /// A stored sample of a window’s usage.
    static func sample(_ windowID: String = "five_hour", at timestamp: Date, used: Double, resetsAt: Date?) -> HistoryPoint {
        HistoryPoint(windowID: windowID, timestamp: timestamp, usedFraction: used, resetsAt: resetsAt)
    }
}
