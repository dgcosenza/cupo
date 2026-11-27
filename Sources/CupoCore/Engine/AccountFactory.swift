import Foundation

/// Creates, copies and orders agent accounts.
public enum AccountFactory {
    /// `base` when no existing account has that name, otherwise `base 2`, `base 3`, … (the first free suffix).
    public static func uniqueName(base: String, existing: [AgentAccount]) -> String {
        let taken = Set(existing.map(\.name))
        guard taken.contains(base) else { return base }
        var suffix = 2
        while taken.contains("\(base) \(suffix)") {
            suffix += 1
        }
        return "\(base) \(suffix)"
    }

    /// A new account of `kind`, named after its provider and placed last. An agent whose windows are entered by hand
    /// (`ProviderDescriptor.isManuallyTracked`) starts with a 5-hour and a weekly window whose usage is not entered yet.
    /// Their resets are placeholders (see `defaultManualWindows`).
    public static func makeAccount(kind: ProviderKind, existing: [AgentAccount], now: Date) -> AgentAccount {
        let name = uniqueName(base: ProviderCatalog.descriptor(for: kind).displayName, existing: existing)
        return AgentAccount(
            name: name,
            provider: kind,
            manualWindows: ProviderCatalog.descriptor(for: kind).isManuallyTracked ? defaultManualWindows(now: now) : [],
            createdAt: now,
            sortIndex: nextSortIndex(existing)
        )
    }

    /// A new hand-maintained account for `template` (E4.1), named after the tool and placed last. Its windows start as the
    /// template says, with no usage entered and with placeholder resets (E4.7). A window that follows the calendar month
    /// starts on the first day of the next month in UTC; any other window starts one period from `now`.
    public static func makeAccount(template: AgentTemplate, existing: [AgentAccount], now: Date) -> AgentAccount {
        AgentAccount(
            name: uniqueName(base: template.displayName, existing: existing),
            provider: .manual,
            symbolName: template.fallbackSymbol,
            tintHex: template.tintHex,
            notes: template.planNote,
            settings: [ProviderSettingKey.templateID: template.id],
            manualWindows: template.windows.map { templateWindow($0, now: now) },
            createdAt: now,
            sortIndex: nextSortIndex(existing)
        )
    }

    /// A copy of `account` with a new id, the name "<name> copy" (made unique), new ids for its manual
    /// windows, and the creation time `now`. The caller places the copy; `sortIndex` is only a starting value.
    public static func duplicate(_ account: AgentAccount, existing: [AgentAccount], now: Date) -> AgentAccount {
        var copy = account
        copy.id = UUID()
        copy.name = uniqueName(base: "\(account.name) copy", existing: existing)
        copy.createdAt = now
        copy.manualWindows = account.manualWindows.map { window in
            var fresh = window
            fresh.id = UUID()
            return fresh
        }
        copy.sortIndex = account.sortIndex < Int.max ? account.sortIndex + 1 : Int.max
        return copy
    }

    /// The accounts sorted by `sortIndex`, then by `createdAt`, then by their input order, with `sortIndex`
    /// renumbered to `0..<count`.
    public static func normalized(_ accounts: [AgentAccount]) -> [AgentAccount] {
        let ordered = accounts.enumerated().sorted { lhs, rhs in
            if lhs.element.sortIndex != rhs.element.sortIndex {
                return lhs.element.sortIndex < rhs.element.sortIndex
            }
            if lhs.element.createdAt != rhs.element.createdAt {
                return lhs.element.createdAt < rhs.element.createdAt
            }
            return lhs.offset < rhs.offset
        }
        return ordered.enumerated().map { position, entry in
            var account = entry.element
            account.sortIndex = position
            return account
        }
    }

    /// The `sortIndex` that places a new account after every existing one.
    static func nextSortIndex(_ existing: [AgentAccount]) -> Int {
        guard let highest = existing.map(\.sortIndex).max() else { return 0 }
        return highest < Int.max ? highest + 1 : Int.max
    }

    /// The two windows a new hand-maintained account starts with. Their usage is not entered, so the first reading shows
    /// "Not entered yet" until the user enters it. Their reset is a placeholder until the user sets one (E4.7): the anchor
    /// only gives the length of the period, and nothing shows it as a reset time.
    private static func defaultManualWindows(now: Date) -> [ManualWindow] {
        [StandardWindow.fiveHour, .weekly].map { standard in
            ManualWindow(title: standard.title, kind: standard.kind, periodSeconds: standard.duration,
                         anchor: now.addingTimeInterval(standard.duration), usedPercent: 0,
                         usedUpdatedAt: ManualWindow.neverEntered, scheduleIsPlaceholder: true)
        }
    }

    /// The hand-maintained window of one template window, with its usage not entered yet.
    private static func templateWindow(_ window: TemplateWindow, now: Date) -> ManualWindow {
        ManualWindow(
            title: window.title,
            kind: window.kind,
            periodSeconds: window.periodSeconds,
            anchor: window.followsCalendarMonth ? firstInstantOfNextMonth(after: now) : now,
            usedPercent: 0,
            usedUpdatedAt: ManualWindow.neverEntered,
            followsCalendarMonth: window.followsCalendarMonth,
            scheduleIsPlaceholder: true
        )
    }

    /// The first instant of the month after the one that holds `date`, in UTC. `date` itself when the calendar cannot say.
    private static func firstInstantOfNextMonth(after date: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar.dateInterval(of: .month, for: date)?.end ?? date
    }
}
