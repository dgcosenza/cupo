import AppKit
import SwiftUI
import CupoCore

/// The menu items of one agent. The sidebar row and the Overview card show them as a context menu, and the toolbar’s
/// More menu repeats the shared ones, so every surface offers the same action under the same name.
struct AgentMenuItems: View {
    let account: AgentAccount
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    var body: some View {
        let actions = AgentActions(model: model, router: router)
        Button("Refresh") {
            actions.refresh(account.id)
        }
        .disabled(!account.isEnabled)

        Button("Edit…") {
            router.presentEdit(account.id)
        }

        if UsageUpdateRules.offers(to: ProviderCatalog.descriptor(for: account.provider), snapshot: model.snapshot(for: account.id)) {
            Button("Update Usage…") {
                router.presentUsageUpdate(account.id)
            }
        }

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

    /// Duplicate, shared by every surface that offers it.
    @MainActor
    static func duplicate(account: AgentAccount, actions: AgentActions) -> some View {
        Button("Duplicate") {
            actions.duplicate(account.id)
        }
    }

    /// Pause or resume, titled for what it will do.
    @MainActor
    static func toggle(account: AgentAccount, actions: AgentActions) -> some View {
        Button(toggleTitle(isEnabled: account.isEnabled)) {
            actions.toggleEnabled(account.id)
        }
    }

    /// Delete, which always asks first.
    @MainActor
    static func delete(account: AgentAccount, actions: AgentActions) -> some View {
        Button("Delete…", role: .destructive) {
            actions.router.requestDelete([account.id])
        }
    }

    /// "Enable" for a paused agent, otherwise "Disable".
    static func toggleTitle(isEnabled: Bool) -> LocalizedStringKey {
        isEnabled ? "Disable" : "Enable"
    }
}
