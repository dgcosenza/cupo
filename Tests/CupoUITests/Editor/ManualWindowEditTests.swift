import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Window length presets")
struct WindowLengthTests {
    @Test("Each preset has its fixed length, and Custom has none")
    func presetLengths() {
        #expect(WindowLength.fiveHours.periodSeconds == 18_000)
        #expect(WindowLength.oneDay.periodSeconds == 86_400)
        #expect(WindowLength.sevenDays.periodSeconds == 604_800)
        #expect(WindowLength.thirtyDays.periodSeconds == 2_592_000)
        #expect(WindowLength.custom.periodSeconds == nil)
    }

    @Test("A length matching a preset is that preset; any other length matches none")
    func presetForPeriod() {
        #expect(WindowLength.preset(forPeriod: 18_000) == .fiveHours)
        #expect(WindowLength.preset(forPeriod: 2_592_000) == .thirtyDays)
        #expect(WindowLength.preset(forPeriod: 25_200) == nil)
    }

    @Test("A window’s kind follows its length: presets map to their kinds, any other length is custom")
    func kindFollowsLength() {
        #expect(ManualWindowEdit.kind(forPeriod: 18_000) == .fiveHour)
        #expect(ManualWindowEdit.kind(forPeriod: 86_400) == .daily)
        #expect(ManualWindowEdit.kind(forPeriod: 604_800) == .weekly)
        #expect(ManualWindowEdit.kind(forPeriod: 2_592_000) == .monthly)
        #expect(ManualWindowEdit.kind(forPeriod: 25_200) == .custom)
    }

    @Test("Each preset’s kind has the same nominal length as the preset")
    func kindsMatchLengths() {
        for length in WindowLength.presets {
            guard let period = length.periodSeconds, let kind = length.kind else {
                Issue.record("\(length) is a preset without a length or a kind.")
                continue
            }
            #expect(kind.nominalDuration == period)
        }
    }
}

@Suite("Manual window edits")
struct ManualWindowEditTests {
    /// A five-hour window that resets at `anchor`, with `used` percent entered at `usedAt`.
    private func sample(
        anchor: Date = editorTestNow,
        used: Double = 0,
        usedAt: Date = editorTestNow
    ) -> ManualWindow {
        ManualWindow(
            title: "5-hour window",
            kind: .fiveHour,
            periodSeconds: 18_000,
            anchor: anchor,
            usedPercent: used,
            usedUpdatedAt: usedAt
        )
    }

    @Test("A new window is five hours long, first resets five hours from now, and its usage is not entered yet")
    func newWindow() {
        let window = ManualWindowEdit.newWindow(now: editorTestNow)
        #expect(window.periodSeconds == WindowLength.fiveHours.periodSeconds)
        #expect(window.kind == .fiveHour)
        #expect(window.anchor == editorTestNow.addingTimeInterval(18_000))
        #expect(window.usedPercent == 0)
        #expect(window.hasEnteredUsage == false)
        #expect(window.reading(at: editorTestNow) == .missing)
        #expect(ManualWindowEdit.nextReset(of: window, now: editorTestNow) == editorTestNow.addingTimeInterval(18_000))
    }

    @Test("The editor shows an em dash, not a measured zero, while usage is missing or belongs to an old period")
    func shownUsage() {
        var window = ManualWindowEdit.newWindow(now: editorTestNow)
        #expect(ManualWindowEdit.usedPercent(of: window, at: editorTestNow) == 0)
        #expect(ManualWindowEdit.shownUsedPercent(of: window, at: editorTestNow) == nil)

        ManualWindowEdit.setUsed(0, on: &window, now: editorTestNow)
        #expect(ManualWindowEdit.shownUsedPercent(of: window, at: editorTestNow) == 0)

        let afterTheReset = editorTestNow.addingTimeInterval(18_001)
        #expect(window.reading(at: afterTheReset) == .outdated)
        #expect(ManualWindowEdit.shownUsedPercent(of: window, at: afterTheReset) == nil)
    }

    @Test("Entering the first usage of a new window records it, zero included, at the moment it is entered")
    func firstEntryOfANewWindow() {
        var window = ManualWindowEdit.newWindow(now: editorTestNow)
        ManualWindowEdit.setUsed(0, on: &window, now: editorTestNow)
        #expect(window.hasEnteredUsage)
        #expect(window.reading(at: editorTestNow) == .current)
        #expect(window.usedUpdatedAt == editorTestNow)
    }

