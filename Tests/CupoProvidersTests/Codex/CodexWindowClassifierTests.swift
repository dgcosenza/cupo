import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Classification of Codex windows by their length: identity, title, duration, order, duplicates and the not-started rule.
@Suite struct CodexWindowClassifierTests {
    private let resetAt = Date(timeIntervalSince1970: 1_791_751_107)
    private let now = TestEnvironment.referenceNow

    private func report(_ used: Double, length: Double?, resetsAt: Date? = nil) -> CodexWindowReport {
        CodexWindowReport(usedPercent: used, lengthSeconds: length, resetsAt: resetsAt)
    }

    @Test func fiveHourLengthGetsTheStandardFiveHourIdentity() {
        let windows = CodexWindowClassifier.windows(primary: report(22, length: 18_000, resetsAt: resetAt), secondary: nil, now: now)
        #expect(windows == [
            QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.22, resetsAt: resetAt, duration: 18_000),
        ])
    }

    @Test func weeklyLengthGetsTheStandardWeeklyIdentity() {
        let windows = CodexWindowClassifier.windows(primary: nil, secondary: report(11, length: 604_800), now: now)
        #expect(windows == [
            QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.11, duration: 604_800),
        ])
    }

    @Test func dailyLengthGetsTheStandardDailyIdentity() {
        let windows = CodexWindowClassifier.windows(primary: report(5, length: 86_400), secondary: nil, now: now)
        #expect(windows == [
            QuotaWindow(id: "daily", kind: .daily, title: "Daily", usedFraction: 0.05, duration: 86_400),
        ])
    }

    @Test func windowsAreClassifiedByLengthWhenTheSlotsAreSwapped() {
        let normal = CodexWindowClassifier.windows(
            primary: report(22, length: 18_000, resetsAt: resetAt),
            secondary: report(11, length: 604_800, resetsAt: Date(timeIntervalSince1970: 1_792_295_866)),
            now: now
        )
        let swapped = CodexWindowClassifier.windows(
            primary: report(11, length: 604_800, resetsAt: Date(timeIntervalSince1970: 1_792_295_866)),
            secondary: report(22, length: 18_000, resetsAt: resetAt),
            now: now
        )
        #expect(swapped == normal)
        #expect(swapped.map(\.id) == ["five_hour", "weekly"])
        #expect(swapped[0].usedFraction == 0.22)
        #expect(swapped[1].usedFraction == 0.11)
    }

    @Test func otherLengthsAreCustomAndNamedByTheirLength() {
        let hour = CodexWindowClassifier.window(report(10, length: 3_600), defaultLength: 18_000, now: now)
        #expect(hour.id == "window_3600")
        #expect(hour.kind == .custom)
        #expect(hour.title == "1-hour window")
        #expect(hour.duration == 3_600)

        let twoHours = CodexWindowClassifier.window(report(10, length: 7_200), defaultLength: 18_000, now: now)
        #expect(twoHours.title == "2-hour window")

        let fractionalHours = CodexWindowClassifier.window(report(10, length: 5_400), defaultLength: 18_000, now: now)
        #expect(fractionalHours.id == "window_5400")
        #expect(fractionalHours.title == "1.5-hour window")

        let twentyFiveHours = CodexWindowClassifier.window(report(10, length: 90_000), defaultLength: 18_000, now: now)
        #expect(twentyFiveHours.title == "25-hour window")
    }

    @Test func wholeNumbersOfDaysAreNamedInDays() {
        let twoDays = CodexWindowClassifier.window(report(20, length: 172_800), defaultLength: 18_000, now: now)
        #expect(twoDays.id == "window_172800")
        #expect(twoDays.kind == .custom)
        #expect(twoDays.title == "2-day window")
        #expect(twoDays.duration == 172_800)

        let thirtyDays = CodexWindowClassifier.window(report(3, length: 2_592_000), defaultLength: 18_000, now: now)
        #expect(thirtyDays.id == "window_2592000")
        #expect(thirtyDays.title == "30-day window")
    }

    @Test func missingLengthTakesThePositionDefault() {
        let primary = CodexWindowClassifier.windows(primary: report(30, length: nil), secondary: nil, now: now)
        #expect(primary.map(\.id) == ["five_hour"])
        #expect(primary[0].duration == 18_000)

        let secondary = CodexWindowClassifier.windows(primary: nil, secondary: report(30, length: nil), now: now)
        #expect(secondary.map(\.id) == ["weekly"])
        #expect(secondary[0].duration == 604_800)
    }

    @Test func idsAppearOnceAndTheFirstWindowWins() {
        let windows = CodexWindowClassifier.windows(
            primary: report(10, length: 18_000),
            secondary: report(90, length: 18_000),
            now: now
        )
        #expect(windows.count == 1)
        #expect(windows[0].id == "five_hour")
        #expect(windows[0].usedFraction == 0.10)
    }

    @Test func windowsAreOrderedByKindWhateverTheirSlots() {
        let windows = CodexWindowClassifier.windows(
            primary: report(10, length: 3_600),
            secondary: report(20, length: 604_800),
            now: now
        )
        #expect(windows.map(\.kind) == [.weekly, .custom])
    }

    @Test func usedPercentIsConvertedToAFractionAndClamped() {
        let over = CodexWindowClassifier.window(report(150, length: 18_000), defaultLength: 18_000, now: now)
        #expect(over.usedFraction == 1)
        let under = CodexWindowClassifier.window(report(-5, length: 18_000), defaultLength: 18_000, now: now)
        #expect(under.usedFraction == 0)
        let whole = CodexWindowClassifier.window(report(100, length: 18_000), defaultLength: 18_000, now: now)
        #expect(whole.usedFraction == 1)
        let half = CodexWindowClassifier.window(report(0.5, length: 18_000), defaultLength: 18_000, now: now)
        #expect(half.usedFraction == 0.005)
    }

    @Test func resetInstantIsCarriedThroughEvenWhenItIsInThePast() {
        let past = Date(timeIntervalSince1970: 1_000)
        let window = CodexWindowClassifier.window(report(40, length: 18_000, resetsAt: past), defaultLength: 18_000, now: now)
        #expect(window.resetsAt == past)
    }

    @Test func hugeLengthsNeverTrap() {
        let window = CodexWindowClassifier.window(report(10, length: 1e300), defaultLength: 18_000, now: now)
        #expect(window.kind == .custom)
        #expect(window.id.hasPrefix("window_"))
        #expect(window.duration == 1e300)
    }

    @Test func statedLengthOutranksADefaultedOneThatClassifiesTheSame() {
        let windows = CodexWindowClassifier.windows(
            primary: report(10, length: nil),
            secondary: report(90, length: 18_000),
            now: now
        )
        #expect(windows == [
            QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.90, duration: 18_000),
        ])
    }

    @Test func statedLengthIsKeptWhenBothWindowsStateTheSameLength() {
        let windows = CodexWindowClassifier.windows(
            primary: report(10, length: 604_800),
            secondary: report(90, length: 604_800),
            now: now
        )
        #expect(windows.map(\.usedFraction) == [0.10])
    }

    // MARK: Windows that have not started (P11.4)

    @Test func anUnusedWindowWhoseResetIsOneWindowAwayHasNoResetAndSaysItStartsWithTheNextRequest() {
        let window = CodexWindowClassifier.window(
            report(0, length: 18_000, resetsAt: now.addingTimeInterval(18_000)), defaultLength: 18_000, now: now
        )
        #expect(window.resetsAt == nil)
        #expect(window.note == WindowNotes.notStarted)
        #expect(window.duration == 18_000)
        #expect(window.usedFraction == 0)
        #expect(window.reading == .current)
    }

    @Test func theResetOfAnUnstartedWindowIsNotAResetTimeAtAnyRefresh() {
        // The service answers each refresh with a reset one window after that refresh: the owner saw it slide by a minute each time.
        let first = CodexWindowClassifier.window(
            report(0, length: 18_000, resetsAt: now.addingTimeInterval(18_000)), defaultLength: 18_000, now: now
        )
        let later = now.addingTimeInterval(240)
        let second = CodexWindowClassifier.window(
            report(0, length: 18_000, resetsAt: later.addingTimeInterval(18_000)), defaultLength: 18_000, now: later
        )
        #expect(first.resetsAt == nil)
        #expect(second.resetsAt == nil)
        #expect(second.note == WindowNotes.notStarted)
    }

    @Test func aResetWithinSixtySecondsOfAWholeWindowStillMeansNotStarted() {
        let early = CodexWindowClassifier.window(
            report(0, length: 18_000, resetsAt: now.addingTimeInterval(18_000 - 60)), defaultLength: 18_000, now: now
        )
        let late = CodexWindowClassifier.window(
            report(0, length: 18_000, resetsAt: now.addingTimeInterval(18_000 + 60)), defaultLength: 18_000, now: now
        )
        #expect(early.resetsAt == nil)
        #expect(late.resetsAt == nil)
        #expect(late.note == WindowNotes.notStarted)
    }

    @Test func aResetMoreThanSixtySecondsFromAWholeWindowKeepsItsReset() {
        let late = now.addingTimeInterval(18_000 + 61)
        let window = CodexWindowClassifier.window(
            report(0, length: 18_000, resetsAt: late), defaultLength: 18_000, now: now
        )
        #expect(window.resetsAt == late)
        #expect(window.note == nil)
    }

    @Test func aUsedWindowKeepsItsResetEvenWhenItIsAWholeWindowAway() {
        let reset = now.addingTimeInterval(18_000)
        let window = CodexWindowClassifier.window(report(1, length: 18_000, resetsAt: reset), defaultLength: 18_000, now: now)
        #expect(window.resetsAt == reset)
        #expect(window.note == nil)
    }

    @Test func anUnusedWindowWhoseResetIsSoonerThanAWholeWindowKeepsItsReset() {
        let reset = now.addingTimeInterval(3_600)
        let window = CodexWindowClassifier.window(report(0, length: 18_000, resetsAt: reset), defaultLength: 18_000, now: now)
        #expect(window.resetsAt == reset)
        #expect(window.note == nil)
    }

    @Test func anUnusedWeeklyWindowWhoseResetIsAWeekAwayHasNoReset() {
        let windows = CodexWindowClassifier.windows(
            primary: nil,
            secondary: report(0, length: 604_800, resetsAt: now.addingTimeInterval(604_800)),
            now: now
        )
        #expect(windows.map(\.id) == ["weekly"])
        #expect(windows[0].resetsAt == nil)
        #expect(windows[0].note == WindowNotes.notStarted)
    }

    @Test func anUnusedCustomWindowWhoseResetIsOneWindowAwayHasNoReset() {
        let window = CodexWindowClassifier.window(
            report(0, length: 3_600, resetsAt: now.addingTimeInterval(3_600)), defaultLength: 18_000, now: now
        )
        #expect(window.title == "1-hour window")
        #expect(window.resetsAt == nil)
        #expect(window.note == WindowNotes.notStarted)
    }

    @Test func aWindowWithoutAnyResetTimeCarriesNoNote() {
        let window = CodexWindowClassifier.window(report(0, length: 18_000), defaultLength: 18_000, now: now)
        #expect(window.resetsAt == nil)
        #expect(window.note == nil)
    }

    @Test func theNotStartedRuleIsDecidedByTheMeasuredLengthNotTheSlot() {
        // A stated length of one hour, reported in the primary slot, is not a five-hour window: its reset is one hour away.
        let window = CodexWindowClassifier.window(
            report(0, length: 3_600, resetsAt: now.addingTimeInterval(18_000)), defaultLength: 18_000, now: now
        )
        #expect(window.resetsAt == now.addingTimeInterval(18_000))
        #expect(window.note == nil)
    }
}
