import Testing
import CupoCore
@testable import CupoUI

@Suite("Delete confirmation title")
struct DeletionPromptTests {
    @Test("One agent is named in the title")
    func oneAgent() {
        let codex = AgentAccount(name: "Codex", provider: .codex)
        #expect(DeletionPrompt.title(for: [codex]) == "Delete “Codex”?")
    }

    @Test("Several agents are counted")
    func severalAgents() {
        let codex = AgentAccount(name: "Codex", provider: .codex)
        let claude = AgentAccount(name: "Claude Code", provider: .claudeCode)
        #expect(DeletionPrompt.title(for: [codex, claude]) == "Delete 2 agents?")
    }

    @Test("An agent that no longer exists gets a neutral title")
    func missingAgent() {
        #expect(DeletionPrompt.title(for: []) == "Delete this agent?")
    }
}
