import Foundation

/// The note under Open at Login: why the switch cannot be used, or why a change failed. Decided apart from the view.
enum LoginItemFeedback {
    /// A sentence for the user and whether they must act on it.
    struct Notice: Equatable {
        let text: String
        let needsAttention: Bool
    }

    /// The note for a state, or `nil` when the switch works and nothing needs saying. A failed change is reported in
    /// plain words whatever the state is. Demo mode never changes a login item, so its note says that instead.
    static func notice(for state: LoginItemState, failed: Bool, isDemo: Bool = false) -> Notice? {
        if isDemo {
            return Notice(text: String(localized: "Demo mode leaves login items alone."), needsAttention: false)
        }
        if failed {
            return Notice(
                text: String(localized: "Cupo could not change this setting. Try again, or allow Cupo under Login Items in System Settings."),
                needsAttention: true
            )
        }
        switch state {
        case .on, .off:
            return nil
        case .needsApproval:
            return Notice(
                text: String(localized: "Allow Cupo under Login Items in System Settings to start it at login."),
                needsAttention: true
            )
        case .notInstalledApp:
            return Notice(
                text: String(localized: "Available when Cupo runs as an installed app."),
                needsAttention: false
            )
        case .notFound:
            return Notice(
                text: String(localized: "macOS has no record of Cupo’s login item. Reinstall Cupo to fix it."),
                needsAttention: true
            )
        }
    }
}
