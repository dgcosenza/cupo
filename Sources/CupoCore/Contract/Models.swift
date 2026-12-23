import Foundation

// CONTRACT FILE — shared by every target. Do not change existing public
// signatures; additive changes only, and only when a unit’s brief allows it.

/// The kinds of AI agent Cupo can read usage for.
/// `manual` is a user-defined agent whose windows are maintained by hand.
public enum ProviderKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case claudeCode
    case codex
    case antigravity
    /// The Gemini app (chat). Its 5-hour and weekly limits are entered by hand. Google offers no reading for another app.
    case geminiApp
    case geminiCLI
    case grokBuild
    case grokBot
    /// The OpenCode CLI. It sets no windows of its own; Cupo reports what it recorded locally,
    /// the allowance of the provider key it uses, and any budget the user sets.
    case openCode
    /// GitHub Copilot. Its monthly allowances are read from GitHub with the sign-in of the GitHub CLI (`gh`).
    case gitHubCopilot
    /// Meta Muse Code. 5-hour and weekly subscription limits read from Meta's Muse Code endpoint, the `muse` CLI,
    /// local session logs, or manual tracking when unauthenticated.
    case museCode
    /// OpenRouter API key usage and credit.
    case openRouter
    /// DeepSeek API account balance.
    case deepSeek
    /// Moonshot AI (Kimi platform). Balance is read from its documented API with a key kept in the macOS keychain.
    case moonshot
    /// SiliconFlow. Balance and account status are read from its documented API with a key kept in the macOS keychain.
    case siliconFlow
    /// Synthetic. Subscription quota read from the documented API with a key kept in the macOS keychain.
    case synthetic
    /// DeepInfra. Balance facts read from the documented API with a key kept in the macOS keychain.
    case deepInfra
    /// StepFun. Account balance facts read from the documented API with a key kept in the macOS keychain.
    case stepFun
    /// Resemble AI. Wallet balance facts read from the documented API with a key kept in the macOS keychain.
    case resembleAI
    /// Vercel AI Gateway. Credit facts read from the documented API with a key kept in the macOS keychain.
    case vercelAIGateway
    /// Z.AI GLM Coding Plan. Five-hour token usage read from the documented API with a key kept in the macOS keychain.
    case zai
    /// Hyperbolic. Credit balance read from the documented API with a key kept in the macOS keychain.
    case hyperbolic
    /// xAI prepaid credit. Prepaid balance read from the management API with a key kept in the macOS keychain.
    case xaiPrepaidBalance
    /// Novita AI. Balance facts read from the documented API with a key kept in the macOS keychain.
    case novita
    /// Anthropic Admin API cost report for the current UTC month. Read with an admin key kept in the keychain.
    case anthropicCostReport
    /// Cartesia credit usage for the current UTC month.
    case cartesia
    /// Deepgram project balance.
    case deepgram
    /// DeepL API Free character quota.
    case deeplFree
    /// DeepL API Pro usage.
    case deeplPro
    /// DeepSeek balance read by the schema-1 definition, separate from the handwritten DeepSeek reader.
    case deepseekAccount
    /// ElevenLabs subscription character quota.
    case elevenLabs
    /// Featherless credit balance.
    case featherlessCredits
    /// Linkup credit balance.
    case linkup
    /// Mistral organization monthly spending limit.
    case mistralSpendLimit
    /// Moonshot China platform balance (`api.moonshot.cn`).
    case moonshotCN
    /// Moonshot international platform balance, separate from the handwritten Moonshot reader.
    case moonshotInternational
    /// OpenRouter account credits, read with a management key.
    case openRouterCredits
    /// OpenRouter key spending limit, separate from the handwritten OpenRouter reader.
    case openRouterKey
    /// Poe current balance.
    case poe
    /// Requesty organization balance.
    case requesty
    /// Rev AI account balance.
    case revAI
    /// SiliconFlow balance read by the schema-1 definition, separate from the handwritten SiliconFlow reader.
    case siliconFlowAccount
    /// Tavily plan and key credits.
    case tavily
    /// Venice AI DIEM epoch and USD balance.
    case venice
    /// Zhipu BigModel five-hour token usage.
    case zhipuBigModel
    case manual

    public var id: String { rawValue }
}

