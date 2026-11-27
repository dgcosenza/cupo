import Foundation
import os
import UserNotifications
import CupoCore

/// The notification log. It records that a delivery failed, never the event, which names the agent and its usage.
private let notificationLog = Logger(subsystem: "net.fnxlabs.cupo", category: "notifications")

/// Delivers usage notifications through the system notification centre and asks macOS for permission to show them.
///
/// Every entry point first checks that Cupo runs as an installed app. Outside one the notification centre raises an
/// exception, so the calls return quietly instead.
@MainActor
public final class NotificationService {
    public static let shared = NotificationService()

    /// Shows banners while Cupo is in front, which is when a test notification is sent from Settings.
    private let presenter = NotificationPresenter()
    private var isDelegateInstalled = false

    private init() {}

    /// Delivers the events with the default settings. The app passes its settings through `deliver(_:settings:)`, so the
    /// wording follows what the user chose.
    public func deliver(_ events: [UsageNotificationEvent]) {
        deliver(events, settings: AppSettings())
    }

    /// Delivers the events of one refresh, one notification each, worded with the display mode and clock format of
    /// `settings`. The request identifier is the event’s id, so a repeated event replaces its earlier notification, and the
    /// thread identifier is the agent’s id.
    public func deliver(_ events: [UsageNotificationEvent], settings: AppSettings) {
        guard AppBundle.isRunningAsApp, !events.isEmpty else { return }
        installDelegate()
        let now = Date()
        for event in events {
            let text = NotificationText.make(for: event, mode: settings.displayMode, now: now, locale: settings.displayLocale)
            add(text, identifier: event.id, threadIdentifier: event.accountID.uuidString)
        }
    }

    /// Asks macOS for permission to show notifications. Returns `false` when the user refuses, when permission was refused
    /// before, or when Cupo is not an installed app.
    public func requestAuthorization() async -> Bool {
        guard AppBundle.isRunningAsApp else { return false }
        installDelegate()
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            notificationLog.error("Notification permission could not be requested.")
            return false
        }
    }

    /// The permission macOS currently gives Cupo.
    public func currentAuthorization() async -> NotificationAuthorization {
        guard AppBundle.isRunningAsApp else { return .unavailable }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return NotificationAuthorization(settings.authorizationStatus)
    }

    /// Sends a sample notification worded with `settings`, so the user can see what Cupo shows with their choices.
    public func sendTest(settings: AppSettings) {
        let token = UUID()
        deliver([NotificationText.sampleEvent(id: "test|\(token.uuidString)", accountID: token, now: Date())],
                settings: settings)
    }

    private func add(_ text: NotificationText.Content, identifier: String, threadIdentifier: String) {
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = .default
        content.threadIdentifier = threadIdentifier
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if error != nil {
                notificationLog.error("A notification could not be delivered.")
            }
        }
    }

    /// Installs the presenter once. The notification centre holds its delegate weakly, so the presenter is kept here.
    private func installDelegate() {
        guard !isDelegateInstalled else { return }
        isDelegateInstalled = true
        UNUserNotificationCenter.current().delegate = presenter
    }
}
