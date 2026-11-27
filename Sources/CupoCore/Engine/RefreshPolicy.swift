import Foundation

/// Decides when an account is refreshed next. Pure functions of the account’s attempt history.
public enum RefreshPolicy {
    /// Two automatic attempts for one account are never closer than this.
    public static let minimumSpacing: TimeInterval = 60
    /// Debounce for the Refresh button: a user refresh within this window of the last attempt is ignored.
    public static let userInitiatedSpacing: TimeInterval = 5
    /// A refresh is due this long after a window’s reset time, so the provider has started the new window.
    public static let resetGrace: TimeInterval = 20
    /// Retry cadence for failures that need the user to act (sign-in, installation, unsupported plan).
    public static let blockedRetryInterval: TimeInterval = 600

    /// Delay after the n-th consecutive transient failure: 60 s, 120 s, 300 s, then 900 s.
    public static func backoff(consecutiveFailures: Int) -> TimeInterval {
        switch consecutiveFailures {
        case ..<2: return 60
        case 2: return 120
        case 3: return 300
        default: return 900
        }
    }

    /// The earliest instant at which the account should be refreshed again.
    ///
    /// Without a previous attempt the answer is `now`. After a success the next refresh is one `interval`
    /// after the last attempt. After a transient failure the delay is the back-off, or the provider’s
    /// `Retry-After` when that is longer. After any other failure the delay is the longer of `interval`
    /// and `blockedRetryInterval`. A window whose reset lies in the future pulls the refresh forward to that
    /// reset plus `resetGrace` when that is sooner. The result is never earlier than
    /// `lastAttempt + minimumSpacing`. A window counts here when `WindowRanking.reportsUsage` says so.
    public static func nextRefreshDate(lastAttempt: Date?, interval: TimeInterval, consecutiveFailures: Int,
                                       lastError: ProviderError?, windows: [QuotaWindow], now: Date) -> Date {
        guard let lastAttempt else { return now }
        let delay = retryDelay(interval: interval, consecutiveFailures: consecutiveFailures, lastError: lastError)
        var next = lastAttempt.addingTimeInterval(delay)
        if let reset = earliestUpcomingReset(windows, now: now) {
            let pulledForward = reset.addingTimeInterval(resetGrace)
            if pulledForward < next {
                next = pulledForward
            }
        }
        // A window reset may make new numbers available, but it does not end the server's rate limit. The provider's
        // Retry-After is a floor even when a reset would otherwise pull the attempt forward.
        if case .rateLimited(let retryAfter) = lastError,
           let retryAfter, retryAfter.isFinite, retryAfter > 0 {
            next = max(next, lastAttempt.addingTimeInterval(retryAfter))
        }
        return max(next, lastAttempt.addingTimeInterval(minimumSpacing))
    }

    private static func retryDelay(interval: TimeInterval, consecutiveFailures: Int,
                                   lastError: ProviderError?) -> TimeInterval {
        guard let lastError else { return interval }
        switch lastError {
        case .rateLimited(let retryAfter):
            return max(retryAfterHint(retryAfter), backoff(consecutiveFailures: consecutiveFailures))
        case .network:
            return backoff(consecutiveFailures: consecutiveFailures)
        case .notInstalled, .needsAuthentication, .unavailable, .invalidResponse:
            return max(interval, blockedRetryInterval)
        }
    }

    /// The provider’s hint in seconds. A missing or non-finite hint counts as the 120 s default, and a
    /// negative one counts as zero, so a malformed header cannot schedule the refresh at an absurd instant.
    private static func retryAfterHint(_ retryAfter: TimeInterval?) -> TimeInterval {
        guard let retryAfter else { return 120 }
        guard retryAfter.isFinite else { return 120 }
        return max(0, retryAfter)
    }

    /// The soonest reset that lies after `now` among the windows that count. A window without a current reading does not
    /// pull the next refresh forward, because there is no reading whose reset the refresh would have to see.
    private static func earliestUpcomingReset(_ windows: [QuotaWindow], now: Date) -> Date? {
        windows
            .filter(WindowRanking.reportsUsage)
            .compactMap(\.resetsAt)
            .filter { $0 > now }
            .min()
    }
}
