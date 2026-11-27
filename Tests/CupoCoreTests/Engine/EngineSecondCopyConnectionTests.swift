import Foundation
import Testing
@testable import CupoCore

/// A copy whose data folder another running copy holds does not read a provider for a connection check either, so it
/// cannot start a sign-in renewal beside the first copy (F4).
@MainActor
@Suite struct EngineSecondCopyConnectionTests {
    @Test func aSecondCopyDoesNotReadAProviderForAConnectionCheck() async throws {
        try await PersistenceFixtures.withFolder { root in
            let first = EngineHarness(storage: PersistenceFixtures.storage(in: root), kinds: [.codex],
                                      detections: [.codex: .found("Signed in")])
            await first.model.loadSavedState()
            let second = EngineHarness(storage: PersistenceFixtures.storage(in: root), kinds: [.codex],
                                       detections: [.codex: .found("Signed in")])
            await second.model.loadSavedState()
            let checked = EngineFixtures.account("Codex", id: EngineFixtures.codexID)

            let result = await second.model.testConnection(for: checked)
            let calls = await second.script.callCount(for: checked.id)
            var failure: ProviderError?
            if case .failure(let error) = result {
                failure = error
            }

            #expect(calls == 0)
            #expect(failure == .unavailable(AppModel.dataFolderInUseMessage))
        }
    }
}
