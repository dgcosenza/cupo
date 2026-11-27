import Foundation
import CupoCore

/// How an agent’s icon is drawn: a tile with an SF Symbol, a tile with one of the drawn marks, or the real icon of an
/// installed app.
enum ProviderIconSource: Equatable {
    case tile(symbol: String)
    case mark(AgentMark)
    case application(bundleIdentifier: String)

    /// The source for an account, in this order: the account’s symbol override when that symbol exists; the first
    /// installed app of the provider; the provider’s mark when it declares one; otherwise the provider’s fallback
    /// symbol. The two lookups are injected so the decision can be tested without touching the system.
    static func resolve(symbolOverride: String?, mark: AgentMark?, bundleIdentifiers: [String], fallbackSymbol: String,
                        symbolExists: (String) -> Bool, isInstalled: (String) -> Bool) -> ProviderIconSource {
        if let override = nonBlank(symbolOverride), symbolExists(override) {
            return .tile(symbol: override)
        }
        if let bundleIdentifier = bundleIdentifiers.first(where: isInstalled) {
            return .application(bundleIdentifier: bundleIdentifier)
        }
        if let mark {
            return .mark(mark)
        }
        return .tile(symbol: fallbackSymbol)
    }

    private static func nonBlank(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// The tint of an agent’s icon tile: the account’s override when it is valid `#RRGGBB`, otherwise the provider’s default.
enum ProviderIconTint {
    static func rgb(override: String?, fallback: String) -> HexRGB {
        if let override, let rgb = HexRGB.parse(override) {
            return rgb
        }
        return HexRGB.parse(fallback) ?? neutralFallback
    }

    /// Used only if a catalog tint is ever malformed: the system’s neutral grey.
    static let neutralFallback = HexRGB(red: 142 / 255, green: 142 / 255, blue: 147 / 255)
}
