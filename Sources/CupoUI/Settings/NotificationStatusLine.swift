import Foundation

/// The explanation the Notifications tab shows under "Allow notifications", decided apart from the view.
enum NotificationStatusLine {
    /// An action the explanation offers.
    enum Action: Equatable {
        /// Opens the Notifications pane of System Settings, where a refused permission is changed.
        case openSystemSettings
        /// Asks macOS for the permission, which it has not yet asked for.
        case requestPermission
    }

    /// One explanation: its sentence, whether the user must act on it, and the action it offers, if any.
    struct Line: Equatable {
        let text: String
        let needsAttention: Bool
        let action: Action?
    }

    /// The explanation for the current permission, or `nil` when there is nothing to explain. A permission that macOS has
    /// not yet decided, or refused, is explained only while Cupo’s own switch is on: the switch is then on, but no
    /// notification can arrive until the permission is given, and the test button stays unavailable until then.
    static func make(authorization: NotificationAuthorization, isAllowedInCupo: Bool) -> Line? {
        switch authorization {
        case .unavailable:
            return Line(
                text: String(localized: "Notifications are available when Cupo runs as an installed app."),
                needsAttention: false,
                action: nil
            )
        case .denied where isAllowedInCupo:
            return Line(
                text: String(localized: "Notifications for Cupo are turned off in System Settings."),
                needsAttention: true,
                action: .openSystemSettings
            )
        case .notDetermined where isAllowedInCupo:
            return Line(
                text: String(localized: "macOS has not asked for permission to show notifications yet."),
                needsAttention: false,
                action: .requestPermission
            )
        case .denied, .notDetermined, .allowed:
            return nil
        }
    }

    /// Whether "Send Test Notification" is offered. A test is a real delivery, so demo mode never offers one; a live app
    /// offers it only while Cupo’s own switch is on and macOS allows notifications.
    static func offersTestNotification(authorization: NotificationAuthorization, isAllowedInCupo: Bool,
                                       isDemo: Bool) -> Bool {
        isAllowedInCupo && authorization == .allowed && !isDemo
    }
}
