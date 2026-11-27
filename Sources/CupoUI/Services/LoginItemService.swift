import Foundation
import ServiceManagement

/// Start-at-login registration of the main app, through `SMAppService`. Every call returns quietly outside an installed
/// app, because there is no login item to manage there.
public enum LoginItemService {
    /// The registration as the system reports it now.
    public static var state: LoginItemState {
        guard AppBundle.isRunningAsApp else { return .notInstalledApp }
        return LoginItemState(status: SMAppService.mainApp.status)
    }

    /// `true` when Cupo starts at login.
    public static var isEnabled: Bool {
        state == .on
    }

    /// Registers Cupo as a login item, or removes the registration. Throws when the system refuses the change.
    public static func setEnabled(_ enabled: Bool) throws {
        guard AppBundle.isRunningAsApp else { return }
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

/// What the Open at Login switch can show, derived from the system’s registration status.
public enum LoginItemState: Equatable, Sendable {
    /// Cupo starts at login.
    case on
    /// Cupo does not start at login.
    case off
    /// Registered, but the user has to allow Cupo in System Settings before it starts.
    case needsApproval
    /// Cupo is not an installed app, so there is no login item.
    case notInstalledApp
    /// The system has no record of the login item.
    case notFound

    /// Maps the system’s status onto the states the switch shows.
    init(status: SMAppService.Status) {
        switch status {
        case .enabled: self = .on
        case .notRegistered: self = .off
        case .requiresApproval: self = .needsApproval
        case .notFound: self = .notFound
        @unknown default: self = .notFound
        }
    }

    /// `true` when the switch can change the registration: not for a copy that cannot register at all.
    public var allowsChange: Bool {
        switch self {
        case .on, .off, .needsApproval: return true
        case .notInstalledApp, .notFound: return false
        }
    }
}
