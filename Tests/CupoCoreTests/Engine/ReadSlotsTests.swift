import Foundation
import Testing
@testable import CupoCore

/// The order in which the reads of a test got their slots.
@MainActor
private final class ServedOrder {
    private(set) var indices: [Int] = []

    func record(_ index: Int) {
        indices.append(index)
    }
}

/// The first-in, first-out line of provider reads that every refresh shares (E3.2). A waiting read is suspended, and the read
/// that frees its slot resumes it. A cancelled read leaves the line, and no read keeps a slot it did not use.
@MainActor
@Suite struct ReadSlotsTests {
    /// A read that takes a slot, records its turn and gives the slot back. It returns `false` when it was cancelled before it had a slot.
    private func read(_ index: Int, on slots: ReadSlots, served: ServedOrder) -> Task<Bool, Never> {
        Task<Bool, Never> {
            do {
                try await slots.acquire()
            } catch {
                return false
            }
            served.record(index)
            slots.release()
            return true
        }
    }

    @Test func waitingReadsGetTheirSlotsInTheOrderTheyArrived() async throws {
        let slots = ReadSlots(capacity: 1)
        let served = ServedOrder()
        try await slots.acquire()

        var reads: [Task<Bool, Never>] = []
        for index in 0..<3 {
            reads.append(read(index, on: slots, served: served))
            let expected = index + 1
            let queued = await pollUntil { slots.waiting == expected }
            #expect(queued)
        }

        slots.release()
        for task in reads {
            let finished = await task.value
            #expect(finished)
        }
        #expect(served.indices == [0, 1, 2])
        #expect(slots.reading == 0)
        #expect(slots.waiting == 0)
    }

    @Test func aCancelledWaiterLeavesTheLineAndTheOthersKeepTheirOrder() async throws {
        let slots = ReadSlots(capacity: 1)
        let served = ServedOrder()
        try await slots.acquire()

        var reads: [Task<Bool, Never>] = []
        for index in 0..<3 {
            reads.append(read(index, on: slots, served: served))
            let expected = index + 1
            let queued = await pollUntil { slots.waiting == expected }
            #expect(queued)
        }

        reads[1].cancel()
        let cancelled = await reads[1].value
        #expect(!cancelled)
        #expect(slots.waiting == 2)

        slots.release()
        let first = await reads[0].value
        let third = await reads[2].value
        #expect(first)
        #expect(third)
        #expect(served.indices == [0, 2])
        #expect(slots.reading == 0)
        #expect(slots.waiting == 0)
    }

    @Test func aReadCancelledAfterItWasHandedTheSlotPassesItOn() async throws {
        let slots = ReadSlots(capacity: 1)
        let served = ServedOrder()
        try await slots.acquire()

        let first = read(0, on: slots, served: served)
        let firstQueued = await pollUntil { slots.waiting == 1 }
        #expect(firstQueued)
        let second = read(1, on: slots, served: served)
        let secondQueued = await pollUntil { slots.waiting == 2 }
        #expect(secondQueued)

        // The slot goes to the first read, which has not run yet, and that read is cancelled before it does.
        slots.release()
        first.cancel()
        let firstFinished = await first.value
        // The second read is awaited only once it has been served: a slot that is never passed on fails the test at the
        // bounded check instead of suspending the test forever.
        let secondServed = await pollUntil { served.indices == [1] }
        #expect(!firstFinished)
        #expect(secondServed)
        var secondFinished = false
        if secondServed {
            secondFinished = await second.value
        }
        #expect(secondFinished)
        #expect(served.indices == [1])
        #expect(slots.reading == 0)
        #expect(slots.waiting == 0)
    }

    @Test func aReadCancelledBeforeItStartsTakesNoSlot() async {
        let slots = ReadSlots(capacity: 1)
        let served = ServedOrder()

        let task = read(0, on: slots, served: served)
        task.cancel()
        let finished = await task.value

        #expect(!finished)
        #expect(served.indices.isEmpty)
        #expect(slots.reading == 0)
        #expect(slots.waiting == 0)
    }

    @Test func theReadsHoldingSlotsNeverExceedTheCapacity() async throws {
        let slots = ReadSlots(capacity: 2)
        let served = ServedOrder()
        try await slots.acquire()
        try await slots.acquire()
        #expect(slots.reading == 2)

        let waiter = read(0, on: slots, served: served)
        let queued = await pollUntil { slots.waiting == 1 }
        #expect(queued)
        #expect(slots.reading == 2)

        // The freed slot goes straight to the waiter, so the number of reads in flight does not change.
        slots.release()
        let finished = await waiter.value
        #expect(finished)
        #expect(served.indices == [0])
        #expect(slots.reading == 1)

        slots.release()
        #expect(slots.reading == 0)
    }

    @Test func aCancelledWaiterThrowsCancellationErrorAndHoldsNoSlot() async throws {
        let slots = ReadSlots(capacity: 1)
        try await slots.acquire()

        let waiter = Task<String, Never> {
            do {
                try await slots.acquire()
                return "acquired"
            } catch is CancellationError {
                return "cancelled"
            } catch {
                return "another error"
            }
        }
        let queued = await pollUntil { slots.waiting == 1 }
        #expect(queued)

        waiter.cancel()
        let outcome = await waiter.value

        #expect(outcome == "cancelled")
        #expect(slots.waiting == 0)
        #expect(slots.reading == 1)
        slots.release()
        #expect(slots.reading == 0)
    }
}
