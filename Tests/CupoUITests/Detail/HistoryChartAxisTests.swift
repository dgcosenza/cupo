import Foundation
import Testing
import CupoCore
@testable import CupoUI

@MainActor
@Suite("History chart axis")
struct HistoryChartAxisTests {
    private let calendar = DetailTestSupport.calendar

    @Test("A five-hour window gets hourly ticks on the whole hours inside its span")
    func fiveHourSpanGetsHours() {
        let start = DetailTestSupport.date(2026, 10, 11, 12, 49)
        let end = DetailTestSupport.date(2026, 10, 11, 17, 49)
        let axis = HistoryChartAxis.make(start: start, end: end, calendar: calendar)
        #expect(axis.labels == .hour)
        let expected = [13, 14, 15, 16, 17].map { DetailTestSupport.date(2026, 10, 11, $0) }
        #expect(axis.ticks == expected)
    }

    @Test("A weekly window gets one tick at each midnight, labelled by weekday")
    func weeklySpanGetsWeekdays() {
        let start = DetailTestSupport.date(2026, 10, 11, 4, 59)
        let end = DetailTestSupport.date(2026, 10, 18, 4, 59)
        let axis = HistoryChartAxis.make(start: start, end: end, calendar: calendar)
        #expect(axis.labels == .weekday)
        #expect(axis.ticks == (12...18).map { DetailTestSupport.date(2026, 10, $0) })
        let labels = axis.ticks.map { axis.label(for: $0, locale: Locale(identifier: "en_GB"), calendar: calendar) }
        #expect(labels == ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"])
    }

    @Test("A monthly window gets midnight ticks labelled by day and month, a week apart")
    func monthlySpanGetsDates() {
        let start = DetailTestSupport.date(2026, 10, 2, 9, 23)
        let end = DetailTestSupport.date(2026, 11, 1, 9, 23)
        let axis = HistoryChartAxis.make(start: start, end: end, calendar: calendar)
        #expect(axis.labels == .dayAndMonth)
        #expect(axis.ticks == [3, 10, 17, 24, 31].map { DetailTestSupport.date(2026, 10, $0) })
        let labels = axis.ticks.map { axis.label(for: $0, locale: Locale(identifier: "en_GB"), calendar: calendar) }
        #expect(labels == ["3 Oct", "10 Oct", "17 Oct", "24 Oct", "31 Oct"])
    }

    @Test("Every axis keeps at most eight ticks, whatever the length of the span")
    func tickCeiling() {
        let start = DetailTestSupport.date(2026, 10, 11, 12, 49)
        let spans: [TimeInterval] = [1_800, 5 * 3_600, 24 * 3_600, 36 * 3_600, 48 * 3_600,
                                     7 * 86_400, 8 * 86_400, 9 * 86_400, 30 * 86_400, 365 * 86_400, 3_650 * 86_400]
        for span in spans {
            let axis = HistoryChartAxis.make(start: start, end: start.addingTimeInterval(span), calendar: calendar)
            let count = axis.ticks.count
            #expect(count <= HistoryChartAxis.maximumTicks, "A span of \(span) seconds gave \(count) ticks.")
        }
    }

    @Test("A twenty-four-hour clock writes the hour as two digits")
    func twentyFourHourLabels() {
        let axis = HistoryChartAxis.make(
            start: DetailTestSupport.date(2026, 10, 11, 12, 49),
            end: DetailTestSupport.date(2026, 10, 11, 17, 49),
            calendar: calendar
        )
        let fivePM = DetailTestSupport.date(2026, 10, 11, 17)
        let locale = ClockFormat.twentyFourHour.locale(from: Locale(identifier: "en_US"))
        #expect(axis.label(for: fivePM, locale: locale, calendar: calendar) == "17")
    }

    @Test("A twelve-hour clock writes the hour with its AM or PM marker")
    func twelveHourLabels() {
        let fivePM = DetailTestSupport.date(2026, 10, 11, 17)
        let locale = ClockFormat.twelveHour.locale(from: Locale(identifier: "en_US"))
        let axis = HistoryChartAxis(ticks: [fivePM], labels: .hour)
        let text = axis.label(for: fivePM, locale: locale, calendar: calendar)
        // The space before the marker may be a narrow no-break space, so only the parts are compared.
        #expect(text.hasPrefix("5"))
        #expect(text.hasSuffix("PM"))
    }

    @Test("The same tick reads differently under the two clock formats, so the user’s choice shows on the axis")
    func clockFormatChangesTheAxis() {
        let fivePM = DetailTestSupport.date(2026, 10, 11, 17)
        let axis = HistoryChartAxis(ticks: [fivePM], labels: .hour)
        let twelve = axis.label(for: fivePM, locale: ClockFormat.twelveHour.locale(from: Locale(identifier: "en_GB")),
                                calendar: calendar)
        let twentyFour = axis.label(for: fivePM, locale: ClockFormat.twentyFourHour.locale(from: Locale(identifier: "en_GB")),
                                    calendar: calendar)
        #expect(twentyFour == "17")
        #expect(twelve != twentyFour)
        #expect(twelve.lowercased().hasSuffix("pm"))
    }

    @Test("A span with no length has no ticks")
    func emptySpan() {
        let moment = DetailTestSupport.date(2026, 10, 11, 12, 0)
        #expect(HistoryChartAxis.make(start: moment, end: moment, calendar: calendar).ticks.isEmpty)
        #expect(HistoryChartAxis.make(start: moment, end: moment.addingTimeInterval(-60), calendar: calendar).ticks.isEmpty)
    }

    @Test("The usage axis is labelled at 0%, 50% and 100%")
    func percentTicks() {
        #expect(HistoryChartAxis.percentTicks.map { PercentFormatter.percent($0) } == ["0%", "50%", "100%"])
    }
}
