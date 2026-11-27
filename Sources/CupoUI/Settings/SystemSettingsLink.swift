import AppKit

/// Opens the System Settings pane where the user allows Cupo to send notifications.
@MainActor
enum SystemSettingsLink {
    /// The notifications pane of System Settings, by its address.
    static let notificationsPaneURL = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")

    /// The System Settings app itself, opened when the pane’s address is not handled.
    static let systemSettingsAppURL = URL(fileURLWithPath: "/System/Applications/System Settings.app")

    /// Opens the notifications pane, or System Settings when the pane cannot be reached directly.
    static func openNotifications() {
        if let url = notificationsPaneURL, NSWorkspace.shared.open(url) {
            return
        }
        _ = NSWorkspace.shared.open(systemSettingsAppURL)
    }
}
