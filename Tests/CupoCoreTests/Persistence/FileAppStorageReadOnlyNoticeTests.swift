import Foundation
import Testing
@testable import CupoCore

/// A skipped entry in a folder Cupo only reads is reported without a claim that a copy was kept, since none is made
/// there (S1, F1).
@Suite struct FileAppStorageReadOnlyNoticeTests {
    private static let codex = #"{"id":"6F1C2B3A-4444-4000-8000-000000000001","name":"Codex","provider":"codex"}"#
    /// An agent kind that a newer version of Cupo writes and this version does not know.
    private static let future = #"{"id":"6F1C2B3A-4444-4000-8000-000000000003","name":"Future","provider":"futureKind"}"#

    @Test func skippedAgentsInAToolHomeAreReportedWithoutAClaimOfACopy() async throws {
        try await PersistenceFixtures.withFolder { home in
            let codexHome = home.appendingPathComponent(".codex", isDirectory: true)
            let file = codexHome.appendingPathComponent("accounts.json")
            try PersistenceFixtures.plant(Data("[\(Self.codex),\(Self.future)]".utf8), at: file)
            let storage = FileAppStorage(directory: codexHome, now: { PersistenceFixtures.now }, homeDirectory: home)

            let accounts = try storage.loadAccounts()

            #expect(accounts?.count == 1)
            #expect(storage.consumeLoadNotices() == ["1 saved agent could not be read and was left out."])
            #expect(try PersistenceFixtures.names(in: codexHome) == ["accounts.json"])
        }
    }
}
