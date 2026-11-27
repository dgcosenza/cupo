import Foundation
import Testing
@testable import CupoCore

/// Which agents discovery finds (E4.1): an agent is found when it is detected and no account stands for it, `.manual` is never
/// found, and each scope keeps its own subset. Looking for agents never adds one and never changes the pending question.
@MainActor
@Suite struct EngineDiscoveryTests {
    private let codex = EngineFixtures.account("Codex", id: EngineFixtures.codexID)

    @Test func aDetectedProviderWithoutAnAccountIsFoundWithItsDetectionSentence() async {
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(), kinds: [.codex],
                                       detections: [.codex: .found("Signed in — credentials found in ~/.codex.")])

        let found = await harness.model.discoverAgents(.everything)

        #expect(found == [DiscoveredAgent(source: .provider(.codex), detail: "Signed in — credentials found in ~/.codex.")])
    }

    @Test func aProviderKindThatHasAnAccountIsNotFoundEvenWhenDetected() async {
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(accounts: [codex]), kinds: [.codex],
                                       detections: [.codex: engineFound])

        await harness.model.loadSavedState()
        let found = await harness.model.discoverAgents(.everything)

        #expect(found.isEmpty)
    }

    @Test func aNotDetectedAgentIsNotFound() async {
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(), kinds: [.codex, .geminiApp],
                                       detections: [.geminiApp: engineFound])

        let found = await harness.model.discoverAgents(.everything)

        #expect(found.map(\.id) == ["provider:geminiApp"])
    }

    @Test func theManualAgentIsNeverFound() async {
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(), kinds: [.manual],
                                       detections: [.manual: .found("Always available.")])

        let found = await harness.model.discoverAgents(.everything)

        #expect(found.isEmpty)
    }

    @Test func aTemplateWhoseAccountExistsIsNotFoundButAnotherTemplateIs() async {
        let cursorAccount = AgentAccount(name: "Cursor", provider: .manual,
                                         settings: [ProviderSettingKey.templateID: "cursor"])
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(accounts: [cursorAccount]))
        harness.installApplication("Cursor.app")
        harness.installApplication("Windsurf.app")
        await harness.model.loadSavedState()

        let found = await harness.model.discoverAgents(.everything)

        #expect(found.map(\.id) == ["template:windsurf"])
    }

    @Test func aCustomAgentAccountDoesNotStandForATemplate() async {
        // A hand-made account has no template identifier, so the template it resembles is still found.
        let custom = AgentAccount(name: "Cursor", provider: .manual)
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(accounts: [custom]))
        harness.installApplication("Cursor.app")

        let found = await harness.model.discoverAgents(.everything)

        #expect(found.map(\.id) == ["template:cursor"])
    }

    @Test func providersAreListedBeforeTemplatesEachInCatalogOrder() async {
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(), kinds: [.geminiApp, .codex, .claudeCode],
                                       detections: [.geminiApp: engineFound, .codex: engineFound, .claudeCode: engineFound])
        harness.installApplication("Windsurf.app")
        harness.installApplication("Cursor.app")

        let found = await harness.model.discoverAgents(.everything)

        #expect(found.map(\.id) == ["provider:claudeCode", "provider:codex", "provider:geminiApp", "template:cursor", "template:windsurf"])
    }

    @Test func aNewSinceLastOfferScopeKeepsOnlyWhatWasNeverOffered() async {
        let settings = onboardedSettings(unofferedKinds: [.geminiApp], unofferedTemplates: ["cursor"])
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(settings: settings), kinds: [.codex, .geminiApp],
                                       detections: [.codex: engineFound, .geminiApp: engineFound])
        harness.installApplication("Cursor.app")
        await harness.model.loadSavedState()

        let fresh = await harness.model.discoverAgents(.newSinceLastOffer)
        let everything = await harness.model.discoverAgents(.everything)

        #expect(fresh.map(\.id) == ["provider:geminiApp", "template:cursor"])
        #expect(everything.map(\.id) == ["provider:codex", "provider:geminiApp", "template:cursor"])
    }

    @Test func aScanIgnoresTheOffersThatWereMadeBefore() async {
        // Every agent was offered once, yet the scan still lists the detected ones that have no account.
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(accounts: [codex], settings: onboardedSettings()),
                                       kinds: [.codex, .geminiApp], detections: [.geminiApp: engineFound])

        await harness.model.loadSavedState()
        let scan = await harness.model.discoverAgents(.everything)
        let fresh = await harness.model.discoverAgents(.newSinceLastOffer)

        #expect(scan.map(\.id) == ["provider:geminiApp"])
        #expect(fresh.isEmpty)
    }

    @Test func discoveringNeverChangesTheQuestionOrTheAccounts() async {
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(), kinds: [.codex],
                                       detections: [.codex: engineFound])
        await harness.model.loadSavedState()
        let question = harness.model.pendingDiscovery

        let found = await harness.model.discoverAgents(.everything)

        #expect(found.map(\.id) == ["provider:codex"])
        #expect(harness.model.pendingDiscovery == question)
        #expect(harness.model.pendingDiscoveryScope == .firstLaunch)
        #expect(harness.model.accounts.isEmpty)
    }

    @Test func aNotOnboardedUserIsAskedNothingAfterLoading() async {
        let storage = InMemoryAppStorage(accounts: [codex], settings: AppSettings())
        let harness = DiscoveryHarness(storage: storage, kinds: [.codex, .geminiApp],
                                       detections: [.geminiApp: engineFound])

        await harness.model.loadSavedState()

        #expect(harness.model.pendingDiscovery.isEmpty)
        #expect(harness.model.pendingDiscoveryScope == nil)
        #expect(harness.model.settings.providersNotYetOffered.contains(.geminiApp))
    }

    @Test func aDemoModelIsAskedNothingAfterLoading() async {
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(accounts: [codex], settings: onboardedSettings(unofferedKinds: [.geminiApp])),
                                       kinds: [.codex, .geminiApp], detections: [.geminiApp: engineFound], isDemo: true)

        await harness.model.loadSavedState()

        #expect(harness.model.pendingDiscovery.isEmpty)
        #expect(harness.model.pendingDiscoveryScope == nil)
    }

    @Test func aDemoModelNeverLooksAtTheTemplatesOfThisMac() async {
        let harness = DiscoveryHarness(storage: InMemoryAppStorage(), kinds: [.codex],
                                       detections: [.codex: engineFound], isDemo: true)
        harness.installApplication("Cursor.app")

        let found = await harness.model.discoverAgents(.everything)

        #expect(found.map(\.id) == ["provider:codex"])
    }

    @Test func setDemoDiscoveryFillsTheQuestionOnlyInDemoMode() {
        let agent = DiscoveredAgent(source: .provider(.geminiApp), detail: "Demo data.")
        let demo = DiscoveryHarness(storage: InMemoryAppStorage(), isDemo: true)
        let live = DiscoveryHarness(storage: InMemoryAppStorage())

        demo.model.setDemoDiscovery([agent], scope: .newSinceLastOffer)
        live.model.setDemoDiscovery([agent], scope: .newSinceLastOffer)

        #expect(demo.model.pendingDiscovery == [agent])
        #expect(demo.model.pendingDiscoveryScope == .newSinceLastOffer)
        #expect(live.model.pendingDiscovery.isEmpty)
        #expect(live.model.pendingDiscoveryScope == nil)
    }

    @Test func aFoundAgentIsDescribedByItsProviderOrTemplate() {
        let provider = DiscoveredAgent(source: .provider(.claudeCode), detail: "Signed in.")
        let template = DiscoveredAgent(source: .template(AgentTemplateCatalog.cursor), detail: "Cursor is installed.")

        #expect(provider.id == "provider:claudeCode")
        #expect(provider.displayName == "Claude Code")
        #expect(provider.isReadAutomatically)
        #expect(template.id == "template:cursor")
        #expect(template.displayName == "Cursor")
        #expect(!template.isReadAutomatically)
    }
}
