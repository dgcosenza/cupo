import Foundation

/// Per-account circuit breaker that prevents a repeatedly failing provider from consuming read slots.
/// Closed: normal reads. Open: reads are skipped until the probe time. Half-open: one probe read is allowed.
struct CircuitBreaker: Sendable, Equatable {
    enum State: Sendable, Equatable {
        case closed
        case open(until: Date)
        case halfOpen
    }

    /// Consecutive failures before the circuit opens.
    static let failureThreshold = 5

    private(set) var state: State = .closed

    /// The instant a probe is allowed, or `nil` when closed.
    var opensUntil: Date? {
        if case .open(let until) = state { return until }
        return nil
    }

    /// Whether a provider read should be attempted now.
    func allowsRead(at now: Date) -> Bool {
        switch state {
        case .closed, .halfOpen:
            return true
        case .open(let until):
            return now >= until
        }
    }

    /// Records a successful read. Closes the circuit.
    mutating func recordSuccess() {
        state = .closed
    }

    /// Records a failed read. Opens the circuit after the threshold, or reopens it from half-open.
    mutating func recordFailure(consecutiveFailures: Int, retryAt: Date) {
        switch state {
        case .halfOpen:
            state = .open(until: retryAt)
        case .closed:
            if consecutiveFailures >= Self.failureThreshold {
                state = .open(until: retryAt)
            }
        case .open:
            state = .open(until: retryAt)
        }
    }

    /// Marks the circuit as half-open when its open window has elapsed.
    mutating func beginProbeIfDue(at now: Date) {
        if case .open(let until) = state, now >= until {
            state = .halfOpen
        }
    }

    /// Resets the breaker to closed.
    mutating func reset() {
        state = .closed
    }
}
