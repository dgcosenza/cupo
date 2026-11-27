import Foundation

extension Forecast {
    /// One sentence describing the outlook and the figures behind it, for display under the window.
    public func summary(now: Date) -> String {
        if notStarted {
            return String(localized: "Nothing used yet")
        }
        switch outlook {
        case .notEnoughData:
            return String(localized: "Not enough history to forecast yet")
        case .idle:
            return String(localized: "No recent usage")
        case .onTrack, .tight:
            guard let projected = projectedUsedAtReset else {
                return String(localized: "Not enough history to forecast yet")
            }
            return String(localized: "On pace to reach \(PercentFormatter.percent(projected)) by the reset")
        case .willRunOut:
            guard let runsOutAt else {
                return String(localized: "At this pace it runs out before the reset")
            }
            guard runsOutAt > now else {
                return String(localized: "At this pace it may already have run out")
            }
            let countdown = CountdownFormatter.string(from: now, to: runsOutAt)
            return String(localized: "At this pace it runs out in \(countdown), before the reset")
        case .exhausted:
            return String(localized: "Limit reached")
        }
    }
}
