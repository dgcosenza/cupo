import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The reset schedule, the usage rule, the notes and the reading of hand-maintained windows, checked against
/// hand-computed instants.
///
/// The reference instant is `TestEnvironment.referenceNow` (1 791 734 000, 2026-10-11T15:53:20Z). Every period
/// is a whole number of seconds, so each expected instant is exact.
@Suite struct ManualUsageMapperTests {
    private let now = TestEnvironment.referenceNow
    /// Five hours: the period of the standard 5-hour window.
    private let fiveHours: TimeInterval = 18_000

    /// A manual window with the given schedule and usage. Its identity is random, so tests read it with `id(of:)`.
    private func manual(
        anchor: Date,
        period: TimeInterval = 18_000,
        kind: WindowKind = .fiveHour,
        title: String = "Team quota",
        usedPercent: Double = 0,
        usedUpdatedAt: Date
    ) -> ManualWindow {
        ManualWindow(title: title, kind: kind, periodSeconds: period, anchor: anchor,
                     usedPercent: usedPercent, usedUpdatedAt: usedUpdatedAt)
    }

    private func mapped(_ window: ManualWindow) -> QuotaWindow {
        ManualUsageMapper.window(for: window, now: now)
    }

    private func id(of window: ManualWindow) -> String {
        "manual:\(window.id.uuidString)"
    }

    /// Runs `operation` and returns the error it throws, or `nil` when it returns normally.
    private func thrownError<T>(_ operation: () throws -> T) -> (any Error)? {
        do {
            _ = try operation()
            return nil
        } catch {
            return error
        }
    }

    // MARK: Next reset

    @Test func anchorInThePastGivesTheNextResetAfterNow() {
        // The anchor is 2.25 periods before now. The resets fall at now − 4 500 and now + 13 500.
        let window = manual(anchor: now.addingTimeInterval(-40_500), usedUpdatedAt: now)
        #expect(mapped(window).resetsAt == now.addingTimeInterval(13_500))
    }

    @Test func anchorInTheFutureIsItselfTheNextReset() {
        let anchor = now.addingTimeInterval(3_600)
        let window = manual(anchor: anchor, usedUpdatedAt: now)
        #expect(mapped(window).resetsAt == anchor)
    }

    @Test func anchorSeveralPeriodsAheadStepsBackToTheFirstResetAfterNow() {
        // 3.5 periods ahead. The resets fall at now + 9 000 (anchor − 3 periods) and now − 9 000 (anchor − 4).
        let window = manual(anchor: now.addingTimeInterval(63_000), usedUpdatedAt: now)
        #expect(mapped(window).resetsAt == now.addingTimeInterval(9_000))
    }

    @Test func anchorSeveralPeriodsBehindStepsForwardToTheNextReset() {
        // 4.5 periods behind. The resets fall at now − 9 000 (anchor + 4 periods) and now + 9 000 (anchor + 5).
        let window = manual(anchor: now.addingTimeInterval(-81_000), usedUpdatedAt: now)
        #expect(mapped(window).resetsAt == now.addingTimeInterval(9_000))
    }

    @Test func nowExactlyOnAResetGivesOneFullPeriodLater() {
        // Two periods after the anchor, now is a reset instant. The next reset is one full period later.
        let window = manual(anchor: now.addingTimeInterval(-36_000), usedUpdatedAt: now)
        #expect(mapped(window).resetsAt == now.addingTimeInterval(18_000))
    }

    @Test func nowExactlyOnTheAnchorGivesOneFullPeriodLater() {
        let window = manual(anchor: now, usedUpdatedAt: now)
        #expect(mapped(window).resetsAt == now.addingTimeInterval(18_000))
    }

    @Test func anchorFarInThePastDoesNotOverflow() {
        // From the Unix epoch, the 99 541st reset falls 4 000 s after now.
        let window = manual(anchor: Date(timeIntervalSince1970: 0), usedUpdatedAt: now)
        #expect(mapped(window).resetsAt == now.addingTimeInterval(4_000))
    }

