import Foundation

/// The menu commands that change agents or open a sheet. The enablement rule for each one is `CommandAvailability`.
enum AgentCommand: CaseIterable {
    case addAgent
    case refreshSelected
    case edit
    case duplicate
    case toggleEnabled
    case delete
}

/// Decides which menu commands may run. While a sheet is open, every one of these commands is off: each would replace
/// or act beneath the sheet, and replacing the editor’s mode would silently drop the user’s draft. The agent commands
/// also need an agent in the focused window, and refreshing needs one that is tracked.
enum CommandAvailability {
    /// `true` when `command` may run, given the agent the focused window shows and whether a sheet is open.
    static func isEnabled(_ command: AgentCommand, focus: AgentFocus?, isSheetPresented: Bool) -> Bool {
        guard !isSheetPresented else { return false }
        switch command {
        case .addAgent:
            return true
        case .refreshSelected:
            return focus?.isEnabled == true
        case .edit, .duplicate, .toggleEnabled, .delete:
            return focus != nil
        }
    }

    /// `true` when Update Usage may run: an agent that is tracked by hand is in focus, and no sheet is open. Only such an
    /// agent has usage to enter, so the command is off for every other agent and on the Overview.
    static func isUpdateUsageEnabled(focus: AgentFocus?, isSheetPresented: Bool) -> Bool {
        guard !isSheetPresented, let focus else { return false }
        return focus.isManuallyTracked
    }
}
