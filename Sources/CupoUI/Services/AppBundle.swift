import Foundation

/// Tells whether Cupo runs from an installed app bundle. The notification centre and the login item need one: outside
/// it the notification centre raises an exception, so the services check this before they touch either.
enum AppBundle {
    /// `true` when the running executable lives inside a `.app` bundle.
    static var isRunningAsApp: Bool {
        isAppBundle(Bundle.main.bundleURL)
    }

    /// `true` when `url` names an application bundle, judged by its extension.
    static func isAppBundle(_ url: URL) -> Bool {
        url.pathExtension == "app"
    }
}
