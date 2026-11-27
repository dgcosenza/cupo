import Foundation
import Testing
@testable import CupoCore

@Suite struct PercentFormatterTests {
    @Test func theExactEndsOfTheScaleAreShownAsSuch() {
        #expect(PercentFormatter.percent(0) == "0%")
        #expect(PercentFormatter.percent(1) == "100%")
    }

    @Test func valuesRoundToWholePercentages() {
        #expect(PercentFormatter.percent(0.37) == "37%")
        #expect(PercentFormatter.percent(0.01) == "1%")
        #expect(PercentFormatter.percent(0.994) == "99%")
        #expect(PercentFormatter.percent(0.60) == "60%")
    }

    @Test func aNonZeroValueNeverShowsAsZero() {
        // Below half a percent rounds to 0, so it is shown as "<1%".
        #expect(PercentFormatter.percent(0.004) == "<1%")
        #expect(PercentFormatter.percent(0.0001) == "<1%")
        // Exactly half a percent rounds away from zero to 1%.
        #expect(PercentFormatter.percent(0.005) == "1%")
    }

    @Test func aNonFullValueNeverShowsAsHundred() {
        // 99.5% and above would round to 100%, so they are shown as ">99%".
        #expect(PercentFormatter.percent(0.995) == ">99%")
        #expect(PercentFormatter.percent(0.996) == ">99%")
        #expect(PercentFormatter.percent(0.9999) == ">99%")
    }

    @Test func outOfRangeValuesAreClampedFirst() {
        #expect(PercentFormatter.percent(-0.2) == "0%")
        #expect(PercentFormatter.percent(1.5) == "100%")
        #expect(PercentFormatter.percent(.nan) == "0%")
        #expect(PercentFormatter.percent(.infinity) == "100%")
        #expect(PercentFormatter.percent(-.infinity) == "0%")
    }

    @Test func headlineInRemainingModeShowsWhatIsLeft() {
        let window = PresentationFixture.window(used: 0.22)
        let headline = PercentFormatter.headline(for: window, mode: .remaining)
        #expect(headline.value == "78%")
        #expect(headline.caption == "left")
    }

    @Test func headlineInUsedModeShowsWhatIsUsed() {
        let window = PresentationFixture.window(used: 0.22)
        let headline = PercentFormatter.headline(for: window, mode: .used)
        #expect(headline.value == "22%")
        #expect(headline.caption == "used")
    }

    @Test func headlineUsesTheSameEdgeRules() {
        // Half a percent used leaves 99.5% remaining, which must not read as 100%.
        let almostUnused = PresentationFixture.window(used: 0.005)
        #expect(PercentFormatter.headline(for: almostUnused, mode: .remaining).value == ">99%")
        let exhausted = PresentationFixture.window(used: 1)
        #expect(PercentFormatter.headline(for: exhausted, mode: .remaining).value == "0%")
        let untouched = PresentationFixture.window(used: 0)
        #expect(PercentFormatter.headline(for: untouched, mode: .remaining).value == "100%")
    }

    @Test func aWindowWithAnyUsageNeverReadsAsFullLeft() {
        // 1 - 1e-17 is exactly 1 in double precision, so a plain subtraction would show "100%" left.
        let barelyUsed = PresentationFixture.window(used: 1e-17)
        #expect(PercentFormatter.headline(for: barelyUsed, mode: .remaining).value == ">99%")
        let untouched = PresentationFixture.window(used: 0)
        #expect(PercentFormatter.headline(for: untouched, mode: .remaining).value == "100%")
    }

    @Test func aDisabledWindowHasNoNumberOrCaptionInEitherMode() {
        // A disabled window’s usage is not a reading, so a dimmed "100% left" is never shown for it.
        let untouched = PresentationFixture.window(used: 0, disabled: true)
        let remaining = PercentFormatter.headline(for: untouched, mode: .remaining)
        #expect(remaining.value == "—")
        #expect(remaining.caption == "")
        let used = PercentFormatter.headline(for: untouched, mode: .used)
        #expect(used.value == "—")
        #expect(used.caption == "")
    }

    @Test func aDisabledWindowIgnoresItsUsage() {
        let heavy = PresentationFixture.window(used: 0.9, disabled: true)
        #expect(PercentFormatter.headline(for: heavy, mode: .remaining).value == "—")
        #expect(PercentFormatter.headline(for: heavy, mode: .used).value == "—")
    }
}