    @Test func anchorFarInTheFutureDoesNotOverflow() {
        // The anchor is in 2096. The reset 122 681 periods before it falls 8 000 s after now.
        let window = manual(anchor: Date(timeIntervalSince1970: 4_000_000_000), usedUpdatedAt: now)
        #expect(mapped(window).resetsAt == now.addingTimeInterval(8_000))
    }

    @Test func nextResetIsAlwaysStrictlyAfterNowAndWithinOnePeriod() {
        // Offsets that are not multiples of the period, so the anchor lands at every phase of the schedule.
        var outsideOnePeriod: [Double] = []
        var offPhase: [Double] = []
        for offset in stride(from: -250_000.0, through: 250_000.0, by: 7_919.0) {
            let anchor = now.addingTimeInterval(offset)
            guard let reset = mapped(manual(anchor: anchor, usedUpdatedAt: now)).resetsAt else {
                outsideOnePeriod.append(offset)
                continue
            }
            let gap = reset.timeIntervalSince(now)
            if !(gap > 0 && gap <= fiveHours) {
                outsideOnePeriod.append(offset)
            }
            // Every reset lies on the schedule of the anchor: a whole number of periods away.
            let steps = reset.timeIntervalSince(anchor) / fiveHours
            if steps != steps.rounded() {
                offPhase.append(offset)
            }
        }
        #expect(outsideOnePeriod.isEmpty)
        #expect(offPhase.isEmpty)
    }

    // MARK: Usage in the current period

