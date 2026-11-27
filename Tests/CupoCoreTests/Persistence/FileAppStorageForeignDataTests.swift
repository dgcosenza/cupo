import Foundation
import Testing
@testable import CupoCore

/// Another tool’s files in a data folder are never replaced, and another tool’s home folder is only ever read (F1).
@Suite struct FileAppStorageForeignDataTests {
    /// Shaped like Claude Code’s settings: none of Cupo’s keys.
    private static let foreignSettings = #"{"model":"claude-opus","permissions":{"allow":["Bash"]},"hooks":{"Stop":[]}}"#

    /// The error `operation` throws, or `nil` when it returns normally.
    private func thrownError(_ operation: () throws -> Void) -> (any Error)? {
        do {
            try operation()
            return nil
        } catch {
            return error
        }
    }

    @Test func aForeignSettingsFileIsNeverReplaced() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("settings.json")
            let original = Data(Self.foreignSettings.utf8)
            try PersistenceFixtures.plant(original, at: file)

            let error = thrownError { try storage.saveSettings(PersistenceFixtures.customizedSettings()) }
            let bytes = try Data(contentsOf: file)
            let copies = try PersistenceFixtures.quarantined(named: "settings.json", in: folder)
            let loaded = try storage.loadSettings()

            #expect(error is PersistenceError)
            #expect((error as? PersistenceError)?.errorDescription
                == "Cupo did not replace settings.json, because it holds another tool’s settings.")
            #expect(bytes == original)
            #expect(copies.isEmpty)
            #expect(loaded == AppSettings())
        }
    }

    @Test func aForeignNotificationFileIsNeverReplaced() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let file = PersistenceFixtures.dataFolder(in: root).appendingPathComponent("notifications.json")
            let original = Data(#"{"seen":["a"]}"#.utf8)
            try PersistenceFixtures.plant(original, at: file)

            let error = thrownError { try storage.saveNotificationLedger(PersistenceFixtures.ledger()) }
            let bytes = try Data(contentsOf: file)

            #expect(error is PersistenceError)
            #expect(bytes == original)
        }
    }

    @Test func aSettingsFileWithCupoKeysIsReplacedAsBefore() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let file = PersistenceFixtures.dataFolder(in: root).appendingPathComponent("settings.json")
            try PersistenceFixtures.plant(Data(#"{"displayMode":"used","model":"other"}"#.utf8), at: file)

            try storage.saveSettings(PersistenceFixtures.customizedSettings())
            let loaded = try storage.loadSettings()

            #expect(loaded == PersistenceFixtures.customizedSettings())
        }
    }

    @Test func anEmptySettingsObjectHoldsNothingToLoseAndIsReplaced() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let file = PersistenceFixtures.dataFolder(in: root).appendingPathComponent("settings.json")
            try PersistenceFixtures.plant(Data("{}".utf8), at: file)

            try storage.saveSettings(PersistenceFixtures.customizedSettings())
            let loaded = try storage.loadSettings()

            #expect(loaded == PersistenceFixtures.customizedSettings())
        }
    }

    @Test func theKeysThatMarkASettingsFileAsCuposAreExactlyTheKeysOfAppSettings() throws {
        var settings = PersistenceFixtures.customizedSettings()
        settings.menuBarAccountID = PersistenceFixtures.accountA
        let encoded = try JSONEncoder().encode(settings)
        let json = try JSONValue.parse(encoded)
        let written = Set(json.objectValue?.keys.map { $0 } ?? [])

        #expect(FileAppStorage.settingsKeys == written)
    }

    @Test func aDataFolderThatIsAnotherToolsHomeIsOnlyRead() async throws {
        try await PersistenceFixtures.withFolder { home in
            let claudeHome = home.appendingPathComponent(".claude", isDirectory: true)
            try FileManager.default.createDirectory(at: claudeHome, withIntermediateDirectories: true)
            let settingsFile = claudeHome.appendingPathComponent("settings.json")
            let original = Data(Self.foreignSettings.utf8)
            try original.write(to: settingsFile)
            let storage = FileAppStorage(directory: claudeHome, now: { PersistenceFixtures.now }, homeDirectory: home)

            let loaded = try storage.loadSettings()
            let refusedSettings = thrownError { try storage.saveSettings(PersistenceFixtures.customizedSettings()) }
            let refusedAccounts = thrownError { try storage.saveAccounts(PersistenceFixtures.accounts()) }
            let refusedSnapshots = thrownError { try storage.saveSnapshots(PersistenceFixtures.snapshots()) }
            let bytes = try Data(contentsOf: settingsFile)
            let names = try PersistenceFixtures.names(in: claudeHome)

            #expect(loaded == AppSettings())
            #expect(refusedSettings is PersistenceError)
            #expect(refusedAccounts is PersistenceError)
            #expect(refusedSnapshots is PersistenceError)
            #expect(bytes == original)
            #expect(names == ["settings.json"])
        }
    }

    @Test func anUndecodableFileInAnotherToolsHomeIsLeftWhereItIs() async throws {
        try await PersistenceFixtures.withFolder { home in
            let codexHome = home.appendingPathComponent(".codex", isDirectory: true)
            let damaged = codexHome.appendingPathComponent("settings.json")
            try PersistenceFixtures.plant(Data("{broken".utf8), at: damaged)
            let storage = FileAppStorage(directory: codexHome, now: { PersistenceFixtures.now }, homeDirectory: home)

            let readError = thrownError { _ = try storage.loadSettings() }
            let names = try PersistenceFixtures.names(in: codexHome)

            #expect(readError is PersistenceError)
            #expect(FileManager.default.fileExists(atPath: damaged.path))
            #expect(names == ["settings.json"])
        }
    }

    @Test func onlyTheFourToolHomesAreProtected() {
        let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        for name in [".claude", ".codex", ".grok", ".gemini"] {
            let folder = home.appendingPathComponent(name, isDirectory: true)
            #expect(FileAppStorage.isToolHome(folder, homeDirectory: home), "\(name)")
        }
        #expect(!FileAppStorage.isToolHome(home, homeDirectory: home))
        #expect(!FileAppStorage.isToolHome(home.appendingPathComponent("Documents", isDirectory: true), homeDirectory: home))
        #expect(!FileAppStorage.isToolHome(home.appendingPathComponent(".claude/cupo", isDirectory: true), homeDirectory: home))
    }
}
