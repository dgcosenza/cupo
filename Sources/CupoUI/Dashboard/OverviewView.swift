import SwiftUI
import CupoCore

/// The Overview: three summary tiles above one card per agent, in a column that is centred and as wide as its cards.
/// The windows are re-read every 30 seconds, so a reset that passes shows as a fresh window without any user action.
struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.cupoMotion) private var motion
    /// The width the scroll view offers the column, measured once it has been laid out.
    @State private var viewportWidth: CGFloat = 0
    /// Fixed epoch so the Overview coalesces its 30-second refresh with the sidebar and menu bar timelines.
    private static let timelineEpoch = Date(timeIntervalSinceReferenceDate: 0)

    var body: some View {
        TimelineView(.periodic(from: Self.timelineEpoch, by: 30)) { context in
            overview(now: context.date)
        }
    }

    private func overview(now: Date) -> some View {
        // The column is inset by the 20-point padding on each side.
        let inset = Theme.Spacing.l * 2
        let columnWidth: CGFloat? = viewportWidth > inset ? OverviewLayout.contentWidth(available: viewportWidth - inset) : nil
        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                if let message = storageNotice {
                    StorageNoticeBanner(message: message) {
                        router.dismissedStorageMessage = message
                    }
                    // A notice slides in from the top, and fades when it is dismissed.
                    .transition(motion.allowsMovement ? .move(edge: .top).combined(with: .opacity) : .opacity)
                }
                switch OverviewContent.make(hasLoaded: model.hasLoaded, accountCount: model.accounts.count) {
                case .loading:
                    loadingState
                case .empty:
                    emptyState
                case .agents:
                    OverviewSummaryTiles(now: now)
                    OverviewGridLayout(spans: model.accounts.map { OverviewLayout.rowSpan(for: $0.provider) }) {
                        // A card drawn first draws in first: the gauges of each card wait by its index, so the grid draws in order.
                        ForEach(Array(model.accounts.enumerated()), id: \.element.id) { index, account in
                            OverviewCardCell(account: account, now: now, entranceDelay: Motion.stagger(index: index))
                                .transition(cardTransition)
                        }
                    }
                    // Agents added or removed fade and scale in and out, rather than appearing at once.
                    .animation(motion.animation(Motion.state), value: model.accounts.map(\.id))
                }
            }
            // A maximum rather than a fixed width: a fixed width would become the detail column’s minimum, and the split
            // view could then not shrink the column to fit a narrow window.
            .frame(maxWidth: columnWidth, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .top)
            .padding(Theme.Spacing.l)
            .animation(motion.animation(Motion.state), value: storageNotice)
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            viewportWidth = width
        }
        .navigationTitle("Overview")
        // The subtitle is a view of its own, so a change to a reading redraws that line and not the whole Overview.
        .background {
            OverviewSubtitle(now: now)
        }
    }

    /// The storage notice the Overview shows now: `nil` when there is none, or when the person dismissed this exact message.
    private var storageNotice: String? {
        StorageNoticeRules.visibleMessage(current: model.lastStorageError, dismissed: router.dismissedStorageMessage)
    }

    /// How an agent’s card comes and goes: it fades in and out and grows from 96%, or only fades when movement is not allowed.
    private var cardTransition: AnyTransition {
        motion.allowsMovement ? .opacity.combined(with: .scale(scale: 0.96)) : .opacity
    }

    /// The Overview’s summary tiles. They read the readings themselves, so a change to one reading does not redraw the grid.
    private struct OverviewSummaryTiles: View {
        let now: Date
        @Environment(AppModel.self) private var model

        var body: some View {
            OverviewTiles(summary: OverviewSummary.make(accounts: model.accounts, snapshots: model.snapshots, now: now))
        }
    }

    /// The navigation subtitle, "Updated 2m ago". It reads the readings itself, so a change to one of them sets this line alone.
    private struct OverviewSubtitle: View {
        let now: Date
        @Environment(AppModel.self) private var model

        var body: some View {
            Color.clear
                .frame(width: 0, height: 0)
                .navigationSubtitle(Text(verbatim: OverviewText.updatedSubtitle(
                    snapshots: Array(model.snapshots.values),
                    now: now
                ) ?? ""))
        }
    }

    /// One agent’s card on the Overview. It reads the agent’s reading and refresh state itself, so the Overview’s own body
    /// does not change when a refresh starts or ends, and an unchanged card is not drawn again.
    private struct OverviewCardCell: View {
        let account: AgentAccount
        let now: Date
        let entranceDelay: TimeInterval
        @Environment(AppModel.self) private var model

        var body: some View {
            AgentCardView(
                account: account,
                snapshot: model.snapshot(for: account.id),
                isRefreshing: model.isRefreshing(account.id),
                now: now,
                entranceDelay: entranceDelay
            )
            .equatable()
        }
    }

    /// A centred spinner while the saved agents are read. Until then the Overview cannot tell whether there are any, so
    /// the empty state must not show.
    private var loadingState: some View {
        ProgressView()
            .frame(maxWidth: .infinity, minHeight: 360)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Agents Yet", systemImage: "gauge.with.dots.needle.33percent")
        } description: {
            Text("Add an agent to see how much of each usage window you have left.")
        } actions: {
            Button("Add Agent…") {
                router.presentAdd()
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, minHeight: 360)
    }
}
