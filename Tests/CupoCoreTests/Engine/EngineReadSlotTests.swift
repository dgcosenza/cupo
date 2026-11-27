import Foundation
import Testing
@testable import CupoCore

/// Every refresh shares the same three read slots, so a Refresh pressed while scheduled reads are running waits
/// for a slot instead of adding a fourth provider read (F2). The reads that wait take their turn in arrival order (E3.2).
@MainActor
@Suite struct EngineReadSlotTests {
    private func ok(_ used: Double) -> EngineStep {
        .reading(EngineFixtures.reading([EngineFixtures.window(used: used)]))
    }

    /// Three enabled accounts that the scheduler reads at once, and `paused` disabled accounts that only a Refresh reads.
    private func harnessWithScheduled(paused count: Int) async -> (EngineHarness, [AgentAccount], [AgentAccount]) {
        let scheduled = (0..<3).map { index in
            EngineFixtures.account("Codex \(index)", id: UUID(), sortIndex: index)
        }
        let paused = (0..<count).map { index in
            EngineFixtures.account("Codex paused \(index)", id: UUID(), enabled: false, sortIndex: 3 + index)
        }
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: scheduled + paused), kinds: [.codex])
        await harness.model.loadSavedState()
        for entry in scheduled + paused {
            await harness.script.queue([ok(0.1)], for: entry.id)
        }
        return (harness, scheduled, paused)
    }

    /// Three enabled accounts that the scheduler reads at once, and one paused account that only a Refresh reads.
    private func harnessWithThreeScheduledAndOnePaused() async -> (EngineHarness, [AgentAccount], AgentAccount) {
        let (harness, scheduled, paused) = await harnessWithScheduled(paused: 1)
        return (harness, scheduled, paused[0])
    }

    @Test func aRefreshWaitsForASlotWhileThreeScheduledReadsAreRunning() async {
        let (harness, _, paused) = await harnessWithThreeScheduledAndOnePaused()
        await harness.script.holdFetches()
        harness.model.startDueRefreshes()
        await harness.script.waitUntilHeld(3)

        let refresh = Task { await harness.model.refresh(id: paused.id, userInitiated: true) }
        // The refresh is in flight as soon as it has begun, which happens before it asks for a slot: now it is waiting.
        let began = await waitUntilRefreshing(paused.id, in: harness.model)
        let startedWhileFull = await harness.script.callCount(for: paused.id)

        await harness.script.releaseHeldFetches()
        await refresh.value
        let peak = await harness.script.peakInFlight

        #expect(began)
        #expect(startedWhileFull == 0)
        #expect(peak == 3)
        #expect(await harness.script.callCount(for: paused.id) == 1)
        #expect(harness.model.snapshot(for: paused.id)?.status == .ok)
    }

    @Test func anAccountDeletedWhileItWaitsForASlotIsNotRead() async {
        let (harness, _, paused) = await harnessWithThreeScheduledAndOnePaused()
        await harness.script.holdFetches()
        harness.model.startDueRefreshes()
        await harness.script.waitUntilHeld(3)

        let refresh = Task { await harness.model.refresh(id: paused.id, userInitiated: true) }
        let began = await waitUntilRefreshing(paused.id, in: harness.model)
        #expect(began)
        harness.model.deleteAccounts(ids: [paused.id])

        await harness.script.releaseHeldFetches()
        await refresh.value

        let calls = await harness.script.callCount(for: paused.id)
        #expect(calls == 0)
        #expect(harness.model.snapshot(for: paused.id) == nil)
        #expect(!harness.model.isRefreshing(paused.id))
    }

    @Test func refreshesWaitingForASlotStartInTheOrderTheyAsked() async {
        let (harness, _, paused) = await harnessWithScheduled(paused: 3)
        await harness.script.holdFetches()
        harness.model.startDueRefreshes()
        await harness.script.waitUntilHeld(3)

        // Each refresh is in line before the next one asks, so the order of arrival is known.
        var refreshes: [Task<Void, Never>] = []
        for (index, account) in paused.enumerated() {
            refreshes.append(Task { await harness.model.refresh(id: account.id, userInitiated: true) })
            let queued = await pollUntil { harness.model.readSlots.waiting == index + 1 }
            #expect(queued)
        }

        // Each finished scheduled read frees one slot, and only the refresh that has waited longest takes it.
        for (index, account) in paused.enumerated() {
            await harness.script.releaseOldestHeldFetch()
            let started = await pollUntil {
                let calls = await harness.script.callCount(for: account.id)
                return calls == 1
            }
            #expect(started)
            for later in paused[(index + 1)...] {
                let calls = await harness.script.callCount(for: later.id)
                #expect(calls == 0)
            }
        }

        // The queued refreshes finish, and they started in the order in which they queued.
        await harness.script.releaseHeldFetches()
        for refresh in refreshes {
            await refresh.value
        }
        let startedIDs = await harness.script.startedIDs
        let pausedIDs = paused.map(\.id)
        #expect(startedIDs.filter { pausedIDs.contains($0) } == pausedIDs)
        for account in paused {
            #expect(harness.model.snapshot(for: account.id)?.status == .ok)
        }
    }

    @Test func aWaiterCancelledInTheMiddleOfTheLineIsNotReadAndTheOthersKeepTheirTurns() async {
        let (harness, _, paused) = await harnessWithScheduled(paused: 8)
        await harness.script.holdFetches()
        harness.model.startDueRefreshes()
        await harness.script.waitUntilHeld(3)

        var refreshes: [Task<Void, Never>] = []
        for (index, account) in paused.prefix(3).enumerated() {
            refreshes.append(Task { await harness.model.refresh(id: account.id, userInitiated: true) })
            let queued = await pollUntil { harness.model.readSlots.waiting == index + 1 }
            #expect(queued)
        }

        // The middle waiter is cancelled: its refresh ends without a read, and the two others stay in line.
        refreshes[1].cancel()
        await refreshes[1].value
        #expect(harness.model.readSlots.waiting == 2)
        #expect(!harness.model.isRefreshing(paused[1].id))
        #expect(harness.model.snapshot(for: paused[1].id) == nil)
        let cancelledCalls = await harness.script.callCount(for: paused[1].id)
        #expect(cancelledCalls == 0)

        // Two scheduled reads finish: the first and the third waiter take the slots, in that order.
        for account in [paused[0], paused[2]] {
            await harness.script.releaseOldestHeldFetch()
            let started = await pollUntil {
                let calls = await harness.script.callCount(for: account.id)
                return calls == 1
            }
            #expect(started)
        }
        await harness.script.releaseHeldFetches()
        await refreshes[0].value
        await refreshes[2].value
        #expect(harness.model.readSlots.waiting == 0)

        // Nothing leaked: five more reads run three at a time, and the other two wait.
        await harness.script.holdFetches()
        var more: [Task<Void, Never>] = []
        for account in paused.dropFirst(3) {
            more.append(Task { await harness.model.refresh(id: account.id, userInitiated: true) })
        }
        let threeAtATime = await pollUntil {
            let held = await harness.script.heldCount
            return held == 3 && harness.model.readSlots.waiting == 2
        }
        #expect(threeAtATime)
        #expect(harness.model.readSlots.reading == 3)
        await harness.script.releaseHeldFetches()
        for task in more {
            await task.value
        }
        for account in paused.dropFirst(3) {
            let calls = await harness.script.callCount(for: account.id)
            #expect(calls == 1)
        }
        let peak = await harness.script.peakInFlight
        #expect(peak == 3)
    }

    /// Returns `true` once `id` is in flight. A refresh is in flight from the moment it begins, before it asks for a read slot,
    /// so this is the point at which a waiting refresh can be told apart from one that has not started. A refresh that never
    /// begins fails the test instead of hanging it, because the wait is bounded.
    private func waitUntilRefreshing(_ id: UUID, in model: AppModel) async -> Bool {
        await pollUntil { model.isRefreshing(id) }
    }
}
