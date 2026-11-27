import Foundation
import Testing
@testable import CupoCore

/// A data folder held by one copy of Cupo is left alone by a second copy (F4), and the engine says when a settings file
/// belongs to another tool (F1).
@MainActor
@Suite struct EngineDataFolderTests {
    @Test func aSecondCopyOnAHeldFolderNeitherRefreshesNorSaves() async throws {
        try await PersistenceFixtures.withFolder { root in
            // A first launch creates no account (E4.1), so the account the test needs is saved before the first copy loads.
            let codexID = EngineFixtures.codexID
            try PersistenceFixtures.storage(in: root).saveAccounts([EngineFixtures.account("Codex", id: codexID)])
            let first = EngineHarness(storage: PersistenceFixtures.storage(in: root), kinds: [.codex],
                                      detections: [.codex: .found("Signed in")])
            await first.model.loadSavedState()
            let savedBefore = try PersistenceFixtures.storage(in: root).loadAccounts()

            let second = EngineHarness(storage: PersistenceFixtures.storage(in: root), kinds: [.codex],
                                       detections: [.codex: .found("Signed in")])
            await second.model.loadSavedState()
            second.model.addAccount(EngineFixtures.account("Other", id: EngineFixtures.grokBotID))
            await second.model.refresh(id: codexID, userInitiated: true)
            let savedAfter = try PersistenceFixtures.storage(in: root).loadAccounts()
            let secondCalls = await second.script.callCount(for: codexID)

            #expect(second.model.isDataFolderInUse)
            #expect(second.model.accounts.map(\.name) == ["Other"])
            #expect(second.model.lastStorageError?.hasPrefix("Another copy of Cupo is already using this data folder.") == true)
            #expect(savedAfter == savedBefore)
            #expect(secondCalls == 0)
        }
    }

    @Test func aSecondCopyStartsNoScheduler() async throws {
        try await PersistenceFixtures.withFolder { root in
            let first = EngineHarness(storage: PersistenceFixtures.storage(in: root), kinds: [.codex],
                                      detections: [.codex: .found("Signed in")])
            await first.model.loadSavedState()

            let second = EngineHarness(storage: PersistenceFixtures.storage(in: root), kinds: [.codex],
                                       detections: [.codex: .found("Signed in")])
            await second.model.start()

            #expect(second.model.isDataFolderInUse)
            #expect(second.model.schedulerTask == nil)
            #expect(second.model.hasLoaded)
        }
    }

    @Test func aSettingsFileOfAnotherToolIsReportedWhenOnboardingCompletes() async throws {
        try await PersistenceFixtures.withFolder { root in
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("settings.json")
            let foreign = Data(#"{"model":"opus","hooks":{}}"#.utf8)
            try PersistenceFixtures.plant(foreign, at: file)
            let harness = EngineHarness(storage: PersistenceFixtures.storage(in: root), kinds: [.codex])
            await harness.model.loadSavedState()

            harness.model.completeOnboarding()
            let bytes = try Data(contentsOf: file)

            #expect(harness.model.lastStorageError
                == "Cupo did not replace settings.json, because it holds another tool’s settings.")
            #expect(bytes == foreign)
        }
    }
}
