import Foundation
import Testing
@testable import CupoCore

/// Forecast numbers are worked out by hand in the comments; the reading is taken at `now`, a fixed instant.
@Suite struct ForecastTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// A five-hour window of 18,000 s that resets `resetsIn` seconds after `now`.
    private func window(used: Double, resetsIn: TimeInterval?, duration: TimeInterval? = 18_000,
                        id: String = "five_hour") -> QuotaWindow {
        PresentationFixture.window(id: id, used: used, resetsAt: resetsIn.map { now.addingTimeInterval($0) },
                                   duration: duration)
    }

    /// A sample of a window `secondsAgo` before `now`, in the period that resets `resetsIn` seconds after `now`.
    private func sample(_ used: Double, secondsAgo: TimeInterval, resetsIn: TimeInterval = 7_200,
                        id: String = "five_hour") -> HistoryPoint {
        HistoryPoint(windowID: id, timestamp: now.addingTimeInterval(-secondsAgo), usedFraction: used,
                     resetsAt: now.addingTimeInterval(resetsIn))
    }

    private func approx(_ value: Double?, _ expected: Double) -> Bool {
        guard let value else { return false }
        return abs(value - expected) < 1e-9
    }

    private func closeDate(_ value: Date?, _ expected: Date) -> Bool {
        guard let value else { return false }
        return abs(value.timeIntervalSince(expected)) < 1
    }

    @Test func onTrackWhenTheProjectionStaysBelowEightyFivePercent() {
        // Used 40% now and 20% an hour ago: 20 points an hour. Two hours remain, so 40% + 20% x 2 = 80% at the reset.
        let forecast = Forecast.make(window: window(used: 0.40, resetsIn: 7_200),
                                     history: [sample(0.20, secondsAgo: 3_600)], now: now)
        #expect(forecast.outlook == .onTrack)
        #expect(approx(forecast.burnPerHour, 0.20))
        #expect(approx(forecast.projectedUsedAtReset, 0.80))
        #expect(forecast.runsOutAt == nil)
        // 7,200 of 18,000 seconds remain, so 60% of the window has elapsed.
        #expect(approx(forecast.elapsedFraction, 0.60))
    }

    @Test func tightFromEightyFivePercentAtTheProjectedReset() {
        // Used 55% now and 25% thirty minutes ago: 0.30 over 0.5 h is 60% an hour. Half an hour remains:
        // 55% + 60% x 0.5 = 85%, which is exactly the tight boundary.
        let forecast = Forecast.make(window: window(used: 0.55, resetsIn: 1_800),
                                     history: [sample(0.25, secondsAgo: 1_800, resetsIn: 1_800)], now: now)
        #expect(forecast.outlook == .tight)
        #expect(approx(forecast.projectedUsedAtReset, 0.85))
        #expect(approx(forecast.elapsedFraction, 0.90))
    }

    @Test func justBelowEightyFivePercentIsOnTrack() {
        // Used 54.9% with the same history: rate 0.598 an hour; 0.549 + 0.598 x 0.5 = 0.848 at the reset.
        let forecast = Forecast.make(window: window(used: 0.549, resetsIn: 1_800),
                                     history: [sample(0.25, secondsAgo: 1_800, resetsIn: 1_800)], now: now)
        #expect(forecast.outlook == .onTrack)
        #expect(approx(forecast.projectedUsedAtReset, 0.848))
    }

    @Test func willRunOutWhenThePaceReachesTheLimitBeforeTheReset() {
        // Used 60% now and 20% an hour ago: 0.40 an hour. Two hours remain: 60% + 40% x 2 = 140% at the reset.
        // The limit is reached after (1 - 0.60) / 0.40 = 1 hour.
        let forecast = Forecast.make(window: window(used: 0.60, resetsIn: 7_200),
                                     history: [sample(0.20, secondsAgo: 3_600)], now: now)
        #expect(forecast.outlook == .willRunOut)
        #expect(approx(forecast.burnPerHour, 0.40))
        #expect(approx(forecast.projectedUsedAtReset, 1.40))
        #expect(closeDate(forecast.runsOutAt, now.addingTimeInterval(3_600)))
        #expect(approx(forecast.elapsedFraction, 0.60))
    }

    @Test func idleWhenUsageHasNotMovedOrHasFallen() {
        // Still at 40% after an hour at 40%: no burn.
        let flat = Forecast.make(window: window(used: 0.40, resetsIn: 7_200),
                                 history: [sample(0.40, secondsAgo: 3_600)], now: now)
        #expect(flat.outlook == .idle)
        #expect(flat.burnPerHour == 0)
        #expect(approx(flat.projectedUsedAtReset, 0.40))
        // Usage fell from 50% to 40% (a correction by the provider): the burn is clamped to zero, never negative.
        let fell = Forecast.make(window: window(used: 0.40, resetsIn: 7_200),
                                 history: [sample(0.50, secondsAgo: 3_600)], now: now)
        #expect(fell.outlook == .idle)
        #expect(fell.burnPerHour == 0)
    }

    @Test func exhaustedFromNinetyNinePointFivePercent() {
        let forecast = Forecast.make(window: window(used: 0.995, resetsIn: 7_200), history: [], now: now)
        #expect(forecast.outlook == .exhausted)
        #expect(approx(forecast.projectedUsedAtReset, 0.995))
        #expect(forecast.runsOutAt == nil)
        // Just below the threshold the history still decides: 0.994 + (0.994 - 0.20) x 2 is far past the limit.
        let nearly = Forecast.make(window: window(used: 0.994, resetsIn: 7_200),
                                   history: [sample(0.20, secondsAgo: 3_600)], now: now)
        #expect(nearly.outlook == .willRunOut)
    }

    @Test func notEnoughDataWithoutAnActiveReset() {
        let disabled = Forecast.make(
            window: PresentationFixture.window(used: 0.4, resetsAt: now.addingTimeInterval(7_200), disabled: true),
            history: [], now: now)
        let unknownReset = Forecast.make(window: window(used: 0.4, resetsIn: nil), history: [], now: now)
        let passedReset = Forecast.make(window: window(used: 0.4, resetsIn: -60), history: [], now: now)
        for forecast in [disabled, unknownReset, passedReset] {
            #expect(forecast.outlook == .notEnoughData)
            #expect(forecast.burnPerHour == nil)
            #expect(forecast.projectedUsedAtReset == nil)
            #expect(forecast.runsOutAt == nil)
        }
    }

    @Test func withoutSamplesTheAverageSinceTheWindowStartedIsUsed() {
        // 40% used, 3 hours into the 5-hour window (10,800 s of 18,000 s): 0.40 / 3 = 13.3% an hour.
        // Two hours remain: 0.40 + 0.133 x 2 = 0.667 at the reset, so on track.
        let forecast = Forecast.make(window: window(used: 0.40, resetsIn: 7_200), history: [], now: now)
        #expect(forecast.outlook == .onTrack)
        #expect(approx(forecast.burnPerHour, 0.40 / 3))
        #expect(approx(forecast.projectedUsedAtReset, 0.40 + 2 * (0.40 / 3)))
    }

    @Test func notEnoughDataUntilFivePercentOfTheWindowHasElapsed() {
        // Reset in 17,500 s: 500 s of 18,000 s (2.8%) has elapsed, so the average is not trusted.
        let early = Forecast.make(window: window(used: 0.01, resetsIn: 17_500), history: [], now: now)
        #expect(early.outlook == .notEnoughData)
        #expect(approx(early.elapsedFraction, 500.0 / 18_000))
        // Exactly 5% elapsed (900 s; reset in 17,100 s) is enough: 0.40 / (900 / 3,600) = 1.6 an hour.
        // Hours to reset 4.75, projected 0.40 + 1.6 x 4.75 = 8.0, so the limit is reached after 0.6 / 1.6 h.
        let atFivePercent = Forecast.make(window: window(used: 0.40, resetsIn: 17_100), history: [], now: now)
        #expect(atFivePercent.outlook == .willRunOut)
        #expect(approx(atFivePercent.burnPerHour, 1.6))
        #expect(closeDate(atFivePercent.runsOutAt, now.addingTimeInterval(1_350)))
    }

    @Test func samplesSpanningLessThanTenMinutesFallBackToTheAverage() {
        // The only earlier sample is 5 minutes old, which is too short to trust. The average since the start
        // (0.40 / 3 h) is used instead. A slope from those samples would have given 0.12 an hour.
        let forecast = Forecast.make(window: window(used: 0.40, resetsIn: 7_200),
                                     history: [sample(0.39, secondsAgo: 300)], now: now)
        #expect(forecast.outlook == .onTrack)
        #expect(approx(forecast.burnPerHour, 0.40 / 3))
    }

    @Test func samplesSpanningExactlyTenMinutesAreTrusted() {
        // 0.40 - 0.30 = 0.10 over 10 minutes is 0.6 an hour. Projected 0.40 + 0.6 x 2 = 1.6, so the limit is reached
        // after (1 - 0.40) / 0.6 = 1 hour.
        let forecast = Forecast.make(window: window(used: 0.40, resetsIn: 7_200),
                                     history: [sample(0.30, secondsAgo: 600)], now: now)
        #expect(forecast.outlook == .willRunOut)
        #expect(approx(forecast.burnPerHour, 0.6))
        #expect(closeDate(forecast.runsOutAt, now.addingTimeInterval(3_600)))
    }

    @Test func samplesFromAnotherPeriodOrAnotherWindowAreIgnored() {
        // A sample from the previous period (its reset 9,000 s away from this one) and one from another window.
        // Neither may feed the rate, so the average since the start (0.40 / 3 h) is used.
        let previousPeriod = HistoryPoint(windowID: "five_hour", timestamp: now.addingTimeInterval(-600),
                                          usedFraction: 0.05, resetsAt: now.addingTimeInterval(-1_800))
        let otherWindow = sample(0.05, secondsAgo: 600, id: "weekly")
        let forecast = Forecast.make(window: window(used: 0.40, resetsIn: 7_200),
                                     history: [previousPeriod, otherWindow], now: now)
        #expect(forecast.outlook == .onTrack)
        #expect(approx(forecast.burnPerHour, 0.40 / 3))
    }

    @Test func aSampleWithinTwoMinutesOfTheResetBelongsToThePeriod() {
        // Reset times 120 s apart still count as one period; 121 s apart do not.
        let near = HistoryPoint(windowID: "five_hour", timestamp: now.addingTimeInterval(-600),
                                usedFraction: 0.30, resetsAt: now.addingTimeInterval(7_320))
        let included = Forecast.make(window: window(used: 0.40, resetsIn: 7_200), history: [near], now: now)
        #expect(approx(included.burnPerHour, 0.6))

        let far = HistoryPoint(windowID: "five_hour", timestamp: now.addingTimeInterval(-600),
                               usedFraction: 0.30, resetsAt: now.addingTimeInterval(7_321))
        let excluded = Forecast.make(window: window(used: 0.40, resetsIn: 7_200), history: [far], now: now)
        #expect(approx(excluded.burnPerHour, 0.40 / 3))
    }

    @Test func withAnUnknownWindowLengthTheLookBackIsTwoHours() {
        // Samples 1 h 40 min and 1 h ago. The 2-hour look-back includes the older one:
        // (0.40 - 0.10) / (6,000 / 3,600 h) = 0.18 an hour. Two hours remain: 0.40 + 0.18 x 2 = 0.76.
        let forecast = Forecast.make(window: window(used: 0.40, resetsIn: 7_200, duration: nil),
                                     history: [sample(0.10, secondsAgo: 6_000), sample(0.20, secondsAgo: 3_600)],
                                     now: now)
        #expect(forecast.outlook == .onTrack)
        #expect(approx(forecast.burnPerHour, 0.18))
        #expect(approx(forecast.projectedUsedAtReset, 0.76))
        #expect(forecast.elapsedFraction == nil)
    }

    @Test func aWeeklyWindowLooksBackTwentyFourHours() {
        // The window resets in 3 days (72 h). Samples 20 h and 26 h ago: only the 20 h one is inside the 24 h look-back.
        // Rate: (0.30 - 0.10) / 20 h = 0.01 an hour. Projected: 0.30 + 0.01 x 72 = 1.02, so the limit is reached
        // after (1 - 0.30) / 0.01 = 70 hours, which is 252,000 s from now.
        let weekly = window(used: 0.30, resetsIn: 259_200, duration: 604_800, id: "weekly")
        let forecast = Forecast.make(
            window: weekly,
            history: [
                sample(0.10, secondsAgo: 72_000, resetsIn: 259_200, id: "weekly"),
                sample(0.02, secondsAgo: 93_600, resetsIn: 259_200, id: "weekly"),
            ],
            now: now
        )
        #expect(forecast.outlook == .willRunOut)
        #expect(approx(forecast.burnPerHour, 0.01))
        #expect(approx(forecast.projectedUsedAtReset, 1.02))
        #expect(closeDate(forecast.runsOutAt, now.addingTimeInterval(252_000)))
    }

    @Test func theLookBackIsAtLeastThirtyMinutes() {
        // A 30-minute window that resets in 15 minutes is half elapsed. The sample 1,900 s ago is outside the
        // 30-minute look-back; the one 1,500 s ago is inside. Rate: (0.40 - 0.20) / (1,500 / 3,600 h) = 0.48 an hour.
        // Projected: 0.40 + 0.48 x 0.25 h = 0.52.
        let short = Forecast.make(
            window: window(used: 0.40, resetsIn: 900, duration: 1_800),
            history: [sample(0.10, secondsAgo: 1_900, resetsIn: 900), sample(0.20, secondsAgo: 1_500, resetsIn: 900)],
            now: now
        )
        #expect(short.outlook == .onTrack)
        #expect(approx(short.burnPerHour, 0.48))
        #expect(approx(short.projectedUsedAtReset, 0.52))
        #expect(approx(short.elapsedFraction, 0.5))
    }

    @Test func impossibleWindowNumbersAreTreatedAsUnknown() {
        // A zero or infinite length is unknown: there is no elapsed time and no average since the start.
        let zeroLength = Forecast.make(window: window(used: 0.4, resetsIn: 7_200, duration: 0), history: [], now: now)
        #expect(zeroLength.outlook == .notEnoughData)
        #expect(zeroLength.elapsedFraction == nil)
        let infiniteLength = Forecast.make(window: window(used: 0.4, resetsIn: 7_200, duration: .infinity),
                                           history: [], now: now)
        #expect(infiniteLength.outlook == .notEnoughData)
        #expect(infiniteLength.elapsedFraction == nil)
        // Usage that is not a number counts as unused, which is idle once the average since the start is known.
        var corrupt = window(used: 0.4, resetsIn: 7_200)
        corrupt.usedFraction = .nan
        let notANumber = Forecast.make(window: corrupt, history: [], now: now)
        #expect(notANumber.outlook == .idle)
    }

    @Test func elapsedFractionIsClampedWhenTheResetIsBeyondTheWindow() {
        // A reset 20,000 s away is further than the 18,000 s window, so nothing has elapsed; the value is clamped to 0.
        let forecast = Forecast.make(window: window(used: 0.4, resetsIn: 20_000), history: [], now: now)
        #expect(approx(forecast.elapsedFraction, 0))
        #expect(forecast.outlook == .notEnoughData)
    }

    @Test func aNegativeOrNotANumberWindowLengthIsUnknown() {
        let negative = Forecast.make(window: window(used: 0.4, resetsIn: 7_200, duration: -18_000), history: [], now: now)
        #expect(negative.outlook == .notEnoughData)
        #expect(negative.elapsedFraction == nil)
        let notANumber = Forecast.make(window: window(used: 0.4, resetsIn: 7_200, duration: .nan), history: [], now: now)
        #expect(notANumber.outlook == .notEnoughData)
        #expect(notANumber.elapsedFraction == nil)
    }

    @Test func aSampleDatedAfterNowDoesNotChangeTheForecast() {
        // Only the sample an hour ago sets the rate (0.20 an hour); a reading dated in the future is not evidence.
        let future = HistoryPoint(windowID: "five_hour", timestamp: now.addingTimeInterval(60),
                                  usedFraction: 0.90, resetsAt: now.addingTimeInterval(7_200))
        let forecast = Forecast.make(window: window(used: 0.40, resetsIn: 7_200),
                                     history: [sample(0.20, secondsAgo: 3_600), future], now: now)
        #expect(forecast.outlook == .onTrack)
        #expect(approx(forecast.burnPerHour, 0.20))
    }

    @Test func aStaleReadingIsPlacedAtItsOwnInstantSoItsRateIsNotDiluted() {
        // Read an hour ago at 30% used, and 15% two hours ago. The window resets in two hours from now, so three hours
        // remained when it was read. Rate from the reading to the older sample: (0.30 - 0.15) / 1 h = 0.15 an hour.
        // Projected at the reset: 0.30 + 0.15 x 3 = 0.75. Without the reading’s instant the sample falls out of the
        // look-back and the average since the start (0.10 an hour) would be used.
        let forecast = Forecast.make(window: window(used: 0.30, resetsIn: 7_200),
                                     history: [sample(0.15, secondsAgo: 7_200)],
                                     now: now, readingDate: now.addingTimeInterval(-3_600))
        #expect(forecast.outlook == .onTrack)
        #expect(approx(forecast.burnPerHour, 0.15))
        #expect(approx(forecast.projectedUsedAtReset, 0.75))
    }

    @Test func aStaleReadingRunsOutFromItsOwnInstant() {
        // Read an hour ago at 60% used, and 20% two hours ago: 0.40 an hour. Three hours remained when it was read:
        // 0.60 + 0.40 x 3 = 1.80 at the reset, and the limit is reached one hour after the reading, which is now.
        let forecast = Forecast.make(window: window(used: 0.60, resetsIn: 7_200),
                                     history: [sample(0.20, secondsAgo: 7_200)],
                                     now: now, readingDate: now.addingTimeInterval(-3_600))
        #expect(forecast.outlook == .willRunOut)
        #expect(approx(forecast.burnPerHour, 0.40))
        #expect(approx(forecast.projectedUsedAtReset, 1.80))
        #expect(closeDate(forecast.runsOutAt, now))
    }

    @Test func aReadingDatedNoLaterThanNowDoesNotCountAsStaleAfterNow() {
        // A reading dated after `now` is placed at `now`, and a reading dated at `now` is the same as no date at all.
        let plain = Forecast.make(window: window(used: 0.40, resetsIn: 7_200),
                                  history: [sample(0.20, secondsAgo: 3_600)], now: now)
        let later = Forecast.make(window: window(used: 0.40, resetsIn: 7_200),
                                  history: [sample(0.20, secondsAgo: 3_600)],
                                  now: now, readingDate: now.addingTimeInterval(600))
        let atNow = Forecast.make(window: window(used: 0.40, resetsIn: 7_200),
                                  history: [sample(0.20, secondsAgo: 3_600)], now: now, readingDate: now)
        #expect(later == plain)
        #expect(atNow == plain)
    }
}

