import Foundation
import CupoCore

/// What one agent’s token count found: how it ended, how many log files it considered, how many calls it took and how long
/// the whole count took. Tallies are reported only for a complete count.
struct ProbeTokenEntry: Equatable, Sendable {
    /// How a count ended.
    enum Status: String, Equatable, Sendable {
        /// Every log is counted to its end, so the tallies are complete.
        case complete
        /// No log file can be read, so there is nothing to count.
        case noReadableLogs
        /// The logs still held unread bytes after the last allowed call, so the tallies would be partial, and none are reported.
        case incomplete
    }

    let kind: ProviderKind
    /// The provider’s display name from the catalog.
    let name: String
    let status: Status
    /// The log files the reader listed since the start of the longest interval, each path counted once.
    let logFiles: Int
    /// How many times the counter was called.
    let calls: Int
    /// The seconds from the first call to the end of the count.
    let seconds: Double
    /// One tally per interval, in `ProbeTokenWindow.allCases` order, when `status` is `.complete`; empty otherwise.
    let tallies: [TokenTally]
}

/// Counts the tokens of each agent’s session logs the way the app does, one call after another, and reports how each count
/// ended. A large backlog takes several calls, because one call reads a bounded number of bytes.
enum ProbeTokenRunner {
    /// The most calls one count makes. A backlog that is still unread after this many calls ends the count as incomplete.
    static let maximumCalls = 60

    /// The count of each kind, in the order given. A kind without a reader has no logs, so it is reported as having none.
    static func run(
        kinds: [ProviderKind],
        readers: TokenLogRegistry,
        environment: ProviderEnvironment,
        makeCounter: @escaping @Sendable (ProviderEnvironment) -> any TokenCounter,
        progress: @escaping @Sendable (String) -> Void
    ) async -> [ProbeTokenEntry] {
        var entries: [ProbeTokenEntry] = []
        for kind in kinds {
            guard let reader = readers.reader(for: kind) else {
                entries.append(ProbeTokenEntry(kind: kind, name: ProviderCatalog.descriptor(for: kind).displayName,
                                               status: .noReadableLogs, logFiles: 0, calls: 0, seconds: 0, tallies: []))
                continue
            }
            entries.append(await count(kind, reader: reader, counter: makeCounter(environment),
                                       environment: environment, progress: progress))
        }
        return entries
    }

    /// One count of one agent. The counter is asked until it answers, until a call finds nothing readable, or until the call
    /// limit is reached.
    private static func count(
        _ kind: ProviderKind,
        reader: any TokenLogReader,
        counter: any TokenCounter,
        environment: ProviderEnvironment,
        progress: @escaping @Sendable (String) -> Void
    ) async -> ProbeTokenEntry {
        let name = ProviderCatalog.descriptor(for: kind).displayName
        let account = AccountFactory.makeAccount(kind: kind, existing: [], now: environment.now())
        let started = environment.now()
        let intervals = ProbeTokenWindow.intervals(endingAt: started)
        let since = intervals.map(\.start).min() ?? started
        let considered = logFiles(of: reader, for: account, since: since, in: environment)
        var calls = 0
        var status = ProbeTokenEntry.Status.incomplete
        var tallies: [TokenTally] = []
        while calls < maximumCalls {
            calls += 1
            if let counted = await counter.tallies(for: account, reader: reader, intervals: intervals) {
                status = .complete
                tallies = counted
                progress("\(name): call \(calls) is complete.")
                break
            }
            // A call answers nothing while a backlog is read, and also when no log can be read. Only the second ends the count
            // at once: a backlog is read further by the next call, and a log that cannot be read never clears.
            let readable = logFiles(of: reader, for: account, since: since, in: environment)
                .filter { isReadable($0, in: environment) }
            if readable.isEmpty {
                status = .noReadableLogs
                progress("\(name): call \(calls) found no readable log files.")
                break
            }
            progress(calls == maximumCalls
                ? "\(name): call \(calls) left a backlog; stopping after \(maximumCalls) calls."
                : "\(name): call \(calls) left a backlog; counting again.")
        }
        return ProbeTokenEntry(kind: kind, name: name, status: status, logFiles: considered.count, calls: calls,
                               seconds: environment.now().timeIntervalSince(started), tallies: tallies)
    }

    /// The log files that `reader` lists for `account` since `since`, each path once. This is the listing the counter makes.
    private static func logFiles(of reader: any TokenLogReader, for account: AgentAccount, since: Date,
                                 in environment: ProviderEnvironment) -> [URL] {
        var seen = Set<String>()
        return reader.logFiles(for: account, modifiedSince: since, in: environment).filter { seen.insert($0.path).inserted }
    }

    /// `true` when the first byte of `log` can be read. A log that is listed and measured but cannot be opened is skipped by
    /// the counter for good, so asking for another call would only end in a misleading "unread data" message. An empty log is
    /// readable, because the counter counts it as complete.
    private static func isReadable(_ log: URL, in environment: ProviderEnvironment) -> Bool {
        (try? environment.files.read(from: log, offset: 0, maxLength: 1)) != nil
    }
}
