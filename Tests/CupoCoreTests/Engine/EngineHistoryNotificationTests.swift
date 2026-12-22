import Foundation
import Testing
@testable import CupoCore

@Suite struct EngineHistoryRecorderTests {
    let now = EngineFixtures.start
    let reset = EngineFixtures.start.addingTimeInterval(18_000)

    func point(_ windowID: String = "five_hour", at offset: TimeInterval, used: Double,
               resetsAt: Date? = nil) -> HistoryPoint {
        HistoryPoint(windowID: windowID, timestamp: now.addingTimeInterval(offset), usedFraction: used,
                     resetsAt: resetsAt)
    }

    @Test func aWindowWithoutHistoryGetsAPointForEveryEnabledWindow() {
        let windows = [
            EngineFixtures.window(used: 0.2, resetsAt: reset),
            EngineFixtures.window("weekly", kind: .weekly, used: 0.4, resetsAt: reset.addingTimeInterval(600_000)),
            EngineFixtures.window("gemini", used: 0.9, disabled: true),
        ]
        let points = HistoryRecorder.pointsToRecord(previous: [], windows: windows, now: now)
        #expect(points.map(\.windowID) == ["five_hour", "weekly"])
        #expect(points.map(\.timestamp) == [now, now])
        #expect(points.map(\.usedFraction) == [0.2, 0.4])
        #expect(points[0].resetsAt == reset)
    }

    @Test func anUnchangedWindowWithinThirtyMinutesRecordsNothing() {
        let previous = [point(at: -600, used: 0.2, resetsAt: reset)]
        let windows = [EngineFixtures.window(used: 0.2, resetsAt: reset)]
        #expect(HistoryRecorder.pointsToRecord(previous: previous, windows: windows, now: now).isEmpty)
    }

    @Test func aChangeSmallerThanOneThousandthRecordsNothing() {
        let previous = [point(at: -600, used: 0.2, resetsAt: reset)]
        let windows = [EngineFixtures.window(used: 0.2005, resetsAt: reset)]
        #expect(HistoryRecorder.pointsToRecord(previous: previous, windows: windows, now: now).isEmpty)
    }

    @Test func aUsageChangeOfAtLeastOneThousandthRecordsAPoint() {
        let previous = [point(at: -600, used: 0.2, resetsAt: reset)]
        let windows = [EngineFixtures.window(used: 0.202, resetsAt: reset)]
        let points = HistoryRecorder.pointsToRecord(previous: previous, windows: windows, now: now)
        #expect(points.count == 1)
        #expect(points.first?.usedFraction == 0.202)
    }

    @Test func aChangedResetTimeRecordsAPoint() {
        let previous = [point(at: -600, used: 0.2, resetsAt: reset)]
        let windows = [EngineFixtures.window(used: 0.2, resetsAt: reset.addingTimeInterval(3600))]
        #expect(HistoryRecorder.pointsToRecord(previous: previous, windows: windows, now: now).count == 1)
    }

    @Test func aFewSecondsOfResetJitterInTheSameMinuteRecordsNothing() {
        let previous = [point(at: -600, used: 0.2, resetsAt: reset)]
        let jittered = [EngineFixtures.window(used: 0.2, resetsAt: reset.addingTimeInterval(5))]
        #expect(HistoryRecorder.pointsToRecord(previous: previous, windows: jittered, now: now).isEmpty)
    }

    @Test func thirtyMinutesSinceTheLastPointRecordsAPoint() {
        let windows = [EngineFixtures.window(used: 0.2, resetsAt: reset)]
        let justBefore = [point(at: -1799, used: 0.2, resetsAt: reset)]
        let exactly = [point(at: -1800, used: 0.2, resetsAt: reset)]
        #expect(HistoryRecorder.pointsToRecord(previous: justBefore, windows: windows, now: now).isEmpty)
        #expect(HistoryRecorder.pointsToRecord(previous: exactly, windows: windows, now: now).count == 1)
    }

    @Test func theLatestPointOfAWindowIsTheOneCompared() {
        let previous = [
            point(at: -7200, used: 0.1, resetsAt: reset),
            point(at: -600, used: 0.2, resetsAt: reset),
        ]
        let windows = [EngineFixtures.window(used: 0.2, resetsAt: reset)]
        #expect(HistoryRecorder.pointsToRecord(previous: previous, windows: windows, now: now).isEmpty)
    }

    @Test func aWindowIdAppearingTwiceInOneReadingIsRecordedOnce() {
        let window = EngineFixtures.window(used: 0.3, resetsAt: reset)
        let points = HistoryRecorder.pointsToRecord(previous: [], windows: [window, window], now: now)
        #expect(points.count == 1)
    }

