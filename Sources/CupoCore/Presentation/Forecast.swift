import Foundation

/// A projection of one window’s usage up to its reset, based on how fast the window has been used.
public struct Forecast: Sendable, Equatable {
    /// What the projection says about the window at its reset.
    public enum Outlook: Sendable, Equatable {
        /// No current period to forecast, or too little history to estimate a rate.
        case notEnoughData
        /// Nothing has been used recently.
        case idle
        /// At the current pace, usage stays under 85% at the reset.
        case onTrack
        /// At the current pace, usage reaches 85% or more by the reset without reaching the limit.
        case tight
        /// At the current pace the limit is reached before the reset.
        case willRunOut
        /// The limit is already reached.
        case exhausted
    }

    public var outlook: Outlook
    /// Fraction of the window consumed per hour, from recent usage.
    public var burnPerHour: Double? = nil
    /// Projected used fraction at the reset. May exceed 1.
    public var projectedUsedAtReset: Double? = nil
    /// When the limit is reached at the current pace. Set only for `.willRunOut`.
    public var runsOutAt: Date? = nil
    /// How far through its time span the window is, `0...1`, when its length and reset time are known.
    public var elapsedFraction: Double? = nil
    /// `true` for a window that has not started: nothing used and no reset time yet, so there is no history to wait for.
    public var notStarted: Bool = false

    /// The forecast for `window` at `now`, from the window’s samples of the current period in `history` and the window’s current reading.
    ///
    /// `readingDate` is when the window’s used fraction was read. An earlier date, such as a cached reading’s, places the
    /// reading at that instant, so the rate and the projection run from it and are not diluted by the time since. A date
    /// after `now`, or none, places the reading at `now`.
    public static func make(window: QuotaWindow, history: [HistoryPoint], now: Date, readingDate: Date? = nil) -> Forecast {
        // A window that does not count (disabled, or without a current reading) has nothing to forecast.
        guard WindowRanking.reportsUsage(window) else {
            return Forecast(outlook: .notEnoughData)
        }
        if window.resetsAt == nil, window.note == WindowNotes.notStarted {
            return Forecast(outlook: .notEnoughData, notStarted: true)
        }
        guard let resetsAt = window.resetsAt, resetsAt > now else {
            return Forecast(outlook: .notEnoughData)
        }
        let anchor = readingInstant(readingDate, now: now)
        let used = FractionMath.clampedUnit(window.usedFraction)
        let duration = validDuration(window.duration)
        let elapsed = elapsedFraction(resetsAt: resetsAt, duration: duration, now: now)
        if used >= exhaustedLevel {
            return Forecast(outlook: .exhausted, projectedUsedAtReset: used, elapsedFraction: elapsed)
        }
        guard let rate = burnRate(window: window, used: used, resetsAt: resetsAt,
                                  duration: duration, history: history, anchor: anchor) else {
            return Forecast(outlook: .notEnoughData, elapsedFraction: elapsed)
        }
        guard rate.isFinite, rate > 0 else {
            return Forecast(outlook: .idle, burnPerHour: 0, projectedUsedAtReset: used, elapsedFraction: elapsed)
        }
        let hoursRemaining = resetsAt.timeIntervalSince(anchor) / 3600
        guard hoursRemaining.isFinite, hoursRemaining > 0 else {
            return Forecast(outlook: .notEnoughData, elapsedFraction: elapsed)
        }
        let projected = used + rate * hoursRemaining
        guard projected.isFinite else {
            return Forecast(outlook: .notEnoughData, burnPerHour: rate, elapsedFraction: elapsed)
        }
        guard projected >= 1 else {
            let outlook: Outlook = projected >= tightLevel ? .tight : .onTrack
            return Forecast(outlook: outlook, burnPerHour: rate, projectedUsedAtReset: projected,
                            elapsedFraction: elapsed)
        }
        let secondsUntilExhausted = (1 - used) / rate * 3600
        guard secondsUntilExhausted.isFinite, secondsUntilExhausted >= 0 else {
            return Forecast(outlook: .willRunOut, burnPerHour: rate, projectedUsedAtReset: projected,
                            elapsedFraction: elapsed)
        }
        let runsOutAt = anchor.addingTimeInterval(secondsUntilExhausted)
        return Forecast(outlook: .willRunOut, burnPerHour: rate, projectedUsedAtReset: projected,
                        runsOutAt: runsOutAt, elapsedFraction: elapsed)
    }

