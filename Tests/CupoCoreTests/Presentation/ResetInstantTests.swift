import Foundation
import Testing
@testable import CupoCore

/// Reset times are shown at the nearest whole minute, and the countdown of a reset ends at the same minute as its clock
/// time (E4.6). The instants are the ones providers answer and the cases that rounding must get right.
@Suite struct ResetInstantTests {
    /// 2026-10-11 17:39:00 in the pinned time zone: a whole minute.
    private let minute = PinnedFormatting.date(2026, 10, 11, 17, 39)

    private func clock(_ date: Date, now: Date) -> String {
        ResetDescriber.absolute(date, now: now, calendar: PinnedFormatting.calendar, locale: PinnedFormatting.locale)
    }

    private func countdown(resetsAt: Date, now: Date) -> String {
        let window = QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.5,
                                 resetsAt: resetsAt, duration: 18_000)
        return ResetDescriber.line(for: window, now: now, calendar: PinnedFormatting.calendar, locale: PinnedFormatting.locale)
    }

    @Test func fiftyNineAndAHalfSecondsRoundUpToTheNextMinute() {
        #expect(ResetInstant.rounded(minute.addingTimeInterval(59.68)) == minute.addingTimeInterval(60))
    }

    @Test func twoTenthsOfASecondPastTheMinuteStayInIt() {
        #expect(ResetInstant.rounded(minute.addingTimeInterval(0.2)) == minute)
    }

    @Test func twentyNineAndNineTenthsSecondsStayInTheMinute() {
        #expect(ResetInstant.rounded(minute.addingTimeInterval(29.9)) == minute)
    }

    @Test func exactlyAHalfMinuteRoundsUp() {
        #expect(ResetInstant.rounded(minute.addingTimeInterval(30.0)) == minute.addingTimeInterval(60))
    }

    @Test func aHalfMinuteOnAnEvenMinuteRoundsUp() {
        // 17:40:30 is halfway to an even minute count. It still moves to 17:41, not back to 17:40.
        let even = PinnedFormatting.date(2026, 10, 11, 17, 40)
        #expect(ResetInstant.rounded(even.addingTimeInterval(30)) == even.addingTimeInterval(60))
    }

    @Test func aWholeMinuteIsUnchanged() {
        #expect(ResetInstant.rounded(minute.addingTimeInterval(120)) == minute.addingTimeInterval(120))
    }

    @Test func aNonFiniteDateIsReturnedUnchanged() {
        let broken = Date(timeIntervalSince1970: .nan)
        #expect(ResetInstant.rounded(broken).timeIntervalSince1970.isNaN)
    }

    @Test func aResetAtFiftyNineAndAHalfSecondsReadsAsTheNextMinute() {
        let now = PinnedFormatting.date(2026, 10, 11, 17, 0)
        #expect(clock(minute.addingTimeInterval(59.68), now: now) == "Today 17:40")
    }

    @Test func theClockTimeAndTheCountdownOfAHalfMinuteEndAtTheSameMinute() {
        // 17:39:30.0 rounds up, so the clock says 17:40 and the countdown must end there too, not at 17:39:30.
        let now = PinnedFormatting.date(2026, 10, 11, 17, 0)
        let reset = minute.addingTimeInterval(30.0)
        #expect(clock(reset, now: now) == "Today 17:40")
        #expect(countdown(resetsAt: reset, now: now) == "Resets in 40m 00s")
    }

    @Test func aResetJustAfterAMinuteIsShownAtThatMinute() {
        let now = PinnedFormatting.date(2026, 10, 11, 17, 0)
        let reset = minute.addingTimeInterval(0.2)
        #expect(clock(reset, now: now) == "Today 17:39")
        #expect(countdown(resetsAt: reset, now: now) == "Resets in 39m 00s")
    }

    @Test func aResetWithinHalfAMinuteOfNowReadsAsNowOnBothForms() {
        #expect(countdown(resetsAt: minute.addingTimeInterval(20), now: minute) == "Resets now")
        #expect(clock(minute.addingTimeInterval(20), now: minute) == "Today 17:39")
    }

    @Test func aResetJustBeforeMidnightIsTomorrowMidnight() {
        let lateEvening = PinnedFormatting.date(2026, 10, 11, 23, 59)
        let now = PinnedFormatting.date(2026, 10, 11, 23, 0)
        let reset = lateEvening.addingTimeInterval(59.68)
        #expect(ResetInstant.rounded(reset) == PinnedFormatting.date(2026, 10, 12, 0, 0))
        #expect(clock(reset, now: now) == "Tomorrow 00:00")
        #expect(countdown(resetsAt: reset, now: now) == "Resets in 1h 00m")
    }
}