    @Test func aChangeOfExactlyOneThousandthRecordsAPoint() {
        let previous = [point(at: -600, used: 0.010, resetsAt: reset)]
        let windows = [EngineFixtures.window(used: 0.011, resetsAt: reset)]
        let points = HistoryRecorder.pointsToRecord(previous: previous, windows: windows, now: now)
        #expect(points.map(\.usedFraction) == [0.011])
    }

    @Test func aChangeJustUnderOneThousandthRecordsNothing() {
        let previous = [point(at: -600, used: 0.2, resetsAt: reset)]
        let windows = [EngineFixtures.window(used: 0.2009, resetsAt: reset)]
        #expect(HistoryRecorder.pointsToRecord(previous: previous, windows: windows, now: now).isEmpty)
    }

    @Test func aWindowThatWasNeverEnteredRecordsNoPoint() {
        // Its zero is a stand-in, not a reading, so it must not become a sample.
        var window = EngineFixtures.window(used: 0, resetsAt: reset)
        window.note = WindowNotes.notEntered
        window.reading = .missing
        #expect(HistoryRecorder.pointsToRecord(previous: [], windows: [window], now: now).isEmpty)
    }

    @Test func aWindowEnteredAfterANotEnteredReadingHasNoZeroPointBeforeTheEntry() {
        // A stand-in zero left in the history would be compared with the first entered value and read as a fast climb,
        // which the pace warning would then announce.
        var unentered = EngineFixtures.window(used: 0, resetsAt: reset)
        unentered.note = WindowNotes.notEntered
        unentered.reading = .missing
        let before = HistoryRecorder.pointsToRecord(previous: [], windows: [unentered], now: now)
        let entered = EngineFixtures.window(used: 0.4, resetsAt: reset)
        let after = HistoryRecorder.pointsToRecord(previous: before, windows: [entered], now: now.addingTimeInterval(1200))
        #expect(before.isEmpty)
        #expect(after.map(\.usedFraction) == [0.4])
    }

    @Test func anUnchangedCachedReadingAtItsOwnTimestampIsNotRepeated() {
        let cachedAt = now.addingTimeInterval(-3_600)
        let first = HistoryRecorder.pointsToRecord(
            previous: [],
            windows: [EngineFixtures.window(used: 0.503, resetsAt: reset)],
            now: cachedAt
        )
        #expect(first.count == 1)
        #expect(first[0].timestamp == cachedAt)

        // Subsequent polls while the cache timestamp has not advanced must record nothing.
        let repeatSameTime = HistoryRecorder.pointsToRecord(
            previous: first,
            windows: [EngineFixtures.window(used: 0.503, resetsAt: reset)],
            now: cachedAt
        )
        #expect(repeatSameTime.isEmpty)

        // An older cache timestamp after a newer point must also be skipped.
        let older = HistoryRecorder.pointsToRecord(
            previous: first,
            windows: [EngineFixtures.window(used: 0.9, resetsAt: reset)],
            now: cachedAt.addingTimeInterval(-600)
        )
        #expect(older.isEmpty)
    }

    @Test @MainActor func cachedReadingHistoryTimestampUsesDataAsOfClampedToFetchTime() {
        let fetchedAt = now
        let pastCache = now.addingTimeInterval(-1_800)
        let cachedReading = ProviderReading(windows: [], source: .localCache, dataAsOf: pastCache)
        #expect(AppModel.historyTimestamp(for: cachedReading, fetchedAt: fetchedAt) == pastCache)

        let futureCache = ProviderReading(windows: [], source: .localCache, dataAsOf: now.addingTimeInterval(600))
        #expect(AppModel.historyTimestamp(for: futureCache, fetchedAt: fetchedAt) == fetchedAt)

        let liveReading = ProviderReading(windows: [], source: .liveAPI, dataAsOf: nil)
        #expect(AppModel.historyTimestamp(for: liveReading, fetchedAt: fetchedAt) == fetchedAt)
    }
}

@Suite struct EngineNotificationPlannerTests {
    let account = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
    let now = EngineFixtures.start.addingTimeInterval(3600)
    let periodOne = EngineFixtures.start.addingTimeInterval(5 * 3600)
    let periodTwo = EngineFixtures.start.addingTimeInterval(10 * 3600)
    let defaults = AppSettings()

    func snapshot(_ used: Double, resetsAt: Date?, status: SnapshotStatus = .ok,
                  disabled: Bool = false) -> UsageSnapshot {
        EngineFixtures.snapshot(account.id, windows: [
            EngineFixtures.window(used: used, resetsAt: resetsAt, disabled: disabled),
        ], status: status)
    }

