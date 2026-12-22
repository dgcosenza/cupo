import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("History chart data")
struct HistoryChartSeriesTests {
    private let now = DetailTestSupport.now
    /// The reset of the window under test: two hours from now, so a five-hour window started three hours ago.
    private var resetsAt: Date { now.addingTimeInterval(7_200) }
    private var periodStart: Date { resetsAt.addingTimeInterval(-18_000) }

    private func make(_ window: QuotaWindow, _ history: [HistoryPoint]) -> HistoryChartSeries? {
        HistoryChartSeries.make(window: window, history: history, now: now)
    }

    private func sample(_ windowID: String = "five_hour", at timestamp: Date, used: Double, resetsAt: Date?) -> HistoryPoint {
        DetailTestSupport.sample(windowID, at: timestamp, used: used, resetsAt: resetsAt)
    }

    @Test("Only samples of the window’s current period, taken no later than now, are charted")
    func onlyCurrentPeriodSamples() {
        let window = DetailTestSupport.window(used: 0.42, resetsAt: resetsAt)
        let history = [
            sample(at: now - 3_600, used: 0.10, resetsAt: resetsAt),
            sample(at: now - 1_800, used: 0.20, resetsAt: resetsAt - 600),
            sample("weekly", at: now - 1_800, used: 0.50, resetsAt: resetsAt),
            sample(at: now + 60, used: 0.90, resetsAt: resetsAt),
            // Exactly on the 120-second tolerance still belongs to the period; one second more does not.
            sample(at: now - 900, used: 0.30, resetsAt: resetsAt + 120),
            sample(at: now - 300, used: 0.31, resetsAt: resetsAt + 121),
        ]
        let series = make(window, history)
        #expect(series?.points.map(\.date) == [now - 3_600, now - 900, now])
        #expect(series?.points.map(\.usedFraction) == [0.10, 0.30, 0.42])
    }

    @Test("The reading taken now is appended as the last point")
    func currentReadingIsLast() {
        let window = DetailTestSupport.window(used: 0.42, resetsAt: resetsAt)
        let series = make(window, [sample(at: now - 3_600, used: 0.10, resetsAt: resetsAt)])
        #expect(series?.points.last?.date == now)
        #expect(series?.points.last?.usedFraction == 0.42)
    }

    @Test("A single reading on its own is fewer than two samples, so there is no chart")
    func fewerThanTwoSamples() {
        let window = DetailTestSupport.window(used: 0.42, resetsAt: resetsAt)
        #expect(make(window, []) == nil)
        // A sample of an earlier period does not count, so only the reading remains.
        #expect(make(window, [sample(at: now - 3_600, used: 0.10, resetsAt: resetsAt - 3_600)]) == nil)
    }

    @Test("One stored sample plus the reading is two points, which is enough for a line")
    func twoPointsDrawALine() {
        let window = DetailTestSupport.window(used: 0.42, resetsAt: resetsAt)
        let series = make(window, [sample(at: now - 3_600, used: 0.10, resetsAt: resetsAt)])
        #expect(series?.points.count == 2)
    }

    @Test("The time axis runs from the start of the period to the reset when the length is known")
    func axisFromPeriodStart() {
        let window = DetailTestSupport.window(used: 0.42, resetsAt: resetsAt, duration: 18_000)
        let series = make(window, [sample(at: now - 3_600, used: 0.10, resetsAt: resetsAt)])
        #expect(series?.start == periodStart)
        #expect(series?.end == resetsAt)
    }

    @Test("Without a known length the axis starts at the first sample, and there is no pace line")
    func axisFromFirstSampleWithoutLength() {
        let window = DetailTestSupport.window(used: 0.42, resetsAt: resetsAt, duration: nil)
        let history = [
            sample(at: now - 1_800, used: 0.20, resetsAt: resetsAt),
            sample(at: now - 3_600, used: 0.10, resetsAt: resetsAt),
        ]
        let series = make(window, history)
        #expect(series?.start == now - 3_600)
        #expect(series?.end == resetsAt)
        #expect(series?.pace == nil)
    }

    @Test("Samples taken before the start of the period are left out")
    func samplesBeforeThePeriodStartAreDropped() {
        let window = DetailTestSupport.window(used: 0.42, resetsAt: resetsAt, duration: 18_000)
        let history = [
            sample(at: periodStart - 600, used: 0.90, resetsAt: resetsAt),
            sample(at: periodStart + 600, used: 0.05, resetsAt: resetsAt),
        ]
        let series = make(window, history)
        #expect(series?.points.map(\.date) == [periodStart + 600, now])
    }

    @Test("The even pace runs from 0% at the start of the period to 100% at the reset")
    func evenPace() {
        let window = DetailTestSupport.window(used: 0.42, resetsAt: resetsAt, duration: 18_000)
        let series = make(window, [sample(at: now - 3_600, used: 0.10, resetsAt: resetsAt)])
        #expect(series?.pace?.map(\.date) == [periodStart, resetsAt])
        #expect(series?.pace?.map(\.usedFraction) == [0, 1])
    }

    @Test("The samples are ordered oldest first whatever order they were stored in")
    func sortedByTime() {
        let window = DetailTestSupport.window(used: 0.42, resetsAt: resetsAt)
        let history = [
            sample(at: now - 600, used: 0.30, resetsAt: resetsAt),
            sample(at: now - 3_000, used: 0.10, resetsAt: resetsAt),
            sample(at: now - 1_800, used: 0.20, resetsAt: resetsAt),
        ]
        let series = make(window, history)
        #expect(series?.points.map(\.date) == [now - 3_000, now - 1_800, now - 600, now])
    }

