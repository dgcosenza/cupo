import CupoCore

/// The agents that the sheets of the demo routes show: `--show welcome` and `--show new-agents`. They are synthetic and are
/// never read from this Mac. Each list has an agent read automatically and one tracked by hand, so both groups are shown.
enum DemoDiscovery {
    /// The first-launch question: three agents read automatically and two tracked by hand.
    static let firstLaunch: [DiscoveredAgent] = [
        DiscoveredAgent(source: .provider(.claudeCode), detail: "Signed in — credentials found in the keychain."),
        DiscoveredAgent(source: .provider(.codex), detail: "Signed in — credentials found in ~/.codex."),
        DiscoveredAgent(source: .provider(.gitHubCopilot),
                        detail: "The GitHub CLI is installed. Cupo asks it for your sign-in when it reads Copilot."),
        DiscoveredAgent(source: .template(AgentTemplateCatalog.windsurf), detail: "Windsurf is installed."),
        DiscoveredAgent(source: .template(AgentTemplateCatalog.qwenCode), detail: "The qwen command is installed."),
    ]

    /// The question about new agents: one agent read automatically and one tracked by hand.
    static let newAgents: [DiscoveredAgent] = [
        DiscoveredAgent(source: .provider(.gitHubCopilot),
                        detail: "The GitHub CLI is installed. Cupo asks it for your sign-in when it reads Copilot."),
        DiscoveredAgent(source: .template(AgentTemplateCatalog.windsurf), detail: "Windsurf is installed."),
    ]

    /// What "Agents on This Mac" finds on the `--show scan` route. Demo mode looks at nothing on this Mac, so these are the agents
    /// the demo accounts do not track: one read automatically and one tracked by hand.
    static let scan: [DiscoveredAgent] = [
        DiscoveredAgent(source: .provider(.gitHubCopilot),
                        detail: "The GitHub CLI is installed. Cupo asks it for your sign-in when it reads Copilot."),
        DiscoveredAgent(source: .template(AgentTemplateCatalog.kiro), detail: "Kiro is installed."),
    ]
}