    @Test("Choosing a preset sets its length and its kind")
    func presetSetsLengthAndKind() {
        var window = sample()
        ManualWindowEdit.applyPreset(.sevenDays, to: &window, now: editorTestNow)
        #expect(window.periodSeconds == 604_800)
        #expect(window.kind == .weekly)
    }

    @Test("A title still equal to a preset’s default follows the new length; a title the user wrote is kept")
    func titleFollowsLength() {
        var defaultTitled = sample()
        ManualWindowEdit.applyPreset(.oneDay, to: &defaultTitled, now: editorTestNow)
        #expect(defaultTitled.title == WindowLength.oneDay.defaultTitle)

        var named = sample()
        named.title = "Gym limit"
        ManualWindowEdit.applyPreset(.oneDay, to: &named, now: editorTestNow)
        #expect(named.title == "Gym limit")
    }

    @Test("Custom lengths are whole hours, and the hours of a length round to the nearest hour")
    func customHoursOfLength() {
        #expect(ManualWindowEdit.customHours(forPeriod: 25_200) == 7)
        #expect(ManualWindowEdit.customHours(forPeriod: 18_000) == 5)
        #expect(ManualWindowEdit.customHours(forPeriod: 5_400) == 2)
    }

    @Test("The hours of a length stay within one to 8760, and a length that is not finite counts as one hour")
    func customHoursRange() {
        #expect(ManualWindowEdit.customHours(forPeriod: 60) == 1)
        #expect(ManualWindowEdit.customHours(forPeriod: 1e300) == 8_760)
        #expect(ManualWindowEdit.customHours(forPeriod: .nan) == 1)
        #expect(ManualWindowEdit.customHours(forPeriod: .infinity) == 1)
    }

    @Test("Setting custom hours sets the length, and the kind follows it; a title the editor wrote follows the hours")
    func settingCustomHours() {
        var window = sample()
        ManualWindowEdit.setCustomHours(0, on: &window, now: editorTestNow)
        #expect(window.periodSeconds == 3_600)
        #expect(window.kind == .custom)
        #expect(window.title == "1-hour window")

        ManualWindowEdit.setCustomHours(24, on: &window, now: editorTestNow)
        #expect(window.periodSeconds == 86_400)
        #expect(window.kind == .daily)
        #expect(window.title == "1-day window")

        ManualWindowEdit.setCustomHours(100_000, on: &window, now: editorTestNow)
        #expect(window.periodSeconds == 8_760 * 3_600)
        #expect(window.kind == .custom)
        #expect(window.title == "365-day window")
    }

    @Test("A title the user typed is kept when the custom hours change")
    func customHoursKeepATypedTitle() {
        var window = sample()
        window.title = "Gym limit"
        ManualWindowEdit.setCustomHours(7, on: &window, now: editorTestNow)
        #expect(window.periodSeconds == 25_200)
        #expect(window.title == "Gym limit")
    }

    @Test("Changing the used share stamps the time it was entered, and an unchanged value is not stamped")
    func usedStamp() {
        // The period began an hour ago, so an entry from an hour ago belongs to it.
        let earlier = editorTestNow.addingTimeInterval(-3_600)
        var window = sample(anchor: editorTestNow.addingTimeInterval(14_400), used: 20, usedAt: earlier)
        ManualWindowEdit.setUsed(20, on: &window, now: editorTestNow)
        #expect(window.usedUpdatedAt == earlier)

        ManualWindowEdit.setUsed(37, on: &window, now: editorTestNow)
        #expect(window.usedPercent == 37)
        #expect(window.usedUpdatedAt == editorTestNow)
    }

    @Test("The editor shows the share the Overview counts: an entry from an earlier period reads as zero")
    func shownShareFollowsThePeriod() {
        // The next reset is an hour away, so the period began four hours ago; an entry from five hours ago is stale.
        let anchor = editorTestNow.addingTimeInterval(-14_400)
        let stale = sample(anchor: anchor, used: 60, usedAt: editorTestNow.addingTimeInterval(-18_000))
        #expect(ManualWindowEdit.usedPercent(of: stale, at: editorTestNow) == 0)

        let current = sample(anchor: anchor, used: 60, usedAt: editorTestNow.addingTimeInterval(-3_600))
        #expect(ManualWindowEdit.usedPercent(of: current, at: editorTestNow) == 60)
    }

