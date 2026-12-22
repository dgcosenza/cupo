import Foundation
import CupoCore

/// The words of a usage notification: a threshold warning or a window reset. Pure, so the wording is tested without the
/// notification centre. Each sentence is one localized string; two sentences in a body are joined with a space.
enum NotificationText {
    /// The title and body of one notification.
    struct Content: Equatable, Sendable {
        let title: String
        let body: String
    }

    /// The notification for an event. `mode` decides whether a threshold reads "20% left" or "80% used". Every time in the
    /// text is written with `locale`, the display locale of the settings, and `calendar`, as every time shown to the user is.
    static func make(for event: UsageNotificationEvent, mode: UsageDisplayMode, now: Date, locale: Locale,
                     calendar: Calendar = .current) -> Content {
        let account = event.accountName
        let window = localized(event.windowTitle)
        let group = event.windowGroup.map(localized)
        switch event.kind {
        case .thresholdCrossed(let percent):
            return Content(
                title: thresholdTitle(account: account, group: group, window: window, percent: percent),
                body: thresholdBody(for: event, mode: mode, now: now, locale: locale, calendar: calendar)
            )
        case .windowReset:
            return Content(
                title: resetTitle(account: account, group: group, window: window),
                body: String(localized: "A fresh window is available.")
            )
        case .paceWarning(let runsOutAt):
            return Content(
                title: paceTitle(account: account, group: group, window: window),
                body: paceBody(runsOutAt: runsOutAt, resetsAt: event.resetsAt, now: now, locale: locale, calendar: calendar)
            )
        }
    }

    /// The time until a window runs out at the recent pace, as the pace warning writes it: whole minutes rounded up below
    /// an hour ("40m"), and hours and minutes from an hour on ("1h 30m"). The long form is written from the rounded minutes,
    /// so 59 minutes and 1 second read as "1h 00m" rather than as "59m 01s" beside a count of sixty minutes.
    static func paceCountdown(from now: Date, to runsOutAt: Date) -> String {
        let elapsed = runsOutAt.timeIntervalSince(now)
        guard elapsed.isFinite else { return CountdownFormatter.string(from: now, to: runsOutAt) }
        let roundedMinutes = (max(0, elapsed) / 60).rounded(.up)
        guard let minutes = Int(exactly: roundedMinutes) else {
            return CountdownFormatter.string(from: now, to: runsOutAt)
        }
        guard minutes >= 60 else { return "\(minutes)m" }
        return CountdownFormatter.string(from: now, to: now.addingTimeInterval(TimeInterval(minutes) * 60))
    }

    /// A sample threshold event for "Send Test Notification". Its reset is four hours and five minutes away, the example
    /// the design shows.
    static func sampleEvent(id: String, accountID: UUID, now: Date) -> UsageNotificationEvent {
        UsageNotificationEvent(
            kind: .thresholdCrossed(percentUsed: 80),
            accountID: accountID,
            accountName: "Claude Code",
            windowID: "five_hour",
            windowTitle: "5-hour window",
            usedFraction: 0.8,
            resetsAt: now.addingTimeInterval(4 * 3600 + 5 * 60),
            id: id
        )
    }

    private static func thresholdTitle(account: String, group: String?, window: String, percent: Int) -> String {
        if let group {
            return String(localized: "\(account) — \(group) · \(window) at \(percent)%")
        }
        return String(localized: "\(account) — \(window) at \(percent)%")
    }

    private static func resetTitle(account: String, group: String?, window: String) -> String {
        if let group {
            return String(localized: "\(account) — \(group) · \(window) has reset")
        }
        return String(localized: "\(account) — \(window) has reset")
    }

    private static func paceTitle(account: String, group: String?, window: String) -> String {
        if let group {
            return String(localized: "\(account) — \(group) · \(window) may run out early")
        }
        return String(localized: "\(account) — \(window) may run out early")
    }

    /// "At this pace it runs out in 40m, before it resets at 17:49." Without a known reset the sentence ends after the
    /// countdown, so no clock time is invented.
    private static func paceBody(runsOutAt: Date, resetsAt: Date?, now: Date, locale: Locale, calendar: Calendar) -> String {
        let countdown = paceCountdown(from: now, to: runsOutAt)
        guard let resetsAt else {
            return String(localized: "At this pace it runs out in \(countdown).")
        }
        let clock = clockTime(ResetInstant.rounded(resetsAt), locale: locale, calendar: calendar)
        return String(localized: "At this pace it runs out in \(countdown), before it resets at \(clock).")
    }

    /// The clock time of `date` in `locale`, such as "17:49" or "5:49 PM", in the time zone of `calendar`.
    private static func clockTime(_ date: Date, locale: Locale, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = DateFormatter.dateFormat(fromTemplate: "jm", options: 0, locale: locale) ?? "HH:mm"
        return formatter.string(from: date)
    }

    /// "20% left. Resets in 4h 05m (Today 17:49)." in remaining mode, "80% used. …" in used mode.
    private static func thresholdBody(for event: UsageNotificationEvent, mode: UsageDisplayMode, now: Date,
                                      locale: Locale, calendar: Calendar) -> String {
        let window = QuotaWindow(
            id: event.windowID,
            kind: .custom,
            title: event.windowTitle,
            group: event.windowGroup,
            usedFraction: event.usedFraction,
            resetsAt: event.resetsAt
        )
        let value = PercentFormatter.headline(for: window, mode: mode).value
        let usage: String
        switch mode {
        case .remaining:
            usage = String(localized: "\(value) left.")
        case .used:
            usage = String(localized: "\(value) used.")
        }
        return [usage, resetSentence(for: window, now: now, locale: locale, calendar: calendar)].joined(separator: " ")
    }

    /// The reset as one sentence. While the reset is ahead it reads the countdown with the clock time of the reset, so the
    /// notification shows the time in the user’s clock format. Otherwise it reads the window’s own status, such as
    /// "Reset time unknown".
    private static func resetSentence(for window: QuotaWindow, now: Date, locale: Locale, calendar: Calendar) -> String {
        let line = ResetDescriber.line(for: window, now: now, calendar: calendar, locale: locale)
        // The guard judges the rounded reset, the instant that `line` counts down to, so the clock time is never shown beside "Resets now".
        guard let reset = window.resetsAt, ResetInstant.rounded(reset) > now else {
            return String(localized: "\(line).")
        }
        let resetsAt = ResetInstant.rounded(reset)
        let clock = ResetDescriber.absolute(resetsAt, now: now, calendar: calendar, locale: locale)
        return String(localized: "\(line) (\(clock)).")
    }

    /// A window title or group name from Core, translated when a translation exists.
    private static func localized(_ text: String) -> String {
        String(localized: String.LocalizationValue(text))
    }
}
