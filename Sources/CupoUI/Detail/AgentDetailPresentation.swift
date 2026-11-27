import Foundation
import CupoCore

/// The decisions the agent detail makes, and the sentences it builds itself. They live apart from the views so that
/// the rules can be tested.
enum AgentDetailPresentation {
    /// "22% used · 78% left", the two shares of a window side by side. `nil` for a disabled window, which has no
    /// meaningful share.
    static func usedAndLeft(usedFraction: Double, isDisabled: Bool) -> String? {
        guard !isDisabled else { return nil }
        let used = PercentFormatter.percent(usedFraction)
        let left = PercentFormatter.percent(1 - usedFraction)
        return String(localized: "\(used) used · \(left) left")
    }

    /// "62% of the window has elapsed", the caption under the time-elapsed bar.
    static func elapsedCaption(_ fraction: Double) -> String {
        String(localized: "\(PercentFormatter.percent(fraction)) of the window has elapsed")
    }

    /// The reset time as a clock time in `locale`, such as "Today 17:49" or "Today 5:49 PM". Every clock time in the
    /// detail is formatted through here, with the user’s clock format. `calendar` decides which day and zone the time
    /// belongs to; the views use the current calendar, and the tests pin one.
    static func resetTime(_ resetsAt: Date, now: Date, locale: Locale, calendar: Calendar = .current) -> String {
        ResetDescriber.absolute(resetsAt, now: now, calendar: calendar, locale: locale)
    }

    /// When the windows of a snapshot were observed: the provider’s own timestamp, or else the last success, and never
    /// later than `now`. A cached reading is therefore placed at its age, not at the moment it is shown.
    static func readingDate(_ snapshot: UsageSnapshot?, now: Date) -> Date {
        min(snapshot?.effectiveDataDate ?? now, now)
    }

    /// The account’s identity as the provider reported it, trimmed. `nil` when the user hides account labels, or when
    /// the provider reported none.
    static func accountLabel(_ snapshot: UsageSnapshot?, hidden: Bool) -> String? {
        guard !hidden, let label = snapshot?.accountLabel else { return nil }
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Whether the notes section appears: only when the notes contain some text.
    static func showsNotes(_ notes: String) -> Bool {
        !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Whether the facts section appears: only when the provider reported facts.
    static func showsFacts(_ facts: [UsageFact]) -> Bool {
        !facts.isEmpty
    }

    /// Whether a window shows its forecast. A disabled window is not in use, and a window without a current reading (never
    /// entered, or outdated) has no pace to project, so neither has one.
    static func showsForecast(for window: QuotaWindow) -> Bool {
        !window.isDisabled && window.hasCurrentReading
    }

    /// Whether a window shows its history chart and the caption that stands in for it. A window that has not started has
    /// no usage to chart, and a disabled one is not in use, so neither gets a chart area.
    static func showsHistoryChart(for window: QuotaWindow) -> Bool {
        showsForecast(for: window) && !hasNotStarted(window)
    }

    /// Whether a window has not started: its reading is current, it has no reset time and no usage. The provider’s
    /// "Starts with your next request" or its own note for that state describes it. A window without a current reading
    /// has not started only in the sense that nothing is known, so it is not counted here.
    static func hasNotStarted(_ window: QuotaWindow) -> Bool {
        window.hasCurrentReading && window.resetsAt == nil && window.usedFraction <= 0
    }

    /// Whether a detail with no windows says so. An ok reading that reports facts is described by them, which the facts
    /// card lists below, so the note is left out, as the agent card leaves it out. A failed refresh is explained by its banner.
    static func showsNoWindowsNote(status: SnapshotStatus, facts: [UsageFact]) -> Bool {
        AgentCardLayout.showsNoWindowsNote(status: status) && facts.isEmpty
    }

    /// Whether the agent’s windows fill the whole width of the column rather than sharing it in a grid. One window stands
    /// alone; two or more keep the adaptive grid.
    static func panelsSpanFullWidth(windowCount: Int) -> Bool {
        windowCount == 1
    }

    /// Whether the header offers "Open Usage Page": only for an agent that names a page, the template’s or the provider’s.
    static func offersUsagePage(_ identity: AgentIdentity) -> Bool {
        identity.usagePageURL != nil
    }
}
