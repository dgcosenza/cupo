import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Pinned menu bar agent")
struct MenuBarChoiceTests {
    private let first = UUID()
    private let second = UUID()

    /// An agent with a fixed creation time, so that no test reads the system clock.
    private func agent(_ name: String, _ provider: ProviderKind, enabled: Bool, order: Int) -> AgentAccount {
        AgentAccount(name: name, provider: provider, isEnabled: enabled, createdAt: Date(timeIntervalSince1970: 0),
                     sortIndex: order)
    }

    @Test("A pinned agent that is offered is the one the picker shows")
    func pinnedExists() {
        #expect(MenuBarChoice.chosen(second, among: [first, second]) == second)
    }

    @Test("Without a pinned agent nothing is chosen, so no other agent is stored for the user")
    func noPinChoosesNothing() {
        #expect(MenuBarChoice.chosen(nil, among: [first, second]) == nil)
    }

    @Test("A pinned agent that was deleted or paused is not replaced by another agent")
    func missingPinIsNotReplaced() {
        #expect(MenuBarChoice.chosen(UUID(), among: [first, second]) == nil)
        #expect(MenuBarChoice.chosen(first, among: [second]) == nil)
    }

    @Test("With no agents there is nothing to choose")
    func noAgents() {
        #expect(MenuBarChoice.chosen(nil, among: []) == nil)
        #expect(MenuBarChoice.chosen(first, among: []) == nil)
    }

    @Test("Only enabled agents are offered, in the order they are listed")
    func offersEnabledAgentsOnly() {
        let codex = agent("Codex", .codex, enabled: true, order: 0)
        let claude = agent("Claude Code", .claudeCode, enabled: false, order: 1)
        let grok = agent("Grok Build", .grokBuild, enabled: true, order: 2)
        #expect(MenuBarChoice.offered([codex, claude, grok]) == [codex, grok])
        #expect(MenuBarChoice.offered([claude]).isEmpty)
    }

    @Test("A pinned agent that is disabled is not offered, so the picker shows that none is chosen")
    func disabledPinIsNotOffered() {
        let claude = agent("Claude Code", .claudeCode, enabled: false, order: 0)
        let codex = agent("Codex", .codex, enabled: true, order: 1)
        let offered = MenuBarChoice.offered([claude, codex]).map(\.id)
        #expect(MenuBarChoice.chosen(claude.id, among: offered) == nil)
    }
}
