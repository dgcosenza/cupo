import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Hand-maintained windows that follow the calendar month, and windows whose schedule is only a placeholder (P11.3, P11.5).
///
/// Every expected instant is written as a UTC calendar date, and every duration is the length of the period it names,
/// so each expectation can be checked by hand against the calendar.
@Suite struct ManualWindowScheduleTests {
    private let day: TimeInterval = 86_400

    /// A UTC instant on the given calendar date and hour.
    private func utc(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? Date.distantPast
    }

    /// A window that follows the calendar month, anchored on `anchor`, with a nominal length of 30 days.
    private func monthly(anchor: Date, usedPercent: Double = 0, usedUpdatedAt: Date = ManualWindow.neverEntered) -> ManualWindow {
        ManualWindow(title: "Included usage", kind: .monthly, periodSeconds: 30 * day, anchor: anchor,
                     usedPercent: usedPercent, usedUpdatedAt: usedUpdatedAt, followsCalendarMonth: true)
    }

    // MARK: Calendar-month windows (P11.3)

    @Test func aWindowOfAThirtyOneDayMonthHasThirtyOneDaysAsItsDuration() {
        // Anchored on the 15th: the period that holds 20 August runs from 15 August to 15 September, which has 31 days.
        let now = utc(2026, 8, 20, hour: 12)
        let result = ManualUsageMapper.window(for: monthly(anchor: utc(2026, 1, 15)), now: now)
        #expect(result.resetsAt == utc(2026, 9, 15))
        #expect(result.duration == 31 * day)
    }

    @Test func aWindowOfAThirtyDayMonthHasThirtyDaysAsItsDuration() {
        // The period that holds 20 September runs from 15 September to 15 October, which has 30 days.
        let now = utc(2026, 9, 20)
        let result = ManualUsageMapper.window(for: monthly(anchor: utc(2026, 1, 15)), now: now)
        #expect(result.resetsAt == utc(2026, 10, 15))
        #expect(result.duration == 30 * day)
    }

    @Test func aWindowInFebruaryOfAnOrdinaryYearHasTwentyEightDays() {
        // The period that holds 20 February 2026 runs from 15 February to 15 March, which has 28 days.
        let now = utc(2026, 2, 20, hour: 12)
        let result = ManualUsageMapper.window(for: monthly(anchor: utc(2026, 1, 15)), now: now)
        #expect(result.resetsAt == utc(2026, 3, 15))
        #expect(result.duration == 28 * day)
    }

    @Test func aWindowInFebruaryOfALeapYearHasTwentyNineDays() {
        // 2028 is a leap year: the period that holds 20 February runs from 15 February to 15 March, which has 29 days.
        let now = utc(2028, 2, 20, hour: 12)
        let result = ManualUsageMapper.window(for: monthly(anchor: utc(2026, 1, 15)), now: now)
        #expect(result.resetsAt == utc(2028, 3, 15))
        #expect(result.duration == 29 * day)
    }

    @Test func aDayThatAShortMonthClampsIsTheLastDayOfThatMonth() {
        // Anchored on the 31st, the February reset falls on 28 February, the last day of the month.
        let now = utc(2026, 2, 10)
        let result = ManualUsageMapper.window(for: monthly(anchor: utc(2026, 1, 31)), now: now)
        #expect(result.resetsAt == utc(2026, 2, 28))
        #expect(result.duration == 28 * day)
    }

    @Test func theClampedDayComesBackInTheNextLongMonth() {
        // The reset after the clamped one is computed from the anchor again, so it falls on 31 March, not 28 March.
        let now = utc(2026, 3, 5)
        let result = ManualUsageMapper.window(for: monthly(anchor: utc(2026, 1, 31)), now: now)
        #expect(result.resetsAt == utc(2026, 3, 31))
        #expect(result.duration == 31 * day)
    }

    @Test func aCalendarMonthWindowIgnoresItsNominalPeriodForTheDuration() {
        // The stored 30-day period takes no part in the schedule of a window that follows the calendar month.
        let now = utc(2026, 8, 20, hour: 12)
        let result = ManualUsageMapper.window(for: monthly(anchor: utc(2026, 1, 15)), now: now)
        #expect(result.duration != 30 * day)
    }

    @Test func aPeriodLengthMatchesTheDurationTheMapperReports() {
        let window = monthly(anchor: utc(2026, 1, 31))
        for now in [utc(2026, 2, 10), utc(2026, 3, 5), utc(2026, 8, 20)] {
            let result = ManualUsageMapper.window(for: window, now: now)
            #expect(result.duration == window.periodLength(at: now))
        }
    }

    // MARK: Placeholder schedules (P11.5)

    /// A window whose schedule nobody set: its anchor is a placeholder, so it has no reset time.
    private func placeholder(usedPercent: Double, usedUpdatedAt: Date, followsCalendarMonth: Bool = false) -> ManualWindow {
        ManualWindow(title: "Team quota", kind: .fiveHour, periodSeconds: 18_000,
                     anchor: TestEnvironment.referenceNow.addingTimeInterval(-1_000),
                     usedPercent: usedPercent, usedUpdatedAt: usedUpdatedAt,
                     followsCalendarMonth: followsCalendarMonth, scheduleIsPlaceholder: true)
    }

    @Test func aPlaceholderWindowHasNoResetTimeWhateverItsReadingState() {
        let now = TestEnvironment.referenceNow
        let missing = ManualUsageMapper.window(for: placeholder(usedPercent: 40, usedUpdatedAt: ManualWindow.neverEntered), now: now)
        let current = ManualUsageMapper.window(for: placeholder(usedPercent: 40, usedUpdatedAt: now.addingTimeInterval(-500)), now: now)
        let outdated = ManualUsageMapper.window(for: placeholder(usedPercent: 40, usedUpdatedAt: now.addingTimeInterval(-20_000)), now: now)
        #expect(missing.reading == .missing)
        #expect(current.reading == .current)
        #expect(outdated.reading == .outdated)
        for result in [missing, current, outdated] {
            #expect(result.resetsAt == nil)
        }
    }

    @Test func aPlaceholderWindowKeepsItsDurationAndItsUsage() {
        let now = TestEnvironment.referenceNow
        let result = ManualUsageMapper.window(for: placeholder(usedPercent: 40, usedUpdatedAt: now.addingTimeInterval(-500)), now: now)
        #expect(result.duration == 18_000)
        #expect(result.usedFraction == 0.4)
        #expect(result.note == nil)
    }

    @Test func aPlaceholderCalendarWindowKeepsThePeriodLengthOfItsCurrentMonth() {
        let now = utc(2026, 8, 20, hour: 12)
        let window = ManualWindow(title: "Included usage", kind: .monthly, periodSeconds: 30 * day, anchor: utc(2026, 1, 15),
                                  usedUpdatedAt: ManualWindow.neverEntered, followsCalendarMonth: true, scheduleIsPlaceholder: true)
        let result = ManualUsageMapper.window(for: window, now: now)
        #expect(result.resetsAt == nil)
        #expect(result.duration == 31 * day)
    }

    @Test func aWindowWithAKnownScheduleStillHasItsResetTime() {
        let now = TestEnvironment.referenceNow
        let window = ManualWindow(title: "Team quota", kind: .fiveHour, periodSeconds: 18_000,
                                  anchor: now.addingTimeInterval(-1_000), usedUpdatedAt: now)
        #expect(ManualUsageMapper.window(for: window, now: now).resetsAt == now.addingTimeInterval(17_000))
    }
}
