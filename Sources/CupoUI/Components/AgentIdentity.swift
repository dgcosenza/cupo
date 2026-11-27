import Foundation
import CupoCore

/// What the interface shows for one agent: its name, vendor, icon, tint and the page that shows its limits. An account made
/// from an agent template takes the template’s identity, and any other account takes its provider’s. Every surface reads
/// these values from here, so a template-based account looks the same wherever it appears.
struct AgentIdentity: Equatable {
    /// The name the agent is known by: the template’s or the provider’s.
    let displayName: String
    /// The company or project that makes the agent.
    let vendor: String
    /// Bundle identifiers of installed applications whose icon represents the agent, in preference order.
    let bundleIdentifiers: [String]
    /// The SF Symbol drawn when no application icon can be borrowed.
    let fallbackSymbol: String
    /// A drawn mark shown in place of the fallback symbol, when the vendor declares one.
    let mark: AgentMark?
    /// The default tint, as `#RRGGBB`.
    let tintHex: String
    /// The page that shows the agent’s limits, when there is one.
    let usagePageURL: URL?
    /// The windows the agent has, as a short list of their titles, for a row that summarizes an agent.
    let windowSummary: String
    /// The template the agent was made from, or `nil` for a provider or a custom agent.
    let template: AgentTemplate?

    /// The identity of `account`. Only a hand-maintained account can have been made from a template, so any other account takes
    /// its provider’s identity, and so does a template identifier the catalog no longer holds.
    static func make(for account: AgentAccount) -> AgentIdentity {
        guard account.provider == .manual,
              let identifier = account.setting(ProviderSettingKey.templateID),
              let template = AgentTemplateCatalog.template(id: identifier) else {
            return make(kind: account.provider)
        }
        return make(template: template)
    }

    /// The identity of an agent made from `template`.
    static func make(template: AgentTemplate) -> AgentIdentity {
        AgentIdentity(
            displayName: template.displayName,
            vendor: template.vendor,
            bundleIdentifiers: template.appBundleIdentifiers,
            fallbackSymbol: template.fallbackSymbol,
            mark: nil,
            tintHex: template.tintHex,
            usagePageURL: template.usagePageURL,
            windowSummary: template.windows.map(\.title).joined(separator: " · "),
            template: template
        )
    }

    /// The identity of a provider kind, from its catalog descriptor.
    static func make(kind: ProviderKind) -> AgentIdentity {
        let descriptor = ProviderCatalog.descriptor(for: kind)
        return AgentIdentity(
            displayName: descriptor.displayName,
            vendor: descriptor.vendor,
            bundleIdentifiers: descriptor.appBundleIdentifiers,
            fallbackSymbol: descriptor.fallbackSymbol,
            mark: descriptor.mark,
            tintHex: descriptor.tintHex,
            usagePageURL: descriptor.usagePageURL,
            windowSummary: descriptor.windowSummary,
            template: nil
        )
    }
}
