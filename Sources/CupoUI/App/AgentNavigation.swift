import Foundation
import CupoCore

/// Moves the sidebar selection from one agent to the next or the previous one, wrapping around the ends. From the
/// Overview, moving forward starts at the first agent and moving back at the last.
enum AgentNavigation {
    /// The agent `step` rows away from `selection`, or `nil` when there is no agent to move to.
    static func destination(in accounts: [AgentAccount], from selection: SidebarSelection, step: Int) -> UUID? {
        guard !accounts.isEmpty, step != 0 else { return nil }
        let ids = accounts.map(\.id)
        guard case .agent(let id) = selection, let index = ids.firstIndex(of: id) else {
            return step > 0 ? ids.first : ids.last
        }
        let count = ids.count
        let next = ((index + step) % count + count) % count
        return ids[next]
    }
}
