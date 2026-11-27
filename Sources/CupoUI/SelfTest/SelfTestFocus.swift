#if DEBUG
import AppKit

/// The focus a step needs: the app active, with a window that the step uses key. A step judges the app only when that held
/// before it began and still held after it, so that another application taking the focus can never turn into a failure.
@MainActor
struct SelfTestFocus {
    /// How long a step waits for the focus to arrive once it has been asked for.
    static let acquireTimeout: TimeInterval = 3

    /// Brings the app forward, makes the first window that `expects` accepts key, and waits up to `acquireTimeout` seconds
    /// for the focus to hold. Returns `true` when it does.
    func acquire(_ expects: @escaping (NSWindow) -> Bool, driver: SelfTestDriver) async -> Bool {
        driver.makeKeyWindow(where: expects)
        return await driver.waitUntil(SelfTestFocus.acquireTimeout) { holds(expects) }
    }

    /// Whether the app is active and the key window is one that `expects` accepts, at this moment.
    func holds(_ expects: (NSWindow) -> Bool) -> Bool {
        guard NSApp.isActive, let key = NSApp.keyWindow else { return false }
        return expects(key)
    }

    /// The name of what holds the focus while this app does not, for the report. A copy of Cupo has the same name as this
    /// app, so the report says so, and a window of this app that is not the expected one is named as such.
    func holderName() -> String {
        guard let front = NSWorkspace.shared.frontmostApplication else { return "another application" }
        if front.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            return "another window of this app"
        }
        if front.localizedName == "Cupo" {
            return "another copy of Cupo"
        }
        return front.localizedName ?? "another application"
    }
}
#endif
