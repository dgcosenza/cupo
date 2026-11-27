import Foundation

/// Renders the time left until a moment as a countdown, in a compact or a spoken form.
public enum CountdownFormatter {
    /// The wording family: short symbols for the interface, full words for speech and tooltips.
    public enum Style: Sendable {
        case compact
        case spoken
    }

    /// The time from `now` to `target`, rounded up to whole seconds. A target at or before `now` reads "now".
    public static func string(from now: Date, to target: Date, style: Style = .compact) -> String {
        let seconds = wholeSecondsRemaining(from: now, to: target)
        switch style {
        case .compact: return compact(seconds)
        case .spoken: return spoken(seconds)
        }
    }

    /// Seconds until the countdown text for `target` next changes: 1 below one hour, else to the next minute or hour.
    public static func refreshInterval(from now: Date, to target: Date) -> TimeInterval {
        let remaining = target.timeIntervalSince(now)
        guard !remaining.isNaN, remaining >= 3600 else { return 1 }
        let capped = min(remaining, longestSpan)
        // The text changes when the rounded-up second count falls to a multiple of the step minus one.
        // Below a day the step is one minute (the text shows minutes); from a day on it is one hour.
        let step: Double = remaining >= 86_400 ? 3600 : 60
        let lastChange = step * (((capped + 1) / step).rounded(.up) - 1) - 1
        return capped - lastChange
    }

    /// Longest span that is formatted. Anything beyond it is treated as this value, so conversions cannot overflow.
    private static let longestSpan: Double = 1e12

    private static func wholeSecondsRemaining(from now: Date, to target: Date) -> Int {
        let remaining = target.timeIntervalSince(now)
        guard remaining > 0 else { return 0 }
        return Int(min(remaining, longestSpan).rounded(.up))
    }

    private static func compact(_ seconds: Int) -> String {
        if seconds == 0 { return String(localized: "now") }
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m \(twoDigits(seconds % 60))s" }
        if seconds < 86_400 { return "\(seconds / 3600)h \(twoDigits(seconds % 3600 / 60))m" }
        return "\(seconds / 86_400)d \(twoDigits(seconds % 86_400 / 3600))h"
    }

    private static func spoken(_ seconds: Int) -> String {
        if seconds == 0 { return String(localized: "now") }
        if seconds < 60 {
            return seconds == 1 ? String(localized: "1 second") : String(localized: "\(seconds) seconds")
        }
        if seconds < 3600 {
            let minutes = seconds / 60
            return minutes == 1 ? String(localized: "1 minute") : String(localized: "\(minutes) minutes")
        }
        if seconds < 86_400 {
            return hoursAndMinutes(hours: seconds / 3600, minutes: seconds % 3600 / 60)
        }
        return daysAndHours(days: seconds / 86_400, hours: seconds % 86_400 / 3600)
    }

    /// Each sentence is one localizable literal, so no singular or plural fragment is ever concatenated.
    private static func hoursAndMinutes(hours: Int, minutes: Int) -> String {
        switch (hours, minutes) {
        case (1, 0): return String(localized: "1 hour")
        case (_, 0): return String(localized: "\(hours) hours")
        case (1, 1): return String(localized: "1 hour 1 minute")
        case (1, _): return String(localized: "1 hour \(minutes) minutes")
        case (_, 1): return String(localized: "\(hours) hours 1 minute")
        default: return String(localized: "\(hours) hours \(minutes) minutes")
        }
    }

    private static func daysAndHours(days: Int, hours: Int) -> String {
        switch (days, hours) {
        case (1, 0): return String(localized: "1 day")
        case (_, 0): return String(localized: "\(days) days")
        case (1, 1): return String(localized: "1 day 1 hour")
        case (1, _): return String(localized: "1 day \(hours) hours")
        case (_, 1): return String(localized: "\(days) days 1 hour")
        default: return String(localized: "\(days) days \(hours) hours")
        }
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }
}
