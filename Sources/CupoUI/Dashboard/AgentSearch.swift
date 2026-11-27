import Foundation
import CupoCore

/// The filter behind the sidebar’s search field. Matching ignores case and accents, so "code" finds "Código" and
/// "Copilot" finds an agent by its vendor as well as its name.
enum AgentSearch {
    /// The accounts that match `query`, in their saved order. A blank query keeps every account.
    static func filter(_ accounts: [AgentAccount], query: String) -> [AgentAccount] {
        let needle = normalized(query)
        guard !needle.isEmpty else { return accounts }
        return accounts.filter { matches($0, needle: needle) }
    }

    /// Whether `account` matches `query` by its name, its provider’s name or its vendor.
    static func matches(_ account: AgentAccount, query: String) -> Bool {
        let needle = normalized(query)
        guard !needle.isEmpty else { return true }
        return matches(account, needle: needle)
    }

    private static func matches(_ account: AgentAccount, needle: String) -> Bool {
        let descriptor = ProviderCatalog.descriptor(for: account.provider)
        let fields = [account.name, descriptor.displayName, descriptor.vendor]
        return fields.contains { normalized($0).contains(needle) }
    }

    /// Case- and accent-insensitive text, with leading and trailing whitespace removed.
    static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}
