import UserNotifications

/// Whether Cupo may show notifications, as the Notifications settings describe it.
public enum NotificationAuthorization: Equatable, Sendable {
    /// Cupo is not an installed app, so the notification centre cannot be used.
    case unavailable
    /// macOS has not asked the user yet.
    case notDetermined
    /// Notifications for Cupo are turned off in System Settings.
    case denied
    /// Cupo may show notifications.
    case allowed

    /// Maps the system’s status. A status this build does not know is treated as off, so the user is sent to System Settings.
    init(_ status: UNAuthorizationStatus) {
        switch status {
        case .authorized, .provisional: self = .allowed
        case .notDetermined: self = .notDetermined
        case .denied: self = .denied
        @unknown default: self = .denied
        }
    }
}
