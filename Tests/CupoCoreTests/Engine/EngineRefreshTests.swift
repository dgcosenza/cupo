import Foundation
import Testing
@testable import CupoCore

/// Collects the notification batches a model hands to its handler.
@MainActor
final class EngineEventLog {
    var batches: [[UsageNotificationEvent]] = []
}

@MainActor
@Suite struct EngineRefreshTests {
    let account = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
    let start = EngineFixtures.start

    /// A loaded model over `accounts` (the Codex account by default) with its clock and storage.
    func makeHarness(settings: AppSettings = AppSettings(), accounts: [AgentAccount]? = nil,
                     kinds: [ProviderKind] = [.codex]) async -> (EngineHarness, InMemoryAppStorage) {
        let storage = InMemoryAppStorage(accounts: accounts ?? [account], settings: settings)
        let harness = EngineHarness(storage: storage, kinds: kinds)
        await harness.model.loadSavedState()
        return (harness, storage)
    }

    /// A successful outcome holding one five-hour window.
    func ok(_ used: Double, resetsAt: Date? = nil) -> EngineStep {
        .reading(EngineFixtures.reading([EngineFixtures.window(used: used, resetsAt: resetsAt)]))
    }

    @Test func aSuccessStoresTheWindowsHistoryAndTheNextRefresh() async throws {
        let (harness, storage) = await makeHarness()
        let id = account.id
        let five = EngineFixtures.window(used: 0.42, resetsAt: start.addingTimeInterval(4 * 3600))
        let weekly = EngineFixtures.window("weekly", kind: .weekly, used: 0.61,
                                           resetsAt: start.addingTimeInterval(5 * 24 * 3600), title: "Weekly")
        await harness.script.queue([.reading(EngineFixtures.reading([five, weekly]))], for: id)

        await harness.model.refresh(id: id)
        let snapshot = try #require(harness.model.snapshot(for: id))
        #expect(snapshot.status == .ok)
        #expect(snapshot.windows == [five, weekly])
        #expect(snapshot.lastSuccessAt == start)
        #expect(snapshot.fetchedAt == start)
        #expect(harness.model.isRefreshing(id) == false)
        #expect(harness.model.nextRefreshDate(for: id) == start.addingTimeInterval(300))
        let saved = try storage.loadSnapshots()
        #expect(saved[id]?.status == .ok)
        let points = try storage.loadHistory(accountID: id)
        #expect(points.map(\.windowID).sorted() == ["five_hour", "weekly"])
    }

    @Test func eachFailureClassSetsItsStatusAndKeepsTheLastGoodWindows() async throws {
        let (harness, _) = await makeHarness()
        let id = account.id
        let windows = [EngineFixtures.window(used: 0.42, resetsAt: start.addingTimeInterval(4 * 3600))]
        await harness.script.queue([.reading(EngineFixtures.reading(windows))], for: id)
        await harness.model.refresh(id: id, userInitiated: false)

        let failures: [(ProviderError, SnapshotStatus)] = [
            (.network("You appear to be offline."), .failed("You appear to be offline.")),
            (.rateLimited(retryAfter: 60), .failed("The provider asked Cupo to wait 60 seconds before retrying.")),
            (.needsAuthentication("Sign in again."), .needsAuthentication("Sign in again.")),
            (.unavailable("Not on this plan."), .unavailable("Not on this plan.")),
            (.invalidResponse("The reply was unreadable."), .failed("The reply was unreadable.")),
            (.notInstalled("Install the tool."), .unavailable("Install the tool.")),
        ]
        for (error, expected) in failures {
            harness.clock.advance(by: 10)
            await harness.script.queue([.failure(error)], for: id)
            await harness.model.refresh(id: id, userInitiated: false)
            let snapshot = try #require(harness.model.snapshot(for: id))
            #expect(snapshot.status == expected)
            #expect(snapshot.windows == windows)
            #expect(snapshot.lastSuccessAt == start)
            // Reset resilience state so the test exercises each failure class mapping independently.
            harness.model.consecutiveFailures[id] = 0
            harness.model.lastErrors[id] = nil
            harness.model.backoffRandomUnit[id] = nil
            harness.model.circuitBreakers[id] = nil
        }
    }

    @Test func aNonProviderErrorBecomesAnInvalidResponse() async throws {
        let (harness, _) = await makeHarness()
        await harness.script.queue([.foreignError], for: account.id)
        await harness.model.refresh(id: account.id, userInitiated: false)
        #expect(harness.model.snapshot(for: account.id)?.status == .failed("Unexpected error."))
    }

