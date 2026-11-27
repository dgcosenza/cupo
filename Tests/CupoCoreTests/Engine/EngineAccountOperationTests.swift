import Foundation
import Testing
@testable import CupoCore

@MainActor
@Suite struct EngineAccountOperationTests {
    let codex = EngineFixtures.account("Codex", id: EngineFixtures.codexID, sortIndex: 0)
    let grok = EngineFixtures.account("Grok Bot", provider: .grokBot, id: EngineFixtures.grokBotID, sortIndex: 1)
    let claude = EngineFixtures.account("Claude Code", provider: .claudeCode, id: EngineFixtures.claudeID,
                                        sortIndex: 2, createdAt: EngineFixtures.start.addingTimeInterval(10))

    /// A loaded model over the three accounts above, with a provider registered for each kind.
    func loadedHarness(settings: AppSettings = AppSettings()) async -> (EngineHarness, InMemoryAppStorage) {
        let storage = InMemoryAppStorage(accounts: [codex, grok, claude], settings: settings)
        let harness = EngineHarness(storage: storage, kinds: [.codex, .grokBot, .claudeCode])
        await harness.model.loadSavedState()
        return (harness, storage)
    }

    @Test func addAppendsTheAccountAndSavesTheList() async throws {
        let (harness, storage) = await loadedHarness()
        let draft = harness.model.makeDraftAccount(kind: .grokBot)
        #expect(draft.name == "Grok Bot 2")
        #expect(harness.model.accounts.count == 3)

        harness.model.addAccount(draft)
        #expect(harness.model.accounts.map(\.id) == [codex.id, grok.id, claude.id, draft.id])
        #expect(harness.model.accounts.map(\.sortIndex) == [0, 1, 2, 3])
        let saved = try storage.loadAccounts()
        #expect(saved?.map(\.id) == [codex.id, grok.id, claude.id, draft.id])
    }

    @Test func addIgnoresAnIdThatIsAlreadySaved() async {
        let (harness, _) = await loadedHarness()
        harness.model.addAccount(codex)
        #expect(harness.model.accounts.count == 3)
    }

    @Test func updateKeepsThePositionSavesTheEditAndDoesNotRefreshForARename() async throws {
        let (harness, storage) = await loadedHarness()
        var edited = grok
        edited.name = "Grok renamed"
        edited.notes = "Work"
        edited.sortIndex = 99
        harness.model.updateAccount(edited)

        #expect(harness.model.accounts.map(\.id) == [codex.id, grok.id, claude.id])
        #expect(harness.model.account(id: grok.id)?.name == "Grok renamed")
        #expect(harness.model.account(id: grok.id)?.notes == "Work")
        #expect(harness.model.account(id: grok.id)?.sortIndex == 1)
        let saved = try storage.loadAccounts()
        #expect(saved?.first(where: { $0.id == grok.id })?.name == "Grok renamed")
        let calls = await harness.script.callCount(for: grok.id)
        #expect(calls == 0)
        #expect(harness.model.editRefreshTasks[grok.id] == nil)
    }

    @Test func updateNeverRecreatesAnAccountThatIsNotSaved() async {
        let (harness, _) = await loadedHarness()
        let ghost = EngineFixtures.account("Ghost", id: UUID())
        harness.model.updateAccount(ghost)
        #expect(harness.model.account(id: ghost.id) == nil)

        harness.model.deleteAccounts(ids: [grok.id])
        harness.model.updateAccount(grok)
        #expect(harness.model.account(id: grok.id) == nil)
        #expect(harness.model.accounts.map(\.id) == [codex.id, claude.id])
    }

    @Test func aChangedProviderSettingRefreshesTheAccountAtOnce() async {
        let (harness, _) = await loadedHarness()
        let reading = EngineFixtures.reading([EngineFixtures.window(used: 0.3)])
        await harness.script.queue([.reading(reading)], for: codex.id)

        var edited = codex
        edited.settings = [ProviderSettingKey.homePath: "~/.codex-work"]
        harness.model.updateAccount(edited)
        await harness.model.editRefreshTasks[codex.id]?.value

        let calls = await harness.script.callCount(for: codex.id)
        #expect(calls == 1)
        #expect(harness.model.snapshot(for: codex.id)?.status == .ok)
    }

