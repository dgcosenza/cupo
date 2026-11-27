import Foundation
import Testing
@testable import CupoCore

/// Notifications, history samples and the refresh schedule follow only the readings that count (E2.2). A window whose
/// reading is not current produces no threshold or pace notification and no history sample. A window that had a current
/// reading and then reset still gets its reset notification, even though it is outdated now.
@Suite struct NotificationAndHistoryReadingRuleTests {
    private let now = EngineFixtures.start
    private let account = EngineFixtures.account("Custom Agent", provider: .manual, id: EngineFixtures.claudeID)
    private let resetsAt = EngineFixtures.start.addingTimeInterval(7_200)

    /// The five-hour window of a hand-maintained agent, as the readings of the tests describe it.
    private func window(used: Double, reading: ReadingState = .current, resetsAt: Date? = nil) -> QuotaWindow {
        QuotaWindow(id: "five", kind: .fiveHour, title: "5-hour window", usedFraction: used, resetsAt: resetsAt,
                    duration: 18_000, reading: reading)
    }

    private func snapshot(_ windows: [QuotaWindow]) -> UsageSnapshot {
        UsageSnapshot(accountID: account.id, fetchedAt: now, lastSuccessAt: now, status: .ok, source: .manual, windows: windows)
    }

    /// The notification events of one refresh from `before` to `after`, with the default thresholds 80 and 95.
    private func events(before: [QuotaWindow], after: [QuotaWindow], history: [HistoryPoint]? = nil) -> [UsageNotificationEvent] {
        let previous = snapshot(before)
        let current = snapshot(after)
        if let history {
            return NotificationPlanner.events(account: account, previous: previous, current: current, settings: AppSettings(),
                                              ledger: NotificationLedger(), now: now, history: history)
        }
        return NotificationPlanner.events(account: account, previous: previous, current: current, settings: AppSettings(),
                                          ledger: NotificationLedger(), now: now)
    }

    private func isPace(_ event: UsageNotificationEvent) -> Bool {
        if case .paceWarning = event.kind { return true }
        return false
    }

    @Test func aThresholdIsAnnouncedForAWindowThatWasCurrentBeforeAndNow() {
        let reached = events(before: [window(used: 0.7, resetsAt: resetsAt)], after: [window(used: 0.85, resetsAt: resetsAt)])

        #expect(reached.map(\.kind) == [.thresholdCrossed(percentUsed: 80)])
    }

    @Test func aThresholdIsAnnouncedForAWindowWithNoEarlierCounterpart() {
        // The previous snapshot exists, but it has no window of this identifier: the window counts as below every threshold.
        let other = QuotaWindow(id: "other", kind: .weekly, title: "Weekly", usedFraction: 0.1, duration: 604_800)
        let reached = events(before: [other], after: [window(used: 0.85, resetsAt: resetsAt)])

        #expect(reached.map(\.kind) == [.thresholdCrossed(percentUsed: 80)])
    }

    @Test func aThresholdIsNotAnnouncedForAWindowWhoseEarlierReadingWasNotEntered() {
        // Its zero before the entry was a stand-in, so the value entered now is not a crossing of any threshold.
        let neverEntered = window(used: 0.2, reading: .missing, resetsAt: resetsAt)
        let entered = events(before: [neverEntered], after: [window(used: 0.95, resetsAt: resetsAt)])

        #expect(entered.isEmpty)
    }

    @Test func aThresholdIsNotAnnouncedForAWindowWhoseReadingIsNotCurrentNow() {
        let outdatedNow = window(used: 0.9, reading: .outdated)
        let planned = events(before: [window(used: 0.2, resetsAt: resetsAt)], after: [outdatedNow])

        #expect(!planned.contains { if case .thresholdCrossed = $0.kind { return true } else { return false } })
    }

    @Test func aResetIsAnnouncedWhenAWindowThatWasCurrentIsOutdatedAfterItsReset() {
        let reset = events(before: [window(used: 0.6, resetsAt: resetsAt)],
                           after: [window(used: 0.9, reading: .outdated)])

        #expect(reset.map(\.kind) == [.windowReset])
        #expect(reset.first?.windowID == "five")
    }

    @Test func aResetIsNotAnnouncedForAWindowThatWasNeverEntered() {
        let neverEntered = window(used: 0.9, reading: .missing, resetsAt: resetsAt)
        let next = events(before: [neverEntered], after: [window(used: 0.1, resetsAt: resetsAt.addingTimeInterval(18_000))])

        #expect(next.isEmpty)
    }

    @Test func aResetIsNotAnnouncedForAWindowThatWasLittleUsed() {
        let reset = events(before: [window(used: 0.3, resetsAt: resetsAt)],
                           after: [window(used: 0.0, reading: .outdated)])

        #expect(reset.isEmpty)
    }

    @Test func aPaceWarningIsAnnouncedForACurrentWindowAndNotForAnOutdatedOne() {
        // The same numbers as the pace planner's own scenario: at 0.5 with 0.3 an hour of usage the window runs out in 6 000 s.
        let paceReset = now.addingTimeInterval(9_000)
        let history = [HistoryPoint(windowID: "five", timestamp: now.addingTimeInterval(-1_800), usedFraction: 0.35,
                                    resetsAt: paceReset)]
        let before = [window(used: 0.1, resetsAt: paceReset)]

        let current = events(before: before, after: [window(used: 0.5, resetsAt: paceReset)], history: history)
        #expect(current.contains(where: isPace))

        let outdated = events(before: before, after: [window(used: 0.5, reading: .outdated)], history: history)
        #expect(!outdated.contains(where: isPace))
    }

    @Test func aWindowWithoutACurrentReadingGetsNoHistorySample() {
        let counting = QuotaWindow(id: "five", kind: .fiveHour, title: "5-hour window", usedFraction: 0.4,
                                   resetsAt: resetsAt, duration: 18_000)
        let missing = QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.9, duration: 604_800,
                                  reading: .missing)
        let outdated = QuotaWindow(id: "daily", kind: .daily, title: "Daily", usedFraction: 0.9, duration: 86_400,
                                   reading: .outdated)

        let recorded = HistoryRecorder.pointsToRecord(previous: [], windows: [counting, missing, outdated], now: now)

        #expect(recorded.map(\.windowID) == ["five"])
    }

    @Test func aWindowWithoutACurrentReadingDoesNotPullTheNextRefreshForward() {
        // An interval of five minutes; a window resetting in 200 s would pull the refresh to 220 s, but only if it counts.
        let soonReset = now.addingTimeInterval(200)
        let withCounting = RefreshPolicy.nextRefreshDate(
            lastAttempt: now, interval: 300, consecutiveFailures: 0, lastError: nil,
            windows: [window(used: 0.4, resetsAt: soonReset)], now: now)
        let withoutCounting = RefreshPolicy.nextRefreshDate(
            lastAttempt: now, interval: 300, consecutiveFailures: 0, lastError: nil,
            windows: [window(used: 0, reading: .missing, resetsAt: soonReset)], now: now)
        let noWindows = RefreshPolicy.nextRefreshDate(
            lastAttempt: now, interval: 300, consecutiveFailures: 0, lastError: nil, windows: [], now: now)

        #expect(withCounting == now.addingTimeInterval(200 + RefreshPolicy.resetGrace))
        #expect(withoutCounting == noWindows)
        #expect(withoutCounting == now.addingTimeInterval(300))
    }
}