/// The semantic type of a usage window. Drives labels, icons and sort order.
public enum WindowKind: String, Codable, CaseIterable, Sendable {
    case fiveHour
    case daily
    case weekly
    case monthly
    case custom

    /// Sort rank: shorter windows first.
    public var sortRank: Int {
        switch self {
        case .fiveHour: return 0
        case .daily: return 1
        case .weekly: return 2
        case .monthly: return 3
        case .custom: return 4
        }
    }

    /// Nominal length in seconds, when the kind implies one.
    public var nominalDuration: TimeInterval? {
        switch self {
        case .fiveHour: return 5 * 3600
        case .daily: return 24 * 3600
        case .weekly: return 7 * 24 * 3600
        case .monthly: return 30 * 24 * 3600
        case .custom: return nil
        }
    }
}

/// What is known about a window’s usage right now.
public enum ReadingState: String, Codable, Hashable, Sendable, CaseIterable {
    /// `usedFraction` is a reading that belongs to the window’s current period.
    case current
    /// No usage has been read or entered for this window yet. `usedFraction` is 0 and means nothing.
    case missing
    /// The last reading belongs to an earlier period: the window has reset since. `usedFraction` is 0 and means nothing.
    case outdated
}

/// One rate-limit window of one agent account: how much of it is used and when it resets.
public struct QuotaWindow: Codable, Hashable, Sendable, Identifiable {
    /// Stable identifier within the account, e.g. `five_hour`, `weekly`, `gemini-5h`.
    public var id: String
    public var kind: WindowKind
    /// Short English title, e.g. "5-hour window", "Weekly". The UI localizes it by key lookup.
    public var title: String
    /// Optional group label for providers with several pools, e.g. "Gemini Models".
    public var group: String?
    /// Fraction of the window already consumed, always clamped to `0...1`.
    public var usedFraction: Double
    /// When the window resets. `nil` when unknown or when the window has not started yet.
    public var resetsAt: Date?
    /// Total window length in seconds, when known.
    public var duration: TimeInterval?
    /// `true` when the provider reports the limit as currently not applicable.
    public var isDisabled: Bool
    /// Tokens newly processed in this window by local sessions on this Mac, when the agent keeps logs Cupo can
    /// count: fresh input, output and cache writes (`TokenTally.fresh`). Context that was only re-read from a
    /// prompt cache is not in this figure — it would dwarf everything else and says little about how much work was
    /// done — but it is in `tokenBreakdown`.
    public var tokensUsed: Int?
    /// The four counts behind `tokensUsed`, cache reads included, for the detail view.
    public var tokenBreakdown: TokenTally?
    /// The tokens left in this window. A proportional estimate (`tokensUsed × remaining ÷ used`) unless
    /// `tokensLeftIsExact` is set. `nil` when there is too little usage to extrapolate from.
    public var estimatedTokensLeft: Int?
    /// `true` when `estimatedTokensLeft` is the remainder of a token budget the user set, not an extrapolation.
    /// The interface then shows the figure without the "≈" sign.
    public var tokensLeftIsExact: Bool
    /// Whether `usedFraction` is a reading of the current period. Everything that ranks, summarizes, forecasts
    /// or notifies must ignore a window whose reading is not `.current`, and the interface shows "—" for it.
    public var reading: ReadingState
    /// Short provider-supplied explanation, e.g. "Starts with your next request".
    public var note: String?

