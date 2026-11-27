import Foundation
import CupoCore

/// Builders for the accounts, windows and snapshots that the menu bar tests describe. They carry no demo data, so a change
/// to the demo agents never changes what these tests see.
enum MenuBarFixture {
    /// A fixed moment, which every reading in these tests was taken at.
    static let now = Date(timeIntervalSince1970: 1_791_734_000)

    static func account(_ name: String, _ provider: ProviderKind = .claudeCode, enabled: Bool = true,
                        sortIndex: Int = 0) -> AgentAccount {
        AgentAccount(name: name, provider: provider, isEnabled: enabled, createdAt: Date(timeIntervalSince1970: 0),
                     sortIndex: sortIndex)
    }

    /// A window that resets `resetsIn` seconds after `now`, or never when `resetsIn` is `nil`.
    static func window(_ id: String = "five_hour", kind: WindowKind = .fiveHour, title: String = "5-hour window",
                       group: String? = nil, used: Double, resetsIn: TimeInterval? = 3_600) -> QuotaWindow {
        QuotaWindow(
            id: id,
            kind: kind,
            title: title,
            group: group,
            usedFraction: used,
            resetsAt: resetsIn.map { now.addingTimeInterval($0) },
            duration: kind.nominalDuration
        )
    }

    static func snapshot(for account: AgentAccount, status: SnapshotStatus = .ok, windows: [QuotaWindow] = [],
                         plan: String? = nil) -> UsageSnapshot {
        UsageSnapshot(
            accountID: account.id,
            fetchedAt: now,
            lastSuccessAt: now,
            status: status,
            source: .liveAPI,
            planName: plan,
            windows: windows
        )
    }
}
