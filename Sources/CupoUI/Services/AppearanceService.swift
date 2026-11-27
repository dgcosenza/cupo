import AppKit
import CupoCore

/// Applies the appearance chosen in Settings to every window of the app, including the menu bar popover and the Settings
/// window. A choice of System clears the override, so AppKit follows the Mac again.
public enum AppearanceService {
    @MainActor
    public static func apply(_ appearance: AppAppearance) {
        switch appearance {
        case .system:
            NSApplication.shared.appearance = nil
        case .light:
            NSApplication.shared.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
