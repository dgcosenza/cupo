import Foundation
import Testing
@testable import CupoCore

/// The sentences a storage queues about saved data it left out while loading. Each notice is returned once.
@Suite struct FileAppStorageLoadNoticeTests {
    private static let codex = #"{"id":"6F1C2B3A-4444-4000-8000-000000000001","name":"Codex","provider":"codex"}"#
    /// An agent kind that a newer version of Cupo writes and this version does not know.
    private static let future = #"{"id":"6F1C2B3A-4444-4000-8000-000000000003","name":"Future","provider":"futureKind"}"#

    @Test func severalSkippedAgentsAreReportedAsOneSentence() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let file = PersistenceFixtures.dataFolder(in: root).appendingPathComponent("accounts.json")
            try PersistenceFixtures.plant(Data("[\(Self.codex),\(Self.future),\(Self.future)]".utf8), at: file)

            _ = try storage.loadAccounts()

            #expect(storage.consumeLoadNotices() == [
                "2 saved agents could not be read and were left out. A copy of the original file was kept in Cupo’s data folder.",
            ])
        }
    }

    @Test func aSingleSkippedAgentUsesTheSingularSentence() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let file = PersistenceFixtures.dataFolder(in: root).appendingPathComponent("accounts.json")
            try PersistenceFixtures.plant(Data("[\(Self.codex),\(Self.future)]".utf8), at: file)

            _ = try storage.loadAccounts()

            #expect(storage.consumeLoadNotices() == [
                "1 saved agent could not be read and was left out. A copy of the original file was kept in Cupo’s data folder.",
            ])
        }
    }

    @Test func eachNoticeIsReturnedOnceAndTheSameDocumentIsNotReportedAgain() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let file = PersistenceFixtures.dataFolder(in: root).appendingPathComponent("accounts.json")
            try PersistenceFixtures.plant(Data("[\(Self.codex),\(Self.future)]".utf8), at: file)

            _ = try storage.loadAccounts()
            _ = try storage.loadAccounts()

            #expect(storage.consumeLoadNotices().count == 1)
            #expect(storage.consumeLoadNotices().isEmpty)
        }
    }

    @Test func aCleanDocumentQueuesNothing() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            try storage.saveAccounts(PersistenceFixtures.accounts())

            _ = try storage.loadAccounts()

            #expect(storage.consumeLoadNotices().isEmpty)
        }
    }

    @Test func aSkippedUsageSampleIsReportedWithItsAccountsHistory() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let account = PersistenceFixtures.accountA
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            let good = #"{"windowID":"weekly","timestamp":1791734000,"usedFraction":0.4}"#
            let bad = #"{"windowID":"weekly","timestamp":1791734060,"usedFraction":"lots"}"#
            try PersistenceFixtures.plant(Data("\(good)\n\(bad)\n".utf8), at: file)

            let points = try storage.loadHistory(accountID: account)

            #expect(points.map(\.usedFraction) == [0.4])
            #expect(storage.consumeLoadNotices() == [
                "1 usage sample of an agent could not be read and was left out. A copy of the original file was kept in Cupo’s data folder.",
            ])
        }
    }

    @Test func aSettingsFileThatCannotBeReadIsReportedAsMovedAside() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let file = PersistenceFixtures.dataFolder(in: root).appendingPathComponent("settings.json")
            try PersistenceFixtures.plant(Data("{\"refreshIntervalSeconds\": 60,".utf8), at: file)

            let settings = try storage.loadSettings()

            #expect(settings == AppSettings())
            #expect(storage.consumeLoadNotices() == [
                "Cupo could not read its saved settings, so the file was moved aside. A copy is kept in Cupo’s data folder.",
            ])
        }
    }
}
