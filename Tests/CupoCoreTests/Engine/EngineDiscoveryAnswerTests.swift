import Foundation
import Testing
@testable import CupoCore

/// The answers to the question discovery asks (E4.1). A first launch creates no account until the user answers; an answer adds
/// the chosen agents, records everything as offered and completes onboarding. A later launch asks once about what is new.
@MainActor
@Suite struct EngineDiscoveryAnswerTests {
    private let codex = EngineFixtures.account("Codex", id: EngineFixtures.codexID)

    // MARK: First launch

    @Test func aFirstLaunchCreatesNoAccountAndAsksAboutEveryDetectedAgent() async throws {
        let storage = InMemoryAppStorage()
        let harness = DiscoveryHarness(storage: storage, kinds: [.codex, .geminiApp, .claudeCode],
                                       detections: [.codex: .found("Signed in."), .geminiApp: .notFound("No."),
                                                    .claudeCode: .found("Signed in too.")])

        await harness.model.loadSavedState()

        #expect(harness.model.hasLoaded)
        #expect(harness.model.accounts.isEmpty)
        #expect(harness.model.pendingDiscoveryScope == .firstLaunch)
        #expect(harness.model.pendingDiscovery == [
            DiscoveredAgent(source: .provider(.claudeCode), detail: "Signed in too."),
            DiscoveredAgent(source: .provider(.codex), detail: "Signed in."),
        ])
        let saved = try storage.loadAccounts()
        #expect(saved == nil, "Nothing is saved before the user answers")
    }

    @Test func aFirstLaunchWithNothingToAskStillSaysItIsAFirstLaunch() async {
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(), kinds: [.codex])

        await harness.model.loadSavedState()

        #expect(harness.model.pendingDiscovery.isEmpty)
        #expect(harness.model.pendingDiscoveryScope == .firstLaunch)
        #expect(harness.model.accounts.isEmpty)
    }

    @Test func aFirstLaunchAsksAboutTheTemplatesOnThisMacAsWell() async {
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(), kinds: [.codex], detections: [.codex: engineFound])
        harness.installApplication("Cursor.app")
        harness.installCommand("qwen")

        await harness.model.loadSavedState()

        #expect(harness.model.pendingDiscovery.map(\.id) == ["provider:codex", "template:cursor", "template:qwen-code"])
        #expect(harness.model.pendingDiscovery.map(\.detail)
            == ["Signed in.", "Cursor is installed.", "The `qwen` command is installed."])
    }

    @Test func addingTheChosenAgentsCreatesOneAccountPerAgentInCatalogOrder() async throws {
        let storage = InMemoryAppStorage()
        let harness = DiscoveryHarness(storage: storage, kinds: [.codex, .geminiApp],
                                       detections: [.codex: engineFound, .geminiApp: engineFound])
        harness.installApplication("Cursor.app")
        await harness.model.loadSavedState()
        let cursor = DiscoveredAgent(source: .template(AgentTemplateCatalog.cursor), detail: "Cursor is installed.")
        let gemini = DiscoveredAgent(source: .provider(.geminiApp), detail: "Signed in.")
        let codexAgent = DiscoveredAgent(source: .provider(.codex), detail: "Signed in.")

        harness.model.addDiscoveredAgents([cursor, gemini, codexAgent])

        #expect(harness.model.accounts.map(\.name) == ["Codex", "Gemini", "Cursor"])
        #expect(harness.model.accounts.map(\.provider) == [.codex, .geminiApp, .manual])
        #expect(harness.model.accounts.map(\.sortIndex) == [0, 1, 2])
        #expect(harness.model.accounts.last?.setting(ProviderSettingKey.templateID) == "cursor")
        let saved = try storage.loadAccounts()
        #expect(saved?.map(\.name) == ["Codex", "Gemini", "Cursor"])
    }

    @Test func anAnswerRecordsEverythingOfferedEndsTheQuestionAndCompletesTheFirstLaunch() async throws {
        let storage = InMemoryAppStorage()
        let harness = DiscoveryHarness(storage: storage, kinds: [.codex], detections: [.codex: engineFound])
        await harness.model.loadSavedState()
        let agent = try #require(harness.model.pendingDiscovery.first)

        harness.model.addDiscoveredAgents([agent])

        #expect(harness.model.pendingDiscovery.isEmpty)
        #expect(harness.model.pendingDiscoveryScope == nil)
        #expect(harness.model.accounts.map(\.provider) == [.codex])
        #expect(harness.model.settings.hasCompletedOnboarding)
        #expect(harness.model.settings.providersNotYetOffered.isEmpty)
        #expect(harness.model.settings.templatesNotYetOffered.isEmpty)
        let saved = try storage.loadSettings()
        #expect(saved.hasCompletedOnboarding)
    }

    @Test func anAddedAgentStartsItsFirstRefreshAtOnce() async throws {
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(), kinds: [.codex], detections: [.codex: engineFound])
        await harness.model.loadSavedState()

        harness.model.addDiscoveredAgents([DiscoveredAgent(source: .provider(.codex), detail: "Signed in.")])

        let added = try #require(harness.model.accounts.first)
        await harness.model.editRefreshTasks[added.id]?.value
        let calls = await harness.script.callCount(for: added.id)
        #expect(calls == 1)
        #expect(harness.model.snapshot(for: added.id) != nil)
    }

    @Test func anAnswerAddsNothingForAnAgentWithAnAccountForAManualAgentOrForARepeat() async {
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(accounts: [codex]), kinds: [.codex])
        await harness.model.loadSavedState()
        let cursor = DiscoveredAgent(source: .template(AgentTemplateCatalog.cursor), detail: "Cursor is installed.")

        harness.model.addDiscoveredAgents([
            DiscoveredAgent(source: .provider(.codex), detail: "Signed in."),
            DiscoveredAgent(source: .provider(.manual), detail: "Always available."),
            cursor,
            cursor,
        ])

        #expect(harness.model.accounts.map(\.name) == ["Codex", "Cursor"])
    }

    @Test func dismissingTheFirstLaunchQuestionAddsNothingCompletesOnboardingAndIsNotAskedAgain() async throws {
        let storage = InMemoryAppStorage()
        let first = DiscoveryHarness(storage: storage, kinds: [.codex], detections: [.codex: engineFound])
        await first.model.loadSavedState()

        first.model.dismissPendingDiscovery()

        #expect(first.model.accounts.isEmpty)
        #expect(first.model.pendingDiscovery.isEmpty)
        #expect(first.model.pendingDiscoveryScope == nil)
        let settings = try storage.loadSettings()
        #expect(settings.hasCompletedOnboarding)
        #expect(settings.providersNotYetOffered.isEmpty)
        // The empty list is saved, so that the next launch is not taken for a first launch.
        let saved = try storage.loadAccounts()
        #expect(saved == [])

        let second = DiscoveryHarness(storage: storage, kinds: [.codex], detections: [.codex: engineFound])
        await second.model.loadSavedState()
        #expect(second.model.accounts.isEmpty)
        #expect(second.model.pendingDiscoveryScope == nil)
    }

    @Test func aFirstLaunchQuestionIsAskedAgainWhenItWasNotAnswered() async {
        let storage = InMemoryAppStorage()
        let first = DiscoveryHarness(storage: storage, kinds: [.codex], detections: [.codex: engineFound])
        await first.model.loadSavedState()

        // The user quits without answering. Nothing was saved, so the next launch is a first launch again.
        let second = DiscoveryHarness(storage: storage, kinds: [.codex], detections: [.codex: engineFound])
        await second.model.loadSavedState()

        #expect(second.model.pendingDiscoveryScope == .firstLaunch)
        #expect(second.model.pendingDiscovery.map(\.id) == ["provider:codex"])
    }

    @Test func aSavedAnswerKeepsTheAccountsOnTheNextLaunch() async {
        let storage = InMemoryAppStorage()
        let first = DiscoveryHarness(storage: storage, kinds: [.codex], detections: [.codex: engineFound])
        await first.model.loadSavedState()
        first.model.addDiscoveredAgents(first.model.pendingDiscovery)

        let second = DiscoveryHarness(storage: storage, kinds: [.codex], detections: [.codex: engineFound])
        await second.model.loadSavedState()

        #expect(second.model.accounts.map(\.provider) == [.codex])
        #expect(second.model.pendingDiscoveryScope == nil)
    }

    // MARK: Later launches

    @Test func aLaterLaunchAsksOnlyAboutAgentsNotOfferedBefore() async {
        let storage = InMemoryAppStorage(accounts: [codex],
                                         settings: onboardedSettings(unofferedKinds: [.geminiApp, .openCode]))
        let harness = DiscoveryHarness(storage: storage, kinds: [.codex, .geminiApp, .openCode],
                                       detections: [.codex: engineFound, .geminiApp: engineFound, .openCode: .found("Found.")])

        await harness.model.loadSavedState()

        #expect(harness.model.pendingDiscoveryScope == .newSinceLastOffer)
        #expect(harness.model.pendingDiscovery.map(\.id) == ["provider:geminiApp", "provider:openCode"])
        #expect(harness.model.accounts.map(\.provider) == [.codex])
        // Not marked as offered until the user answers.
        #expect(harness.model.settings.providersNotYetOffered == [.geminiApp, .openCode])
    }

    @Test func aKindThatHasAnAccountIsNotAskedEvenWhenItIsNewAndDetected() async {
        let gemini = EngineFixtures.account("Gemini", provider: .geminiApp, id: UUID())
        let storage = InMemoryAppStorage(accounts: [codex, gemini], settings: onboardedSettings(unofferedKinds: [.geminiApp]))
        let harness = DiscoveryHarness(storage: storage, kinds: [.codex, .geminiApp], detections: [.geminiApp: engineFound])

        await harness.model.loadSavedState()

        #expect(harness.model.pendingDiscovery.isEmpty)
    }

    @Test func aLaterLaunchWithNothingNewRecordsEverythingOfferedAndSavesIt() async throws {
        let storage = InMemoryAppStorage(accounts: [codex], settings: onboardedSettings(unofferedKinds: [.openCode]))
        let harness = DiscoveryHarness(storage: storage, kinds: [.codex, .openCode])

        await harness.model.loadSavedState()

        #expect(harness.model.pendingDiscoveryScope == nil)
        #expect(harness.model.settings.providersNotYetOffered.isEmpty)
        let saved = try storage.loadSettings()
        #expect(saved.providersNotYetOffered.isEmpty)
        #expect(saved.templatesNotYetOffered.isEmpty)
    }

    @Test func aTemplateFoundOnAnUpdatedInstallIsAskedAboutOnceAndThenNever() async {
        var legacy = onboardedSettings()
        legacy.offeredTemplates = []
        let storage = InMemoryAppStorage(accounts: [codex], settings: legacy)
        let harness = DiscoveryHarness(storage: storage, kinds: [.codex], detections: [.codex: engineFound])
        harness.installApplication("Cursor.app")
        await harness.model.loadSavedState()
        #expect(harness.model.pendingDiscovery.map(\.id) == ["template:cursor"])
        harness.model.dismissPendingDiscovery()

        let again = DiscoveryHarness(storage: storage, kinds: [.codex], detections: [.codex: engineFound])
        again.installApplication("Cursor.app")
        await again.model.loadSavedState()

        #expect(again.model.pendingDiscovery.isEmpty)
    }

    @Test func anInstallThatPredatesTheOfferRecordIsSeededFromTheFirstRelease() async {
        var legacy = AppSettings()
        legacy.hasCompletedOnboarding = true
        let storage = InMemoryAppStorage(accounts: [codex], settings: legacy)
        let harness = DiscoveryHarness(storage: storage, kinds: [.codex, .claudeCode, .geminiApp, .openCode, .gitHubCopilot],
                                       detections: [.claudeCode: engineFound, .codex: engineFound, .geminiApp: engineFound,
                                                    .openCode: engineFound, .gitHubCopilot: engineFound])
        harness.installApplication("Cursor.app")

        await harness.model.loadSavedState()

        // Claude Code was offered by the first release, so it is not asked. The three kinds added since are asked, and so is
        // the template, which such an install never recorded.
        #expect(harness.model.pendingDiscovery.map(\.id)
            == ["provider:geminiApp", "provider:openCode", "provider:gitHubCopilot", "template:cursor"])
    }

    @Test func schema1DeclarativeCatalogueAdditionsAreOfferedToFirstReleaseInstalls() async {
        var legacy = AppSettings()
        legacy.hasCompletedOnboarding = true
        let storage = InMemoryAppStorage(accounts: [codex], settings: legacy)
        let harness = DiscoveryHarness(storage: storage, kinds: [.codex, .elevenLabs, .tavily],
                                       detections: [.codex: engineFound, .elevenLabs: engineFound, .tavily: engineFound])

        await harness.model.loadSavedState()

        #expect(harness.model.pendingDiscovery.map(\.id) == ["provider:elevenLabs", "provider:tavily"])
    }

    @Test func completingOnboardingRecordsTheTemplatesAsOfferedToo() throws {
        let storage = InMemoryAppStorage()
        let harness = DiscoveryHarness(storage: storage)

        harness.model.completeOnboarding()

        let saved = try storage.loadSettings()
        #expect(saved.hasCompletedOnboarding)
        #expect(saved.providersNotYetOffered.isEmpty)
        #expect(saved.templatesNotYetOffered.isEmpty)
    }

    @Test func aLaterLaunchAsksNothingWhileTheSavedAgentsCannotBeRead() async throws {
        // The saved agents cannot be read, so Cupo cannot tell which agents already have an account. Gemini was never offered
        // and is detected, but nothing is asked and a scan finds nothing either: Gemini may be an agent the user already tracks.
        let inner = InMemoryAppStorage(accounts: [codex], settings: onboardedSettings(unofferedKinds: [.geminiApp]))
        let storage = EngineFlakyStorage(inner: inner)
        storage.setFailingAccountLoads(true)
        let harness = DiscoveryHarness(storage: storage, kinds: [.codex, .geminiApp],
                                       detections: [.codex: .found("Signed in."), .geminiApp: .found("Installed.")])

        await harness.model.loadSavedState()

        #expect(harness.model.hasLoaded)
        #expect(harness.model.pendingDiscovery.isEmpty)
        #expect(harness.model.pendingDiscoveryScope == nil)
        // Nothing is recorded as offered either, so Gemini is still a question for a run that can read the saved agents.
        #expect(!harness.model.settings.offeredProviders.contains(ProviderKind.geminiApp.rawValue))
        let stored = try inner.loadSettings()
        #expect(!stored.offeredProviders.contains(ProviderKind.geminiApp.rawValue))
        let found = await harness.model.discoverAgents(.everything)
        #expect(found.isEmpty)
    }
}
