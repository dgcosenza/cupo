import Foundation

/// The fixed demo data: the accounts, the windows each one reports and the plan, facts and reading age of each.
/// Every number is relative to the clock, so countdowns keep moving while the usage stays deterministic.
enum DemoCatalog {
    /// A demo window, described relative to the moment it is read.
    struct WindowSpec: Sendable {
        var id: String
        var kind: WindowKind
        var title: String
        var group: String? = nil
        var duration: TimeInterval
        /// Seconds from the reading until the reset; `nil` when the window has not started yet.
        var resetsIn: TimeInterval? = nil
        var usedFraction: Double
        var isDisabled = false
        var note: String? = nil
        /// The four token counts the window’s requests processed on this Mac, as a token log would count them. The fresh
        /// count is the window’s `tokensUsed`; the breakdown is its `tokenBreakdown` (E4.5).
        var tokens: TokenTally? = nil
        /// The tokens left when they are not the proportional estimate, such as a budget’s remainder.
        var tokensLeft: Int? = nil
        /// `.missing` for a hand-maintained window the user has not entered: its zero is not a reading.
        var reading: ReadingState = .current
        /// `true` for a window that resets on the same day every calendar month: its length is then the month period that holds `now`.
        var followsCalendarMonth = false
        /// `true` when `tokensLeft` is the remainder of a token budget the user set, not an estimate.
        var tokensLeftIsExact = false
    }

    /// One window a hand-maintained demo account has, as the user would have entered it.
    struct ManualSpec: Sendable {
        let id: UUID
        let title: String
        let kind: WindowKind
        let period: TimeInterval
        let resetsIn: TimeInterval
        /// The share used, or `nil` when the user has not entered the usage yet.
        let usedFraction: Double?
        /// `true` for a window that resets on the same day every calendar month.
        var followsCalendarMonth = false
    }

    /// A demo account: its fixed identifier, the agent it tracks and what that agent reports.
    struct Account: Sendable {
        let id: UUID
        let kind: ProviderKind
        /// The name the account shows, or `nil` for the provider’s own display name.
        var name: String? = nil
        /// `false` for a paused agent, which is never refreshed.
        var isEnabled = true
        /// How the agent answers a refresh.
        var behavior: DemoProvider.Behavior = .live
        var planName: String? = nil
        var facts: [UsageFact] = []
        var windows: [WindowSpec] = []
        /// The windows of a hand-maintained agent, as the user entered them. Empty for every other agent.
        var manualSpecs: [ManualSpec] = []
        /// The agent template the account was made from, for a hand-maintained account that has one.
        var templateID: String? = nil

        /// `true` when a refresh of this account yields a reading rather than an error.
        var answersRefresh: Bool {
            switch behavior {
            case .live, .cached: return true
            case .signedOut, .unreachable: return false
            }
        }

        /// `true` when the agent cannot be reached now, though its earlier reading is still on the card.
        var isUnreachable: Bool {
            if case .unreachable = behavior { return true }
            return false
        }
    }

    /// The Gemini app’s windows. The 5-hour window has been entered; the weekly window has not, yet.
    private static let geminiManualSpecs: [ManualSpec] = [
        ManualSpec(id: uuid("CA5E0000-0000-4000-8000-000000000121"), title: StandardWindow.fiveHour.title,
                   kind: .fiveHour, period: StandardWindow.fiveHour.duration, resetsIn: 9_000, usedFraction: 0.23),
        ManualSpec(id: uuid("CA5E0000-0000-4000-8000-000000000122"), title: StandardWindow.weekly.title,
                   kind: .weekly, period: StandardWindow.weekly.duration, resetsIn: 388_800, usedFraction: nil),
    ]

    /// The custom agent’s windows. The usage is entered, so every window has a share used.
    private static let manualWindowSpecs: [ManualSpec] = [
        ManualSpec(id: uuid("CA5E0000-0000-4000-8000-000000000101"), title: StandardWindow.fiveHour.title,
                   kind: .fiveHour, period: StandardWindow.fiveHour.duration, resetsIn: 10_800, usedFraction: 0.35),
        ManualSpec(id: uuid("CA5E0000-0000-4000-8000-000000000102"), title: StandardWindow.weekly.title,
                   kind: .weekly, period: StandardWindow.weekly.duration, resetsIn: 432_000, usedFraction: 0.20),
    ]

    /// The demo accounts in catalogue order. Each built-in agent is followed by the extra demo accounts of its provider,
    /// which cover the long name, the unreachable and the paused states. The custom agent comes last.
    static let accounts: [Account] = [
        claudeCode, claudeCodeWork,
        codex, codexTeam,
        antigravity,
        gemini,
        geminiCLI,
        grokBuild, grokBuildPersonal,
        grokBot,
        openCode,
        cursor,
        custom,
    ]

