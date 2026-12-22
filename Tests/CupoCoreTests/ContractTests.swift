import Foundation
import Testing
@testable import CupoCore

@Suite struct QuotaWindowContractTests {
    @Test func clampsUsedFraction() {
        #expect(QuotaWindow(id: "a", kind: .weekly, title: "Weekly", usedFraction: 1.7).usedFraction == 1)
        #expect(QuotaWindow(id: "a", kind: .weekly, title: "Weekly", usedFraction: -3).usedFraction == 0)
        #expect(QuotaWindow(id: "a", kind: .weekly, title: "Weekly", usedFraction: .nan).usedFraction == 0)
    }

    @Test func projectionClearsAWindowWhoseResetHasPassed() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let window = QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.8,
                                 resetsAt: now.addingTimeInterval(-60), duration: 18_000)
        let projected = window.projected(at: now)
        #expect(projected.usedFraction == 0)
        #expect(projected.resetsAt == nil)
        #expect(projected.note == QuotaWindow.resetSinceReadingNote)
        #expect(window.projected(at: now.addingTimeInterval(-120)) == window)
    }

    @Test func settingsDecodeToleratesMissingKeys() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data("{\"refreshIntervalSeconds\":600}".utf8))
        #expect(settings.refreshIntervalSeconds == 600)
        #expect(settings.displayMode == .remaining)
        #expect(settings.normalizedThresholds == [80, 95])
    }

    @Test func settingsDecodeKeepsTheOtherPreferencesWhenOneValueIsUnknown() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(#"""
        {"refreshIntervalSeconds":900,"appearance":"sepia","clockFormat":"twentyFourHour","warningThresholds":"many"}
        """#.utf8))
        #expect(settings.refreshIntervalSeconds == 900)
        #expect(settings.appearance == .system)
        #expect(settings.clockFormat == .twentyFourHour)
        #expect(settings.warningThresholds == AppSettings.defaultWarningThresholds)
    }

    @Test func oneUnknownManualWindowDoesNotDropTheWholeAgent() throws {
        let first = ManualWindow(title: "Five hours", kind: .fiveHour, periodSeconds: 18_000,
                                 anchor: Date(timeIntervalSince1970: 1_000_000))
        let second = ManualWindow(title: "Weekly", kind: .weekly, periodSeconds: 604_800,
                                  anchor: Date(timeIntervalSince1970: 1_000_000))
        let account = AgentAccount(name: "Hand entered", provider: .manual, manualWindows: [first, second])
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(account)) as? [String: Any]
        var object = try #require(encoded)
        var windows = try #require(object["manualWindows"] as? [[String: Any]])
        windows[1]["kind"] = "kindFromANewerBuild"
        object["manualWindows"] = windows
        let damaged = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(AgentAccount.self, from: damaged)
        #expect(decoded.name == "Hand entered")
        #expect(decoded.manualWindows.map(\.title) == ["Five hours"])
    }

    @Test func decodingClampsOutOfRangeValues() throws {
        let window = try JSONDecoder().decode(
            QuotaWindow.self,
            from: Data(#"{"id":"weekly","kind":"weekly","title":"Weekly","usedFraction":7.5}"#.utf8)
        )
        #expect(window.usedFraction == 1)
        #expect(window.isDisabled == false)

        let point = try JSONDecoder().decode(
            HistoryPoint.self,
            from: Data(#"{"windowID":"weekly","timestamp":0,"usedFraction":-2}"#.utf8)
        )
        #expect(point.usedFraction == 0)

        let manual = try JSONDecoder().decode(
            ManualWindow.self,
            from: Data(#"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"Weekly","kind":"weekly","periodSeconds":1,"anchor":0,"usedPercent":250,"usedUpdatedAt":0}"#.utf8)
        )
        #expect(manual.usedPercent == 100)
        #expect(manual.periodSeconds == 60)
    }

    @Test func retryAfterIgnoresValuesThatCannotBeADelay() {
        func retryAfter(_ header: String) -> TimeInterval? {
            HTTPResponse(status: 429, headers: ["retry-after": header]).retryAfter
        }
        #expect(retryAfter("30") == 30)
        #expect(retryAfter(" 2.5 ") == 2.5)
        #expect(retryAfter("inf") == nil)
        #expect(retryAfter("nan") == nil)
        #expect(retryAfter("-5") == nil)
        #expect(retryAfter("1e300") == nil)
        #expect(retryAfter("soon") == nil)
    }

    @Test func rateLimitMessageNeverTrapsOnAnOddDelay() {
        #expect(ProviderError.rateLimited(retryAfter: 30).message.contains("30"))
        for odd in [Double.infinity, -Double.infinity, Double.nan, 1e300, -3, 0] {
            #expect(ProviderError.rateLimited(retryAfter: odd).message == ProviderError.rateLimited(retryAfter: nil).message)
        }
    }

    @Test func clockFormatForcesTheHourCycle() {
        // 17:49 UTC on 11 October 2026.
        let date = Date(timeIntervalSince1970: 1_791_740_940)
        func clock(_ format: ClockFormat, base: String) -> String {
            let formatter = DateFormatter()
            formatter.locale = format.locale(from: Locale(identifier: base))
            formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.setLocalizedDateFormatFromTemplate("jm")
            return formatter.string(from: date)
        }
        #expect(clock(.twentyFourHour, base: "en_US") == "17:49")
        #expect(clock(.twentyFourHour, base: "es_AR") == "17:49")
        #expect(clock(.twelveHour, base: "en_GB").hasPrefix("5:49"))
        #expect(clock(.twelveHour, base: "es_AR").hasPrefix("5:49"))
        #expect(clock(.system, base: "en_GB") == "17:49")
        #expect(clock(.system, base: "en_US").hasPrefix("5:49"))
    }

    @Test func clockFormatDefaultsToSystemAndSurvivesOldFiles() throws {
        #expect(AppSettings().clockFormat == .system)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(old.clockFormat == .system)
        let stored = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"clockFormat":"twentyFourHour"}"#.utf8))
        #expect(stored.clockFormat == .twentyFourHour)
    }

    @Test func appearanceDefaultsToSystemAndSurvivesOldFiles() throws {
        #expect(AppSettings().appearance == .system)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(old.appearance == .system)
        let stored = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"appearance":"dark"}"#.utf8))
        #expect(stored.appearance == .dark)
        let roundTrip = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(stored))
        #expect(roundTrip.appearance == .dark)
    }

    @Test func manualWindowScheduleHandlesAnchorsOnEitherSideOfNow() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let week: TimeInterval = 604_800
        func window(anchorOffset: TimeInterval, used: Double = 40, enteredOffset: TimeInterval? = -60) -> ManualWindow {
            ManualWindow(title: "Weekly", kind: .weekly, periodSeconds: week, anchor: now.addingTimeInterval(anchorOffset),
                         usedPercent: used,
                         usedUpdatedAt: enteredOffset.map { now.addingTimeInterval($0) } ?? ManualWindow.neverEntered)
        }
        // Anchor one hour ahead: that is the next reset.
        #expect(window(anchorOffset: 3600).nextReset(after: now) == now.addingTimeInterval(3600))
        // Anchor a week and an hour ahead: the reset before it is still the next one.
        #expect(window(anchorOffset: week + 3600).nextReset(after: now) == now.addingTimeInterval(3600))
        // Anchor three weeks and an hour in the past: the next reset is six days and 23 hours ahead.
        #expect(window(anchorOffset: -(3 * week + 3600)).nextReset(after: now) == now.addingTimeInterval(week - 3600))
        // Exactly on a reset instant: the next reset is one full period later.
        #expect(window(anchorOffset: 0).nextReset(after: now) == now.addingTimeInterval(week))

        // Usage entered in the current period counts; usage entered before the last reset does not.
        #expect(window(anchorOffset: 3600).currentUsedPercent(at: now) == 40)
        #expect(window(anchorOffset: 3600, enteredOffset: -(week)).currentUsedPercent(at: now) == 0)
        // Nothing entered yet.
        let untouched = window(anchorOffset: 3600, enteredOffset: nil)
        #expect(untouched.hasEnteredUsage == false)
        #expect(untouched.currentUsedPercent(at: now) == 0)
    }

    @Test func manualWindowScheduleStaysFiniteForExtremePeriodsAndAnchors() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let huge = ManualWindow(title: "Huge", kind: .custom, periodSeconds: 1e300,
                                anchor: now.addingTimeInterval(-1e300))
        #expect(huge.periodSeconds == ManualWindow.maximumScheduleDistance)
        let next = huge.nextReset(after: now)
        #expect(next.timeIntervalSinceReferenceDate.isFinite)
        #expect(next > now)
        #expect(next <= now.addingTimeInterval(ManualWindow.maximumScheduleDistance))

        let distant = ManualWindow(title: "Distant", kind: .weekly, periodSeconds: 604_800,
                                   anchor: now.addingTimeInterval(-ManualWindow.maximumScheduleDistance - 1))
        let fallback = distant.nextReset(after: now)
        #expect(fallback.timeIntervalSinceReferenceDate.isFinite)
        #expect(fallback == now.addingTimeInterval(604_800))
        #expect(distant.knownNextReset(after: now) == nil)
    }

    @Test func projectionRollsAFixedDailyResetAndDoesNotInventAMonth() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let daily = QuotaWindow(id: "day", kind: .daily, title: "Daily", usedFraction: 0.4,
                                resetsAt: now.addingTimeInterval(-60), duration: 86_400)
        #expect(daily.projected(at: now).resetsAt == now.addingTimeInterval(-60 + 86_400))
        #expect(daily.projected(at: now).usedFraction == 0)

        let month = QuotaWindow(id: "month", kind: .monthly, title: "Monthly", usedFraction: 0.4,
                                resetsAt: now.addingTimeInterval(-60), duration: 31 * 86_400)
        #expect(month.projected(at: now).resetsAt == nil)
        #expect(month.projected(at: now).usedFraction == 0)
    }

    @Test func quotaWindowStartsAtAndProjectedHandleExtremeDurationsAndDates() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let zeroDuration = QuotaWindow(id: "z", kind: .daily, title: "Zero", usedFraction: 0.2,
                                       resetsAt: now.addingTimeInterval(3600), duration: 0)
        let negativeDuration = QuotaWindow(id: "n", kind: .daily, title: "Neg", usedFraction: 0.2,
                                           resetsAt: now.addingTimeInterval(3600), duration: -60)
        let nanDuration = QuotaWindow(id: "nan", kind: .daily, title: "NaN", usedFraction: 0.2,
                                      resetsAt: now.addingTimeInterval(3600), duration: .nan)
        #expect(zeroDuration.startsAt == nil)
        #expect(negativeDuration.startsAt == nil)
        #expect(nanDuration.startsAt == nil)

        // When elapsed / duration exceeds 2^53, adding 1 is lost in Double precision; projected must drop resetsAt
        // rather than returning a stale reset at or before now.
        let ancientReset = Date(timeIntervalSince1970: -1e20)
        let extreme = QuotaWindow(id: "ext", kind: .daily, title: "Extreme", usedFraction: 0.5,
                                  resetsAt: ancientReset, duration: 1)
        let projected = extreme.projected(at: now)
        #expect(projected.resetsAt == nil)
    }

    @Test func manualWindowCurrentUsedPercentAgreesWithReadingForNonFiniteAnchor() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let broken = ManualWindow(
            title: "Broken",
            kind: .daily,
            periodSeconds: 86_400,
            anchor: Date(timeIntervalSinceReferenceDate: .nan),
            usedPercent: 75,
            usedUpdatedAt: now
        )
        #expect(broken.reading(at: now) == .outdated)
        #expect(broken.currentUsedPercent(at: now) == 0)
    }

    @Test func catalogCoversEveryKind() {
        #expect(ProviderCatalog.all.map(\.kind) == ProviderKind.allCases)
        for kind in ProviderKind.allCases {
            #expect(ProviderCatalog.descriptor(for: kind).kind == kind)
        }
    }
}
