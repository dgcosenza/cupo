import Foundation

// CONTRACT FILE — shared by every target. Additive changes only.

/// Which number the UI emphasizes for a window.
public enum UsageDisplayMode: String, Codable, CaseIterable, Sendable {
    /// "78% left" — the default; answers "how much do I have left?".
    case remaining
    /// "22% used".
    case used
}

/// The app’s appearance, as chosen in Settings.
public enum AppAppearance: String, Codable, CaseIterable, Sendable {
    /// Follow the Mac’s Light or Dark appearance.
    case system
    case light
    case dark
}

/// What the menu bar item shows next to its gauge icon.
public enum MenuBarStyle: String, Codable, CaseIterable, Sendable {
    case iconOnly
    /// The most constrained window across all enabled agents.
    case mostConstrained
    /// The most constrained window of one chosen agent (`menuBarAccountID`).
    case pinnedAccount
}

/// How clock times ("Today 17:49" / "Today 5:49 PM") are written.
public enum ClockFormat: String, Codable, CaseIterable, Sendable {
    /// Follow the Mac’s Date & Time setting.
    case system
    /// 12-hour clock with AM/PM.
    case twelveHour
    /// 24-hour clock.
    case twentyFourHour

    /// `base` with this clock format applied. Every date shown to the user is formatted with the result.
    public func locale(from base: Locale = .current) -> Locale {
        switch self {
        case .system:
            return base
        case .twelveHour:
            var components = Locale.Components(locale: base)
            components.hourCycle = .oneToTwelve
            return Locale(components: components)
        case .twentyFourHour:
            var components = Locale.Components(locale: base)
            components.hourCycle = .zeroToTwentyThree
            return Locale(components: components)
        }
    }
}

/// User preferences. Decoding tolerates missing keys so older files keep working.
public struct AppSettings: Codable, Sendable, Equatable {
    /// Seconds between automatic refreshes of each agent. One of `allowedRefreshIntervals`.
    public var refreshIntervalSeconds: Int
    public var displayMode: UsageDisplayMode
    /// Light, Dark, or the Mac’s appearance.
    public var appearance: AppAppearance
    /// 12-hour or 24-hour clock for reset times; `.system` follows the Mac.
    public var clockFormat: ClockFormat
    public var menuBarStyle: MenuBarStyle
    public var menuBarAccountID: UUID?
    public var notificationsEnabled: Bool
    /// Percent-used levels (1...100) that trigger a warning notification.
    public var warningThresholds: [Int]
    public var notifyOnReset: Bool
    /// Notify when a window is on pace to run out before it resets (once per window).
    public var notifyOnPace: Bool
    /// Show the most constrained window’s percentage as a badge on the Dock icon.
    public var showDockBadge: Bool
    /// Hide e-mail addresses and other account identities in the UI.
    public var hideAccountLabels: Bool
    public var showDockIcon: Bool
    public var launchAtLogin: Bool
    public var hasCompletedOnboarding: Bool
    /// Raw values of the provider kinds whose detection Cupo has already offered to this user, at the welcome
    /// sheet or later. A kind that is in the catalog but not in this list is new to the user (the app was updated):
    /// Cupo detects it once and offers to add it. Unknown raw values are kept, so a downgrade loses nothing.
    public var offeredProviders: [String]
    /// Identifiers of the agent templates (`AgentTemplateCatalog`) whose detection Cupo has already offered to this
    /// user. Same idea as `offeredProviders`, for the agents that are tracked by hand.
    public var offeredTemplates: [String]

    public static let allowedRefreshIntervals: [Int] = [60, 120, 300, 600, 900, 1800]
    public static let defaultRefreshInterval = 300
    public static let defaultWarningThresholds: [Int] = [80, 95]

