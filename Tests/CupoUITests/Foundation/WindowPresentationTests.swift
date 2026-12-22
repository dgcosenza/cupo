import Foundation
import SwiftUI
import Testing
import CupoCore
@testable import CupoUI

@Suite("Window presentation and accessibility text")
struct WindowPresentationTests {
    /// 12:53:00 in Buenos Aires on 11 October 2026: a whole minute, so that the resets offset from it are exact countdowns.
    static let now = Date(timeIntervalSince1970: 1_791_733_980)
    static let locale = Locale(identifier: "en_GB")

    /// A 5-hour window that resets `resetIn` seconds after `now`, or never when `resetIn` is `nil`.
    private func window(
        used: Double,
        resetIn: TimeInterval? = 14_700,
        title: String = "5-hour window",
        disabled: Bool = false,
        note: String? = nil
    ) -> QuotaWindow {
        QuotaWindow(
            id: "five_hour",
            kind: .fiveHour,
            title: title,
            usedFraction: used,
            resetsAt: resetIn.map { Self.now.addingTimeInterval($0) },
            duration: 18_000,
            isDisabled: disabled,
            note: note
        )
    }

    private func presentation(_ window: QuotaWindow, mode: UsageDisplayMode = .remaining,
                              locale: Locale = WindowPresentationTests.locale) -> WindowPresentation {
        WindowPresentation(window: window, mode: mode, locale: locale, now: Self.now)
    }

    @Test func remainingModeShowsTheLeftShareAndTheCountdown() {
        let shown = presentation(window(used: 0.22))
        #expect(shown.value == "78%")
        #expect(shown.caption == "left")
        #expect(shown.statusLine == "Resets in 4h 05m")
        #expect(shown.absoluteTime != nil)
        #expect(shown.accessibilityLabel == "5-hour window, 78 percent left, resets in 4 hours 5 minutes")
    }

    @Test func usedModeShowsTheUsedShare() {
        let shown = presentation(window(used: 0.22), mode: .used)
        #expect(shown.value == "22%")
        #expect(shown.caption == "used")
        #expect(shown.accessibilityLabel == "5-hour window, 22 percent used, resets in 4 hours 5 minutes")
    }

    @Test func anUnusedWindowReadsAsFullInEitherMode() {
        #expect(presentation(window(used: 0)).value == "100%")
        #expect(presentation(window(used: 0)).accessibilityLabel == "5-hour window, 100 percent left, resets in 4 hours 5 minutes")
        #expect(presentation(window(used: 0), mode: .used).value == "0%")
    }

    @Test func aFullyUsedWindowReadsAsEmptyInRemainingMode() {
        let remaining = presentation(window(used: 1))
        #expect(remaining.value == "0%")
        #expect(remaining.accessibilityLabel == "5-hour window, 0 percent left, resets in 4 hours 5 minutes")
        #expect(presentation(window(used: 1), mode: .used).value == "100%")
    }

    @Test func usageTooSmallToShowIsNotReadAsFull() {
        let remaining = presentation(window(used: 0.004))
        #expect(remaining.value == ">99%")
        #expect(remaining.accessibilityLabel == "5-hour window, more than 99 percent left, resets in 4 hours 5 minutes")
        let used = presentation(window(used: 0.004), mode: .used)
        #expect(used.value == "<1%")
        #expect(used.accessibilityLabel == "5-hour window, less than 1 percent used, resets in 4 hours 5 minutes")
    }

    @Test func theHeadlineFollowsSeverityInRemainingMode() {
        #expect(presentation(window(used: 0)).headlineColor == .green)
        #expect(presentation(window(used: 0.22)).headlineColor == .green)
        #expect(presentation(window(used: 0.64)).headlineColor == .yellow)
        #expect(presentation(window(used: 0.85)).headlineColor == .orange)
        #expect(presentation(window(used: 0.93)).headlineColor == .red)
        #expect(presentation(window(used: 0.99)).headlineColor == .red)
    }

    @Test func theHeadlineIsRedAndNeverGreenAtZeroLeft() {
        #expect(presentation(window(used: 1)).value == "0%")
        #expect(presentation(window(used: 1)).headlineColor == .red)
    }

    @Test func theHeadlineKeepsThePrimaryColourWhenItShowsTheUsedShare() {
        #expect(presentation(window(used: 0.22), mode: .used).headlineColor == .primary)
        #expect(presentation(window(used: 1), mode: .used).headlineColor == .primary)
    }

    @Test func aDisabledOrUnreadWindowKeepsThePrimaryHeadlineColour() {
        #expect(presentation(window(used: 0.4, disabled: true)).headlineColor == .primary)
        #expect(presentation(window(used: 0.7, resetIn: -60)).headlineColor == .primary)
    }

