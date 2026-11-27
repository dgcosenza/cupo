import Foundation
import Testing
@testable import CupoCore

/// One running copy of Cupo holds a data folder at a time (F4), and a removed folder is rebuilt from memory (F13).
@Suite struct FileAppStorageFolderTests {
    @Test func theSecondStorageOnAHeldFolderCannotClaimIt() async throws {
        try await PersistenceFixtures.withFolder { root in
            let first = PersistenceFixtures.storage(in: root)
            let second = PersistenceFixtures.storage(in: root)

            let firstClaim = first.claimDataFolder()
            let secondClaim = second.claimDataFolder()
            let repeatedClaim = first.claimDataFolder()

            #expect(firstClaim)
            #expect(!secondClaim)
            #expect(repeatedClaim)
        }
    }

    @Test func theFolderIsFreeOnceTheHoldingStorageIsReleased() async throws {
        try await PersistenceFixtures.withFolder { root in
            let second = PersistenceFixtures.storage(in: root)
            do {
                let first = PersistenceFixtures.storage(in: root)
                #expect(first.claimDataFolder())
                #expect(!second.claimDataFolder())
            }
            #expect(second.claimDataFolder())
        }
    }

    @Test func aToolHomeIsNeverLockedAndGetsNoLockFile() async throws {
        try await PersistenceFixtures.withFolder { home in
            let geminiHome = home.appendingPathComponent(".gemini", isDirectory: true)
            let storage = FileAppStorage(directory: geminiHome, now: { PersistenceFixtures.now }, homeDirectory: home)

            let claimed = storage.claimDataFolder()
            let exists = FileManager.default.fileExists(atPath: geminiHome.path)

            #expect(claimed)
            #expect(!exists)
        }
    }

    @Test func aRemovedFolderIsRebuiltWithTheDocumentsThisStorageHeldInMemory() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            try storage.saveAccounts(PersistenceFixtures.accounts())
            try storage.saveSettings(PersistenceFixtures.customizedSettings())
            try storage.saveNotificationLedger(PersistenceFixtures.ledger())
            try FileManager.default.removeItem(at: folder)

            try storage.saveSnapshots(PersistenceFixtures.snapshots())

            let files = try PersistenceFixtures.names(in: folder)
            let accounts = try storage.loadAccounts()
            let settings = try storage.loadSettings()
            let ledger = try storage.loadNotificationLedger()
            #expect(files.contains("accounts.json"))
            #expect(files.contains("settings.json"))
            #expect(files.contains("notifications.json"))
            #expect(accounts == PersistenceFixtures.accounts())
            #expect(settings == PersistenceFixtures.customizedSettings())
            #expect(ledger == PersistenceFixtures.ledger())
        }
    }

    @Test func aFolderRemovedBeforeAnyWriteRestoresNothing() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)

            try storage.saveSnapshots(PersistenceFixtures.snapshots())

            let files = try PersistenceFixtures.names(in: PersistenceFixtures.dataFolder(in: root))
            #expect(files == ["snapshots.json"])
        }
    }
}
