import Foundation

/// Reuses configured date formatters. A `DateFormatter` costs far more to create than to use, and the interface formats reset
/// times on every redraw, so each formatter is kept under the settings that configure it: the calendar with its time zone, the
/// locale and the pattern. A reused formatter gives the same text as a new one configured with the same settings.
///
/// Invariant: `formatters` is read and written only while `lock` is held, so no two threads share one formatter.
final class DateFormatterCache: @unchecked Sendable {
    /// The cache that the presentation helpers share.
    static let shared = DateFormatterCache()

    /// The settings that configure a formatter. Equal keys give formatters that format every date identically.
    struct Key: Hashable {
        let calendar: Calendar
        let timeZone: TimeZone
        let locale: Locale
        let pattern: String
    }

    /// The most formatters kept at once. The presentation uses a few patterns and calendars; when a caller brings more settings
    /// than this, the cache is emptied rather than grown.
    static let capacity = 32

    private let lock = NSLock()
    private var formatters: [Key: DateFormatter] = [:]

    /// `date` formatted with `pattern`, in the time zone and calendar of `calendar` and in `locale`.
    func string(from date: Date, pattern: String, calendar: Calendar, locale: Locale) -> String {
        let key = Key(calendar: calendar, timeZone: calendar.timeZone, locale: locale, pattern: pattern)
        return lock.withLock {
            let formatter: DateFormatter
            if let cached = formatters[key] {
                formatter = cached
            } else {
                if formatters.count >= Self.capacity {
                    formatters.removeAll()
                }
                formatter = Self.makeFormatter(key)
                formatters[key] = formatter
            }
            return formatter.string(from: date)
        }
    }

    /// A new formatter configured with `key`, in the order the presentation has always used.
    private static func makeFormatter(_ key: Key) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = key.calendar
        formatter.locale = key.locale
        formatter.timeZone = key.timeZone
        formatter.dateFormat = key.pattern
        return formatter
    }
}
