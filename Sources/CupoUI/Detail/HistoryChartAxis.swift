import Foundation

/// The time axis of a usage history chart: where its ticks fall, and how each tick is written.
struct HistoryChartAxis: Equatable {
    /// What a tick’s label shows.
    enum Labels: Equatable {
        /// The hour of the day in the user’s clock: "5 PM" or "17".
        case hour
        /// The abbreviated weekday, such as "Tue".
        case weekday
        /// The day of the month and the abbreviated month, such as "18 Oct".
        case dayAndMonth
    }

    /// The moments that get a tick, oldest first.
    let ticks: [Date]
    /// How each tick is written.
    let labels: Labels

    /// No axis carries more ticks than this, so that labels never crowd each other.
    static let maximumTicks = 8
    /// The percentages labelled on the usage axis of every history chart.
    static let percentTicks: [Double] = [0, 0.5, 1]

    private static let day: TimeInterval = 86_400
    /// Hour steps, tried in order. The first one that keeps the ticks within `maximumTicks` is used.
    private static let hourSteps = [1, 2, 3, 4, 6, 8, 12]
    /// Day steps for a span of up to eight days, which is the length of a weekly window.
    private static let weekdaySteps = [1, 2]
    /// Day steps for a longer span, where weekday names would repeat.
    private static let dateSteps = [1, 2, 3, 7, 14, 28, 30, 60, 91, 182, 365]

    /// The axis for the span from `start` to `end`: whole hours for up to two days, midnights labelled by weekday for up
    /// to eight days, and midnights labelled by date beyond that.
    static func make(start: Date, end: Date, calendar: Calendar) -> HistoryChartAxis {
        guard end > start else { return HistoryChartAxis(ticks: [], labels: .hour) }
        let span = end.timeIntervalSince(start)
        if span <= 2 * day {
            let ticks = firstFitting(hourSteps) { hourTicks(from: start, to: end, every: $0, calendar: calendar) }
            return HistoryChartAxis(ticks: ticks ?? [], labels: .hour)
        }
        if span <= 8 * day {
            let ticks = firstFitting(weekdaySteps) { dayTicks(from: start, to: end, every: $0, calendar: calendar) }
            return HistoryChartAxis(ticks: ticks ?? [], labels: .weekday)
        }
        let ticks = firstFitting(dateSteps) { dayTicks(from: start, to: end, every: $0, calendar: calendar) }
        return HistoryChartAxis(ticks: ticks ?? [], labels: .dayAndMonth)
    }

    /// The text of a tick in `locale` and `calendar`. Hours follow the locale’s hour cycle, which the user’s clock format sets.
    func label(for tick: Date, locale: Locale, calendar: Calendar) -> String {
        let pattern = self.pattern
        return Self.lock.withLock {
            Self.formatter(for: pattern, locale: locale, calendar: calendar).string(from: tick)
        }
    }

    /// Guards `formatters`: a formatter is not safe for concurrent use, so every use happens while this lock is held.
    private static let lock = NSLock()
    /// The tick formatters made so far, keyed by pattern, locale and calendar. The chart writes its axis labels on every
    /// redraw, so a formatter is made once per combination and then reused.
    private static var formatters: [String: DateFormatter] = [:]

    /// The formatter of one tick pattern, locale and calendar, made on first use. Call only while `lock` is held.
    private static func formatter(for pattern: (template: String, fallback: String), locale: Locale, calendar: Calendar) -> DateFormatter {
        let key = "\(pattern.template)|\(pattern.fallback)|\(locale.identifier)|\(calendar.identifier)|\(calendar.timeZone.identifier)"
        if let cached = formatters[key] {
            return cached
        }
        if formatters.count >= maximumCachedFormatters {
            formatters.removeAll()
        }
        let made = DateFormatter()
        made.calendar = calendar
        made.locale = locale
        made.timeZone = calendar.timeZone
        made.dateFormat = DateFormatter.dateFormat(fromTemplate: pattern.template, options: 0, locale: locale) ?? pattern.fallback
        formatters[key] = made
        return made
    }

    /// The most tick formatters kept at once; a caller that brings more combinations than this empties the cache rather than
    /// letting it grow without bound.
    private static let maximumCachedFormatters = 32

    /// The localised template for each label style, and the pattern used if the system cannot build one.
    private var pattern: (template: String, fallback: String) {
        switch labels {
        case .hour: return ("j", "HH")
        case .weekday: return ("EEE", "EEE")
        case .dayAndMonth: return ("dMMM", "d MMM")
        }
    }

    /// The ticks of the first step that fits, or `nil` when no step fits.
    private static func firstFitting(_ steps: [Int], _ ticks: (Int) -> [Date]?) -> [Date]? {
        for step in steps {
            if let fitted = ticks(step) {
                return fitted
            }
        }
        return nil
    }

    /// The whole hours after `start` and up to `end` that fall on a multiple of `step`, or `nil` when there are too many.
    private static func hourTicks(from start: Date, to end: Date, every step: Int, calendar: Calendar) -> [Date]? {
        guard let firstHour = calendar.dateInterval(of: .hour, for: start)?.end else { return nil }
        var ticks: [Date] = []
        var cursor = firstHour
        while cursor <= end {
            if calendar.component(.hour, from: cursor) % step == 0 {
                guard ticks.count < maximumTicks else { return nil }
                ticks.append(cursor)
            }
            guard let next = calendar.date(byAdding: .hour, value: 1, to: cursor) else { break }
            cursor = next
        }
        return ticks
    }

    /// The midnights from the first one at or after `start` up to `end`, every `step` days, or `nil` when there are too many.
    private static func dayTicks(from start: Date, to end: Date, every step: Int, calendar: Calendar) -> [Date]? {
        var ticks: [Date] = []
        var cursor = calendar.startOfDay(for: start)
        if cursor < start, let nextDay = calendar.date(byAdding: .day, value: 1, to: cursor) {
            cursor = nextDay
        }
        while cursor <= end {
            guard ticks.count < maximumTicks else { return nil }
            ticks.append(cursor)
            guard let next = calendar.date(byAdding: .day, value: step, to: cursor) else { break }
            cursor = next
        }
        return ticks
    }
}
