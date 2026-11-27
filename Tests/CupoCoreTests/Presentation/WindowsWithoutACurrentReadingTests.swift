import Foundation
import Testing
@testable import CupoCore

/// A window whose reading is not current (never entered, or reset since) counts for nothing: it is skipped by rankings,
/// summaries, severities and forecasts exactly as a disabled window is, and its zero is shown as an em dash (E2.2).
@MainActor
@Suite struct WindowsWithoutACurrentReadingTests {
    private let now = EngineFixtures.start
    private let account = EngineFixtures.account("Custom Agent", provider: .manual, id: EngineFixtures.claudeID)

    /// The current five-hour window, used `used`, resetting `resetsIn` seconds from now.
    private func current(used: Double, resetsIn: TimeInterval? = 3_600) -> QuotaWindow {
        QuotaWindow(id: "five", kind: .fiveHour, title: "5-hour window", usedFraction: used,
                    resetsAt: resetsIn.map { now.addingTimeInterval($0) }, duration: 18_000)
    }

    /// A weekly window that was never entered. Its usage is zero by construction, whatever it was given.
    private func missing(used: Double = 0.9, resetsIn: TimeInterval? = 600) -> QuotaWindow {
        QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: used,
                    resetsAt: resetsIn.map { now.addingTimeInterval($0) }, duration: 604_800,
                    note: WindowNotes.notEntered, reading: .missing)
    }

    /// A daily window whose last entry belongs to an earlier period. It has no reset time of its own any more.
    private func outdated(used: Double = 0.95) -> QuotaWindow {
        QuotaWindow(id: "daily", kind: .daily, title: "Daily", usedFraction: used, duration: 86_400,
                    note: WindowNotes.notUpdatedSinceReset, reading: .outdated)
    }

    private func snapshot(_ windows: [QuotaWindow], status: SnapshotStatus = .ok) -> UsageSnapshot {
        UsageSnapshot(accountID: account.id, fetchedAt: now, lastSuccessAt: now, status: status, source: .manual,
                      windows: windows)
    }

    @Test func aWindowWithoutACurrentReadingHasNoUsageToCount() {
        let window = missing(used: 0.9)
        #expect(window.usedFraction == 0)
        #expect(!window.hasCurrentReading)
        #expect(!WindowRanking.reportsUsage(window))
        #expect(!WindowRanking.reportsUsage(outdated()))
        #expect(WindowRanking.reportsUsage(current(used: 0.2)))
    }

    @Test func theMostConstrainedWindowSkipsWindowsWithoutACurrentReading() {
        #expect(WindowRanking.mostConstrained([missing(), outdated(), current(used: 0.5)])?.id == "five")
        #expect(WindowRanking.mostConstrained([current(used: 0.5), missing(), outdated()])?.id == "five")
    }

    @Test func anAgentWhoseWindowsHaveNoCurrentReadingHasNoMostConstrainedWindow() {
        #expect(WindowRanking.mostConstrained([missing(), outdated()]) == nil)
    }

    @Test func theNextResetIgnoresWindowsWithoutACurrentReading() {
        // The missing window resets sooner than the current one, but it has no reading whose reset is worth showing.
        let windows = [missing(resetsIn: 600), outdated(), current(used: 0.3, resetsIn: 7_200)]
        #expect(WindowRanking.nextReset(windows, now: now)?.id == "five")
        #expect(WindowRanking.nextReset([missing(resetsIn: 600), outdated()], now: now) == nil)
    }

    @Test func aSeverityIsGivenOnlyForAWindowWithACurrentReading() {
        #expect(Severity(window: missing()) == nil)
        #expect(Severity(window: outdated()) == nil)
        #expect(Severity(window: current(used: 0.95)) == .critical)
        #expect(Severity(window: current(used: 0.1)) == .normal)
    }

    @Test func theMenuBarShowsTheCurrentWindowOfTheAccount() {
        let summary = MenuBarSummary.make(
            accounts: [account], snapshots: [account.id: snapshot([missing(), outdated(), current(used: 0.85)])],
            settings: AppSettings(), now: now)

        #expect(summary.windowTitle == "5-hour window")
        #expect(summary.usedFraction == 0.85)
        #expect(summary.severity == .warning)
    }

    @Test func theMenuBarHasNoDataForAnAccountWhoseWindowsHaveNoCurrentReading() {
        let summary = MenuBarSummary.make(
            accounts: [account], snapshots: [account.id: snapshot([missing(), outdated()])],
            settings: AppSettings(), now: now)

        #expect(summary.usedFraction == nil)
        #expect(summary.text == nil)
        #expect(summary.accountName == nil)
    }

    @Test func theOverviewDoesNotCountAnAttentionForWindowsWithoutACurrentReading() {
        let overview = OverviewSummary.make(accounts: [account], snapshots: [account.id: snapshot([missing(), outdated()])],
                                            now: now)

        #expect(overview.trackedCount == 1)
        #expect(overview.attentionCount == 0)
        #expect(overview.nextReset == nil)
    }

    @Test func theOverviewCountsAnAttentionOnlyForACurrentWindowThatNeedsIt() {
        let overview = OverviewSummary.make(
            accounts: [account],
            snapshots: [account.id: snapshot([missing(used: 0.99), outdated(used: 0.99), current(used: 0.92)])], now: now)

        #expect(overview.attentionCount == 1)
        #expect(overview.nextReset?.windowTitle == "5-hour window")
    }

    @Test func aForecastOfAWindowWithoutACurrentReadingHasNoOutlook() {
        let history = [HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-1_800), usedFraction: 0.1,
                                    resetsAt: now.addingTimeInterval(600))]
        for window in [missing(), outdated()] {
            let forecast = Forecast.make(window: window, history: history, now: now)
            #expect(forecast.outlook == .notEnoughData)
            #expect(!forecast.notStarted)
            #expect(forecast.summary(now: now) == "Not enough history to forecast yet")
        }
        // The current window beside them still gets an outlook: the rule singles out only the windows that do not count.
        #expect(Forecast.make(window: current(used: 0.2), history: history, now: now).outlook == .onTrack)
    }

    @Test func thePercentageOfAWindowWithoutACurrentReadingIsADashInEitherMode() {
        for mode in UsageDisplayMode.allCases {
            for window in [missing(), outdated()] {
                let headline = PercentFormatter.headline(for: window, mode: mode)
                #expect(headline.value == "—")
                #expect(headline.caption == "")
            }
        }
        #expect(PercentFormatter.headline(for: current(used: 0.22), mode: .used).value == "22%")
    }

    @Test func aWindowWithoutACurrentReadingAndNoResetIsNotCalledNotStarted() {
        // Nothing used is only known from a current reading. The unknown reset is reported as unknown.
        #expect(ResetDescriber.line(for: missing(resetsIn: nil), now: now) == "Reset time unknown")
        #expect(ResetDescriber.line(for: outdated(), now: now) == "Reset time unknown")
    }

    @Test func aCurrentWindowThatHasUsedNothingIsStillCalledNotStarted() {
        #expect(ResetDescriber.line(for: current(used: 0, resetsIn: nil), now: now) == "Starts with your next request")
    }

    // MARK: The demo provider and the demo catalog

    @Test func aHandMaintainedWindowReadsAsMissingOrOutdatedBesideACurrentOne() async throws {
        let anchor = now.addingTimeInterval(-3_600)
        let period: TimeInterval = 18_000
        let never = ManualWindow(title: "Never", kind: .custom, periodSeconds: period, anchor: anchor,
                                 usedPercent: 0, usedUpdatedAt: ManualWindow.neverEntered)
        let earlier = ManualWindow(title: "Earlier", kind: .custom, periodSeconds: period, anchor: anchor,
                                   usedPercent: 70, usedUpdatedAt: now.addingTimeInterval(-7_200))
        let entered = ManualWindow(title: "Entered", kind: .custom, periodSeconds: period, anchor: anchor,
                                   usedPercent: 42, usedUpdatedAt: now.addingTimeInterval(-600))
        let custom = AgentAccount(name: "Custom", provider: .manual, manualWindows: [never, earlier, entered])

        let reading = try await DemoProvider(kind: .manual).fetchUsage(
            for: custom, in: PresentationTestEnvironment.make(now: now))
        let byTitle = Dictionary(uniqueKeysWithValues: reading.windows.map { ($0.title, $0) })

        let missingWindow = try #require(byTitle["Never"])
        #expect(missingWindow.reading == .missing)
        #expect(missingWindow.usedFraction == 0)
        #expect(missingWindow.note == WindowNotes.notEntered)
        #expect(missingWindow.resetsAt == never.nextReset(after: now))

        let outdatedWindow = try #require(byTitle["Earlier"])
        #expect(outdatedWindow.reading == .outdated)
        #expect(outdatedWindow.usedFraction == 0)
        #expect(outdatedWindow.note == WindowNotes.notUpdatedSinceReset)
        #expect(outdatedWindow.resetsAt == earlier.nextReset(after: now))

        let current = try #require(byTitle["Entered"])
        #expect(current.reading == .current)
        #expect(abs(current.usedFraction - 0.42) < 1e-9)
        #expect(current.note == nil)
    }

    @Test func aDemoWindowThatWasNotEnteredReadsAsMissing() {
        var sawNotEntered = false
        for demo in DemoCatalog.accounts {
            for window in DemoCatalog.windows(for: demo, now: now) where window.note == WindowNotes.notEntered {
                sawNotEntered = true
                #expect(window.reading == .missing)
                #expect(window.usedFraction == 0)
            }
        }
        #expect(sawNotEntered)
    }

    @Test func theDemoHistoryHasNoSamplesForAWindowWithoutACurrentReading() {
        let demo = DemoCatalog.Account(
            id: UUID(), kind: .manual,
            windows: [
                DemoCatalog.WindowSpec(id: "entered", kind: .fiveHour, title: "Entered", duration: 18_000,
                                       resetsIn: 3_600, usedFraction: 0.4),
                DemoCatalog.WindowSpec(id: "never", kind: .weekly, title: "Never", duration: 604_800,
                                       resetsIn: 3_600, usedFraction: 0, reading: .missing),
            ])

        let points = DemoHistory.points(for: demo, now: now)

        #expect(!points.isEmpty)
        #expect(Set(points.map(\.windowID)) == ["entered"])
    }
}
