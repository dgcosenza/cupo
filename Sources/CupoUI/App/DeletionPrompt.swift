import Foundation
import CupoCore

/// The words of the delete confirmation. Kept apart from the view so the title rule can be tested.
enum DeletionPrompt {
    /// "Delete “Codex”?" for one agent, "Delete 2 agents?" for several, and "Delete this agent?" when the agent is gone.
    static func title(for accounts: [AgentAccount]) -> String {
        switch accounts.count {
        case 0:
            return String(localized: "Delete this agent?")
        case 1:
            return String(localized: "Delete “\(accounts[0].name)”?")
        default:
            return String(localized: "Delete \(accounts.count) agents?")
        }
    }
}
