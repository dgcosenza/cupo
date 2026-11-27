import SwiftUI
import CupoCore

/// The sidebar: the Overview, then one row per agent in the user’s order, with an Add Agent button at the bottom.
/// Rows can be dragged into a new order.
struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    /// The agents the list shows: all of them, or those that match the search in their name, provider or vendor.
    private var visibleAccounts: [AgentAccount] {
        AgentSearch.filter(model.accounts, query: router.agentSearchText)
    }

    var body: some View {
        @Bindable var router = router
        List(selection: Bindable(router).selection) {
            Label("Overview", systemImage: "square.grid.2x2")
                .tag(SidebarSelection.overview)
                .accessibilityIdentifier(AccessibilityID.overviewRow)

            Section("Agents") {
                ForEach(visibleAccounts) { account in
                    SidebarAgentCell(account: account)
                        .tag(SidebarSelection.agent(account.id))
                        .moveDisabled(!router.agentSearchText.isEmpty)
                        .help(router.agentSearchText.isEmpty
                              ? "Drag to reorder"
                              : "Clear the search to reorder agents")
                        .contextMenu {
                            AgentMenuItems(account: account)
                        }
                }
                .onMove { source, destination in
                    // A filtered list has no meaningful drop positions in the saved order, so dragging waits for the
                    // search to be cleared (the rows are disabled while it is active).
                    guard router.agentSearchText.isEmpty else { return }
                    model.moveAccounts(fromOffsets: source, toOffset: destination)
                }
                if visibleAccounts.isEmpty, !router.agentSearchText.isEmpty {
                    Text("No agents match “\(router.agentSearchText)”.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.sidebar)
        .searchable(text: $router.agentSearchText, placement: .sidebar, prompt: "Search agents")
        .navigationSplitViewColumnWidth(min: 200, ideal: 232, max: 300)
        .safeAreaInset(edge: .bottom) {
            addAgentButton
        }
    }

    /// One agent’s row. It reads the agent’s reading itself, so a change to one reading redraws that row alone and the list
    /// is not reloaded.
    private struct SidebarAgentCell: View {
        let account: AgentAccount
        @Environment(AppModel.self) private var model

        var body: some View {
            AgentSidebarRow(account: account, snapshot: model.snapshot(for: account.id))
                .equatable()
        }
    }

    private var addAgentButton: some View {
        ActivatingButton {
            router.presentAdd()
        } label: { presses in
            Label {
                Text("Add Agent…")
            } icon: {
                Image(systemName: "plus")
                    .cupoSymbolEffect(.add, trigger: presses)
            }
        }
        .buttonStyle(.borderless)
        .help("Add an agent (⌘N)")
        .accessibilityIdentifier(AccessibilityID.addAgent)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
    }
}
