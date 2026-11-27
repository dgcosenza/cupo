import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Notification wording")
struct NotificationTextTests {
    /// The instant the events are judged at: 12:53:00 in Buenos Aires on 11 October 2026, a whole minute. Resets are offsets
    /// from it, so no test reads the clock. A whole minute keeps every reset on a minute, so the countdowns are exact; the
    /// rounding of an instant that is not on a minute is tested on its own (ResetAgreementTests).
    private let now = Date(timeIntervalSince1970: 1_791_733_980)
    /// English dates with the 24-hour clock, so an expected reset reads "Today 16:58" with no day period to match.
    private let locale = ClockFormat.twentyFourHour.locale(from: Locale(identifier: "en_GB"))
    /// The calendar is pinned to Buenos Aires, so the clock times in the expected wording hold on every machine.
    private let calendar = DetailTestSupport.calendar
    private let accountID = UUID()

    private func threshold(percent: Int = 80, used: Double = 0.8, window: String = "5-hour window",
                           group: String? = nil, resetIn: TimeInterval? = 14_700) -> UsageNotificationEvent {
        UsageNotificationEvent(
            kind: .thresholdCrossed(percentUsed: percent),
            accountID: accountID,
            accountName: "Claude Code",
            windowID: "five_hour",
            windowTitle: window,
            windowGroup: group,
            usedFraction: used,
            resetsAt: resetIn.map { now.addingTimeInterval($0) },
            id: "threshold|test"
        )
    }

    private func reset(window: String = "5-hour window", group: String? = nil) -> UsageNotificationEvent {
        UsageNotificationEvent(
            kind: .windowReset,
            accountID: accountID,
            accountName: "Claude Code",
            windowID: "five_hour",
            windowTitle: window,
            windowGroup: group,
            usedFraction: 0.1,
            resetsAt: now.addingTimeInterval(18_000),
            id: "reset|test"
        )
    }

    private func make(_ event: UsageNotificationEvent, mode: UsageDisplayMode = .remaining,
                      locale: Locale? = nil) -> NotificationText.Content {
        NotificationText.make(for: event, mode: mode, now: now, locale: locale ?? self.locale, calendar: calendar)
    }

    /// The system sets the day period after a narrow no-break space (U+202F). The tests state the wording, not the spacing.
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ")
    }

    @Test("A threshold names the agent, window and level, and says what is left, when it resets and the clock time of that")
    func thresholdRemaining() {
        let content = make(threshold())
        #expect(content.title == "Claude Code — 5-hour window at 80%")
        #expect(content.body == "20% left. Resets in 4h 05m (Today 16:58).")
    }

    @Test("In used mode the same threshold says what is used, with the title unchanged")
    func thresholdUsed() {
        let content = make(threshold(), mode: .used)
        #expect(content.title == "Claude Code — 5-hour window at 80%")
        #expect(content.body == "80% used. Resets in 4h 05m (Today 16:58).")
    }

    @Test("A group name comes in front of the window title, and a reset on another day gives its date")
    func thresholdWithGroup() {
        let content = make(threshold(percent: 95, used: 0.95, window: "Weekly", group: "Gemini Models", resetIn: 576_000))
        #expect(content.title == "Claude Code — Gemini Models · Weekly at 95%")
        #expect(content.body == "5% left. Resets in 6d 16h (18 Oct 04:53).")
    }

    @Test("A threshold with no reset time says so, with no clock time")
    func thresholdWithoutReset() {
        let content = make(threshold(resetIn: nil))
        #expect(content.body == "20% left. Reset time unknown.")
    }

    @Test("A reset time that has already passed reads as a reset now, with no clock time")
    func thresholdResetPassed() {
        let content = make(threshold(resetIn: -60))
        #expect(content.body == "20% left. Resets now.")
    }

    @Test("The clock time of a reset follows the 12-hour clock with its day period")
    func thresholdTwelveHour() {
        let twelveHour = ClockFormat.twelveHour.locale(from: Locale(identifier: "en_US"))
        let body = plain(make(threshold(), locale: twelveHour).body)
        #expect(body == "20% left. Resets in 4h 05m (Today 4:58 PM).")
    }

    @Test("A reset names the agent and window and says a fresh window is available")
    func resetEvent() {
        let content = make(reset())
        #expect(content.title == "Claude Code — 5-hour window has reset")
        #expect(content.body == "A fresh window is available.")
    }

    @Test("A reset of a grouped window names the group in front of the window")
    func resetWithGroup() {
        let content = make(reset(window: "Weekly", group: "Gemini Models"))
        #expect(content.title == "Claude Code — Gemini Models · Weekly has reset")
        #expect(content.body == "A fresh window is available.")
    }

    @Test("The sample notification shows the wording of the threshold, with its clock time, in either mode")
    func sample() {
        let event = NotificationText.sampleEvent(id: "test|sample", accountID: accountID, now: now)
        #expect(make(event).title == "Claude Code — 5-hour window at 80%")
        #expect(make(event).body == "20% left. Resets in 4h 05m (Today 16:58).")
        #expect(make(event, mode: .used).body == "80% used. Resets in 4h 05m (Today 16:58).")
        #expect(event.id == "test|sample")
        #expect(event.accountID == accountID)
    }
}