@Suite struct ForecastSummaryTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func eachOutlookReadsAsASentence() {
        #expect(Forecast(outlook: .notEnoughData).summary(now: now) == "Not enough history to forecast yet")
        #expect(Forecast(outlook: .idle).summary(now: now) == "No recent usage")
        #expect(Forecast(outlook: .onTrack, projectedUsedAtReset: 0.64).summary(now: now)
                == "On pace to reach 64% by the reset")
        #expect(Forecast(outlook: .tight, projectedUsedAtReset: 0.90).summary(now: now)
                == "On pace to reach 90% by the reset")
        #expect(Forecast(outlook: .willRunOut, runsOutAt: now.addingTimeInterval(5_400)).summary(now: now)
                == "At this pace it runs out in 1h 30m, before the reset")
        #expect(Forecast(outlook: .exhausted).summary(now: now) == "Limit reached")
    }

    @Test func aRunOutTimeThatHasPassedReadsNow() {
        let forecast = Forecast(outlook: .willRunOut, runsOutAt: now.addingTimeInterval(-10))
        #expect(forecast.summary(now: now) == "At this pace it may already have run out")
    }

    @Test func missingFiguresFallBackToPlainSentences() {
        #expect(Forecast(outlook: .willRunOut).summary(now: now) == "At this pace it runs out before the reset")
        #expect(Forecast(outlook: .onTrack).summary(now: now) == "Not enough history to forecast yet")
    }
}
