import Foundation
import CupoCore

/// Connects a model’s usage notifications to the notification service. Demo mode is never connected: its readings are
/// invented, and a notification about them would be a real alert about fake data.
@MainActor
public enum NotificationWiring {
    /// Routes the events of each refresh to the notification service, worded with the model’s current settings. Leaves a
    /// demo model without a handler, so it plans events but delivers none.
    public static func connect(_ model: AppModel) {
        guard !model.isDemo else { return }
        model.notificationHandler = { [weak model] events in
            NotificationService.shared.deliver(events, settings: model?.settings ?? AppSettings())
        }
    }
}
