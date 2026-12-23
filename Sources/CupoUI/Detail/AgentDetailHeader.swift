import SwiftUI
import CupoCore

/// The top of an agent’s detail: its icon, name, plan, where the numbers come from, and the actions that suit the agent: Update
/// Usage for a hand-maintained agent, and the provider’s usage page when it has one. Refresh and Edit are left to the
/// toolbar, so the header does not repeat them. The identity and the buttons sit side by side when the window is wide
/// enough, and stack when it is not.
struct AgentDetailHeader: View {
    let account: AgentAccount
    /// The agent’s vendor and usage page: the template’s for an agent made from one.
    let agentIdentity: AgentIdentity
    /// The provider’s descriptor, which says whether the agent is tracked by hand.
    let descriptor: ProviderDescriptor
    let snapshot: UsageSnapshot?
    let now: Date
    /// The identity line, when the user has chosen to show account labels; otherwise `nil`.
    let accountLabel: String?
    let isRefreshing: Bool
    let onOpenUsagePage: () -> Void
    let onUpdateUsage: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Theme.Spacing.m) {
                identity
                Spacer(minLength: Theme.Spacing.m)
                actions
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                identity
                actions
            }
        }
    }

    private var identity: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.m) {
            ProviderIconView(account: account, size: AgentDetailLayout.iconSize)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                    Text(account.name)
                        .font(.title.bold())
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let plan = snapshot?.planName {
                        PlanBadge(plan)
                    }
                }
                HStack(spacing: Theme.Spacing.xs) {
                    Text(verbatim: AgentSubtitle.make(
                        vendor: agentIdentity.vendor,
                        isEnabled: account.isEnabled,
                        snapshot: snapshot,
                        now: now
                    ))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    RefreshIndicator(isRefreshing: isRefreshing)
                }
                if let accountLabel {
                    Text(verbatim: accountLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
    }

    /// "Update Usage…" for a hand-maintained agent and "Open Usage Page" for a provider that names one; nothing otherwise.
    @ViewBuilder
    private var actions: some View {
        let offersUpdate = UsageUpdateRules.offers(to: descriptor, snapshot: snapshot)
        let offersPage = AgentDetailPresentation.offersUsagePage(agentIdentity)
        if offersUpdate || offersPage {
            HStack(spacing: Theme.Spacing.s) {
                if offersUpdate {
                    ActivatingButton(action: onUpdateUsage) { presses in
                        Label {
                            Text("Update Usage…")
                        } icon: {
                            Image(systemName: "square.and.pencil")
                                .cupoSymbolEffect(.edit, trigger: presses)
                        }
                    }
                    .buttonStyle(.bordered)
                    .fixedSize()
                    .help("Enter the current usage of this agent (⌘U)")
                    .accessibilityIdentifier(AccessibilityID.agentUpdateUsage)
                }
                if offersPage {
                    ActivatingButton(action: onOpenUsagePage) { presses in
                        Label {
                            Text("Open Usage Page")
                        } icon: {
                            Image(systemName: "arrow.up.right.square")
                                .cupoSymbolEffect(.openLink, trigger: presses)
                        }
                    }
                    .buttonStyle(.bordered)
                    .fixedSize()
                }
            }
        }
    }
}
