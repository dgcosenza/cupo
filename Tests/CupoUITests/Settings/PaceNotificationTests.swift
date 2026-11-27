import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Pace warning wording")
struct PaceNotificationTests {
    /// The instant the events are judged at: 12:53 in Buenos Aires on 11 October 2026, as the other wording tests use.
    private let now = Date(timeIntervalSince1970: 1_791_734_000)
    /// English dates with the 24-hour clock, so an expected reset reads "17:53" with no day period to match.
    private let locale = ClockFormat.twentyFourHour.locale(from: Locale(identifier: "en_GB"))
    private let calendar = DetailTestSupport.calendar
    private let accountID = UUID()

    /// A pace warning that the window runs out `runsIn` seconds from now, with its reset `resetIn` seconds from now.
    private func pace(runsIn: TimeInterval = 40 * 60, resetIn: TimeInterval? = 18_000,
                      window: String = "5-hour window", group: String? = nil) -> UsageNotificationEvent {
        UsageNotificationEvent(
            kind: .paceWarning(runsOutAt: now.addingTimeInterval(runsIn)),
            accountID: accountID,
            accountName: "Claude Code",
            windowID: "five_hour",
            windowTitle: window,
            windowGroup: group,
            usedFraction: 0.5,
            resetsAt: resetIn.map { now.addingTimeInterval($0) },
            id: "pace|test"
        )
    }

    private func make(_ event: UsageNotificationEvent, locale: Locale? = nil) -> NotificationText.Content {
        NotificationText.make(for: event, mode: .remaining, now: now, locale: locale ?? self.locale, calendar: calendar)
    }

    /// The system sets the day period after a narrow no-break space (U+202F). The tests state the wording, not the spacing.
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ")
    }

    @Test("The title says the window may run out early, and names the agent and the window")
    func title() {
        #expect(make(pace()).title == "Claude Code — 5-hour window may run out early")
    }

    @Test("The body gives the countdown and the clock time of the reset")
    func body() {
        #expect(make(pace()).body == "At this pace it runs out in 40m, before it resets at 17:53.")
    }

    @Test("A group name comes in front of the window title")
    func groupTitle() {
        let content = make(pace(window: "Weekly", group: "Gemini Models"))
        #expect(content.title == "Claude Code — Gemini Models · Weekly may run out early")
    }

    @Test("Without a known reset the body ends after the countdown, with no clock time")
    func withoutReset() {
        #expect(make(pace(resetIn: nil)).body == "At this pace it runs out in 40m.")
    }

    @Test("Below an hour the countdown is whole minutes, rounded up")
    func minutesRoundUp() {
        #expect(NotificationText.paceCountdown(from: now, to: now.addingTimeInterval(39 * 60 + 30)) == "40m")
        #expect(NotificationText.paceCountdown(from: now, to: now.addingTimeInterval(60)) == "1m")
    }

    @Test("From an hour on the countdown is hours and minutes")
    func hoursAndMinutes() {
        #expect(make(pace(runsIn: 90 * 60)).body == "At this pace it runs out in 1h 30m, before it resets at 17:53.")
    }

    @Test("Fifty-nine minutes and a second read as one hour, never as fifty-nine minutes beside a count of sixty")
    func boundaryAtAnHour() {
        #expect(NotificationText.paceCountdown(from: now, to: now.addingTimeInterval(59 * 60 + 1)) == "1h 00m")
        #expect(NotificationText.paceCountdown(from: now, to: now.addingTimeInterval(59 * 60)) == "59m")
    }

    @Test("The 12-hour clock writes the reset with its day period")
    func twelveHourClock() {
        let twelveHour = ClockFormat.twelveHour.locale(from: Locale(identifier: "en_US"))
        #expect(plain(make(pace(), locale: twelveHour).body) == "At this pace it runs out in 40m, before it resets at 5:53 PM.")
    }
}