    public init(
        id: String,
        kind: WindowKind,
        title: String,
        group: String? = nil,
        usedFraction: Double,
        resetsAt: Date? = nil,
        duration: TimeInterval? = nil,
        isDisabled: Bool = false,
        note: String? = nil,
        tokensUsed: Int? = nil,
        estimatedTokensLeft: Int? = nil,
        tokensLeftIsExact: Bool = false,
        reading: ReadingState = .current,
        tokenBreakdown: TokenTally? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.group = group
        self.usedFraction = QuotaWindow.clamp(usedFraction)
        self.resetsAt = resetsAt
        self.duration = duration
        self.isDisabled = isDisabled
        self.note = note
        self.tokensUsed = tokensUsed
        self.estimatedTokensLeft = estimatedTokensLeft
        self.tokensLeftIsExact = tokensLeftIsExact
        self.reading = reading
        self.tokenBreakdown = tokenBreakdown
        if reading != .current { self.usedFraction = 0 }
    }

    // Decoding goes through the same clamping as the initializer, so a stored
    // file can never bring an out-of-range value into the app.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(WindowKind.self, forKey: .kind)
        title = try c.decode(String.self, forKey: .title)
        group = try c.decodeIfPresent(String.self, forKey: .group)
        usedFraction = QuotaWindow.clamp(try c.decode(Double.self, forKey: .usedFraction))
        resetsAt = try c.decodeIfPresent(Date.self, forKey: .resetsAt)
        duration = try c.decodeIfPresent(TimeInterval.self, forKey: .duration)
        isDisabled = try c.decodeIfPresent(Bool.self, forKey: .isDisabled) ?? false
        note = try c.decodeIfPresent(String.self, forKey: .note)
        tokensUsed = try c.decodeIfPresent(Int.self, forKey: .tokensUsed)
        estimatedTokensLeft = try c.decodeIfPresent(Int.self, forKey: .estimatedTokensLeft)
        tokensLeftIsExact = try c.decodeIfPresent(Bool.self, forKey: .tokensLeftIsExact) ?? false
        tokenBreakdown = try? c.decodeIfPresent(TokenTally.self, forKey: .tokenBreakdown)
        // A file written before readings had a state, or by a newer version with a state this one does not know,
        // reads as a current reading.
        let storedReading = try c.decodeIfPresent(String.self, forKey: .reading)
        reading = storedReading.flatMap(ReadingState.init(rawValue:)) ?? .current
        if reading != .current { usedFraction = 0 }
    }

    /// `true` when `usedFraction` is a reading of the current period. See `reading`.
    public var hasCurrentReading: Bool { reading == .current }

    /// Fraction of the window still available, `0...1`.
    public var remainingFraction: Double { 1 - usedFraction }

    /// When the current window started, if both the reset time and the length are known and finite.
    public var startsAt: Date? {
        guard let resetsAt, let duration, duration.isFinite, duration > 0 else { return nil }
        return resetsAt.addingTimeInterval(-duration)
    }

    /// `true` when the stored reset time is already in the past at `now`.
    public func hasReset(at now: Date) -> Bool {
        guard let resetsAt else { return false }
        return resetsAt <= now
    }

    /// The window as it should be shown at `now`. Once the reset time has passed, the provider has started a fresh
    /// period since the reading was taken, so nothing is known about the usage: the window is reported with an
    /// outdated reading, no figures and an unknown next reset. A window that had no reading keeps its state and its
    /// note (for example "Not entered yet"); only its reset time, which is over, is dropped.
    public func projected(at now: Date) -> QuotaWindow {
        guard hasReset(at: now) else { return self }
        var copy = self
        copy.usedFraction = 0
        // A daily or weekly duration is a fixed step, so the next reset is that many periods ahead.
        // A calendar month is 28 to 31 days. Adding the length that was read lands on the wrong day,
        // so a monthly window waits for the next reading instead of inventing a date.
        if let duration = copy.duration, duration > 0, duration.isFinite, let oldReset = copy.resetsAt,
           copy.kind == .daily || copy.kind == .weekly {
            let elapsed = now.timeIntervalSince(oldReset)
            let steps = (elapsed / duration).rounded(.down) + 1
            let step = steps * duration
            if elapsed.isFinite, abs(elapsed) <= ManualWindow.maximumScheduleDistance,
               steps.isFinite, abs(steps) < 9.0e15, step.isFinite {
                let next = oldReset.addingTimeInterval(step)
                copy.resetsAt = next.timeIntervalSinceReferenceDate.isFinite && next > now ? next : nil
            } else {
                copy.resetsAt = nil
            }
        } else {
            copy.resetsAt = nil
        }
        copy.tokensUsed = nil
        copy.tokenBreakdown = nil
        copy.estimatedTokensLeft = nil
        copy.tokensLeftIsExact = false
        if reading == .current {
            copy.reading = .outdated
            copy.note = QuotaWindow.resetSinceReadingNote
        }
        return copy
    }

    /// Note attached by `projected(at:)` to a window that reset after its reading.
    public static let resetSinceReadingNote = "Reset since the last reading"

    /// Clamps any number (including NaN and infinities) into `0...1`.
    public static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(1, max(0, value))
    }
}