    @Test func usageEnteredInTheCurrentPeriodCounts() {
        // The anchor is 1 000 s before now, so this period began at now − 1 000 and resets at now + 17 000.
        let window = manual(anchor: now.addingTimeInterval(-1_000), usedPercent: 37.5,
                            usedUpdatedAt: now.addingTimeInterval(-500))
        #expect(mapped(window) == QuotaWindow(
            id: id(of: window),
            kind: .fiveHour,
            title: "Team quota",
            usedFraction: 0.375,
            resetsAt: now.addingTimeInterval(17_000),
            duration: fiveHours
        ))
    }

    @Test func usageEnteredExactlyAtThePeriodStartCounts() {
        let window = manual(anchor: now.addingTimeInterval(-1_000), usedPercent: 37.5,
                            usedUpdatedAt: now.addingTimeInterval(-1_000))
        #expect(mapped(window).usedFraction == 0.375)
    }

    @Test func usageEnteredOneSecondBeforeThePeriodStartDoesNotCount() {
        let window = manual(anchor: now.addingTimeInterval(-1_000), usedPercent: 37.5,
                            usedUpdatedAt: now.addingTimeInterval(-1_001))
        #expect(mapped(window).usedFraction == 0)
    }

    @Test func usageEnteredInAnEarlierPeriodDoesNotCount() {
        let window = manual(anchor: now.addingTimeInterval(-1_000), usedPercent: 90,
                            usedUpdatedAt: now.addingTimeInterval(-20_000))
        #expect(mapped(window).usedFraction == 0)
    }

    @Test func nowOnAResetStartsANewPeriodSoUsageEnteredNowCounts() {
        // Now is a reset instant, so the new period starts at now and usage entered at now belongs to it.
        let window = manual(anchor: now.addingTimeInterval(-36_000), usedPercent: 80, usedUpdatedAt: now)
        #expect(mapped(window).usedFraction == 0.8)
    }

    @Test func usageEnteredOneSecondBeforeAResetBelongsToTheEndedPeriod() {
        let window = manual(anchor: now.addingTimeInterval(-36_000), usedPercent: 80,
                            usedUpdatedAt: now.addingTimeInterval(-1))
        #expect(mapped(window).usedFraction == 0)
    }

    // MARK: Notes

    @Test func aWindowWhoseUsageWasNeverEnteredCarriesTheNotEnteredNote() {
        let window = manual(anchor: now.addingTimeInterval(-1_000), usedPercent: 40,
                            usedUpdatedAt: ManualWindow.neverEntered)
        let result = mapped(window)
        #expect(result.note == "Not entered yet")
        #expect(result.usedFraction == 0)
        #expect(result.resetsAt == now.addingTimeInterval(17_000))
    }

    @Test func aWindowWithEnteredUsageCarriesNoNote() {
        let window = manual(anchor: now.addingTimeInterval(-1_000), usedPercent: 40,
                            usedUpdatedAt: now.addingTimeInterval(-500))
        #expect(mapped(window).note == nil)
    }

    @Test func usageFromAnEarlierPeriodIsOutdatedAndItsNoteSaysSo() {
        // It was entered, so it is not "never entered"; its usage belongs to a period that has ended, so it reads as outdated.
        let window = manual(anchor: now.addingTimeInterval(-1_000), usedPercent: 40,
                            usedUpdatedAt: now.addingTimeInterval(-20_000))
        #expect(mapped(window).reading == .outdated)
        #expect(mapped(window).note == "Not updated since the last reset")
    }

    // MARK: The reading

    @Test func readingCarriesTheWindowsInOrderAndTheLatestEntryTimeAsItsDataDate() throws {
        let older = manual(anchor: now.addingTimeInterval(-1_000), title: "Older",
                           usedUpdatedAt: now.addingTimeInterval(-900))
        let never = manual(anchor: now.addingTimeInterval(-1_000), title: "Never",
                           usedUpdatedAt: ManualWindow.neverEntered)
        let newer = manual(anchor: now.addingTimeInterval(-1_000), title: "Newer",
                           usedUpdatedAt: now.addingTimeInterval(-300))
        let account = AgentAccount(name: "Custom", provider: .manual, manualWindows: [older, never, newer])

        let reading = try ManualUsageMapper.reading(for: account, now: now)

        #expect(reading.windows.map(\.title) == ["Older", "Never", "Newer"])
        #expect(reading.dataAsOf == now.addingTimeInterval(-300))
        #expect(reading.source == .manual)
    }

    @Test func readingWithNothingEnteredHasNoDataDate() throws {
        let never = manual(anchor: now.addingTimeInterval(-1_000), usedUpdatedAt: ManualWindow.neverEntered)
        let account = AgentAccount(name: "Custom", provider: .manual, manualWindows: [never])
        let reading = try ManualUsageMapper.reading(for: account, now: now)
        #expect(reading.dataAsOf == nil)
        #expect(reading.windows.first?.note == "Not entered yet")
    }

    @Test func anAccountWithoutWindowsHasNoReading() throws {
        let account = AgentAccount(name: "Empty", provider: .manual)
        let error = thrownError { try ManualUsageMapper.reading(for: account, now: now) }
        let providerError = try #require(error as? ProviderError)
        #expect(providerError == .unavailable("Add at least one window to this agent."))
    }

    // MARK: Several windows, titles and identity

    @Test func severalWindowsKeepTheirOrderKindsAndDurations() throws {
        let session = manual(anchor: now.addingTimeInterval(-1_000), kind: .fiveHour, title: "Session",
                             usedPercent: 10, usedUpdatedAt: now.addingTimeInterval(-500))
        let week = manual(anchor: now.addingTimeInterval(172_800), period: 604_800, kind: .weekly, title: "Week",
                          usedPercent: 50, usedUpdatedAt: now.addingTimeInterval(-500_000))
        let hourly = manual(anchor: now.addingTimeInterval(-1_800), period: 3_600, kind: .custom, title: "Hourly",
                            usedPercent: 100, usedUpdatedAt: now.addingTimeInterval(-100))
        let account = AgentAccount(name: "Custom", provider: .manual, manualWindows: [session, week, hourly])

        let windows = try ManualUsageMapper.reading(for: account, now: now).windows

        #expect(windows == [
            QuotaWindow(id: id(of: session), kind: .fiveHour, title: "Session", usedFraction: 0.1,
                        resetsAt: now.addingTimeInterval(17_000), duration: 18_000),
            // The 50% entered before the current week began belongs to an earlier period, so the week is outdated.
            QuotaWindow(id: id(of: week), kind: .weekly, title: "Week", usedFraction: 0,
                        resetsAt: now.addingTimeInterval(172_800), duration: 604_800,
                        note: "Not updated since the last reset", reading: .outdated),
            QuotaWindow(id: id(of: hourly), kind: .custom, title: "Hourly", usedFraction: 1,
                        resetsAt: now.addingTimeInterval(1_800), duration: 3_600),
        ])
    }

    @Test func idIsTheWindowUUIDPrefixedWithManual() {
        let window = manual(anchor: now, usedUpdatedAt: now)
        #expect(mapped(window).id == "manual:\(window.id.uuidString)")
    }

    @Test func emptyTitleBecomesWindow() {
        #expect(mapped(manual(anchor: now, title: "", usedUpdatedAt: now)).title == "Window")
    }

    @Test func whiteSpaceOnlyTitleBecomesWindow() {
        #expect(mapped(manual(anchor: now, title: " \t\n ", usedUpdatedAt: now)).title == "Window")
    }

    @Test func titleLosesOnlyItsSurroundingWhiteSpace() {
        #expect(mapped(manual(anchor: now, title: "  Team quota  ", usedUpdatedAt: now)).title == "Team quota")
    }

    // MARK: Values changed in memory after creation

    @Test func periodChangedInMemoryBelowAMinuteIsReadAsAMinute() {
        // Anchor 30 s before now, period 60 s: the next reset is 30 s after now.
        var window = manual(anchor: now.addingTimeInterval(-30), usedUpdatedAt: now)
        window.periodSeconds = 0
        let result = mapped(window)
        #expect(result.duration == 60)
        #expect(result.resetsAt == now.addingTimeInterval(30))
    }

    @Test func usedFractionIsClampedToTheUnitInterval() {
        var high = manual(anchor: now.addingTimeInterval(-1_000), usedUpdatedAt: now)
        high.usedPercent = 250
        var low = manual(anchor: now.addingTimeInterval(-1_000), usedUpdatedAt: now)
        low.usedPercent = -40
        var missing = manual(anchor: now.addingTimeInterval(-1_000), usedUpdatedAt: now)
        missing.usedPercent = .nan
        #expect(mapped(high).usedFraction == 1)
        #expect(mapped(low).usedFraction == 0)
        #expect(mapped(missing).usedFraction == 0)
    }

    // MARK: Extreme and unusual values

    @Test func veryLongPeriodKeepsTheScheduleAndTheCurrentPeriodStart() {
        // A period of 1e12 s, about 31 700 years. The anchor is 1 000 s before now, so the current period began at
        // the anchor, and usage entered 500 s before now belongs to it.
        let window = manual(anchor: now.addingTimeInterval(-1_000), period: 1e12, usedPercent: 25,
                            usedUpdatedAt: now.addingTimeInterval(-500))
        let result = mapped(window)
        #expect(result.resetsAt == now.addingTimeInterval(1e12 - 1_000))
        #expect(result.duration == 1e12)
        #expect(result.usedFraction == 0.25)
    }

    @Test func subSecondResetInstantsStillGiveOneFullPeriodLaterWhenNowIsOnOneOfThem() {
        // The reset instants carry a fraction of a second, and now is exactly one of them.
        let onReset = now.addingTimeInterval(0.375)
        let window = manual(anchor: onReset.addingTimeInterval(-36_000), usedUpdatedAt: now)
        let result = ManualUsageMapper.window(for: window, now: onReset)
        #expect(result.resetsAt == onReset.addingTimeInterval(18_000))
    }

    @Test func nonFiniteAnchorGivesAnUnknownResetAndNoUsage() {
        // Such an anchor has no schedule, so the reset is unknown and usage cannot be placed in a period.
        let anchors = [
            Date(timeIntervalSinceReferenceDate: .nan),
            Date(timeIntervalSinceReferenceDate: .infinity),
            Date(timeIntervalSinceReferenceDate: -.infinity),
        ]
        for anchor in anchors {
            let result = mapped(manual(anchor: anchor, usedPercent: 50, usedUpdatedAt: now))
            #expect(result.resetsAt == nil)
            #expect(result.usedFraction == 0)
            #expect(result.duration == fiveHours)
        }
    }

    @Test func usageStampedWithANotANumberTimeDoesNotCount() {
        // A time that is not a number lies in no period, so its usage is not reported as current.
        let window = manual(anchor: now.addingTimeInterval(-1_000), usedPercent: 50,
                            usedUpdatedAt: Date(timeIntervalSinceReferenceDate: .nan))
        #expect(mapped(window).usedFraction == 0)
        #expect(mapped(window).resetsAt == now.addingTimeInterval(17_000))
    }

    // MARK: The reading state (P10.1)

    @Test func aWindowWhoseUsageWasNeverEnteredIsMissingAndShowsNoPercentage() {
        let result = mapped(manual(anchor: now.addingTimeInterval(-1_000), usedPercent: 40,
                                   usedUpdatedAt: ManualWindow.neverEntered))
        #expect(result.reading == .missing)
        #expect(result.usedFraction == 0)
        #expect(result.note == "Not entered yet")
        #expect(result.resetsAt == now.addingTimeInterval(17_000))
        #expect(result.duration == fiveHours)
    }

    @Test func usageEnteredInTheCurrentPeriodIsCurrentAndCarriesNoNote() {
        let result = mapped(manual(anchor: now.addingTimeInterval(-1_000), usedPercent: 40,
                                   usedUpdatedAt: now.addingTimeInterval(-500)))
        #expect(result.reading == .current)
        #expect(result.usedFraction == 0.4)
        #expect(result.note == nil)
    }

    @Test func usageFromAnEarlierPeriodIsOutdatedWithNoPercentageButItsNextReset() {
        let result = mapped(manual(anchor: now.addingTimeInterval(-1_000), usedPercent: 90,
                                   usedUpdatedAt: now.addingTimeInterval(-20_000)))
        #expect(result.reading == .outdated)
        #expect(result.usedFraction == 0)
        #expect(result.note == "Not updated since the last reset")
        #expect(result.resetsAt == now.addingTimeInterval(17_000))
        #expect(result.duration == fiveHours)
    }

    @Test func aWindowWithoutAScheduleIsNeverCurrentAndHasNoReset() {
        // Without a finite anchor the entered usage cannot be placed in a period, so it is not reported as current.
        let anchor = Date(timeIntervalSinceReferenceDate: .nan)
        let never = mapped(manual(anchor: anchor, usedPercent: 50, usedUpdatedAt: ManualWindow.neverEntered))
        #expect(never.reading == .missing)
        #expect(never.note == "Not entered yet")
        let entered = mapped(manual(anchor: anchor, usedPercent: 50, usedUpdatedAt: now))
        #expect(entered.reading == .outdated)
        #expect(entered.usedFraction == 0)
        #expect(entered.resetsAt == nil)
        #expect(entered.note == "Not updated since the last reset")
    }

    @Test func theNoteOfEachReadingStateSaysWhyTheWindowHasNoFigure() {
        #expect(ManualUsageMapper.note(for: .current) == nil)
        #expect(ManualUsageMapper.note(for: .missing) == "Not entered yet")
        #expect(ManualUsageMapper.note(for: .outdated) == "Not updated since the last reset")
    }

    @Test func aReadingKeepsTheEnteredTimeOfAnOutdatedEntryAsItsDataDate() throws {
        // The data date describes the last entry even when that entry is outdated, so the user can see when it was made.
        let stale = manual(anchor: now.addingTimeInterval(-1_000), usedPercent: 90,
                           usedUpdatedAt: now.addingTimeInterval(-20_000))
        let account = AgentAccount(name: "Custom", provider: .manual, manualWindows: [stale])
        let reading = try ManualUsageMapper.reading(for: account, now: now)
        #expect(reading.windows.first?.reading == .outdated)
        #expect(reading.dataAsOf == now.addingTimeInterval(-20_000))
    }
}
