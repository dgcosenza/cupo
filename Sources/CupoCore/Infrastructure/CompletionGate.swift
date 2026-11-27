import Foundation

/// A value that is set once and can be awaited by any number of tasks. Only the first `resolve` has an effect.
///
/// Invariant: `state` is accessed only under `lock`; continuations are resumed after it is released.
final class CompletionGate<Value: Sendable>: @unchecked Sendable {
    private enum State {
        case pending([CheckedContinuation<Value, Never>])
        case resolved(Value)
    }

    private let lock = NSLock()
    private var state: State = .pending([])

    /// Sets the value and resumes every waiter. Calls after the first are ignored.
    func resolve(_ value: Value) {
        lock.lock()
        guard case .pending(let waiters) = state else {
            lock.unlock()
            return
        }
        state = .resolved(value)
        lock.unlock()
        for waiter in waiters {
            waiter.resume(returning: value)
        }
    }

    /// Suspends until `resolve` has been called, then returns the value.
    func wait() async -> Value {
        await withCheckedContinuation { (continuation: CheckedContinuation<Value, Never>) in
            lock.lock()
            switch state {
            case .resolved(let value):
                lock.unlock()
                continuation.resume(returning: value)
            case .pending(var waiters):
                waiters.append(continuation)
                state = .pending(waiters)
                lock.unlock()
            }
        }
    }
}