    @Test("Moving the reset does not bring an earlier period’s share back: the editor showed it as zero and keeps showing zero")
    func scheduleChangeKeepsStaleShareAtZero() {
        let anchor = editorTestNow.addingTimeInterval(-14_400)
        var window = sample(anchor: anchor, used: 60, usedAt: editorTestNow.addingTimeInterval(-18_000))
        ManualWindowEdit.setNextReset(editorTestNow.addingTimeInterval(10_800), on: &window, now: editorTestNow)
        #expect(window.usedPercent == 0)
        #expect(ManualWindowEdit.usedPercent(of: window, at: editorTestNow) == 0)
    }

    @Test("Choosing a share after an earlier period’s entry counts it from now")
    func newShareAfterStaleEntry() {
        let anchor = editorTestNow.addingTimeInterval(-14_400)
        var window = sample(anchor: anchor, used: 60, usedAt: editorTestNow.addingTimeInterval(-18_000))
        ManualWindowEdit.setUsed(25, on: &window, now: editorTestNow)
        #expect(window.usedPercent == 25)
        #expect(window.usedUpdatedAt == editorTestNow)
        #expect(ManualWindowEdit.usedPercent(of: window, at: editorTestNow) == 25)
    }

    @Test("The used share stays within zero and one hundred percent, and a value that is not a number counts as zero")
    func usedClamps() {
        var window = sample()
        ManualWindowEdit.setUsed(150, on: &window, now: editorTestNow)
        #expect(window.usedPercent == 100)
        ManualWindowEdit.setUsed(-4, on: &window, now: editorTestNow)
        #expect(window.usedPercent == 0)
        ManualWindowEdit.setUsed(.nan, on: &window, now: editorTestNow)
        #expect(window.usedPercent == 0)
    }

    @Test("A fractional share is rounded to a whole percent, so the stored share is always a whole number")
    func usedRounds() {
        var window = sample()
        ManualWindowEdit.setUsed(37.6, on: &window, now: editorTestNow)
        #expect(window.usedPercent == 38)
        ManualWindowEdit.setUsed(37.4, on: &window, now: editorTestNow)
        #expect(window.usedPercent == 37)
    }

    @Test("A window never entered takes the share chosen for it, zero included, as its first entry")
    func neverEnteredTakesZero() {
        var window = sample(usedAt: ManualWindow.neverEntered)
        ManualWindowEdit.setUsed(0, on: &window, now: editorTestNow)
        #expect(window.hasEnteredUsage)
        #expect(window.usedPercent == 0)
        #expect(window.usedUpdatedAt == editorTestNow)
    }

    @Test("The next reset is the first reset of the schedule after now, whichever anchor describes the schedule")
    func nextResetCases() {
        let period: TimeInterval = 18_000
        // The anchor two hours ago: the next reset is three hours away.
        let past = sample(anchor: editorTestNow.addingTimeInterval(-7_200))
        #expect(ManualWindowEdit.nextReset(of: past, now: editorTestNow) == editorTestNow.addingTimeInterval(10_800))
        // The anchor two hours ahead: the anchor itself is the next reset.
        let future = sample(anchor: editorTestNow.addingTimeInterval(7_200))
        #expect(ManualWindowEdit.nextReset(of: future, now: editorTestNow) == editorTestNow.addingTimeInterval(7_200))
        // The anchor exactly now: a reset is strictly after now, so the next one is a full period away.
        let exact = sample(anchor: editorTestNow)
        #expect(ManualWindowEdit.nextReset(of: exact, now: editorTestNow) == editorTestNow.addingTimeInterval(period))
        // The anchor exactly one period ago: the next reset is one period away.
        let oneAgo = sample(anchor: editorTestNow.addingTimeInterval(-period))
        #expect(ManualWindowEdit.nextReset(of: oneAgo, now: editorTestNow) == editorTestNow.addingTimeInterval(period))
    }

