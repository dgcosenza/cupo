import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// The text report, checked line by line against hand-built readings whose countdowns and ISO times are worked out by hand.
@Suite struct ProbeFormatterTextTests {
    private let now = ProbeTestSupport.now

    private func report(_ entries: [ProbeEntry], showAccount: Bool = false) -> String {
        ProbeFormatter.text(entries, now: now, showAccount: showAccount)
    }

    /// The lines of a report, without the empty line that ends it.
    private func lines(_ text: String) -> [String] {
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" {
            lines.removeLast()
        }
        return lines
    }

    /// The text that the given lines form, with the newline that ends a report.
    private func reportText(_ lines: [String]) -> String {
        lines.joined(separator: "\n") + "\n"
    }

    @Test func noEntriesPrintNothing() {
        #expect(report([]) == "")
    }

    @Test func aSuccessBlockShowsDetectionPlanSourceWindowsAndFacts() {
        let text = report([ProbeTestSupport.entry(.codex, reading: ProbeTestSupport.codexReading())])
        #expect(text == reportText([
            "Codex (codex)",
            "  Detected: yes. Signed in with ChatGPT.",
            "  Plan: Plus",
            "  Source: liveAPI",
            "  Windows:",
            "    5-hour window | used 42% | left 58% | resets 2026-10-11T19:58:00Z (4h 04m)",
            "    Weekly | used 61% | left 39% | resets 2026-10-18T07:53:00Z (6d 15h)",
            "  Facts:",
            "    Credits: Unlimited",
        ]))
    }

    @Test func groupedWindowsNotesAndWindowsWithoutResetEachTakeOneLine() {
        let entry = ProbeTestSupport.entry(.geminiCLI, reading: ProbeTestSupport.groupedReading(),
                                           detection: .found("Signed in with Google."))
        #expect(report([entry]) == reportText([
            "Gemini CLI (geminiCLI)",
            "  Detected: yes. Signed in with Google.",
            "  Plan: Pro",
            "  Source: cliBridge",
            "  Windows:",
            "    [Gemini Models] Gemini 2.5 Flash | used 25% | left 75% | resets 2026-10-12T01:05:00Z (9h 11m)",
            "    [Gemini Models] Gemini 2.5 Pro | used 0% | left 100% | reset unknown | Starts with your next request",
            "    [Other models] 5-hour window | used 100% | left 0% | reset unknown | Not applicable right now",
            "    Bare | used 50% | left 50% | reset unknown",
            "  Facts:",
            "    Usage by product: Grok Build 98% · Grok Tasks 2%",
            "    Billing: Shared with your other Grok products",
        ]))
    }

    @Test func errorBlockShowsDetectionThenCaseNameAndMessage() {
        let entry = ProbeTestSupport.entry(
            .claudeCode,
            error: .needsAuthentication("Claude Code is signed out. Open Claude Code to sign in."),
            detection: .found("Credentials found in the keychain.")
        )
        #expect(report([entry]) == reportText([
            "Claude Code (claudeCode)",
            "  Detected: yes. Credentials found in the keychain.",
            "  Error: needsAuthentication",
            "  Message: Claude Code is signed out. Open Claude Code to sign in.",
        ]))
    }

    @Test func everyErrorCaseHasItsOwnCaseName() {
        let pairs: [(ProviderError, String)] = [
            (.notInstalled("Codex is not signed in on this Mac."), "notInstalled"),
            (.needsAuthentication("Claude Code is signed out."), "needsAuthentication"),
            (.unavailable("This Claude sign-in does not include usage access."), "unavailable"),
            (.rateLimited(retryAfter: nil), "rateLimited"),
            (.network("Claude Code is temporarily unavailable."), "network"),
            (.invalidResponse("Codex sent a response Cupo could not read."), "invalidResponse"),
        ]
        for (error, name) in pairs {
            #expect(ProbeFormatter.errorCaseName(error) == name)
        }
    }

    @Test func everyErrorIsReportedWithItsNameAndItsMessage() {
        for error in ProbeTestSupport.everyError {
            let text = report([ProbeTestSupport.entry(.codex, error: error)])
            let caseName = ProbeFormatter.errorCaseName(error)
            #expect(lines(text).contains("  Error: \(caseName)"))
            #expect(lines(text).contains("  Message: \(error.message)"))
        }
    }

    /// The account label is supplied by a provider. The finished text report masks a credential-shaped value in it, and
    /// does the same for a value that survived in an error sentence.
    @Test func credentialsInAReadingOrAnErrorAreMaskedInTheTextReport() {
        let key = "ya29.aaaaaaaaaaaaaaaaaaaa"
        let reading = ProbeTestSupport.codexReading(label: key)
        let withLabel = report([ProbeTestSupport.entry(.codex, reading: reading)], showAccount: true)
        #expect(!withLabel.contains(key))
        #expect(withLabel.contains("[REDACTED]"))
        let withError = report([ProbeTestSupport.entry(.codex, error: .invalidResponse("Unreadable. \(key)"))])
        #expect(!withError.contains(key))
        #expect(withError.contains("[REDACTED]"))
    }

    @Test func rateLimitedMessagesShowTheWaitOrTheDefaultSentence() {
        let withWait = report([ProbeTestSupport.entry(.codex, error: .rateLimited(retryAfter: 120))])
        #expect(lines(withWait).contains("  Message: The provider asked Cupo to wait 120 seconds before retrying."))
        let withoutWait = report([ProbeTestSupport.entry(.codex, error: .rateLimited(retryAfter: nil))])
        #expect(lines(withoutWait).contains("  Message: The provider asked Cupo to slow down. It will retry shortly."))
    }

    @Test func blocksAreSeparatedByOneBlankLineAndTheReportEndsWithOneNewline() {
        let text = report([
            ProbeTestSupport.entry(.codex, reading: ProbeTestSupport.codexReading()),
            ProbeTestSupport.entry(.claudeCode, error: .network("Claude Code is temporarily unavailable.")),
        ])
        let blocks = text.components(separatedBy: "\n\n")
        #expect(blocks.count == 2)
        #expect(blocks.first?.hasPrefix("Codex (codex)") == true)
        #expect(blocks.last?.hasPrefix("Claude Code (claudeCode)") == true)
        #expect(text.hasSuffix("\n"))
        #expect(!text.hasSuffix("\n\n"))
    }

    @Test func emptyWindowsPlanAndFactsAreStatedRatherThanOmitted() {
        let entry = ProbeTestSupport.entry(.manual, reading: ProbeTestSupport.emptyReading(),
                                           detection: .notFound("Custom agents are added by hand."))
        #expect(report([entry]) == reportText([
            "Custom Agent (manual)",
            "  Detected: no. Custom agents are added by hand.",
            "  Plan: not reported",
            "  Source: manual",
            "  Windows: none",
            "  Facts: none",
        ]))
    }

    @Test func dataDateIsShownOnlyWhenTheReadingHasOne() {
        let cached = report([ProbeTestSupport.entry(.grokBot, reading: ProbeTestSupport.cachedReading())])
        #expect(lines(cached).contains("  Source: localCache"))
        #expect(lines(cached).contains("  Data as of: 2026-10-11T12:53:20Z"))
        #expect(lines(cached).contains("    Weekly | used 30% | left 70% | resets 2026-10-13T23:27:00Z (2d 07h)"))

        let live = report([ProbeTestSupport.entry(.codex, reading: ProbeTestSupport.codexReading())])
        #expect(!lines(live).contains { $0.hasPrefix("  Data as of:") })
    }

    @Test func accountLabelIsPrintedOnlyWhenRequested() {
        let entries = [ProbeTestSupport.entry(.codex, reading: ProbeTestSupport.codexReading())]

        let hidden = report(entries)
        #expect(!hidden.contains("person@example.com"))
        #expect(!lines(hidden).contains { $0.hasPrefix("  Account:") })

        let shown = report(entries, showAccount: true)
        #expect(lines(shown).contains("  Account: person@example.com"))
    }

    @Test func missingAccountLabelIsStatedWhenRequested() {
        let entries = [ProbeTestSupport.entry(.codex, reading: ProbeTestSupport.codexReading(label: nil))]
        #expect(lines(report(entries, showAccount: true)).contains("  Account: not reported"))
    }

    @Test func accountLabelOfAFailedCheckIsStatedWhenRequestedAndNeverInvented() {
        let entry = ProbeTestSupport.entry(.codex, error: .needsAuthentication("Codex is signed out. Run `codex login`."))
        let text = report([entry], showAccount: true)
        #expect(lines(text).contains("  Account: not reported"))
        #expect(!lines(text).contains { $0.hasPrefix("  Plan:") })
    }

    @Test func aRetryAfterThatCannotBeWrittenAsWholeSecondsIsReportedWithoutACount() {
        // The provider sends the wait in the Retry-After header. An infinite or huge wait cannot become a whole
        // number of seconds, so the report uses the sentence for an unspecified wait.
        let entries = [
            ProbeTestSupport.entry(.codex, error: .rateLimited(retryAfter: .infinity)),
            ProbeTestSupport.entry(.codex, error: .rateLimited(retryAfter: 1e300)),
        ]
        let text = report(entries)
        let unspecified = "  Message: The provider asked Cupo to slow down. It will retry shortly."
        #expect(lines(text).filter { $0 == unspecified }.count == 2)
    }

    @Test func aRetryAfterWithinTheHonouredRangeKeepsItsCount() {
        let text = report([ProbeTestSupport.entry(.codex, error: .rateLimited(retryAfter: 3600))])
        #expect(lines(text).contains("  Message: The provider asked Cupo to wait 3600 seconds before retrying."))
    }

    @Test func extremeWindowValuesAreReportedWithoutTrapping() {
        let windows = [
            QuotaWindow(id: "tiny", kind: .custom, title: "Tiny", usedFraction: 5e-324,
                        resetsAt: now.addingTimeInterval(1), duration: 60),
            QuotaWindow(id: "huge", kind: .custom, title: "Huge", usedFraction: .infinity,
                        resetsAt: Date(timeIntervalSinceReferenceDate: 1e300), duration: .greatestFiniteMagnitude),
            QuotaWindow(id: "unknown", kind: .custom, title: "Unknown", usedFraction: .nan,
                        resetsAt: nil, duration: .nan),
        ]
        let entry = ProbeTestSupport.entry(.manual, reading: ProviderReading(windows: windows, source: .manual))
        let text = lines(report([entry]))
        // One second after now, rounded to the minute, is a minute before now: the countdown then reads "now".
        #expect(text.contains("    Tiny | used <1% | left 100% | resets 2026-10-11T15:53:00Z (now)"))
        #expect(text.contains { $0.hasPrefix("    Huge | used 0% | left 100% | resets ") })
        #expect(text.contains("    Unknown | used 0% | left 100% | reset unknown"))
    }

    // MARK: Token figures

    @Test func aWindowWithTokenFiguresShowsThemBeforeItsNote() {
        let window = QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.42,
                                 resetsAt: now.addingTimeInterval(14_700), duration: 18_000,
                                 note: "Starts with your next request",
                                 tokensUsed: 14_200_000, estimatedTokensLeft: 2_500_000)
        let entry = ProbeTestSupport.entry(.codex, reading: ProviderReading(windows: [window], source: .localCache))
        #expect(lines(report([entry])).contains(
            "    5-hour window | used 42% | left 58% | resets 2026-10-11T19:58:00Z (4h 04m) | tokens used 14.2M | ≈ 2.5M tokens left | Starts with your next request"
        ))
    }

    @Test func aWindowWithOnlyATokenCountShowsOnlyThatCount() {
        let window = QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.61,
                                 resetsAt: now.addingTimeInterval(576_000), duration: 604_800, tokensUsed: 950)
        let entry = ProbeTestSupport.entry(.codex, reading: ProviderReading(windows: [window], source: .localCache))
        let text = lines(report([entry]))
        #expect(text.contains("    Weekly | used 61% | left 39% | resets 2026-10-18T07:53:00Z (6d 15h) | tokens used 950"))
        #expect(!text.contains { $0.contains("tokens left") })
    }

    @Test func aWindowWithoutTokenFiguresHasNoTokenText() {
        let entry = ProbeTestSupport.entry(.codex, reading: ProbeTestSupport.codexReading())
        #expect(!report([entry]).contains("token"))
    }

    @Test func largeTokenCountsAreFormattedLikeTheApp() {
        let window = QuotaWindow(id: "daily", kind: .daily, title: "Daily", usedFraction: 0.5,
                                 resetsAt: now.addingTimeInterval(33_120), duration: 86_400,
                                 tokensUsed: 1_390_000_000, estimatedTokensLeft: 286_400_000)
        let entry = ProbeTestSupport.entry(.codex, reading: ProviderReading(windows: [window], source: .localCache))
        #expect(lines(report([entry])).contains { $0.hasSuffix("| tokens used 1.39B | ≈ 286M tokens left") })
    }

    // MARK: Readings without a current figure (P10.4)

    @Test func aMissingWindowShowsItsReadingInPlaceOfThePercentages() {
        let window = QuotaWindow(id: "manual:a", kind: .fiveHour, title: "Team quota", usedFraction: 0,
                                 resetsAt: now.addingTimeInterval(18_000), duration: 18_000,
                                 note: "Not entered yet", reading: .missing)
        let entry = ProbeTestSupport.entry(.manual, reading: ProviderReading(windows: [window], source: .manual),
                                           detection: .notFound("Custom agents are added by hand."))
        let text = report([entry])
        #expect(lines(text).contains("    Team quota | reading missing | resets 2026-10-11T20:53:00Z (4h 59m) | Not entered yet"))
        #expect(!text.contains("used 0%"))
    }

    @Test func anOutdatedWindowShowsItsReadingAndNeverAZeroPercentage() {
        let window = QuotaWindow(id: "manual:b", kind: .weekly, title: "Week", usedFraction: 0,
                                 resetsAt: now.addingTimeInterval(576_000), duration: 604_800,
                                 note: "Not updated since the last reset", reading: .outdated)
        let entry = ProbeTestSupport.entry(.manual, reading: ProviderReading(windows: [window], source: .manual))
        let text = report([entry])
        #expect(lines(text).contains("    Week | reading outdated | resets 2026-10-18T07:53:00Z (6d 15h) | Not updated since the last reset"))
        #expect(!text.contains("used 0%"))
        #expect(!text.contains("left 100%"))
    }

    @Test func anExactTokenRemainderIsMarkedExactAndAnEstimateIsMarkedApproximate() {
        let exact = QuotaWindow(id: "budget_daily", kind: .daily, title: "Daily token budget", usedFraction: 0.86,
                                resetsAt: now.addingTimeInterval(14_700), duration: 86_400,
                                tokensUsed: 4_300_000, estimatedTokensLeft: 700_000, tokensLeftIsExact: true)
        let estimate = QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.42,
                                   resetsAt: now.addingTimeInterval(14_700), duration: 18_000,
                                   tokensUsed: 4_300_000, estimatedTokensLeft: 700_000)
        let entry = ProbeTestSupport.entry(.codex, reading: ProviderReading(windows: [exact, estimate], source: .localCache))
        let text = lines(report([entry]))
        #expect(text.contains(
            "    Daily token budget | used 86% | left 14% | resets 2026-10-11T19:58:00Z (4h 04m) | tokens used 4.3M | 700k tokens left (exact)"
        ))
        #expect(text.contains { $0.hasSuffix("| tokens used 4.3M | ≈ 700k tokens left") })
    }

    // MARK: Reset instants at their nearest minute (E4.6)

    /// The line of one window that resets at `resetsAt`, read at the suite's clock.
    private func windowLine(resetsAt: Date) -> String {
        let window = QuotaWindow(id: "w", kind: .custom, title: "W", usedFraction: 0, resetsAt: resetsAt, duration: 3_600)
        let entry = ProbeTestSupport.entry(.manual, reading: ProviderReading(windows: [window], source: .manual))
        return lines(report([entry])).first { $0.hasPrefix("    W | ") } ?? ""
    }

    @Test func aResetIsShownAtItsNearestMinuteAndTheCountdownRunsToIt() {
        // 15:54:00Z is the minute the offsets below round to. The clock is 15:53:20Z.
        let minute = Date(timeIntervalSince1970: 1_791_734_040)
        let cases: [(offset: TimeInterval, line: String)] = [
            (-0.32, "    W | used 0% | left 100% | resets 2026-10-11T15:54:00Z (40s)"),
            (0.2, "    W | used 0% | left 100% | resets 2026-10-11T15:54:00Z (40s)"),
            (29.9, "    W | used 0% | left 100% | resets 2026-10-11T15:54:00Z (40s)"),
            (30.0, "    W | used 0% | left 100% | resets 2026-10-11T15:55:00Z (1m 40s)"),
        ]
        for (offset, line) in cases {
            #expect(windowLine(resetsAt: minute.addingTimeInterval(offset)) == line, "offset \(offset)")
        }
    }

    @Test func aResetJustBeforeMidnightIsShownOnTheNextDay() {
        // 23:59:45Z on 11 October rounds to midnight; the countdown from 15:53:20Z runs to that midnight.
        let midnight = Date(timeIntervalSince1970: 1_791_763_200)
        #expect(windowLine(resetsAt: midnight.addingTimeInterval(-15))
                == "    W | used 0% | left 100% | resets 2026-10-12T00:00:00Z (8h 06m)")
    }
}
