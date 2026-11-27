import Foundation
import Testing
@testable import CupoCore

/// The scheduler wakes only when it has work, and sleeps with a tolerance so that macOS can coalesce its timer (E4.3).
@MainActor
@Suite struct EngineSchedulerWakeTests {
    let paused = EngineFixtures.account("Codex", id: EngineFixtures.codexID, enabled: false)

    @Test func theSchedulerDoesNotRunWhileNoAccountIsEnabled() async {
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: [paused]), kinds: [.codex])

        await harness.model.start()

        #expect(harness.model.schedulerTask == nil)
        harness.model.stop()
    }

    @Test func enablingAnAccountStartsTheSchedulerAndStoppingEndsIt() async {
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: [paused]), kinds: [.codex])
        await harness.model.start()

        harness.model.setEnabled(true, id: paused.id)
        #expect(harness.model.schedulerTask != nil)

        harness.model.stop()
        #expect(harness.model.schedulerTask == nil)
    }

    @Test func disablingTheLastEnabledAccountEndsTheScheduler() async {
        let enabled = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: [enabled]), kinds: [.codex])
        await harness.model.start()
        #expect(harness.model.schedulerTask != nil)

        harness.model.setEnabled(false, id: enabled.id)

        #expect(harness.model.schedulerTask == nil)
        harness.model.stop()
    }

    @Test func theSleepBetweenPassesMayRunLateByAThirdOfTheTick() {
        #expect(AppModel.schedulerTolerance(for: 15) == 5.0)
        #expect(AppModel.schedulerTolerance(for: 60) == 20.0)
        #expect(AppModel.schedulerTolerance(for: 0) > 0.0)
    }

    @Test func overlappingWakeRefreshesAreCoalescedIntoOnePass() async {
        let account = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: [account]), kinds: [.codex])
        await harness.model.loadSavedState()
        await harness.script.queue([.reading(EngineFixtures.reading([EngineFixtures.window(used: 0.3)])),
                                     .reading(EngineFixtures.reading([EngineFixtures.window(used: 0.4)]))],
                                    for: account.id)
        await harness.script.holdFetches(for: account.id)

        let first = Task { await harness.model.handleWake() }
        await harness.script.waitUntilHeld(1)
        let second = Task { await harness.model.handleWake() }
        await second.value
        let callsDuring = await harness.script.callCount(for: account.id)
        #expect(callsDuring == 1)

        await harness.script.releaseHeldFetches()
        await first.value
        let callsAfter = await harness.script.callCount(for: account.id)
        #expect(callsAfter == 1)
    }
}