    @Test("The reset the picker shows is the schedule’s reset at its nearest minute, as the cards show it (E4.6)")
    func shownResetIsTheNearestMinute() {
        // The reset 10 820 seconds ahead is 20 seconds past a minute, so the picker shows the minute 10 800 seconds ahead.
        let down = sample(anchor: editorTestNow.addingTimeInterval(-7_200 + 20))
        #expect(ManualWindowEdit.nextReset(of: down, now: editorTestNow) == editorTestNow.addingTimeInterval(10_820))
        #expect(ManualWindowEdit.shownReset(of: down, now: editorTestNow) == editorTestNow.addingTimeInterval(10_800))
        // A reset 59.68 seconds past a minute is shown at the next minute.
        let up = sample(anchor: editorTestNow.addingTimeInterval(-7_200 + 59.68))
        #expect(ManualWindowEdit.shownReset(of: up, now: editorTestNow) == editorTestNow.addingTimeInterval(10_860))
        // The shown reset is one the picker offers, so choosing it again changes nothing.
        let range = ManualWindowEdit.resetRange(of: up, now: editorTestNow)
        #expect(range.contains(ManualWindowEdit.shownReset(of: up, now: editorTestNow)))
    }

    @Test("Setting the next reset moves the anchor; the picker covers one window length from now")
    func resetPicker() {
        var window = sample(anchor: editorTestNow.addingTimeInterval(-7_200))
        let target = editorTestNow.addingTimeInterval(3_600)
        ManualWindowEdit.setNextReset(target, on: &window, now: editorTestNow)
        #expect(window.anchor == target)
        #expect(ManualWindowEdit.nextReset(of: window, now: editorTestNow) == target)

        let range = ManualWindowEdit.resetRange(of: window, now: editorTestNow)
        #expect(range.lowerBound == editorTestNow.addingTimeInterval(1))
        #expect(range.upperBound == editorTestNow.addingTimeInterval(18_000))
        #expect(range.contains(ManualWindowEdit.nextReset(of: window, now: editorTestNow)))
    }

    @Test("Choosing the current instant as the reset gives a reset just after now, not one period later")
    func resetAtTheCurrentInstant() {
        var window = sample(anchor: editorTestNow.addingTimeInterval(-7_200))
        ManualWindowEdit.setNextReset(editorTestNow, on: &window, now: editorTestNow)
        let next = ManualWindowEdit.nextReset(of: window, now: editorTestNow)
        #expect(next == editorTestNow.addingTimeInterval(1))
    }

    @Test("A reset chosen before the real clock, as a stale picker may offer, is moved to just after now")
    func staleChoiceIsMovedForward() {
        var window = sample(anchor: editorTestNow.addingTimeInterval(-7_200))
        let stale = editorTestNow.addingTimeInterval(-30)
        ManualWindowEdit.setNextReset(stale, on: &window, now: editorTestNow)
        #expect(ManualWindowEdit.nextReset(of: window, now: editorTestNow) == editorTestNow.addingTimeInterval(1))
    }

    @Test("Moving the next reset counts the entered usage from now, so the editor and the Overview agree")
    func resetChangeCountsUsageFromNow() {
        // Entered two hours ago. The reset moves to four hours from now, so the window now began an hour ago and the old
        // entry falls before it. The editor restamps the usage, or the Overview would drop the value the editor shows.
        var window = sample(
            anchor: editorTestNow.addingTimeInterval(7_200),
            used: 60,
            usedAt: editorTestNow.addingTimeInterval(-7_200)
        )
        ManualWindowEdit.setNextReset(editorTestNow.addingTimeInterval(14_400), on: &window, now: editorTestNow)
        let periodStart = ManualWindowEdit.nextReset(of: window, now: editorTestNow)
            .addingTimeInterval(-window.periodSeconds)
        #expect(window.usedPercent == 60)
        #expect(window.usedUpdatedAt == editorTestNow)
        #expect(window.usedUpdatedAt >= periodStart)
    }

    @Test("Changing the length counts the entered usage of the current period from now as well")
    func lengthChangeCountsUsageFromNow() {
        // The period began an hour ago, so an entry from an hour ago belongs to it.
        var window = sample(anchor: editorTestNow.addingTimeInterval(14_400), used: 20,
                            usedAt: editorTestNow.addingTimeInterval(-3_600))
        ManualWindowEdit.applyPreset(.sevenDays, to: &window, now: editorTestNow)
        #expect(window.usedPercent == 20)
        #expect(window.usedUpdatedAt == editorTestNow)
    }

