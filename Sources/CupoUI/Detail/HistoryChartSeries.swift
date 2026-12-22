import Foundation
import CupoCore

/// The data behind a window’s history chart: the samples of its current period, the reading of the window’s usage, the
/// span the time axis covers and the even pace from the start of the period to its reset.
struct HistoryChartSeries: Equatable {
    /// One point of the usage curve. `id` is its position in the series, so every point is unique within it.
    struct Point: Equatable, Identifiable {
        let id: Int
        let date: Date
        /// The used fraction, `0...1`.
        let usedFraction: Double
    }

    /// The usage curve, oldest first. The reading is the last point when it was taken most recently.
    let points: [Point]
    /// The even pace from the start of the period (0%) to its reset (100%). `nil` when the start of the period is unknown.
    let pace: [Point]?
    /// The left edge of the time axis: the start of the period, or the first sample when the start is unknown.
    let start: Date
    /// The right edge of the time axis: the reset time.
    let end: Date
    /// The moment the chart is drawn for, marked on the chart.
    let now: Date

    /// Samples whose reset time lies within this many seconds of the window’s own reset belong to its current period.
    static let periodTolerance: TimeInterval = 120

    /// The series for `window` at `now`. `nil` when there is nothing to chart: the window is disabled, has no reset ahead,
    /// starts after `now`, or has fewer than two points once the reading is added.
    ///
    /// `readingAt` is when the window’s usage was observed. A cached reading is older than `now`, and it is placed at its
    /// own time, so the curve does not claim that the usage was measured just now. It defaults to `now`.
    static func make(window: QuotaWindow, history: [HistoryPoint], now: Date,
                     readingAt: Date? = nil) -> HistoryChartSeries? {
        guard !window.isDisabled, let resetsAt = window.resetsAt, resetsAt > now else { return nil }
        let periodStart = window.startsAt
        if let periodStart, periodStart > now { return nil }
        let readingDate = min(readingAt ?? now, now)
        let isInPeriod = periodStart.map { readingDate >= $0 } ?? true
        // When a cached reading sits inside the current period, ignore any legacy sample dated past `readingDate`
        // so the curve stops at the observation rather than claiming usage was measured after the cache’s own timestamp.
        let sampleCeiling = isInPeriod ? readingDate : now

        let samples = history
            .filter { isSample($0, of: window, resetsAt: resetsAt, latest: sampleCeiling) }
            .filter { sample in periodStart.map { sample.timestamp >= $0 } ?? true }
            .sorted { $0.timestamp < $1.timestamp }
        var readings = samples.map { (date: $0.timestamp, usedFraction: UnitFraction.clamped($0.usedFraction)) }
        let clampedUsed = UnitFraction.clamped(window.usedFraction)
        // A reading from an earlier period says nothing about this one, and the last sample already records one that
        // was taken at the same moment with the same usage, so neither is added again.
        let isRepeat = readings.last.map { $0.date == readingDate && $0.usedFraction == clampedUsed } ?? false
        if isInPeriod && !isRepeat {
            readings.append((date: readingDate, usedFraction: clampedUsed))
        }
        readings.sort { $0.date < $1.date }
        // Monotone spline interpolation behaves poorly with duplicate X values; keep the latest value at each instant.
        var deduplicated: [(date: Date, usedFraction: Double)] = []
        for reading in readings {
            if let last = deduplicated.last, last.date == reading.date {
                deduplicated[deduplicated.count - 1] = reading
            } else {
                deduplicated.append(reading)
            }
        }
        // One sample on its own cannot show a trend, so the chart waits for a second one.
        guard deduplicated.count >= 2 else { return nil }

        let start = periodStart ?? deduplicated[0].date
        guard start < resetsAt else { return nil }
        let points = deduplicated.enumerated().map { index, reading in
            Point(id: index, date: reading.date, usedFraction: reading.usedFraction)
        }
        // The pace needs a known start: without one, 0% has no moment to sit at.
        let pace = periodStart.map { _ in
            [
                Point(id: 0, date: start, usedFraction: 0),
                Point(id: 1, date: resetsAt, usedFraction: 1),
            ]
        }
        return HistoryChartSeries(points: points, pace: pace, start: start, end: resetsAt, now: now)
    }

    /// Whether a stored sample is an earlier reading of the window’s current period, taken no later than `latest`.
    private static func isSample(_ point: HistoryPoint, of window: QuotaWindow, resetsAt: Date, latest: Date) -> Bool {
        guard point.windowID == window.id, point.timestamp <= latest, let pointReset = point.resetsAt else {
            return false
        }
        return abs(pointReset.timeIntervalSince(resetsAt)) <= periodTolerance
    }
}

/// What VoiceOver reads for a history chart, which otherwise has no words for its data.
enum HistoryChartSummary {
    /// "Used 42% now; even pace would be 58%", the value that goes with the label "Usage history". The even pace is given
    /// only when the chart draws its dashed line, which needs a known start of the period.
    static func make(_ series: HistoryChartSeries) -> String {
        let used = PercentFormatter.percent(series.points.last?.usedFraction ?? 0)
        guard series.pace != nil else {
            return String(localized: "Used \(used) now")
        }
        let span = series.end.timeIntervalSince(series.start)
        let elapsed = span > 0 ? UnitFraction.clamped(series.now.timeIntervalSince(series.start) / span) : 0
        let pace = PercentFormatter.percent(elapsed)
        return String(localized: "Used \(used) now; even pace would be \(pace)")
    }
}
