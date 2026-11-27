import SwiftUI
import CupoCore

/// The windows of a card: a loading indicator before the first reading, otherwise the gauges or the grouped list
/// chosen by `AgentCardLayout`. Windows kept from an earlier success are dimmed beneath a failed refresh.
struct AgentCardWindows: View {
    let windows: [QuotaWindow]
    let snapshot: UsageSnapshot?
    /// A paused agent is never read, so its card does not wait for a reading.
    let isEnabled: Bool
    /// When set, the gauges and bars draw in from zero after this delay the first time the card appears.
    var entranceDelay: TimeInterval? = nil

    var body: some View {
        if AgentCardLayout.showsLoading(hasSnapshot: snapshot != nil, isEnabled: isEnabled) {
            loading
        } else if AgentCardLayout.showsPausedNote(hasSnapshot: snapshot != nil, isEnabled: isEnabled) {
            PausedAgentNote()
        } else if let snapshot {
            content(snapshot: snapshot)
                .opacity(AgentCardLayout.windowsAreStale(status: snapshot.status, windows: windows) ? 0.6 : 1)
        }
    }

    private var loading: some View {
        VStack(spacing: Theme.Spacing.xs) {
            ProgressView()
                .controlSize(.small)
            Text("Loading…")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 96)
    }

    @ViewBuilder
    private func content(snapshot: UsageSnapshot) -> some View {
        switch AgentCardLayout.make(windows: windows) {
        case .empty:
            emptyContent(snapshot: snapshot)
        case .single:
            ForEach(windows) { window in
                WindowGaugeView(window: window, ringSize: 72, entranceDelay: entranceDelay)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .pair:
            HStack(alignment: .top, spacing: Theme.gridGutter) {
                ForEach(windows) { window in
                    WindowGaugeView(window: window, ringSize: 56, entranceDelay: entranceDelay)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        case .list:
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                ForEach(WindowRanking.grouped(windows)) { group in
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        if let name = group.name {
                            WindowGroupHeading(
                                name: name,
                                facts: snapshot.facts,
                                titleFont: .caption,
                                membersFont: .caption2,
                                usesSecondaryTitle: true
                            )
                        }
                        ForEach(group.windows) { window in
                            WindowRowView(window: window, entranceDelay: entranceDelay)
                        }
                    }
                }
            }
        case .gaugeGroups:
            // Grouped windows keep the same gauge as every other agent, under their headings: the groups say which
            // models each window covers, not that the card should switch to bars.
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                ForEach(WindowRanking.grouped(windows)) { group in
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        if let name = group.name {
                            WindowGroupHeading(
                                name: name,
                                facts: snapshot.facts,
                                titleFont: .caption,
                                membersFont: .caption2,
                                usesSecondaryTitle: true
                            )
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.gridGutter),
                                            GridItem(.flexible(), spacing: Theme.gridGutter)],
                                  alignment: .leading, spacing: Theme.Spacing.s) {
                            ForEach(group.windows) { window in
                                WindowGaugeView(window: window, ringSize: 56, entranceDelay: entranceDelay)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }
        }
    }

    /// What a card with no windows shows: the facts of an ok reading, which some agents report instead of windows, and
    /// otherwise the note that none are reported. A failed refresh is explained by its banner alone.
    @ViewBuilder
    private func emptyContent(snapshot: UsageSnapshot) -> some View {
        let facts = AgentCardLayout.emptyCardFacts(snapshot.facts, status: snapshot.status)
        if !facts.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                    FactRow(fact: fact)
                }
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if AgentCardLayout.showsNoWindowsNote(status: snapshot.status) {
            Text("No usage windows reported.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