    func plan(previous: UsageSnapshot?, current: UsageSnapshot, settings: AppSettings? = nil,
              ledger: NotificationLedger = NotificationLedger()) -> [UsageNotificationEvent] {
        NotificationPlanner.events(account: account, previous: previous, current: current,
                                   settings: settings ?? defaults, ledger: ledger, now: now)
    }

    func thresholdID(_ percent: Int, _ resetsAt: Date) -> String {
        "threshold|\(account.id.uuidString)|five_hour|\(percent)|\(EngineFixtures.periodKey(resetsAt))"
    }

    @Test func aFirstLaunchPlansNothing() {
        let current = snapshot(0.9, resetsAt: periodOne)
        #expect(plan(previous: nil, current: current).isEmpty)
    }

    @Test func aPreviousSnapshotWithoutWindowsPlansNothing() {
        let previous = EngineFixtures.snapshot(account.id, windows: [])
        #expect(plan(previous: previous, current: snapshot(0.9, resetsAt: periodOne)).isEmpty)
    }

    @Test func turnedOffNotificationsPlanNothing() {
        var settings = defaults
        settings.notificationsEnabled = false
        let previous = snapshot(0.5, resetsAt: periodOne)
        #expect(plan(previous: previous, current: snapshot(0.9, resetsAt: periodOne), settings: settings).isEmpty)
    }

    @Test func aFailedRefreshPlansNothing() {
        let previous = snapshot(0.5, resetsAt: periodOne)
        let current = snapshot(0.9, resetsAt: periodOne, status: .failed("The request timed out."))
        #expect(plan(previous: previous, current: current).isEmpty)
    }

    @Test func crossingAThresholdPlansOneEvent() throws {
        let events = plan(previous: snapshot(0.70, resetsAt: periodOne), current: snapshot(0.85, resetsAt: periodOne))
        let event = try #require(events.first)
        #expect(events.count == 1)
        #expect(event.kind == .thresholdCrossed(percentUsed: 80))
        #expect(event.id == thresholdID(80, periodOne))
        #expect(event.accountName == "Codex")
        #expect(event.usedFraction == 0.85)
    }

    @Test func aJumpPastSeveralThresholdsPlansOnlyTheHighest() {
        let events = plan(previous: snapshot(0.50, resetsAt: periodOne), current: snapshot(0.96, resetsAt: periodOne))
        #expect(events.count == 1)
        #expect(events.first?.kind == .thresholdCrossed(percentUsed: 95))
    }

    @Test func aThresholdIsNotRepeatedWithinItsPeriod() {
        let events = plan(previous: snapshot(0.85, resetsAt: periodOne), current: snapshot(0.87, resetsAt: periodOne))
        #expect(events.isEmpty)
    }

    @Test func aNewPeriodAnnouncesTheThresholdAgain() {
        let events = plan(previous: snapshot(0.85, resetsAt: periodOne), current: snapshot(0.85, resetsAt: periodTwo))
        #expect(events.count == 1)
        #expect(events.first?.id == thresholdID(80, periodTwo))
    }

    @Test func eventsAlreadyInTheLedgerAreDropped() {
        let ledger = NotificationLedger(delivered: [thresholdID(80, periodOne): now])
        let events = plan(previous: snapshot(0.70, resetsAt: periodOne), current: snapshot(0.85, resetsAt: periodOne),
                          ledger: ledger)
        #expect(events.isEmpty)
    }

    @Test func aFreshPeriodAfterHeavyUsePlansAWindowReset() throws {
        let events = plan(previous: snapshot(0.80, resetsAt: periodOne), current: snapshot(0.10, resetsAt: periodTwo))
        let event = try #require(events.first)
        #expect(events.count == 1)
        #expect(event.kind == .windowReset)
        #expect(event.id == "reset|\(account.id.uuidString)|five_hour|\(EngineFixtures.periodKey(periodOne))")
        #expect(event.usedFraction == 0.10)
        #expect(event.resetsAt == periodTwo)
    }

    @Test func aResetNeedsAWindowThatWasHalfUsed() {
        let events = plan(previous: snapshot(0.40, resetsAt: periodOne), current: snapshot(0.10, resetsAt: periodTwo))
        #expect(events.isEmpty)
    }

    @Test func aResetCanBeTurnedOff() {
        var settings = defaults
        settings.notifyOnReset = false
        let events = plan(previous: snapshot(0.80, resetsAt: periodOne), current: snapshot(0.10, resetsAt: periodTwo),
                          settings: settings)
        #expect(events.isEmpty)
    }

