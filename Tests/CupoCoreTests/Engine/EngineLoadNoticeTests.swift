import Foundation
import Testing
@testable import CupoCore

/// The load notices the storage reports are shown as the storage error, and a later save does not remove them (S1).
@MainActor
@Suite struct EngineLoadNoticeTests {
    private let notices = ["2 saved agents could not be read and were left out. A copy of the original file was kept in Cupo’s data folder."]

    @Test func aLoadNoticeBecomesTheStorageErrorAfterLoadingAndIsReturnedOnce() async throws {
        let storage = EngineFlakyStorage(inner: InMemoryAppStorage(accounts: []), notices: notices)
        let harness = EngineHarness(storage: storage, kinds: [.codex])

        await harness.model.loadSavedState()

        #expect(harness.model.lastStorageError == notices.joined(separator: " "))
        #expect(storage.consumeLoadNotices().isEmpty)
    }

    @Test func aSuccessfulSaveDoesNotClearALoadNotice() async throws {
        let storage = EngineFlakyStorage(inner: InMemoryAppStorage(accounts: []), notices: notices)
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()

        harness.model.addAccount(EngineFixtures.account("Codex", id: EngineFixtures.codexID))
        harness.model.settings.refreshIntervalSeconds = 900

        #expect(harness.model.lastStorageError == notices.joined(separator: " "))
    }

    @Test func aFailureIsShownAfterTheNoticeAndTheNoticeRemainsWhenItResolves() async throws {
        let storage = EngineFlakyStorage(inner: InMemoryAppStorage(accounts: []), notices: notices)
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()

        storage.setFailingSaves(true)
        harness.model.addAccount(EngineFixtures.account("First", id: EngineFixtures.codexID))
        #expect(harness.model.lastStorageError
            == notices.joined(separator: " ") + " Cupo could not save your agents. Recent changes may be lost when Cupo quits.")

        storage.setFailingSaves(false)
        harness.model.addAccount(EngineFixtures.account("Second", id: EngineFixtures.grokBotID))
        #expect(harness.model.lastStorageError == notices.joined(separator: " "))
    }

    @Test func noticesDoNotRepeatWhenTheStateIsLoadedAgain() async throws {
        let storage = EngineFlakyStorage(inner: InMemoryAppStorage(accounts: []), notices: notices)
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()

        await harness.model.loadSavedState()

        #expect(harness.model.lastStorageError == notices.joined(separator: " "))
    }

    @Test func aStorageWithoutNoticesShowsNoStorageError() async throws {
        let harness = EngineHarness(storage: InMemoryAppStorage(accounts: []), kinds: [.codex])
        await harness.model.loadSavedState()

        #expect(harness.model.lastStorageError == nil)
    }
}
