import CupoCore

/// What the menu bar item says about itself, decided from the summary so that the wording can be tested. The gauge is
/// described even when the item shows no percentage, so a VoiceOver user hears the same number as a sighted one.
enum MenuBarLabelPresentation {
    /// The spoken description of the item, such as "Cupo, Claude Code, 5-hour window, 78 percent left".
    static func accessibilityLabel(for summary: MenuBarSummary, mode: UsageDisplayMode) -> String {
        guard let used = summary.usedFraction, let account = summary.accountName, let title = summary.windowTitle else {
            return String(localized: "Cupo, no usage data yet")
        }
        let headline = PercentFormatter.headline(
            for: QuotaWindow(id: "menu-bar", kind: .custom, title: title, usedFraction: used),
            mode: mode
        )
        let number = WindowPresentation.spokenNumber(headline.value)
        // The title is a Core string, looked up as the window rows look up theirs, so a translation reaches both.
        let spokenTitle = String(localized: String.LocalizationValue(title))
        return String(localized: "Cupo, \(account), \(spokenTitle), \(number) percent \(headline.caption)")
    }
}
