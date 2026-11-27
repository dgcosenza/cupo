import AppKit

/// Shows or hides the Dock icon by choosing the app’s activation policy, and sets the badge drawn on it.
public enum DockIconService {
    /// Applies the Dock icon setting: a regular app with a Dock icon, or a menu-bar-only accessory app.
    @MainActor
    public static func apply(showDockIcon: Bool) {
        NSApplication.shared.setActivationPolicy(activationPolicy(showDockIcon: showDockIcon))
    }

    /// Sets the text of the Dock icon’s badge, or removes the badge when `text` is `nil`.
    @MainActor
    public static func applyBadge(_ text: String?) {
        NSApplication.shared.dockTile.badgeLabel = text
    }

    /// The activation policy for the setting: `.regular` keeps the Dock icon, `.accessory` removes it.
    static func activationPolicy(showDockIcon: Bool) -> NSApplication.ActivationPolicy {
        showDockIcon ? .regular : .accessory
    }
}
