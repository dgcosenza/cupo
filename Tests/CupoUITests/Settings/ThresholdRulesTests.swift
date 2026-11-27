import Testing
@testable import CupoUI

@Suite("Warning level rules")
struct ThresholdRulesTests {
    @Test("Stored levels are sorted and unique, and levels outside 50...99 are dropped")
    func displayed() {
        #expect(ThresholdRules.displayed([95, 80, 80]) == [80, 95])
        #expect(ThresholdRules.displayed([30, 50, 99, 100]) == [50, 99])
    }

    @Test("At most three levels are kept")
    func displayedLimitsCount() {
        #expect(ThresholdRules.displayed([60, 70, 80, 90]) == [60, 70, 80])
    }

    @Test("Nothing usable falls back to the default levels, so one always shows")
    func fallback() {
        #expect(ThresholdRules.displayed([]) == [80, 95])
        #expect(ThresholdRules.displayed([10, 100]) == [80, 95])
    }

    @Test("The range is 50 to 99 and a change is clamped into it")
    func range() {
        #expect(ThresholdRules.range == 50...99)
        #expect(ThresholdRules.clamped(10) == 50)
        #expect(ThresholdRules.clamped(120) == 99)
        #expect(ThresholdRules.clamped(77) == 77)
    }

    @Test("Adding places the free level nearest 90, and the lower one on a tie")
    func adding() {
        #expect(ThresholdRules.adding(to: [80, 95]) == [80, 90, 95])
        #expect(ThresholdRules.adding(to: [90]) == [89, 90])
    }

    @Test("A full list is not added to")
    func addingWhenFull() {
        #expect(ThresholdRules.adding(to: [60, 70, 80]) == [60, 70, 80])
        #expect(ThresholdRules.canAdd(count: 2))
        #expect(!ThresholdRules.canAdd(count: 3))
    }

    @Test("Removing takes out the level at the index, but the last level stays")
    func removing() {
        #expect(ThresholdRules.removing(at: 0, from: [80, 95]) == [95])
        #expect(ThresholdRules.removing(at: 1, from: [80, 95]) == [80])
        #expect(ThresholdRules.removing(at: 0, from: [80]) == [80])
        #expect(ThresholdRules.canRemove(count: 2))
        #expect(!ThresholdRules.canRemove(count: 1))
    }

    @Test("Removing an index that is not in the list changes nothing")
    func removingOutOfRange() {
        #expect(ThresholdRules.removing(at: 5, from: [80, 95]) == [80, 95])
        #expect(ThresholdRules.removing(at: -1, from: [80, 95]) == [80, 95])
    }

    @Test("Changing a level moves it by the step and keeps the list sorted")
    func changingByStep() {
        #expect(ThresholdRules.changing([80, 95], at: 0, to: 81) == [81, 95])
        #expect(ThresholdRules.changing([80, 95], at: 0, to: 79) == [79, 95])
        #expect(ThresholdRules.changing([80, 95], at: 1, to: 94) == [80, 94])
    }

    @Test("Changing a level onto a taken value continues in the same direction to a free one")
    func changingSkipsTakenValues() {
        #expect(ThresholdRules.changing([80, 90], at: 0, to: 90) == [90, 91])
        #expect(ThresholdRules.changing([80, 95], at: 1, to: 80) == [79, 80])
    }

    @Test("A value above the range is clamped to 99, and no free value leaves the list unchanged")
    func changingAtTheBounds() {
        #expect(ThresholdRules.changing([80, 95], at: 0, to: 120) == [95, 99])
        #expect(ThresholdRules.changing([98, 99], at: 0, to: 99) == [98, 99])
        #expect(ThresholdRules.changing([50, 60], at: 0, to: 10) == [50, 60])
    }

    @Test("Changing an index that is not in the list changes nothing")
    func changingOutOfRange() {
        #expect(ThresholdRules.changing([80, 95], at: 4, to: 70) == [80, 95])
    }
}
