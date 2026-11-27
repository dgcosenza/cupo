import Foundation
import Testing
@testable import CupoCore

/// A threshold is reached even when the provider’s `1 - remaining` lands a few billionths short of it (F9).
@Suite struct NotificationPlannerToleranceTests {
    private let account = EngineFixtures.account("Gemini CLI", provider: .geminiCLI, id: EngineFixtures.codexID)
    private let resetsAt = EngineFixtures.start.addingTimeInterval(7_200)

    private func snapshot(used: Double) -> UsageSnapshot {
        let window = QuotaWindow(id: "model:gemini-2.5-pro", kind: .custom, title: "Gemini 2.5 Pro",
                                 usedFraction: used, resetsAt: resetsAt)
        return UsageSnapshot(accountID: account.id, fetchedAt: EngineFixtures.start, lastSuccessAt: EngineFixtures.start,
                             status: .ok, source: .liveAPI, windows: [window])
    }

    private func events(from before: Double, to after: Double, thresholds: [Int]) -> [UsageNotificationEvent] {
        var settings = AppSettings()
        settings.warningThresholds = thresholds
        return NotificationPlanner.events(account: account, previous: snapshot(used: before), current: snapshot(used: after),
                                          settings: settings, ledger: NotificationLedger(), now: EngineFixtures.start)
    }

    @Test func aRemainingFractionThatRoundsJustShortOfTheLevelReachesIt() {
        // 1 - 0.33 is 0.6699999999999999 in binary floating point, which is 67% used.
        let reached = events(from: 0.60, to: 1 - 0.33, thresholds: [67])

        #expect(reached.map(\.kind) == [.thresholdCrossed(percentUsed: 67)])
    }

    @Test func theSameLevelIsNotAnnouncedAgainWhenThePreviousReadingWasAlreadyAtIt() {
        let again = events(from: 1 - 0.33, to: 1 - 0.33, thresholds: [67])

        #expect(again.isEmpty)
    }

    @Test func otherLevelsThatRoundTheSameWayAreReachedToo() {
        #expect(events(from: 0.60, to: 1 - 0.32, thresholds: [68]).map(\.kind) == [.thresholdCrossed(percentUsed: 68)])
        #expect(events(from: 0.80, to: 1 - 0.07, thresholds: [93]).map(\.kind) == [.thresholdCrossed(percentUsed: 93)])
    }

    @Test func aLevelJustBelowTheThresholdIsStillNotReached() {
        let below = events(from: 0.60, to: 0.6699, thresholds: [67])

        #expect(below.isEmpty)
    }
}
