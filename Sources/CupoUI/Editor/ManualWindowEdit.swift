import Foundation
import CupoCore

/// The length of a hand-entered window: one of four presets, or a custom number of whole hours.
enum WindowLength: CaseIterable, Hashable {
    case fiveHours
    case oneDay
    case sevenDays
    case thirtyDays
    case custom

    /// The presets, in the order the picker lists them.
    static let presets: [WindowLength] = [.fiveHours, .oneDay, .sevenDays, .thirtyDays]

    /// The length in seconds, or `nil` for `custom`, whose length is set in hours instead.
    var periodSeconds: TimeInterval? {
        switch self {
        case .fiveHours: return 18_000
        case .oneDay: return 86_400
        case .sevenDays: return 604_800
        case .thirtyDays: return 2_592_000
        case .custom: return nil
        }
    }

    /// The window kind a preset gives its windows, or `nil` for `custom`.
    var kind: WindowKind? {
        switch self {
        case .fiveHours: return .fiveHour
        case .oneDay: return .daily
        case .sevenDays: return .weekly
        case .thirtyDays: return .monthly
        case .custom: return nil
        }
    }

    /// The title a preset’s window gets until the user names it, or `nil` for `custom`.
    var defaultTitle: String? {
        switch self {
        case .fiveHours: return String(localized: "5-hour window")
        case .oneDay: return String(localized: "Daily")
        case .sevenDays: return String(localized: "Weekly")
        case .thirtyDays: return String(localized: "Monthly")
        case .custom: return nil
        }
    }

    /// The preset whose length is exactly `period`, or `nil` for any other length.
    static func preset(forPeriod period: TimeInterval) -> WindowLength? {
        presets.first { $0.periodSeconds == period }
    }
}

/// The edits the window rows make to a hand-entered window. Each rule is a pure function of the window and the clock.
enum ManualWindowEdit {
    /// The custom lengths the editor accepts, in whole hours: one hour to one year.
    static let customHourRange: ClosedRange<Int> = 1...8_760

    /// A new window: five hours long, first resetting five hours from `now`, with its usage not entered yet. The window
    /// reads "Not entered yet" until the user enters a value, as DESIGN requires; it never starts with a recorded 0 %.
    static func newWindow(now: Date) -> ManualWindow {
        // The five-hour preset; a test keeps this equal to `WindowLength.fiveHours.periodSeconds`.
        let period: TimeInterval = 18_000
        return ManualWindow(
            title: String(localized: "5-hour window"),
            kind: .fiveHour,
            periodSeconds: period,
            anchor: now.addingTimeInterval(period),
            usedPercent: 0,
            usedUpdatedAt: ManualWindow.neverEntered
        )
    }

    /// The window kind of a length: the kind of the preset with exactly that length, otherwise `custom`.
    static func kind(forPeriod period: TimeInterval) -> WindowKind {
        WindowLength.preset(forPeriod: period)?.kind ?? .custom
    }

    /// The whole hours of a length, rounded to the nearest and kept within `customHourRange`.
    static func customHours(forPeriod period: TimeInterval) -> Int {
        let range = customHourRange
        guard period.isFinite else { return range.lowerBound }
        let hours = (period / 3_600).rounded()
        return Int(min(Double(range.upperBound), max(Double(range.lowerBound), hours)))
    }

    /// Sets a custom length of whole hours, kept within `customHourRange`. The kind follows the length, and a title the
    /// editor wrote (or a blank one) follows it to the length’s own title; a title the user typed is kept. A different
    /// length stamps the entered usage with `now`; the same length changes nothing. A window that is no longer monthly
    /// stops following the calendar month, since only a monthly window has that choice.
    static func setCustomHours(_ hours: Int, on window: inout ManualWindow, now: Date) {
        let clamped = min(customHourRange.upperBound, max(customHourRange.lowerBound, hours))
        let period = TimeInterval(clamped) * 3_600
        guard period != window.periodSeconds else { return }
        settleUsage(&window, at: now)
        if ManualWindowTitle.isAutomatic(window.title) {
            window.title = ManualWindowTitle.custom(hours: clamped)
        }
        window.periodSeconds = period
        window.kind = kind(forPeriod: period)
        if window.kind != .monthly {
            window.followsCalendarMonth = false
        }
        stampUsage(at: now, on: &window)
    }

