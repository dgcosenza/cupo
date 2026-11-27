import Foundation
import Testing
@testable import CupoCore
import CupoTestSupport
@testable import CupoUI

/// Records how many provider reads overlap, and which agents were read.
private final class ReadProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var inFlight = 0
    private var maximum = 0
    private var reads: [UUID] = []

    func began(_ id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        inFlight += 1
        maximum = max(maximum, inFlight)
        reads.append(id)
    }

    func ended() {
        lock.lock()
        defer { lock.unlock() }
        inFlight -= 1
    }

    /// The largest number of reads seen in flight at once, and the agents read, in the order they started.
    var summary: (maximum: Int, reads: [UUID]) {
        lock.lock()
        defer { lock.unlock() }
        return (maximum, reads)
    }
}

/// A provider whose every read is held for a moment, so that reads started together are seen to overlap.
private struct HeldReadProvider: UsageProvider {
    let kind: ProviderKind
    let probe: ReadProbe

    func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        .found("Test")
    }

    func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        probe.began(account.id)
        defer { probe.ended() }
        try await Task.sleep(for: .milliseconds(20))
        return ProviderReading(
            windows: [QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.1)],
            source: .liveAPI
        )
    }
}

@MainActor
@Suite("Refresh All reads")
struct RefreshAllReadTests {
    /// A model holding the given accounts, read through a provider that reports into `probe`.
    private func makeModel(_ accounts: [AgentAccount], probe: ReadProbe) -> AppModel {
        let model = AppModel(
            registry: ProviderRegistry([HeldReadProvider(kind: .codex, probe: probe)]),
            storage: InMemoryAppStorage(),
            environment: TestEnvironment.make().environment
        )
        for account in accounts {
            model.addAccount(account)
        }
        return model
    }

    @Test("Refresh All never has more reads in flight than the engine allows, and reads every enabled agent once")
    func boundedAndComplete() async {
        let probe = ReadProbe()
        let enabled = (0..<10).map { AgentAccount(name: "Codex \($0)", provider: .codex) }
        let model = makeModel(enabled, probe: probe)
        await AgentActions(model: model, router: AppRouter()).refreshAll().value
        let summary = probe.summary
        #expect(summary.maximum <= AppModel.maximumConcurrentRefreshes)
        #expect(summary.maximum >= 2)
        #expect(summary.reads.count == enabled.count)
        #expect(Set(summary.reads) == Set(enabled.map(\.id)))
    }

    @Test("Refresh All never reads a paused agent")
    func pausedAgentsAreNotRead() async {
        let probe = ReadProbe()
        let codex = AgentAccount(name: "Codex", provider: .codex)
        let paused = AgentAccount(name: "Paused", provider: .codex, isEnabled: false)
        let model = makeModel([codex, paused], probe: probe)
        await AgentActions(model: model, router: AppRouter()).refreshAll().value
        #expect(probe.summary.reads == [codex.id])
    }

    @Test("Refresh All is offered only when at least one agent is enabled")
    func offeredOnlyWithAnEnabledAgent() {
        let probe = ReadProbe()
        let paused = makeModel([AgentAccount(name: "Paused", provider: .codex, isEnabled: false)], probe: probe)
        #expect(AgentActions(model: paused, router: AppRouter()).canRefreshAll == false)

        let live = makeModel([AgentAccount(name: "Codex", provider: .codex)], probe: probe)
        #expect(AgentActions(model: live, router: AppRouter()).canRefreshAll)
    }
}