    @Test func theGaugeFollowsSeverityInRemainingMode() {
        #expect(presentation(window(used: 0)).gaugeColor == .green)
        #expect(presentation(window(used: 0.22)).gaugeColor == .green)
        #expect(presentation(window(used: 0.64)).gaugeColor == .yellow)
        #expect(presentation(window(used: 0.85)).gaugeColor == .orange)
        #expect(presentation(window(used: 0.93)).gaugeColor == .red)
        #expect(presentation(window(used: 0.99)).gaugeColor == .red)
    }

    @Test func theGaugeIsRedAtZeroLeft() {
        #expect(presentation(window(used: 1)).gaugeColor == .red)
    }

    @Test func theGaugeKeepsTheSeverityWhenItShowsTheUsedShare() {
        #expect(presentation(window(used: 1), mode: .used).gaugeColor == SeverityStyle.color(for: .exhausted))
        #expect(presentation(window(used: 0.22), mode: .used).gaugeColor
            == SeverityStyle.color(for: Severity(usedFraction: 0.22)))
    }

    @Test func aDisabledOrUnreadWindowHasASecondaryGauge() {
        #expect(presentation(window(used: 0.4, disabled: true)).gaugeColor == .secondary)
        #expect(presentation(window(used: 0.7, resetIn: -60)).gaugeColor == .secondary)
    }

    @Test func theGaugeDrawsTheShareLeftInTheRemainingMode() {
        #expect(presentation(window(used: 0.25)).gaugeFraction == 0.75)
        #expect(presentation(window(used: 0)).gaugeFraction == 1)
        #expect(presentation(window(used: 1)).gaugeFraction == 0)
    }

    @Test func theGaugeDrawsTheUsedShareInTheUsedMode() {
        #expect(presentation(window(used: 0.25), mode: .used).gaugeFraction == 0.25)
        #expect(presentation(window(used: 1), mode: .used).gaugeFraction == 1)
    }

    @Test func anUnreadWindowDrawsNoGauge() {
        #expect(presentation(window(used: 0.7, resetIn: -60)).gaugeFraction == 0)
    }

    @Test func aDisabledWindowDrawsItsFadedShareLeft() {
        // A disabled window keeps a faded gauge, as it always has; the share follows the display mode like any other.
        #expect(presentation(window(used: 0.4, disabled: true)).gaugeFraction == 0.6)
    }

    @Test func onlyTheExhaustedRemainingGaugePaintsItsTrack() {
        #expect(presentation(window(used: 1)).gaugeTrackColor == .red)
        #expect(presentation(window(used: 0.5)).gaugeTrackColor == nil)
        #expect(presentation(window(used: 1), mode: .used).gaugeTrackColor == nil)
        #expect(presentation(window(used: 0.4, disabled: true)).gaugeTrackColor == nil)
    }

    @Test func aDisabledWindowShowsADashWithoutACaption() {
        // A disabled window has no number, so neither "100% left" nor a percentage is ever drawn for it.
        let shown = presentation(window(used: 0.4, disabled: true))
        #expect(shown.value == "—")
        #expect(shown.caption.isEmpty)
        #expect(presentation(window(used: 0.4, disabled: true), mode: .used).value == "—")
    }

    @Test func aDisabledWindowSaysItIsNotApplicableInsteadOfGivingAPercentage() {
        let shown = presentation(window(used: 0, disabled: true))
        #expect(shown.isDisabled)
        #expect(shown.statusLine == "Not applicable right now")
        #expect(shown.accessibilityLabel == "5-hour window, not applicable right now")
        #expect(shown.accessibilityLabel.contains("percent") == false)
    }

    @Test func aDisabledWindowWithoutAResetTimeShowsItsNote() {
        let shown = presentation(window(used: 0, resetIn: nil, disabled: true, note: "Not part of your plan"))
        #expect(shown.statusLine == "Not part of your plan")
        #expect(shown.accessibilityLabel == "5-hour window, Not part of your plan")
    }

    @Test func aDisabledWindowWithAResetTimeIgnoresItsNote() {
        let shown = presentation(window(used: 0, disabled: true, note: "Not part of your plan"))
        #expect(shown.statusLine == "Not applicable right now")
    }

    @Test func anUnstartedWindowShowsItsNoteInPlaceOfAResetLine() {
        let shown = presentation(window(used: 0, resetIn: nil, note: "Starts with your next message"))
        #expect(shown.statusLine == "Starts with your next message")
        #expect(shown.absoluteTime == nil)
        #expect(shown.accessibilityLabel == "5-hour window, 100 percent left, Starts with your next message")
    }

    @Test func aWindowWithUsageAndNoResetTimeSaysTheResetIsUnknown() {
        let shown = presentation(window(used: 0.5, resetIn: nil))
        #expect(shown.statusLine == "Reset time unknown")
        #expect(shown.absoluteTime == nil)
        #expect(shown.accessibilityLabel == "5-hour window, 50 percent left, Reset time unknown")
    }

    @Test func anUnusedWindowWithNoResetTimeStartsWithTheNextRequest() {
        let shown = presentation(window(used: 0, resetIn: nil))
        #expect(shown.statusLine == "Starts with your next request")
    }

    @Test func aResetThatPassedIsShownAsAWindowWithoutACurrentReading() {
        // Once a reset has passed, the reading is outdated: the window reads as unknown, never as 100% left.
        let shown = presentation(window(used: 0.7, resetIn: -60))
        #expect(shown.hasReading == false)
        #expect(shown.value == "—")
        #expect(shown.caption.isEmpty)
        #expect(shown.usedFraction == 0)
        #expect(shown.statusLine == "Reset since the last reading")
        #expect(shown.resetLine == nil)
        #expect(shown.absoluteTime == nil)
        #expect(shown.accessibilityLabel == "5-hour window, Reset since the last reading")
    }

    @Test func aLongTitleIsCarriedThroughToTheLabel() {
        let title = "Claude and GPT models, shared weekly allowance"
        let shown = presentation(window(used: 0.61, title: title))
        #expect(shown.title == title)
        #expect(shown.accessibilityLabel.hasPrefix(title + ", 39 percent left"))
    }

    @Test func theHeadlineIsReadAsASpokenNumber() {
        #expect(WindowPresentation.spokenNumber("78%") == "78")
        #expect(WindowPresentation.spokenNumber("100%") == "100")
        #expect(WindowPresentation.spokenNumber("0%") == "0")
        #expect(WindowPresentation.spokenNumber("<1%") == "less than 1")
        #expect(WindowPresentation.spokenNumber(">99%") == "more than 99")
    }

    @Test func aWindowWithAResetAheadThatIsNotDisabledCountsDown() {
        #expect(WindowPresentation.drivesCountdown(window(used: 0.2)))
    }

    @Test func aDisabledWindowDoesNotCountDown() {
        #expect(!WindowPresentation.drivesCountdown(window(used: 0.2, disabled: true)))
    }

    @Test func aWindowWithoutAResetTimeDoesNotCountDown() {
        #expect(!WindowPresentation.drivesCountdown(window(used: 0.2, resetIn: nil)))
    }

    @Test func theClockTimeFollowsTheChosenClockFormat() {
        // The same reset, written for the user’s two clock choices on an English locale.
        let reset = window(used: 0.22, resetIn: 14_700)
        let twentyFour = presentation(reset, locale: ClockFormat.twentyFourHour.locale(from: Locale(identifier: "en_US")))
        let twelve = presentation(reset, locale: ClockFormat.twelveHour.locale(from: Locale(identifier: "en_US")))
        #expect(twentyFour.absoluteTime != twelve.absoluteTime)
        #expect(twentyFour.absoluteTime?.contains("AM") == false)
        #expect(twentyFour.absoluteTime?.contains("PM") == false)
        #expect(twelve.absoluteTime?.contains("AM") == true || twelve.absoluteTime?.contains("PM") == true)
    }

    /// The gauge’s ring and numeral are redrawn only when these inputs change, so a countdown tick must leave them alone
    /// and change only the reset line.
    @Test func onlyTheCountdownChangesBetweenTicksBeforeTheReset() {
        let early = presentation(window(used: 0.22))
        let later = WindowPresentation(window: window(used: 0.22), mode: .remaining, locale: Self.locale,
                                       now: Self.now.addingTimeInterval(30))
        #expect(early.value == later.value)
        #expect(early.caption == later.caption)
        #expect(early.usedFraction == later.usedFraction)
        #expect(early.isDisabled == later.isDisabled)
        #expect(early.statusLine != later.statusLine)
    }

    @Test func theCountdownDoesNotDependOnTheLocale() {
        // The clock time follows the locale; the countdown does not, so both locales read the same line.
        let english = WindowPresentation(window: window(used: 0.22), mode: .remaining,
                                         locale: Locale(identifier: "en_US"), now: Self.now)
        let spanish = WindowPresentation(window: window(used: 0.22), mode: .remaining,
                                         locale: Locale(identifier: "es_AR"), now: Self.now)
        #expect(english.value == "78%")
        #expect(english.statusLine == "Resets in 4h 05m")
        #expect(english.statusLine == spanish.statusLine)
    }

    @Test func aDisabledWindowHasNoAbsoluteResetTimeEvenWithAResetAhead() {
        // A disabled window has a reset time in the reading, but its line is "Not applicable right now", so no clock time
        // is written under it in a gauge or a row.
        let shown = presentation(window(used: 0.4, disabled: true))
        #expect(shown.statusLine == "Not applicable right now")
        #expect(shown.absoluteTime == nil)
        #expect(presentation(window(used: 0.4)).absoluteTime != nil)
    }

    @Test func aDisabledRowsTextIsFadedToTheSameLevelAsItsGauge() {
        // The row’s bar fades itself, so the text must fade to the same level rather than to a product of the two.
        #expect(WindowRowView.textOpacity(presentation(window(used: 0.4, disabled: true))) == Theme.disabledWindowOpacity)
        #expect(WindowRowView.textOpacity(presentation(window(used: 0.4))) == 1)
    }
}
