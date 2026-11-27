import Foundation
import Testing
@testable import CupoCore
import CupoTestSupport

@Suite struct StorageObservabilityTests {
    @Test func aStorageDecodeFailureYieldsOneFaultEvent() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let folder = PersistenceFixtures.dataFolder(in: root)
            let original = folder.appendingPathComponent("accounts.json")
            try PersistenceFixtures.plant(Data("not json".utf8), at: original)

            let sink = FakeCupoLogSink()
            await CupoLog.$sink.withValue(sink) {
                _ = try? storage.loadAccounts()
            }

            let faultEvents = sink.events.filter { $0.level == .fault }
            #expect(faultEvents.count == 1)
        }
    }
}
