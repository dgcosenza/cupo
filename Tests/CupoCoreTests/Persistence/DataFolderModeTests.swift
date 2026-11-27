import Foundation
import Testing
@testable import CupoCore

/// Every document Cupo writes, and the temporary file of every atomic write, is owner-only, and the data folder and its
/// history folder are owner-searchable. Exports use the same helper as the data documents.
@Suite struct DataFolderModeTests {
    /// Checks the whole tree: files are 0600 and folders are 0700.
    private func assertOwnerOnlyTree(_ folder: URL) throws {
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey]) else {
            Issue.record("could not enumerate \(folder.lastPathComponent)")
            return
        }
        while let item = enumerator.nextObject() as? URL {
            let values = try item.resourceValues(forKeys: [.isDirectoryKey])
            let mode = try PersistenceFixtures.mode(of: item)
            if values.isDirectory == true {
                #expect(mode == 0o700)
            } else {
                #expect(mode == 0o600)
            }
        }
    }

    @Test func documentsHistoryAndTheTokenLedgerEndOwnerOnlyInAnOwnerOnlyFolder() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            try storage.saveAccounts(PersistenceFixtures.accounts())
            try storage.saveSnapshots(PersistenceFixtures.snapshots())
            try storage.saveSettings(PersistenceFixtures.customizedSettings())
            try storage.saveNotificationLedger(PersistenceFixtures.ledger())
            try storage.saveTokenLedger(Data("ledger".utf8))
            try storage.appendHistory(PersistenceFixtures.history(), accountID: PersistenceFixtures.accountA)

            let folder = PersistenceFixtures.dataFolder(in: root)
            let folderMode = try PersistenceFixtures.mode(of: folder)
            #expect(folderMode == 0o700)
            let ledger = folder.appendingPathComponent("token-ledger.json")
            let ledgerMode = try PersistenceFixtures.mode(of: ledger)
            #expect(ledgerMode == 0o600)
            try assertOwnerOnlyTree(folder)
        }
    }

    @Test func theTemporaryFileOfAnAtomicWriteIsOwnerOnlyAndNoTemporaryFileIsLeftBehind() async throws {
        try await PersistenceFixtures.withFolder { root in
            let folder = root.appendingPathComponent("out", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let temporary = try SecureFileWrite.makeTemporaryFile(in: folder)
            let temporaryMode = try PersistenceFixtures.mode(of: temporary)
            #expect(temporaryMode == 0o600)
            try FileManager.default.removeItem(at: temporary)

            let target = folder.appendingPathComponent("document.json")
            try SecureFileWrite.write(Data("secret".utf8), to: target)
            let targetMode = try PersistenceFixtures.mode(of: target)
            #expect(targetMode == 0o600)
            let names = try PersistenceFixtures.names(in: folder)
            #expect(names == ["document.json"])
        }
    }

    @Test func replacingAReadableFileMakesItOwnerOnly() async throws {
        try await PersistenceFixtures.withFolder { root in
            let folder = root.appendingPathComponent("out", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = folder.appendingPathComponent("document.json")
            try PersistenceFixtures.plant(Data("old".utf8), at: target)
            try PersistenceFixtures.setMode(0o644, of: target)

            try SecureFileWrite.write(Data("new".utf8), to: target)
            let mode = try PersistenceFixtures.mode(of: target)
            #expect(mode == 0o600)
            let names = try PersistenceFixtures.names(in: folder)
            #expect(names == ["document.json"])
        }
    }

    @Test func exportedBackupsAndHistoryCSVsAreOwnerOnly() async throws {
        try await PersistenceFixtures.withFolder { root in
            let folder = root.appendingPathComponent("out", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let backup = folder.appendingPathComponent("backup.json")
            let backupData = try BackupDocument.encode(accounts: [], settings: AppSettings(), exportedAt: PersistenceFixtures.now)
            try SecureFileWrite.write(backupData, to: backup)
            let backupMode = try PersistenceFixtures.mode(of: backup)
            #expect(backupMode == 0o600)

            let csv = folder.appendingPathComponent("history.csv")
            try SecureFileWrite.write(Data(UsageHistoryExport.csv(rows: []).utf8), to: csv)
            let csvMode = try PersistenceFixtures.mode(of: csv)
            #expect(csvMode == 0o600)
            let names = try PersistenceFixtures.names(in: folder)
            #expect(names == ["backup.json", "history.csv"])
        }
    }
}
