import Foundation

/// An agent found on this Mac that the user has not added (E4.1). Discovery produces these as questions for the user:
/// nothing is added until the user chooses them.
public struct DiscoveredAgent: Identifiable, Hashable, Sendable {
    /// How the agent is tracked once it is added: read automatically by its provider, or tracked by hand from a template.
    public enum Source: Hashable, Sendable {
        case provider(ProviderKind)
        case template(AgentTemplate)
    }

    /// The provider or the template that stands for the agent.
    public let source: Source
    /// One sentence saying what was found, e.g. "Signed in — credentials found in the keychain." or "Cursor is installed."
    public let detail: String

    /// Creates the discovered agent for `source`, with the sentence `detail` that says what was found.
    public init(source: Source, detail: String) {
        self.source = source
        self.detail = detail
    }

    /// A stable identifier: `provider:claudeCode` for a provider, `template:cursor` for a template.
    public var id: String {
        switch source {
        case .provider(let kind): return "provider:\(kind.rawValue)"
        case .template(let template): return "template:\(template.id)"
        }
    }

    /// The name the agent is shown with: the provider’s display name, or the template’s.
    public var displayName: String {
        switch source {
        case .provider(let kind): return ProviderCatalog.descriptor(for: kind).displayName
        case .template(let template): return template.displayName
        }
    }

    /// `true` when a provider reads the agent’s usage; `false` when the user tracks it by hand.
    public var isReadAutomatically: Bool {
        if case .provider = source { return true }
        return false
    }
}

/// Which agents a discovery looks for (E4.1).
public enum DiscoveryScope: Sendable {
    /// Every agent detected. The welcome sheet asks about them on the first launch.
    case firstLaunch
    /// Only the provider kinds and templates the user was never offered: the agents that an updated app adds.
    case newSinceLastOffer
    /// Every agent detected that has no account yet. Used by "Scan for Agents…".
    case everything
}
