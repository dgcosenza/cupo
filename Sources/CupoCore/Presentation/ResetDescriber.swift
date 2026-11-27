import Foundation

/// Describes when a window resets, as a clock time for a date or as the one-line status of a window. Every reset is shown at
/// its nearest whole minute (`ResetInstant`), so that a clock time and a countdown always agree (E4.6).
public enum ResetDescriber {
    /// The clock time of `instant` relative to `now`: "Today 17:49", "Tomorrow 09:00", a weekday name
    /// within the next six days, otherwise "18 Oct 04:59". Day and month names are English, because the UI is
    /// English-only. The clock follows the hour cycle of `locale`, shown as "17:49" or "5:49 PM".
    public static func absolute(_ instant: Date, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let date = ResetInstant.rounded(instant)
        let dayOffset = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: date)
        ).day ?? 0
        let clock = text(date, pattern: usesTwelveHourClock(locale) ? "h:mm a" : "HH:mm", calendar: calendar)
        switch dayOffset {
        case 0:
            return String(localized: "Today \(clock)")
        case 1:
            return String(localized: "Tomorrow \(clock)")
        case 2...6:
            let weekday = text(date, pattern: "EEEE", calendar: calendar)
            return String(localized: "\(weekday) \(clock)")
        default:
            let dayAndMonth = text(date, pattern: "d MMM", calendar: calendar)
            return String(localized: "\(dayAndMonth) \(clock)")
        }
    }

    /// The one-line status of a window at `now`: "Not applicable right now" when disabled, "Resets in 4h 05m" when a
    /// reset is in the future ("Resets now" when it is not), "Starts with your next request" for an unstarted window,
    /// otherwise "Reset time unknown". The countdown runs to the reset’s nearest whole minute (`ResetInstant`). `calendar`
    /// and `locale` are accepted for symmetry with `absolute`; the wording of a countdown does not depend on them.
    public static func line(for window: QuotaWindow, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        if window.isDisabled {
            return WindowNotes.disabled
        }
        if let reset = window.resetsAt {
            let resetsAt = ResetInstant.rounded(reset)
            // A reset at or before now would read "Resets in now", which is not a sentence.
            if resetsAt <= now {
                return String(localized: "Resets now")
            }
            let countdown = CountdownFormatter.string(from: now, to: resetsAt)
            return String(localized: "Resets in \(countdown)")
        }
        // Nothing used is only known when the reading is current: a window without one has no usage to call unused.
        if window.hasCurrentReading, FractionMath.clampedUnit(window.usedFraction) <= 0 {
            return WindowNotes.notStarted
        }
        return String(localized: "Reset time unknown")
    }

    /// Whether the hour cycle of `locale` is a 12-hour one, which the locale carries (see `ClockFormat.locale(from:)`).
    private static func usesTwelveHourClock(_ locale: Locale) -> Bool {
        switch locale.hourCycle {
        case .zeroToEleven, .oneToTwelve:
            return true
        default:
            return false
        }
    }

    /// Formats `date` with an explicit English pattern, in the calendar’s time zone. The formatter is reused from
    /// `DateFormatterCache`, because the interface formats reset times on every redraw.
    private static func text(_ date: Date, pattern: String, calendar: Calendar) -> String {
        DateFormatterCache.shared.string(from: date, pattern: pattern, calendar: calendar, locale: englishPOSIX)
    }

    /// The locale of every pattern that `text` formats with: English, with no regional settings.
    private static let englishPOSIX = Locale(identifier: "en_US_POSIX")
}
