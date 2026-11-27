import CupoCore

/// Reads the `cupo-probe` command line: `cupo-probe [--json] [--show-account] [<provider kind> …]` checks the providers,
/// `cupo-probe --tokens [--json] [<provider kind> …]` counts the tokens in their session logs, and `cupo-probe --scan [--json]`
/// lists the agents found on this Mac without checking or adding any of them.
enum ProbeArguments {
    /// What the command line asks for.
    enum Command: Equatable {
        /// Check providers and print the report.
        case probe(Options)
        /// Count the tokens in the session logs and print the counts.
        case tokens(TokenOptions)
        /// List the agents found on this Mac. Nothing is checked and nothing is added.
        case scan(json: Bool)
        /// Print the usage text and succeed.
        case help
        /// The command line is wrong. The message names the first problem.
        case invalid(String)
    }

    /// The choices of one report run.
    struct Options: Equatable {
        /// Print one JSON array instead of the text report.
        var json = false
        /// Include each account’s label, usually an e-mail address, in the report.
        var showAccount = false
        /// The kinds to check, in the order given and without repeats. `nil` checks every registered
        /// provider except the hand-maintained kinds, which are checked only when named.
        var kinds: [ProviderKind]?
    }

    /// The choices of one token count.
    struct TokenOptions: Equatable {
        /// Print one JSON array instead of the text report.
        var json = false
        /// The kinds whose logs are counted, in the order given and without repeats. `nil` counts every kind that has a token-log reader.
        var kinds: [ProviderKind]?
    }

    /// Reads the arguments that follow the program name. The first problem found decides the result. `tokenKinds` are the
    /// kinds that have a token-log reader, the only kinds that `--tokens` can count.
    static func parse(_ arguments: [String], tokenKinds: [ProviderKind] = LiveProviders.tokenLogs().kinds) -> Command {
        var options = Options()
        var kinds: [ProviderKind] = []
        var countsTokens = false
        var scans = false
        for argument in arguments {
            switch argument {
            case "--json":
                options.json = true
            case "--show-account":
                options.showAccount = true
            case "--tokens":
                countsTokens = true
            case "--scan":
                scans = true
            case "-h", "--help":
                return .help
            default:
                if argument.hasPrefix("-") {
                    return .invalid("Unknown option \"\(argument)\".")
                }
                guard let kind = ProviderKind(rawValue: argument) else {
                    return .invalid("Unknown provider kind \"\(argument)\".")
                }
                if !kinds.contains(kind) {
                    kinds.append(kind)
                }
            }
        }
        if scans {
            return scanCommand(json: options.json, showAccount: options.showAccount, countsTokens: countsTokens, kinds: kinds)
        }
        if countsTokens {
            return tokenCommand(json: options.json, showAccount: options.showAccount, kinds: kinds, tokenKinds: tokenKinds)
        }
        if !kinds.isEmpty {
            options.kinds = kinds
        }
        return .probe(options)
    }

    /// The `--tokens` command line, or the problem with it. An account label has no meaning in a token count, and only a
    /// kind with a token-log reader has logs to count.
    private static func tokenCommand(json: Bool, showAccount: Bool, kinds: [ProviderKind], tokenKinds: [ProviderKind]) -> Command {
        if showAccount {
            return .invalid("--show-account does not apply to --tokens.")
        }
        if let unsupported = kinds.first(where: { !tokenKinds.contains($0) }) {
            return .invalid("Cupo reads no token logs for \"\(unsupported.rawValue)\".")
        }
        return .tokens(TokenOptions(json: json, kinds: kinds.isEmpty ? nil : kinds))
    }

    /// The `--scan` command line, or the problem with it. A scan covers every agent at once, so it takes no provider kind, no
    /// account label and no token count.
    private static func scanCommand(json: Bool, showAccount: Bool, countsTokens: Bool, kinds: [ProviderKind]) -> Command {
        if countsTokens {
            return .invalid("--scan does not apply to --tokens.")
        }
        if showAccount {
            return .invalid("--show-account does not apply to --scan.")
        }
        if !kinds.isEmpty {
            return .invalid("--scan lists every agent and takes no provider kinds.")
        }
        return .scan(json: json)
    }

    /// The kinds that are checked only when named: the agents whose windows the user types in.
    private static var handMaintainedKinds: String {
        ProviderCatalog.all.filter(\.isManuallyTracked).map(\.kind.rawValue).joined(separator: ", ")
    }

    /// The kinds whose session logs `--tokens` counts by default.
    private static var tokenLogKinds: String {
        LiveProviders.tokenLogs().kinds.map(\.rawValue).joined(separator: ", ")
    }

    /// The usage text printed for `--help` and after a wrong command line.
    static let usage = """
    Usage: cupo-probe [--json] [--show-account] [<provider kind> …]
           cupo-probe --tokens [--json] [<provider kind> …]
           cupo-probe --scan [--json]

    Checks each provider against this Mac and prints what it reports.
    With no provider kinds, every provider except the hand-maintained ones (\(handMaintainedKinds)) is checked.
    With --tokens, counts the tokens in the session logs of \(tokenLogKinds) for the last 5 hours, 24 hours and 7 days.
    With --scan, lists the agents Cupo reads and the templates tracked by hand that are found on this Mac. It checks no usage and adds no agent.

      --json           print JSON instead of the text report
      --show-account   include each account’s label, usually an e-mail address
      --tokens         count the tokens recorded in the session logs instead of checking providers
      --scan           list the agents found on this Mac instead of checking providers
      -h, --help       print this help

    Provider kinds: \(ProviderKind.allCases.map(\.rawValue).joined(separator: ", "))
    """
}
