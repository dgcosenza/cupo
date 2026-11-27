import Foundation
import Testing
@testable import CupoCore

/// The scheduler never waits on a refresh that will not finish, and a clock set back neither silences nor
/// postpones a refresh (F2, F5).
@MainActor
@Suite struct EngineSchedulerTests {
    let codex = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
    let grok = EngineFixtures.account("Grok Bot", provider: .grokBot, id: EngineFixtures.grokBotID, sortIndex: 1)

    /// A loaded model over `accounts`, with scripted providers for Codex and Grok Bot.
    func makeHarness(_ accounts: [AgentAccount]) async -> EngineHarness {
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: accounts), kinds: [.codex, .grokBot])
        await harness.model.loadSavedState()
        return harness
    }

    func ok(_ used: Double) -> EngineStep {
        .reading(EngineFixtures.reading([EngineFixtures.window(used: used)]))
    }

    @Test func aProviderThatNeverAnswersIsAbandonedAtTheDeadline() async {
        let harness = await makeHarness([codex])
        harness.model.fetchDeadline = .milliseconds(100)
        await harness.script.holdFetches()

        await harness.model.refresh(id: codex.id, userInitiated: false)

        #expect(harness.model.snapshot(for: codex.id)?.status == .failed("The provider did not answer in time."))
        #expect(!harness.model.isRefreshing(codex.id))
        await harness.script.releaseHeldFetches()
    }

    @Test func aReplyThatArrivesAfterTheDeadlineIsIgnored() async {
        let harness = await makeHarness([codex])
        harness.model.fetchDeadline = .milliseconds(100)
        await harness.script.queue([ok(0.9)], for: codex.id)
        await harness.script.holdFetches()
        await harness.model.refresh(id: codex.id, userInitiated: false)

        // The deadline already ended the attempt. Once the late reply has returned, nothing can have changed the snapshot.
        await harness.script.releaseHeldFetches()
        await harness.script.waitUntilFinished(1)

        #expect(harness.model.snapshot(for: codex.id)?.status == .failed("The provider did not answer in time."))
        #expect(harness.model.snapshot(for: codex.id)?.windows.isEmpty == true)
    }

    @Test func aHungAccountDoesNotStopTheOtherAccounts() async {
        let harness = await makeHarness([codex, grok])
        await harness.script.queue([ok(0.1)], for: codex.id)
        await harness.script.queue([ok(0.2), ok(0.3)], for: grok.id)
        await harness.script.holdFetches(for: codex.id)

        harness.model.startDueRefreshes()
        await harness.script.waitUntilHeld(1)
        await harness.model.backgroundRefreshes[grok.id]?.value
        #expect(harness.model.snapshot(for: grok.id)?.status == .ok)
        #expect(harness.model.isRefreshing(codex.id))

        harness.clock.advance(by: 400)
        harness.model.startDueRefreshes()
        await harness.model.backgroundRefreshes[grok.id]?.value
        let grokCalls = await harness.script.callCount(for: grok.id)
        #expect(grokCalls == 2)
        #expect(harness.model.isRefreshing(codex.id))

        await harness.script.releaseHeldFetches()
        await harness.model.backgroundRefreshes[codex.id]?.value
        #expect(harness.model.snapshot(for: codex.id)?.status == .ok)
    }

    @Test func aScheduledStartReturnsBeforeItsRefreshFinishes() async {
        let harness = await makeHarness([codex])
        await harness.script.queue([ok(0.1)], for: codex.id)
        await harness.script.holdFetches(for: codex.id)

        harness.model.startDueRefreshes()
        await harness.script.waitUntilHeld(1)

        #expect(harness.model.isRefreshing(codex.id))
        #expect(harness.model.backgroundRefreshes.count == 1)
        await harness.script.releaseHeldFetches()
        await harness.model.backgroundRefreshes[codex.id]?.value
        #expect(harness.model.backgroundRefreshes.isEmpty)
    }

    @Test func noMoreThanThreeScheduledRefreshesAreInFlightAtOnce() async {
        let accounts = (0..<4).map { index in
            EngineFixtures.account("Codex \(index)", id: UUID(), sortIndex: index)
        }
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: accounts), kinds: [.codex])
        await harness.model.loadSavedState()
        for entry in accounts {
            await harness.script.queue([ok(0.1)], for: entry.id)
        }

        await harness.script.holdFetches()
        harness.model.startDueRefreshes()
        await harness.script.waitUntilHeld(3)
        // Every due account has a background refresh; the read slots hold the fourth one back.
        #expect(harness.model.backgroundRefreshes.count == 4)
        #expect(await harness.script.heldCount == 3)

        await harness.script.releaseHeldFetches()
        for task in Array(harness.model.backgroundRefreshes.values) {
            await task.value
        }
        harness.model.startDueRefreshes()
        for task in Array(harness.model.backgroundRefreshes.values) {
            await task.value
        }
        var total = 0
        for entry in accounts {
            total += await harness.script.callCount(for: entry.id)
        }
        #expect(total == 4)
        #expect(await harness.script.peakInFlight == 3)
    }

    @Test func everyDueAccountStartsInOnePassAndNoMoreThanThreeReadsRunAtOnce() async {
        let accounts = (0..<8).map { index in
            EngineFixtures.account("Codex \(index)", id: UUID(), sortIndex: index)
        }
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: accounts), kinds: [.codex])
        await harness.model.loadSavedState()
        for entry in accounts {
            await harness.script.queue([ok(0.1)], for: entry.id)
        }
        await harness.script.holdFetches()

        harness.model.startDueRefreshes()

        // All eight start in this one pass, before any of them has read anything.
        #expect(harness.model.backgroundRefreshes.count == 8)
        for entry in accounts {
            #expect(harness.model.backgroundRefreshes[entry.id] != nil)
        }
        await harness.script.waitUntilHeld(3)
        #expect(await harness.script.heldCount == 3)

        await harness.script.releaseHeldFetches()
        for task in Array(harness.model.backgroundRefreshes.values) {
            await task.value
        }

        #expect(await harness.script.peakInFlight == 3)
        for entry in accounts {
            #expect(await harness.script.callCount(for: entry.id) == 1)
            #expect(harness.model.snapshot(for: entry.id)?.status == .ok)
        }
        #expect(harness.model.backgroundRefreshes.isEmpty)
    }

    @Test func aRefreshButtonPressAfterTheClockWasSetBackStillRefreshes() async {
        let harness = await makeHarness([codex])
        await harness.script.queue([ok(0.3), ok(0.35)], for: codex.id)
        await harness.model.refresh(id: codex.id)

        harness.clock.advance(by: -3600)
        await harness.model.refresh(id: codex.id)

        let calls = await harness.script.callCount(for: codex.id)
        #expect(calls == 2)
    }

    @Test func aNewEnabledAccountShowsDataWithoutWaitingForTheNextPass() async {
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: []), kinds: [.codex])
        await harness.model.loadSavedState()
        let added = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
        await harness.script.queue([ok(0.3)], for: added.id)

        harness.model.addAccount(added)
        await harness.model.editRefreshTasks[added.id]?.value

        #expect(harness.model.snapshot(for: added.id)?.status == .ok)
        #expect(harness.model.snapshot(for: added.id)?.windows.first?.usedFraction == 0.3)
        #expect(await harness.script.callCount(for: added.id) == 1)
    }

    @Test func aNewDisabledAccountIsNotRefreshedUntilItIsEnabled() async {
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: []), kinds: [.codex])
        await harness.model.loadSavedState()
        let added = EngineFixtures.account("Codex", id: EngineFixtures.codexID, enabled: false)

        harness.model.addAccount(added)

        #expect(harness.model.editRefreshTasks[added.id] == nil)
        #expect(await harness.script.callCount(for: added.id) == 0)
        #expect(harness.model.snapshot(for: added.id) == nil)
    }

    @Test func aNewAccountIsNotReadBeforeTheSavedStateIsLoaded() async {
        // Loading replaces the accounts, so nothing is read until it has happened.
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: []), kinds: [.codex])
        let added = EngineFixtures.account("Codex", id: EngineFixtures.codexID)

        harness.model.addAccount(added)

        #expect(harness.model.editRefreshTasks[added.id] == nil)
        #expect(await harness.script.callCount(for: added.id) == 0)
    }

    @Test func aDuplicatedEnabledAccountIsRefreshedAtOnce() async {
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: [codex]), kinds: [.codex])
        await harness.model.loadSavedState()

        let copy = harness.model.duplicateAccount(id: codex.id)
        let copyID = copy?.id ?? UUID()
        await harness.model.editRefreshTasks[copyID]?.value

        // The copy is a new id, so the script has no reply queued for it: the attempt is still made, at once.
        #expect(harness.model.snapshot(for: copyID) != nil)
        #expect(await harness.script.callCount(for: copyID) == 1)
    }

    @Test func aDuplicatedDisabledAccountIsNotRefreshed() async {
        let paused = EngineFixtures.account("Codex", id: EngineFixtures.codexID, enabled: false)
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: [paused]), kinds: [.codex])
        await harness.model.loadSavedState()

        let copy = harness.model.duplicateAccount(id: paused.id)

        #expect(copy?.isEnabled == false)
        #expect(harness.model.editRefreshTasks[copy?.id ?? UUID()] == nil)
        #expect(await harness.script.callCount(for: copy?.id ?? UUID()) == 0)
    }

    @Test func aLastAttemptAheadOfAnEarlierClockIsDueAtOnce() async {
        let harness = await makeHarness([codex])
        await harness.script.queue([ok(0.3), ok(0.35)], for: codex.id)
        await harness.model.refresh(id: codex.id, userInitiated: false)

        harness.clock.advance(by: -600)
        #expect(harness.model.nextRefreshDate(for: codex.id) == harness.clock.now)
        harness.model.startDueRefreshes()
        await harness.model.backgroundRefreshes[codex.id]?.value

        let calls = await harness.script.callCount(for: codex.id)
        #expect(calls == 2)
    }
}
