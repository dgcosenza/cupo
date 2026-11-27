import Foundation

// CONTRACT FILE — shared by every target. Additive changes only.
//
// Some agents keep session logs on this Mac that record how many tokens each request
// processed. Cupo counts them per usage window so it can say, next to "78% left",
// roughly how many tokens that is. Counting is local and read-only: only the token
// numbers and timestamps are taken from a log line, never its content.

/// Token counts of one request, or of many added together.
public struct TokenTally: Codable, Sendable, Hashable {
    /// Input tokens processed fresh (not served from a prompt cache).
    public var input: Int
    public var output: Int
    /// Input tokens served from a prompt cache.
    public var cacheRead: Int
    /// Input tokens written to a prompt cache.
    public var cacheWrite: Int

    public init(input: Int = 0, output: Int = 0, cacheRead: Int = 0, cacheWrite: Int = 0) {
        self.input = max(0, input)
        self.output = max(0, output)
        self.cacheRead = max(0, cacheRead)
        self.cacheWrite = max(0, cacheWrite)
    }

    /// Every token the requests processed.
    public var total: Int { input + output + cacheRead + cacheWrite }

    /// The tokens that were newly processed: fresh input, output and cache writes. Cache reads are left out.
    public var fresh: Int { input + output + cacheWrite }

    public static let zero = TokenTally()

    public static func + (lhs: TokenTally, rhs: TokenTally) -> TokenTally {
        TokenTally(input: lhs.input + rhs.input, output: lhs.output + rhs.output,
                   cacheRead: lhs.cacheRead + rhs.cacheRead, cacheWrite: lhs.cacheWrite + rhs.cacheWrite)
    }

    public static func += (lhs: inout TokenTally, rhs: TokenTally) { lhs = lhs + rhs }
}

/// The token counts one log line reports.
public struct TokenSample: Sendable, Equatable {
    /// When the request finished, as the log records it.
    public var timestamp: Date
    public var tally: TokenTally
    /// Identifies the request, so a request the log mentions on several lines is counted once.
    /// `nil` when the log never repeats a request.
    public var id: String?

    public init(timestamp: Date, tally: TokenTally, id: String? = nil) {
        self.timestamp = timestamp
        self.tally = tally
        self.id = id
    }
}

/// Knows where one kind of agent keeps its session logs and how to read a line of them.
///
/// Implementations are stateless. They never return or keep a line's content.
public protocol TokenLogReader: Sendable {
    var kind: ProviderKind { get }

    /// The log files of `account` that were modified at or after `since`. Must be cheap:
    /// directory listings and modification dates only, never file contents.
    func logFiles(for account: AgentAccount, modifiedSince since: Date, in environment: ProviderEnvironment) -> [URL]

    /// The sample one complete log line carries, or `nil` for a line that reports no usage.
    /// Called for every line of a log, so it must reject uninteresting lines without parsing them.
    func sample(fromLine line: String) -> TokenSample?
}

/// The token-log readers available to the app, keyed by kind.
public struct TokenLogRegistry: Sendable {
    private let readers: [ProviderKind: any TokenLogReader]

    public init(_ readers: [any TokenLogReader] = []) {
        var map: [ProviderKind: any TokenLogReader] = [:]
        for reader in readers {
            map[reader.kind] = reader
        }
        self.readers = map
    }

    public func reader(for kind: ProviderKind) -> (any TokenLogReader)? {
        readers[kind]
    }

    public var kinds: [ProviderKind] {
        ProviderKind.allCases.filter { readers[$0] != nil }
    }
}
