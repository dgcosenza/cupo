import Foundation
import Testing
@testable import CupoCore

@MainActor
@Suite struct EngineLifecycleTests {
    @Test func firstLaunchCreatesNoAccountAndAsksAboutTheDetectedAgentsInCatalogOrderNeverAManualOne() async throws {
        let storage = InMemoryAppStorage()
        let harness = EngineHarness(
            storage: storage,
            kinds: [.grokBot, .codex, .manual, .claudeCode],
            detections: [
                .grokBot: .found("Signed in"),
                .codex: .found("Signed in"),
                .manual: .found("Always available"),
                .claudeCode: .notFound("Not installed"),
            ]
        )
        await harness.model.loadSavedState()
        #expect(harness.model.hasLoaded)
        #expect(harness.model.accounts.isEmpty)
        #expect(harness.model.pendingDiscoveryScope == .firstLaunch)
        #expect(harness.model.pendingDiscovery.map(\.id) == ["provider:codex", "provider:grokBot"])
        let saved = try storage.loadAccounts()
        #expect(saved == nil, "The first launch saves nothing until the user answers")
    }

    @Test func aLaterLaunchNeverImports() async throws {
        let mine = EngineFixtures.account("Mine", provider: .claudeCode, id: EngineFixtures.claudeID)
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: [mine]), kinds: [.codex],
                                    detections: [.codex: .found("Signed in")])
        await harness.model.loadSavedState()
        #expect(harness.model.accounts.map(\.id) == [EngineFixtures.claudeID])
        #expect(harness.model.hasLoaded)
    }

    @Test func anEmptyFirstLaunchIsSavedOnceTheUserAnswersSoTheNextLaunchIsNotAFirstLaunch() async throws {
        let storage = InMemoryAppStorage()
        let first = EngineHarness(storage: storage, kinds: [.codex], detections: [:])
        await first.model.loadSavedState()
        #expect(first.model.accounts.isEmpty)
        let unsaved = try storage.loadAccounts()
        #expect(unsaved == nil)

        first.model.dismissPendingDiscovery()
        let saved = try storage.loadAccounts()
        #expect(saved == [])

        let second = EngineHarness(storage: storage, kinds: [.codex], detections: [.codex: .found("Signed in")])
        await second.model.loadSavedState()
        #expect(second.model.accounts.isEmpty)
        #expect(second.model.pendingDiscoveryScope == nil)
    }

    @Test func startIsIdempotentAndRestartsTheSchedulerAfterStop() async {
        let codex = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: [codex]), kinds: [.codex],
                                    detections: [.codex: .found("Signed in")])
        await harness.model.start()
        await harness.model.start()
        #expect(harness.model.accounts.count == 1)
        #expect(harness.model.schedulerTask != nil)

        harness.model.stop()
        #expect(harness.model.schedulerTask == nil)

        await harness.model.start()
        #expect(harness.model.schedulerTask != nil)
        #expect(harness.model.accounts.count == 1)
        harness.model.stop()
    }

    @Test func terminationDoesNotSaveAnInFlightRefreshThatFinishesAfterward() async throws {
        let account = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
        let storage = InMemoryAppStorage(accounts: [account])
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()
        await harness.script.holdFetches(for: account.id)
        let refresh = Task { await harness.model.refresh(id: account.id) }
        await harness.script.waitUntilHeld(1)

        await harness.model.prepareForTermination()
        await harness.script.releaseHeldFetches()
        await refresh.value

        #expect(harness.model.snapshot(for: account.id) == nil)
        #expect(!harness.model.isRefreshing(account.id))
        #expect(try storage.loadSnapshots().isEmpty)
    }

    @Test func storedSettingsAndSnapshotsAreRestoredAndSnapshotsOfMissingAccountsAreDropped() async throws {
        let account = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
        var settings = AppSettings()
        settings.refreshIntervalSeconds = 600
        let storage = InMemoryAppStorage(accounts: [account], settings: settings)
        let ghostID = UUID()
        try storage.saveSnapshots([
            account.id: EngineFixtures.snapshot(account.id, windows: [EngineFixtures.window(used: 0.3)]),
            ghostID: EngineFixtures.snapshot(ghostID, windows: [EngineFixtures.window(used: 0.9)]),
        ])
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()
        #expect(harness.model.settings.refreshIntervalSeconds == 600)
        #expect(harness.model.snapshot(for: account.id)?.windows.count == 1)
        #expect(harness.model.snapshots[ghostID] == nil)
    }

    @Test func aFailedLoadIsReportedAndTheUnreadFileIsNeverOverwritten() async throws {
        let inner = InMemoryAppStorage(accounts: [EngineFixtures.account("Codex", id: EngineFixtures.codexID)])
        let storage = EngineFlakyStorage(inner: inner)
        storage.setFailingLoads(true)
        let harness = EngineHarness(storage: storage, kinds: [.codex],
                                    detections: [.codex: .found("Signed in")])
        await harness.model.loadSavedState()
        #expect(harness.model.hasLoaded)
        #expect(harness.model.accounts.isEmpty)
        #expect(harness.model.lastStorageError != nil)

        storage.setFailingLoads(false)
        harness.model.addAccount(EngineFixtures.account("New", id: EngineFixtures.grokBotID))
        #expect(harness.model.accounts.map(\.name) == ["New"])
        #expect(harness.model.lastStorageError != nil)
        let stored = try inner.loadAccounts()
        #expect(stored?.map(\.name) == ["Codex"])
    }

    @Test func aFailedSaveIsReportedAndTheNextSuccessClearsIt() async throws {
        let storage = EngineFlakyStorage(inner: InMemoryAppStorage(accounts: []))
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()

        storage.setFailingSaves(true)
        harness.model.addAccount(EngineFixtures.account("First", id: EngineFixtures.codexID))
        #expect(harness.model.accounts.map(\.name) == ["First"])
        #expect(harness.model.lastStorageError == "Cupo could not save your agents. Recent changes may be lost when Cupo quits.")

        storage.setFailingSaves(false)
        harness.model.addAccount(EngineFixtures.account("Second", id: EngineFixtures.grokBotID))
        #expect(harness.model.lastStorageError == nil)
        let stored = try storage.loadAccounts()
        #expect(stored?.map(\.name) == ["First", "Second"])
    }

    @Test func settingsAndOnboardingAreWrittenWhenAssigned() throws {
        let storage = InMemoryAppStorage()
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        harness.model.settings.refreshIntervalSeconds = 900
        harness.model.completeOnboarding()
        let stored = try storage.loadSettings()
        #expect(stored.refreshIntervalSeconds == 900)
        #expect(stored.hasCompletedOnboarding)
        #expect(harness.model.settings == stored)
    }

    @Test func aSuccessfulWriteOfAnotherFileDoesNotClearAFailedOne() async throws {
        let storage = EngineFlakyStorage(inner: InMemoryAppStorage(accounts: []))
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()

        storage.setFailingSaves(true)
        harness.model.addAccount(EngineFixtures.account("First", id: EngineFixtures.codexID))
        let accountsError = try #require(harness.model.lastStorageError)

        storage.setFailingSaves(false)
        harness.model.settings.refreshIntervalSeconds = 900
        #expect(harness.model.lastStorageError == accountsError)

        harness.model.addAccount(EngineFixtures.account("Second", id: EngineFixtures.grokBotID))
        #expect(harness.model.lastStorageError == nil)
        let stored = try storage.loadAccounts()
        #expect(stored?.map(\.name) == ["First", "Second"])
    }

    @Test func theNewestUnresolvedFailureIsReportedUntilEveryFailureIsResolved() async throws {
        let storage = EngineFlakyStorage(inner: InMemoryAppStorage(accounts: []))
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()

        storage.setFailingSaves(true)
        harness.model.settings.refreshIntervalSeconds = 900
        harness.model.addAccount(EngineFixtures.account("First", id: EngineFixtures.codexID))
        storage.setFailingSaves(false)
        #expect(harness.model.lastStorageError
            == "Cupo could not save your agents. Recent changes may be lost when Cupo quits.")

        harness.model.addAccount(EngineFixtures.account("Second", id: EngineFixtures.grokBotID))
        #expect(harness.model.lastStorageError == "Cupo could not save your settings.")

        harness.model.settings.refreshIntervalSeconds = 1200
        #expect(harness.model.lastStorageError == nil)
    }

    @Test func aStopWhileTheFirstLaunchLoadRunsKeepsTheSchedulerOff() async {
        let harness = EngineHarness(storage: InMemoryAppStorage(), kinds: [.codex],
                                    detections: [.codex: .found("Signed in")])
        await harness.script.holdDetections()
        let starting = Task { await harness.model.start() }
        await harness.script.waitUntilDetectionHeld()

        harness.model.stop()
        await harness.script.releaseDetections()
        await starting.value
        #expect(harness.model.hasLoaded)
        #expect(harness.model.pendingDiscoveryScope == .firstLaunch)
        #expect(harness.model.schedulerTask == nil)
    }

    @Test func aCancelledAttemptLeavesTheScheduleAsItWas() async {
        let account = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: [account]), kinds: [.codex])
        await harness.model.loadSavedState()
        let id = account.id
        let reading = EngineFixtures.reading([EngineFixtures.window(used: 0.3)])
        await harness.script.queue([.reading(reading), .cancelled], for: id)
        await harness.model.refresh(id: id, userInitiated: false)
        let due = harness.model.nextRefreshDate(for: id)

        harness.clock.advance(by: 300)
        await harness.model.refresh(id: id, userInitiated: false)
        #expect(harness.model.nextRefreshDate(for: id) == due)
        #expect(harness.model.snapshot(for: id)?.status == .ok)
        #expect(harness.model.isRefreshing(id) == false)
    }

    @Test func aStartAfterAStopDuringTheLoadStartsTheSchedulerOnce() async {
        // The load waits on the detection of one agent that has not been asked about yet, so the stop and the second start
        // both happen while the load is still running.
        let codex = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
        let storage = InMemoryAppStorage(accounts: [codex], settings: onboardedSettings(unofferedKinds: [.geminiApp]))
        let harness = EngineHarness(storage: storage, kinds: [.codex, .geminiApp],
                                    detections: [.geminiApp: .found("Signed in")])
        await harness.script.holdDetections()
        let first = Task { await harness.model.start() }
        await harness.script.waitUntilDetectionHeld()

        harness.model.stop()
        let second = Task { await harness.model.start() }
        await harness.script.releaseDetections()
        await first.value
        await second.value
        #expect(harness.model.schedulerTask != nil)
        #expect(harness.model.accounts.count == 1)
        harness.model.stop()
    }

    @Test func aQuitBeforeTheSavedStateIsReadWritesNothingOverIt() async throws {
        // This run holds only defaults until the load finishes: a quit now must not replace the saved agents and settings.
        let mine = EngineFixtures.account("Mine", provider: .claudeCode, id: EngineFixtures.claudeID)
        var settings = AppSettings()
        settings.refreshIntervalSeconds = 900
        settings.hasCompletedOnboarding = true
        let storage = InMemoryAppStorage(accounts: [mine], settings: settings)
        let harness = EngineHarness(storage: storage, kinds: [.claudeCode],
                                    detections: [.claudeCode: .found("Signed in")])

        await harness.model.prepareForTermination()

        let savedAccounts = try storage.loadAccounts()
        #expect(savedAccounts == [mine])
        let savedSettings = try storage.loadSettings()
        #expect(savedSettings == settings)
    }

    @Test func sleepCancelsInFlightBackgroundRefreshesCleanly() async {
        let account = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: [account]), kinds: [.codex])
        await harness.model.loadSavedState()
        let id = account.id
        await harness.script.queue([.reading(EngineFixtures.reading([EngineFixtures.window(used: 0.3)]))], for: id)
        await harness.script.holdFetches(for: id)

        harness.model.startDueRefreshes()
        await harness.script.waitUntilHeld(1)
        #expect(harness.model.isRefreshing(id))

        harness.model.handleSleep()
        await harness.model.backgroundRefreshes[id]?.value

        #expect(harness.model.isRefreshing(id) == false)
        #expect(harness.model.snapshot(for: id) == nil)
    }
}
