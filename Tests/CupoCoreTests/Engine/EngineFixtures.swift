import Foundation
@testable import CupoCore

/// Builders for the records the engine tests use. Every value is obviously fake.
enum EngineFixtures {
    /// 2026-10-11T15:53:20Z: the fixed "now" of every engine test.
    static let start = Date(timeIntervalSince1970: 1_791_734_000)

    /// A stable id so that tests can name accounts across storage round trips.
    static let codexID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    static let grokBotID = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    static let claudeID = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!

    static func account(_ name: String, provider: ProviderKind = .codex, id: UUID = UUID(),
                        enabled: Bool = true, sortIndex: Int = 0, createdAt: Date = start,
                        settings: [String: String] = [:], manualWindows: [ManualWindow] = []) -> AgentAccount {
        AgentAccount(id: id, name: name, provider: provider, isEnabled: enabled, settings: settings,
                     manualWindows: manualWindows, createdAt: createdAt, sortIndex: sortIndex)
    }

    static func window(_ id: String = "five_hour", kind: WindowKind = .fiveHour, used: Double,
                       resetsAt: Date? = nil, title: String = "5-hour window", group: String? = nil,
                       disabled: Bool = false) -> QuotaWindow {
        QuotaWindow(id: id, kind: kind, title: title, group: group, usedFraction: used, resetsAt: resetsAt,
                    duration: kind.nominalDuration, isDisabled: disabled)
    }

    static func reading(_ windows: [QuotaWindow], plan: String? = "Plus", label: String? = "tester@example.com",
                        source: SnapshotSource = .liveAPI, dataAsOf: Date? = nil,
                        facts: [UsageFact] = []) -> ProviderReading {
        ProviderReading(windows: windows, planName: plan, accountLabel: label, facts: facts,
                        source: source, dataAsOf: dataAsOf)
    }

    static func snapshot(_ accountID: UUID, windows: [QuotaWindow], status: SnapshotStatus = .ok,
                         fetchedAt: Date = start, lastSuccessAt: Date? = start) -> UsageSnapshot {
        UsageSnapshot(accountID: accountID, fetchedAt: fetchedAt, lastSuccessAt: lastSuccessAt, status: status,
                      source: .liveAPI, planName: "Plus", accountLabel: "tester@example.com", windows: windows)
    }

    /// The whole-minute key the notification ids use for a reset time.
    static func periodKey(_ date: Date) -> String {
        String(Int64((date.timeIntervalSince1970 / 60).rounded(.down)))
    }
}

/// An app model wired to scripted providers, an injected clock and the given storage.
@MainActor
final class EngineHarness {
    let clock: EngineClock
    let script: EngineScript
    let model: AppModel

    init(storage: any AppStorage, kinds: [ProviderKind] = [.codex],
         detections: [ProviderKind: DetectionResult] = [:], tickInterval: TimeInterval = 3600,
         randomUnit: @escaping @Sendable () -> Double = { 1 }) {
        let clock = EngineClock(EngineFixtures.start)
        let script = EngineScript()
        let providers: [any UsageProvider] = kinds.map { kind in
            EngineScriptedProvider(kind: kind, script: script,
                                   detection: detections[kind] ?? .notFound("Engine test agent is not installed."))
        }
        self.clock = clock
        self.script = script
        model = AppModel(registry: ProviderRegistry(providers), storage: storage,
                         environment: engineEnvironment(clock: clock, randomUnit: randomUnit), tickInterval: tickInterval)
    }
}
