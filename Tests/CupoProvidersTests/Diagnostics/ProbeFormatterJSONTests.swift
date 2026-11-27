import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// The JSON report, parsed back with the strict parser the providers use and checked field by field.
@Suite struct ProbeFormatterJSONTests {
    private let now = ProbeTestSupport.now

    private var codexEntry: ProbeEntry {
        ProbeTestSupport.entry(.codex, reading: ProbeTestSupport.codexReading())
    }

    private var claudeErrorEntry: ProbeEntry {
        ProbeTestSupport.entry(
            .claudeCode,
            error: .needsAuthentication("Claude Code is signed out. Open Claude Code to sign in."),
            detection: .found("Credentials found in the keychain.")
        )
    }

    private func parsed(_ entries: [ProbeEntry], showAccount: Bool = false) throws -> JSONValue {
        try JSONValue.parse(ProbeFormatter.json(entries, showAccount: showAccount))
    }

    /// `true` when `value` is an ISO 8601 string for the instant `expected`, to the millisecond.
    private func isInstant(_ value: JSONValue, _ expected: Date) -> Bool {
        guard let text = value.stringValue, let date = FlexibleDateParser.parse(text) else { return false }
        return abs(date.timeIntervalSince(expected)) < 0.001
    }

    /// `true` when `value` is a number within a rounding error of `expected`.
    private func isNumber(_ value: JSONValue, _ expected: Double) -> Bool {
        guard let number = value.doubleValue else { return false }
        return abs(number - expected) < 1e-12
    }

    // MARK: Structure

    @Test func outputIsOneArrayWithOneObjectPerProvider() throws {
        let value = try parsed([codexEntry, claudeErrorEntry])
        #expect(value.arrayValue?.count == 2)
        #expect(value[0]["kind"].stringValue == "codex")
        #expect(value[0]["name"].stringValue == "Codex")
        #expect(value[1]["kind"].stringValue == "claudeCode")
        #expect(value[1]["name"].stringValue == "Claude Code")
    }

    /// The JSON report is filtered as a finished string, so a credential-shaped value in a provider-supplied label or
    /// error sentence is masked without breaking the document.
    @Test func credentialsInAReadingOrAnErrorAreMaskedInTheJSONReport() throws {
        let key = "ya29.aaaaaaaaaaaaaaaaaaaa"
        let reading = ProbeTestSupport.codexReading(label: key)
        let json = ProbeFormatter.json([ProbeTestSupport.entry(.codex, reading: reading)], showAccount: true)
        #expect(!json.contains(key))
        let value = try JSONValue.parse(json)
        #expect(value[0]["accountLabel"].stringValue == "[REDACTED]")

        let errorJSON = ProbeFormatter.json(
            [ProbeTestSupport.entry(.codex, error: .invalidResponse("Unreadable. \(key)"))],
            showAccount: false
        )
        #expect(!errorJSON.contains(key))
        let errorValue = try JSONValue.parse(errorJSON)
        #expect(errorValue[0]["error"]["message"].stringValue == "Unreadable. [REDACTED]")
    }

    @Test func noEntriesIsAnEmptyArray() throws {
        let value = try parsed([])
        #expect(value.arrayValue?.isEmpty == true)
    }