    /// Sets a preset length. The kind follows the length, and a title the editor wrote (or a blank one) follows it to the
    /// preset’s title; a title the user typed is kept. A different length stamps the entered usage with `now`; the same
    /// length changes nothing. A new monthly window resets on the same day each month, so the 30-day preset chooses that;
    /// any other preset resets every period.
    static func applyPreset(_ preset: WindowLength, to window: inout ManualWindow, now: Date) {
        guard let period = preset.periodSeconds, let title = preset.defaultTitle else { return }
        guard period != window.periodSeconds else { return }
        settleUsage(&window, at: now)
        if ManualWindowTitle.isAutomatic(window.title) {
            window.title = title
        }
        window.periodSeconds = period
        window.kind = kind(forPeriod: period)
        window.followsCalendarMonth = preset == .thirtyDays
        stampUsage(at: now, on: &window)
    }

    /// Chooses how a monthly window resets: on the same day each month when `follows` is `true`, or every
    /// `periodSeconds` otherwise. A different choice moves the schedule, so it settles the entered usage first, exactly as
    /// a moved reset does; the same choice changes nothing.
    static func setFollowsCalendarMonth(_ follows: Bool, on window: inout ManualWindow, now: Date) {
        guard follows != window.followsCalendarMonth else { return }
        settleUsage(&window, at: now)
        window.followsCalendarMonth = follows
        stampUsage(at: now, on: &window)
    }

    /// Whether the editor offers the "Resets" choice for `window`: only a monthly window has one.
    static func offersMonthlyChoice(_ window: ManualWindow) -> Bool {
        window.kind == .monthly
    }

    /// Records a new used percentage, rounded to a whole percent and kept within 0 to 100. The value is compared with the
    /// share the editor shows at `now`, so a share that has gone stale is not mistaken for the one on screen: choosing the
    /// shown value changes nothing, and choosing any other stamps the entry with `now`. A window that has never been
    /// entered has no entry to match, so the value chosen for it, zero included, is its first entry. Entering a share
    /// also confirms a suggested schedule: the reset the window shows is then the one the person has accepted.
    static func setUsed(_ percent: Double, on window: inout ManualWindow, now: Date) {
        let value = ManualWindow.normalizedPercent(percent).rounded()
        // A window without a current reading shows zero as "unknown", so an entered zero is written even though it equals that.
        guard window.reading(at: now) != .current || value != usedPercent(of: window, at: now) else { return }
        window.usedPercent = value
        window.usedUpdatedAt = now
        window.scheduleIsPlaceholder = false
    }

    /// The used share the Overview counts at `now`: the entered share while it belongs to the window’s current period, and
    /// zero once that period has passed. The editor shows this value, so what it shows matches the Overview.
    static func usedPercent(of window: ManualWindow, at now: Date) -> Double {
        guard window.usedUpdatedAt >= currentPeriodStart(of: window, at: now) else { return 0 }
        return window.usedPercent
    }

    /// The used share the editor shows as text: `nil` while the window has no reading for the current period, so the
    /// editor shows an em dash rather than a measured zero for usage that was never entered or belongs to an old period.
    static func shownUsedPercent(of window: ManualWindow, at now: Date) -> Double? {
        window.reading(at: now) == .current ? usedPercent(of: window, at: now) : nil
    }

    /// The start of the period that `now` falls in. It comes from the window’s own schedule, so a window that follows the
    /// calendar month starts on its day of each month, as the Overview counts it.
    static func currentPeriodStart(of window: ManualWindow, at now: Date) -> Date {
        window.periodStart(at: now)
    }