    /// The demo account that answers for `account`: the one with its identifier or, for an account the user added in
    /// demo mode, the first demo account of its kind.
    static func resolve(_ account: AgentAccount) -> Account {
        accounts.first { $0.id == account.id }
            ?? accounts.first { $0.kind == account.provider }
            ?? Account(id: account.id, kind: account.provider, behavior: .signedOut)
    }

    /// How far behind the clock an account’s reading is. Only a cached or an unreachable agent has an age.
    static func readingAge(_ account: Account) -> TimeInterval {
        switch account.behavior {
        case .live, .signedOut: return 0
        case .cached(let age), .unreachable(let age): return age
        }
    }

    /// The windows of `account` as read at `now`: each reset falls `resetsIn` seconds after `now`.
    static func windows(for account: Account, now: Date) -> [QuotaWindow] {
        account.windows.map { spec in
            QuotaWindow(
                id: spec.id,
                kind: spec.kind,
                title: spec.title,
                group: spec.group,
                usedFraction: spec.usedFraction,
                resetsAt: spec.resetsIn.map { now.addingTimeInterval($0) },
                duration: duration(of: spec, now: now),
                isDisabled: spec.isDisabled,
                note: spec.note,
                tokensUsed: spec.tokens?.fresh,
                estimatedTokensLeft: spec.tokensLeft
                    ?? TokenEstimate.tokensLeft(tokensUsed: spec.tokens?.fresh, usedFraction: spec.usedFraction),
                tokensLeftIsExact: spec.tokensLeftIsExact,
                reading: spec.reading,
                tokenBreakdown: spec.tokens
            )
        }
    }

    /// The length of a window’s period as read at `now`. A window that follows the calendar month has the length of the month
    /// period that holds `now`, as `ManualWindow.periodLength(at:)` gives it; any other window has its spec’s length.
    static func duration(of spec: WindowSpec, now: Date) -> TimeInterval {
        guard spec.followsCalendarMonth, let resetIn = spec.resetsIn else { return spec.duration }
        let schedule = ManualWindow(title: spec.title, kind: spec.kind, periodSeconds: spec.duration,
                                    anchor: now.addingTimeInterval(resetIn), usedUpdatedAt: now,
                                    followsCalendarMonth: true)
        return schedule.periodLength(at: now)
    }

    /// The windows a hand-maintained demo account has as the user would have entered them at `now`, with their next
    /// resets as anchors. Empty for every other account.
    static func manualWindows(for account: Account, now: Date) -> [ManualWindow] {
        account.manualSpecs.map { spec in
            ManualWindow(
                id: spec.id,
                title: spec.title,
                kind: spec.kind,
                periodSeconds: spec.period,
                anchor: now.addingTimeInterval(spec.resetsIn),
                usedPercent: (spec.usedFraction ?? 0) * 100,
                usedUpdatedAt: spec.usedFraction == nil ? ManualWindow.neverEntered : now.addingTimeInterval(-1_200),
                followsCalendarMonth: spec.followsCalendarMonth,
                scheduleIsPlaceholder: spec.usedFraction == nil
            )
        }
    }

    /// The window identifier a hand-maintained window carries, as the provider gives it.
    static func manualWindowID(_ id: UUID) -> String {
        "manual:\(id.uuidString)"
    }

    /// The window a hand-maintained spec reads as. A window the user has not entered is marked as such.
    private static func windowSpec(for spec: ManualSpec) -> WindowSpec {
        // A window nobody has entered has a placeholder reset, which shows no reset time (E4.7).
        WindowSpec(
            id: manualWindowID(spec.id), kind: spec.kind, title: spec.title, duration: spec.period,
            resetsIn: spec.usedFraction == nil ? nil : spec.resetsIn, usedFraction: spec.usedFraction ?? 0,
            note: spec.usedFraction == nil ? WindowNotes.notEntered : nil,
            reading: spec.usedFraction == nil ? .missing : .current,
            followsCalendarMonth: spec.followsCalendarMonth
        )
    }

    // MARK: Built-in agents