/// A labelled extra fact shown in an agent’s detail view, e.g. "Reset credits" → "2 available".
public struct UsageFact: Codable, Hashable, Sendable {
    public var label: String
    public var value: String

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }
}

/// A hand-maintained window of a `manual` agent.
///
/// Resets recur every `periodSeconds` starting from `anchor`. The stored usage
/// counts only while `usedUpdatedAt` falls inside the current period.
public struct ManualWindow: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var kind: WindowKind
    /// Window length in seconds; always greater than zero.
    public var periodSeconds: TimeInterval
    /// Any instant at which the window resets (past or future).
    public var anchor: Date
    /// Percentage used, `0...100`, as last entered by the user.
    public var usedPercent: Double
    /// When `usedPercent` was last entered.
    public var usedUpdatedAt: Date
    /// `true` when the window resets on the same day and at the same time every calendar month, as monthly plans
    /// do, instead of every `periodSeconds`. The day and the time are those of `anchor`, read in UTC; in a month
    /// too short for that day the window resets on the month’s last day. `periodSeconds` is then only the nominal
    /// length (30 days) and takes no part in the schedule.
    public var followsCalendarMonth: Bool
    /// `true` while nobody has said when this window resets: `anchor` is then only a placeholder that was filled
    /// in when the window was created. A window with a placeholder schedule has no reset time to show — the
    /// interface must not present one — and it gets a real schedule the first time the user sets the reset time
    /// (in the editor or in Update Usage).
    public var scheduleIsPlaceholder: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        kind: WindowKind,
        periodSeconds: TimeInterval,
        anchor: Date,
        usedPercent: Double = 0,
        usedUpdatedAt: Date = Date(),
        followsCalendarMonth: Bool = false,
        scheduleIsPlaceholder: Bool = false
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.periodSeconds = ManualWindow.normalizedPeriod(periodSeconds)
        self.anchor = anchor
        self.usedPercent = ManualWindow.normalizedPercent(usedPercent)
        self.usedUpdatedAt = usedUpdatedAt
        self.followsCalendarMonth = followsCalendarMonth
        self.scheduleIsPlaceholder = scheduleIsPlaceholder
    }

    // Decoding applies the same limits as the initializer.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        kind = try c.decode(WindowKind.self, forKey: .kind)
        periodSeconds = ManualWindow.normalizedPeriod(try c.decode(TimeInterval.self, forKey: .periodSeconds))
        anchor = try c.decode(Date.self, forKey: .anchor)
        usedPercent = ManualWindow.normalizedPercent(try c.decodeIfPresent(Double.self, forKey: .usedPercent) ?? 0)
        usedUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .usedUpdatedAt) ?? anchor
        followsCalendarMonth = try c.decodeIfPresent(Bool.self, forKey: .followsCalendarMonth) ?? false
        scheduleIsPlaceholder = try c.decodeIfPresent(Bool.self, forKey: .scheduleIsPlaceholder) ?? false
    }

    /// The next reset to show at `now`, or `nil` while the schedule is a placeholder or the anchor
    /// is too far away to describe a quota the user set.
    public func knownNextReset(after now: Date) -> Date? {
        guard !scheduleIsPlaceholder else { return nil }
        let elapsed = now.timeIntervalSince(anchor)
        guard elapsed.isFinite, abs(elapsed) <= Self.maximumScheduleDistance else { return nil }
        let period = Self.normalizedPeriod(periodSeconds)
        let steps = (elapsed / period).rounded(.down) + 1
        guard (steps * period).isFinite else { return nil }
        return nextReset(after: now)
    }

    /// The longest schedule distance Cupo computes. It is far beyond any real quota period, but small enough that adding
    /// it to a date cannot overflow. A corrupt document cannot put a reset outside it.
    public static let maximumScheduleDistance: TimeInterval = 1e15

    /// A period of at least one minute and at most `maximumScheduleDistance`; non-finite values fall back to one minute.
    public static func normalizedPeriod(_ seconds: TimeInterval) -> TimeInterval {
        guard seconds.isFinite else { return 60 }
        return min(maximumScheduleDistance, max(60, seconds))
    }

    /// A percentage within `0...100`; non-finite values count as zero.
    public static func normalizedPercent(_ percent: Double) -> Double {
        guard percent.isFinite else { return 0 }
        return min(100, max(0, percent))
    }

    // MARK: Schedule
    //
    // The one definition of how a hand-maintained window behaves over time. Providers and the
    // editor both use it, so what the editor previews is what the cards show.

    /// `usedUpdatedAt` of a window whose usage the user has not entered yet.
    public static let neverEntered = Date.distantPast

    /// `false` until the user enters a usage value for this window.
    public var hasEnteredUsage: Bool { usedUpdatedAt > ManualWindow.neverEntered }

    /// The first reset strictly after `now`: `anchor + k × periodSeconds` for the smallest such integer `k`,
    /// which is negative when the anchor lies more than one period ahead. A window that follows the calendar
    /// month counts in months instead: `anchor` moved by `k` months.
    public func nextReset(after now: Date) -> Date {
        if let bounds = calendarMonthBounds(at: now) {
            return bounds.next
        }
        let period = ManualWindow.normalizedPeriod(periodSeconds)
        let elapsed = now.timeIntervalSince(anchor)
        // An anchor too far from now cannot describe a useful quota period, and multiplying its distance by a period
        // could overflow. Start a fresh period at now instead.
        guard elapsed.isFinite, abs(elapsed) <= ManualWindow.maximumScheduleDistance else {
            return now.addingTimeInterval(period)
        }
        let k = (elapsed / period).rounded(.down) + 1
        let offset = k * period
        guard offset.isFinite else { return now.addingTimeInterval(period) }
        return anchor.addingTimeInterval(offset)
    }

    /// When the period that contains `now` began.
    public func periodStart(at now: Date) -> Date {
        if let bounds = calendarMonthBounds(at: now) {
            return bounds.start
        }
        return nextReset(after: now).addingTimeInterval(-ManualWindow.normalizedPeriod(periodSeconds))
    }

    /// The length in seconds of the period that contains `now`: `periodSeconds`, or the 28 to 31 days of the
    /// current period of a window that follows the calendar month. Use this, not `periodSeconds`, as a window’s
    /// duration.
    public func periodLength(at now: Date) -> TimeInterval {
        if let bounds = calendarMonthBounds(at: now) {
            return bounds.next.timeIntervalSince(bounds.start)
        }
        return ManualWindow.normalizedPeriod(periodSeconds)
    }

    /// The calendar used for monthly schedules: Gregorian, UTC. Providers reset at a fixed instant, so the
    /// schedule must not move with the user’s time zone or with daylight-saving time.
    private static let monthCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    /// The resets around `now` of a window that follows the calendar month: the last one at or before `now`
    /// and the first one after it. Every reset is computed from `anchor` itself (`anchor` moved by `k` months),
    /// so a day that a short month had to clamp comes back in the next long month.
    /// `nil` when the window does not follow the calendar month, or when its anchor is not a usable date.
    private func calendarMonthBounds(at now: Date) -> (start: Date, next: Date)? {
        guard followsCalendarMonth,
              anchor.timeIntervalSinceReferenceDate.isFinite, now.timeIntervalSinceReferenceDate.isFinite,
              abs(now.timeIntervalSince(anchor)) < 400 * 366 * 86_400 else {
            return nil
        }
        let calendar = ManualWindow.monthCalendar
        guard let estimate = calendar.dateComponents([.month], from: anchor, to: now).month else { return nil }
        // The estimate is exact to within one month in either direction; look at the neighbours.
        for k in (estimate - 1)...(estimate + 2) {
            guard let next = calendar.date(byAdding: .month, value: k, to: anchor), next > now,
                  let start = calendar.date(byAdding: .month, value: k - 1, to: anchor), start <= now else {
                continue
            }
            return (start, next)
        }
        return nil
    }

    /// What is known about this window’s usage at `now`: nothing until a value is entered, the entered value while
    /// it belongs to the current period, and nothing again once a reset has passed since it was entered.
    public func reading(at now: Date) -> ReadingState {
        guard hasEnteredUsage else { return .missing }
        // A window whose anchor is not a real date has no schedule, so no entry can belong to "the current period".
        guard anchor.timeIntervalSinceReferenceDate.isFinite else { return .outdated }
        return usedUpdatedAt >= periodStart(at: now) ? .current : .outdated
    }

    /// The percentage that counts at `now`: the entered value while it belongs to the current period,
    /// and zero once a reset has passed since it was entered (or when nothing was entered).
    /// Zero then means "unknown", not "nothing used": see `reading(at:)`.
    public func currentUsedPercent(at now: Date) -> Double {
        guard reading(at: now) == .current else { return 0 }
        return ManualWindow.normalizedPercent(usedPercent)
    }
}

