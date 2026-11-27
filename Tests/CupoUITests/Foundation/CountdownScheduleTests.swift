import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Countdown schedule")
struct CountdownScheduleTests {
    static let start = Date(timeIntervalSince1970: 1_791_734_000)

    private func label(_ date: Date, target: Date) -> String {
        CountdownFormatter.string(from: date, to: target, style: .compact)
    }

    /// Every tick must be the moment the text changes: the text is still the old one a hundredth of a second earlier
    /// and already the new one at the tick. Checked for each consecutive pair, so no change is ever missed.
    private func expectTicksOnEveryChange(target: Date) {
        let ticks = Array(CountdownSchedule(target: target).entries(from: Self.start, mode: .normal))
        #expect(ticks.first == Self.start)
        for (earlier, later) in zip(ticks, ticks.dropFirst()) {
            let oldText = label(earlier, target: target)
            let justBeforeTick = label(later.addingTimeInterval(-0.02), target: target)
            let atTick = label(later, target: target)
            #expect(justBeforeTick == oldText, "text changed before its tick at \(later.timeIntervalSince(Self.start))s")
            #expect(atTick != oldText, "no change at the tick at \(later.timeIntervalSince(Self.start))s")
        }
    }

    @Test func aTargetMoreThanAnHourAwayTicksAtTheNextMinute() {
        let target = Self.start.addingTimeInterval(4_000)
        let next = CountdownSchedule.nextChange(after: Self.start, target: target)
        // "1h 06m" becomes "1h 05m" when 3959 seconds remain, 41 seconds from now.
        #expect(abs(next.timeIntervalSince(Self.start) - (41 + CountdownSchedule.tickMargin)) < 1e-6)
    }

    @Test func aTargetUnderAnHourTicksAtTheNextWholeSecond() {
        let target = Self.start.addingTimeInterval(125.5)
        let next = CountdownSchedule.nextChange(after: Self.start, target: target)
        // 125.5 seconds remain; the text reads "125s"-style steps on whole seconds, so the next change is in 0.5 s.
        #expect(abs(next.timeIntervalSince(Self.start) - (0.5 + CountdownSchedule.tickMargin)) < 1e-6)
    }

    @Test func theLastTickLandsOnTheTargetWithNoLag() {
        let target = Self.start.addingTimeInterval(0.3)
        let next = CountdownSchedule.nextChange(after: Self.start, target: target)
        #expect(abs(next.timeIntervalSince(target) - CountdownSchedule.tickMargin) < 1e-6)
    }

    @Test func aSecondsCountdownChangesExactlyOnEachTick() {
        expectTicksOnEveryChange(target: Self.start.addingTimeInterval(5.5))
    }

    @Test func aMinutesCountdownChangesExactlyOnEachTick() {
        expectTicksOnEveryChange(target: Self.start.addingTimeInterval(125))
    }

    @Test func anHoursCountdownChangesExactlyOnEachTick() {
        expectTicksOnEveryChange(target: Self.start.addingTimeInterval(3_725.5))
    }

    @Test func aDaysCountdownAcrossTheDayBoundaryChangesExactlyOnEachTick() {
        expectTicksOnEveryChange(target: Self.start.addingTimeInterval(86_400 + 1_234.5))
    }

    @Test func aCountdownEndsOnItsOwnTargetWithNowDrawn() {
        let target = Self.start.addingTimeInterval(5.5)
        let ticks = Array(CountdownSchedule(target: target).entries(from: Self.start, mode: .normal))
        #expect(ticks.count == 7)
        #expect(ticks.last.map { label($0, target: target) } == "now")
    }

    @Test func aPastTargetIsASingleTickShowingNow() {
        let target = Self.start.addingTimeInterval(-30)
        let ticks = Array(CountdownSchedule(target: target).entries(from: Self.start, mode: .normal))
        #expect(ticks == [Self.start])
        #expect(label(Self.start, target: target) == "now")
    }
}
