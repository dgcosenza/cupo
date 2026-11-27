import Foundation

/// The titles a hand-entered window gets from its length until the user names it. `custom(hours:)` and the presets' default
/// titles are the only titles the editor writes, and `isAutomatic` recognises exactly those, so a title it wrote can follow
/// a new length while a title the user typed is never touched.
enum ManualWindowTitle {
    /// The title of a custom length of `hours` whole hours: "7-hour window", or "2-day window" when the length is a whole
    /// number of days.
    static func custom(hours: Int) -> String {
        if hours % 24 == 0 {
            return String(localized: "\(hours / 24)-day window")
        }
        return String(localized: "\(hours)-hour window")
    }

    /// `true` when `title` is blank, or is a title the editor writes: a preset’s default, or the custom title of an hour
    /// count the editor accepts. Surrounding white space is ignored, as the editor ignores it when it saves.
    static func isAutomatic(_ title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return true
        }
        if WindowLength.presets.contains(where: { $0.defaultTitle == trimmed }) {
            return true
        }
        return customTitles.contains(trimmed)
    }

    /// Every title `custom(hours:)` writes for the hours the editor accepts. Built once, since the check runs on each
    /// change of length.
    private static let customTitles: Set<String> = Set(ManualWindowEdit.customHourRange.map { custom(hours: $0) })
}
