import Foundation
import Testing
@testable import CupoCore

@Suite struct FileAppStorageCorruptFileTests {
    @Test(arguments: PersistenceFixtures.Document.allCases, PersistenceFixtures.CorruptPayload.allCases)
    func corruptDocumentIsQuarantinedAndReadsAsItsDefault(_ document: PersistenceFixtures.Document,
                                                          _ payload: PersistenceFixtures.CorruptPayload) async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let original = folder.appendingPathComponent(document.fileName)
            try PersistenceFixtures.plant(payload.data, at: original)

            switch document {
            case .accounts:
                let accounts = try storage.loadAccounts()
                #expect(accounts == nil)
            case .snapshots:
                let snapshots = try storage.loadSnapshots()
                #expect(snapshots.isEmpty)
            case .settings:
                let settings = try storage.loadSettings()
                #expect(settings == AppSettings())
            case .notifications:
                let ledger = try storage.loadNotificationLedger()
                #expect(ledger == NotificationLedger())
            }

            #expect(!FileManager.default.fileExists(atPath: original.path))
            let quarantined = try PersistenceFixtures.quarantined(named: document.fileName, in: folder)
            #expect(quarantined.map(\.lastPathComponent)
                == ["\(document.fileName).corrupt-\(PersistenceFixtures.nowUnixSeconds)"])
            let copy = try #require(quarantined.first)
            let bytes = try Data(contentsOf: copy)
            #expect(bytes == payload.data)
        }
    }

    /// A history file is read line by line, so unreadable content costs only the lines it occupies. Those lines are left out,
    /// reported once, and kept in a copy of the original bytes before the file is compacted without them.
    @Test(arguments: PersistenceFixtures.CorruptPayload.allCases)
    func corruptHistoryFileReadsAsEmptyKeepsACopyAndReportsIt(_ payload: PersistenceFixtures.CorruptPayload) async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let account = PersistenceFixtures.accountA
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            try PersistenceFixtures.plant(payload.data, at: file)

            let history = try storage.loadHistory(accountID: account)
            #expect(history.isEmpty)
            let remaining = try Data(contentsOf: file)
            #expect(remaining.isEmpty)
            let quarantined = try PersistenceFixtures.quarantined(named: file.lastPathComponent,
                                                                  in: file.deletingLastPathComponent())
            let notices = storage.consumeLoadNotices()
            if payload == .emptyFile {
                // An empty file holds no sample, so there is nothing to keep and nothing to report.
                #expect(quarantined.isEmpty)
                #expect(notices.isEmpty)
            } else {
                #expect(quarantined.map(\.lastPathComponent)
                    == ["\(file.lastPathComponent).corrupt-\(PersistenceFixtures.nowUnixSeconds)"])
                let copy = try #require(quarantined.first)
                let bytes = try Data(contentsOf: copy)
                #expect(bytes == payload.data)
                #expect(notices.count == 1)
            }
        }
    }

    @Test func quarantineNeverOverwritesAnEarlierQuarantine() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("settings.json")
            let first = Data("first unreadable copy".utf8)
            let second = Data("second unreadable copy".utf8)

            try PersistenceFixtures.plant(first, at: file)
            let firstLoad = try storage.loadSettings()
            #expect(firstLoad == AppSettings())
            try PersistenceFixtures.plant(second, at: file)
            let secondLoad = try storage.loadSettings()
            #expect(secondLoad == AppSettings())

            // Both corruptions happen at the same pinned second, so the second one needs a different name.
            let quarantined = try PersistenceFixtures.quarantined(named: "settings.json", in: folder)
            #expect(quarantined.count == 2)
            let kept = try quarantined.map { try Data(contentsOf: $0) }
            #expect(Set(kept) == Set([first, second]))
        }
    }

    @Test func savingAfterAQuarantineWritesAFreshDocumentAndKeepsTheOldBytes() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let garbage = Data("garbage that is not settings".utf8)
            try PersistenceFixtures.plant(garbage, at: folder.appendingPathComponent("settings.json"))
            let fallback = try storage.loadSettings()
            #expect(fallback == AppSettings())

            let settings = PersistenceFixtures.customizedSettings()
            try storage.saveSettings(settings)
            let loaded = try storage.loadSettings()
            #expect(loaded == settings)
            let quarantined = try PersistenceFixtures.quarantined(named: "settings.json", in: folder)
            #expect(quarantined.count == 1)
            let copy = try #require(quarantined.first)
            let bytes = try Data(contentsOf: copy)
            #expect(bytes == garbage)
        }
    }

    @Test func snapshotKeyThatIsNotAnAccountIdentifierSkipsOnlyThatEntry() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("snapshots.json")
            let account = PersistenceFixtures.accountA

            // The body of one valid entry, taken from a file this storage wrote itself.
            let snapshot = try #require(PersistenceFixtures.snapshots()[account])
            try storage.saveSnapshots([account: snapshot])
            let savedData = try Data(contentsOf: file)
            let saved = try JSONSerialization.jsonObject(with: savedData) as? [String: Any]
            let body = try #require(saved?[account.uuidString])

            // Control: the same body under a real identifier loads and is not quarantined.
            let validDocument = try JSONSerialization.data(withJSONObject: [account.uuidString: body])
            try PersistenceFixtures.plant(validDocument, at: file)
            let control = try storage.loadSnapshots()
            #expect(Set(control.keys) == [account])
            let controlCopies = try PersistenceFixtures.quarantined(named: "snapshots.json", in: folder)
            #expect(controlCopies.isEmpty)

            // The same body under a key that is not an identifier is skipped, and the valid entry beside it is kept.
            // The original bytes are kept under a quarantine name, because an entry was left out.
            let mixedDocument = try JSONSerialization.data(withJSONObject: [
                account.uuidString: body,
                "not-a-uuid": body,
            ])
            try PersistenceFixtures.plant(mixedDocument, at: file)
            let loaded = try storage.loadSnapshots()
            #expect(Set(loaded.keys) == [account])
            let copies = try PersistenceFixtures.quarantined(named: "snapshots.json", in: folder)
            #expect(copies.count == 1)
            let copy = try #require(copies.first)
            let copied = try Data(contentsOf: copy)
            #expect(copied == mixedDocument)
        }
    }

    @Test func unreadableDocumentThrowsAndIsLeftInPlace() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("settings.json")
            try PersistenceFixtures.plant(Data("{}".utf8), at: file)
            try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: 0)], ofItemAtPath: file.path)
            defer {
                try? FileManager.default.setAttributes([.posixPermissions: NSNumber(value: 0o600)],
                                                       ofItemAtPath: file.path)
            }

            #expect(throws: PersistenceError.self) { try storage.loadSettings() }
            #expect(FileManager.default.fileExists(atPath: file.path))
            let quarantined = try PersistenceFixtures.quarantined(named: "settings.json", in: folder)
            #expect(quarantined.isEmpty)
        }
    }

    @Test func savingWhereAFileBlocksTheFolderThrowsAndLeavesThatFileAlone() async throws {
        try await PersistenceFixtures.withFolder { root in
            let blocker = PersistenceFixtures.dataFolder(in: root)
            try Data("not a folder".utf8).write(to: blocker)
            let storage = FileAppStorage(directory: blocker, now: { PersistenceFixtures.now })

            #expect(throws: PersistenceError.self) { try storage.saveSettings(AppSettings()) }
            let bytes = try Data(contentsOf: blocker)
            #expect(bytes == Data("not a folder".utf8))
        }
    }

    @Test(arguments: PersistenceFixtures.Document.allCases)
    func aDocumentInAFolderCupoCannotSearchThrowsInsteadOfReadingAsMissing(_ document: PersistenceFixtures.Document) async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent(document.fileName)
            try PersistenceFixtures.plant(Data("{}".utf8), at: file)
            try PersistenceFixtures.setMode(0, of: folder)
            defer { try? PersistenceFixtures.setMode(0o700, of: folder) }

            // The file is there but cannot be reached, so a load must fail rather than report it missing.
            switch document {
            case .accounts:
                #expect(throws: PersistenceError.self) { try storage.loadAccounts() }
            case .snapshots:
                #expect(throws: PersistenceError.self) { try storage.loadSnapshots() }
            case .settings:
                #expect(throws: PersistenceError.self) { try storage.loadSettings() }
            case .notifications:
                #expect(throws: PersistenceError.self) { try storage.loadNotificationLedger() }
            }

            try PersistenceFixtures.setMode(0o700, of: folder)
            #expect(FileManager.default.fileExists(atPath: file.path))
            let quarantined = try PersistenceFixtures.quarantined(named: document.fileName, in: folder)
            #expect(quarantined.isEmpty)
        }
    }

    @Test func anUndecodableDocumentThatCannotBeMovedAsideThrowsAndIsNotDeleted() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("settings.json")
            let garbage = Data("garbage that cannot be moved".utf8)
            try PersistenceFixtures.plant(garbage, at: file)
            try PersistenceFixtures.setMode(0o500, of: folder)
            defer { try? PersistenceFixtures.setMode(0o700, of: folder) }

            #expect(throws: PersistenceError.self) { try storage.loadSettings() }
            try PersistenceFixtures.setMode(0o700, of: folder)
            let bytes = try Data(contentsOf: file)
            #expect(bytes == garbage)
            let quarantined = try PersistenceFixtures.quarantined(named: "settings.json", in: folder)
            #expect(quarantined.isEmpty)
        }
    }

    @Test func aDirectoryWhereADocumentBelongsThrowsAndIsNotRemoved() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let impostor = folder.appendingPathComponent("accounts.json", isDirectory: true)
            try FileManager.default.createDirectory(at: impostor, withIntermediateDirectories: true)

            #expect(throws: PersistenceError.self) { try storage.loadAccounts() }
            #expect(throws: PersistenceError.self) { try storage.saveAccounts([]) }
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: impostor.path, isDirectory: &isDirectory)
            #expect(exists)
            #expect(isDirectory.boolValue)
        }
    }

    @Test(arguments: PersistenceFixtures.Document.allCases, PersistenceFixtures.CorruptPayload.allCases)
    func savingOverAnUndecodableDocumentQuarantinesItFirst(_ document: PersistenceFixtures.Document,
                                                           _ payload: PersistenceFixtures.CorruptPayload) async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            try PersistenceFixtures.plant(payload.data, at: folder.appendingPathComponent(document.fileName))

            // No load happens first: the save itself must keep the unread bytes instead of overwriting them.
            switch document {
            case .accounts:
                let value = PersistenceFixtures.accounts()
                try storage.saveAccounts(value)
                let loaded = try storage.loadAccounts()
                #expect(loaded == value)
            case .snapshots:
                let value = PersistenceFixtures.snapshots()
                try storage.saveSnapshots(value)
                let loaded = try storage.loadSnapshots()
                #expect(loaded == value)
            case .settings:
                let value = PersistenceFixtures.customizedSettings()
                try storage.saveSettings(value)
                let loaded = try storage.loadSettings()
                #expect(loaded == value)
            case .notifications:
                let value = PersistenceFixtures.ledger()
                try storage.saveNotificationLedger(value)
                let loaded = try storage.loadNotificationLedger()
                #expect(loaded == value)
            }

            let quarantined = try PersistenceFixtures.quarantined(named: document.fileName, in: folder)
            #expect(quarantined.count == 1)
            let copy = try #require(quarantined.first)
            let bytes = try Data(contentsOf: copy)
            #expect(bytes == payload.data)
        }
    }

    @Test func savingOverAnUnreadableDocumentThrowsAndLeavesItsBytesInPlace() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("settings.json")
            let original = Data("{}".utf8)
            try PersistenceFixtures.plant(original, at: file)
            try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: 0)], ofItemAtPath: file.path)

            #expect(throws: PersistenceError.self) { try storage.saveSettings(PersistenceFixtures.customizedSettings()) }

            try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: 0o600)], ofItemAtPath: file.path)
            let bytes = try Data(contentsOf: file)
            #expect(bytes == original)
            let quarantined = try PersistenceFixtures.quarantined(named: "settings.json", in: folder)
            #expect(quarantined.isEmpty)
        }
    }
}
