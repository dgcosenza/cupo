import CupoCore

/// One line of status in the popover, with the symbol and the emphasis its status carries.
struct MenuBarStatusLine: Equatable {
    /// The provider’s sentence, shown with `LocalizedStringKey`.
    let text: String
    /// The SF Symbol for the status, or `nil` when none applies.
    let symbol: String?
    /// `true` when the user has to act, so the symbol is drawn in orange rather than secondary.
    let needsAttention: Bool
}

/// What an account’s block shows beneath its name.
enum MenuBarAccountContent: Equatable {
    /// No reading has arrived yet.
    case loading
    /// Nothing to show as windows: one line says why, either the status or that the agent reports no window.
    case message(MenuBarStatusLine)
    /// The windows in the order the cards show them. `staleNote` explains a failed refresh whose windows are kept from an
    /// earlier success, and those windows are then dimmed.
    case windows(groups: [WindowRanking.WindowGroup], staleNote: MenuBarStatusLine?)

    /// The content of an account at the moment its windows were projected to.
    static func make(snapshot: UsageSnapshot?, windows: [QuotaWindow]) -> MenuBarAccountContent {
        guard let snapshot else {
            return .loading
        }
        let note = statusLine(for: snapshot.status)
        if windows.isEmpty {
            return .message(note ?? noWindowsLine)
        }
        return .windows(groups: WindowRanking.grouped(windows), staleNote: note)
    }

    /// The line for a status other than ok, or `nil` for ok. A failure without a sentence still says that it failed.
    private static func statusLine(for status: SnapshotStatus) -> MenuBarStatusLine? {
        guard !status.isOK else {
            return nil
        }
        let message = status.message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return MenuBarStatusLine(
            text: message.isEmpty ? String(localized: "Cupo could not update this agent.") : message,
            symbol: StatusPresentation.symbolName(for: status),
            needsAttention: StatusPresentation.isAttention(status)
        )
    }

    /// Shown for an agent that reported no window while its status is ok.
    private static var noWindowsLine: MenuBarStatusLine {
        MenuBarStatusLine(text: String(localized: "No usage windows reported."), symbol: nil, needsAttention: false)
    }
}
