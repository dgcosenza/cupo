import Foundation
import Testing
@testable import CupoCore

@MainActor
@Suite("Reset every preference")
struct EngineResetSettingsTests {
    @Test func resetReturnsPreferencesToDefaultsAndKeepsTheAgents() async throws {
        let account = EngineFixtures.account("Codex", id: EngineFixtures.codexID)
        let storage = InMemoryAppStorage(accounts: [account], settings: AppSettings())
        let harness = EngineHarness(storage: storage, kinds: [.codex])
        await harness.model.loadSavedState()

        var custom = AppSettings()
        custom.refreshIntervalSeconds = 900
        custom.displayMode = .used
        custom.appearance = .dark
        custom.clockFormat = .twentyFourHour
        custom.menuBarStyle = .pinnedAccount
        custom.menuBarAccountID = account.id
        custom.notificationsEnabled = false
        custom.warningThresholds = [60]
        custom.notifyOnReset = false
        custom.notifyOnPace = false
        custom.showDockBadge = true
        custom.hideAccountLabels = false
        custom.showDockIcon = false
        custom.hasCompletedOnboarding = true
        custom.offeredProviders = ["codex"]
        custom.offeredTemplates = ["cursor"]
        custom.launchAtLogin = true
        harness.model.settings = custom

        harness.model.resetPreferences()

        let reset = harness.model.settings
        #expect(reset.refreshIntervalSeconds == AppSettings.defaultRefreshInterval)
        #expect(reset.displayMode == .remaining)
        #expect(reset.appearance == .system)
        #expect(reset.clockFormat == .system)
        #expect(reset.menuBarStyle == .mostConstrained)
        #expect(reset.menuBarAccountID == nil)
        #expect(reset.notificationsEnabled)
        #expect(reset.warningThresholds == AppSettings.defaultWarningThresholds)
        #expect(reset.notifyOnReset)
        #expect(reset.notifyOnPace)
        #expect(!reset.showDockBadge)
        #expect(reset.hideAccountLabels)
        #expect(reset.showDockIcon)
        #expect(reset.hasCompletedOnboarding)
        #expect(reset.offeredProviders == ["codex"])
        #expect(reset.offeredTemplates == ["cursor"])
        #expect(reset.launchAtLogin)
        #expect(harness.model.accounts == [account])
        #expect(try storage.loadSettings().displayMode == .remaining)
        #expect(try storage.loadAccounts() == [account])
    }

    @Test func onboardingAndTheOfferedListsSurviveSoTheWelcomeDoesNotReturn() async throws {
        let storage = InMemoryAppStorage(accounts: [], settings: AppSettings())
        let harness = EngineHarness(storage: storage, kinds: [])
        await harness.model.loadSavedState()
        var custom = AppSettings()
        custom.hasCompletedOnboarding = true
        custom.offeredProviders = ["claudeCode", "codex"]
        custom.offeredTemplates = ["windsurf"]
        harness.model.settings = custom

        harness.model.resetPreferences()

        #expect(harness.model.settings.hasCompletedOnboarding)
        #expect(harness.model.settings.offeredProviders == ["claudeCode", "codex"])
        #expect(harness.model.settings.offeredTemplates == ["windsurf"])
    }
}