    private static let claudeCode = Account(
        id: uuid("CA5E0000-0000-4000-8000-000000000001"), kind: .claudeCode, planName: "Max",
        windows: [
            WindowSpec(id: StandardWindow.fiveHour.id, kind: .fiveHour, title: StandardWindow.fiveHour.title,
                       duration: StandardWindow.fiveHour.duration, resetsIn: 7_800, usedFraction: 0.42,
                       tokens: TokenTally(input: 2_100_000, output: 9_300_000, cacheRead: 268_000_000, cacheWrite: 2_800_000)),
            WindowSpec(id: StandardWindow.weekly.id, kind: .weekly, title: StandardWindow.weekly.title,
                       duration: StandardWindow.weekly.duration, resetsIn: 273_600, usedFraction: 0.61,
                       tokens: TokenTally(input: 9_400_000, output: 31_000_000, cacheRead: 3_090_000_000, cacheWrite: 21_000_000)),
        ]
    )

    private static let codex = Account(
        id: uuid("CA5E0000-0000-4000-8000-000000000002"), kind: .codex, planName: "Plus",
        facts: [UsageFact(label: "Reset credits", value: "2 available")],
        windows: [
            WindowSpec(id: StandardWindow.fiveHour.id, kind: .fiveHour, title: StandardWindow.fiveHour.title,
                       duration: StandardWindow.fiveHour.duration, resetsIn: 5_700, usedFraction: 0.88,
                       tokens: TokenTally(input: 1_100_000, output: 2_400_000, cacheRead: 118_000_000, cacheWrite: 6_300_000)),
            WindowSpec(id: StandardWindow.weekly.id, kind: .weekly, title: StandardWindow.weekly.title,
                       duration: StandardWindow.weekly.duration, resetsIn: 352_800, usedFraction: 0.35,
                       tokens: TokenTally(input: 6_000_000, output: 14_000_000, cacheRead: 1_480_000_000, cacheWrite: 98_000_000)),
        ]
    )

    private static let antigravity = Account(
        id: uuid("CA5E0000-0000-4000-8000-000000000003"), kind: .antigravity, planName: "Pro",
        windows: [
            WindowSpec(id: "gemini-5h", kind: .fiveHour, title: StandardWindow.fiveHour.title, group: "Gemini Models",
                       duration: StandardWindow.fiveHour.duration, usedFraction: 0, note: WindowNotes.notStarted),
            WindowSpec(id: "gemini-weekly", kind: .weekly, title: StandardWindow.weekly.title, group: "Gemini Models",
                       duration: StandardWindow.weekly.duration, resetsIn: 366_000, usedFraction: 0.45),
            WindowSpec(id: "claude-5h", kind: .fiveHour, title: StandardWindow.fiveHour.title, group: "Claude and GPT models",
                       duration: StandardWindow.fiveHour.duration, usedFraction: 0, isDisabled: true),
            WindowSpec(id: "claude-weekly", kind: .weekly, title: StandardWindow.weekly.title, group: "Claude and GPT models",
                       duration: StandardWindow.weekly.duration, resetsIn: 111_600, usedFraction: 1),
        ]
    )

    /// The Gemini app, which is entered by hand: one window has been entered and the other has not.
    private static let gemini = Account(
        id: uuid("CA5E0000-0000-4000-8000-000000000011"), kind: .geminiApp,
        windows: geminiManualSpecs.map(windowSpec(for:)),
        manualSpecs: geminiManualSpecs
    )

    /// Its demo sign-in has expired, so it has no windows.
    private static let geminiCLI = Account(
        id: uuid("CA5E0000-0000-4000-8000-000000000004"), kind: .geminiCLI, behavior: .signedOut, planName: "Pro"
    )

    private static let grokBuild = Account(
        id: uuid("CA5E0000-0000-4000-8000-000000000005"), kind: .grokBuild, planName: "SuperGrok",
        windows: [
            WindowSpec(id: StandardWindow.weekly.id, kind: .weekly, title: StandardWindow.weekly.title,
                       duration: StandardWindow.weekly.duration, resetsIn: 97_200, usedFraction: 1),
        ]
    )

    /// How old the Grok Bot cache reading is: a little over three hours. `AgeFormatter` truncates to whole hours, so a
    /// reading exactly three hours old reads "2h ago" once the display clock is a few seconds behind the reading.
    static let grokBotReadingAge: TimeInterval = 3 * 3600 + 600

    /// Reads the weekly-usage cache of the Grok Bot app, which is a little over three hours old.
    private static let grokBot = Account(
        id: uuid("CA5E0000-0000-4000-8000-000000000006"), kind: .grokBot,
        behavior: .cached(age: grokBotReadingAge), planName: "SuperGrok",
        windows: [
            WindowSpec(id: StandardWindow.weekly.id, kind: .weekly, title: StandardWindow.weekly.title,
                       duration: StandardWindow.weekly.duration, resetsIn: 345_600, usedFraction: 0.47),
        ]
    )

