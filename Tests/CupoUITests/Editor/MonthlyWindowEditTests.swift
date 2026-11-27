import Foundation
import Testing
import CupoCore
@testable import CupoUI

/// The "Resets" choice of a monthly window, and the calendar schedule the editor shows for it.
@Suite("Monthly windows in the editor")
struct MonthlyWindowEditTests {
    /// A UTC instant, so that every expectation is a fixed date rather than a value read from the clock.
    private func utc(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return calendar.date(from: components) ?? Date.distantPast
    }

    /// A 30-day window that follows the calendar month, anchored on `anchor`.
    private func monthly(anchor: Date, used: Double = 0, usedAt: Date = ManualWindow.neverEntered) -> ManualWindow {
        ManualWindow(
            title: "Monthly",
            kind: .monthly,
            periodSeconds: 2_592_000,
            anchor: anchor,
            usedPercent: used,
            usedUpdatedAt: usedAt,
            followsCalendarMonth: true
        )
    }

    /// A 30-day window that resets every 30 days from `anchor`, as the "Every 30 days" choice makes it.
    private func everyThirtyDays(anchor: Date, used: Double = 0, usedAt: Date = ManualWindow.neverEntered) -> ManualWindow {
        ManualWindow(
            title: "Monthly",
            kind: .monthly,
            periodSeconds: 2_592_000,
            anchor: anchor,
            usedPercent: used,
            usedUpdatedAt: usedAt
        )
    }

    @Test("Only a monthly window offers the Resets choice")
    func choiceOnlyForMonthly() {
        #expect(ManualWindowEdit.offersMonthlyChoice(monthly(anchor: utc(2026, 11, 1))))
        #expect(ManualWindowEdit.offersMonthlyChoice(ManualWindowEdit.newWindow(now: utc(2026, 10, 12))) == false)
    }

    @Test("Choosing the 30-day length makes a window reset on the same day each month, the default for a new monthly window")
    func thirtyDaysDefaultsToCalendarMonth() {
        var window = ManualWindowEdit.newWindow(now: utc(2026, 10, 12))
        ManualWindowEdit.applyPreset(.thirtyDays, to: &window, now: utc(2026, 10, 12))
        #expect(window.kind == .monthly)
        #expect(window.followsCalendarMonth)
    }

    @Test("Choosing a length other than 30 days ends the calendar-month schedule")
    func otherLengthEndsCalendarMonth() {
        var window = monthly(anchor: utc(2026, 11, 1))
        ManualWindowEdit.applyPreset(.sevenDays, to: &window, now: utc(2026, 10, 12))
        #expect(window.followsCalendarMonth == false)
        #expect(window.kind == .weekly)
    }

    @Test("Custom hours that are no longer a monthly length end the calendar-month schedule")
    func customHoursEndCalendarMonth() {
        var window = monthly(anchor: utc(2026, 11, 1))
        ManualWindowEdit.setCustomHours(100, on: &window, now: utc(2026, 10, 12))
        #expect(window.kind == .custom)
        #expect(window.followsCalendarMonth == false)
    }

    @Test("Custom hours of exactly 30 days make a monthly window whose resets are every 30 days")
    func customThirtyDaysStartsFixedSchedule() {
        var window = ManualWindowEdit.newWindow(now: utc(2026, 10, 12))
        ManualWindowEdit.setCustomHours(720, on: &window, now: utc(2026, 10, 12))
        #expect(window.kind == .monthly)
        #expect(window.followsCalendarMonth == false)
    }

    @Test("Choosing the same length keeps a monthly window’s calendar choice")
    func sameLengthKeepsChoice() {
        var window = monthly(anchor: utc(2026, 11, 1))
        ManualWindowEdit.setCustomHours(720, on: &window, now: utc(2026, 10, 12))
        ManualWindowEdit.applyPreset(.thirtyDays, to: &window, now: utc(2026, 10, 12))
        #expect(window.followsCalendarMonth)
    }

    @Test("Switching the Resets choice changes the schedule, and it settles the entered usage like a moved reset")
    func switchingChoiceSettlesUsage() {
        // The window resets every 30 days from Oct 20, so its current period began on Sep 20; the entry of Sep 15 is before it.
        var window = everyThirtyDays(anchor: utc(2026, 10, 20), used: 60, usedAt: utc(2026, 9, 15))
        ManualWindowEdit.setFollowsCalendarMonth(true, on: &window, now: utc(2026, 10, 12))
        #expect(window.followsCalendarMonth)
        #expect(window.usedPercent == 0)
        #expect(window.usedUpdatedAt == utc(2026, 10, 12))
    }

    @Test("Switching the Resets choice keeps the usage of the current period, as it is shown")
    func switchingChoiceKeepsShownUsage() {
        var window = everyThirtyDays(anchor: utc(2026, 10, 20), used: 35, usedAt: utc(2026, 10, 2))
        ManualWindowEdit.setFollowsCalendarMonth(true, on: &window, now: utc(2026, 10, 12))
        #expect(ManualWindowEdit.usedPercent(of: window, at: utc(2026, 10, 12)) == 35)
    }