    @Test func aCancelledAttemptRecordsNothingAndClearsTheMark() async {
        let (harness, _) = await makeHarness()
        await harness.script.queue([.cancelled], for: account.id)
        await harness.model.refresh(id: account.id, userInitiated: false)
        #expect(harness.model.snapshot(for: account.id) == nil)
        #expect(harness.model.isRefreshing(account.id) == false)
    }

    @Test func aRefreshAskedForWhileOneIsRunningIsIgnored() async {
        let (harness, _) = await makeHarness()
        let id = account.id
        await harness.script.queue([ok(0.3)], for: id)
        await harness.script.holdFetches()
        let first = Task { await harness.model.refresh(id: id, userInitiated: false) }
        await harness.script.waitUntilHeld(1)
        #expect(harness.model.isRefreshing(id))

        await harness.model.refresh(id: id, userInitiated: false)
        await harness.model.refresh(id: id, userInitiated: true)
        let calls = await harness.script.callCount(for: id)
        #expect(calls == 1)

        await harness.script.releaseHeldFetches()
        await first.value
        #expect(harness.model.snapshot(for: id)?.status == .ok)
        #expect(harness.model.isRefreshing(id) == false)
    }

    @Test func aPassSkipsDisabledAccountsAndAUserRefreshDoesNot() async {
        let disabled = EngineFixtures.account("Grok Bot", provider: .grokBot, id: EngineFixtures.grokBotID,
                                              enabled: false, sortIndex: 1)
        let (harness, _) = await makeHarness(accounts: [account, disabled], kinds: [.codex, .grokBot])
        await harness.script.queue([ok(0.5)], for: disabled.id)
        await harness.script.queue([ok(0.3)], for: account.id)

        await harness.model.tick()
        let passCalls = await harness.script.callCount(for: disabled.id)
        #expect(passCalls == 0)
        #expect(harness.model.nextRefreshDate(for: disabled.id) == nil)

        await harness.model.refresh(id: disabled.id, userInitiated: false)
        let automaticCalls = await harness.script.callCount(for: disabled.id)
        #expect(automaticCalls == 0)

        await harness.model.refresh(id: disabled.id, userInitiated: true)
        let userCalls = await harness.script.callCount(for: disabled.id)
        #expect(userCalls == 1)
    }

    @Test func aUserRefreshWithinFiveSecondsOfTheLastAttemptIsIgnored() async {
        let (harness, _) = await makeHarness()
        let id = account.id
        await harness.script.queue([ok(0.3), ok(0.35)], for: id)
        await harness.model.refresh(id: id)
        harness.clock.advance(by: 2)
        await harness.model.refresh(id: id)
        let early = await harness.script.callCount(for: id)
        #expect(early == 1)

        harness.clock.advance(by: 4)
        await harness.model.refresh(id: id)
        let later = await harness.script.callCount(for: id)
        #expect(later == 2)
    }

    @Test func tickFollowsTheRefreshIntervalWithAnAdvancingClock() async {
        let (harness, _) = await makeHarness()
        let id = account.id
        await harness.script.queue([ok(0.3), ok(0.35)], for: id)
        await harness.model.tick()
        await harness.model.tick()
        let first = await harness.script.callCount(for: id)
        #expect(first == 1)

        harness.clock.advance(by: 299)
        await harness.model.tick()
        let beforeInterval = await harness.script.callCount(for: id)
        #expect(beforeInterval == 1)

        harness.clock.advance(by: 1)
        await harness.model.tick()
        let atInterval = await harness.script.callCount(for: id)
        #expect(atInterval == 2)
    }

    @Test func transientFailuresBackOffAcrossPassesWithAnAdvancingClock() async {
        let (harness, _) = await makeHarness()
        let id = account.id
        let offline = EngineStep.failure(.network("You appear to be offline."))
        await harness.script.queue([offline, offline, ok(0.3)], for: id)

        await harness.model.tick()
        harness.clock.advance(by: 59)
        await harness.model.tick()
        let beforeFirstBackOff = await harness.script.callCount(for: id)
        #expect(beforeFirstBackOff == 1)

        harness.clock.advance(by: 1)
        await harness.model.tick()
        let afterFirstBackOff = await harness.script.callCount(for: id)
        #expect(afterFirstBackOff == 2)

        harness.clock.advance(by: 119)
        await harness.model.tick()
        let beforeSecondBackOff = await harness.script.callCount(for: id)
        #expect(beforeSecondBackOff == 2)

        harness.clock.advance(by: 1)
        await harness.model.tick()
        let recovered = await harness.script.callCount(for: id)
        #expect(recovered == 3)
        #expect(harness.model.snapshot(for: id)?.status == .ok)

        harness.clock.advance(by: 299)
        await harness.model.tick()
        let afterRecovery = await harness.script.callCount(for: id)
        #expect(afterRecovery == 3)
    }

