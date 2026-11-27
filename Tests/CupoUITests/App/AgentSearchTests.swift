import Testing
import CupoCore
@testable import CupoUI

@Suite("Sidebar agent search")
struct AgentSearchTests {
    private let codex = AgentAccount(name: "Codex Work", provider: .codex)
    private let claude = AgentAccount(name: "Claude Code", provider: .claudeCode)
    private let copilot = AgentAccount(name: "GitHub Copilot", provider: .gitHubCopilot)
    private let custom = AgentAccount(name: "Código personal", provider: .manual)

    private var accounts: [AgentAccount] { [codex, claude, copilot, custom] }

    @Test func aBlankQueryKeepsEveryAgentInOrder() {
        #expect(AgentSearch.filter(accounts, query: "") == accounts)
        #expect(AgentSearch.filter(accounts, query: "   ") == accounts)
    }

    @Test func theNameMatchesWithoutCaseOrAccents() {
        #expect(AgentSearch.filter(accounts, query: "codigo") == [custom])
        #expect(AgentSearch.filter(accounts, query: "CÓDIGO") == [custom])
        #expect(AgentSearch.filter(accounts, query: "code") == [codex, claude])
    }

    @Test func theVendorMatchesToo() {
        #expect(AgentSearch.filter(accounts, query: "anthropic") == [claude])
        #expect(AgentSearch.filter(accounts, query: "github") == [copilot])
        #expect(AgentSearch.filter(accounts, query: "openai") == [codex])
    }

    @Test func aQueryThatMatchesNothingGivesAnEmptyList() {
        #expect(AgentSearch.filter(accounts, query: "gemini").isEmpty)
    }

    @Test func whitespaceAroundTheQueryIsIgnored() {
        #expect(AgentSearch.filter(accounts, query: "  claude  ") == [claude])
    }

    @Test func matchingOneAccountAgreesWithTheFilter() {
        for account in accounts {
            #expect(AgentSearch.matches(account, query: account.name))
        }
        #expect(AgentSearch.matches(codex, query: "openai"))
        #expect(!AgentSearch.matches(codex, query: "anthropic"))
    }
}
