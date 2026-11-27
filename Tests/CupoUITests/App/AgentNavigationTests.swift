import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Sidebar agent navigation")
struct AgentNavigationTests {
    private let first = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    private let second = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    private let third = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!

    private var accounts: [AgentAccount] {
        [
            AgentAccount(id: first, name: "One", provider: .codex),
            AgentAccount(id: second, name: "Two", provider: .claudeCode),
            AgentAccount(id: third, name: "Three", provider: .grokBot),
        ]
    }

    @Test func fromTheOverviewForwardGoesToTheFirstAgent() {
        #expect(AgentNavigation.destination(in: accounts, from: .overview, step: 1) == first)
    }

    @Test func fromTheOverviewBackGoesToTheLastAgent() {
        #expect(AgentNavigation.destination(in: accounts, from: .overview, step: -1) == third)
    }

    @Test func forwardAndBackMoveOneAgent() {
        #expect(AgentNavigation.destination(in: accounts, from: .agent(first), step: 1) == second)
        #expect(AgentNavigation.destination(in: accounts, from: .agent(second), step: -1) == first)
    }

    @Test func theEndsWrapAround() {
        #expect(AgentNavigation.destination(in: accounts, from: .agent(third), step: 1) == first)
        #expect(AgentNavigation.destination(in: accounts, from: .agent(first), step: -1) == third)
    }

    @Test func aSelectionThatIsNoLongerInTheListStartsAtTheRightEnd() {
        #expect(AgentNavigation.destination(in: accounts, from: .agent(UUID()), step: 1) == first)
        #expect(AgentNavigation.destination(in: accounts, from: .agent(UUID()), step: -1) == third)
    }

    @Test func anEmptyListAndAZeroStepHaveNoDestination() {
        #expect(AgentNavigation.destination(in: [], from: .overview, step: 1) == nil)
        #expect(AgentNavigation.destination(in: accounts, from: .agent(first), step: 0) == nil)
    }

    @Test func aLargerStepSkipsAgentsAndWraps() {
        #expect(AgentNavigation.destination(in: accounts, from: .agent(first), step: 2) == third)
        #expect(AgentNavigation.destination(in: accounts, from: .agent(third), step: 2) == second)
    }
}
