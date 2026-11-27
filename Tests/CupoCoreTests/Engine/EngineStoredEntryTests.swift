import Foundation
import Testing
@testable import CupoCore

/// A saved agent that this version cannot read must not cost the user their agents or run the first-launch import again.
@MainActor
@Suite struct EngineStoredEntryTests {
    @Test func aSavedListWithOnlyUnknownAgentsIsNotAFirstLaunch() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let future = #"[{"id":"6F1C2B3A-4444-4000-8000-000000000003","name":"Future","provider":"futureKind"}]"#
            try PersistenceFixtures.plant(Data(future.utf8), at: folder.appendingPathComponent("accounts.json"))
            let harness = EngineHarness(storage: storage, kinds: [.codex], detections: [.codex: .found("Signed in")])

            await harness.model.loadSavedState()

            #expect(harness.model.hasLoaded)
            #expect(harness.model.accounts.isEmpty)
        }
    }

    @Test func theKnownAgentsSurviveAnUnknownOneBesideThem() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let codex = #"{"id":"6F1C2B3A-4444-4000-8000-000000000001","name":"Codex","provider":"codex"}"#
            let future = #"{"id":"6F1C2B3A-4444-4000-8000-000000000003","name":"Future","provider":"futureKind"}"#
            try PersistenceFixtures.plant(Data("[\(codex),\(future)]".utf8),
                                          at: folder.appendingPathComponent("accounts.json"))
            let harness = EngineHarness(storage: storage, kinds: [.codex], detections: [.codex: .found("Signed in")])

            await harness.model.loadSavedState()

            #expect(harness.model.accounts.map(\.name) == ["Codex"])
        }
    }
}
