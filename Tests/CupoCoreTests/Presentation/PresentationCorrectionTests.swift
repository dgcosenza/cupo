import Foundation
import Testing
@testable import CupoCore

/// Corrections from the release review: an unused window, a timestamp from a clock set back, and the standard windows (F5, F15, F18).
@Suite struct PresentationCorrectionTests {
    private let now = PinnedFormatting.date(2026, 10, 11, 15, 0)

    @Test func aWindowThatHasNotStartedSaysNothingIsUsedYet() {
        let unused = PresentationFixture.window(used: 0, resetsAt: nil)
        var notStarted = unused
        notStarted.note = WindowNotes.notStarted

        let forecast = Forecast.make(window: notStarted, history: [], now: now)

        #expect(forecast.notStarted)
        #expect(forecast.summary(now: now) == "Nothing used yet")
    }

    @Test func aWindowWithUnknownResetAndNoNoteStillSaysNotEnoughHistory() {
        let unknown = PresentationFixture.window(used: 0, resetsAt: nil)

        let forecast = Forecast.make(window: unknown, history: [], now: now)

        #expect(!forecast.notStarted)
        #expect(forecast.summary(now: now) == "Not enough history to forecast yet")
    }

    @Test func aDisabledWindowIsNeverDescribedAsNotStarted() {
        var disabled = PresentationFixture.window(used: 0, resetsAt: nil, disabled: true)
        disabled.note = WindowNotes.notStarted

        #expect(!Forecast.make(window: disabled, history: [], now: now).notStarted)
    }

    @Test func aTimestampAMinuteOrMoreAheadOfTheClockHasAnUnknownAge() {
        #expect(AgeFormatter.string(since: now.addingTimeInterval(90), now: now) == "an unknown time ago")
        #expect(AgeFormatter.string(since: now.addingTimeInterval(3_600), now: now) == "an unknown time ago")
    }

    @Test func aTimestampJustAheadOfTheClockIsStillJustNow() {
        #expect(AgeFormatter.string(since: now.addingTimeInterval(59), now: now) == "just now")
    }

    @Test func theStandardWindowsMatchTheTableInTheProviderSpecification() {
        // docs/PROVIDERS.md: id, kind, title and duration of each standard window.
        #expect(StandardWindow.fiveHour.id == "five_hour")
        #expect(StandardWindow.fiveHour.kind == .fiveHour)
        #expect(StandardWindow.fiveHour.title == "5-hour window")
        #expect(StandardWindow.fiveHour.duration == 18_000)

        #expect(StandardWindow.weekly.id == "weekly")
        #expect(StandardWindow.weekly.kind == .weekly)
        #expect(StandardWindow.weekly.title == "Weekly")
        #expect(StandardWindow.weekly.duration == 604_800)

        #expect(StandardWindow.daily.id == "daily")
        #expect(StandardWindow.daily.kind == .daily)
        #expect(StandardWindow.daily.title == "Daily")
        #expect(StandardWindow.daily.duration == 86_400)

        #expect(StandardWindow.monthly.id == "monthly")
        #expect(StandardWindow.monthly.kind == .monthly)
        #expect(StandardWindow.monthly.title == "Monthly")
        #expect(StandardWindow.monthly.duration == 2_592_000)
    }

    @Test func theSharedNotesAreTheSpecifiedSentences() {
        #expect(WindowNotes.notStarted == "Starts with your next request")
        #expect(WindowNotes.disabled == "Not applicable right now")
    }
}
