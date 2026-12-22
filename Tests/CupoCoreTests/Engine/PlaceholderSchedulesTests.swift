import Foundation
import Testing
@testable import CupoCore

/// The migration that marks the reset schedules the first versions filled in by themselves (E4.7).
@MainActor
@Suite struct PlaceholderSchedulesTests {
    /// The creation time of the accounts below: the fixed "now" of the engine tests.
    private let created = EngineFixtures.start

    /// A five-hour window that was never entered. Its anchor is one period after the account was created, plus `offset`
    /// seconds: the first versions wrote an offset of zero.
    private func window(offset: TimeInterval = 0, entered: Bool = false, placeholder: Bool = false) -> ManualWindow {
        ManualWindow(
            title: "5-hour window", kind: .fiveHour, periodSeconds: 18_000,
            anchor: created.addingTimeInterval(18_000 + offset),
            usedPercent: entered ? 30 : 0,
            usedUpdatedAt: entered ? created : ManualWindow.neverEntered,
            scheduleIsPlaceholder: placeholder
        )
    }

    private func account(_ windows: [ManualWindow], provider: ProviderKind = .manual, enabled: Bool = true) -> AgentAccount {
        EngineFixtures.account("Custom Agent", provider: provider, enabled: enabled, createdAt: created, manualWindows: windows)
    }

    @Test func aNeverEnteredWindowAtTheFilledInInstantBecomesAPlaceholder() {
        let result = PlaceholderSchedules.migrated([account([window()])])

        #expect(result.changed)
        #expect(result.accounts.first?.manualWindows.first?.scheduleIsPlaceholder == true)
    }

    @Test func anAnchorFourSecondsAwayStillCountsAsFilledIn() {
        let result = PlaceholderSchedules.migrated([account([window(offset: 4)])])

        #expect(result.accounts.first?.manualWindows.first?.scheduleIsPlaceholder == true)
    }

    @Test func anAnchorMoreThanFiveSecondsAwayIsAScheduleTheUserSet() {
        let result = PlaceholderSchedules.migrated([account([window(offset: 6)])])

        #expect(!result.changed)
        #expect(result.accounts.first?.manualWindows.first?.scheduleIsPlaceholder == false)
    }

    @Test func aWindowWithEnteredUsageIsNeverAPlaceholder() {
        let result = PlaceholderSchedules.migrated([account([window(entered: true)])])

        #expect(!result.changed)
        #expect(result.accounts.first?.manualWindows.first?.scheduleIsPlaceholder == false)
    }

    @Test func aWindowAlreadyMarkedIsLeftAlone() {
        let result = PlaceholderSchedules.migrated([account([window(placeholder: true)])])

        #expect(!result.changed)
    }

    @Test func anAccountThatIsNotHandMaintainedIsNeverChanged() {
        let result = PlaceholderSchedules.migrated([account([window()], provider: .codex)])

        #expect(!result.changed)
        #expect(result.accounts.first?.manualWindows.first?.scheduleIsPlaceholder == false)
    }

    @Test func aCustomAgentIsMigratedLikeTheGeminiApp() {
        let result = PlaceholderSchedules.migrated([account([window()], provider: .manual)])

        #expect(result.changed)
    }

    @Test func aSecondMigrationChangesNothing() {
        let once = PlaceholderSchedules.migrated([account([window(), window(offset: 60)])])
        let twice = PlaceholderSchedules.migrated(once.accounts)

        #expect(!twice.changed)
        #expect(twice.accounts == once.accounts)
    }

    @Test func aStoredFilledInWindowIsSavedAsAPlaceholderWhenTheStateLoads() async throws {
        let storage = InMemoryAppStorage(accounts: [account([window()], enabled: false)])
        let harness = EngineHarness(storage: storage, kinds: [.manual])

        await harness.model.start()

        let saved = try storage.loadAccounts()
        #expect(saved?.first?.manualWindows.first?.scheduleIsPlaceholder == true)
        #expect(harness.model.accounts.first?.manualWindows.first?.scheduleIsPlaceholder == true)
    }
}
