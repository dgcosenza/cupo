import Foundation

/// Fixed demo data for demo mode: the accounts, providers that answer deterministically from the clock, usage history
/// and the readings the app starts with.
public enum DemoData {
    /// The demo accounts in catalogue order: the built-in agents, the extra accounts that cover the paused, unreachable and
    /// long-name states, and the custom agent last. Every account has fixed identifiers.
    public static func accounts(now: Date) -> [AgentAccount] {
        let createdAt = now.addingTimeInterval(-30 * 86_400)
        return DemoCatalog.accounts.enumerated().map { index, demo in
            AgentAccount(
                id: demo.id,
                name: demo.name ?? ProviderCatalog.descriptor(for: demo.kind).displayName,
                provider: demo.kind,
                isEnabled: demo.isEnabled,
                settings: demo.templateID.map { [ProviderSettingKey.templateID: $0] } ?? [:],
                manualWindows: DemoCatalog.manualWindows(for: demo, now: now),
                createdAt: createdAt,
                sortIndex: index
            )
        }
    }

    /// A registry with a demo provider for every kind, so every agent kind can be shown in demo mode. Readings are
    /// computed from the environment clock.
    public static func registry() -> ProviderRegistry {
        ProviderRegistry(ProviderKind.allCases.map { kind -> any UsageProvider in DemoProvider(kind: kind) })
    }

    /// Usage samples for each demo account’s windows, oldest first, ending at the account’s current reading.
    public static func history(now: Date) -> [UUID: [HistoryPoint]] {
        var result: [UUID: [HistoryPoint]] = [:]
        for demo in DemoCatalog.accounts {
            let points = DemoHistory.points(for: demo, now: now)
            if !points.isEmpty {
                result[demo.id] = points
            }
        }
        return result
    }

    /// The readings the demo starts with, for the accounts that the first refresh does not replace. A paused agent is
    /// never refreshed, and an unreachable agent fails its first refresh and keeps the windows of this reading.
    public static func snapshots(now: Date) -> [UUID: UsageSnapshot] {
        var result: [UUID: UsageSnapshot] = [:]
        for demo in DemoCatalog.accounts where !demo.isEnabled || demo.isUnreachable {
            let readingTime = now.addingTimeInterval(-DemoCatalog.readingAge(demo))
            result[demo.id] = UsageSnapshot(
                accountID: demo.id,
                fetchedAt: readingTime,
                lastSuccessAt: readingTime,
                status: .ok,
                source: .demo,
                planName: demo.planName,
                windows: DemoCatalog.windows(for: demo, now: now),
                facts: demo.facts
            )
        }
        return result
    }
}