    public init() {
        refreshIntervalSeconds = AppSettings.defaultRefreshInterval
        displayMode = .remaining
        appearance = .system
        clockFormat = .system
        menuBarStyle = .mostConstrained
        menuBarAccountID = nil
        notificationsEnabled = true
        warningThresholds = AppSettings.defaultWarningThresholds
        notifyOnReset = true
        notifyOnPace = true
        showDockBadge = false
        hideAccountLabels = true
        showDockIcon = true
        launchAtLogin = false
        hasCompletedOnboarding = false
        offeredProviders = []
        offeredTemplates = []
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        // Each field falls back on its own: a value written by a newer build (a new appearance, for example) must not
        // quarantine every other preference with it.
        refreshIntervalSeconds = (try? c.decodeIfPresent(Int.self, forKey: .refreshIntervalSeconds)) ?? d.refreshIntervalSeconds
        displayMode = (try? c.decodeIfPresent(UsageDisplayMode.self, forKey: .displayMode)) ?? d.displayMode
        appearance = (try? c.decodeIfPresent(AppAppearance.self, forKey: .appearance)) ?? d.appearance
        clockFormat = (try? c.decodeIfPresent(ClockFormat.self, forKey: .clockFormat)) ?? d.clockFormat
        menuBarStyle = (try? c.decodeIfPresent(MenuBarStyle.self, forKey: .menuBarStyle)) ?? d.menuBarStyle
        menuBarAccountID = try? c.decodeIfPresent(UUID.self, forKey: .menuBarAccountID)
        notificationsEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled)) ?? d.notificationsEnabled
        warningThresholds = (try? c.decodeIfPresent([Int].self, forKey: .warningThresholds)) ?? d.warningThresholds
        notifyOnReset = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnReset)) ?? d.notifyOnReset
        notifyOnPace = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnPace)) ?? d.notifyOnPace
        showDockBadge = (try? c.decodeIfPresent(Bool.self, forKey: .showDockBadge)) ?? d.showDockBadge
        hideAccountLabels = (try? c.decodeIfPresent(Bool.self, forKey: .hideAccountLabels)) ?? d.hideAccountLabels
        showDockIcon = (try? c.decodeIfPresent(Bool.self, forKey: .showDockIcon)) ?? d.showDockIcon
        launchAtLogin = (try? c.decodeIfPresent(Bool.self, forKey: .launchAtLogin)) ?? d.launchAtLogin
        hasCompletedOnboarding = (try? c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding)) ?? d.hasCompletedOnboarding
        offeredProviders = (try? c.decodeIfPresent([String].self, forKey: .offeredProviders)) ?? d.offeredProviders
        offeredTemplates = (try? c.decodeIfPresent([String].self, forKey: .offeredTemplates)) ?? d.offeredTemplates
    }

    /// The catalog’s agent templates that have not been offered to this user yet, in catalog order.
    public var templatesNotYetOffered: [AgentTemplate] {
        let offered = Set(offeredTemplates)
        return AgentTemplateCatalog.all.filter { !offered.contains($0.id) }
    }

    /// Records that every agent template of the catalog has been offered. Identifiers already stored are kept.
    public mutating func markAllTemplatesOffered() {
        var merged = offeredTemplates
        for template in AgentTemplateCatalog.all where !merged.contains(template.id) {
            merged.append(template.id)
        }
        offeredTemplates = merged
    }

    /// The catalog’s provider kinds that have not been offered to this user yet, in catalog order, never `manual`.
    public var providersNotYetOffered: [ProviderKind] {
        let offered = Set(offeredProviders)
        return ProviderCatalog.all.map(\.kind).filter { $0 != .manual && !offered.contains($0.rawValue) }
    }

    /// Records that every provider kind of the catalog has been offered. Raw values already stored are kept.
    public mutating func markAllProvidersOffered() {
        var merged = offeredProviders
        for kind in ProviderCatalog.all.map(\.kind) where !merged.contains(kind.rawValue) {
            merged.append(kind.rawValue)
        }
        offeredProviders = merged
    }

    /// The refresh interval actually used: never below one minute, never above thirty.
    public var effectiveRefreshInterval: TimeInterval {
        TimeInterval(min(1800, max(60, refreshIntervalSeconds)))
    }

    /// The locale every user-visible date and time is formatted with: the system locale with
    /// `clockFormat` applied. Pass it as the `locale:` argument of the presentation helpers.
    public var displayLocale: Locale { clockFormat.locale(from: .current) }

    /// `warningThresholds` de-duplicated, limited to 1...100 and sorted ascending.
    public var normalizedThresholds: [Int] {
        Array(Set(warningThresholds.filter { (1...100).contains($0) })).sorted()
    }
}

/// Remembers which notifications were already delivered so none repeats within a period.
public struct NotificationLedger: Codable, Sendable, Equatable {
    /// `UsageNotificationEvent.id` → delivery time.
    public var delivered: [String: Date]

    public init(delivered: [String: Date] = [:]) {
        self.delivered = delivered
    }
}
