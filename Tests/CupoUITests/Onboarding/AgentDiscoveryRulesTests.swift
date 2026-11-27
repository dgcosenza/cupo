import Testing
import CupoCore
@testable import CupoUI

@Suite("The choices of the discovery sheets")
struct AgentDiscoveryRulesTests {
    private let codex = DiscoveredAgent(source: .provider(.codex), detail: "Signed in.")
    private let copilot = DiscoveredAgent(source: .provider(.gitHubCopilot), detail: "The GitHub CLI is installed.")
    private let cursor = DiscoveredAgent(source: .template(AgentTemplateCatalog.cursor), detail: "Cursor is installed.")
    private let windsurf = DiscoveredAgent(source: .template(AgentTemplateCatalog.windsurf), detail: "Windsurf is installed.")

    @Test("The agents read automatically come first, and each group keeps the order it was given")
    func groupsFollowTheReadingKind() {
        let groups = AgentDiscoveryRules.groups([cursor, codex, windsurf, copilot])
        #expect(groups.readAutomatically == [codex, copilot])
        #expect(groups.trackedByHand == [cursor, windsurf])
    }

    @Test("Every agent stays chosen until it is unticked, and the order of the list is kept")
    func chosenFollowsTheTicks() {
        let agents = [codex, cursor, copilot]
        #expect(AgentDiscoveryRules.chosen(agents, unticked: []) == agents)
        #expect(AgentDiscoveryRules.chosen(agents, unticked: [cursor.id]) == [codex, copilot])
        #expect(AgentDiscoveryRules.chosen(agents, unticked: Set(agents.map(\.id))).isEmpty)
    }

    @Test("A tick for an agent that is not on the list changes nothing")
    func unknownTicksAreIgnored() {
        #expect(AgentDiscoveryRules.chosen([codex], unticked: ["provider:claudeCode"]) == [codex])
    }

    @Test("The add button says Add Agent for one agent and Add Agents for more")
    func addTitle() {
        #expect(AgentDiscoveryRules.addTitle(count: 1) == "Add Agent")
        #expect(AgentDiscoveryRules.addTitle(count: 2) == "Add Agents")
    }

    @Test("The welcome button tracks the ticked agents, and says Get Started when none is ticked")
    func welcomeDefaultTitle() {
        #expect(AgentDiscoveryRules.welcomeDefaultTitle(chosenCount: 3) == "Track Selected")
        #expect(AgentDiscoveryRules.welcomeDefaultTitle(chosenCount: 0) == "Get Started")
    }

    @Test("A scan that finds nothing reports that every agent is already tracked; otherwise it lists what it found")
    func scanOutcome() {
        #expect(AgentDiscoveryRules.scanOutcome([]) == .alreadyTracked)
        #expect(AgentDiscoveryRules.scanOutcome([cursor]) == .found([cursor]))
    }

    @Test("A discovered agent has a stable identifier and says whether it is read automatically")
    func identity() {
        #expect(codex.id == "provider:codex")
        #expect(cursor.id == "template:cursor")
        #expect(codex.isReadAutomatically)
        #expect(cursor.isReadAutomatically == false)
    }
}
