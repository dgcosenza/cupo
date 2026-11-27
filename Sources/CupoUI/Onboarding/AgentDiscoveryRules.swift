import Foundation
import CupoCore

/// The rules of the discovery sheets: which agents form each group, which ones stay ticked, what the buttons say and
/// what a scan reports. Kept apart from the views so that the rules can be tested.
enum AgentDiscoveryRules {
    /// The agents read automatically, then the agents tracked by hand, each group in the order it was given.
    static func groups(_ agents: [DiscoveredAgent]) -> (readAutomatically: [DiscoveredAgent], trackedByHand: [DiscoveredAgent]) {
        (agents.filter(\.isReadAutomatically), agents.filter { !$0.isReadAutomatically })
    }

    /// The agents that stay ticked: every agent except those whose identifier the user unticked, in the order of the list.
    static func chosen(_ agents: [DiscoveredAgent], unticked: Set<String>) -> [DiscoveredAgent] {
        agents.filter { !unticked.contains($0.id) }
    }

    /// "Add Agent" for one agent and "Add Agents" for more.
    static func addTitle(count: Int) -> String {
        count == 1 ? String(localized: "Add Agent") : String(localized: "Add Agents")
    }

    /// The default button of the welcome sheet: "Track Selected" while an agent is ticked, otherwise "Get Started".
    static func welcomeDefaultTitle(chosenCount: Int) -> String {
        chosenCount > 0 ? String(localized: "Track Selected") : String(localized: "Get Started")
    }

    /// What the scan reports once detection has finished: the agents found, or nothing new to track.
    static func scanOutcome(_ found: [DiscoveredAgent]) -> AgentScanOutcome {
        found.isEmpty ? .alreadyTracked : .found(found)
    }
}

/// The result of "Scan for Agents…": the agents found that have no account, or nothing new.
enum AgentScanOutcome: Equatable {
    case found([DiscoveredAgent])
    case alreadyTracked
}
