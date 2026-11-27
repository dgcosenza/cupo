import Foundation
import CupoCore

/// What one provider check found: its detection, and either the reading it returned or the error it raised.
struct ProbeEntry: Sendable {
    let kind: ProviderKind
    /// The provider’s display name from the catalog.
    let name: String
    let detection: DetectionResult
    let outcome: Result<ProviderReading, ProviderError>
}

/// Checks providers the way the app does: `detect`, then `fetchUsage` for a default account.
enum ProbeRunner {
    /// The checks of `kinds`, in the order given. Each provider starts only after the previous one has finished.
    static func run(
        kinds: [ProviderKind],
        registry: ProviderRegistry,
        environment: ProviderEnvironment
    ) async -> [ProbeEntry] {
        var entries: [ProbeEntry] = []
        for kind in kinds {
            entries.append(await check(kind, registry: registry, environment: environment))
        }
        return entries
    }

    /// The sentence for a kind that has no provider in the registry. Shared by the check and the `--scan` listing.
    static var noReaderSentence: String {
        String(localized: "Cupo has no reader for this type of agent.")
    }

    /// One check. A kind without a registered provider is reported as unavailable rather than skipped.
    private static func check(
        _ kind: ProviderKind,
        registry: ProviderRegistry,
        environment: ProviderEnvironment
    ) async -> ProbeEntry {
        let name = ProviderCatalog.descriptor(for: kind).displayName
        guard let provider = registry.provider(for: kind) else {
            let message = noReaderSentence
            return ProbeEntry(kind: kind, name: name, detection: .notFound(message),
                              outcome: .failure(.unavailable(message)))
        }
        let detection = await provider.detect(in: environment)
        let account = AccountFactory.makeAccount(kind: kind, existing: [], now: environment.now())
        let outcome = await fetch(provider, account: account, environment: environment)
        return ProbeEntry(kind: kind, name: name, detection: detection, outcome: outcome)
    }

    /// The reading or the error of one fetch. Providers throw only `ProviderError`; anything else is reported
    /// with the same sentence the app uses for it.
    private static func fetch(
        _ provider: any UsageProvider,
        account: AgentAccount,
        environment: ProviderEnvironment
    ) async -> Result<ProviderReading, ProviderError> {
        do {
            return .success(try await provider.fetchUsage(for: account, in: environment))
        } catch let error as ProviderError {
            return .failure(error)
        } catch {
            return .failure(.invalidResponse(String(localized: "Unexpected error.")))
        }
    }
}
