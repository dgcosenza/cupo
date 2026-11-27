import UserNotifications

/// Shows Cupo’s notifications as banners even while Cupo is in front, such as when a test notification is sent from
/// Settings. macOS would otherwise keep them out of sight.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}