    @Test("Choosing the choice a window already has changes nothing, its entry stamp included")
    func sameChoiceChangesNothing() {
        let entered = utc(2026, 10, 2)
        var window = monthly(anchor: utc(2026, 11, 1), used: 35, usedAt: entered)
        ManualWindowEdit.setFollowsCalendarMonth(true, on: &window, now: utc(2026, 10, 12))
        #expect(window.usedUpdatedAt == entered)
    }

    @Test("A calendar-month window resets on its day each month: the next reset after an October day is the next 1 November")
    func calendarNextReset() {
        let window = monthly(anchor: utc(2026, 11, 1))
        #expect(ManualWindowEdit.nextReset(of: window, now: utc(2026, 10, 12, 9)) == utc(2026, 11, 1))
        #expect(ManualWindowEdit.nextReset(of: window, now: utc(2026, 11, 1)) == utc(2026, 12, 1))
    }

    @Test("A day that a short month lacks resets on the month’s last day, and comes back in the next long month")
    func clampedDayNextReset() {
        let window = monthly(anchor: utc(2026, 1, 31))
        // February has 28 days in 2026, so the reset of Feb falls on the 28th.
        #expect(ManualWindowEdit.nextReset(of: window, now: utc(2026, 2, 10)) == utc(2026, 2, 28))
        #expect(ManualWindowEdit.nextReset(of: window, now: utc(2026, 2, 28, 12)) == utc(2026, 3, 31))
    }

    @Test("The editor’s next reset is the schedule’s own next reset for every window kind")
    func nextResetAgreesWithTheSchedule() {
        let now = utc(2026, 10, 12, 9)
        let calendar = monthly(anchor: utc(2026, 1, 31))
        #expect(ManualWindowEdit.nextReset(of: calendar, now: now) == calendar.nextReset(after: now))
        let fixed = everyThirtyDays(anchor: utc(2026, 9, 1))
        #expect(ManualWindowEdit.nextReset(of: fixed, now: now) == fixed.nextReset(after: now))
    }

    @Test("A calendar-month share counts only within its period, which starts on the reset day of the previous month")
    func calendarShareFollowsThePeriod() {
        // Resets on the 1st, so the period that holds 12 October began on 1 October.
        let window = monthly(anchor: utc(2026, 11, 1), used: 40, usedAt: utc(2026, 10, 2))
        #expect(ManualWindowEdit.usedPercent(of: window, at: utc(2026, 10, 12)) == 40)
        let stale = monthly(anchor: utc(2026, 11, 1), used: 40, usedAt: utc(2026, 9, 20))
        #expect(ManualWindowEdit.usedPercent(of: stale, at: utc(2026, 10, 12)) == 0)
    }

    @Test("A fixed-length window’s picker still covers one period from now")
    func fixedRangeUnchanged() {
        let window = everyThirtyDays(anchor: utc(2026, 9, 1))
        let now = utc(2026, 10, 12)
        let range = ManualWindowEdit.resetRange(of: window, now: now)
        #expect(range.lowerBound == now.addingTimeInterval(1))
        #expect(range.upperBound == now.addingTimeInterval(2_592_000))
    }

    @Test("A calendar-month picker covers the next reset, including a reset a month-end clamp moved past one month")
    func calendarRangeCoversNextReset() {
        // From 28 February the window’s next reset is 31 March, more than a calendar month away.
        let window = monthly(anchor: utc(2026, 1, 31))
        let now = utc(2026, 2, 28, 12)
        let range = ManualWindowEdit.resetRange(of: window, now: now)
        #expect(range.contains(window.nextReset(after: now)))
        #expect(range.lowerBound == now.addingTimeInterval(1))
    }

    @Test("Every date the calendar-month picker offers becomes the next reset when it is chosen")
    func everyOfferedResetIsTheNextOne() {
        let now = utc(2026, 2, 28, 12)
        let base = monthly(anchor: utc(2026, 1, 31))
        let range = ManualWindowEdit.resetRange(of: base, now: now)
        let candidates = [
            range.lowerBound,
            utc(2026, 3, 1),
            utc(2026, 3, 15, 8, 30),
            utc(2026, 3, 28, 12),
            utc(2026, 3, 31),
            range.upperBound,
        ]
        for candidate in candidates where range.contains(candidate) {
            var window = base
            ManualWindowEdit.setNextReset(candidate, on: &window, now: now)
            #expect(window.nextReset(after: now) == candidate)
        }
    }

    @Test("The calendar-month picker reaches one calendar month past now, so the usual next date is always offered")
    func calendarRangeReachesNextMonth() {
        let now = utc(2026, 10, 12, 9)
        let window = monthly(anchor: utc(2026, 11, 1))
        let range = ManualWindowEdit.resetRange(of: window, now: now)
        #expect(range.contains(utc(2026, 11, 12, 9)))
        #expect(range.contains(utc(2026, 11, 1)))
    }
}
