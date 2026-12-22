import Foundation
import ServiceManagement

/// Start-at-login registration of the main app, through `SMAppService` with an automatic User LaunchAgent fallback
/// (`~/Library/LaunchAgents/net.fnxlabs.cupo.login.plist`) for ad-hoc signed `.app` bundles where macOS reports
/// `SMAppService.Status.notFound`. Every call returns quietly outside an installed app.
public enum LoginItemService {
    /// LaunchAgent label used for the ad-hoc bundle fallback plist.
    public static let launchAgentLabel = "net.fnxlabs.cupo.login"

    /// Default path to the per-user LaunchAgent plist (`~/Library/LaunchAgents/net.fnxlabs.cupo.login.plist`).
    public static var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(launchAgentLabel).plist")
    }

    /// The registration as the system reports it now.
    public static var state: LoginItemState {
        guard AppBundle.isRunningAsApp else { return .notInstalledApp }
        return resolveState(
            isRunningAsApp: true,
            smStatus: SMAppService.mainApp.status,
            launchAgentInstalled: launchAgentInstalled()
        )
    }

    /// `true` when Cupo starts at login.
    public static var isEnabled: Bool {
        state == .on
    }

    /// Pure state resolution combining app-bundle presence, `SMAppService` status, and LaunchAgent fallback presence.
    static func resolveState(
        isRunningAsApp: Bool,
        smStatus: SMAppService.Status,
        launchAgentInstalled: Bool
    ) -> LoginItemState {
        guard isRunningAsApp else { return .notInstalledApp }
        if launchAgentInstalled { return .on }
        if smStatus == .notFound { return .off }
        return LoginItemState(status: smStatus)
    }

    /// `true` when the fallback LaunchAgent plist exists at `url`.
    static func launchAgentInstalled(at url: URL = launchAgentURL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// Atomically writes the XML LaunchAgent plist for `appBundlePath` to `url` with mode `0644`.
    static func writeLaunchAgent(appBundlePath: String, to url: URL = launchAgentURL) throws {
        let fm = FileManager.default
        let directory = url.deletingLastPathComponent()
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "Label": launchAgentLabel,
            "ProgramArguments": ["/usr/bin/open", "-a", appBundlePath],
            "RunAtLoad": true,
            "ProcessType": "Interactive",
            "LimitLoadToSessionType": "Aqua",
        ]
        let data = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: 0
        )

        let tmpURL = directory.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        do {
            try data.write(to: tmpURL, options: .withoutOverwriting)
            try fm.setAttributes([.posixPermissions: NSNumber(value: Int16(0o644))], ofItemAtPath: tmpURL.path)
            if fm.fileExists(atPath: url.path) {
                _ = try fm.replaceItemAt(url, withItemAt: tmpURL)
            } else {
                try fm.moveItem(at: tmpURL, to: url)
            }
            try fm.setAttributes([.posixPermissions: NSNumber(value: Int16(0o644))], ofItemAtPath: url.path)
        } catch {
            try? fm.removeItem(at: tmpURL)
            throw error
        }
    }

    /// Removes the fallback LaunchAgent plist at `url` if present.
    static func removeLaunchAgent(at url: URL = launchAgentURL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        try fm.removeItem(at: url)
    }

    /// Registers Cupo as a login item, or removes the registration. Uses `SMAppService` for Developer-ID signed
    /// bundles and falls back seamlessly to a per-user LaunchAgent plist for ad-hoc signed `.app` bundles.
    public static func setEnabled(_ enabled: Bool) throws {
        guard AppBundle.isRunningAsApp else { return }
        let smStatus = SMAppService.mainApp.status
        if enabled {
            if smStatus != .notFound {
                do {
                    try SMAppService.mainApp.register()
                    try? removeLaunchAgent()
                    return
                } catch {
                    try writeLaunchAgent(appBundlePath: Bundle.main.bundlePath)
                    return
                }
            }
            try writeLaunchAgent(appBundlePath: Bundle.main.bundlePath)
        } else {
            let hadLaunchAgent = launchAgentInstalled()
            if hadLaunchAgent {
                try removeLaunchAgent()
            }
            if smStatus == .enabled || smStatus == .requiresApproval {
                if hadLaunchAgent {
                    try? SMAppService.mainApp.unregister()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } else if !hadLaunchAgent && smStatus != .notFound {
                try SMAppService.mainApp.unregister()
            }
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