    @Test func changingTheProviderDropsTheOldReadingAndItsHistory() async throws {
        let (harness, storage) = await loadedHarness()
        harness.model.replaceSnapshots([
            codex.id: EngineFixtures.snapshot(codex.id, windows: [EngineFixtures.window(used: 0.4)])
        ])
        try storage.appendHistory(
            [HistoryPoint(windowID: "five_hour", timestamp: EngineFixtures.start, usedFraction: 0.4, resetsAt: nil)],
            accountID: codex.id
        )

        var edited = codex
        edited.provider = .manual
        edited.isEnabled = false
        harness.model.updateAccount(edited)

        #expect(harness.model.snapshot(for: codex.id) == nil)
        #expect(try storage.loadSnapshots()[codex.id] == nil)
        #expect(try storage.loadHistory(accountID: codex.id).isEmpty)
    }

    @Test func renamingAnAccountKeepsItsReadingAndHistory() async throws {
        let (harness, storage) = await loadedHarness()
        harness.model.replaceSnapshots([
            codex.id: EngineFixtures.snapshot(codex.id, windows: [EngineFixtures.window(used: 0.4)])
        ])
        try storage.appendHistory(
            [HistoryPoint(windowID: "five_hour", timestamp: EngineFixtures.start, usedFraction: 0.4, resetsAt: nil)],
            accountID: codex.id
        )

        var edited = codex
        edited.name = "Codex renamed"
        harness.model.updateAccount(edited)

        #expect(harness.model.snapshot(for: codex.id) != nil)
        #expect(try storage.loadHistory(accountID: codex.id).count == 1)
    }

    @Test func disablingStopsRefreshesAndEnablingRefreshesAtOnce() async throws {
        let (harness, storage) = await loadedHarness()
        harness.model.setEnabled(false, id: codex.id)
        #expect(harness.model.account(id: codex.id)?.isEnabled == false)
        #expect(harness.model.nextRefreshDate(for: codex.id) == nil)
        let saved = try storage.loadAccounts()
        #expect(saved?.first(where: { $0.id == codex.id })?.isEnabled == false)

        let reading = EngineFixtures.reading([EngineFixtures.window(used: 0.3)])
        await harness.script.queue([.reading(reading)], for: codex.id)
        harness.model.setEnabled(true, id: codex.id)
        await harness.model.editRefreshTasks[codex.id]?.value
        #expect(harness.model.snapshot(for: codex.id)?.status == .ok)
    }

    @Test func duplicatePlacesTheCopyDirectlyAfterTheOriginal() async throws {
        let (harness, storage) = await loadedHarness()
        let copy = harness.model.duplicateAccount(id: codex.id)
        #expect(copy?.name == "Codex copy")
        #expect(harness.model.accounts.map(\.name) == ["Codex", "Codex copy", "Grok Bot", "Claude Code"])
        #expect(harness.model.accounts.map(\.sortIndex) == [0, 1, 2, 3])
        #expect(harness.model.accounts[1].id == copy?.id)
        let saved = try storage.loadAccounts()
        #expect(saved?.map(\.name) == ["Codex", "Codex copy", "Grok Bot", "Claude Code"])
        #expect(harness.model.duplicateAccount(id: UUID()) == nil)
    }

    @Test func movingReordersRenumbersAndSaves() async throws {
        let (harness, storage) = await loadedHarness()
        harness.model.moveAccounts(fromOffsets: IndexSet([2]), toOffset: 0)
        #expect(harness.model.accounts.map(\.name) == ["Claude Code", "Codex", "Grok Bot"])
        #expect(harness.model.accounts.map(\.sortIndex) == [0, 1, 2])
        let saved = try storage.loadAccounts()
        #expect(saved?.map(\.name) == ["Claude Code", "Codex", "Grok Bot"])
        #expect(saved?.map(\.sortIndex) == [0, 1, 2])
    }

