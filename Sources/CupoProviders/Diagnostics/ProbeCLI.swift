import Foundation
import CupoCore

/// What `cupo-probe` writes and how it ends.
public struct ProbeOutput: Sendable, Equatable {
    /// The report, or the help text.
    public var standardOutput: String
    /// The usage error with the usage text. Empty otherwise.
    public var standardError: String
    /// `0` for a report or the help text, `2` for a wrong command line.
    public var exitCode: Int32
}

/// The `cupo-probe` command: reads the arguments, checks the providers, counts their tokens or lists the agents found, and renders the report.
public enum ProbeCLI {
    /// Runs the command against the app’s real providers, token logs and environment. `progress` receives one line for each
    /// call of a token count as it is made, so a long count shows that it is working.
    public static func execute(
        arguments: [String],
        progress: @escaping @Sendable (String) -> Void = { _ in }
    ) async -> ProbeOutput {
        await execute(arguments: arguments, registry: LiveProviders.registry(), tokenLogs: LiveProviders.tokenLogs(),
                      environment: .live(), progress: progress, makeCounter: inMemoryLedger)
    }

    /// Runs the command against `registry` and `environment`, with the live token logs. A wrong command line exits with 2 and checks nothing.
    public static func execute(
        arguments: [String],
        registry: ProviderRegistry,
        environment: ProviderEnvironment
    ) async -> ProbeOutput {
        await execute(arguments: arguments, registry: registry, tokenLogs: LiveProviders.tokenLogs(),
                      environment: environment, progress: { _ in }, makeCounter: inMemoryLedger)
    }

    /// The whole command with every dependency given: the providers, the token logs, the environment, the counter that each
    /// token count uses and the sink of its progress lines.
    static func execute(
        arguments: [String],
        registry: ProviderRegistry,
        tokenLogs: TokenLogRegistry,
        environment: ProviderEnvironment,
        progress: @escaping @Sendable (String) -> Void,
        makeCounter: @escaping @Sendable (ProviderEnvironment) -> any TokenCounter
    ) async -> ProbeOutput {
        switch ProbeArguments.parse(arguments, tokenKinds: tokenLogs.kinds) {
        case .help:
            return ProbeOutput(standardOutput: ProbeArguments.usage + "\n", standardError: "", exitCode: 0)
        case .invalid(let problem):
            // The problem names the argument the user typed, which may itself carry a token-shaped value.
            let error = SecretRedactor.redact("cupo-probe: \(problem)\n\n\(ProbeArguments.usage)\n")
            return ProbeOutput(standardOutput: "", standardError: error, exitCode: 2)
        case .probe(let options):
            // By default every provider is checked except the hand-maintained agents: their windows are typed in, so there is
            // nothing on this Mac to read. Naming one of them still checks it.
            let kinds = options.kinds ?? registry.kinds.filter { !ProviderCatalog.descriptor(for: $0).isManuallyTracked }
            let entries = await ProbeRunner.run(kinds: kinds, registry: registry, environment: environment)
            let report = options.json
                ? ProbeFormatter.json(entries, showAccount: options.showAccount)
                : ProbeFormatter.text(entries, now: environment.now(), showAccount: options.showAccount)
            return ProbeOutput(standardOutput: report, standardError: "", exitCode: 0)
        case .tokens(let options):
            let kinds = options.kinds ?? tokenLogs.kinds
            let entries = await ProbeTokenRunner.run(kinds: kinds, readers: tokenLogs, environment: environment,
                                                     makeCounter: makeCounter, progress: progress)
            let report = options.json ? ProbeTokenFormatter.json(entries) : ProbeTokenFormatter.text(entries)
            return ProbeOutput(standardOutput: report, standardError: "", exitCode: 0)
        case .scan(let json):
            // A scan asks each provider whether it is detected and each template whether its files exist, so nothing is read and nothing is added.
            let report = await ProbeScan.run(registry: registry, environment: environment)
            let text = json ? ProbeScanFormatter.json(report) : ProbeScanFormatter.text(report)
            return ProbeOutput(standardOutput: text, standardError: "", exitCode: 0)
        }
    }

    /// The counter of the probe: the app’s token ledger over an in-memory storage, so a count never writes to Cupo’s data folder.
    /// A stored closure, so that it is `@Sendable` and can be handed to the counting task without a warning.
    static let inMemoryLedger: @Sendable (ProviderEnvironment) -> any TokenCounter = { environment in
        TokenLedger(storage: InMemoryAppStorage(), environment: environment)
    }
}