    /// The instant the used fraction describes: `readingDate` when it is a finite date before `now`, otherwise `now`.
    private static func readingInstant(_ readingDate: Date?, now: Date) -> Date {
        guard let readingDate, readingDate.timeIntervalSince1970.isFinite, readingDate < now else {
            return now
        }
        return readingDate
    }

    /// Used fraction at which a window counts as exhausted; a rounding margin below the full 100%.
    private static let exhaustedLevel = 0.995
    /// Projected use at the reset from which an outlook is `tight` rather than `onTrack`.
    private static let tightLevel = 0.85
    /// Two samples closer together than this cannot give a trustworthy rate.
    private static let minimumSpan: TimeInterval = 600
    /// Share of the window that must have elapsed before the average since the start is trusted.
    private static let averageStartShare = 0.05
    /// Samples whose reset time differs by no more than this belong to the same period.
    private static let periodTolerance: TimeInterval = 120
    private static let minimumLookBack: TimeInterval = 1800
    private static let maximumLookBack: TimeInterval = 86_400
    private static let unknownDurationLookBack: TimeInterval = 7200

    /// The usage gained per hour, from the samples inside the look-back window that ends at `anchor`, the instant of the
    /// current reading. When those are too few or too close together, the average since the window started is used
    /// instead. `nil` when neither can be measured.
    private static func burnRate(window: QuotaWindow, used: Double, resetsAt: Date, duration: TimeInterval?,
                                 history: [HistoryPoint], anchor: Date) -> Double? {
        let cutoff = anchor.addingTimeInterval(-lookBack(duration: duration))
        let current = HistoryPoint(windowID: window.id, timestamp: anchor, usedFraction: used, resetsAt: resetsAt)
        let samples = (history.filter { isSample($0, of: window.id, resetsAt: resetsAt, latest: anchor) } + [current])
            .filter { $0.timestamp >= cutoff }
            .sorted { $0.timestamp < $1.timestamp }
        if samples.count >= 2, let oldest = samples.first {
            let span = anchor.timeIntervalSince(oldest.timestamp)
            if span >= minimumSpan {
                return (used - oldest.usedFraction) / (span / 3600)
            }
        }
        guard let duration else { return nil }
        let sinceStart = anchor.timeIntervalSince(resetsAt.addingTimeInterval(-duration))
        guard sinceStart >= averageStartShare * duration else { return nil }
        return used / (sinceStart / 3600)
    }

    /// Whether a history point is an earlier reading of the same window in the same period, not after `latest`.
    private static func isSample(_ point: HistoryPoint, of windowID: String, resetsAt: Date, latest: Date) -> Bool {
        guard point.windowID == windowID, point.timestamp <= latest, let pointReset = point.resetsAt else {
            return false
        }
        return abs(pointReset.timeIntervalSince(resetsAt)) <= periodTolerance
    }

    /// A fifth of the window, kept between 30 minutes and 24 hours; 2 hours when the window length is unknown.
    private static func lookBack(duration: TimeInterval?) -> TimeInterval {
        guard let duration else { return unknownDurationLookBack }
        return max(minimumLookBack, min(0.2 * duration, maximumLookBack))
    }

    /// The window length when it is usable: finite and positive. Anything else is treated as unknown.
    private static func validDuration(_ duration: TimeInterval?) -> TimeInterval? {
        guard let duration, duration.isFinite, duration > 0 else { return nil }
        return duration
    }

    /// How far through the window `now` falls, `0...1`, or `nil` when the window length is unknown.
    private static func elapsedFraction(resetsAt: Date, duration: TimeInterval?, now: Date) -> Double? {
        guard let duration else { return nil }
        return FractionMath.clampedUnit(1 - resetsAt.timeIntervalSince(now) / duration)
    }
}
