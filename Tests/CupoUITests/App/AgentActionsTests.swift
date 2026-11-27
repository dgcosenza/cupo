import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoUI

@MainActor
@Suite("Agent actions")
struct AgentActionsTests {
    private let codex = AgentAccount(name: "Codex", provider: .codex)
    private let gemini = AgentAccount(name: "Gemini CLI", provider: .geminiCLI)
    private let paused = AgentAccount(name: "Grok Build", provider: .grokBuild, isEnabled: false)

    /// A model holding the given accounts, over fakes, so that deletion acts on real state.
    private func makeModel(_ accounts: [AgentAccount]) -> AppModel {
        let model = AppModel(
            registry: ProviderRegistry([]),
            storage: InMemoryAppStorage(),
            environment: TestEnvironment.make().environment
        )
        for account in accounts {
            model.addAccount(account)
        }
        return model
    }

    @Test("Refresh All reads the enabled agents in list order and leaves paused ones alone")
    func refreshTargets() {
        #expect(AgentActions.refreshTargets(in: [paused, codex, gemini]) == [codex.id, gemini.id])
    }

    @Test("Refresh All has nothing to read when every agent is paused or there are none")
    func noRefreshTargets() {
        #expect(AgentActions.refreshTargets(in: [paused]).isEmpty)
        #expect(AgentActions.refreshTargets(in: []).isEmpty)
    }

    @Test("Deleting the selected agent deletes it, returns the selection to the Overview and clears the confirmation")
    func deleteSelected() {
        let model = makeModel([codex, gemini])
        let router = AppRouter()
        router.showAgent(codex.id)
        router.requestDelete([codex.id])
        AgentActions(model: model, router: router).confirmDelete([codex.id])
        #expect(model.account(id: codex.id) == nil)
        #expect(model.account(id: gemini.id) != nil)
        #expect(router.selection == .overview)
        #expect(router.deletionRequest == nil)
    }

    @Test("Deleting another agent keeps the selection")
    func deleteOtherKeepsSelection() {
        let model = makeModel([codex, gemini])
        let router = AppRouter()
        router.showAgent(gemini.id)
        AgentActions(model: model, router: router).confirmDelete([codex.id])
        #expect(model.account(id: codex.id) == nil)
        #expect(router.selection == .agent(gemini.id))
    }

    @Test("Deleting the agent being edited closes the editor")
    func deleteEditedClosesEditor() {
        let model = makeModel([codex, gemini])
        let router = AppRouter()
        router.presentEdit(codex.id)
        AgentActions(model: model, router: router).confirmDelete([codex.id])
        #expect(router.editor == nil)
    }

    @Test("Deleting a different agent leaves the editor of the agent being edited open")
    func deleteOtherKeepsEditor() {
        let model = makeModel([codex, gemini])
        let router = AppRouter()
        router.presentEdit(gemini.id)
        AgentActions(model: model, router: router).confirmDelete([codex.id])
        #expect(router.editor == .edit(gemini.id))
    }
}
