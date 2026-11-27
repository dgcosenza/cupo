import Foundation

/// The line that says when a Test Connection was made, such as "Checked at 17:45". The clock time follows the locale’s
/// hour cycle, as every clock time in the app does, and it is written in the zone of `calendar`.
enum ConnectionCheckLabel {
    /// - Parameters:
    ///   - checkedAt: the moment the test finished.
    ///   - locale: the user’s display locale, which carries the clock preference.
    ///   - calendar: supplies the time zone the clock time is read in; the current calendar by default.
    static func make(checkedAt: Date, locale: Locale, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = DateFormatter.dateFormat(fromTemplate: "jm", options: 0, locale: locale) ?? "HH:mm"
        return String(localized: "Checked at \(formatter.string(from: checkedAt))")
    }
}
