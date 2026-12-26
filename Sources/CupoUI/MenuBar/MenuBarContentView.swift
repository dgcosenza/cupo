import AppKit
import SwiftUI
import CupoCore

/// The menu bar popover: a header, one block per enabled agent, and a footer. The account list scrolls once it would
/// rise above the popover’s maximum height, and the header and the footer stay where they are.
public struct MenuBarContentView: View {
    /// Fixed epoch so the popover coalesces its 30-second refresh with the window timelines.
    private static let timelineEpoch = Date(timeIntervalSinceReferenceDate: 0)

    public init() {}

    public var body: some View {
        // The popover reads the clock every 30 seconds, so a window whose reset has passed shows as fresh.
        TimelineView(.periodic(from: Self.timelineEpoch, by: 30)) { context in
            MenuBarPopover(now: context.date)
        }
    }
}

/// The popover’s size. The width is fixed; the height is the content’s, up to the maximum.
enum MenuBarPopoverMetrics {
    static let width: CGFloat = 340
    static let maximumHeight: CGFloat = 560

    /// The height the account list takes: its content, or the room that the header and the footer leave beneath the
    /// maximum, whichever is smaller. A list taller than that scrolls.
    static func listHeight(content: CGFloat, header: CGFloat, footer: CGFloat) -> CGFloat {
        min(content, max(0, maximumHeight - header - footer))
    }
}

/// Stacks the header, the account list and the footer. The header and the footer take their own heights, and the list
/// takes its content’s height up to the room the maximum leaves, so only the list ever scrolls.
struct MenuBarPopoverLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let heights = MenuBarPopoverLayout.heights(of: subviews)
        return CGSize(width: MenuBarPopoverMetrics.width, height: heights.header + heights.list + heights.footer)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = MenuBarPopoverLayout.heights(of: subviews)
        var top = bounds.minY
        for (subview, height) in zip(subviews, [heights.header, heights.list, heights.footer]) {
            subview.place(
                at: CGPoint(x: bounds.minX, y: top),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: height)
            )
            top += height
        }
    }

    /// The heights of the three parts, in order. The list is asked for its ideal height, which is its content’s.
    private static func heights(of subviews: Subviews) -> (header: CGFloat, list: CGFloat, footer: CGFloat) {
        let fitting = ProposedViewSize(width: MenuBarPopoverMetrics.width, height: nil)
        let header = subviews[0].sizeThatFits(fitting).height
        let content = subviews[1].sizeThatFits(fitting).height
        let footer = subviews[2].sizeThatFits(fitting).height
        let list = MenuBarPopoverMetrics.listHeight(content: content, header: header, footer: footer)
        return (header, list, footer)
    }
}

/// The popover’s contents at one moment.
private struct MenuBarPopover: View {
    let now: Date
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.openWindow) private var openWindow
    /// Which edges of the account list have rows beyond them, so that only those edges fade.
    @State private var listEdges = MenuBarListEdges.none

    var body: some View {
        MenuBarPopoverLayout {
            header
            accountList
            footer
        }
        .frame(width: MenuBarPopoverMetrics.width)
    }

    /// The title and the two window-level buttons, above a divider.
    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Spacing.xs) {
                Text("Cupo")
                    .font(.headline)
                Spacer(minLength: Theme.Spacing.xs)
                AIRewirePopoverButton()
                ActivatingButton {
                    AgentActions(model: model, router: router).refreshAll()
                } label: { presses in
                    RefreshIndicator(isRefreshing: !model.refreshingAccountIDs.isEmpty, pressCount: presses)
                }
                .buttonStyle(CupoIconButtonStyle())
                .disabled(!MenuBarPopoverPresentation.canRefreshAll(model.accounts))
                .help("Refresh every agent (⌘R)")
                .accessibilityLabel("Refresh All")

                Button {
                    open(.window)
                } label: {
                    // Caption size, as the refresh arrow beside it is: RefreshIndicator sets that size on its own glyph.
                    Image(systemName: "macwindow")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(CupoIconButtonStyle())
                .help("Open the Cupo window")
                .accessibilityLabel("Open Cupo")
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.s)
            Divider()
        }
    }

    /// The enabled agents, or the line that explains why there are none to list.
    @ViewBuilder
    private var accountList: some View {
        let accounts = model.accounts
        if let state = MenuBarPopoverPresentation.emptyState(for: accounts, hasLoaded: model.hasLoaded) {
            emptyState(state)
        } else {
            ScrollView {
                VStack(spacing: Theme.Spacing.xxs) {
                    ForEach(MenuBarPopoverPresentation.listedAccounts(accounts)) { account in
                        MenuBarAccountBlock(account: account, now: now) {
                            open(.agent(account.id))
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.xs)
                .padding(.vertical, Theme.Spacing.xs)
            }
            .onScrollGeometryChange(for: MenuBarListEdges.self) { geometry in
                MenuBarListEdges.make(
                    offset: geometry.contentOffset.y,
                    visibleHeight: geometry.containerSize.height,
                    contentHeight: geometry.contentSize.height
                )
            } action: { _, edges in
                listEdges = edges
            }
            // A row cut by the divider would show half a numeral, so the edge that has rows beyond it fades instead.
            .listEdgeFade(listEdges)
        }
    }

    /// What the list shows when it lists nothing: a note while the agents are read, an invitation to add an agent, or a
    /// note that all are paused.
    private func emptyState(_ state: MenuBarPopoverPresentation.EmptyState) -> some View {
        VStack(spacing: Theme.Spacing.s) {
            switch state {
            case .loading:
                HStack(spacing: Theme.Spacing.xs) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Loading…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            case .noAccounts:
                Image(systemName: "gauge.with.dots.needle.33percent")
                    .font(.title)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("No agents yet")
                    .font(.headline)
                Button("Add Agent…") {
                    open(.add)
                }
                .buttonStyle(.bordered)
            case .allPaused:
                Text("All agents are paused.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.xl)
    }

    /// The soonest reset with its countdown, then the Settings link and Quit, below a divider.
    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                AIRewirePopoverStatusLine()
                nextResetLine
                HStack(spacing: Theme.Spacing.xs) {
                    SettingsLink {
                        Text("Settings…")
                    }
                    Spacer(minLength: Theme.Spacing.xs)
                    Button("Quit Cupo") {
                        NSApp.terminate(nil)
                    }
                    .keyboardShortcut("q", modifiers: .command)
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.s)
        }
    }

    /// The next reset in the footer. Its countdown ticks with the clock, as the Overview’s does. Until the saved agents are
    /// read there is no reset to name, so the line stays empty instead of saying that no window is in use.
    @ViewBuilder
    private var nextResetLine: some View {
        if model.hasLoaded {
            let upcoming = OverviewSummary.make(accounts: model.accounts, snapshots: model.snapshots, now: now).nextReset
            if let upcoming {
                let target = MenuBarPopoverPresentation.countdownTarget(for: upcoming)
                TimelineView(CountdownSchedule(target: target)) { context in
                    Text(verbatim: MenuBarPopoverPresentation.nextResetLine(upcoming, now: context.date))
                        .monospacedDigit()
                }
                // A different reset starts a new countdown from now, rather than continuing the old one’s ticks.
                .id(target)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            } else {
                Text("No window is in use")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Brings the main window forward at `destination`. The app is activated too, since it may have no Dock icon.
    private func open(_ destination: MenuBarDestination) {
        destination.apply(to: router)
        openWindow(id: "main")
        NSApp.activate()
    }
}