    @Test func deletingRemovesSnapshotsHistoryAndThePinAndRenumbers() async throws {
        var settings = AppSettings()
        settings.menuBarStyle = .pinnedAccount
        settings.menuBarAccountID = grok.id
        let storage = InMemoryAppStorage(accounts: [codex, grok, claude], settings: settings)
        try storage.saveSnapshots([
            codex.id: EngineFixtures.snapshot(codex.id, windows: [EngineFixtures.window(used: 0.2)]),
            grok.id: EngineFixtures.snapshot(grok.id, windows: [EngineFixtures.window(used: 0.7)]),
        ])
        try storage.appendHistory([HistoryPoint(windowID: "five_hour", timestamp: EngineFixtures.start, usedFraction: 0.7)],
                                  accountID: grok.id)
        let harness = EngineHarness(storage: storage, kinds: [.codex, .grokBot, .claudeCode])
        await harness.model.loadSavedState()

        harness.model.deleteAccounts(ids: [grok.id])
        #expect(harness.model.accounts.map(\.name) == ["Codex", "Claude Code"])
        #expect(harness.model.accounts.map(\.sortIndex) == [0, 1])
        #expect(harness.model.snapshot(for: grok.id) == nil)
        #expect(harness.model.snapshot(for: codex.id) != nil)
        #expect(harness.model.history(for: grok.id, windowID: "five_hour").isEmpty)
        #expect(harness.model.settings.menuBarAccountID == nil)

        let savedSnapshots = try storage.loadSnapshots()
        #expect(savedSnapshots[grok.id] == nil)
        #expect(savedSnapshots[codex.id] != nil)
        let savedHistory = try storage.loadHistory(accountID: grok.id)
        #expect(savedHistory.isEmpty)
        let savedSettings = try storage.loadSettings()
        #expect(savedSettings.menuBarAccountID == nil)
    }

    @Test func clearingHistoryKeepsSnapshotsAndAccounts() async throws {
        let storage = InMemoryAppStorage(accounts: [codex, grok])
        try storage.saveSnapshots([codex.id: EngineFixtures.snapshot(codex.id, windows: [EngineFixtures.window(used: 0.2)])])
        try storage.appendHistory([HistoryPoint(windowID: "five_hour", timestamp: EngineFixtures.start, usedFraction: 0.2)],
                                  accountID: codex.id)
        let harness = EngineHarness(storage: storage, kinds: [.codex, .grokBot])
        await harness.model.loadSavedState()

        harness.model.clearHistory()
        #expect(harness.model.history(for: codex.id, windowID: "five_hour").isEmpty)
        let savedHistory = try storage.loadHistory(accountID: codex.id)
        #expect(savedHistory.isEmpty)
        #expect(harness.model.snapshot(for: codex.id) != nil)
        #expect(harness.model.accounts.count == 2)
    }

    @Test func historyOfOneWindowIsReturnedOldestFirst() async throws {
        let storage = InMemoryAppStorage(accounts: [codex])
        let base = EngineFixtures.start
        try storage.appendHistory([
            HistoryPoint(windowID: "five_hour", timestamp: base.addingTimeInterval(-100), usedFraction: 0.1),
            HistoryPoint(windowID: "five_hour", timestamp: base.addingTimeInterval(-300), usedFraction: 0.3),
            HistoryPoint(windowID: "five_hour", timestamp: base.addingTimeInterval(-200), usedFraction: 0.2),
            HistoryPoint(windowID: "weekly", timestamp: base.addingTimeInterval(-50), usedFraction: 0.9),
        ], accountID: codex.id)
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()
        let points = harness.model.history(for: codex.id, windowID: "five_hour")
        #expect(points.map(\.usedFraction) == [0.3, 0.2, 0.1])
        #expect(harness.model.history(for: UUID(), windowID: "five_hour").isEmpty)
    }

    @Test func displayWindowsShowAWindowWhoseResetHasPassedAsEmpty() async throws {
        let storage = InMemoryAppStorage(accounts: [codex])
        let now = EngineFixtures.start
        try storage.saveSnapshots([codex.id: EngineFixtures.snapshot(codex.id, windows: [
            EngineFixtures.window(used: 0.8, resetsAt: now.addingTimeInterval(-60)),
            EngineFixtures.window("weekly", kind: .weekly, used: 0.4, resetsAt: now.addingTimeInterval(3600)),
        ])])
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()
        let shown = harness.model.displayWindows(for: codex.id, at: now)
        #expect(shown.count == 2)
        #expect(shown[0].usedFraction == 0)
        #expect(shown[0].resetsAt == nil)
        #expect(shown[0].note == QuotaWindow.resetSinceReadingNote)
        #expect(shown[1].usedFraction == 0.4)
        #expect(harness.model.displayWindows(for: UUID(), at: now).isEmpty)
    }

