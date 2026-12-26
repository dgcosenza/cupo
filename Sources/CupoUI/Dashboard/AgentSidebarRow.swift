import SwiftUI
import CupoCore

/// One agent in the sidebar: its icon, its name, and at the trailing edge the indicator that `SidebarIndicator` chose.
/// The row redraws every 30 seconds on its own, so a window that has reset shows as fresh without the list being rebuilt.
@MainActor struct AgentSidebarRow: View, Equatable {
    let account: AgentAccount
    /// The latest reading of this agent, passed in so that the row is redrawn when its own reading changes, not every row.
    let snapshot: UsageSnapshot?
    @Environment(AppModel.self) private var model
    /// `true` while the pointer is over the row, which enlarges its icon.
    @State private var isHovered = false

    /// Two rows are equal when they would show the same agent with the same reading. The clock is the row’s own timeline.
    nonisolated static func == (lhs: AgentSidebarRow, rhs: AgentSidebarRow) -> Bool {
        lhs.account == rhs.account && lhs.snapshot == rhs.snapshot
    }

    /// Shared epoch so every sidebar row coalesces its 30-second refresh into one runloop wakeup.
    private static let timelineEpoch = Date(timeIntervalSinceReferenceDate: 0)

    var body: some View {
        TimelineView(.periodic(from: Self.timelineEpoch, by: 30)) { context in
            content(now: context.date)
        }
    }

    private func content(now: Date) -> some View {
        let indicator = SidebarIndicator.make(
            isEnabled: account.isEnabled,
            status: snapshot?.status,
            mostConstrained: WindowRanking.mostConstrained(ManualWindowNote.summaryWindows(snapshot, now: now)),
            mode: model.settings.displayMode,
            locale: model.settings.displayLocale,
            now: now
        )
        return HStack(spacing: Theme.Spacing.s) {
            ProviderIconView(account: account, size: 20, popTrigger: snapshot?.lastSuccessAt)
            Text(account.name)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: Theme.Spacing.xs)
            SidebarIndicatorView(indicator: indicator)
        }
        // The icon of a hovered row grows, as the icon of a hovered card does.
        .environment(\.cupoHovered, isHovered)
        .onHover { isHovered = $0 }
        .opacity(account.isEnabled ? 1 : Theme.disabledCardOpacity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel(indicator))
        .accessibilityIdentifier(AccessibilityID.agentRow(account.id))
    }

    /// The name, followed by what the indicator says when it says something.
    private func accessibilityLabel(_ indicator: SidebarIndicator) -> String {
        guard let spoken = indicator.spokenText else { return account.name }
        return String(localized: "\(account.name), \(spoken)")
    }
}
