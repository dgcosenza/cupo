import Foundation

/// The tabs of the Settings window, in display order. The raw values are the names `--show settings:<tab>` accepts.
enum SettingsTab: String, CaseIterable, Identifiable, Hashable, Sendable {
    case general
    case menubar
    case notifications
    case privacy
    case about

    var id: String { rawValue }

    /// The label of the tab.
    var title: String {
        switch self {
        case .general: return String(localized: "General")
        case .menubar: return String(localized: "Menu Bar")
        case .notifications: return String(localized: "Notifications")
        case .privacy: return String(localized: "Privacy & Data")
        case .about: return String(localized: "About")
        }
    }

    /// The SF Symbol of the tab.
    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .menubar: return "menubar.rectangle"
        case .notifications: return "bell.badge"
        case .privacy: return "hand.raised"
        case .about: return "info.circle"
        }
    }

    /// The tab a requested name selects, or `nil` when nothing was requested or the name is unknown.
    init?(requested name: String?) {
        guard let name, let tab = SettingsTab(rawValue: name) else { return nil }
        self = tab
    }
}
