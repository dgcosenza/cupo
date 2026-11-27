import Foundation
import Testing
import CupoCore
@testable import CupoUI

/// The rounded reset rule (E4.6) as the interface applies it: a countdown and a clock time of one reset are written from the
/// reset’s nearest whole minute, so they always agree. The fixtures sit a few seconds off the minute on purpose.
@Suite("Countdowns and clock times of a reset agree")
struct ResetAgreementTests {
    /// 12:53:00 in Buenos Aires on 11 October 2026.
    private let minute = Date(timeIntervalSince1970: 1_791_733_980)
    private let locale = ClockFormat.twentyFourHour.locale(from: Locale(identifier: "en_GB"))
    private let calendar = DetailTestSupport.calendar

    /// A 5-hour window with half of it used, resetting at `resetsAt`.
    private func window(resetsAt: Date) -> QuotaWindow {
        QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.5, resetsAt: resetsAt, duration: 18_000)
    }

    @Test("A reset 20 seconds past a minute reads the countdown and the clock time of the minute it rounds to")
    func secondsAfterAMinute() {
        // 16:58:20 rounds to 16:58:00: four hours and five minutes from 12:53:00.
        let resetsAt = minute.addingTimeInterval(14_700 + 20)
        let presentation = WindowPresentation(window: window(resetsAt: resetsAt), mode: .remaining, locale: locale, now: minute)
        #expect(presentation.statusLine == "Resets in 4h 05m")
        #expect(presentation.accessibilityLabel.contains("resets in 4 hours 5 minutes"))
        #expect(ResetDescriber.absolute(resetsAt, now: minute, calendar: calendar, locale: locale) == "Today 16:58")
    }

    @Test("A reset at 59.68 seconds past a minute rounds up, so the countdown and the clock time move together")
    func nearlyAMinuteLate() {
        // 13:53:59.68 rounds to 13:54:00: one hour and one minute from 12:53:00.
        let resetsAt = minute.addingTimeInterval(3_600 + 59.68)
        let presentation = WindowPresentation(window: window(resetsAt: resetsAt), mode: .remaining, locale: locale, now: minute)
        #expect(presentation.statusLine == "Resets in 1h 01m")
        #expect(presentation.accessibilityLabel.contains("resets in 1 hour 1 minute"))
        #expect(ResetDescriber.absolute(resetsAt, now: minute, calendar: calendar, locale: locale) == "Today 13:54")
    }

    @Test("A reset whose rounded minute has come reads as reset now, in words as well as on screen")
    func roundedToNow() {
        // 12:53:20 rounds to 12:53:00, which is the moment itself.
        #expect(WindowPresentation.spokenReset(minute.addingTimeInterval(20), now: minute) == "resets now")
        #expect(WindowPresentation.spokenReset(minute.addingTimeInterval(14_700 + 20), now: minute) == "resets in 4 hours 5 minutes")
    }

    @Test("The notification sentence drops the clock time when the rounded reset has come, as its countdown does")
    func notificationAtTheRoundedReset() {
        let event = UsageNotificationEvent(
            kind: .thresholdCrossed(percentUsed: 80),
            accountID: UUID(),
            accountName: "Claude Code",
            windowID: "five_hour",
            windowTitle: "5-hour window",
            usedFraction: 0.8,
            resetsAt: minute.addingTimeInterval(20),
            id: "threshold|rounded"
        )
        let content = NotificationText.make(for: event, mode: .remaining, now: minute.addingTimeInterval(4), locale: locale, calendar: calendar)
        #expect(content.body == "20% left. Resets now.")
    }

    @Test("The pace warning names the clock time of the rounded reset")
    func paceWarningClockTime() {
        // 16:58:20 rounds to 16:58, so the warning names 16:58 and not 16:58 with the seconds dropped to 16:57.
        let event = UsageNotificationEvent(
            kind: .paceWarning(runsOutAt: minute.addingTimeInterval(1_800)),
            accountID: UUID(),
            accountName: "Claude Code",
            windowID: "five_hour",
            windowTitle: "5-hour window",
            usedFraction: 0.6,
            resetsAt: minute.addingTimeInterval(14_700 + 20),
            id: "pace|rounded"
        )
        let content = NotificationText.make(for: event, mode: .remaining, now: minute, locale: locale, calendar: calendar)
        #expect(content.body.hasSuffix("before it resets at 16:58."))
    }

    @Test("The footer of the menu bar counts down to the rounded reset")
    func popoverFooter() throws {
        // 14:53:20 rounds to 14:53:00, two hours from 12:53:00.
        let account = AgentAccount(name: "Codex", provider: .codex)
        let snapshot = UsageSnapshot(
            accountID: account.id,
            fetchedAt: minute,
            lastSuccessAt: minute,
            status: .ok,
            source: .liveAPI,
            windows: [window(resetsAt: minute.addingTimeInterval(7_200 + 20))]
        )
        let summary = OverviewSummary.make(accounts: [account], snapshots: [account.id: snapshot], now: minute)
        let reset = try #require(summary.nextReset)
        #expect(MenuBarPopoverPresentation.countdownTarget(for: reset) == minute.addingTimeInterval(7_200))
        #expect(MenuBarPopoverPresentation.nextResetLine(reset, now: minute) == "Next reset: Codex · 5-hour window in 2h 00m")
    }
}