    @Test func aBlockedFailureWaitsTenMinutesBeforeTheNextAttempt() async {
        let (harness, _) = await makeHarness()
        let id = account.id
        await harness.script.queue([.failure(.needsAuthentication("Sign in again.")), ok(0.3)], for: id)
        await harness.model.tick()
        harness.clock.advance(by: 599)
        await harness.model.tick()
        let beforeRetry = await harness.script.callCount(for: id)
        #expect(beforeRetry == 1)

        harness.clock.advance(by: 1)
        await harness.model.tick()
        let atRetry = await harness.script.callCount(for: id)
        #expect(atRetry == 2)
        #expect(harness.model.snapshot(for: id)?.status == .ok)
    }

    @Test func aResetPullsTheNextAttemptForwardToTwentySecondsAfterIt() async {
        var settings = AppSettings()
        settings.refreshIntervalSeconds = 1800
        let (harness, _) = await makeHarness(settings: settings)
        let id = account.id
        let reset = start.addingTimeInterval(600)
        await harness.script.queue([ok(0.5, resetsAt: reset), ok(0.0, resetsAt: start.addingTimeInterval(18_600))],
                                   for: id)
        await harness.model.tick()
        #expect(harness.model.nextRefreshDate(for: id) == start.addingTimeInterval(620))

        harness.clock.advance(by: 619)
        await harness.model.tick()
        let beforeReset = await harness.script.callCount(for: id)
        #expect(beforeReset == 1)

        harness.clock.advance(by: 1)
        await harness.model.tick()
        let afterReset = await harness.script.callCount(for: id)
        #expect(afterReset == 2)
    }

    @Test func historyGetsAPointOnlyWhenUsageMovesOrThirtyMinutesPass() async throws {
        let (harness, storage) = await makeHarness()
        let id = account.id
        let reset = start.addingTimeInterval(18_000)
        await harness.script.queue([ok(0.2, resetsAt: reset), ok(0.2, resetsAt: reset), ok(0.25, resetsAt: reset)],
                                   for: id)
        await harness.model.refresh(id: id, userInitiated: false)
        harness.clock.advance(by: 10)
        await harness.model.refresh(id: id, userInitiated: false)
        harness.clock.advance(by: 10)
        await harness.model.refresh(id: id, userInitiated: false)

        #expect(harness.model.history(for: id, windowID: "five_hour").map(\.usedFraction) == [0.2, 0.25])
        let stored = try storage.loadHistory(accountID: id)
        #expect(stored.count == 2)
    }

    @Test func thresholdNotificationsFireOncePerPeriodAndTheLedgerSurvivesARestart() async throws {
        let (harness, storage) = await makeHarness()
        let id = account.id
        let reset = start.addingTimeInterval(18_000)
        await harness.script.queue([ok(0.5, resetsAt: reset), ok(0.85, resetsAt: reset), ok(0.87, resetsAt: reset)],
                                   for: id)
        let log = EngineEventLog()
        harness.model.notificationHandler = { events in log.batches.append(events) }

        await harness.model.refresh(id: id, userInitiated: false)
        #expect(log.batches.isEmpty)
        await harness.model.refresh(id: id, userInitiated: false)
        #expect(log.batches.count == 1)
        #expect(log.batches.first?.first?.kind == .thresholdCrossed(percentUsed: 80))
        await harness.model.refresh(id: id, userInitiated: false)
        #expect(log.batches.count == 1)

        let ledger = try storage.loadNotificationLedger()
        let key = "threshold|\(id.uuidString)|five_hour|80|\(EngineFixtures.periodKey(reset))"
        #expect(ledger.delivered[key] != nil)

        // A restarted app reads the stored ledger, so the same period is not announced again.
        try storage.saveSnapshots([id: EngineFixtures.snapshot(id, windows: [
            EngineFixtures.window(used: 0.70, resetsAt: reset),
        ])])
        let restarted = EngineHarness(storage: storage, kinds: [.codex])
        await restarted.model.loadSavedState()
        await restarted.script.queue([ok(0.85, resetsAt: reset)], for: id)
        let relaunchLog = EngineEventLog()
        restarted.model.notificationHandler = { events in relaunchLog.batches.append(events) }
        await restarted.model.refresh(id: id, userInitiated: false)
        #expect(relaunchLog.batches.isEmpty)
    }

    @Test func aConnectionTestChangesNoState() async throws {
        let (harness, storage) = await makeHarness()
        let id = account.id
        await harness.script.queue([ok(0.3)], for: id)
        let result = await harness.model.testConnection(for: account)
        #expect((try? result.get())?.windows.count == 1)
        #expect(harness.model.snapshot(for: id) == nil)
        #expect(harness.model.isRefreshing(id) == false)
        let saved = try storage.loadSnapshots()
        #expect(saved.isEmpty)
        let points = try storage.loadHistory(accountID: id)
        #expect(points.isEmpty)
        let calls = await harness.script.callCount(for: id)
        #expect(calls == 1)
    }

