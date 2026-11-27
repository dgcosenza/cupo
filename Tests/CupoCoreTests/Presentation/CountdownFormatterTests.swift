import Foundation
import Testing
@testable import CupoCore

@Suite struct CountdownFormatterTests {
    private let now = PinnedFormatting.date(2026, 10, 11, 15, 0)

    private func compact(_ seconds: Double) -> String {
        CountdownFormatter.string(from: now, to: now.addingTimeInterval(seconds))
    }

    private func spoken(_ seconds: Double) -> String {
        CountdownFormatter.string(from: now, to: now.addingTimeInterval(seconds), style: .spoken)
    }

    @Test func compactStyleUsesTheSpecifiedShapes() {
        #expect(compact(0) == "now")
        #expect(compact(1) == "1s")
        #expect(compact(42) == "42s")
        #expect(compact(59) == "59s")
        #expect(compact(60) == "1m 00s")
        #expect(compact(725) == "12m 05s")
        #expect(compact(3599) == "59m 59s")
        #expect(compact(3600) == "1h 00m")
        #expect(compact(14_700) == "4h 05m")
        #expect(compact(86_399) == "23h 59m")
        #expect(compact(86_400) == "1d 00h")
        #expect(compact(576_000) == "6d 16h")
        #expect(compact(536_400) == "6d 05h")
    }

    @Test func partialSecondsRoundUp() {
        #expect(compact(0.4) == "1s")
        #expect(compact(59.2) == "1m 00s")
    }

    @Test func aTargetAtOrBeforeNowReadsNowInBothStyles() {
        #expect(compact(-90) == "now")
        #expect(spoken(-90) == "now")
        #expect(compact(-0.5) == "now")
    }

    @Test func spokenStyleUsesFullWordsWithCorrectSingulars() {
        #expect(spoken(0) == "now")
        #expect(spoken(1) == "1 second")
        #expect(spoken(42) == "42 seconds")
        #expect(spoken(60) == "1 minute")
        #expect(spoken(725) == "12 minutes")
        #expect(spoken(3600) == "1 hour")
        #expect(spoken(3660) == "1 hour 1 minute")
        #expect(spoken(7200) == "2 hours")
        #expect(spoken(14_700) == "4 hours 5 minutes")
        #expect(spoken(86_400) == "1 day")
        #expect(spoken(90_000) == "1 day 1 hour")
        #expect(spoken(172_800) == "2 days")
        #expect(spoken(576_000) == "6 days 16 hours")
    }

    @Test func anInfiniteTargetIsCappedInsteadOfOverflowing() {
        // Capped at 10^12 seconds: 11574074 days and 1 hour (the remainder of 6400 seconds).
        let text = CountdownFormatter.string(from: now, to: Date(timeIntervalSince1970: .infinity))
        #expect(text == "11574074d 01h")
    }

    @Test func refreshIsOneSecondBelowAnHourAndWhileNotCounting() {
        #expect(CountdownFormatter.refreshInterval(from: now, to: now.addingTimeInterval(30)) == 1)
        #expect(CountdownFormatter.refreshInterval(from: now, to: now.addingTimeInterval(3599.5)) == 1)
        #expect(CountdownFormatter.refreshInterval(from: now, to: now.addingTimeInterval(3600)) == 1)
        #expect(CountdownFormatter.refreshInterval(from: now, to: now.addingTimeInterval(-10)) == 1)
    }

    @Test func refreshForAnInfiniteTargetIsWithinOneHour() {
        // The target is capped like the text, so the interval is finite and within one step of the day view.
        let interval = CountdownFormatter.refreshInterval(from: now, to: Date(timeIntervalSince1970: .infinity))
        #expect(interval > 0)
        #expect(interval <= 3600)
    }

    @Test func refreshWaitsUntilTheDisplayedMinuteChanges() {
        // 9020 s left shows "2h 30m". It keeps that text until 8999 s are left, which is 9020 - 8999 = 21 s away.
        #expect(CountdownFormatter.refreshInterval(from: now, to: now.addingTimeInterval(9020)) == 21)
        // 3600.5 s left rounds up to 3601 s and shows "1h 00m" until 3599 s are left, 1.5 s away.
        #expect(CountdownFormatter.refreshInterval(from: now, to: now.addingTimeInterval(3600.5)) == 1.5)
        // 86399.5 s left rounds up to 86400 s and shows "1d 00h" until 86399 s are left, 0.5 s away.
        #expect(CountdownFormatter.refreshInterval(from: now, to: now.addingTimeInterval(86_399.5)) == 0.5)
    }

    @Test func refreshWaitsUntilTheDisplayedHourChangesFromADayOn() {
        // 86400 s left shows "1d 00h" until 86399 s are left, 1 s away.
        #expect(CountdownFormatter.refreshInterval(from: now, to: now.addingTimeInterval(86_400)) == 1)
        // 100000 s left shows "1d 03h" until 97199 s are left: 100000 - 97199 = 2801 s away.
        #expect(CountdownFormatter.refreshInterval(from: now, to: now.addingTimeInterval(100_000)) == 2801)
    }

    @Test func refreshLandsExactlyOnEachChangeOfText() {
        // Property check: just before the returned interval the text is unchanged, and just after it the text differs.
        var remaining: Double = 3600
        while remaining < 200_000 {
            let target = now.addingTimeInterval(remaining)
            let interval = CountdownFormatter.refreshInterval(from: now, to: target)
            let current = CountdownFormatter.string(from: now, to: target)
            let justBefore = CountdownFormatter.string(from: now.addingTimeInterval(interval - 0.001), to: target)
            let justAfter = CountdownFormatter.string(from: now.addingTimeInterval(interval + 0.001), to: target)
            #expect(justBefore == current, "remaining \(remaining)")
            #expect(justAfter != current, "remaining \(remaining)")
            remaining += 97.3
        }
    }
}
