import Foundation
import Observation
import CupoCore

/// What the sidebar selects: the Overview or one agent.
public enum SidebarSelection: Hashable, Sendable {
    case overview
    case agent(UUID)
}

/// The mode of the editor sheet. The mode is its own identity, so each mode presents its own sheet.
public enum EditorMode: Identifiable, Hashable, Sendable {
    case add
    case edit(UUID)

    public var id: EditorMode { self }
}

/// The Update Usage sheet of one hand-maintained agent. Its identity is the agent, so each agent presents its own sheet.
public struct UsageUpdateRequest: Identifiable, Hashable, Sendable {
    /// The agent whose usage the sheet enters.
    public let accountID: UUID

    /// The identity of the request: the agent, so each agent presents its own sheet.
    public var id: UUID { accountID }

    /// - Parameter accountID: the agent whose usage the sheet enters.
    public init(accountID: UUID) {
        self.accountID = accountID
    }
}

/// The main window’s navigation: what is selected, which sheet is open and which deletion awaits confirmation.
/// Every control changes navigation through this object, so a menu command, a card and a toolbar button agree.
@MainActor @Observable
public final class AppRouter {
    public var selection: SidebarSelection = .overview
    /// The open editor sheet, or `nil` when none is open.
    public var editor: EditorMode?
    /// The open Update Usage sheet, or `nil` when none is open.
    public var usageUpdate: UsageUpdateRequest?
    /// The agents waiting for the delete confirmation, or `nil` when no deletion is pending.
    public var deletionRequest: Set<UUID>?
    /// `true` while the welcome sheet is open.
    public var isWelcomePresented = false
    /// `true` while the Agents on This Mac sheet of "Scan for Agents…" is open.
    public var isScanPresented = false
    /// The Settings tab that `--show settings:<tab>` asks for; `nil` selects the first tab.
    public var requestedSettingsTab: String?
    /// The storage notice the user dismissed. It is kept here rather than in the Overview, so that it stays hidden while the
    /// user moves between screens.
    public var dismissedStorageMessage: String?
    /// The sidebar’s search text, shared with the menu commands so that Next Agent visits only the visible agents.
    public var agentSearchText = ""

    public init() {}

    /// `true` while the editor, the Update Usage sheet, the welcome sheet or the scan sheet is open. Menu commands that would
    /// change what that sheet shows wait for it to close.
    public var isSheetPresented: Bool {
        editor != nil || usageUpdate != nil || isWelcomePresented || isScanPresented
    }

    /// Selects an agent in the sidebar.
    public func showAgent(_ id: UUID) {
        selection = .agent(id)
    }

    /// Selects the agent `step` rows after the selected one, wrapping around the ends. From the Overview, a positive
    /// `step` selects the first agent and a negative one the last.
    public func selectAdjacentAgent(in accounts: [AgentAccount], step: Int) {
        guard let id = AgentNavigation.destination(in: accounts, from: selection, step: step) else { return }
        selection = .agent(id)
    }

    /// Opens the editor to add an agent.
    public func presentAdd() {
        editor = .add
    }

    /// Opens the Agents on This Mac sheet, which looks for agents that have no account yet.
    public func presentScan() {
        isScanPresented = true
    }

    /// Opens the editor for an existing agent.
    public func presentEdit(_ id: UUID) {
        editor = .edit(id)
    }

    /// Opens the Update Usage sheet for a hand-maintained agent.
    public func presentUsageUpdate(_ id: UUID) {
        usageUpdate = UsageUpdateRequest(accountID: id)
    }

    /// Asks for confirmation before the agents are deleted. An empty request does nothing.
    public func requestDelete(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        deletionRequest = ids
    }

    /// Applies the `--show` route once the saved state has loaded. The Overview is selected unless the route names an
    /// agent. A route that names an agent the user does not have, such as `agent:codex` with no Codex account, leaves
    /// the Overview selected. The welcome sheet opens when onboarding is unfinished or when the route asks for it.
    public func apply(_ route: LaunchOptions.Route, accounts: [AgentAccount], hasCompletedOnboarding: Bool) {
        selection = .overview
        isWelcomePresented = !hasCompletedOnboarding
        switch route {
        case .overview, .menubar, .gallery, .newAgents, .galleryMotion:
            // The New Agents sheet is driven by the model's offer, which the launch wiring fills; the route selects nothing.
            break
        case .scan:
            presentScan()
        case .agent(let kind):
            if let account = accounts.first(where: { $0.provider == kind }) {
                showAgent(account.id)
            }
        case .add:
            presentAdd()
        case .edit(let kind):
            if let account = accounts.first(where: { $0.provider == kind }) {
                presentEdit(account.id)
            }
        case .update(let kind):
            // Only a hand-maintained agent has usage to enter, so the route does nothing for any other kind.
            if UsageUpdateRules.offers(to: ProviderCatalog.descriptor(for: kind)),
               let account = accounts.first(where: { $0.provider == kind }) {
                presentUsageUpdate(account.id)
            }
        case .welcome:
            isWelcomePresented = true
        case .settings(let tab):
            requestedSettingsTab = tab
        }
    }
}