    @Test("Changing the length does not revive an earlier period’s share, which the editor showed as zero")
    func lengthChangeKeepsStaleShareAtZero() {
        var window = sample(used: 20, usedAt: editorTestNow.addingTimeInterval(-3_600))
        ManualWindowEdit.applyPreset(.sevenDays, to: &window, now: editorTestNow)
        #expect(window.usedPercent == 0)
        #expect(ManualWindowEdit.usedPercent(of: window, at: editorTestNow) == 0)
    }

    @Test("Choosing the reset and the length a window already has leaves the usage stamp as it was")
    func unchangedScheduleKeepsStamp() {
        let enteredAt = editorTestNow.addingTimeInterval(-3_600)
        var window = sample(anchor: editorTestNow.addingTimeInterval(7_200), used: 20, usedAt: enteredAt)
        ManualWindowEdit.setNextReset(window.anchor, on: &window, now: editorTestNow)
        ManualWindowEdit.applyPreset(.fiveHours, to: &window, now: editorTestNow)
        ManualWindowEdit.setCustomHours(5, on: &window, now: editorTestNow)
        #expect(window.usedUpdatedAt == enteredAt)
    }

    @Test("Choosing a reset for a window never entered records no usage, so the window stays not entered")
    func resetOfUnenteredWindowRecordsNothing() {
        var window = sample(anchor: editorTestNow.addingTimeInterval(7_200), usedAt: ManualWindow.neverEntered)
        ManualWindowEdit.setNextReset(editorTestNow.addingTimeInterval(14_400), on: &window, now: editorTestNow)
        #expect(window.anchor == editorTestNow.addingTimeInterval(14_400))
        #expect(window.hasEnteredUsage == false)
    }

    @Test("Changing the length of a window never entered records no usage either")
    func lengthOfUnenteredWindowRecordsNothing() {
        var window = sample(anchor: editorTestNow.addingTimeInterval(7_200), usedAt: ManualWindow.neverEntered)
        ManualWindowEdit.applyPreset(.sevenDays, to: &window, now: editorTestNow)
        #expect(window.periodSeconds == WindowLength.sevenDays.periodSeconds)
        #expect(window.hasEnteredUsage == false)
    }

    @Test("Entering a usage confirms a suggested schedule")
    func enteringUsageConfirmsTheSchedule() {
        var window = sample(anchor: editorTestNow.addingTimeInterval(7_200), usedAt: ManualWindow.neverEntered)
        window.scheduleIsPlaceholder = true
        ManualWindowEdit.setUsed(0, on: &window, now: editorTestNow)
        #expect(window.hasEnteredUsage)
        #expect(window.scheduleIsPlaceholder == false)
    }

    @Test("Choosing the reset that a suggested schedule already has confirms it, without recording usage")
    func choosingTheSuggestedResetConfirmsTheSchedule() {
        var window = sample(anchor: editorTestNow.addingTimeInterval(7_200), usedAt: ManualWindow.neverEntered)
        window.scheduleIsPlaceholder = true
        ManualWindowEdit.setNextReset(window.anchor, on: &window, now: editorTestNow)
        #expect(window.scheduleIsPlaceholder == false)
        #expect(window.hasEnteredUsage == false)
    }

    @Test("A suggested schedule stays a suggestion while only its length and its calendar choice change")
    func suggestionSurvivesOtherEdits() {
        var window = sample(anchor: editorTestNow.addingTimeInterval(7_200), usedAt: ManualWindow.neverEntered)
        window.scheduleIsPlaceholder = true
        ManualWindowEdit.applyPreset(.sevenDays, to: &window, now: editorTestNow)
        ManualWindowEdit.setFollowsCalendarMonth(true, on: &window, now: editorTestNow)
        #expect(window.scheduleIsPlaceholder)
    }

    @Test("A window without a name is shown as Window; a name is shown without surrounding spaces")
    func displayTitle() {
        #expect(ManualWindowEdit.displayTitle("  Gym limit ") == "Gym limit")
        #expect(ManualWindowEdit.displayTitle("   ") == "Window")
    }
}
