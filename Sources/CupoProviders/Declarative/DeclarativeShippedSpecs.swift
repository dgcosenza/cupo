import Foundation
import CupoCore

public extension DeclarativeProvider {
    /// All declarative providers shipped in this build. The original nine stay first; every other
    /// checked-in schema-1 definition follows, in definition-id order.
    static let shippedSpecs: [ShippedSpec] = DeclarativeEmbeddedDefinitions.specs

    /// Creates every shipped declarative provider. Throws if an embedded definition is invalid.
    static func shippedProviders() throws -> [DeclarativeProvider] {
        try shippedSpecs.map { try DeclarativeProvider(spec: $0) }
    }

    /// Creates every shipped declarative provider, skipping any embedded definition that cannot be parsed.
    /// Embedded definitions are validated by tests, so skipping should never happen in a correct build.
    static func shippedProvidersSafe() -> [DeclarativeProvider] {
        shippedSpecs.compactMap { try? DeclarativeProvider(spec: $0) }
    }
}
