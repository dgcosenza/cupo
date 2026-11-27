import Foundation

extension AppModel {
    /// Returns every preference to its default, keeping the facts that are not preferences: the agents, the usage history
    /// and sign-ins are untouched, and so are onboarding and the record of the agents and templates already offered, which
    /// prevents the welcome and New Agents sheets from appearing again. The login item is also left as the system has it.
    public func resetPreferences() {
        var defaults = AppSettings()
        defaults.hasCompletedOnboarding = settings.hasCompletedOnboarding
        defaults.offeredProviders = settings.offeredProviders
        defaults.offeredTemplates = settings.offeredTemplates
        defaults.launchAtLogin = settings.launchAtLogin
        settings = defaults
    }
}