    /// OpenCode sets no windows of its own. Its figures are the requests and budget of its OpenRouter key, the
    /// budget the user set, and what its database recorded.
    private static let openCode = Account(
        id: uuid("CA5E0000-0000-4000-8000-000000000012"), kind: .openCode,
        facts: [
            UsageFact(label: "Last 5 hours", value: "1.25M tokens · $0.42"),
            UsageFact(label: "Today", value: "4.3M tokens · $1.37"),
            UsageFact(label: "This week", value: "286M tokens · $8.72"),
            UsageFact(label: "OpenRouter plan", value: "Free tier"),
        ],
        windows: [
            WindowSpec(id: "openrouter_free_daily", kind: .daily, title: "OpenRouter free requests",
                       duration: 86_400, resetsIn: 25_200, usedFraction: 0.24,
                       note: "38 of 50 requests left today"),
            WindowSpec(id: "budget_daily", kind: .daily, title: "Daily token budget",
                       duration: 86_400, resetsIn: 25_200, usedFraction: 0.86,
                       tokens: TokenTally(input: 1_200_000, output: 2_400_000, cacheRead: 38_000_000, cacheWrite: 700_000), tokensLeft: 700_000, tokensLeftIsExact: true),
        ]
    )

    private static let custom = Account(
        id: uuid("CA5E0000-0000-4000-8000-000000000007"), kind: .manual,
        windows: manualWindowSpecs.map(windowSpec(for:)),
        manualSpecs: manualWindowSpecs
    )

    /// A template agent: Cursor’s included usage, tracked by hand. It resets on the same day every calendar month, and its
    /// usage was entered twenty minutes ago.
    private static let cursor = Account(
        id: uuid("CA5E0000-0000-4000-8000-000000000013"), kind: .manual, name: "Cursor",
        windows: cursorManualSpecs.map(windowSpec(for:)),
        manualSpecs: cursorManualSpecs,
        templateID: "cursor"
    )

    private static let cursorManualSpecs: [ManualSpec] = [
        ManualSpec(id: uuid("CA5E0000-0000-4000-8000-000000000131"), title: "Included usage", kind: .monthly,
                   period: 30 * 86_400, resetsIn: 12 * 86_400, usedFraction: 0.41, followsCalendarMonth: true),
    ]

    // MARK: Extra demo accounts

    /// A long name, to show how titles truncate in the sidebar and on the card.
    private static let claudeCodeWork = Account(
        id: uuid("CA5E0000-0000-4000-8000-000000000008"), kind: .claudeCode,
        name: "Claude Code — Work account for the organization", planName: "Team",
        windows: [
            WindowSpec(id: StandardWindow.fiveHour.id, kind: .fiveHour, title: StandardWindow.fiveHour.title,
                       duration: StandardWindow.fiveHour.duration, resetsIn: 13_200, usedFraction: 0.18),
            WindowSpec(id: StandardWindow.weekly.id, kind: .weekly, title: StandardWindow.weekly.title,
                       duration: StandardWindow.weekly.duration, resetsIn: 300_000, usedFraction: 0.53),
        ]
    )

    /// Its provider fails on every refresh. The card keeps the windows of its reading from three hours ago.
    private static let codexTeam = Account(
        id: uuid("CA5E0000-0000-4000-8000-000000000009"), kind: .codex,
        name: "Codex — Team account", behavior: .unreachable(lastSuccessAge: 3 * 3600), planName: "Team",
        windows: [
            WindowSpec(id: StandardWindow.fiveHour.id, kind: .fiveHour, title: StandardWindow.fiveHour.title,
                       duration: StandardWindow.fiveHour.duration, resetsIn: 5_100, usedFraction: 0.64),
            WindowSpec(id: StandardWindow.weekly.id, kind: .weekly, title: StandardWindow.weekly.title,
                       duration: StandardWindow.weekly.duration, resetsIn: 259_200, usedFraction: 0.41),
        ]
    )

    /// Paused, so it is never refreshed and keeps the windows it had when it was paused.
    private static let grokBuildPersonal = Account(
        id: uuid("CA5E0000-0000-4000-8000-000000000010"), kind: .grokBuild,
        name: "Grok Build — Personal", isEnabled: false, planName: "SuperGrok",
        windows: [
            WindowSpec(id: StandardWindow.weekly.id, kind: .weekly, title: StandardWindow.weekly.title,
                       duration: StandardWindow.weekly.duration, resetsIn: 180_000, usedFraction: 0.27),
        ]
    )

    /// A UUID from its canonical text. The literals in this file are fixed, so an invalid one is a programming error.
    private static func uuid(_ text: String) -> UUID {
        guard let value = UUID(uuidString: text) else {
            preconditionFailure("The demo identifier \(text) is not a UUID.")
        }
        return value
    }
}
