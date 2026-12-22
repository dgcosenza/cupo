import AppKit
import CupoCore

/// The things a user does to an agent, from the sidebar, the Overview, the toolbar and the menu bar. Each action is
/// one call, so the same action behaves the same wherever it is started.
@MainActor
struct AgentActions {
    let model: AppModel
    let router: AppRouter

    /// Refreshes every enabled agent, each under the Refresh debounce. Paused agents are left out here: a user-initiated
    /// refresh of the model reads a paused agent too, so they must not be passed in. Every read takes one of the engine’s
    /// read slots, so fifty agents never mean fifty provider requests or helper processes at once. The returned task
    /// finishes when every read has.
    @discardableResult
    func refreshAll() -> Task<Void, Never> {
        let ids = AgentActions.refreshTargets(in: model.accounts)
        let model = model
        return Task {
            await withTaskGroup(of: Void.self) { group in
                for id in ids {
                    group.addTask { await model.refresh(id: id) }
                }
            }
        }
    }

    /// Whether Refresh All has anything to read: at least one agent is enabled. Paused agents are never read.
    var canRefreshAll: Bool {
        !AgentActions.refreshTargets(in: model.accounts).isEmpty
    }

    /// The agents Refresh All reads: the enabled ones, in list order.
    static func refreshTargets(in accounts: [AgentAccount]) -> [UUID] {
        accounts.filter(\.isEnabled).map(\.id)
    }

    /// Refreshes one agent now.
    func refresh(_ id: UUID) {
        Task { await model.refresh(id: id) }
    }

    /// Copies an agent, placing the copy after the original.
    func duplicate(_ id: UUID) {
        _ = model.duplicateAccount(id: id)
    }

    /// Pauses an enabled agent or resumes a paused one.
    func toggleEnabled(_ id: UUID) {
        guard let account = model.account(id: id) else { return }
        model.setEnabled(!account.isEnabled, id: id)
    }

    /// Opens the agent’s own usage page in the browser, when it has one: the template’s page for an agent made from one.
    func openUsagePage(_ account: AgentAccount) {
        guard let url = AgentIdentity.make(for: account).usagePageURL else { return }
        _ = NSWorkspace.shared.open(url)
    }

    /// Copies a plain-text report about the agent for a bug report. The report never includes a sign-in token, an account
    /// label or a note.
    func copyDiagnostics(_ id: UUID) {
        guard let account = model.account(id: id) else { return }
        let report = AgentDiagnostics.make(
            account: account,
            snapshot: model.snapshots[id],
            now: model.now,
            appVersion: AgentDiagnostics.appVersion
        )
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(report, forType: .string)
    }

    /// Deletes the agents after the user has confirmed it. The selection and the editor move away from a deleted agent.
    func confirmDelete(_ ids: Set<UUID>) {
        model.deleteAccounts(ids: ids)
        router.deletionRequest = nil
        if case .agent(let id) = router.selection, ids.contains(id) {
            router.selection = .overview
        }
        if case .edit(let id)? = router.editor, ids.contains(id) {
            router.editor = nil
        }
        if let update = router.usageUpdate, ids.contains(update.accountID) {
            router.usageUpdate = nil
        }
    }
}
