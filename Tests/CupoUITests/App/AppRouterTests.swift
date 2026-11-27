import Foundation
import Testing
import CupoCore
@testable import CupoUI

@MainActor
@Suite("App router")
struct AppRouterTests {
    private let codex = AgentAccount(name: "Codex", provider: .codex, sortIndex: 0)
    private let secondCodex = AgentAccount(name: "Codex 2", provider: .codex, sortIndex: 1)
    private let gemini = AgentAccount(name: "Gemini CLI", provider: .geminiCLI, sortIndex: 2)

    @Test("A new router shows the Overview with nothing presented")
    func initialState() {
        let router = AppRouter()
        #expect(router.selection == .overview)
        #expect(router.editor == nil)
        #expect(router.deletionRequest == nil)
        #expect(router.isWelcomePresented == false)
        #expect(router.requestedSettingsTab == nil)
    }

    @Test("showAgent selects that agent")
    func showAgent() {
        let router = AppRouter()
        router.showAgent(codex.id)
        #expect(router.selection == .agent(codex.id))
    }

    @Test("presentAdd and presentEdit open the editor in the matching mode")
    func editor() {
        let router = AppRouter()
        router.presentAdd()
        #expect(router.editor == .add)
        router.presentEdit(codex.id)
        #expect(router.editor == .edit(codex.id))
        #expect(router.editor != .add)
    }

    @Test("Each editor mode is its own identity")
    func editorIdentity() {
        #expect(EditorMode.add.id == .add)
        #expect(EditorMode.edit(codex.id).id == .edit(codex.id))
        #expect(EditorMode.edit(codex.id).id != .edit(secondCodex.id))
    }

    @Test("requestDelete records the agents; an empty request is ignored")
    func deletion() {
        let router = AppRouter()
        router.requestDelete([codex.id, secondCodex.id])
        #expect(router.deletionRequest == [codex.id, secondCodex.id])
        router.requestDelete([])
        #expect(router.deletionRequest == [codex.id, secondCodex.id])
    }

    @Test("Applying the Overview route resets the selection and opens the welcome sheet only when onboarding is unfinished")
    func overviewRoute() {
        let router = AppRouter()
        router.showAgent(codex.id)
        router.apply(.overview, accounts: [codex], hasCompletedOnboarding: true)
        #expect(router.selection == .overview)
        #expect(router.isWelcomePresented == false)

        router.apply(.overview, accounts: [codex], hasCompletedOnboarding: false)
        #expect(router.isWelcomePresented)
    }

    @Test("agent:<kind> selects the first account of that kind in the list order")
    func agentRoute() {
        let router = AppRouter()
        router.apply(.agent(.codex), accounts: [gemini, codex, secondCodex], hasCompletedOnboarding: true)
        #expect(router.selection == .agent(codex.id))
    }

    @Test("agent:<kind> without such an account falls back to the Overview")
    func agentRouteWithoutAccount() {
        let router = AppRouter()
        router.apply(.agent(.codex), accounts: [gemini], hasCompletedOnboarding: true)
        #expect(router.selection == .overview)
    }

    @Test("edit:<kind> opens the editor for the first account of that kind, or nothing when there is none")
    func editRoute() {
        let router = AppRouter()
        router.apply(.edit(.codex), accounts: [codex, secondCodex], hasCompletedOnboarding: true)
        #expect(router.editor == .edit(codex.id))

        let empty = AppRouter()
        empty.apply(.edit(.codex), accounts: [gemini], hasCompletedOnboarding: true)
        #expect(empty.editor == nil)
    }

    @Test("The add route opens the add editor")
    func addRoute() {
        let router = AppRouter()
        router.apply(.add, accounts: [], hasCompletedOnboarding: true)
        #expect(router.editor == .add)
    }

    @Test("The welcome route opens the welcome sheet even after onboarding")
    func welcomeRoute() {
        let router = AppRouter()
        router.apply(.welcome, accounts: [], hasCompletedOnboarding: true)
        #expect(router.isWelcomePresented)
    }

    @Test("The settings route records the requested tab, and the menu bar and gallery routes leave the main window alone")
    func settingsAndPreviewRoutes() {
        let router = AppRouter()
        router.apply(.settings(tab: "privacy"), accounts: [], hasCompletedOnboarding: true)
        #expect(router.requestedSettingsTab == "privacy")

        router.apply(.menubar, accounts: [codex], hasCompletedOnboarding: true)
        router.apply(.gallery, accounts: [codex], hasCompletedOnboarding: true)
        #expect(router.selection == .overview)
        #expect(router.editor == nil)
    }

    @Test("A sheet is presented while the editor or the welcome sheet is open, and not otherwise")
    func sheetPresented() {
        let router = AppRouter()
        #expect(router.isSheetPresented == false)
        router.presentAdd()
        #expect(router.isSheetPresented)
        router.editor = nil
        #expect(router.isSheetPresented == false)
        router.isWelcomePresented = true
        #expect(router.isSheetPresented)
    }
}
