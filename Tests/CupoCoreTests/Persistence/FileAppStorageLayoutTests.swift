import Foundation
import Testing
@testable import CupoCore

@Suite struct FileAppStorageLayoutTests {
    @Test func directoryIsCreatedOnTheFirstWriteWithOwnerOnlyAccess() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            _ = try storage.loadSettings()
            #expect(!FileManager.default.fileExists(atPath: folder.path))

            try storage.saveSettings(AppSettings())
            #expect(FileManager.default.fileExists(atPath: folder.path))
            let mode = try PersistenceFixtures.mode(of: folder)
            #expect(mode == 0o700)
        }
    }

    @Test func documentsAreStoredUnderTheNamesTheSpecificationGives() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            try storage.saveAccounts(PersistenceFixtures.accounts())
            try storage.saveSnapshots(PersistenceFixtures.snapshots())
            try storage.saveSettings(PersistenceFixtures.customizedSettings())
            try storage.saveNotificationLedger(PersistenceFixtures.ledger())
            try storage.appendHistory(PersistenceFixtures.history(), accountID: PersistenceFixtures.accountA)

            let folder = PersistenceFixtures.dataFolder(in: root)
            let topLevel = try PersistenceFixtures.names(in: folder)
            #expect(topLevel == ["accounts.json", "history", "notifications.json", "settings.json", "snapshots.json"])
            let historyFolder = folder.appendingPathComponent("history", isDirectory: true)
            let historyNames = try PersistenceFixtures.names(in: historyFolder)
            #expect(historyNames == ["\(PersistenceFixtures.accountA.uuidString).jsonl"])
        }
    }

    @Test func everyDocumentIsOwnerReadableAndReplacingOneKeepsItSo() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let history = PersistenceFixtures.historyFile(for: PersistenceFixtures.accountA, in: root)
            try storage.saveAccounts(PersistenceFixtures.accounts())
            try storage.saveSnapshots(PersistenceFixtures.snapshots())
            try storage.saveSettings(PersistenceFixtures.customizedSettings())
            try storage.saveNotificationLedger(PersistenceFixtures.ledger())
            try storage.appendHistory(PersistenceFixtures.history(), accountID: PersistenceFixtures.accountA)

            let documents = ["accounts.json", "snapshots.json", "settings.json", "notifications.json"]
                .map { folder.appendingPathComponent($0) } + [history]
            for document in documents {
                let mode = try PersistenceFixtures.mode(of: document)
                #expect(mode == 0o600)
            }
            let folderMode = try PersistenceFixtures.mode(of: folder)
            #expect(folderMode == 0o700)
            let historyFolderMode = try PersistenceFixtures.mode(of: history.deletingLastPathComponent())
            #expect(historyFolderMode == 0o700)

            try storage.saveSettings(AppSettings())
            let replaced = try PersistenceFixtures.mode(of: folder.appendingPathComponent("settings.json"))
            #expect(replaced == 0o600)
        }
    }

    @Test func savingIntoAFolderCupoCannotWriteThrowsAndLeavesNoFileBehind() async throws {
        try await PersistenceFixtures.withFolder { root in
            let folder = PersistenceFixtures.dataFolder(in: root)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            try PersistenceFixtures.setMode(0o500, of: folder)
            defer { try? PersistenceFixtures.setMode(0o700, of: folder) }
            let storage = PersistenceFixtures.storage(in: root)

            #expect(throws: PersistenceError.self) { try storage.saveSettings(AppSettings()) }
            try PersistenceFixtures.setMode(0o700, of: folder)
            let names = try PersistenceFixtures.names(in: folder)
            #expect(names.isEmpty)
        }
    }

    @Test func documentsArePrettyPrintedWithSortedKeys() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            try storage.saveAccounts(PersistenceFixtures.accounts())
            let file = PersistenceFixtures.dataFolder(in: root).appendingPathComponent("accounts.json")
            let text = try String(contentsOf: file, encoding: .utf8)

            #expect(text.contains("\n  "))
            let createdAt = try #require(text.range(of: "\"createdAt\""))
            let id = try #require(text.range(of: "\"id\""))
            let name = try #require(text.range(of: "\"name\""))
            #expect(createdAt.lowerBound < id.lowerBound)
            #expect(id.lowerBound < name.lowerBound)
        }
    }

    @Test func datesAreStoredAsSecondsSince1970() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            try storage.saveAccounts(PersistenceFixtures.accounts())
            try storage.saveSnapshots(PersistenceFixtures.snapshots())

            let accountsText = try String(contentsOf: folder.appendingPathComponent("accounts.json"), encoding: .utf8)
            #expect(accountsText.contains("1791647600.25"))
            let snapshotsText = try String(contentsOf: folder.appendingPathComponent("snapshots.json"), encoding: .utf8)
            #expect(snapshotsText.contains("1791734000.25"))
        }
    }

    @Test func snapshotsAreAnObjectKeyedByAccountIdentifier() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let file = PersistenceFixtures.dataFolder(in: root).appendingPathComponent("snapshots.json")
            try storage.saveSnapshots(PersistenceFixtures.snapshots())

            let data = try Data(contentsOf: file)
            let parsed = try JSONSerialization.jsonObject(with: data)
            let object = try #require(parsed as? [String: Any])
            let expectedKeys = Set(PersistenceFixtures.snapshots().keys.map(\.uuidString))
            #expect(Set(object.keys) == expectedKeys)
        }
    }
}