    @Test func everyObjectHasTheSameKeysWhetherOrNotThereIsAReading() throws {
        let value = try parsed([codexEntry, claudeErrorEntry])
        let readingKeys = (value[0].objectValue ?? [:]).keys.sorted()
        let errorKeys = (value[1].objectValue ?? [:]).keys.sorted()
        #expect(readingKeys == errorKeys)
        #expect(readingKeys == ["dataAsOf", "detected", "detection", "error", "facts", "kind", "name",
                                "plan", "source", "windows"])
    }

    // MARK: Detection and reading

    @Test func detectionFieldsAreReported() throws {
        let value = try parsed([codexEntry])
        #expect(value[0]["detected"].boolValue == true)
        #expect(value[0]["detection"].stringValue == "Signed in with ChatGPT.")
    }

    @Test func readingFieldsCarryPlanSourceFactsAndNoError() throws {
        let value = try parsed([codexEntry])
        #expect(value[0]["error"].isNull)
        #expect(value[0]["plan"].stringValue == "Plus")
        #expect(value[0]["source"].stringValue == "liveAPI")
        #expect(value[0]["dataAsOf"].isNull)
        #expect(value[0]["facts"].arrayValue?.count == 1)
        #expect(value[0]["facts"][0]["label"].stringValue == "Credits")
        #expect(value[0]["facts"][0]["value"].stringValue == "Unlimited")
    }

    @Test func windowFieldsAreReportedAsTheReadingHoldsThem() throws {
        let codex = ProbeTestSupport.codexReading()
        let value = try parsed([codexEntry])
        let first = value[0]["windows"][0]
        #expect(first["id"].stringValue == "five_hour")
        #expect(first["kind"].stringValue == "fiveHour")
        #expect(first["title"].stringValue == "5-hour window")
        #expect(first["group"].isNull)
        #expect(isNumber(first["usedFraction"], codex.windows[0].usedFraction))
        #expect(isNumber(first["remainingFraction"], codex.windows[0].remainingFraction))
        #expect(isInstant(first["resetsAt"], now.addingTimeInterval(14_700)))
        #expect(first["duration"].doubleValue == 18_000)
        #expect(first["isDisabled"].boolValue == false)
        #expect(first["note"].isNull)

        let weekly = value[0]["windows"][1]
        #expect(weekly["kind"].stringValue == "weekly")
        #expect(isInstant(weekly["resetsAt"], now.addingTimeInterval(576_000)))
        #expect(weekly["duration"].doubleValue == 604_800)
    }

    @Test func groupNoteDisabledFlagAndMissingResetAreReportedPerWindow() throws {
        let entry = ProbeTestSupport.entry(.geminiCLI, reading: ProbeTestSupport.groupedReading(),
                                           detection: .found("Signed in with Google."))
        let value = try parsed([entry])
        let windows = value[0]["windows"]
        #expect(windows[0]["group"].stringValue == "Gemini Models")
        #expect(isInstant(windows[0]["resetsAt"], now.addingTimeInterval(33_120)))
        #expect(windows[1]["note"].stringValue == "Starts with your next request")
        #expect(windows[1]["resetsAt"].isNull)
        #expect(windows[2]["isDisabled"].boolValue == true)
        #expect(windows[2]["note"].stringValue == "Not applicable right now")
        #expect(windows[3]["group"].isNull)
        #expect(windows[3]["note"].isNull)
        #expect(windows[3]["resetsAt"].isNull)
        #expect(windows[3]["duration"].isNull)
    }

    @Test func dataDateIsReportedWhenTheReadingHasOne() throws {
        let entry = ProbeTestSupport.entry(.grokBot, reading: ProbeTestSupport.cachedReading())
        let value = try parsed([entry])
        #expect(isInstant(value[0]["dataAsOf"], now.addingTimeInterval(-10_800)))
        #expect(value[0]["source"].stringValue == "localCache")
        #expect(value[0]["plan"].isNull)
    }

    // MARK: Errors

    @Test func errorEntryCarriesCaseAndMessageAndAnEmptyReading() throws {
        let value = try parsed([claudeErrorEntry])
        #expect(value[0]["detected"].boolValue == true)
        #expect(value[0]["error"]["case"].stringValue == "needsAuthentication")
        #expect(value[0]["error"]["message"].stringValue == "Claude Code is signed out. Open Claude Code to sign in.")
        #expect(value[0]["plan"].isNull)
        #expect(value[0]["source"].isNull)
        #expect(value[0]["dataAsOf"].isNull)
        #expect(value[0]["windows"].arrayValue?.isEmpty == true)
        #expect(value[0]["facts"].arrayValue?.isEmpty == true)
    }

    @Test func everyErrorCaseIsNamedInTheReport() throws {
        let entries = ProbeTestSupport.everyError.map { ProbeTestSupport.entry(.codex, error: $0) }
        let value = try parsed(entries)
        let names = (0..<entries.count).map { value[$0]["error"]["case"].stringValue }
        #expect(names == ["notInstalled", "needsAuthentication", "unavailable", "rateLimited",
                          "rateLimited", "network", "invalidResponse"])
        #expect(value[3]["error"]["message"].stringValue
                == "The provider asked Cupo to wait 120 seconds before retrying.")
        #expect(value[4]["error"]["message"].stringValue
                == "The provider asked Cupo to slow down. It will retry shortly.")
    }

    // MARK: Account label

    @Test func accountLabelIsPresentOnlyWhenRequested() throws {
        let hidden = try parsed([codexEntry]).arrayValue?.first?.objectValue ?? [:]
        #expect(!hidden.keys.contains("accountLabel"))

        let shown = try parsed([codexEntry], showAccount: true)
        #expect(shown[0]["accountLabel"].stringValue == "person@example.com")
    }

    @Test func accountLabelIsNullWhenRequestedButNotReported() throws {
        let entry = ProbeTestSupport.entry(.codex, reading: ProbeTestSupport.codexReading(label: nil))
        let value = try parsed([entry], showAccount: true)
        #expect((value[0].objectValue ?? [:]).keys.contains("accountLabel"))
        #expect(value[0]["accountLabel"].isNull)
    }

    @Test func accountLabelIsNullForAFailedCheckWhenRequested() throws {
        let value = try parsed([claudeErrorEntry], showAccount: true)
        #expect((value[0].objectValue ?? [:]).keys.contains("accountLabel"))
        #expect(value[0]["accountLabel"].isNull)
    }

    // MARK: Values out of range

    @Test func aRetryAfterThatCannotBeWrittenAsWholeSecondsIsReportedWithoutACount() throws {
        let entry = ProbeTestSupport.entry(.codex, error: .rateLimited(retryAfter: .infinity))
        let value = try parsed([entry])
        #expect(value[0]["error"]["case"].stringValue == "rateLimited")
        #expect(value[0]["error"]["message"].stringValue
                == "The provider asked Cupo to slow down. It will retry shortly.")
    }

    @Test func extremeWindowValuesStayValidJSON() throws {
        let windows = [
            QuotaWindow(id: "tiny", kind: .custom, title: "Tiny", usedFraction: 5e-324,
                        resetsAt: now.addingTimeInterval(1), duration: 60),
            QuotaWindow(id: "huge", kind: .custom, title: "Huge", usedFraction: .infinity,
                        resetsAt: Date(timeIntervalSinceReferenceDate: 1e300), duration: .greatestFiniteMagnitude),
            QuotaWindow(id: "unknown", kind: .custom, title: "Unknown", usedFraction: .nan,
                        resetsAt: nil, duration: .nan),
        ]
        let entry = ProbeTestSupport.entry(.manual, reading: ProviderReading(windows: windows, source: .manual))
        let value = try parsed([entry])
        #expect(value[0]["windows"][0]["usedFraction"].doubleValue == 5e-324)
        #expect(value[0]["windows"][1]["usedFraction"].doubleValue == 0)
        #expect(value[0]["windows"][1]["duration"].doubleValue == Double.greatestFiniteMagnitude)
        #expect(value[0]["windows"][2]["usedFraction"].doubleValue == 0)
        #expect(value[0]["windows"][2]["resetsAt"].isNull)
        #expect(value[0]["windows"][2]["duration"].isNull)
    }

    @Test func everyCombinationOfExtremeNumbersFormatsAsValidJSONAndText() throws {
        // Values at and beyond the edges of their types, including ones no file can hold. None may trap, and the JSON must parse.
        let usedFractions: [Double] = [0, 5e-324, 0.5, 1, .nan, .infinity, -.infinity]
        let resets: [Date?] = [nil, now, .distantPast, .distantFuture,
                               Date(timeIntervalSinceReferenceDate: .nan), Date(timeIntervalSinceReferenceDate: 1e300)]
        let durations: [TimeInterval?] = [nil, 0, 1e308, .nan, .infinity]
        let waits: [TimeInterval?] = [nil, -1, 1e15, 9.2e18, .infinity, .nan, 1e300]

        var entries: [ProbeEntry] = []
        for used in usedFractions {
            for reset in resets {
                for duration in durations {
                    let window = QuotaWindow(id: "w", kind: .custom, title: "W", usedFraction: used,
                                             resetsAt: reset, duration: duration)
                    entries.append(ProbeTestSupport.entry(.manual, reading: ProviderReading(windows: [window], source: .manual)))
                }
            }
        }
        for wait in waits {
            entries.append(ProbeTestSupport.entry(.codex, error: .rateLimited(retryAfter: wait)))
        }

        let text = ProbeFormatter.text(entries, now: now, showAccount: true)
        #expect(text.hasSuffix("\n"))
        let value = try parsed(entries, showAccount: true)
        #expect(value.arrayValue?.count == entries.count)
    }

    @Test func windowsCarryTheirTokenFiguresAsWholeNumbersOrNull() throws {
        let counted = QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.42,
                                  resetsAt: now.addingTimeInterval(14_700), duration: 18_000,
                                  tokensUsed: 14_200_000, estimatedTokensLeft: 2_500_000)
        let plain = QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.61)
        let entry = ProbeTestSupport.entry(.codex, reading: ProviderReading(windows: [counted, plain], source: .localCache))

        let value = try parsed([entry])

        #expect(value[0]["windows"][0]["tokensUsed"].intValue == 14_200_000)
        #expect(value[0]["windows"][0]["estimatedTokensLeft"].intValue == 2_500_000)
        #expect(value[0]["windows"][1]["tokensUsed"].isNull)
        #expect(value[0]["windows"][1]["estimatedTokensLeft"].isNull)
    }

    @Test func windowsCarryTheirReadingAndWhetherTheirRemainderIsExact() throws {
        let missing = QuotaWindow(id: "manual:a", kind: .fiveHour, title: "Team quota", usedFraction: 0, reading: .missing)
        let budget = QuotaWindow(id: "budget_daily", kind: .daily, title: "Daily token budget", usedFraction: 0.86,
                                 estimatedTokensLeft: 700_000, tokensLeftIsExact: true)
        let entry = ProbeTestSupport.entry(.manual, reading: ProviderReading(windows: [missing, budget], source: .manual))

        let value = try parsed([entry])

        #expect(value[0]["windows"][0]["reading"].stringValue == "missing")
        #expect(value[0]["windows"][0]["usedFraction"].doubleValue == 0)
        #expect(value[0]["windows"][0]["tokensLeftIsExact"].boolValue == false)
        #expect(value[0]["windows"][1]["reading"].stringValue == "current")
        #expect(value[0]["windows"][1]["tokensLeftIsExact"].boolValue == true)
    }

    @Test func aWindowWithoutACurrentReadingHasNoRemainingShareWhileACurrentOneKeepsIt() throws {
        // Its zero used fraction means unknown, so a remaining share of 1 would wrongly read as nothing used.
        let missing = QuotaWindow(id: "manual:a", kind: .fiveHour, title: "Team quota", usedFraction: 0, reading: .missing)
        let current = QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.86)
        let entry = ProbeTestSupport.entry(.manual, reading: ProviderReading(windows: [missing, current], source: .manual))

        let value = try parsed([entry])

        #expect(value[0]["windows"][0]["remainingFraction"].isNull)
        #expect(value[0]["windows"][0]["usedFraction"].doubleValue == 0)
        #expect(isNumber(value[0]["windows"][1]["remainingFraction"], 0.14))
    }
}