    /// The first reset of the window’s schedule after `now`, from `ManualWindow.nextReset(after:)`. The editor and the
    /// Overview read one schedule, so the date the editor shows is the date the window resets.
    static func nextReset(of window: ManualWindow, now: Date) -> Date {
        window.nextReset(after: now)
    }

    /// The reset the picker and the Update Usage sheet show: `nextReset(of:now:)` rounded to its nearest minute, as the cards show
    /// every reset (`ResetInstant`, E4.6). Both surfaces compare a chosen reset with this value, so the rounding alone never
    /// counts as a change of the schedule.
    static func shownReset(of window: ManualWindow, now: Date) -> Date {
        ResetInstant.rounded(nextReset(of: window, now: now))
    }

    /// Makes `date` the anchor, so that the window’s schedule resets at `date`. A reset that is not after `now` cannot be
    /// the next one, so it is moved to just after `now`, which is what the picker can show. A different reset stamps the
    /// entered usage with `now`; the same reset changes nothing else. Choosing a reset confirms the schedule, including
    /// one that the window already had, so a suggested reset is no longer a suggestion once the person has seen it.
    static func setNextReset(_ date: Date, on window: inout ManualWindow, now: Date) {
        let target = max(date, earliestReset(after: now))
        window.scheduleIsPlaceholder = false
        guard target != window.anchor else { return }
        settleUsage(&window, at: now)
        window.anchor = target
        stampUsage(at: now, on: &window)
    }

    /// The earliest reset the editor allows: one second after `now`. A reset at `now` itself would not be the next one.
    static func earliestReset(after now: Date) -> Date {
        now.addingTimeInterval(1)
    }

    /// Drops an entry that belongs to a period which has already passed, before a schedule change is made. Without this
    /// the change would stamp the entry with `now`, and the Overview would count a share the editor had shown as zero.
    private static func settleUsage(_ window: inout ManualWindow, at now: Date) {
        window.usedPercent = usedPercent(of: window, at: now)
    }

    /// Stamps the entered usage with `now` when the schedule changes. The window that is now shown started at or before
    /// `now`, so an entry stamped `now` falls inside it, where the Overview reads usage. An older entry could fall
    /// before a period start that a schedule change moved, and the Overview would then drop the value the editor still
    /// shows. A window that has never been entered has no entry to stamp, so a schedule change must not record one: the
    /// window would otherwise read as entered at zero, a value nobody typed.
    private static func stampUsage(at now: Date, on window: inout ManualWindow) {
        guard window.hasEnteredUsage else { return }
        window.usedUpdatedAt = now
    }

    /// The times the next reset may be set to, so that the picker never shows a reset other than the one chosen.
    ///
    /// For a window with a fixed length the span runs from one second after `now` to one period later: every anchor in it
    /// has its own reset as the next one. For a window that follows the calendar month it runs to the same time next month,
    /// or to the window’s current next reset when that is later, because a short month can put that reset further ahead.
    /// The value the picker shows is always inside the span.
    static func resetRange(of window: ManualWindow, now: Date) -> ClosedRange<Date> {
        let earliest = earliestReset(after: now)
        // The upper bound is rounded like the reset the picker shows. Rounding to the nearest minute never moves an instant
        // above a later one, so every reset the picker shows lies inside the span.
        guard window.followsCalendarMonth else {
            return earliest...ResetInstant.rounded(now.addingTimeInterval(window.periodLength(at: now)))
        }
        let sameTimeNextMonth = utcCalendar.date(byAdding: .month, value: 1, to: now) ?? now
        return earliest...ResetInstant.rounded(max(sameTimeNextMonth, window.nextReset(after: now)))
    }

    /// The Gregorian calendar in UTC, in which a window that follows the calendar month counts its months.
    static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    /// The name shown for a window: the entered title without surrounding white space, or "Window" when none was entered.
    static func displayTitle(_ entered: String) -> String {
        let trimmed = entered.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "Window") : trimmed
    }
}