@Suite struct FileAppStorageDefaultDirectoryTests {
    private let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)

    @Test func withoutAnOverrideTheDefaultIsApplicationSupport() {
        let url = FileAppStorage.resolvedDefaultDirectory(environment: [:], homeDirectory: home)
        #expect(url.path == "/Users/tester/Library/Application Support/Cupo")
    }

    @Test func anAbsoluteOverrideIsUsedAsGiven() {
        let url = FileAppStorage.resolvedDefaultDirectory(environment: ["CUPO_DATA_DIR": "/Volumes/Backup/Cupo"],
                                                          homeDirectory: home)
        #expect(url.path == "/Volumes/Backup/Cupo")
    }

    @Test func aLeadingTildeIsExpandedAgainstTheGivenHome() {
        let folder = FileAppStorage.resolvedDefaultDirectory(environment: ["CUPO_DATA_DIR": "~/Backups/Cupo"],
                                                             homeDirectory: home)
        #expect(folder.path == "/Users/tester/Backups/Cupo")
        let homeOnly = FileAppStorage.resolvedDefaultDirectory(environment: ["CUPO_DATA_DIR": "~"],
                                                               homeDirectory: home)
        #expect(homeOnly.path == "/Users/tester")
    }

    /// The rules with pinned inputs only: the same override in the process environment is never read here, so the result
    /// does not depend on how the developer’s shell is set up.
    @Test func aBlankOverrideInAnInjectedEnvironmentFallsBackToApplicationSupport() {
        let url = FileAppStorage.resolvedDefaultDirectory(environment: ["CUPO_DATA_DIR": "\n"], homeDirectory: home)
        #expect(url.path == "/Users/tester/Library/Application Support/Cupo")
    }

    @Test(arguments: ["", "   ", "\n\t"])
    func anEmptyOrBlankOverrideIsIgnored(_ value: String) {
        let url = FileAppStorage.resolvedDefaultDirectory(environment: ["CUPO_DATA_DIR": value], homeDirectory: home)
        #expect(url.path == "/Users/tester/Library/Application Support/Cupo")
    }

    @Test func surroundingWhitespaceIsTrimmedFromTheOverride() {
        let url = FileAppStorage.resolvedDefaultDirectory(environment: ["CUPO_DATA_DIR": "  /Volumes/Backup/Cupo \n"],
                                                          homeDirectory: home)
        #expect(url.path == "/Volumes/Backup/Cupo")
    }
}
