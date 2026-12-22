import SwiftUI
import CupoCore

/// The detail column: the Overview, or the selected agent’s detail, each with the toolbar that suits it.
struct MainDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.cupoMotion) private var motion

    var body: some View {
        Group {
            switch router.selection {
            case .overview:
                OverviewView()
                    .transition(.opacity)
                    .toolbar {
                        OverviewToolbarContent(actions: actions)
                    }
            case .agent(let id):
                // Each agent is its own view, so switching between agents cross-fades rather than reusing one detail.
                AgentDetailView(accountID: id)
                    .id(id)
                    .transition(.opacity)
                    .navigationTitle(model.account(id: id)?.name ?? "Agent")
                    .toolbar {
                        AgentToolbarContent(account: model.account(id: id), actions: actions, accountID: id)
                    }
            }
        }
        .animation(motion.animation(Motion.appear), value: router.selection)
    }

    private var actions: AgentActions {
        AgentActions(model: model, router: router)
    }
}

/// The primary actions of the Overview: refresh every agent, and add one. The refresh arrow turns while any agent is
/// refreshing and once for each press.
struct OverviewToolbarContent: ToolbarContent {
    let actions: AgentActions

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            AIRewireToolbarButton()

            OverviewRefreshButton(actions: actions)

            ActivatingButton {
                actions.router.presentAdd()
            } label: { presses in
                Label {
                    Text("Add Agent…")
                } icon: {
                    Image(systemName: "plus")
                        .cupoSymbolEffect(.add, trigger: presses)
                }
            }
            .help("Add an agent (⌘N)")
            .accessibilityIdentifier(AccessibilityID.addAgent)
        }
    }
}

/// The primary actions of an agent’s detail: refresh it, edit it, and a menu of the less common actions.
struct AgentToolbarContent: ToolbarContent {
    let account: AgentAccount?
    let actions: AgentActions
    /// The identifier of the agent the detail shows; its refresh state is read by the refresh button itself.
    let accountID: UUID

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            AIRewireToolbarButton()

            AgentRefreshButton(account: account, actions: actions, accountID: accountID)

            ActivatingButton {
                if let account { actions.router.presentEdit(account.id) }
            } label: { presses in
                Label {
                    Text("Edit…")
                } icon: {
                    Image(systemName: "pencil")
                        .cupoSymbolEffect(.edit, trigger: presses)
                }
            }
            .help("Edit this agent (⌘E)")
            .disabled(account == nil)
            .accessibilityIdentifier(AccessibilityID.agentEdit)

            Menu {
                if let account {
                    AgentMenuItems.duplicate(account: account, actions: actions)
                    AgentMenuItems.toggle(account: account, actions: actions)
                    if AgentIdentity.make(for: account).usagePageURL != nil {
                        Button("Open Usage Page") {
                            actions.openUsagePage(account)
                        }
                    }
                    Button("Copy Diagnostics") {
                        actions.copyDiagnostics(account.id)
                    }
                    Divider()
                    AgentMenuItems.delete(account: account, actions: actions)
                }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .help("More actions for this agent")
            .disabled(account == nil)
        }
    }
}

/// The Overview’s refresh button. It reads the refresh state itself, so a refresh that starts or ends redraws this button
/// alone, not the whole detail column.
private struct OverviewRefreshButton: View {
    let actions: AgentActions
    @Environment(AppModel.self) private var model

    var body: some View {
        ActivatingButton {
            actions.refreshAll()
        } label: { presses in
            Label {
                Text("Refresh")
            } icon: {
                Image(systemName: "arrow.clockwise")
                    .cupoSymbolEffect(.refresh, trigger: presses)
                    .cupoSymbolActivity(.refresh, isActive: !model.refreshingAccountIDs.isEmpty)
            }
        }
        .help("Refresh every agent (⌘R)")
        .disabled(!actions.canRefreshAll)
    }
}

/// An agent’s refresh button. It reads the agent’s refresh state itself, for the same reason as `OverviewRefreshButton`.
private struct AgentRefreshButton: View {
    let account: AgentAccount?
    let actions: AgentActions
    let accountID: UUID
    @Environment(AppModel.self) private var model

    var body: some View {
        ActivatingButton {
            if let account { actions.refresh(account.id) }
        } label: { presses in
            Label {
                Text("Refresh")
            } icon: {
                Image(systemName: "arrow.clockwise")
                    .cupoSymbolEffect(.refresh, trigger: presses)
                    .cupoSymbolActivity(.refresh, isActive: model.isRefreshing(accountID))
            }
        }
        .help("Refresh this agent (⇧⌘R)")
        .disabled(account?.isEnabled != true)
        .accessibilityIdentifier(AccessibilityID.agentRefresh)
    }
}
