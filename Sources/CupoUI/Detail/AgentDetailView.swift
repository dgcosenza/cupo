import SwiftUI
import CupoCore

/// The detail of one agent: its header, status, usage windows with their history and forecast, facts, a note on where
/// the numbers come from, and the account’s notes. It is a scroll view whose column is centred and at most 880 points wide.
public struct AgentDetailView: View {
    private let accountID: UUID
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL
    /// Fixed epoch so the detail view coalesces its 30-second refresh with the sidebar and overview timelines.
    private static let timelineEpoch = Date(timeIntervalSinceReferenceDate: 0)

    /// - Parameter accountID: the agent to show.
    public init(accountID: UUID) {
        self.accountID = accountID
    }

    public var body: some View {
        ScrollView {
            // The windows are read again every 30 seconds, so a window whose reset has passed shows as fresh.
            TimelineView(.periodic(from: Self.timelineEpoch, by: 30)) { context in
                content(now: context.date)
            }
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        if let account = model.account(id: accountID) {
            detail(for: account, now: now)
        } else {
            ContentUnavailableView("Agent Not Found", systemImage: "questionmark.circle")
                .frame(maxWidth: .infinity, minHeight: AgentDetailLayout.missingHeight)
        }
    }

    private func detail(for account: AgentAccount, now: Date) -> some View {
        let descriptor = ProviderCatalog.descriptor(for: account.provider)
        let identity = AgentIdentity.make(for: account)
        let snapshot = model.snapshot(for: account.id)
        let windows = model.displayWindows(for: account.id, at: now)
        let tintRGB = ProviderIconTint.rgb(override: account.tintHex, fallback: identity.tintHex)
        let readingDate = AgentDetailPresentation.readingDate(snapshot, now: now)
        // A group heading names its agents from a fact of the same label, so that fact is not listed again below.
        let groupNames = WindowRanking.grouped(windows).compactMap(\.name)
        let facts = WindowGroupFamily.remainingFacts(snapshot?.facts ?? [], groupNames: groupNames)
        return VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            AgentDetailHeader(
                account: account,
                agentIdentity: identity,
                descriptor: descriptor,
                snapshot: snapshot,
                now: now,
                accountLabel: AgentDetailPresentation.accountLabel(snapshot, hidden: model.settings.hideAccountLabels),
                isRefreshing: model.isRefreshing(account.id),
                onOpenUsagePage: {
                    if let url = identity.usagePageURL {
                        openURL(url)
                    }
                },
                onUpdateUsage: {
                    router.presentUsageUpdate(account.id)
                }
            )
            if let status = snapshot?.status, !status.isOK {
                StatusBanner(
                    status: status,
                    hint: AgentStatusHint.make(for: status, descriptor: descriptor),
                    onOpenFullDiskAccess: { SystemSettingsLink.openFullDiskAccess() }
                )
            }
            windowsSection(account: account, snapshot: snapshot, windows: windows, tintRGB: tintRGB, now: now,
                           readingDate: readingDate)
            if AgentDetailPresentation.showsFacts(facts) {
                AgentFactsCard(facts: facts)
            }
            AgentDataSourceNote(descriptor: descriptor)
            if AgentDetailPresentation.showsNotes(account.notes) {
                AgentNotesCard(notes: account.notes)
            }
        }
        .frame(maxWidth: AgentDetailLayout.contentWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(AgentDetailLayout.padding)
    }

    /// The loading indicator before the first reading, otherwise the windows of the agent, grouped as the provider groups
    /// them. Windows kept from an earlier success are dimmed beneath a failed refresh.
    @ViewBuilder
    private func windowsSection(account: AgentAccount, snapshot: UsageSnapshot?, windows: [QuotaWindow],
                                tintRGB: HexRGB, now: Date, readingDate: Date) -> some View {
        if AgentCardLayout.showsLoading(hasSnapshot: snapshot != nil, isEnabled: account.isEnabled) {
            loading
        } else if AgentCardLayout.showsPausedNote(hasSnapshot: snapshot != nil, isEnabled: account.isEnabled) {
            PausedAgentNote()
        } else if let snapshot {
            windowGroups(account: account, status: snapshot.status, windows: windows, facts: snapshot.facts,
                         tintRGB: tintRGB, now: now, readingDate: readingDate)
                .opacity(AgentCardLayout.windowsAreStale(status: snapshot.status, windows: windows)
                    ? AgentDetailLayout.staleOpacity : 1)
        }
    }

    @ViewBuilder
    private func windowGroups(account: AgentAccount, status: SnapshotStatus, windows: [QuotaWindow],
                              facts: [UsageFact], tintRGB: HexRGB, now: Date, readingDate: Date) -> some View {
        if windows.isEmpty {
            if AgentDetailPresentation.showsNoWindowsNote(status: status, facts: facts) {
                Text("No usage windows reported.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                ForEach(WindowRanking.grouped(windows)) { group in
                    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                        if let name = group.name {
                            WindowGroupHeading(
                                name: name,
                                facts: facts,
                                titleFont: .headline,
                                membersFont: .callout,
                                usesSecondaryTitle: false
                            )
                        }
                        // A lone window takes the whole column; two or more share it in the adaptive grid.
                        if AgentDetailPresentation.panelsSpanFullWidth(windowCount: windows.count) {
                            ForEach(Array(group.windows.enumerated()), id: \.element.id) { index, window in
                                panel(for: window, account: account, now: now, readingDate: readingDate, tintRGB: tintRGB,
                                      entranceDelay: Motion.stagger(index: index))
                            }
                        } else {
                            LazyVGrid(
                                columns: [
                                    GridItem(.adaptive(minimum: AgentDetailLayout.panelMinimumWidth),
                                             spacing: Theme.gridGutter, alignment: .top),
                                ],
                                alignment: .leading,
                                spacing: Theme.gridGutter
                            ) {
                                ForEach(Array(group.windows.enumerated()), id: \.element.id) { index, window in
                                    panel(for: window, account: account, now: now, readingDate: readingDate, tintRGB: tintRGB,
                                          entranceDelay: Motion.stagger(index: index))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// The panel of one window, drawn with the history the model keeps for it and the user’s display settings.
    private func panel(for window: QuotaWindow, account: AgentAccount, now: Date, readingDate: Date,
                       tintRGB: HexRGB, entranceDelay: TimeInterval?) -> some View {
        WindowDetailPanel(
            window: window,
            history: model.history(for: account.id, windowID: window.id),
            now: now,
            readingAt: readingDate,
            mode: model.settings.displayMode,
            locale: model.settings.displayLocale,
            tintRGB: tintRGB,
            entranceDelay: entranceDelay
        )
    }

    private var loading: some View {
        VStack(spacing: Theme.Spacing.xs) {
            ProgressView()
                .controlSize(.small)
            Text("Loading…")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: AgentDetailLayout.loadingHeight)
    }
}
