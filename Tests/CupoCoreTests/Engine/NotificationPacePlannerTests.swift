import Foundation
import Testing
@testable import CupoCore

/// The pace warning: one event per window period, planned only when every condition of the specification holds.
///
/// Each scenario fixes the burn rate with one earlier sample, so the forecast is exact: at `used` with `perHour` of usage per
/// hour, the window reaches `used + perHour × hours left` at its reset and runs out after `(1 − used) ÷ perHour` hours.
@Suite struct NotificationPacePlannerTests {
    private let now = EngineFixtures.start
    private let account = EngineFixtures.account("Claude Code", provider: .claudeCode, id: EngineFixtures.claudeID)

    /// The five-hour window, `resetsIn` seconds from now, at `used`.
    private func window(used: Double, resetsIn: TimeInterval? = 9_000, disabled: Bool = false) -> QuotaWindow {
        QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: used,
                    resetsAt: resetsIn.map { now.addingTimeInterval($0) }, duration: 18_000, isDisabled: disabled)
    }

    /// One sample half an hour ago in the same period, so that the usage rose at `perHour` since then.
    private func history(used: Double, perHour: Double, resetsIn: TimeInterval = 9_000) -> [HistoryPoint] {
        [HistoryPoint(windowID: "five_hour", timestamp: now.addingTimeInterval(-1_800),
                      usedFraction: max(0, used - perHour * 0.5), resetsAt: now.addingTimeInterval(resetsIn))]
    }

    private func planned(_ current: QuotaWindow, history: [HistoryPoint], settings: AppSettings = AppSettings(),
                         ledger: NotificationLedger = NotificationLedger(), status: SnapshotStatus = .ok) -> [UsageNotificationEvent] {
        let previous = UsageSnapshot(
            accountID: account.id, fetchedAt: now.addingTimeInterval(-300), lastSuccessAt: now.addingTimeInterval(-300),
            status: .ok, source: .liveAPI,
            windows: [QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.1,
                                  resetsAt: current.resetsAt, duration: 18_000)])
        let snapshot = UsageSnapshot(accountID: account.id, fetchedAt: now, lastSuccessAt: now, status: status,
                                     source: .liveAPI, windows: [current])
        return NotificationPlanner.events(account: account, previous: previous, current: snapshot, settings: settings,
                                          ledger: ledger, now: now, history: history)
    }

    private func paceEvents(_ events: [UsageNotificationEvent]) -> [UsageNotificationEvent] {
        events.filter { event in
            if case .paceWarning = event.kind { return true }
            return false
        }
    }

    private func runsOutAt(_ event: UsageNotificationEvent) -> Date? {
        if case .paceWarning(let date) = event.kind { return date }
        return nil
    }

    @Test func aWindowOnCourseToRunOutIsAnnouncedWithItsRunOutTime() throws {
        let current = window(used: 0.5)
        let events = paceEvents(planned(current, history: history(used: 0.5, perHour: 0.3)))
        let event = try #require(events.first)
        #expect(events.count == 1)
        // (1 − 0.5) ÷ 0.3 hours from now.
        let expected = now.addingTimeInterval(6_000)
        let when = try #require(runsOutAt(event))
        #expect(abs(when.timeIntervalSince(expected)) < 1)
        #expect(event.accountID == account.id)
        #expect(event.windowTitle == "5-hour window")
        #expect(event.resetsAt == current.resetsAt)
        #expect(event.usedFraction == 0.5)
    }

    @Test func thePaceIdentifierNamesTheAccountTheWindowAndThePeriod() throws {
        let current = window(used: 0.5)
        let event = try #require(paceEvents(planned(current, history: history(used: 0.5, perHour: 0.3))).first)
        let period = EngineFixtures.periodKey(now.addingTimeInterval(9_000))
        #expect(event.id == "pace|\(account.id.uuidString)|five_hour|\(period)")
    }

    @Test func theWarningCarriesTheWindowsGroup() throws {
        var grouped = window(used: 0.5)
        grouped.group = "Claude Models"
        let event = try #require(paceEvents(planned(grouped, history: history(used: 0.5, perHour: 0.3))).first)
        #expect(event.windowGroup == "Claude Models")
    }

    @Test func noWarningWhenThePaceWarningIsSwitchedOff() {
        var settings = AppSettings()
        settings.notifyOnPace = false
        let events = paceEvents(planned(window(used: 0.5), history: history(used: 0.5, perHour: 0.3), settings: settings))
        #expect(events.isEmpty)
    }

    @Test func noWarningFromAReadingThatFailed() {
        let events = paceEvents(planned(window(used: 0.5), history: history(used: 0.5, perHour: 0.3),
                                        status: .failed("The request timed out.")))
        #expect(events.isEmpty)
    }

    @Test func noWarningForADisabledWindow() {
        let events = paceEvents(planned(window(used: 0.5, disabled: true), history: history(used: 0.5, perHour: 0.3)))
        #expect(events.isEmpty)
    }

    @Test func noWarningWhileLessThanAQuarterOfTheWindowIsUsed() {
        // Forecast to run out (1.2 at the reset), but only 20% used, so the start of the window does not raise it.
        let events = paceEvents(planned(window(used: 0.2), history: history(used: 0.2, perHour: 0.4)))
        #expect(events.isEmpty)
    }

    @Test func aQuarterUsedIsEnoughToBeWarned() {
        // 25% used at 0.5 an hour: 1.5 at the reset, and the run-out is 1.5 hours away.
        let events = paceEvents(planned(window(used: 0.25), history: history(used: 0.25, perHour: 0.5)))
        #expect(events.count == 1)
    }

    @Test func noWarningAtOrAboveTheHighestWarningThreshold() {
        // 96% used is above the 95% threshold, which the threshold notification covers; the pace warning does not repeat it.
        let events = paceEvents(planned(window(used: 0.96), history: history(used: 0.96, perHour: 0.1)))
        #expect(events.isEmpty)
    }

    @Test func noWarningForAWindowThatIsNotForecastToRunOut() {
        // 0.5 + 0.1 × 2.5 = 0.75 at the reset: the window does not run out.
        let events = paceEvents(planned(window(used: 0.5), history: history(used: 0.5, perHour: 0.1)))
        #expect(events.isEmpty)
    }

    @Test func noWarningForARunOutLessThanTenMinutesAhead() {
        // 0.06 ÷ 0.5 hours = 7 minutes.
        let events = paceEvents(planned(window(used: 0.94), history: history(used: 0.94, perHour: 0.5)))
        #expect(events.isEmpty)
    }

    @Test func noWarningForARunOutLessThanFifteenMinutesBeforeTheReset() {
        // 0.5 ÷ 0.21 hours is about 2 hours 22 minutes, which is less than 15 minutes before a reset in 2 hours 30 minutes.
        let events = paceEvents(planned(window(used: 0.5, resetsIn: 9_000), history: history(used: 0.5, perHour: 0.21)))
        #expect(events.isEmpty)
    }

    @Test func noWarningWithoutAKnownReset() {
        let events = paceEvents(planned(window(used: 0.5, resetsIn: nil), history: history(used: 0.5, perHour: 0.3)))
        #expect(events.isEmpty)
    }

    @Test func oncePerPeriodTheWarningIsNotPlannedAgain() {
        let first = paceEvents(planned(window(used: 0.5), history: history(used: 0.5, perHour: 0.3)))
        let recorded = NotificationPlanner.recording(first, in: NotificationLedger(), now: now)
        let again = paceEvents(planned(window(used: 0.5), history: history(used: 0.5, perHour: 0.3), ledger: recorded))
        #expect(first.count == 1)
        #expect(again.isEmpty)
    }

    @Test func aDifferentPeriodHasItsOwnWarning() throws {
        let firstPeriod = paceEvents(planned(window(used: 0.5, resetsIn: 9_000),
                                             history: history(used: 0.5, perHour: 0.3, resetsIn: 9_000)))
        let nextPeriod = paceEvents(planned(window(used: 0.5, resetsIn: 27_000),
                                            history: history(used: 0.5, perHour: 0.3, resetsIn: 27_000)))
        let first = try #require(firstPeriod.first)
        let next = try #require(nextPeriod.first)
        #expect(first.id != next.id)
    }

    @Test func theOverloadWithoutHistoryPlansNoPaceWarning() {
        let current = window(used: 0.5)
        let previous = UsageSnapshot(accountID: account.id, fetchedAt: now.addingTimeInterval(-300),
                                     lastSuccessAt: now.addingTimeInterval(-300), status: .ok, source: .liveAPI,
                                     windows: [QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window",
                                                           usedFraction: 0.1, resetsAt: current.resetsAt, duration: 18_000)])
        let snapshot = UsageSnapshot(accountID: account.id, fetchedAt: now, lastSuccessAt: now, status: .ok,
                                     source: .liveAPI, windows: [current])
        let events = NotificationPlanner.events(account: account, previous: previous, current: snapshot,
                                                settings: AppSettings(), ledger: NotificationLedger(), now: now)
        #expect(paceEvents(events).isEmpty)
    }

    @Test func thePaceWarningNeedsNotificationsToBeOn() {
        var settings = AppSettings()
        settings.notificationsEnabled = false
        let events = paceEvents(planned(window(used: 0.5), history: history(used: 0.5, perHour: 0.3), settings: settings))
        #expect(events.isEmpty)
    }
}