    @Test func anEditDuringAFetchDiscardsItsOutcomeAndTheNextPassRetries() async {
        let (harness, _) = await makeHarness()
        let id = account.id
        await harness.script.queue([ok(0.3), ok(0.6)], for: id)
        await harness.script.holdFetches()
        let refresh = Task { await harness.model.refresh(id: id, userInitiated: false) }
        await harness.script.waitUntilHeld(1)

        var edited = account
        edited.settings = [ProviderSettingKey.cliPath: "/usr/local/bin/codex"]
        harness.model.updateAccount(edited)
        await harness.model.editRefreshTasks[id]?.value
        await harness.script.releaseHeldFetches()
        await refresh.value
        #expect(harness.model.snapshot(for: id) == nil)
        #expect(harness.model.isRefreshing(id) == false)

        await harness.model.tick()
        #expect(harness.model.snapshot(for: id)?.windows.first?.usedFraction == 0.6)
        let calls = await harness.script.callCount(for: id)
        #expect(calls == 2)
    }

    @Test func tickRunsAtMostThreeRefreshesAtOnce() async {
        let accounts = (0..<4).map { index in
            EngineFixtures.account("Codex \(index)", id: UUID(), sortIndex: index)
        }
        let storage = InMemoryAppStorage(accounts: accounts)
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()
        for entry in accounts {
            await harness.script.queue([ok(0.1)], for: entry.id)
        }

        await harness.script.holdFetches()
        let pass = Task { await harness.model.tick() }
        await harness.script.waitUntilHeld(3)
        let held = await harness.script.heldCount
        #expect(held == 3)

        await harness.script.releaseHeldFetches()
        await pass.value
        let peak = await harness.script.peakInFlight
        #expect(peak == 3)
        var total = 0
        for entry in accounts {
            total += await harness.script.callCount(for: entry.id)
        }
        #expect(total == 4)
    }

    @Test func anAccountWithoutAReaderIsReportedAsUnavailable() async {
        let claude = EngineFixtures.account("Claude Code", provider: .claudeCode, id: EngineFixtures.claudeID)
        let (harness, _) = await makeHarness(accounts: [claude], kinds: [.codex])
        await harness.model.refresh(id: claude.id, userInitiated: false)
        #expect(harness.model.snapshot(for: claude.id)?.status
            == .unavailable("Cupo has no reader for this type of agent."))
    }

    @Test func aFailedSnapshotSaveKeepsTheNumbersInMemoryAndTheNextSuccessClearsTheError() async throws {
        let storage = EngineFlakyStorage(inner: InMemoryAppStorage(accounts: [account]))
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()
        let id = account.id

        storage.setFailingSaves(true)
        await harness.script.queue([ok(0.4)], for: id)
        await harness.model.refresh(id: id, userInitiated: false)
        #expect(harness.model.snapshot(for: id)?.status == .ok)
        #expect(harness.model.lastStorageError != nil)

        storage.setFailingSaves(false)
        await harness.script.queue([ok(0.5)], for: id)
        await harness.model.refresh(id: id, userInitiated: false)
        #expect(harness.model.lastStorageError == nil)
        let saved = try storage.loadSnapshots()
        #expect(saved[id]?.windows.first?.usedFraction == 0.5)
    }

    @Test func refreshAllSkipsDisabledAccountsUnlessAUserAsksForThem() async {
        let disabled = EngineFixtures.account("Grok Bot", provider: .grokBot, id: EngineFixtures.grokBotID,
                                              enabled: false, sortIndex: 1)
        let (harness, _) = await makeHarness(accounts: [account, disabled], kinds: [.codex, .grokBot])
        await harness.script.queue([ok(0.3), ok(0.4)], for: account.id)
        await harness.script.queue([ok(0.5)], for: disabled.id)

        await harness.model.handleWake()
        await harness.model.refreshAll(userInitiated: false)
        let codexCalls = await harness.script.callCount(for: account.id)
        #expect(codexCalls == 2)
        let idleDisabled = await harness.script.callCount(for: disabled.id)
        #expect(idleDisabled == 0)

        await harness.model.refreshAll(userInitiated: true)
        let manualDisabled = await harness.script.callCount(for: disabled.id)
        #expect(manualDisabled == 1)
        let codexAfterDebounce = await harness.script.callCount(for: account.id)
        #expect(codexAfterDebounce == 2)
    }
}
