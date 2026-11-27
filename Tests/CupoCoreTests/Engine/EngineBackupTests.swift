import Foundation
import Testing
@testable import CupoCore

@MainActor
@Suite("Backup restore in the app model")
struct EngineBackupTests {
    private let codex = EngineFixtures.account("Codex", id: EngineFixtures.codexID, sortIndex: 0)
    private let grok = EngineFixtures.account("Grok Bot", provider: .grokBot, id: EngineFixtures.grokBotID, sortIndex: 1)

    private func loadedHarness() async -> (EngineHarness, InMemoryAppStorage) {
        let storage = InMemoryAppStorage(accounts: [codex, grok], settings: AppSettings())
        let harness = EngineHarness(storage: storage, kinds: [.codex, .grokBot])
        await harness.model.loadSavedState()
        return (harness, storage)
    }

    @Test func restoringReplacesAgentsSettingsAndReadings() async throws {
        let (harness, storage) = await loadedHarness()
        harness.model.replaceSnapshots([
            codex.id: EngineFixtures.snapshot(codex.id, windows: [EngineFixtures.window(used: 0.4)])
        ])
        let restored = EngineFixtures.account("Codex restored", id: UUID(), enabled: false, sortIndex: 42)
        var settings = AppSettings()
        settings.appearance = .light
        settings.displayMode = .used
        settings.menuBarAccountID = UUID() // not among the restored agents
        let data = try BackupDocument.encode(accounts: [restored], settings: settings, exportedAt: EngineFixtures.start)

        let count = try harness.model.restoreBackup(data)

        #expect(count == 1)
        #expect(harness.model.accounts.map(\.name) == ["Codex restored"])
        #expect(harness.model.accounts.map(\.sortIndex) == [0])
        #expect(harness.model.settings.appearance == .light)
        #expect(harness.model.settings.displayMode == .used)
        #expect(harness.model.settings.menuBarAccountID == nil)
        #expect(harness.model.snapshots.isEmpty)
        #expect(try storage.loadAccounts()?.map(\.name) == ["Codex restored"])
        #expect(try storage.loadSettings().appearance == .light)
        #expect(try storage.loadSnapshots().isEmpty)
    }

    @Test func aForeignFileChangesNothing() async throws {
        let (harness, _) = await loadedHarness()
        let before = harness.model.accounts
        #expect(throws: BackupError.notACupoBackup) {
            try harness.model.restoreBackup(Data("{\"format\":\"other\"}".utf8))
        }
        #expect(harness.model.accounts == before)
    }

    @Test func aRestoreThatCannotBeSavedChangesNothing() async throws {
        let inner = InMemoryAppStorage(accounts: [codex, grok], settings: AppSettings())
        let storage = EngineFlakyStorage(inner: inner)
        let harness = EngineHarness(storage: storage, kinds: [.codex, .grokBot])
        await harness.model.loadSavedState()
        let restored = EngineFixtures.account("Codex restored", id: UUID(), enabled: false)
        let data = try BackupDocument.encode(accounts: [restored], settings: AppSettings(), exportedAt: EngineFixtures.start)

        let beforeAccounts = harness.model.accounts
        let beforeSettings = harness.model.settings
        let beforeSnapshots = harness.model.snapshots
        storage.setFailingSaves(true)
        #expect(throws: BackupError.restoreNotSaved) {
            try harness.model.restoreBackup(data)
        }

        #expect(harness.model.accounts == beforeAccounts)
        #expect(harness.model.settings == beforeSettings)
        #expect(harness.model.snapshots == beforeSnapshots)
        #expect(try storage.loadAccounts() == beforeAccounts)
        #expect(try storage.loadSettings() == beforeSettings)
        #expect(try storage.loadSnapshots() == beforeSnapshots)
    }

    @Test func aRestoreIsRefusedWhenTheCurrentAgentsCouldNotBeRead() async throws {
        let inner = InMemoryAppStorage(accounts: [codex, grok], settings: AppSettings())
        let storage = EngineFlakyStorage(inner: inner)
        storage.setFailingAccountLoads(true)
        let harness = EngineHarness(storage: storage, kinds: [.codex, .grokBot])
        await harness.model.loadSavedState()
        let restored = EngineFixtures.account("Codex restored", id: UUID(), enabled: false)
        let data = try BackupDocument.encode(accounts: [restored], settings: AppSettings(), exportedAt: EngineFixtures.start)

        #expect(throws: BackupError.currentDataUnreadable) {
            try harness.model.restoreBackup(data)
        }
        #expect(harness.model.accounts.isEmpty)
        storage.setFailingAccountLoads(false)
        #expect(try storage.loadAccounts()?.map(\.name) == ["Codex", "Grok Bot"])
    }

    @Test func restoringDropsTheHistoryOfAgentsItRemovesOrReconfigures() async throws {
        let (harness, storage) = await loadedHarness()
        try storage.appendHistory(
            [HistoryPoint(windowID: "five_hour", timestamp: EngineFixtures.start, usedFraction: 0.4, resetsAt: nil)],
            accountID: codex.id
        )
        // The backup changes Codex to a hand-maintained agent and omits Grok Bot.
        let reconfigured = EngineFixtures.account("Codex", provider: .manual, id: codex.id, sortIndex: 0)
        let data = try BackupDocument.encode(accounts: [reconfigured], settings: AppSettings(), exportedAt: EngineFixtures.start)

        try harness.model.restoreBackup(data)

        #expect(try storage.loadHistory(accountID: codex.id).isEmpty)
        #expect(try storage.loadHistory(accountID: grok.id).isEmpty)
    }

    @Test func theBackupOfARunningModelRestoresIt() async throws {
        let (harness, _) = await loadedHarness()
        let data = try harness.model.makeBackup(at: EngineFixtures.start)
        let backup = try BackupDocument.decode(data)
        #expect(backup.accounts == harness.model.accounts)
        #expect(backup.settings == harness.model.settings)
        #expect(backup.exportedAt == EngineFixtures.start)
    }
}
