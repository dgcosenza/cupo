import Foundation

/// The provider reads that may run at once, shared by every refresh. A read takes a slot, or waits in a first-in, first-out
/// line until the read that holds a slot finishes. That read hands its slot to the waiter that has waited longest, so a
/// slot is never free while a read waits. A waiting read is suspended, never polled.
///
/// A read cancelled while it waits leaves the line and throws `CancellationError`, and it holds no slot. A read cancelled after
/// it was handed a slot gives the slot on at once, so a cancellation never leaks a slot.
@MainActor
final class ReadSlots {
    /// The number of reads that may hold a slot at once.
    private let capacity: Int
    private var inFlight = 0
    /// The waiting reads, oldest first. Not empty only while every slot is held.
    private var waiters: [Waiter] = []

    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Void, any Error>
    }

    init(capacity: Int) {
        self.capacity = capacity
    }

    /// The reads that hold a slot now.
    var reading: Int { inFlight }

    /// The reads waiting for a slot.
    var waiting: Int { waiters.count }

    /// Takes a slot, waiting in line while all are taken. Throws `CancellationError` when the caller is cancelled before it
    /// holds a slot, and then holds none. A call that returns holds one slot, which it gives back with `release()`.
    func acquire() async throws {
        try Task.checkCancellation()
        if inFlight < capacity && waiters.isEmpty {
            inFlight += 1
            return
        }
        try await wait()
        // The slot was handed over while the caller waited. A caller cancelled meanwhile gives it on at once.
        guard !Task.isCancelled else {
            release()
            throw CancellationError()
        }
    }

    /// Gives back the slot of a finished read. It passes to the read that has waited longest, or becomes free when none waits.
    func release() {
        guard !waiters.isEmpty else {
            inFlight -= 1
            return
        }
        waiters.removeFirst().continuation.resume()
    }

    /// Suspends the caller at the end of the line until `release()` hands it a slot. Throws `CancellationError` when the caller
    /// is cancelled while it waits.
    private func wait() async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                guard !Task.isCancelled else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                waiters.append(Waiter(id: id, continuation: continuation))
            }
        } onCancel: {
            // The handler may run on any thread; the line belongs to the main actor, so the removal is queued there.
            Task { @MainActor in self.cancelWaiter(id) }
        }
    }

    /// Takes a cancelled waiter out of the line and resumes it with `CancellationError`. A waiter that already has its slot is
    /// no longer in the line, so nothing happens here and its caller gives the slot back.
    private func cancelWaiter(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(throwing: CancellationError())
    }
}