    @Test func noResetIsPlannedWhenUsageDidNotFall() {
        let events = plan(previous: snapshot(0.60, resetsAt: periodOne), current: snapshot(0.70, resetsAt: periodTwo))
        #expect(events.isEmpty)
    }

    @Test func disabledWindowsAreIgnored() {
        let previous = snapshot(0.50, resetsAt: periodOne)
        let current = snapshot(0.99, resetsAt: periodOne, disabled: true)
        #expect(plan(previous: previous, current: current).isEmpty)
    }

    @Test func recordingMarksEventsAndPrunesEntriesOlderThanFortyFiveDays() {
        let event = UsageNotificationEvent(kind: .windowReset, accountID: account.id, accountName: "Codex",
                                           windowID: "five_hour", windowTitle: "5-hour window",
                                           usedFraction: 0.1, id: "fresh")
        let ledger = NotificationLedger(delivered: [
            "old": now.addingTimeInterval(-46 * 24 * 3600),
            "recent": now.addingTimeInterval(-44 * 24 * 3600),
        ])
        let updated = NotificationPlanner.recording([event], in: ledger, now: now)
        #expect(updated.delivered["fresh"] == now)
        #expect(updated.delivered["old"] == nil)
        #expect(updated.delivered["recent"] == now.addingTimeInterval(-44 * 24 * 3600))
    }

    @Test func recordingKeepsTheOriginalDeliveryTimeOfAnEvent() {
        let first = now.addingTimeInterval(-600)
        let event = UsageNotificationEvent(kind: .windowReset, accountID: account.id, accountName: "Codex",
                                           windowID: "five_hour", windowTitle: "5-hour window",
                                           usedFraction: 0.1, id: "same")
        let ledger = NotificationLedger(delivered: ["same": first])
        #expect(NotificationPlanner.recording([event], in: ledger, now: now).delivered["same"] == first)
    }

    @Test func aUsageExactlyAtADefaultThresholdCrossesIt() {
        let events = plan(previous: snapshot(0.70, resetsAt: periodOne), current: snapshot(0.80, resetsAt: periodOne))
        #expect(events.map(\.kind) == [.thresholdCrossed(percentUsed: 80)])
    }

    @Test func aUsageExactlyAtAnyThresholdCrossesIt() {
        var settings = defaults
        settings.warningThresholds = [57]
        let events = plan(previous: snapshot(0.40, resetsAt: periodOne), current: snapshot(0.57, resetsAt: periodOne),
                          settings: settings)
        #expect(events.map(\.kind) == [.thresholdCrossed(percentUsed: 57)])
    }

    @Test func aPreviousUsageExactlyAtAThresholdCountsAsAlreadyAnnounced() {
        let events = plan(previous: snapshot(0.80, resetsAt: periodOne), current: snapshot(0.85, resetsAt: periodOne))
        #expect(events.isEmpty)
    }

    @Test func aResetTimeTwoMinutesLaterIsTheSamePeriod() {
        let drifted = periodOne.addingTimeInterval(120)
        let events = plan(previous: snapshot(0.85, resetsAt: periodOne), current: snapshot(0.85, resetsAt: drifted))
        #expect(events.isEmpty)
    }

    @Test func aResetTimeMoreThanTwoMinutesLaterIsANewPeriod() {
        let moved = periodOne.addingTimeInterval(121)
        let events = plan(previous: snapshot(0.85, resetsAt: periodOne), current: snapshot(0.85, resetsAt: moved))
        #expect(events.map(\.id) == [thresholdID(80, moved)])
    }

    @Test func aWindowExactlyHalfUsedCountsForAReset() {
        let events = plan(previous: snapshot(0.50, resetsAt: periodOne), current: snapshot(0.10, resetsAt: periodTwo))
        #expect(events.map(\.kind) == [.windowReset])
    }

    @Test func aWindowNewToTheSnapshotNotifiesOnceAtOrAboveAThreshold() {
        let weekly = EngineFixtures.window("weekly", kind: .weekly, used: 0.1, resetsAt: periodTwo)
        let previous = EngineFixtures.snapshot(account.id, windows: [weekly])
        let current = EngineFixtures.snapshot(account.id, windows: [
            weekly,
            EngineFixtures.window(used: 0.85, resetsAt: periodOne),
        ])
        let events = plan(previous: previous, current: current)
        #expect(events.map(\.kind) == [.thresholdCrossed(percentUsed: 80)])
        #expect(events.first?.windowID == "five_hour")
    }
}