/// An agent the user tracks. This is the record users add, edit and delete.
public struct AgentAccount: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    /// User-visible name; editable; need not be unique.
    public var name: String
    public var provider: ProviderKind
    /// SF Symbol override. `nil` means "use the provider’s icon".
    public var symbolName: String?
    /// Tint override as `#RRGGBB`. `nil` means "use the provider’s tint".
    public var tintHex: String?
    /// Disabled agents stay in the list but are never refreshed.
    public var isEnabled: Bool
    public var notes: String
    /// Provider-specific overrides, keyed by `ProviderSettingField.key`. Empty means defaults.
    public var settings: [String: String]
    /// Windows of a `manual` agent. Ignored by every other provider.
    public var manualWindows: [ManualWindow]
    public var createdAt: Date
    /// Position in the user’s list; lower comes first.
    public var sortIndex: Int

    public init(
        id: UUID = UUID(),
        name: String,
        provider: ProviderKind,
        symbolName: String? = nil,
        tintHex: String? = nil,
        isEnabled: Bool = true,
        notes: String = "",
        settings: [String: String] = [:],
        manualWindows: [ManualWindow] = [],
        createdAt: Date = Date(),
        sortIndex: Int = 0
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.symbolName = symbolName
        self.tintHex = tintHex
        self.isEnabled = isEnabled
        self.notes = notes
        self.settings = settings
        self.manualWindows = manualWindows
        self.createdAt = createdAt
        self.sortIndex = sortIndex
    }

    /// A trimmed, non-empty override for `key`, or `nil` when the default applies.
    public func setting(_ key: String) -> String? {
        guard let raw = settings[key] else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // Tolerant decoding: fields added in later versions fall back to defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        provider = try c.decode(ProviderKind.self, forKey: .provider)
        symbolName = try c.decodeIfPresent(String.self, forKey: .symbolName)
        tintHex = try c.decodeIfPresent(String.self, forKey: .tintHex)
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        settings = try c.decodeIfPresent([String: String].self, forKey: .settings) ?? [:]
        // One window written by a newer build may use a kind this build does not know. Keep the account and its other
        // windows rather than dropping the whole agent because one window cannot be read.
        let windows = try? c.decodeIfPresent([LossyEntry<ManualWindow>].self, forKey: .manualWindows)
        manualWindows = windows?.compactMap(\.value) ?? []
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
        sortIndex = try c.decodeIfPresent(Int.self, forKey: .sortIndex) ?? 0
    }
}
