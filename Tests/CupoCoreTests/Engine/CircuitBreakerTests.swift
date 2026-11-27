import Foundation
import Testing
@testable import CupoCore

@MainActor
@Suite struct CircuitBreakerTests {
    let account = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
    let start = EngineFixtures.start

    private func ok(_ used: Double) -> EngineStep {
        .reading(EngineFixtures.reading([EngineFixtures.window(used: used)]))
    }

    private func offline() -> EngineStep {
        .failure(.network("You appear to be offline."))
    }

    @Test func circuitOpensAfterThresholdFailuresAndSkipsReads() async {
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: [account]), kinds: [.codex])
        await harness.model.loadSavedState()
        let id = account.id
        await harness.script.queue(Array(repeating: offline(), count: 5), for: id)

        for index in 0..<5 {
            await harness.model.refresh(id: id, userInitiated: false)
            if index < 4 { harness.clock.advance(by: 1900) }
        }

        let callsAfterFailures = await harness.script.callCount(for: id)
        #expect(callsAfterFailures == 5)
        let breaker = harness.model.circuitBreakers[id]
        #expect(breaker != nil)
        if case .open(let until) = breaker?.state {
            let snapshot = harness.model.snapshot(for: id)
            #expect(snapshot?.status == .failed(AppModel.nextAttemptMessage(until: until)))
        } else {
            Issue.record("Expected circuit to be open")
        }

        // Circuit is open: automatic refresh should not consume a provider read.
        await harness.model.refresh(id: id, userInitiated: false)
        let callsAfterSkip = await harness.script.callCount(for: id)
        #expect(callsAfterSkip == 5)
    }

    @Test func circuitOpenDoesNotConsumeReadSlots() async {
        let filler = (0..<3).map { index in
            EngineFixtures.account("Codex \(index)", id: UUID(), sortIndex: index)
        }
        let openAccount = EngineFixtures.account("Open", id: UUID(), sortIndex: 10)
        let all = filler + [openAccount]
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: all), kinds: [.codex])
        await harness.model.loadSavedState()

        await harness.script.queue(Array(repeating: offline(), count: 5), for: openAccount.id)
        for index in 0..<5 {
            await harness.model.refresh(id: openAccount.id, userInitiated: false)
            if index < 4 { harness.clock.advance(by: 1900) }
        }
        let openCalls = await harness.script.callCount(for: openAccount.id)
        #expect(openCalls == 5)
        guard case .open = harness.model.circuitBreakers[openAccount.id]?.state else {
            Issue.record("Expected open circuit")
            return
        }
        // Keep circuit open but make the account look due so the scheduler would try it.
        let farUntil = harness.clock.now.addingTimeInterval(3600)
        harness.model.lastAttemptAt[openAccount.id] = harness.clock.now.addingTimeInterval(-7200)
        harness.model.circuitBreakers[openAccount.id] = CircuitBreaker(state: .open(until: farUntil))

        for entry in filler {
            await harness.script.queue([ok(0.1)], for: entry.id)
        }
        await harness.script.holdFetches()
        harness.model.startDueRefreshes()
        await harness.script.waitUntilHeld(3)

        #expect(await harness.script.heldCount == 3)
        #expect(await harness.script.callCount(for: openAccount.id) == 5)

        await harness.script.releaseHeldFetches()
        for task in Array(harness.model.backgroundRefreshes.values) {
            await task.value
        }
    }

    @Test func halfOpenProbeSuccessClosesCircuit() async {
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: [account]), kinds: [.codex])
        await harness.model.loadSavedState()
        let id = account.id
        await harness.script.queue(Array(repeating: offline(), count: 5) + [ok(0.2)], for: id)
        for index in 0..<5 {
            await harness.model.refresh(id: id, userInitiated: false)
            if index < 4 { harness.clock.advance(by: 1900) }
        }
        guard case .open(let until) = harness.model.circuitBreakers[id]?.state else {
            Issue.record("Expected open circuit")
            return
        }
        harness.clock.advance(by: until.timeIntervalSince(harness.clock.now) + 1)
        await harness.model.refresh(id: id, userInitiated: false)
        #expect(harness.model.circuitBreakers[id]?.state == .closed)
        #expect(harness.model.snapshot(for: id)?.status == .ok)
    }

    @Test func halfOpenProbeFailureReopensWithNextAttemptStatus() async {
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: [account]), kinds: [.codex])
        await harness.model.loadSavedState()
        let id = account.id
        await harness.script.queue(Array(repeating: offline(), count: 6), for: id)
        for index in 0..<5 {
            await harness.model.refresh(id: id, userInitiated: false)
            if index < 4 { harness.clock.advance(by: 1900) }
        }
        guard case .open(let until) = harness.model.circuitBreakers[id]?.state else {
            Issue.record("Expected open circuit")
            return
        }
        harness.clock.advance(by: until.timeIntervalSince(harness.clock.now) + 1)
        await harness.model.refresh(id: id, userInitiated: false)
        guard case .open(let reopenedUntil) = harness.model.circuitBreakers[id]?.state else {
            Issue.record("Expected circuit to reopen")
            return
        }
        #expect(harness.model.snapshot(for: id)?.status == .failed(AppModel.nextAttemptMessage(until: reopenedUntil)))
    }

    @Test func userInitiatedRefreshCanProbeAnOpenCircuit() async {
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: [account]), kinds: [.codex])
        await harness.model.loadSavedState()
        let id = account.id
        await harness.script.queue(Array(repeating: offline(), count: 5) + [ok(0.7)], for: id)
        for index in 0..<5 {
            await harness.model.refresh(id: id, userInitiated: false)
            if index < 4 { harness.clock.advance(by: 1900) }
        }
        #expect(await harness.script.callCount(for: id) == 5)
        harness.clock.advance(by: 10)
        await harness.model.refresh(id: id, userInitiated: true)
        #expect(await harness.script.callCount(for: id) == 6)
        #expect(harness.model.snapshot(for: id)?.status == .ok)
    }
}
