import Foundation

/// The instants that bound the periods OpenCode's usage is summed over, all computed from one clock reading in one calendar.
struct OpenCodePeriods: Equatable {
    /// The clock reading the periods are computed from.
    let now: Date
    /// Five hours before `now`: the start of the last five hours.
    let fiveHoursStart: Date
    /// The start of the calendar day that contains `now`.
    let dayStart: Date
    /// The start of the next calendar day, when a daily budget resets.
    let dayEnd: Date
    /// The start of the calendar week that contains `now`.
    let weekStart: Date
    /// The start of the next calendar week, when a weekly budget resets.
    let weekEnd: Date

    /// Five hours, in seconds.
    static let fiveHours: TimeInterval = 5 * 3600
    /// One day, in seconds. UTC has no daylight saving time, so a UTC day is always this long.
    static let day: TimeInterval = 86_400
    /// One week, in seconds.
    static let week: TimeInterval = 7 * day

    /// The periods of `now` in `calendar`, which decides where a day and a week begin.
    init(now: Date, calendar: Calendar) {
        self.now = now
        fiveHoursStart = now.addingTimeInterval(-OpenCodePeriods.fiveHours)
        dayStart = calendar.startOfDay(for: now)
        dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(OpenCodePeriods.day)
        // A calendar without a week at this date is not expected; the seven days around `now` keep the counts defined.
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)
            ?? DateInterval(start: now.addingTimeInterval(-OpenCodePeriods.week), end: now.addingTimeInterval(OpenCodePeriods.week))
        weekStart = thisWeek.start
        weekEnd = thisWeek.end
    }

    /// The earliest of the three starts, in Unix milliseconds. The statement reads no message before it.
    var earliestMilliseconds: Int64 {
        min(
            OpenCodePeriods.milliseconds(fiveHoursStart),
            OpenCodePeriods.milliseconds(dayStart),
            OpenCodePeriods.milliseconds(weekStart)
        )
    }

    /// `date` in Unix milliseconds, rounded down, which is how OpenCode's database stores message times.
    static func milliseconds(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
    }

    /// The first midnight in UTC after `now`, when the free allowance of OpenRouter resets. Computed from the Unix time
    /// directly, because a UTC day is exactly 86 400 seconds.
    static func nextUTCMidnight(after now: Date) -> Date {
        let start = (now.timeIntervalSince1970 / day).rounded(.down) * day
        return Date(timeIntervalSince1970: start + day)
    }
}