    @Test("A disabled window has no chart, even with history")
    func disabledWindowHasNoChart() {
        let window = DetailTestSupport.window(used: 0.42, resetsAt: resetsAt, disabled: true)
        #expect(make(window, [sample(at: now - 3_600, used: 0.10, resetsAt: resetsAt)]) == nil)
    }

    @Test("A window with no reset ahead has no chart")
    func noResetAheadHasNoChart() {
        let unstarted = DetailTestSupport.window(used: 0, resetsAt: nil)
        #expect(make(unstarted, [sample(at: now - 3_600, used: 0.10, resetsAt: resetsAt)]) == nil)
        let passed = DetailTestSupport.window(used: 0.42, resetsAt: now)
        #expect(make(passed, [sample(at: now - 3_600, used: 0.10, resetsAt: now)]) == nil)
    }

    @Test("A period that would start after now has no chart, because the reading would fall outside it")
    func periodStartingAfterNowHasNoChart() {
        let window = DetailTestSupport.window(used: 0.42, resetsAt: resetsAt, duration: 60)
        #expect(make(window, [sample(at: now - 3_600, used: 0.10, resetsAt: resetsAt)]) == nil)
    }

    @Test("A cached reading is placed at the time its data was taken, not at now")
    func cachedReadingKeepsItsAge() {
        let window = DetailTestSupport.window(used: 0.42, resetsAt: resetsAt)
        let cachedAt = now - 3_600
        let history = [sample(at: now - 5_400, used: 0.30, resetsAt: resetsAt)]
        let series = HistoryChartSeries.make(window: window, history: history, now: now, readingAt: cachedAt)
        #expect(series?.points.map(\.date) == [now - 5_400, cachedAt])
        #expect(series?.points.last?.usedFraction == 0.42)
        #expect(series?.now == now)
    }

    @Test("A reading already recorded as the last sample, at the same moment and usage, is not repeated")
    func repeatedReadingIsNotAddedTwice() {
        let window = DetailTestSupport.window(used: 0.42, resetsAt: resetsAt)
        let history = [
            sample(at: now, used: 0.42, resetsAt: resetsAt),
            sample(at: now - 3_600, used: 0.10, resetsAt: resetsAt),
        ]
        let series = make(window, history)
        #expect(series?.points.map(\.date) == [now - 3_600, now])
    }

    @Test("A reading dated after now is drawn at now")
    func futureReadingIsClampedToNow() {
        let window = DetailTestSupport.window(used: 0.42, resetsAt: resetsAt)
        let history = [sample(at: now - 3_600, used: 0.10, resetsAt: resetsAt)]
        let series = HistoryChartSeries.make(window: window, history: history, now: now, readingAt: now + 600)
        #expect(series?.points.last?.date == now)
    }

    @Test("A reading taken before the current period started is left out of it")
    func readingFromAnEarlierPeriodIsLeftOut() {
        let window = DetailTestSupport.window(used: 0.42, resetsAt: resetsAt, duration: 18_000)
        let history = [
            sample(at: now - 3_600, used: 0.10, resetsAt: resetsAt),
            sample(at: now - 1_800, used: 0.20, resetsAt: resetsAt),
        ]
        let series = HistoryChartSeries.make(window: window, history: history, now: now, readingAt: periodStart - 600)
        #expect(series?.points.map(\.date) == [now - 3_600, now - 1_800])
    }

    @Test("Legacy history samples dated past a cached reading are excluded so the curve stops at dataAsOf")
    func samplesAfterCachedReadingAreExcluded() {
        let window = DetailTestSupport.window(used: 0.93, resetsAt: resetsAt)
        let cachedAt = now - 1_800
        let history = [
            sample(at: now - 3_600, used: 0.91, resetsAt: resetsAt),
            sample(at: cachedAt, used: 0.93, resetsAt: resetsAt),
            sample(at: now - 60, used: 0.93, resetsAt: resetsAt),
        ]
        let series = HistoryChartSeries.make(window: window, history: history, now: now, readingAt: cachedAt)
        #expect(series?.points.map(\.date) == [now - 3_600, cachedAt])
    }

    @Test("Duplicate timestamps collapse to the latest reading and fractions clamp into 0...1")
    func duplicateDatesCollapseAndFractionsClamp() {
        let window = DetailTestSupport.window(used: 1.25, resetsAt: resetsAt)
        let history = [
            sample(at: now - 3_600, used: -0.2, resetsAt: resetsAt),
            sample(at: now - 3_600, used: 0.15, resetsAt: resetsAt),
        ]
        let series = make(window, history)
        #expect(series?.points.map(\.date) == [now - 3_600, now])
        #expect(series?.points.map(\.usedFraction) == [0.15, 1.0])
    }

    @Test("Dark provider tints such as Grok Build and xAI are lifted for dark-mode chart legibility")
    func chartLineColorMaintainsContrast() throws {
        for hex in ["#475569", "#0F766E", "#111111", "#1E293B"] {
            let rgb = try #require(HexRGB.parse(hex))
            let darkAdjusted = HistoryChartStyle.lineRGB(for: rgb, isDark: true)
            #expect(HistoryChartStyle.relativeLuminance(darkAdjusted) >= HistoryChartStyle.darkMinimumLuminance)
        }
        let veryLight = try #require(HexRGB.parse("#F8FAFC"))
        let lightAdjusted = HistoryChartStyle.lineRGB(for: veryLight, isDark: false)
        #expect(HistoryChartStyle.relativeLuminance(lightAdjusted) <= HistoryChartStyle.lightMaximumLuminance)
    }
}