    @Test func aRefreshFinishingAfterDeletionWritesNothing() async throws {
        let (harness, storage) = await loadedHarness()
        let id = codex.id
        let reading = EngineFixtures.reading([EngineFixtures.window(used: 0.3)])
        await harness.script.queue([.reading(reading)], for: id)
        await harness.script.holdFetches()
        let refresh = Task { await harness.model.refresh(id: id, userInitiated: false) }
        await harness.script.waitUntilHeld(1)
        #expect(harness.model.isRefreshing(id))

        harness.model.deleteAccounts(ids: [id])
        #expect(harness.model.isRefreshing(id) == false)
        await harness.script.releaseHeldFetches()
        await refresh.value

        #expect(harness.model.account(id: id) == nil)
        #expect(harness.model.snapshot(for: id) == nil)
        #expect(harness.model.snapshots.isEmpty)
        #expect(harness.model.isRefreshing(id) == false)
        let savedSnapshots = try storage.loadSnapshots()
        #expect(savedSnapshots[id] == nil)
        let savedHistory = try storage.loadHistory(accountID: id)
        #expect(savedHistory.isEmpty)
    }

    @Test func aRefreshFinishingAfterADeleteAndAReAddOfItsIdWritesNothing() async throws {
        let (harness, storage) = await loadedHarness()
        let id = codex.id
        let reading = EngineFixtures.reading([EngineFixtures.window(used: 0.3)])
        await harness.script.queue([.reading(reading)], for: id)
        await harness.script.holdFetches()
        let refresh = Task { await harness.model.refresh(id: id, userInitiated: false) }
        await harness.script.waitUntilHeld(1)

        harness.model.deleteAccounts(ids: [id])
        // The account comes back paused, so that the re-add starts no refresh of its own: only the old attempt is in question.
        var paused = codex
        paused.isEnabled = false
        harness.model.addAccount(paused)
        await harness.script.releaseHeldFetches()
        await refresh.value

        #expect(harness.model.account(id: id) != nil)
        #expect(harness.model.snapshot(for: id) == nil)
        #expect(harness.model.history(for: id, windowID: "five_hour").isEmpty)
        #expect(harness.model.isRefreshing(id) == false)
        let savedSnapshots = try storage.loadSnapshots()
        #expect(savedSnapshots[id] == nil)
    }

    @Test func aChangedProviderRefreshesTheAccountWithTheNewProvider() async {
        let (harness, _) = await loadedHarness()
        let reading = EngineFixtures.reading([EngineFixtures.window(used: 0.3)])
        await harness.script.queue([.reading(reading)], for: codex.id)

        var edited = codex
        edited.provider = .grokBot
        harness.model.updateAccount(edited)
        await harness.model.editRefreshTasks[codex.id]?.value

        let calls = await harness.script.callCount(for: codex.id)
        #expect(calls == 1)
        #expect(harness.model.snapshot(for: codex.id)?.status == .ok)
    }

    @Test func aChangedManualWindowRefreshesTheAccount() async {
        let (harness, _) = await loadedHarness()
        let reading = EngineFixtures.reading([EngineFixtures.window(used: 0.3)])
        await harness.script.queue([.reading(reading)], for: codex.id)

        var edited = codex
        edited.manualWindows = [ManualWindow(title: "Weekly", kind: .weekly, periodSeconds: 604_800,
                                             anchor: EngineFixtures.start)]
        harness.model.updateAccount(edited)
        await harness.model.editRefreshTasks[codex.id]?.value

        let calls = await harness.script.callCount(for: codex.id)
        #expect(calls == 1)
    }

    @Test func disablingAnAccountThroughAnEditDoesNotRefreshIt() async {
        let (harness, _) = await loadedHarness()
        var edited = codex
        edited.isEnabled = false
        harness.model.updateAccount(edited)

        #expect(harness.model.editRefreshTasks[codex.id] == nil)
        #expect(harness.model.account(id: codex.id)?.isEnabled == false)
        let calls = await harness.script.callCount(for: codex.id)
        #expect(calls == 0)
    }
}
