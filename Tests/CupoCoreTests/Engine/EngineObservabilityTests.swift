import Foundation
import Testing
@testable import CupoCore
import CupoTestSupport

@MainActor
@Suite struct EngineObservabilityTests {
    @Test func aProviderFailureYieldsOneErrorEventWithProviderAndErrorCase() async {
        let account = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
        let storage = InMemoryAppStorage(accounts: [account])
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()
        let id = account.id
        let fakeKey = "sk-fake-secret-123"
        await harness.script.queue([.failure(.network("network down \(fakeKey)"))], for: id)

        let sink = FakeCupoLogSink()
        await CupoLog.$sink.withValue(sink) {
            await harness.model.refresh(id: id, userInitiated: false)
        }

        let errorEvents = sink.events.filter { $0.level == .error }
        #expect(errorEvents.count == 1)
        #expect(errorEvents.first?.provider == .codex)
        #expect(errorEvents.first?.errorCase == "network")
        for event in sink.events {
            #expect(!(event.detail ?? "").contains(fakeKey))
        }
    }

    @Test func aSuccessfulRefreshYieldsOneFinishEventWithDurationMs() async {
        let account = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
        let storage = InMemoryAppStorage(accounts: [account])
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()
        let id = account.id
        await harness.script.queue([.reading(EngineFixtures.reading([EngineFixtures.window(used: 0.4)]))], for: id)

        let sink = FakeCupoLogSink()
        await CupoLog.$sink.withValue(sink) {
            await harness.model.refresh(id: id, userInitiated: false)
        }

        let finishEvents = sink.events.filter { $0.name == "refresh.finish" }
        #expect(finishEvents.count == 1)
        #expect(finishEvents.first?.durationMs != nil)
    }

    @Test func aCancelledRefreshYieldsNoErrorEvent() async {
        let account = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
        let storage = InMemoryAppStorage(accounts: [account])
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()
        let id = account.id
        await harness.script.queue([.cancelled], for: id)

        let sink = FakeCupoLogSink()
        await CupoLog.$sink.withValue(sink) {
            await harness.model.refresh(id: id, userInitiated: false)
        }

        let errorEvents = sink.events.filter { $0.level == .error }
        #expect(errorEvents.isEmpty)
    }
}
