import CoreGraphics
import Foundation
import Testing
import CupoCore
@testable import CupoUI

@MainActor
@Suite("Update Usage navigation, command and launch route")
struct UpdateUsageRouteTests {
    private let gemini = AgentAccount(name: "Gemini", provider: .geminiApp, sortIndex: 0)
    private let custom = AgentAccount(name: "Custom Agent", provider: .manual, sortIndex: 1)
    private let codex = AgentAccount(name: "Codex", provider: .codex, sortIndex: 2)

    @Test("Presenting Update Usage opens the sheet for that agent, and it counts as a sheet")
    func presentation() {
        let router = AppRouter()
        #expect(router.usageUpdate == nil)
        router.presentUsageUpdate(gemini.id)
        #expect(router.usageUpdate?.accountID == gemini.id)
        #expect(router.isSheetPresented)

        router.usageUpdate = nil
        #expect(router.isSheetPresented == false)
    }

    @Test("Each agent's Update Usage request is its own identity")
    func requestIdentity() {
        #expect(UsageUpdateRequest(accountID: gemini.id).id == gemini.id)
        #expect(UsageUpdateRequest(accountID: gemini.id) != UsageUpdateRequest(accountID: custom.id))
    }

    @Test("The update route opens the sheet for the first hand-maintained agent of that kind")
    func updateRoute() {
        let router = AppRouter()
        router.apply(.update(.geminiApp), accounts: [codex, gemini], hasCompletedOnboarding: true)
        #expect(router.usageUpdate?.accountID == gemini.id)

        let manual = AppRouter()
        manual.apply(.update(.manual), accounts: [codex, custom], hasCompletedOnboarding: true)
        #expect(manual.usageUpdate?.accountID == custom.id)
    }

    @Test("The update route does nothing for an agent that is read automatically, or when there is no such agent")
    func updateRouteRefusesOthers() {
        let codexRoute = AppRouter()
        codexRoute.apply(.update(.codex), accounts: [codex], hasCompletedOnboarding: true)
        #expect(codexRoute.usageUpdate == nil)

        let missing = AppRouter()
        missing.apply(.update(.geminiApp), accounts: [codex], hasCompletedOnboarding: true)
        #expect(missing.usageUpdate == nil)
    }

    @Test("Update Usage is available only for a hand-maintained agent in focus, and never beneath a sheet")
    func commandAvailability() {
        let handMaintained = AgentFocus(id: gemini.id, isEnabled: true, isManuallyTracked: true)
        let automatic = AgentFocus(id: codex.id, isEnabled: true)
        #expect(CommandAvailability.isUpdateUsageEnabled(focus: handMaintained, isSheetPresented: false))
        #expect(CommandAvailability.isUpdateUsageEnabled(focus: automatic, isSheetPresented: false) == false)
        #expect(CommandAvailability.isUpdateUsageEnabled(focus: nil, isSheetPresented: false) == false)
        #expect(CommandAvailability.isUpdateUsageEnabled(focus: handMaintained, isSheetPresented: true) == false)
    }

    @Test("An agent focus is not hand-maintained unless it says so")
    func focusDefault() {
        #expect(AgentFocus(id: codex.id, isEnabled: true).isManuallyTracked == false)
    }

    @Test("--show update:<kind> names a provider kind, and an unknown one is reported")
    func launchRoute() {
        let options = LaunchOptions.parse(arguments: ["--show", "update:geminiApp"], environment: [:])
        #expect(options.route == .update(.geminiApp))
        #expect(options.problems.isEmpty)

        let unknown = LaunchOptions.parse(arguments: ["--show", "update:nope"], environment: [:])
        #expect(unknown.route == .overview)
        #expect(unknown.problems == ["Unknown agent \"nope\" for --show update:<kind>."])
    }
}
