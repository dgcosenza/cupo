import Foundation
import Testing
@testable import CupoCore

/// A list or map document whose entries are read one at a time: the entries that decode are kept, the others are skipped,
/// and the original bytes are kept under a quarantine name once, before the document is saved over.
@Suite struct FileAppStorageEntryToleranceTests {
    private static let codex = #"{"id":"6F1C2B3A-4444-4000-8000-000000000001","name":"Codex","provider":"codex"}"#
    private static let custom = #"{"id":"6F1C2B3A-4444-4000-8000-000000000002","name":"Custom","provider":"manual"}"#
    /// An agent kind that a newer version of Cupo writes and this version does not know.
    private static let future = #"{"id":"6F1C2B3A-4444-4000-8000-000000000003","name":"Future","provider":"futureKind"}"#

    @Test func oneUndecodableAccountDoesNotCostTheOthers() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("accounts.json")
            let original = Data("[\(Self.codex),\(Self.future),\(Self.custom)]".utf8)
            try PersistenceFixtures.plant(original, at: file)

            let loaded = try storage.loadAccounts()
            #expect(loaded?.map(\.name) == ["Codex", "Custom"])

            // The original stays where it is, and an identical copy is kept under the usual quarantine name.
            #expect(FileManager.default.fileExists(atPath: file.path))
            let copies = try PersistenceFixtures.quarantined(named: "accounts.json", in: folder)
            #expect(copies.map(\.lastPathComponent) == ["accounts.json.corrupt-\(PersistenceFixtures.nowUnixSeconds)"])
            let copy = try #require(copies.first)
            let copied = try Data(contentsOf: copy)
            #expect(copied == original)
        }
    }

    @Test func theCopyIsKeptOnceNoMatterHowOftenTheDocumentIsRead() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("accounts.json")
            try PersistenceFixtures.plant(Data("[\(Self.codex),\(Self.future)]".utf8), at: file)

            let first = try storage.loadAccounts()
            let second = try storage.loadAccounts()
            let third = try storage.loadAccounts()
            #expect(first?.map(\.name) == ["Codex"])
            #expect(second == first)
            #expect(third == first)

            let copies = try PersistenceFixtures.quarantined(named: "accounts.json", in: folder)
            #expect(copies.count == 1)
        }
    }

    @Test func savingAfterASkippedEntryWritesTheKeptAccountsAndTheCopyKeepsTheOriginalBytes() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("accounts.json")
            let original = Data("[\(Self.codex),\(Self.future)]".utf8)
            try PersistenceFixtures.plant(original, at: file)
            let loaded = try storage.loadAccounts()
            let kept = try #require(loaded)

            try storage.saveAccounts(kept)

            let reloaded = try storage.loadAccounts()
            #expect(reloaded == kept)
            let copies = try PersistenceFixtures.quarantined(named: "accounts.json", in: folder)
            #expect(copies.count == 1)
            let copy = try #require(copies.first)
            let copied = try Data(contentsOf: copy)
            #expect(copied == original)
            let saved = try Data(contentsOf: file)
            #expect(!String(decoding: saved, as: UTF8.self).contains("futureKind"))
        }
    }

    @Test func aListWhoseEntriesAreAllUndecodableReadsAsEmptyNotAsMissing() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("accounts.json")
            try PersistenceFixtures.plant(Data("[\(Self.future),\(Self.future)]".utf8), at: file)

            // Empty, not `nil`: a `nil` would make the next launch run the first-launch import again.
            let loaded = try storage.loadAccounts()
            #expect(loaded == [])

            let copies = try PersistenceFixtures.quarantined(named: "accounts.json", in: folder)
            #expect(copies.count == 1)
        }
    }

    @Test func entriesThatAreNotAccountsAtAllAreSkipped() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("accounts.json")
            try PersistenceFixtures.plant(Data("[1, \"text\", null, \(Self.codex)]".utf8), at: file)

            let loaded = try storage.loadAccounts()
            #expect(loaded?.map(\.name) == ["Codex"])

            let copies = try PersistenceFixtures.quarantined(named: "accounts.json", in: folder)
            #expect(copies.count == 1)
        }
    }

    @Test func aTopLevelObjectInsteadOfAListIsStillQuarantinedAsAWhole() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("accounts.json")
            let original = Data("{\"accounts\": [\(Self.codex)]}".utf8)
            try PersistenceFixtures.plant(original, at: file)

            let loaded = try storage.loadAccounts()
            #expect(loaded == nil)
            #expect(!FileManager.default.fileExists(atPath: file.path))

            let copies = try PersistenceFixtures.quarantined(named: "accounts.json", in: folder)
            #expect(copies.count == 1)
            let copy = try #require(copies.first)
            let copied = try Data(contentsOf: copy)
            #expect(copied == original)
        }
    }

    @Test func aSnapshotThatDoesNotDecodeIsSkippedAndTheOthersAreKept() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("snapshots.json")
            let good = PersistenceFixtures.accountA
            let bad = PersistenceFixtures.accountB

            // Bodies taken from a file this storage wrote itself, so they are exactly what it expects.
            try storage.saveSnapshots(PersistenceFixtures.snapshots())
            let savedData = try Data(contentsOf: file)
            let json = try JSONSerialization.jsonObject(with: savedData)
            let saved = try #require(json as? [String: Any])
            let goodBody = try #require(saved[good.uuidString])
            var badBody = try #require(saved[bad.uuidString] as? [String: Any])
            badBody["source"] = "futureSource"
            let original = try JSONSerialization.data(withJSONObject: [
                good.uuidString: goodBody,
                bad.uuidString: badBody,
            ])
            try PersistenceFixtures.plant(original, at: file)

            let loaded = try storage.loadSnapshots()
            #expect(Set(loaded.keys) == [good])
            #expect(loaded[good] == PersistenceFixtures.snapshots()[good])

            let copies = try PersistenceFixtures.quarantined(named: "snapshots.json", in: folder)
            #expect(copies.count == 1)
            let copy = try #require(copies.first)
            let copied = try Data(contentsOf: copy)
            #expect(copied == original)
        }
    }

    @Test func aHistoryPointThatDoesNotDecodeIsSkippedAndTheOthersAreKept() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let account = PersistenceFixtures.accountA
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            let original = Data(#"""
            {"windowID": "weekly", "timestamp": 1791734100, "usedFraction": 0.6}
            {"windowID": "weekly", "timestamp": "not a date", "usedFraction": 0.4}
            {"windowID": "five_hour", "timestamp": 1791734000, "usedFraction": 0.5}

            """#.utf8)
            try PersistenceFixtures.plant(original, at: file)

            let loaded = try storage.loadHistory(accountID: account)
            #expect(loaded.map(\.usedFraction) == [0.5, 0.6])

            let copies = try PersistenceFixtures.quarantined(named: file.lastPathComponent,
                                                             in: file.deletingLastPathComponent())
            #expect(copies.count == 1)
            let copy = try #require(copies.first)
            let copied = try Data(contentsOf: copy)
            #expect(copied == original)
        }
    }

    @Test func deletingHistoryWithASkippedPointKeepsTheCopyAndRemovesTheFile() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let account = PersistenceFixtures.accountA
            let file = PersistenceFixtures.historyFile(for: account, in: root)
            let original = Data(#"{"windowID":"weekly","timestamp":"not a date","usedFraction":0.4}"#.utf8)
            try PersistenceFixtures.plant(original, at: file)

            try storage.deleteHistory(accountID: account)
            #expect(!FileManager.default.fileExists(atPath: file.path))

            let copies = try PersistenceFixtures.quarantined(named: file.lastPathComponent,
                                                             in: file.deletingLastPathComponent())
            #expect(copies.count == 1)
            let copy = try #require(copies.first)
            let copied = try Data(contentsOf: copy)
            #expect(copied == original)
        }
    }

    @Test func aDocumentWithASkippedEntryThatCannotBeCopiedAsideThrowsAndIsLeftAlone() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let file = folder.appendingPathComponent("accounts.json")
            let original = Data("[\(Self.codex),\(Self.future)]".utf8)
            try PersistenceFixtures.plant(original, at: file)
            try PersistenceFixtures.setMode(0o500, of: folder)
            defer { try? PersistenceFixtures.setMode(0o700, of: folder) }

            // Nothing can be kept, so the document must not be read as if it were whole.
            do {
                _ = try storage.loadAccounts()
                Issue.record("A document whose copy could not be kept was read.")
            } catch let error as PersistenceError {
                guard case .copyFailed = error else {
                    Issue.record("Expected copyFailed, got \(error).")
                    return
                }
            }

            try PersistenceFixtures.setMode(0o700, of: folder)
            let bytes = try Data(contentsOf: file)
            #expect(bytes == original)
            let copies = try PersistenceFixtures.quarantined(named: "accounts.json", in: folder)
            #expect(copies.isEmpty)
        }
    }

    @Test func aDocumentWhoseEntriesAllDecodeLeavesNoCopy() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            try PersistenceFixtures.plant(Data("[\(Self.codex),\(Self.custom)]".utf8),
                                          at: folder.appendingPathComponent("accounts.json"))

            let loaded = try storage.loadAccounts()
            #expect(loaded?.map(\.name) == ["Codex", "Custom"])

            let copies = try PersistenceFixtures.quarantined(named: "accounts.json", in: folder)
            #expect(copies.isEmpty)
        }
    }
}
