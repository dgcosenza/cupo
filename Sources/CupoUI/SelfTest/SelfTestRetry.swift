#if DEBUG
import Foundation

/// The rules that decide when a step is attempted again, and when a step is blocked by an earlier one. They are pure, so
/// that they are tested without the interface.
enum SelfTestRetry {
    /// How many times a step is attempted in all: the first try and up to two more.
    static let maximumAttempts = 3

    /// Whether a step should be attempted again after an attempt. An attempt that did not run with the focus held, because
    /// the focus could not be taken before it or another application took it during it, says nothing about the app, so it is
    /// retried while attempts remain. An attempt that ran with the focus held is final, whatever it found.
    static func shouldRetry(attempt: Int, focusHeld: Bool) -> Bool {
        !focusHeld && attempt < maximumAttempts
    }

    /// Whether a step is blocked: one of the earlier steps it depends on could not run undisturbed. A blocked step is
    /// inconclusive as well, rather than failed, because the check it needs never ran.
    static func isBlocked(by dependencies: [Int], statuses: [Int: SelfTestStatus]) -> Bool {
        dependencies.contains { statuses[$0] == .inconclusive }
    }
}
#endif
