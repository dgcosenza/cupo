import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("History chart spoken summary")
struct HistoryChartSummaryTests {
    private let start = Date(timeIntervalSince1970: 1_791_700_000)
    private let window36000: TimeInterval = 36_000

    @Test("The summary gives the usage at the reading and the even pace at the chart’s moment")
    func withPace() {
        // Five hours and forty-eight minutes into a ten-hour period is 58% of it; the reading says 42% used.
        let now = start.addingTimeInterval(20_880)
        let series = HistoryChartSeries(
            points: [
                HistoryChartSeries.Point(id: 0, date: start, usedFraction: 0),
                HistoryChartSeries.Point(id: 1, date: now, usedFraction: 0.42),
            ],
            pace: [
                HistoryChartSeries.Point(id: 0, date: start, usedFraction: 0),
                HistoryChartSeries.Point(id: 1, date: start.addingTimeInterval(window36000), usedFraction: 1),
            ],
            start: start,
            end: start.addingTimeInterval(window36000),
            now: now
        )
        #expect(HistoryChartSummary.make(series) == "Used 42% now; even pace would be 58%")
    }

    @Test("Without a known start there is no even pace to speak, so the summary gives the usage alone")
    func withoutPace() {
        let now = start.addingTimeInterval(600)
        let series = HistoryChartSeries(
            points: [
                HistoryChartSeries.Point(id: 0, date: start, usedFraction: 0.1),
                HistoryChartSeries.Point(id: 1, date: now, usedFraction: 0.2),
            ],
            pace: nil,
            start: start,
            end: start.addingTimeInterval(window36000),
            now: now
        )
        #expect(HistoryChartSummary.make(series) == "Used 20% now")
    }
}
